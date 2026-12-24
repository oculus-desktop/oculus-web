/*
 *  Copyright © 2012 Igalia S.L.
 *
 *  This file is part of Epiphany. GPL-3.0-or-later.
 */

/* Not run: see meson.build */

private const string SESSION_DATA =
    "<?xml version=\"1.0\"?>" +
    "<session>" +
    "<window x=\"94\" y=\"48\" width=\"1132\" height=\"684\" active-tab=\"0\" role=\"oculus-web-window-67c6e8a5\">" +
    "<embed url=\"about:memory\" title=\"Memory usage\"/>" +
    "</window>" +
    "</session>";

private const string SESSION_DATA_MANY_WINDOWS =
    "<?xml version=\"1.0\"?>" +
    "<session>" +
    "<window x=\"100\" y=\"26\" width=\"1067\" height=\"740\" active-tab=\"0\" role=\"oculus-web-window-7da420dd\">" +
    "<embed url=\"about:memory\" title=\"Oculus Web\"/>" +
    "</window>" +
    "<window x=\"73\" y=\"26\" width=\"1067\" height=\"740\" active-tab=\"0\" role=\"oculus-web-window-1261c786\">" +
    "<embed url=\"about:config\" title=\"Oculus Web\"/>" +
    "</window>" +
    "</session>";

private bool load_session_from_string (Ephy.Session session, string data) {
    var loop = new MainLoop ();
    var stream = new MemoryInputStream.from_data (data.data);
    bool retval = false;

    session.load_from_stream.begin (stream, null, (object, result) => {
        try {
            retval = session.load_from_stream.end (result);
        } catch (Error e) {
            retval = false;
        }
        loop.quit ();
    });
    loop.run ();

    return retval;
}

private void set_delayed_loading (bool delayed) {
    Ephy.settings_get (Prefs.EPHY_PREFS_SCHEMA).set_boolean (Prefs.EPHY_PREFS_RESTORE_SESSION_DELAYING_LOADS, delayed);
}

private unowned List<Gtk.Window> get_windows () {
    return Ephy.Shell.get_default ().get_windows ();
}

private void check_active_children () {
    foreach (unowned Gtk.Window window in get_windows ()) {
        unowned Ephy.Embed? embed = ((Ephy.EmbedContainer) window).active_child;
        assert_nonnull ((void*) embed);
        assert_nonnull ((void*) embed.web_view);
    }
}

private void test_ephy_session_load () {
    set_delayed_loading (false);

    unowned Ephy.Session session = Ephy.Shell.get_default ().get_session ();
    assert_nonnull ((void*) session);

    MainLoop loop = TestUtils.setup_ensure_web_views_are_loaded ();

    assert_true (load_session_from_string (session, SESSION_DATA));

    TestUtils.ensure_web_views_are_loaded (loop);

    assert_nonnull ((void*) get_windows ());
    assert_cmpuint (get_windows ().length (), CompareOperator.EQ, 1);

    unowned Ephy.Embed? embed = ((Ephy.EmbedContainer) get_windows ().data).active_child;
    assert_nonnull ((void*) embed);
    assert_nonnull ((void*) embed.web_view);
    TestUtils.check_ephy_web_view_address (embed.web_view, "ephy-about:memory");

    session.clear ();

    set_delayed_loading (true);
}

private void test_ephy_session_clear () {
    set_delayed_loading (false);

    unowned Ephy.Session session = Ephy.Shell.get_default ().get_session ();

    MainLoop loop = TestUtils.setup_ensure_web_views_are_loaded ();

    load_session_from_string (session, SESSION_DATA_MANY_WINDOWS);

    TestUtils.ensure_web_views_are_loaded (loop);

    get_windows ().data.destroy ();

    session.clear ();

    assert_null ((void*) get_windows ());
    assert_false (session.can_undo_tab_closed);
}

/* The load-empty-session case of the C test was compiled out (it needs fixing, bug #707220) and is not registered:
 * loading "" should fail and then give one window on ephy-about:overview. */

