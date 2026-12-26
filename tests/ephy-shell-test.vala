/*
 *  Copyright © 2012 Igalia S.L.
 *
 *  This file is part of Epiphany. GPL-3.0-or-later.
 */

private unowned Ephy.Embed new_tab (Ephy.Window window, Ephy.Embed? previous,
                                    Ephy.NewTabFlags flags = Ephy.NewTabFlags.DONT_SHOW_WINDOW) {
    return Ephy.Shell.get_default ().new_tab (window, previous, flags);
}

private bool is_embed (Ephy.Embed embed) {
    return ((Object) embed) is Ephy.Embed;
}

/* A window for each test of tabs, destroyed afterwards however the test left it */
private Ephy.Window? window;

private void set_up_window (void* fixture) {
    window = new Ephy.Window ();
}

private void tear_down_window (void* fixture) {
    window.destroy ();
    window = null;
}

private void test_ephy_shell_basic_embeds (void* fixture) {
    unowned Ephy.Shell ephy_shell = Ephy.Shell.get_default ();

    assert_true (((Object) window) is Ephy.Window);

    /* Embed should be created. */
    unowned Ephy.Embed embed1 = ephy_shell.new_tab_full (null, /* title */
                                                         null, /* related view */
                                                         window,
                                                         null, /* embed */
                                                         Ephy.NewTabFlags.DONT_SHOW_WINDOW);
    assert_true (is_embed (embed1));

    assert_true (embed1.get_root () == (Gtk.Root) window);

    assert_cmpuint (window.get_children ().length (), CompareOperator.EQ, 1);

    /* Another embed should be created */
    unowned Ephy.Embed embed2 = ephy_shell.new_tab_full (null, /* title */
                                                         null, /* related view */
                                                         window, /* window */
                                                         null, /* embed */
                                                         Ephy.NewTabFlags.DONT_SHOW_WINDOW);
    assert_true (is_embed (embed2));

    /* A second child should exist now. */
    assert_cmpuint (window.get_children ().length (), CompareOperator.EQ, 2);
}

private void test_ephy_shell_parent_windows (void* fixture) {

    /* parent-window provided */
    unowned Ephy.Embed embed = new_tab (window, null);

    assert_true (is_embed (embed));
    assert_true (embed.get_root () == (Gtk.Root) window);
    TestC.object_ref_sink (embed);
    TestC.object_unref (embed);

    /* Another new-window */
    var window2 = new Ephy.Window ();
    embed = new_tab (window2, null);

    /* The parent window should be a completely new one. */
    assert_true (is_embed (embed));
    assert_true (embed.get_root () != (Gtk.Root) window);
    assert_true (embed.get_root () == (Gtk.Root) window2);

    window2.destroy ();
}

private void test_ephy_shell_tab_load (void* fixture) {

    MainLoop loop = TestUtils.setup_ensure_web_views_are_loaded ();

    /* homepage is "about:blank" for now, see embed/ephy-web-view.vala */
    unowned Ephy.Embed embed = new_tab (window, null);
    embed.web_view.load_homepage ();

    assert_true (is_embed (embed));

    TestUtils.ensure_web_views_are_loaded (loop);

    unowned Ephy.WebView view = embed.web_view;
    TestUtils.check_ephy_web_view_address (view, "ephy-about:overview");
    assert_cmpstr (view.typed_address, CompareOperator.EQ, null);

    TestC.object_ref_sink (embed);
    TestC.object_unref (embed);

    loop = TestUtils.setup_ensure_web_views_are_loaded ();

    /* open-page "about:memory" for testing. */
    embed = new_tab (window, null);
    embed.web_view.load_url ("about:memory");

    assert_true (is_embed (embed));

    TestUtils.ensure_web_views_are_loaded (loop);

    TestUtils.check_ephy_embed_address (embed, "ephy-about:memory");
}

