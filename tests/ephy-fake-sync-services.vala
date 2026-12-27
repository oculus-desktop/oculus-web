/*
 *  This file is part of Oculus Web. GPL-3.0-or-later.
 */

/* Stand-ins for Mauborgne and for the keyring's sync service, on the test's private bus. Every login is made up. */

[DBus (name = "io.github.jhaygood86.mauborgne.Credentials1.Error")]
public errordomain FakeMauborgneError {
    DENIED,
    UNAVAILABLE,
    INVALID,
    BUSY,
    NOT_SUPPORTED,
    LOCKED
}

public struct FakeLogin {
    public string id;
    public string site;
    public string username;
    public string password;
}

/* Runs the main loop until @condition holds, and fails the test when it never does */
public delegate bool FakeCondition ();

public void fake_wait (FakeCondition condition, string what) {
    int64 end = get_monotonic_time () + 20 * TimeSpan.SECOND;
    while (!condition ()) {
        if (get_monotonic_time () > end)
            error ("Timed out waiting for %s", what);
        if (!MainContext.default ().iteration (false))
            Thread.usleep (2000);
    }
}

public void fake_spin (uint milliseconds) {
    int64 end = get_monotonic_time () + milliseconds * 1000;
    fake_wait (() => get_monotonic_time () >= end, "the time to pass");
}

[DBus (name = "io.github.jhaygood86.mauborgne.Credentials1")]
public class FakeMauborgne : Object {
    private FakeItems items = new FakeItems ();
    private uint next_id;
    private DBusConnection connection;
    private uint registration;
    private uint owner;
    private bool has_name;

    /* What it was asked, in order */
    internal GenericArray<string> calls = new GenericArray<string> ();
    /* Thrown by the next calls of this method, this many times */
    internal HashTable<string, int> fail_times = new HashTable<string, int> (str_hash, str_equal);
    internal HashTable<string, int> fail_with = new HashTable<string, int> (str_hash, str_equal);

    public signal void changed (string[] ids);

    [DBus (visible = false)]
    public void up () {
        try {
            /* A connection of its own, so that a second one is a restarted Mauborgne */
            connection = new DBusConnection.for_address_sync (
                Environment.get_variable ("DBUS_SESSION_BUS_ADDRESS"),
                DBusConnectionFlags.AUTHENTICATION_CLIENT | DBusConnectionFlags.MESSAGE_BUS_CONNECTION);
            connection.exit_on_close = false;
            registration = connection.register_object ("/io/github/jhaygood86/mauborgne/Credentials", this);
        } catch (Error e) {
            error ("%s", e.message);
        }
        has_name = false;
        owner = Bus.own_name_on_connection (connection, "io.github.jhaygood86.mauborgne.Credentials",
                                            BusNameOwnerFlags.NONE, () => { has_name = true; });
        fake_wait (() => has_name, "Mauborgne's name");
    }

    [DBus (visible = false)]
    public void down () {
        if (owner == 0)
            return;
        connection.unregister_object (registration);
        Bus.unown_name (owner);
        owner = 0;
        connection.close.begin ();
        fake_spin (100);
    }

    [DBus (visible = false)]
    public void add (string site, string username, string password) {
        items.add ({ "item%u".printf (++next_id), site, username, password });
    }

    /* As a change made in Mauborgne itself */
    [DBus (visible = false)]
    public void edit (string username, string new_username, string password) {
        foreach (unowned FakeItems.Item item in items.all.data) {
            if (item.login.username == username) {
                item.login.username = new_username;
                item.login.password = password;
            }
        }
        notify_change ();
    }

    [DBus (visible = false)]
    public void remove (string username) {
        for (int i = (int) items.all.length - 1; i >= 0; i--) {
            if (items.all[i].login.username == username)
                items.all.remove_index (i);
        }
        notify_change ();
    }

    [DBus (visible = false)]
    public void clear () {
        items.all = new GenericArray<FakeItems.Item> ();
    }

    [DBus (visible = false)]
    public void notify_change () {
        changed ({});
    }

    [DBus (visible = false)]
    public string? password_of (string username) {
        foreach (unowned FakeItems.Item item in items.all.data) {
            if (item.login.username == username)
                return item.login.password;
        }
        return null;
    }

    [DBus (visible = false)]
    public uint count () {
        return items.all.length;
    }

    [DBus (visible = false)]
    public uint asked (string method) {
        uint n = 0;
        foreach (unowned string call in calls.data) {
            if (call == method)
                n++;
        }
        return n;
    }

