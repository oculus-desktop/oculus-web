/*
 *  This file is part of Oculus Web. GPL-3.0-or-later.
 */

/* Saved passwords kept the same here and in Mauborgne, over its Credentials1 D-Bus API. Web's own store stays the
 * cache that pages are filled from. A login is one host and user name, which is all Mauborgne keeps apart.
 *
 * The state file says which saved password is which Mauborgne item. It holds no password, nor a hash of one: a change
 * made here is known from the password manager's signals, or from the time the record was modified.
 *
 * Never log a password or anything Mauborgne answers with. */

namespace Ephy {
    public sealed class MauborgneSync : GLib.Object {
        private const string NAME = "io.github.jhaygood86.mauborgne.Credentials";
        private const string PATH = "/io/github/jhaygood86/mauborgne/Credentials";
        private const string INTERFACE = "io.github.jhaygood86.mauborgne.Credentials1";
        /* Any call may bring up a dialog */
        private const int TIMEOUT_MS = 10 * 60 * 1000;
        private const uint RETRY_MAX_MS = 30 * 60 * 1000;
        /* More logins than this going from Mauborgne at once are not taken for the person deleting them */
        private const uint BULK = 5;

        private class Entry {
            public string remote = ""; /* Mauborgne's id, or empty until it has one */
            public string local = "";  /* PasswordRecord.id */
            public string login = "";  /* see login_of() */
            public uint64 stamp;       /* when the record was last modified as both sides agreed, or 0 */
            public bool unsent;        /* changed here since */
            public bool denied;        /* that change was refused: not sent again */
            public bool deleted;       /* deleted here: not brought back */
        }

        private class Remote {
            public string id;
            public string host;
            public string username;
            public string password;
            public string login;
            public bool taken;
        }

        /* How long to wait after Mauborgne was busy or could not be reached, doubling each time */
        public uint retry_ms { get; set; default = 30 * 1000; }
        /* Nothing is being sent or merged, though something may be waiting to be tried again */
        public bool idle { get { return !running; } }

        private Ephy.PasswordManager manager;
        private Ephy.CloudSync cloud;
        /* Null in a web app, which only sends what it saves: the browser does the merging */
        private string? state_path;

        private GLib.GenericArray<Entry> entries = new GLib.GenericArray<Entry> ();
        private GLib.HashTable<string, Ephy.PasswordRecord> outbox;
        private GLib.HashTable<string, string> removing;
        private GLib.DBusConnection? connection;
        private GLib.Cancellable cancellable = new GLib.Cancellable ();
        private uint changes;
        private uint watch;
        private string owner = "";
        private bool active;
        private bool suspended;   /* refused: nothing more until the next start, or sync is turned on again */
        private bool granted;
        private bool locked;      /* not unlocked there: saves wait, and nothing is asked again by itself */
        private bool running;
        private bool want_merge;
        private bool want_push;
        private uint retry_id;
        private uint delay_ms;
        private bool applying;    /* the change being made is Mauborgne's */
        private string? applied;  /* the record it went into */

        public MauborgneSync (Ephy.PasswordManager manager, Ephy.CloudSync cloud, string? state_path) {
            this.manager = manager;
            this.cloud = cloud;
            this.state_path = state_path;
        }

        construct {
            outbox = new GLib.HashTable<string, Ephy.PasswordRecord> (str_hash, str_equal);
            removing = new GLib.HashTable<string, string> (str_hash, str_equal);
        }

        public async void start () {
            load ();
            manager.record_modified.connect (record_modified_cb);
            manager.record_deleted.connect (record_deleted_cb);

            try {
                connection = yield GLib.Bus.get (GLib.BusType.SESSION, cancellable);
            } catch (GLib.IOError error) {
                C.debug ("No session bus: %s", error.message);
                return;
            }

            cloud.notify.connect (cloud_changed_cb);
            cloud_changed_cb (cloud, null);
        }

        public void stop () {
            cancellable.cancel ();
            manager.record_modified.disconnect (record_modified_cb);
            manager.record_deleted.disconnect (record_deleted_cb);
            cloud.notify.disconnect (cloud_changed_cb);
            deactivate ();
        }