private void check_order (Ephy.TabView tab_view, Ephy.Embed[] embeds) {
    for (int i = 0; i < embeds.length; i++)
        assert_cmpint (tab_view.get_page_index (embeds[i]), CompareOperator.EQ, i);
}

private void test_ephy_shell_tab_append (void* fixture) {
    unowned Ephy.TabView tab_view = window.get_tab_view ();

    unowned Ephy.Embed embed1 = new_tab (window, null);
    check_order (tab_view, { embed1 });

    unowned Ephy.Embed embed2 = new_tab (window, embed1);
    check_order (tab_view, { embed1, embed2 });

    unowned Ephy.Embed embed3 = new_tab (window, embed1,
                                         Ephy.NewTabFlags.DONT_SHOW_WINDOW | Ephy.NewTabFlags.APPEND_AFTER);
    check_order (tab_view, { embed1, embed3, embed2 });

    unowned Ephy.Embed embed4 = new_tab (window, embed1,
                                         Ephy.NewTabFlags.DONT_SHOW_WINDOW | Ephy.NewTabFlags.APPEND_LAST);
    check_order (tab_view, { embed1, embed3, embed2, embed4 });

    unowned Ephy.Embed embed5 = new_tab (window, embed3,
                                         Ephy.NewTabFlags.DONT_SHOW_WINDOW | Ephy.NewTabFlags.APPEND_AFTER);
    check_order (tab_view, { embed1, embed3, embed5, embed2, embed4 });
}

private void test_ephy_shell_open_uris_tab_reuse (void* fixture) {
    unowned Ephy.Shell ephy_shell = Ephy.Shell.get_default ();
    unowned Ephy.TabView tab_view = window.get_tab_view ();
    string[] uris1 = { "about:memory" };
    string[] uris2 = { "about:applications" };

    /* 1. Create a tab loading the homepage (overview). */
    MainLoop loop = TestUtils.setup_ensure_web_views_are_loaded ();
    unowned Ephy.Embed embed = new_tab (window, null);
    unowned Ephy.WebView view = embed.web_view;
    view.load_homepage ();
    TestUtils.ensure_web_views_are_loaded (loop);

    assert_cmpint (tab_view.n_pages, CompareOperator.EQ, 1);
    TestUtils.check_ephy_web_view_address (view, "ephy-about:overview");

    /* 2. Open an external URI when the active tab is empty/homepage.
     * This should reuse the existing tab without creating an additional one.
     */
    loop = TestUtils.setup_wait_until_load_is_committed (view);
    ephy_shell.open_uris (uris1, Ephy.StartupMode.NEW_TAB);
    TestUtils.wait_until_load_is_committed (loop);

    assert_cmpint (tab_view.n_pages, CompareOperator.EQ, 1);
    TestUtils.check_ephy_embed_address (embed, "ephy-about:memory");

    /* 3. Open another external URI when the active tab is already loaded with content.
     * This should open a new tab instead of overwriting the current page.
     */
    loop = TestUtils.setup_ensure_web_views_are_loaded ();
    ephy_shell.open_uris (uris2, Ephy.StartupMode.NEW_TAB);
    while (TestUtils.get_web_view_ready_counter () == 0)
        MainContext.default ().iteration (true);
    TestUtils.ensure_web_views_are_loaded (loop);

    assert_cmpint (tab_view.n_pages, CompareOperator.EQ, 2);
}

private unowned Gtk.Widget title_widget_of (Ephy.Window window) {
    return ((Ephy.HeaderBar) window.get_header_bar ()).get_title_widget ();
}

