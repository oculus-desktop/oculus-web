/*
 *  This file is part of Epiphany. GPL-3.0-or-later.
 */

/* What tests share to set up and tear down: a bus of their own, fixture cases and temporary folders */

namespace TestBus {
    private TestDBus? bus = null;

    /* A private session bus, doubling as the system bus, so that nothing reaches a real one. Call it before GTK is
     * initialised: GTestDBus clears the display and the runtime folder along with the bus address. */
    public void up () {
        string[] keep = { "DISPLAY", "WAYLAND_DISPLAY", "XDG_RUNTIME_DIR" };
        string?[] saved = {};
        foreach (unowned string name in keep)
            saved += Environment.get_variable (name);

        bus = new TestDBus (TestDBusFlags.NONE);
        bus.up ();

        for (int i = 0; i < keep.length; i++) {
            if (saved[i] != null)
                Environment.set_variable (keep[i], saved[i], true);
        }
        Environment.set_variable ("DBUS_SYSTEM_BUS_ADDRESS", bus.get_bus_address (), true);
    }

    public void down () {
        /* The shared connections would end the process when the bus goes */
        try {
            Bus.get_sync (BusType.SESSION).exit_on_close = false;
            Bus.get_sync (BusType.SYSTEM).exit_on_close = false;
        } catch (IOError e) {
            error ("%s", e.message);
        }
        bus.stop ();
    }
}

namespace Fixtures {
    public void add (TestSuite suite, string name, TestFixtureFunc set_up, TestFixtureFunc body,
                     TestFixtureFunc tear_down) {
        suite.add (new TestCase (name, set_up, body, tear_down));
    }

    public string make_dir (string name) {
        try {
            return DirUtils.make_tmp (name + "-XXXXXX");
        } catch (FileError e) {
            error ("%s", e.message);
        }
    }

    public void remove_tree (string path) {
        if (FileUtils.test (path, FileTest.IS_DIR) && !FileUtils.test (path, FileTest.IS_SYMLINK)) {
            try {
                var dir = Dir.open (path);
                unowned string? name;
                while ((name = dir.read_name ()) != null)
                    remove_tree (Path.build_filename (path, name));
            } catch (FileError e) {
                error ("%s", e.message);
            }
        }
        FileUtils.remove (path);
    }
}