        /* The setting */

        private void cloud_changed_cb (GLib.Object object, GLib.ParamSpec? pspec) {
            /* A service that cannot be reached says nothing about the setting */
            if (!cloud.available) {
                deactivate ();
            } else if (cloud.enabled) {
                activate ();
            } else {
                deactivate ();
                forget_links ();
            }
        }

        private void activate () {
            if (active || connection == null)
                return;

            active = true;
            suspended = false;
            granted = false;
            locked = false;
            changes = connection.signal_subscribe (NAME, INTERFACE, "Changed", PATH, null,
                                                   GLib.DBusSignalFlags.NONE, remote_changed_cb);
            watch = GLib.Bus.watch_name_on_connection (connection, NAME, GLib.BusNameWatcherFlags.NONE,
                                                       appeared_cb, vanished_cb);
            schedule (true);
        }

        private void deactivate () {
            if (!active)
                return;

            active = false;
            connection.signal_unsubscribe (changes);
            GLib.Bus.unwatch_name (watch);
            owner = "";
            if (retry_id != 0) {
                GLib.Source.remove (retry_id);
                retry_id = 0;
            }
            delay_ms = 0;
        }

        /* Turning sync on again starts afresh, but what was deleted here stays deleted */
        private void forget_links () {
            outbox.remove_all ();
            var kept = new GLib.GenericArray<Entry> ();
            foreach (unowned Entry entry in entries.data) {
                if (entry.deleted)
                    kept.add (entry);
            }
            if (kept.length == entries.length)
                return;

            entries = kept;
            store ();
        }

        private void appeared_cb (GLib.DBusConnection bus, string name, string new_owner) {
            bool news = new_owner != owner && (owner != "" || locked);
            owner = new_owner;

            /* A new Mauborgne has to be told that changes are wanted. One started by our own call is not news. */
            if (news && !running) {
                granted = false;
                locked = false;
                schedule (true);
            }
        }

        /* It exits when idle. The next one is asked for access, and about Cloud Backup, before anything else. */
        private void vanished_cb (GLib.DBusConnection bus, string name) {
            if (owner != "")
                granted = false;
        }

        private void remote_changed_cb (GLib.DBusConnection bus, string? sender, string path, string iface,
                                        string name, GLib.Variant parameters) {
            locked = false;
            schedule (true);
        }

        /* Changes made here */

        private void record_modified_cb (Ephy.PasswordRecord record) {
            if (applying) {
                applied = record.id;
                return;
            }

            if (state_path == null) {
                if (active) {
                    outbox.replace (record.id, record.copy ());
                    schedule (false);
                }
                return;
            }

            bool known = false;
            var login = login_of (record);
            for (int i = (int) entries.length - 1; i >= 0; i--) {
                unowned Entry entry = entries[i];
                if (entry.deleted) {
                    /* Saved again: wanted after all */
                    if (entry.login == login)
                        entries.remove_index (i);
                } else if (entry.local == record.id) {
                    entry.unsent = true;
                    entry.denied = false;
                    known = true;
                }
            }
            if (known || active)
                store ();
            schedule (false);
        }

        private void record_deleted_cb (Ephy.PasswordRecord record) {
            outbox.remove (record.id);
            if (removing.remove (record.id))
                return;

            foreach (unowned Entry entry in entries.data) {
                if (entry.local == record.id) {
                    entry.deleted = true;
                    entry.unsent = false;
                    store ();
                }
            }
        }

        /* One thing at a time */

        private void schedule (bool merge) {
            if (!active || suspended)
                return;

            if (merge && state_path != null)
                want_merge = true;
            else
                want_push = true;

            if (!running && !locked && retry_id == 0)
                run.begin ();
        }

        private async void run () {
            running = true;

            try {
                while (active && !suspended && (want_merge || want_push)) {
                    if (!granted) {
                        yield request_access ();
                        /* Whatever changed while no one was listening */
                        want_merge = state_path != null;
                    }

                    if (want_merge) {
                        want_merge = false;
                        yield merge ();
                        want_push = true;
                    }

                    want_push = false;
                    if (state_path == null)
                        yield send_outbox ();
                    else
                        yield push ();
                    delay_ms = 0;
                }
            } catch (GLib.Error error) {
                failed (error);
            }

            running = false;
            notify_property ("idle");
        }

