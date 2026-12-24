/*
 *  Copyright © 2017 Gabriel Ivascu <gabrielivascu@gnome.org>
 *
 *  This file is part of Epiphany. GPL-3.0-or-later.
 */

namespace Ephy {
    /* A login a web page asks us to remember, as handed to the window */
    [Compact]
    public class PasswordRequestData {
        public string? origin;
        public string? target_origin;
        public string? username;
        public string? password;
        public string? usernameField;
        public string? passwordField;
        public bool isNew;
    }

    /* Vala's bindings of these take ownership of the attributes, which libsecret does not */
    [CCode (cname = "secret_password_searchv", cheader_filename = "libsecret/secret.h")]
    private extern static void password_search (Secret.Schema schema,
                                                GLib.HashTable<string, string> attributes,
                                                Secret.SearchFlags flags,
                                                GLib.Cancellable? cancellable,
                                                [CCode (scope = "async")] owned GLib.AsyncReadyCallback callback);
    [CCode (cname = "secret_password_search_finish", cheader_filename = "libsecret/secret.h")]
    private extern static GLib.List<Secret.Retrievable> password_search_finish (GLib.AsyncResult result) throws GLib.Error;
    [CCode (cname = "secret_password_storev", cheader_filename = "libsecret/secret.h")]
    private extern static void password_store (Secret.Schema schema,
                                               GLib.HashTable<string, string> attributes,
                                               string? collection,
                                               string label,
                                               string password,
                                               GLib.Cancellable? cancellable,
                                               [CCode (scope = "async")] owned GLib.AsyncReadyCallback callback);
    [CCode (cname = "secret_password_store_finish", cheader_filename = "libsecret/secret.h")]
    private extern static bool password_store_finish (GLib.AsyncResult result) throws GLib.Error;
    [CCode (cname = "secret_password_clearv", cheader_filename = "libsecret/secret.h")]
    private extern static void password_clear (Secret.Schema schema,
                                               GLib.HashTable<string, string> attributes,
                                               GLib.Cancellable? cancellable,
                                               [CCode (scope = "async")] owned GLib.AsyncReadyCallback callback);
    [CCode (cname = "secret_password_clear_finish", cheader_filename = "libsecret/secret.h")]
    private extern static bool password_clear_finish (GLib.AsyncResult result) throws GLib.Error;

    private class PasswordQueryData : GLib.Object {
        public GLib.List<PasswordRecord> records;
        public uint n_matches;
        public GLib.HashTable<string, string>? retry_attributes;
        public bool retried_without_fields;
    }

    [Compact]
    private class UsernameList {
        public GLib.List<string> usernames;
    }

    /* The password field recorded for HTTP authentication logins. It is stored with each password in the keyring, so it
     * keeps the name earlier versions saved it under */
    private const string HTTP_AUTH_PASSWORD_FIELD = "org.gnome.Epiphany.HTTPAuthCredentials.Password";

    private bool should_warn_for_secret_error (GLib.Error error) {
        if (error.matches (GLib.IOError.quark (), GLib.IOError.CANCELLED))
            return false;

        if (profile_dir_is_test ()) {
            if (error.matches (GLib.DBusError.quark (), GLib.DBusError.SERVICE_UNKNOWN) ||
                error.matches (GLib.DBusError.quark (), GLib.DBusError.NAME_HAS_NO_OWNER))
                return false;
        }

        return true;
    }

    public sealed class PasswordManager : GLib.Object {
        /* The schema and attribute names are those passwords are already saved under: never change them */
        public const string ATTRIBUTE_ID = "id";
        public const string ATTRIBUTE_ORIGIN = "uri"; /* TODO: Rename to "origin". Requires migration. */
        public const string ATTRIBUTE_TARGET_ORIGIN = "target_origin";
        public const string ATTRIBUTE_USERNAME_FIELD = "form_username";
        public const string ATTRIBUTE_PASSWORD_FIELD = "form_password";
        public const string ATTRIBUTE_USERNAME = "username";
        public const string ATTRIBUTE_SERVER_TIME_MODIFIED = "server_time_modified";