private void test_ephy_shell_open_uris_focus (void* fixture) {
    unowned Ephy.Shell ephy_shell = Ephy.Shell.get_default ();
    string[] uris = { "about:memory" };
    string[] default_uris = { "" };

    /* 1. Open an external URI: focus should be on the web view, NOT the location entry. */
    unowned Ephy.Embed embed = new_tab (window, null);
    MainLoop loop = TestUtils.setup_wait_until_load_is_committed (embed.web_view);
    ephy_shell.open_uris (uris, Ephy.StartupMode.NEW_TAB);
    TestUtils.wait_until_load_is_committed (loop);

    unowned Gtk.Widget focus = ((Gtk.Root) window).get_focus ();
    assert_false (focus.is_ancestor (title_widget_of (window)));

    window.destroy ();

    /* 2. Open a new window without URIs (--new-window): focus SHOULD be on the location entry. */
    ephy_shell.open_uris (default_uris, Ephy.StartupMode.NEW_WINDOW);
    while (MainContext.default ().iteration (false)) {
    }
    unowned Gtk.Window? active = ephy_shell.get_active_window ();
    assert_nonnull ((void*) active);
    unowned Ephy.Window new_window = (Ephy.Window) active;
    focus = ((Gtk.Root) new_window).get_focus ();
    unowned Gtk.Widget title_widget = title_widget_of (new_window);
    assert_true (focus == title_widget || focus.is_ancestor (title_widget));

    new_window.destroy ();
}

/* A download that stays active until the test ends it */
private class StalledDownload {
    public Soup.Server server;
    public Soup.ServerMessage? message;
    public Ephy.Download download;
    public bool ended;

    public StalledDownload () {
        server = (Soup.Server) Object.new (typeof (Soup.Server));
        server.add_handler (null, (server, msg, path, query) => {
            message = msg;
            msg.pause ();
        });
        try {
            server.listen_local (0, Soup.ServerListenOptions.IPV4_ONLY);
        } catch (Error e) {
            assert_no_error (e);
        }

        SList<Uri> uris = server.get_uris ();
        download = new Ephy.Download.for_uri_internal (uris.data.to_string () + "file.bin");
        download.disable_desktop_notification ();
        download.get_webkit_download ().set_destination (
            Path.build_filename (Ephy.file_tmp_dir (), "background-download"));
        download.get_webkit_download ().set_allow_overwrite (true);
        download.completed.connect (() => { ended = true; });
        download.error.connect (() => { ended = true; });
        Ephy.Shell.get_default ().get_downloads_manager ().add_download (download);

        while (message == null)
            MainContext.default ().iteration (true);
    }

    public void succeed () {
        message.set_status (Soup.Status.OK, null);
        unowned Soup.MessageBody body = message.get_response_body ();
        body.append_take ("done".data);
        body.complete ();
        message.unpause ();
    }

    public void fail () {
        server.disconnect ();
    }

    public void wait () {
        while (!ended)
            MainContext.default ().iteration (true);
        Ephy.Shell.get_default ().get_downloads_manager ().remove_download (download);
    }
}

private void wait_until_hidden (Ephy.Window window) {
    while (window.get_visible ())
        MainContext.default ().iteration (true);
}

private Ephy.Window shown_window () {
    var window = new Ephy.Window ();
    MainLoop loop = TestUtils.setup_ensure_web_views_are_loaded ();
    unowned Ephy.Embed embed = new_tab (window, null);
    embed.web_view.load_url ("about:memory");
    TestUtils.ensure_web_views_are_loaded (loop);
    window.present ();
    return window;
}

/* A window on show for each test of downloads; the test closes it */
private void set_up_shown_window (void* fixture) {
    /* A handler lasts for one test case only. This one lets through GLib saying that there is no notification
     * service on the test's bus to tell about the finished download */
    Test.log_set_fatal_handler (TestUtils.log_fatal_func);
    window = shown_window ();
}

private void tear_down_shown_window (void* fixture) {
    window = null;
}