        private void failed (GLib.Error error) {
            if (cancellable.is_cancelled () || !active)
                return;

            var name = GLib.DBusError.get_remote_error (error) ?? "";

            if (name == INTERFACE + ".Error.Denied") {
                suspended = true;
            } else if (name == INTERFACE + ".Error.NotSupported") {
                suspended = true;
                cloud.request_change.begin (false, "");
            } else if (name == INTERFACE + ".Error.Locked") {
                locked = true;
                want_merge = state_path != null;
                want_push = true;
            } else {
                /* Busy, locked, not installed yet or too slow */
                delay_ms = delay_ms == 0 ? retry_ms : uint.min (delay_ms * 2, RETRY_MAX_MS);
                want_merge = state_path != null;
                want_push = true;
                retry_id = GLib.Timeout.add (delay_ms, () => {
                    retry_id = 0;
                    run.begin ();
                    return GLib.Source.REMOVE;
                });
                C.debug ("Mauborgne could not be reached, trying again later: %s", name);
            }
        }

        /* Mauborgne */

        private async GLib.Variant call (string method, GLib.Variant? parameters, string reply_type) throws GLib.Error {
            return yield connection.call (NAME, PATH, INTERFACE, method, parameters,
                                          new GLib.VariantType (reply_type), GLib.DBusCallFlags.NONE, TIMEOUT_MS,
                                          cancellable);
        }

        private async void request_access () throws GLib.Error {
            try {
                /* Having asked this, Mauborgne leaves offering Cloud Backup to the keyring service */
                yield connection.call (NAME, PATH, INTERFACE, "GetCloudBackupStatus", null, null,
                                       GLib.DBusCallFlags.NONE, TIMEOUT_MS, cancellable);
            } catch (GLib.Error error) {
                C.debug ("No Cloud Backup status");
            }

            string[] rights = { "passwords-read", "passwords-save" };
            yield call ("RequestAccess", new GLib.Variant ("(^as)", rights), "(as)");
            granted = true;
        }

        private async string save (Ephy.PasswordRecord record) throws GLib.Error {
            var reply = yield call ("Save",
                                    new GLib.Variant ("(sss)", host_of (record.get_origin ()), record.username ?? "",
                                                      record.password),
                                    "(s)");
            return reply.get_child_value (0).get_string ();
        }

        /* The host Mauborgne files a login of @origin under, or null when it is none it could */
        private static string? host_of (string? origin) {
            if (origin == null || !(origin.has_prefix ("https://") || origin.has_prefix ("http://")))
                return null;

            try {
                var host = GLib.Uri.parse (origin, GLib.UriFlags.NONE).get_host ();
                return host == null || host == "" ? null : GLib.Hostname.to_ascii (host).down ();
            } catch (GLib.UriError error) {
                return null;
            }
        }

        private static string hash_login (string host, string username) {
            return GLib.Checksum.compute_for_string (GLib.ChecksumType.SHA256, host + "\n" + username);
        }

        private static string? login_of (Ephy.PasswordRecord record) {
            var host = host_of (record.get_origin ());
            return host == null ? null : hash_login (host, record.username ?? "");
        }

        private static bool can_send (Ephy.PasswordRecord record) {
            return host_of (record.get_origin ()) != null && record.password != null && record.password != "";
        }

        /* The saved passwords */

        private async GLib.GenericArray<Ephy.PasswordRecord> saved_records () {
            var found = new GLib.GenericArray<Ephy.PasswordRecord> ();
            GLib.SourceFunc resume = saved_records.callback;

            manager.query (null, null, null, null, null, null, false, cancellable, (object, result) => {
                try {
                    var records = manager.query_finish (result);
                    foreach (unowned Ephy.PasswordRecord record in records)
                        found.add (record);
                } catch (GLib.Error error) {
                    C.debug ("The saved passwords could not be read: %s", error.message);
                }
                GLib.Idle.add ((owned) resume);
            });
            yield;
            return found;
        }