        /* The usernames saved for each origin */
        private GLib.HashTable<string, UsernameList> cache;

        /* A saved password was added, changed or removed */
        public signal void record_deleted (PasswordRecord record);
        public signal void record_modified (PasswordRecord record);

        private static PasswordsC.Schema password_schema;
        private static size_t password_schema_once = 0;

        public static unowned Secret.Schema get_password_schema () {
            /* The history thread and the main thread may both come here first */
            if (GLib.Once.init_enter (&password_schema_once)) {
                password_schema.name = "org.epiphany.FormPassword";
                password_schema.flags = Secret.SchemaFlags.NONE;
                /* The names are literals: the schema does not copy them */
                password_schema.attributes[0] = { ATTRIBUTE_ID, Secret.SchemaAttributeType.STRING };
                password_schema.attributes[1] = { ATTRIBUTE_ORIGIN, Secret.SchemaAttributeType.STRING };
                password_schema.attributes[2] = { ATTRIBUTE_TARGET_ORIGIN, Secret.SchemaAttributeType.STRING };
                password_schema.attributes[3] = { ATTRIBUTE_USERNAME_FIELD, Secret.SchemaAttributeType.STRING };
                password_schema.attributes[4] = { ATTRIBUTE_PASSWORD_FIELD, Secret.SchemaAttributeType.STRING };
                password_schema.attributes[5] = { ATTRIBUTE_USERNAME, Secret.SchemaAttributeType.STRING };
                password_schema.attributes[6] = { ATTRIBUTE_SERVER_TIME_MODIFIED, Secret.SchemaAttributeType.STRING };
                password_schema.attributes[7] = { "NULL", Secret.SchemaAttributeType.STRING };
                GLib.Once.init_leave (&password_schema_once, 1);
            }

            return (Secret.Schema) (&password_schema);
        }

        construct {
            cache = new GLib.HashTable<string, UsernameList> (str_hash, str_equal);

            C.debug ("[ ephy-password-manager.vala ] Loading usernames into internal cache...");
            query (null, null, null, null, null, null, false, null, (object, result) => {
                try {
                    var records = query_finish (result);
                    foreach (unowned PasswordRecord record in records)
                        cache_add (record.get_origin (), record.username);
                } catch (GLib.Error error) {
                    if (!error.matches (GLib.IOError.quark (), GLib.IOError.CANCELLED))
                        C.warning ("Failed to query passwords for cache: %s", error.message);
                }
            });
        }

        public PasswordManager () {
            GLib.Object ();
        }

        public unowned GLib.List<string>? get_usernames_for_origin (string origin) {
            unowned UsernameList? list = cache.lookup (origin);
            if (list == null)
                return null;

            return list.usernames;
        }

        private static GLib.HashTable<string, string> get_attributes_table (string? id,
                                                                            string? origin,
                                                                            string? target_origin,
                                                                            string? username,
                                                                            string? username_field,
                                                                            string? password_field,
                                                                            int64 server_time_modified) {
            var attributes = Secret.attributes_build (get_password_schema ());

            if (id != null)
                attributes.insert (ATTRIBUTE_ID, id);
            if (origin != null)
                attributes.insert (ATTRIBUTE_ORIGIN, origin);
            if (target_origin != null)
                attributes.insert (ATTRIBUTE_TARGET_ORIGIN, target_origin);
            if (username != null)
                attributes.insert (ATTRIBUTE_USERNAME, username);
            if (username_field != null)
                attributes.insert (ATTRIBUTE_USERNAME_FIELD, username_field);
            if (password_field != null)
                attributes.insert (ATTRIBUTE_PASSWORD_FIELD, password_field);
            if (server_time_modified >= 0)
                attributes.insert (ATTRIBUTE_SERVER_TIME_MODIFIED, server_time_modified.to_string ());

            return attributes;
        }