    [DBus (visible = false)]
    public void fail (string method, FakeMauborgneError code, int times = 1) {
        fail_times.replace (method, times);
        fail_with.replace (method, code.code);
    }

    private void called (string method) throws FakeMauborgneError {
        calls.add (method);
        int times = fail_times.lookup (method);
        if (times == 0)
            return;
        fail_times.replace (method, times - 1);

        switch (fail_with.lookup (method)) {
        case FakeMauborgneError.DENIED:
            throw new FakeMauborgneError.DENIED ("no");
        case FakeMauborgneError.BUSY:
            throw new FakeMauborgneError.BUSY ("later");
        case FakeMauborgneError.NOT_SUPPORTED:
            throw new FakeMauborgneError.NOT_SUPPORTED ("cannot");
        case FakeMauborgneError.INVALID:
            throw new FakeMauborgneError.INVALID ("not that");
        case FakeMauborgneError.LOCKED:
            throw new FakeMauborgneError.LOCKED ("not unlocked");
        default:
            throw new FakeMauborgneError.UNAVAILABLE ("away");
        }
    }

    public FakeLogin[] list_all () throws Error {
        called ("ListAll");
        FakeLogin[] logins = {};
        foreach (unowned FakeItems.Item item in items.all.data)
            logins += item.login;
        return logins;
    }

    public string save (string site, string username, string password) throws Error {
        called ("Save");
        foreach (unowned FakeItems.Item item in items.all.data) {
            if (item.login.site == site && item.login.username == username) {
                bool differs = item.login.password != password;
                item.login.password = password;
                if (differs)
                    notify_change ();
                return item.login.id;
            }
        }
        add (site, username, password);
        notify_change ();
        return "item%u".printf (next_id);
    }

    public string[] request_access (string[] rights) throws Error {
        called ("RequestAccess");
        return rights;
    }

    public string get_cloud_backup_status () throws Error {
        called ("GetCloudBackupStatus");
        return "on";
    }
}

/* A list of logins that can be changed in place */
public class FakeItems {
    public class Item {
        public FakeLogin login;
    }

    public GenericArray<Item> all = new GenericArray<Item> ();

    public void add (FakeLogin login) {
        var item = new Item ();
        item.login = login;
        all.add (item);
    }
}

[DBus (name = "com.oculusdesktop.KeyringCloudSync1")]
public class FakeCloudSync : Object {
    private DBusConnection connection;
    private uint registration;
    private uint owner;
    private bool has_name;

    internal bool on;
    internal int offers;
    internal int changes;
    internal string parent_window = "";
    /* SetEnabled fails, as when the person cancels */
    internal bool cancel;

    [DBus (name = "Enabled")]
    public bool enabled { get { return on; } }

    [DBus (visible = false)]
    public void up () {
        try {
            connection = Bus.get_sync (BusType.SESSION);
            registration = connection.register_object ("/com/oculusdesktop/KeyringCloudSync", this);
        } catch (Error e) {
            error ("%s", e.message);
        }
        has_name = false;
        owner = Bus.own_name_on_connection (connection, "com.oculusdesktop.KeyringCloudSync", BusNameOwnerFlags.NONE,
                                            () => { has_name = true; });
        fake_wait (() => has_name, "the sync service's name");
    }

    [DBus (visible = false)]
    public void down () {
        if (owner == 0)
            return;
        connection.unregister_object (registration);
        Bus.unown_name (owner);
        owner = 0;
        fake_spin (100);
    }

    /* As turning it on or off anywhere */
    [DBus (visible = false)]
    public void change (bool value) {
        on = value;
        var changed = new VariantBuilder (VariantType.VARDICT);
        changed.add ("{sv}", "Enabled", new Variant.boolean (value));
        try {
            connection.emit_signal (null, "/com/oculusdesktop/KeyringCloudSync", "org.freedesktop.DBus.Properties",
                                    "PropertiesChanged",
                                    new Variant ("(s@a{sv}@as)", "com.oculusdesktop.KeyringCloudSync1", changed.end (),
                                                 new Variant.strv ({})));
        } catch (Error e) {
            error ("%s", e.message);
        }
    }

    public bool offer (string parent_window) throws Error {
        offers++;
        this.parent_window = parent_window;
        return false;
    }

    public bool set_enabled (bool value, string parent_window) throws Error {
        changes++;
        this.parent_window = parent_window;
        if (cancel)
            return false;
        change (value);
        return true;
    }
}