        /* The record used for each login: the one whose password changed last */
        private static GLib.HashTable<string, Ephy.PasswordRecord> newest_by_login (
            GLib.GenericArray<Ephy.PasswordRecord> records) {
            var newest = new GLib.HashTable<string, Ephy.PasswordRecord> (str_hash, str_equal);
            foreach (unowned Ephy.PasswordRecord record in records.data) {
                if (!can_send (record))
                    continue;

                var login = login_of (record);
                unowned Ephy.PasswordRecord? other = newest.lookup (login);
                if (other == null || record.get_time_password_changed () > other.get_time_password_changed ())
                    newest.replace (login, record);
            }
            return newest;
        }

        private unowned Entry? entry_of (string local) {
            foreach (unowned Entry entry in entries.data) {
                if (!entry.deleted && entry.local == local)
                    return entry;
            }
            return null;
        }

        private unowned Entry? entry_for_login (string login, bool deleted) {
            foreach (unowned Entry entry in entries.data) {
                if (entry.deleted == deleted && entry.login == login)
                    return entry;
            }
            return null;
        }

        /* Sends what Mauborgne does not have yet */
        private async void push () throws GLib.Error {
            var records = yield saved_records ();
            /* Turned off meanwhile */
            if (!active)
                return;
            var newest = newest_by_login (records);

            foreach (unowned string login in newest.get_keys_as_array ()) {
                unowned Ephy.PasswordRecord record = newest.lookup (login);
                /* Held on to: it may be dropped while the password is sent */
                Entry? entry = entry_of (record.id);
                if (entry == null) {
                    entry = entry_for_login (login, false);
                    /* Another record of this login was the one before */
                    if (entry != null)
                        entry.local = record.id;
                }

                uint64 stamp = record.get_time_password_changed ();
                if (entry == null) {
                    entry = new Entry ();
                    entry.local = record.id;
                    entry.login = login;
                    entry.unsent = true;
                    entries.add (entry);
                } else if (entry.denied) {
                    continue;
                } else if (!entry.unsent && (entry.stamp == 0 || entry.stamp == stamp)) {
                    entry.stamp = stamp;
                    continue;
                }

                /* Renamed here: Mauborgne cannot be told to delete the old name, so it is not brought back */
                if (entry.remote != "" && entry.login != login) {
                    var old = new Entry ();
                    old.remote = entry.remote;
                    old.login = entry.login;
                    old.deleted = true;
                    entries.add (old);
                    entry.remote = "";
                    entry.login = login;
                }

                /* A change made while this is sent sets it again */
                entry.unsent = false;
                try {
                    entry.remote = yield save (record);
                    entry.login = login;
                    entry.stamp = stamp;
                    drop_deleted (login);
                    if (!active)
                        return;
                } catch (GLib.Error error) {
                    entry.unsent = true;
                    var name = GLib.DBusError.get_remote_error (error) ?? "";
                    if (name == INTERFACE + ".Error.Invalid") {
                        entry.denied = true;
                        continue;
                    }
                    entry.denied = name == INTERFACE + ".Error.Denied";
                    store ();
                    throw error;
                }
            }
            store ();
        }

        private void drop_deleted (string login) {
            for (int i = (int) entries.length - 1; i >= 0; i--) {
                if (entries[i].deleted && entries[i].login == login)
                    entries.remove_index (i);
            }
        }

        private async void send_outbox () throws GLib.Error {
            /* Copies: a change made while one is sent replaces its key */
            string[] ids = {};
            foreach (unowned string key in outbox.get_keys_as_array ())
                ids += key;

            foreach (unowned string id in ids) {
                Ephy.PasswordRecord? record = outbox.lookup (id);
                if (record == null)
                    continue;

                if (can_send (record)) {
                    try {
                        yield save (record);
                    } catch (GLib.Error error) {
                        if (GLib.DBusError.get_remote_error (error) != INTERFACE + ".Error.Invalid")
                            throw error;
                    }
                }
                /* Unless it changed again meanwhile */
                if (outbox.lookup (id) == record)
                    outbox.remove (id);
            }
        }