        private void cache_remove (string? origin, string? username) {
            if (origin == null || username == null)
                return;

            unowned UsernameList? list = cache.lookup (origin);
            if (list == null)
                return;

            var kept = new GLib.List<string> ();
            foreach (unowned string name in list.usernames) {
                if (name != username)
                    kept.prepend (name);
            }
            list.usernames = (owned) kept;
        }

        private void cache_add (string? origin, string? username) {
            if (origin == null || username == null)
                return;

            unowned UsernameList? list = cache.lookup (origin);
            if (list == null) {
                var added = new UsernameList ();
                added.usernames.prepend (username);
                cache.insert (origin, (owned) added);
                return;
            }

            foreach (unowned string name in list.usernames) {
                if (name == username)
                    return;
            }
            list.usernames.prepend (username);
        }

        private void store_record (PasswordRecord record, bool follow_up) {
            unowned string? origin = record.get_origin ();
            unowned string? target_origin = record.get_target_origin ();
            unowned string? username = record.username;
            string? password = record.password;
            unowned string? username_field = record.get_username_field ();
            unowned string? password_field = record.get_password_field ();

            if (password == null)
                password = "";

            C.debug ("[ ephy-password-manager.vala ] Storing password record (%s, %s, %s, %s, %s, %s)",
                     record.id, origin, target_origin, username, username_field, password_field);

            string label;
            if (username != null) {
                /* Translators: The first %s is the username and the second one is the
                 * security origin where this is happening. Example: gnome@gmail.com and
                 * https://mail.google.com. */
                label = _("Password for %s in a form in %s").printf (username, origin);
            } else {
                /* Translators: The %s is the security origin where this is happening.
                 * Example: https://mail.google.com. */
                label = _("Password in a form in %s").printf (origin);
            }

            var attributes = get_attributes_table (record.id, origin, target_origin, username,
                                                   username_field, password_field,
                                                   record.get_server_time_modified ());

            secret_queue_push (() => {
                password_store (get_password_schema (), attributes, secret_utils_get_collection (), label, password,
                                null, (object, result) => {
                    try {
                        password_store_finish (result);
                        cache_add (record.get_origin (), record.username);
                    } catch (GLib.Error error) {
                        if (should_warn_for_secret_error (error)) {
                            C.warning ("Failed to store password record for (%s, %s, %s, %s, %s) (is the secret service or secrets portal broken?): %s",
                                       record.get_origin (),
                                       record.get_target_origin (),
                                       record.username,
                                       record.get_username_field (),
                                       record.get_password_field (),
                                       error.message);
                        }
                    }
                    secret_queue_done ();
                });
            }, false, follow_up);
        }

        /* Keeps the record whose password changed last and forgets the others */
        public GLib.List<PasswordRecord> deduplicate_records (owned GLib.List<PasswordRecord> records) {
            return keep_newest ((owned) records, false);
        }

        private GLib.List<PasswordRecord> keep_newest (owned GLib.List<PasswordRecord> records, bool follow_up) {
            unowned PasswordRecord newest = records.data;

            foreach (unowned PasswordRecord record in records) {
                if (record.get_time_password_changed () > newest.get_time_password_changed ())
                    newest = record;
            }

            var kept = new GLib.List<PasswordRecord> ();
            kept.append (newest);

            foreach (unowned PasswordRecord record in records) {
                if (record != newest)
                    forget_record (record, null, null, follow_up);
            }

            return (owned) kept;
        }

