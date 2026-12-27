/*
 *  This file is part of Oculus Web. GPL-3.0-or-later.
 */

/* Starting up as on Oculus Desktop. A program of its own: the other shell tests run as on any other desktop. */

private void test_system_stylesheet () {
    // The system's stylesheet, not libadwaita's empty one, so that it follows the person's accent color and theme
    assert_cmpstr (Gtk.Settings.get_default ().gtk_theme_name, CompareOperator.NE, "Adwaita-empty");
}

int main (string[] args) {
    Environment.set_variable ("WEBKIT_DISABLE_COMPOSITING_MODE", "1", false);
    Environment.set_variable ("GSETTINGS_BACKEND", "memory", true);
    Environment.set_variable ("NO_AT_BRIDGE", "1", true);
    Environment.set_variable ("GTK_A11Y", "none", true);
    Environment.set_variable ("XDG_CURRENT_DESKTOP", "Pantheon", true);

    TestBus.up ();
    unowned string[] argv = args;
    Gtk.test_init (ref argv);
    Test.log_set_fatal_handler (TestUtils.log_fatal_func);
    Ephy.debug_init ();

    try {
        assert_true (Ephy.file_helpers_init (null, Ephy.FileHelpersFlags.TESTING_MODE | Ephy.FileHelpersFlags.ENSURE_EXISTS));
        Ephy.Shell._create_instance (Ephy.EmbedShellMode.TEST);
        Ephy.Shell.get_default ().register (null);
    } catch (Error e) {
        error (e.message);
    }

    Test.add_func ("/src/ephy-shell/system_stylesheet", test_system_stylesheet);
    var result = Test.run ();

    Ephy.file_helpers_shutdown ();
    TestBus.down ();
    return result;
}