        private async GLib.GenericArray<Remote> list_all () throws GLib.Error {
            var reply = yield call ("ListAll", null, "(a(ssss))");
            var logins = new GLib.GenericArray<Remote> ();

            foreach (var login in reply.get_child_value (0)) {
                var remote = new Remote ();
                string site;
                login.get ("(ssss)", out remote.id, out site, out remote.username, out remote.password);
                /* An item without an address is listed under its title */
                var host = host_of (site.contains ("://") ? site : "https://" + site);
                if (host == null || (!host.contains (".") && host != "localhost") || host.contains (" ")) {
                    remote.host = "";
                } else {
                    remote.host = host;
                }
                remote.login = hash_login (remote.host, remote.username);
                logins.add (remote);
            }
            return logins;
        }

        private static unowned Remote? remote_of (GLib.GenericArray<Remote> logins, Entry entry) {
            unowned Remote? only = null;
            uint n = 0;
            foreach (unowned Remote remote in logins.data) {
                if (remote.id != entry.remote)
                    continue;
                if (remote.login == entry.login)
                    return remote;
                only = remote;
                n++;
            }
            /* Renamed there */
            return n == 1 ? only : null;
        }

        /* Brings Mauborgne's changes here. What is to go there is marked, for push() */
        private async void merge () throws GLib.Error {
            var logins = yield list_all ();
            var records = yield saved_records ();
            if (!active)
                return;
            var by_login = newest_by_login (records);
            var by_id = new GLib.HashTable<string, Ephy.PasswordRecord> (str_hash, str_equal);
            foreach (unowned Ephy.PasswordRecord record in records.data)
                by_id.replace (record.id, record);

            /* Nothing, or much of what was there, going at once is more likely a Mauborgne that was reset, not yet
             * restored or wiped than the person deleting: it is all kept here. Nor is anything taken for deleted when
             * the keyring gave nothing. */
            uint linked = 0;
            uint gone = 0;
            foreach (unowned Entry entry in entries.data) {
                if (!entry.deleted && entry.remote != "") {
                    linked++;
                    if (remote_of (logins, entry) == null)
                        gone++;
                }
            }
            bool bulk = logins.length == 0 || gone > BULK || (gone > 1 && gone * 2 >= linked);
            bool local_empty = records.length == 0;

            for (int i = (int) entries.length - 1; i >= 0; i--) {
                unowned Entry entry = entries[i];
                unowned Remote? remote = entry.remote == "" ? null : remote_of (logins, entry);
                if (remote != null)
                    remote.taken = true;

                if (entry.deleted) {
                    if (remote == null && !bulk)
                        entries.remove_index (i);
                    continue;
                }

                unowned Ephy.PasswordRecord? record = by_id.lookup (entry.local);
                if (record == null)
                    record = by_login.lookup (entry.login);
                if (record != null)
                    entry.local = record.id;

                bool changed = entry.unsent || (record != null && entry.stamp != 0 &&
                                                entry.stamp != record.get_time_password_changed ());

                if (remote == null) {
                    /* Gone from Mauborgne, unless a change here is still to be sent */
                    if (entry.remote == "")
                        continue;
                    if (changed) {
                        entry.unsent = true;
                        continue;
                    }
                    if (bulk) {
                        /* Kept, and linked again should it come back */
                        entry.remote = "";
                        entry.stamp = 0;
                        continue;
                    }
                    if (record != null) {
                        removing.replace (record.id, record.id);
                        manager.forget (record.id, null, null);
                    }
                    entries.remove_index (i);
                } else if (record == null) {
                    if (!local_empty)
                        entry.deleted = true;
                } else if (remote.password == record.password && remote.username == (record.username ?? "")) {
                    entry.stamp = record.get_time_password_changed ();
                    entry.login = remote.login;
                    entry.unsent = false;
                    entry.denied = false;
                } else if (changed) {
                    entry.unsent = true;
                } else if (!entry.denied) {
                    apply (() => manager.update_record (record, remote.username == "" ? null : remote.username,
                                                        remote.password));
                    entry.stamp = 0;
                    entry.login = remote.login;
                }
            }

            foreach (unowned Remote remote in logins.data) {
                if (remote.taken || remote.host == "" || remote.password == "" ||
                    entry_for_login (remote.login, true) != null)
                    continue;

                Entry? old = entry_for_login (remote.login, false);
                if (old != null) {
                    if (old.remote != "" || old.unsent)
                        continue;

                    /* Back after going in bulk: when the two differ, Mauborgne asks which is right */
                    unowned Ephy.PasswordRecord? kept = by_login.lookup (remote.login);
                    if (kept != null) {
                        old.remote = remote.id;
                        old.local = kept.id;
                        if (kept.password == remote.password)
                            old.stamp = kept.get_time_password_changed ();
                        else
                            old.unsent = true;
                        continue;
                    }
                    for (int i = (int) entries.length - 1; i >= 0; i--) {
                        if (entries[i] == old)
                            entries.remove_index (i);
                    }
                }

                var entry = new Entry ();
                entry.remote = remote.id;
                entry.login = remote.login;

                unowned Ephy.PasswordRecord? record = by_login.lookup (remote.login);
                if (record != null) {
                    entry.local = record.id;
                    /* Both have it already: when they differ, Mauborgne asks which password is right */
                    if (record.password == remote.password)
                        entry.stamp = record.get_time_password_changed ();
                    else
                        entry.unsent = true;
                } else {
                    var origin = "https://" + remote.host;
                    apply (() => manager.save (origin, origin, remote.username == "" ? null : remote.username, null,
                                               remote.password, null, null, true));
                    entry.local = applied;
                }
                entries.add (entry);
            }
            store ();
        }