        private void update_credentials (string? origin,
                                         string? target_origin,
                                         string? username,
                                         string? new_username,
                                         string? password,
                                         string? username_field,
                                         string? password_field,
                                         bool store_if_missing,
                                         bool follow_up = false) {
            /* Without a username the query would match every account of the site */
            if (username == null) {
                update_without_username (origin, target_origin, new_username, password,
                                         username_field, password_field, follow_up);
                return;
            }

            bool retry = password_field != HTTP_AUTH_PASSWORD_FIELD;
            queue_query (null, origin, target_origin, username, username_field, password_field, retry, null,
                         (object, result) => {
                GLib.List<PasswordRecord> records;

                try {
                    records = query_finish (result);
                } catch (GLib.Error error) {
                    if (!error.matches (GLib.IOError.quark (), GLib.IOError.CANCELLED))
                        C.warning ("Failed to query passwords for update: %s", error.message);
                    return;
                }

                /* Since we didn't include ID in our query, there could be multiple records
                 * returned. We only want to have one saved at a time, so delete the rest.
                 */
                if (records.length () > 1 && !store_if_missing)
                    records = keep_newest ((owned) records, true);

                if (records == null) {
                    if (store_if_missing) {
                        store_new_record (origin, target_origin, new_username, password,
                                          username_field, password_field, true);
                        return;
                    }

                    C.debug ("[ ephy-password-manager.vala ] Attempted to update password record that doesn't exist (likely an Oculus Web bug)");
                    return;
                }

                /* Username is part of the attributes that serve as the key, so the original record
                 * is deleted and replaced, or else storing would create a second one with the same ID.
                 */
                unowned PasswordRecord original = records.data;
                foreach (unowned PasswordRecord record in records) {
                    if (record.get_time_password_changed () > original.get_time_password_changed ())
                        original = record;
                }
                replace_record (original, new_username, password, true);
            }, false, follow_up);
        }

        /* Replaces this one saved login, leaving all others alone */
        public void update_record (PasswordRecord original, string? username, string? password) {
            replace_record (original, username, password, false);
        }

        private void replace_record (PasswordRecord original, string? username, string? password, bool follow_up) {
            var replacement = original.copy ();
            replacement.username = username;
            replacement.password = password;

            forget_record (original, replacement, null, follow_up);

            record_modified (replacement);
        }

        /* A form with no username field submitted a new password. Which account it belongs to is only
         * known if there is a login saved without a username, or just one login. Otherwise the password
         * is saved on its own, so that no saved login is lost. */
        private void update_without_username (string? origin,
                                              string? target_origin,
                                              string? new_username,
                                              string? password,
                                              string? username_field,
                                              string? password_field,
                                              bool follow_up) {
            queue_query (null, origin, target_origin, null, null, null, false, null, (object, result) => {
                GLib.List<PasswordRecord> records;

                try {
                    records = query_finish (result);
                } catch (GLib.Error error) {
                    if (!error.matches (GLib.IOError.quark (), GLib.IOError.CANCELLED))
                        C.warning ("Failed to query passwords for update: %s", error.message);
                    return;
                }

                bool http_auth = password_field == HTTP_AUTH_PASSWORD_FIELD;
                unowned PasswordRecord? nameless = null;
                unowned PasswordRecord? only = null;
                uint n_logins = 0;

                foreach (unowned PasswordRecord record in records) {
                    if ((record.get_password_field () == HTTP_AUTH_PASSWORD_FIELD) != http_auth)
                        continue;

                    /* Saved already */
                    if (record.password == password)
                        return;

                    n_logins++;
                    only = record;
                    if ((record.username == null || record.username == "") &&
                        (nameless == null ||
                         record.get_time_password_changed () > nameless.get_time_password_changed ()))
                        nameless = record;
                }

                if (nameless == null && n_logins == 1)
                    nameless = only;

                if (nameless != null)
                    replace_record (nameless, new_username ?? nameless.username, password, true);
                else
                    store_new_record (origin, target_origin, new_username, password,
                                      username_field, password_field, true);
            }, false, follow_up);
        }