private void test_ephy_shell_background_download (bool succeed, bool quit) {
    unowned Ephy.Shell shell = Ephy.Shell.get_default ();
    var window2 = quit ? shown_window () : null;
    var stalled = new StalledDownload ();

    if (quit)
        shell.try_quit ();
    else
        ((Gtk.Window) window).close ();

    wait_until_hidden (window);
    if (window2 != null)
        wait_until_hidden (window2);
    assert_cmpuint (shell.get_n_windows (), CompareOperator.EQ, quit ? 2 : 1);

    if (succeed)
        stalled.succeed ();
    else
        stalled.fail ();
    stalled.wait ();

    assert_cmpuint (shell.get_n_windows (), CompareOperator.EQ, 0);
}

private void test_ephy_shell_background_download_succeeds (void* fixture) {
    test_ephy_shell_background_download (true, false);
}

private void test_ephy_shell_background_download_fails (void* fixture) {
    test_ephy_shell_background_download (false, false);
}

private void test_ephy_shell_background_download_quit (void* fixture) {
    test_ephy_shell_background_download (true, true);
}

private void test_ephy_shell_background_download_quit_fails (void* fixture) {
    test_ephy_shell_background_download (false, true);
}

private void test_ephy_shell_tab_no_history () {
    /* TODO: BackForwardList */
}

int main (string[] args) {
    /* Disable AC mode for tests because CI doesn't support it. */
    Environment.set_variable ("WEBKIT_DISABLE_COMPOSITING_MODE", "1", false);

    Environment.set_variable ("GSETTINGS_BACKEND", "memory", true);
    Environment.set_variable ("NO_AT_BRIDGE", "1", true);
    Environment.set_variable ("GTK_A11Y", "none", true);

    TestBus.up ();
    unowned string[] argv = args;
    Gtk.test_init (ref argv);

    Test.log_set_fatal_handler (TestUtils.log_fatal_func);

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

    /* No "Set as Default Browser?" over the windows these tests close */
    Ephy.settings_get (Prefs.EPHY_PREFS_SCHEMA).set_boolean (Prefs.EPHY_PREFS_ASK_FOR_DEFAULT, false);

    Ephy.Shell._create_instance (Ephy.EmbedShellMode.TEST);
    try {
        Ephy.Shell.get_default ().register (null);
    } catch (Error e) {
    }

    Test.add_func ("/src/ephy-shell/tab_no_history", test_ephy_shell_tab_no_history);

    var windows = new TestSuite ("shell-window");
    Fixtures.add (windows, "basic_embeds", set_up_window, test_ephy_shell_basic_embeds, tear_down_window);
    Fixtures.add (windows, "parent_windows", set_up_window, test_ephy_shell_parent_windows, tear_down_window);
    Fixtures.add (windows, "tab_load", set_up_window, test_ephy_shell_tab_load, tear_down_window);
    Fixtures.add (windows, "tab_append", set_up_window, test_ephy_shell_tab_append, tear_down_window);
    Fixtures.add (windows, "open_uris_tab_reuse", set_up_window, test_ephy_shell_open_uris_tab_reuse, tear_down_window);
    Fixtures.add (windows, "open_uris_focus", set_up_window, test_ephy_shell_open_uris_focus, tear_down_window);
    TestSuite.get_root ().add_suite ((owned) windows);

    /* These close every window, so they come last */

    var downloads = new TestSuite ("shell-background-download");
    Fixtures.add (downloads, "succeeds", set_up_shown_window, test_ephy_shell_background_download_succeeds,
                  tear_down_shown_window);
    Fixtures.add (downloads, "fails", set_up_shown_window, test_ephy_shell_background_download_fails,
                  tear_down_shown_window);
    Fixtures.add (downloads, "quit", set_up_shown_window, test_ephy_shell_background_download_quit,
                  tear_down_shown_window);
    Fixtures.add (downloads, "quit_fails", set_up_shown_window, test_ephy_shell_background_download_quit_fails,
                  tear_down_shown_window);
    TestSuite.get_root ().add_suite ((owned) downloads);

    int ret = Test.run ();

    TestC.object_unref ((void*) Ephy.Shell.get_default ());
    Ephy.file_helpers_shutdown ();
    TestBus.down ();

    return ret;
}