        private delegate void Change ();

        /* Changes the saved passwords without that counting as a change of ours */
        private void apply (Change change) {
            applying = true;
            applied = null;
            change ();
            applying = false;
        }

        /* The state file */

        private void load () {
            if (state_path == null)
                return;

            var parser = new Json.Parser ();
            try {
                parser.load_from_file (state_path);
            } catch (GLib.Error error) {
                if (!(error is GLib.FileError.NOENT))
                    C.warning ("Could not read %s: %s", state_path, error.message);
                return;
            }

            unowned Json.Node? root = parser.get_root ();
            if (root == null || root.get_node_type () != Json.NodeType.ARRAY)
                return;

            foreach (unowned Json.Node node in root.get_array ().get_elements ()) {
                if (node.get_node_type () != Json.NodeType.OBJECT)
                    continue;

                unowned Json.Object object = node.get_object ();
                var entry = new Entry ();
                entry.remote = object.get_string_member_with_default ("remote", "");
                entry.local = object.get_string_member_with_default ("local", "");
                entry.login = object.get_string_member_with_default ("login", "");
                entry.stamp = (uint64) object.get_int_member_with_default ("stamp", 0);
                entry.unsent = object.get_boolean_member_with_default ("unsent", false);
                entry.denied = object.get_boolean_member_with_default ("denied", false);
                entry.deleted = object.get_boolean_member_with_default ("deleted", false);
                entries.add (entry);
            }
        }

        private void store () {
            if (state_path == null)
                return;

            var builder = new Json.Builder ();
            builder.begin_array ();
            foreach (unowned Entry entry in entries.data) {
                builder.begin_object ();
                builder.set_member_name ("remote").add_string_value (entry.remote);
                builder.set_member_name ("local").add_string_value (entry.local);
                builder.set_member_name ("login").add_string_value (entry.login);
                builder.set_member_name ("stamp").add_int_value ((int64) entry.stamp);
                builder.set_member_name ("unsent").add_boolean_value (entry.unsent);
                builder.set_member_name ("denied").add_boolean_value (entry.denied);
                builder.set_member_name ("deleted").add_boolean_value (entry.deleted);
                builder.end_object ();
            }
            builder.end_array ();

            var generator = new Json.Generator ();
            generator.set_root (builder.get_root ());
            try {
                GLib.FileUtils.set_contents_full (state_path, generator.to_data (null), -1,
                                                  GLib.FileSetContentsFlags.CONSISTENT, 0600);
            } catch (GLib.FileError error) {
                C.warning ("Could not write %s: %s", state_path, error.message);
            }
        }
    }
}