        private void store_new_record (string? origin,
                                       string? target_origin,
                                       string? username,
                                       string? password,
                                       string? username_field,
                                       string? password_field,
                                       bool follow_up) {
            string id = "{%s}".printf (GLib.Uuid.string_random ());
            int64 timestamp = GLib.get_real_time () / 1000;
            var record = new PasswordRecord (id, origin, target_origin,
                                             username, password,
                                             username_field, password_field,
                                             timestamp, timestamp);
            store_record (record, follow_up);
            record_modified (record);
        }

        /* Saves a login from another browser, which may or may not be saved already */
        internal void import_login (string? origin,
                                    string? target_origin,
                                    string? username,
                                    string? password,
                                    string? username_field,
                                    string? password_field) {
            queue_query (null, origin, target_origin, username, username_field, password_field, false, null,
                         (object, result) => {
                bool exists = false;

                try {
                    exists = query_finish (result) != null;
                } catch (GLib.Error error) {
                    C.warning ("Failed to query passwords for import: %s", error.message);
                }

                if (exists)
                    update_credentials (origin, target_origin, username, username, password,
                                        username_field, password_field, false, true);
                else
                    store_new_record (origin, target_origin, username, password, username_field, password_field, true);
            }, false);
        }

        /* Saves the password of the account called username, which may or may not be saved already */
        public void save_login (string? origin,
                                string? target_origin,
                                string? username,
                                string? password,
                                string? username_field,
                                string? password_field) {
            update_credentials (origin, target_origin, username, username, password,
                                username_field, password_field, true);
        }

        public void save (string? origin,
                          string? target_origin,
                          string? username,
                          string? new_username,
                          string? password,
                          string? username_field,
                          string? password_field,
                          bool is_new) {
            assert (origin != null);
            assert (target_origin != null);
            assert (password != null);

            if (!is_new) {
                C.debug ("[ ephy-password-manager.vala ] Updating password for (%s, %s, %s, %s, %s)",
                         origin, target_origin, username, username_field, password_field);
                update_credentials (origin, target_origin, username, new_username, password,
                                    username_field, password_field, false);
                return;
            }

            store_new_record (origin, target_origin, username, password, username_field, password_field, false);
        }

        private static void retrieve_record (PasswordQueryData data,
                                             GLib.Task task,
                                             Secret.Retrievable retrievable) {
            retrievable.retrieve_secret.begin (task.get_cancellable (), (object, result) => {
                try {
                    Secret.Value? value = retrievable.retrieve_secret.end (result);
                    if (value != null)
                        add_record (data, retrievable, value);
                } catch (GLib.Error error) {
                    if (should_warn_for_secret_error (error))
                        C.warning ("Failed to retrieve password (is the secret service or secrets portal broken?): %s", error.message);
                }

                if (--data.n_matches == 0) {
                    if (!task.return_error_if_cancelled ())
                        task.return_pointer (data.ref (), GLib.Object.unref);
                }
            });
        }

        private static void add_record (PasswordQueryData data,
                                        Secret.Retrievable retrievable,
                                        Secret.Value value) {
            var attributes = retrievable.get_attributes ();
            unowned string? id = attributes.lookup (ATTRIBUTE_ID);
            unowned string? origin = attributes.lookup (ATTRIBUTE_ORIGIN);
            unowned string? target_origin = attributes.lookup (ATTRIBUTE_TARGET_ORIGIN);
            if (target_origin == null)
                target_origin = origin;
            unowned string? username = attributes.lookup (ATTRIBUTE_USERNAME);
            unowned string? username_field = attributes.lookup (ATTRIBUTE_USERNAME_FIELD);
            unowned string? password_field = attributes.lookup (ATTRIBUTE_PASSWORD_FIELD);
            unowned string? timestamp = attributes.lookup (ATTRIBUTE_SERVER_TIME_MODIFIED);
            uint64 created = retrievable.get_created ();
            uint64 modified = retrievable.get_modified ();

            C.debug ("[ ephy-password-manager.vala ] Found password record (%s, %s, %s, %s, %s, %s)",
                     id, origin, target_origin, username, username_field, password_field);

            if (id == null || id == "" || origin == null || origin == "") {
                C.debug ("[ ephy-password-manager.vala ] Password record is corrupted (missing id or origin), skipping it...");
                return;
            }

            var record = new PasswordRecord (id, origin, target_origin,
                                             username, value.get_text (),
                                             username_field, password_field,
                                             created * 1000,
                                             modified * 1000);
            record.set_server_time_modified (timestamp != null ? (int64) double.parse (timestamp) : 0);
            data.records.prepend (record);
        }

