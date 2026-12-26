/*
 *  This file is part of Epiphany. GPL-3.0-or-later.
 */

/* What the tests of windows and dialogs share: a throwaway profile with a keyring file, a shell, and ways to find
 * widgets and wait for them. */

namespace Ui {

    public delegate bool Condition ();

    /* The test's own temporary directory */
    public string directory;

    public void spin (uint milliseconds) {
        var loop = new MainLoop ();
        Timeout.add (milliseconds, () => {
            loop.quit ();
            return Source.REMOVE;
        });
        loop.run ();
    }

    /* Runs the main loop until @condition holds, and fails the test when it never does */
    public void wait_until (Condition condition, string what) {
        for (int i = 0; i < 2400; i++) {
            if (condition ())
                return;
            spin (25);
        }
        error ("Timed out waiting for %s", what);
    }

    private void collect (Gtk.Widget widget, Type type, GenericArray<unowned Gtk.Widget> found) {
        if (widget.get_type ().is_a (type))
            found.add (widget);
        for (unowned Gtk.Widget? child = widget.get_first_child (); child != null; child = child.get_next_sibling ())
            collect (child, type, found);
    }

    public GenericArray<unowned Gtk.Widget> all (Gtk.Widget widget, Type type) {
        var found = new GenericArray<unowned Gtk.Widget> ();
        collect (widget, type, found);
        return found;
    }

    public unowned Gtk.Widget? find (Gtk.Widget widget, Type type) {
        var found = all (widget, type);
        return found.length > 0 ? found[0] : null;
    }

    private string plain (string? text) {
        return text == null ? "" : text.replace ("_", "");
    }

    /* The preference row titled @title, mnemonic marks aside */
    public unowned Adw.PreferencesRow? find_row (Gtk.Widget widget, string title) {
        var found_1 = all (widget, typeof (Adw.PreferencesRow));
        foreach (unowned Gtk.Widget child in found_1.data) {
            unowned Adw.PreferencesRow row = (Adw.PreferencesRow) child;
            if (plain (row.title) == title)
                return row;
        }
        return null;
    }

    public unowned Adw.PreferencesRow row (Gtk.Widget widget, string title) {
        wait_until (() => find_row (widget, title) != null, "a row titled " + title);
        return find_row (widget, title);
    }

    public unowned Gtk.Button? find_button (Gtk.Widget widget, string label) {
        var found_2 = all (widget, typeof (Gtk.Button));
        foreach (unowned Gtk.Widget child in found_2.data) {
            unowned Gtk.Button button = (Gtk.Button) child;
            unowned Adw.ButtonContent? content = button.child as Adw.ButtonContent;
            if (plain (button.label) == label || plain (button.tooltip_text) == label ||
                (content != null && plain (content.label) == label))
                return button;
        }
        return null;
    }

    public unowned Gtk.Button button (Gtk.Widget widget, string label) {
        wait_until (() => find_button (widget, label) != null, "a button labelled " + label);
        return find_button (widget, label);
    }

    public bool has_label (Gtk.Widget widget, string text) {
        var found_3 = all (widget, typeof (Gtk.Label));
        foreach (unowned Gtk.Widget child in found_3.data) {
            if (((Gtk.Label) child).label.contains (text))
                return true;
        }
        return false;
    }

    /* The first window of @type, the application's or any dialog's */
    public Gtk.Window? toplevel (Type type) {
        var windows = Gtk.Window.get_toplevels ();
        for (uint i = 0; i < windows.get_n_items (); i++) {
            var window = (Gtk.Window) windows.get_item (i);
            if (window.get_type ().is_a (type) && window.visible)
                return window;
        }
        return null;
    }

    /* A dialog @window shows, of @type, waiting for it to be there */
    public unowned Gtk.Widget dialog (Gtk.Window window, Type type) {
        wait_until (() => find (window, type) != null, "a " + type.name ());
        return find (window, type);
    }

    /* The question being asked, waiting for it to be there */
    public Gtk.Dialog question () {
        wait_until (() => toplevel (typeof (Granite.MessageDialog)) != null, "a question");
        return (Gtk.Dialog) toplevel (typeof (Granite.MessageDialog));
    }