private void load_many_windows () {
    MainLoop loop = TestUtils.setup_ensure_web_views_are_loaded ();

    assert_true (load_session_from_string (Ephy.Shell.get_default ().get_session (), SESSION_DATA_MANY_WINDOWS));
    assert_cmpuint (TestUtils.get_web_view_ready_counter (), CompareOperator.GE, 0);
    assert_cmpuint (TestUtils.get_web_view_ready_counter (), CompareOperator.LE, 2);

    TestUtils.ensure_web_views_are_loaded (loop);

    assert_nonnull ((void*) get_windows ());
    assert_cmpuint (get_windows ().length (), CompareOperator.EQ, 2);

    check_active_children ();
}

private void test_ephy_session_load_many_windows () {
    set_delayed_loading (false);

    unowned Ephy.Session session = Ephy.Shell.get_default ().get_session ();
    assert_nonnull ((void*) session);

    load_many_windows ();

    set_delayed_loading (true);
    session.clear ();
}

private void process_events () {
    while (MainContext.default ().iteration (false)) {
    }
}

private void open_uris_after_loading_session (string[] uris, int final_num_windows) {
    set_delayed_loading (false);

    unowned Ephy.Session session = Ephy.Shell.get_default ().get_session ();
    assert_nonnull ((void*) session);

    load_many_windows ();

    /* Causing a session load here should not create new windows, since we
     * already have some.
     */
    session.save ();

    session.resume.begin (null);

    /* Ensure the queue is processed. */
    process_events ();

    assert_nonnull ((void*) get_windows ());
    assert_cmpuint (get_windows ().length (), CompareOperator.EQ, 2);

    /* We should still have only 2 windows after the session load
     * command - it should bail after noticing there are windows
     * already.
     */
    Ephy.Shell.get_default ().open_uris (uris, 0);

    process_events ();

    /* We should still have 2 windows here, since the new URI should be
     * in a new tab of an existing window.
     */
    assert_nonnull ((void*) get_windows ());
    assert_cmpuint (get_windows ().length (), CompareOperator.EQ, final_num_windows);

    set_delayed_loading (true);
    session.clear ();
}

private void test_ephy_session_open_uri_after_loading_session () {
    string[] uris = { "ephy-about:memory" };

    open_uris_after_loading_session (uris, 2);
}

private void test_ephy_session_open_empty_uri_forces_new_window () {
    string[] uris = { "" };

    open_uris_after_loading_session (uris, 3);
}

int main (string[] args) {
    Environment.set_variable ("GSETTINGS_BACKEND", "memory", true);

    unowned string[] argv = args;
    Gtk.test_init (ref argv);

    Ephy.debug_init ();

    try {
        if (!Ephy.file_helpers_init (null, Ephy.FileHelpersFlags.TESTING_MODE | Ephy.FileHelpersFlags.ENSURE_EXISTS)) {
            debug ("Something wrong happened with ephy_file_helpers_init()");
            return -1;
        }
    } catch (Error e) {
        debug ("Something wrong happened with ephy_file_helpers_init()");
        return -1;
    }

    Ephy.Shell._create_instance (Ephy.EmbedShellMode.TEST);
    assert_nonnull ((void*) Ephy.Shell.get_default ());

    try {
        Ephy.Shell.get_default ().register (null);
    } catch (Error e) {
    }

    Test.add_func ("/src/ephy-session/load", test_ephy_session_load);
    Test.add_func ("/src/ephy-session/clear", test_ephy_session_clear);
    Test.add_func ("/src/ephy-session/load-many-windows", test_ephy_session_load_many_windows);
    Test.add_func ("/src/ephy-session/open-uri-after-loading_session", test_ephy_session_open_uri_after_loading_session);
    Test.add_func ("/src/ephy-session/open-empty-uri-forces-new-window",
                   test_ephy_session_open_empty_uri_forces_new_window);

    int ret = Test.run ();

    TestC.object_unref ((void*) Ephy.Shell.get_default ());
    Ephy.file_helpers_shutdown ();

    return ret;
}