        private static void search (PasswordQueryData data,
                                    GLib.Task task,
                                    GLib.HashTable<string, string> attributes) {
            password_search (get_password_schema (),
                             attributes,
                             Secret.SearchFlags.ALL | Secret.SearchFlags.UNLOCK | Secret.SearchFlags.LOAD_SECRETS,
                             task.get_cancellable (),
                             (object, result) => {
                GLib.List<Secret.Retrievable>? matches = null;
                GLib.Error? search_error = null;

                try {
                    matches = password_search_finish (result);
                } catch (GLib.Error error) {
                    search_error = error;
                }

                if (task.return_error_if_cancelled ())
                    return;

                if (matches == null) {
                    if (search_error != null) {
                        if (should_warn_for_secret_error (search_error))
                            C.warning ("Failed to search secret storage (is the secret service or secrets portal broken?): %s", search_error.message);
                    } else if (data.retry_attributes != null && !data.retried_without_fields) {
                        data.retried_without_fields = true;
                        search (data, task, data.retry_attributes);
                        return;
                    }

                    task.return_pointer (null, null);
                    return;
                }

                data.records = new GLib.List<PasswordRecord> ();
                data.n_matches = matches.length ();

                foreach (unowned Secret.Retrievable retrievable in matches)
                    retrieve_record (data, task, retrievable);
            });
        }

        public void query (string? id,
                           string? origin,
                           string? target_origin,
                           string? username,
                           string? username_field,
                           string? password_field,
                           bool allow_retry_without_fields,
                           GLib.Cancellable? cancellable,
                           [CCode (scope = "async")] owned GLib.AsyncReadyCallback? callback) {
            queue_query (id, origin, target_origin, username, username_field, password_field,
                         allow_retry_without_fields, cancellable, (owned) callback, true);
        }

        /* A query whose answer leads to a write is not dropped when the application quits */
        private void queue_query (string? id,
                                  string? origin,
                                  string? target_origin,
                                  string? username,
                                  string? username_field,
                                  string? password_field,
                                  bool allow_retry_without_fields,
                                  GLib.Cancellable? cancellable,
                                  owned GLib.AsyncReadyCallback? callback,
                                  bool drop_at_quit,
                                  bool follow_up = false) {
            C.debug ("[ ephy-password-manager.vala ] Querying password records for (%s, %s, %s, %s, %s)",
                     id, origin, username, username_field, password_field);

            /* The queue goes on once the caller has had its answer, and asked for what follows from it */
            var task = new GLib.Task (this, cancellable, (object, result) => {
                if (callback != null)
                    callback (object, result);
                secret_queue_done ();
            });
            var data = new PasswordQueryData ();

            if (allow_retry_without_fields && (username_field != null || password_field != null))
                data.retry_attributes = get_attributes_table (id, origin, target_origin, username, null, null, -1);

            var attributes = get_attributes_table (id, origin, target_origin, username,
                                                   username_field, password_field, -1);
            secret_queue_push (() => search (data, task, attributes), drop_at_quit, follow_up);
        }

        public GLib.List<PasswordRecord> query_finish (GLib.AsyncResult result) throws GLib.Error {
            var records = new GLib.List<PasswordRecord> ();
            return_val_if_fail (GLib.Task.is_valid (result, this), records);

            var data = (PasswordQueryData?) ((GLib.Task) result).propagate_pointer ();
            if (data != null)
                records = (owned) data.records;

            return records;
        }