    /* Activates a prefixed action of a window, such as "win.find" */
    public void act (Gtk.Widget widget, string action, Variant? parameter = null) {
        if (!widget.activate_action_variant (action, parameter))
            error ("No action %s", action);
    }

    public Ephy.Window new_window () {
        var window = new Ephy.Window ();
        Ephy.Shell.get_default ().new_tab (window, null, (Ephy.NewTabFlags) 0);
        window.set_default_size (1100, 750);
        window.present ();
        spin (200);
        return window;
    }

    /* Returns whether there is a display to test on: a test without one is skipped */
    public bool init (ref unowned string[] argv, string name) {
        try {
            directory = DirUtils.make_tmp (name + "-XXXXXX");
        } catch (FileError e) {
            error ("%s", e.message);
        }

        Environment.set_variable ("GSETTINGS_BACKEND", "memory", true);
        Environment.set_variable ("SECRET_BACKEND", "file", true);
        Environment.set_variable ("SECRET_FILE_TEST_PATH", Path.build_filename (directory, "keyring"), true);
        Environment.set_variable ("SECRET_FILE_TEST_PASSWORD", "test", true);
        Environment.set_variable ("WEBKIT_DISABLE_COMPOSITING_MODE", "1", false);
        Environment.set_variable ("HOME", directory, true);
        Environment.set_variable ("XDG_DATA_HOME", directory, true);
        Environment.set_variable ("XDG_CONFIG_HOME", directory, true);
        Environment.set_variable ("XDG_CACHE_HOME", directory, true);
        Environment.set_variable ("XDG_DOWNLOAD_DIR", directory, true);

        if (Environment.get_variable ("DISPLAY") == null && Environment.get_variable ("WAYLAND_DISPLAY") == null)
            return false;

        TestBus.up ();
        Gtk.test_init (ref argv);
        Log.set_always_fatal (LogLevelFlags.LEVEL_CRITICAL | LogLevelFlags.LEVEL_ERROR);
        Ephy.debug_init ();
        return true;
    }

    public void start_shell (Ephy.EmbedShellMode mode = Ephy.EmbedShellMode.BROWSER) {
        try {
            if (!Ephy.file_helpers_init (Path.build_filename (directory, "profile"), Ephy.FileHelpersFlags.ENSURE_EXISTS))
                error ("No profile");
        } catch (Error e) {
            assert_no_error (e);
        }
        Ephy.Shell._create_instance (mode);
        Ephy.Shell.get_default ().set_flags (ApplicationFlags.NON_UNIQUE);
        try {
            Ephy.Shell.get_default ().register (null);
        } catch (Error e) {
            assert_no_error (e);
        }

        Ephy.settings_get (Prefs.EPHY_PREFS_WEB_SCHEMA).set_boolean (Prefs.EPHY_PREFS_WEB_ENABLE_ADBLOCK, false);
        string[] no_filters = {};
        Ephy.settings_get (Prefs.EPHY_PREFS_SCHEMA).set_strv (Prefs.EPHY_PREFS_CONTENT_FILTERS, no_filters);
        Ephy.settings_get (Prefs.EPHY_PREFS_SCHEMA).set_boolean (Prefs.EPHY_PREFS_ASK_FOR_DEFAULT, false);

        Ephy.EmbedShell.get_default ().get_web_context ().initialize_web_process_extensions.connect_after ((context) => {
            context.set_web_process_extensions_directory (Config.BUILD_ROOT + "/embed/web-process-extension");
        });
    }

    /* Closes what a test left open, so that the next one starts from a new window */
    public void close_windows () {
        var windows = Gtk.Window.list_toplevels ();
        foreach (unowned Gtk.Widget toplevel in windows)
            ((Gtk.Window) toplevel).destroy ();
        spin (200);
    }

    /* Leaves without tearing down the shell and its web processes, which now and then hangs */
    public void finish (int result) {
        Ephy.file_helpers_shutdown ();
        try {
            Ephy.file_delete_dir_recursively (directory);
        } catch (Error e) {
        }
        TestBus.down ();
        TestC.fflush (null);
        TestC.flush_coverage ();
        TestC.exit_now (result);
    }
}