        /* Clears the record, then stores its replacement or completes the task, if any */
        private void forget_record (PasswordRecord record,
                                    PasswordRecord? replacement,
                                    GLib.Task? task,
                                    bool follow_up) {
            var attributes = get_attributes_table (record.id,
                                                   record.get_origin (),
                                                   record.get_target_origin (),
                                                   record.username,
                                                   record.get_username_field (),
                                                   record.get_password_field (),
                                                   -1);

            C.debug ("[ ephy-password-manager.vala ] Forgetting password record (%s, %s, %s, %s, %s, %s)",
                     record.id,
                     record.get_origin (),
                     record.get_target_origin (),
                     record.username,
                     record.get_username_field (),
                     record.get_password_field ());

            secret_queue_push (() => {
                password_clear (get_password_schema (), attributes, null, (object, result) => {
                    try {
                        password_clear_finish (result);
                        if (replacement != null)
                            store_record (replacement, true);
                        if (task != null)
                            task.return_boolean (true);
                    } catch (GLib.Error error) {
                        if (task != null)
                            task.return_error ((owned) error);
                        else if (should_warn_for_secret_error (error))
                            C.warning ("Failed to clear secrets (is the secret service or secrets portal broken?): %s", error.message);
                    }
                    secret_queue_done ();
                });
            }, false, follow_up);

            cache_remove (record.get_origin (), record.username);
        }

        public bool forget_finish (GLib.AsyncResult result) throws GLib.Error {
            return_val_if_fail (GLib.Task.is_valid (result, this), false);

            return ((GLib.Task) result).propagate_boolean ();
        }

        public void forget (string id,
                            GLib.Cancellable? cancellable,
                            [CCode (scope = "async")] owned GLib.AsyncReadyCallback? callback) {
            var task = C.task_new (this, cancellable, (owned) callback);

            /* record-deleted needs the record, so get it before clearing the password */
            queue_query (id, null, null, null, null, null, false, cancellable, (object, result) => {
                GLib.List<PasswordRecord> records;

                try {
                    records = query_finish (result);
                } catch (GLib.Error error) {
                    task.return_error ((owned) error);
                    return;
                }

                /* Since we included ID in our query, this list should always be of length 1.
                 * But older versions of EphyPasswordManager would accidentally create
                 * duplicate records with the same ID, so we have to handle this.
                 */
                if (records.length () > 1) {
                    C.warning ("Deleting unexpected duplicate password records (this likely indicates a bug in EphyPasswordManager)");
                    records = keep_newest ((owned) records, true);
                }

                if (records == null) {
                    task.return_error (new GLib.IOError.NOT_FOUND (_("Password record not found")));
                    return;
                }

                unowned PasswordRecord record = records.data;
                record_deleted (record);
                forget_record (record, null, task, true);
            }, false);
        }

        public void forget_all () {
            /* record-deleted needs the records, so get them before clearing the schema */
            queue_query (null, null, null, null, null, null, false, null, (object, result) => {
                GLib.List<PasswordRecord> records;

                try {
                    records = query_finish (result);
                } catch (GLib.Error error) {
                    if (!error.matches (GLib.IOError.quark (), GLib.IOError.CANCELLED))
                        C.warning ("Failed to query passwords to forget all: %s", error.message);
                    return;
                }

                secret_queue_push (() => {
                    password_clear (get_password_schema (), Secret.attributes_build (get_password_schema ()), null,
                                    (clear_object, clear_result) => {
                        try {
                            password_clear_finish (clear_result);
                        } catch (GLib.Error error) {
                            if (should_warn_for_secret_error (error))
                                C.warning ("Failed to clear secrets (is the secret service or secrets portal broken?): %s", error.message);
                        }
                        secret_queue_done ();
                    });
                }, false, true);

                foreach (unowned PasswordRecord record in records)
                    record_deleted (record);

                cache.remove_all ();
            }, false);
        }
    }
}
