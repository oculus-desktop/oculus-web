/*
 *  Copyright © 2012 Igalia S.L.
 *
 *  This file is part of Epiphany. GPL-3.0-or-later.
 */

private const string HTML_STRING = "testing-ephy-web-view";
private const uint SERVER_PORT = 12321;

private void server_callback (Soup.Server server, Soup.ServerMessage msg, string path,
                              HashTable<string, string>? query) {
    unowned Soup.MessageHeaders response_headers = msg.get_response_headers ();
    unowned Soup.MessageBody response_body = msg.get_response_body ();

    if (path == "/redirect") {
        msg.set_status (Soup.Status.MOVED_PERMANENTLY, null);
        response_headers.append ("Location", "/redirect-result");
    } else {
        msg.set_status (Soup.Status.OK, null);
    }

    response_body.append_take (HTML_STRING.data);

    response_body.complete ();
}

private struct URLTest {
    unowned string url;
    unowned string expected_url;
}

private const URLTest[] TEST_LOAD_URL = {
    /* This will load the server unavailable error page unless you have a
     * local server in port 80 */
    /* { "localhost", "https://localhost/" }, */
    /* { "127.0.0.1", "https://127.0.0.1/" }, */

    /* Require internet */

    { "http://127.0.0.1:12321", "http://127.0.0.1:12321/" },
    { "http://127.0.0.1:12321/path", "http://127.0.0.1:12321/path" },

    /* port is SERVER_PORT */
    { "http://localhost:12321", "http://localhost:12321/" },

    /* FAIL: { "gnome.org:80", "https://www.gnome.org/" }, */

    /* Queries */
    { "http://localhost:12321/?key=value", "http://localhost:12321/?key=value" },
    { "http://localhost:12321/?key=value:sub-value", "http://localhost:12321/?key=value:sub-value" },
    { "http://localhost:12321/?key=value&key2=value2", "http://localhost:12321/?key=value&key2=value2" },
    { "http://localhost:12321/?key=value&key2=", "http://localhost:12321/?key=value&key2=" },

    /* Other HTTP status */
    { "http://localhost:12321/redirect", "http://localhost:12321/redirect-result" }

    /* { "about:memory", "ephy-about:memory" }, */
    /* { "about:applications", "ephy-about:applications" }, */
    /* { "about:memory", "ephy-about:memory" }, */
};

private Ephy.WebView new_web_view () {
    return (Ephy.WebView) Ephy.WebView.new_view ();
}

/* A view of its own for each test that starts with one */
private Ephy.WebView? fixture_view;

private void set_up_view (void* fixture) {
    fixture_view = new_web_view ();
}

private void tear_down_view (void* fixture) {
    fixture_view = null;
}

/* Tests that EphyWebView is successfully loading the given URL. */
private void test_ephy_web_view_load_url () {
    for (int i = 0; i < TEST_LOAD_URL.length; i++) {
        unowned URLTest test = TEST_LOAD_URL[i];
        var window = new Gtk.Window ();

        var view = new_web_view ();
        window.set_child (view);
        var loop = new MainLoop ();

        view.load_url (test.url);

        Test.message ("[%s] \t-> %s", test.url, test.expected_url);

        ulong id = view.load_changed.connect ((web_view, load_event) => {
            if (load_event != WebKit.LoadEvent.FINISHED)
                return;

            assert_nonnull ((void*) test.expected_url);
            assert_cmpstr (web_view.get_uri (), CompareOperator.EQ, test.expected_url);

            loop.quit ();
        });

        loop.run ();
        view.disconnect (id);
        TestC.object_unref ((void*) window);
    }
}

private struct RegexTest {
    unowned string url;
    bool match;
}

/* Formal, correct, URLs should be match=TRUE */
private const RegexTest[] TEST_NON_SEARCH_REGEX = {
    /* Searches */
    { "localhost localdomain:8080/home/", false },

    /* Relative paths should be searched */
    { "./", false },

    { "localhost", true },
    { "localhost.localdomain", true },
    { "localhost.localdomain:8080", true },
    { "localhost.localdomain:8080/home/", true },

    { "gnome.org", true },
    { "www.gnome.org", true },
    { "https://www.gnome.org", true },

    /* Ip */
    { "192.168.1.1", true },
    { "192.168.1.1:80", true },
    { "f80e::2a1:f85f:fc8f:a0d1", true }

    /* FAIL:
     * { "192.168.1.1:80 fails to load", false },
     * { "localhost.localdomain 8080/home/", false },
     * { "com.oculusdesktop.web: failed to start", false },
     * { "ephy-web-view.c:130 error something", false },
     * { "[f80e::2a1:f85f:fc8f:a0d1]:80", true },
     */
};

private Regex? new_regex (string pattern) {
    try {
        return new Regex (pattern, 0, RegexMatchFlags.NOTEMPTY);
    } catch (RegexError e) {
        Test.message ("Regex failed: %s", e.message);
        return null;
    }
}

private void test_ephy_web_view_non_search_regex () {
    Regex? regex_non_search = new_regex (Defines.EPHY_WEB_VIEW_NON_SEARCH_REGEX);
    assert_nonnull ((void*) regex_non_search);

    Regex? regex_domain = new_regex (Defines.EPHY_WEB_VIEW_DOMAIN_REGEX);
    assert_nonnull ((void*) regex_domain);

    for (int i = 0; i < TEST_NON_SEARCH_REGEX.length; i++) {
        unowned RegexTest test = TEST_NON_SEARCH_REGEX[i];

        Test.message ("%s\t\t%s", test.match ? "NO SEARCH" : "SEARCH", test.url);

        assert_true (regex_non_search.match (test.url) == test.match ||
                     regex_domain.match (test.url) == test.match);
    }
}

private struct NormalizeOrAutosearch {
    unowned string url;
    unowned string expected;
}

private const NormalizeOrAutosearch[] NORMALIZE_OR_AUTOSEARCH_TEST_DDG = {
    { "google.com", "https://google.com" },
    { "https://google.com", "https://google.com" },
    { "https://google.com/this/is/a/path", "https://google.com/this/is/a/path" },
    { "search", "https://duckduckgo.com/?q=search" },
    { "search.me", "https://search.me" },
    { "lala.lala", "https://duckduckgo.com/?q=lala.lala" },
    { "lala/lala", "https://duckduckgo.com/?q=lala%2Flala" },
    { "127.0.0.1", "https://127.0.0.1" },
    { "https://127.0.0.1", "https://127.0.0.1" },
    { "totalgarbage0xdeadbeef", "https://duckduckgo.com/?q=totalgarbage0xdeadbeef" },
    { "planet.gnome.org", "https://planet.gnome.org" },
    { "search separated words please", "https://duckduckgo.com/?q=search+separated+words+please" },
    { "\"a quoted string should be searched\"", "https://duckduckgo.com/?q=%22a+quoted+string+should+be+searched%22" }
};

private const NormalizeOrAutosearch[] NORMALIZE_OR_AUTOSEARCH_TEST_GOOGLE = {
    { "search", "https://www.google.com/?q=search" },
    { "lala/lala", "https://www.google.com/?q=lala%2Flala" }
};

private void verify_normalize_or_autosearch_urls (NormalizeOrAutosearch[] tests) {
    for (int i = 0; i < tests.length; i++) {
        string result = Ephy.embed_utils_normalize_or_autosearch_address (tests[i].url);
        assert_cmpstr (result, CompareOperator.EQ, tests[i].expected);
    }
}

private void test_ephy_web_view_normalize_or_autosearch (void* fixture) {
    unowned Ephy.WebView view = fixture_view;
    assert_nonnull (view);

    unowned Ephy.EmbedShell shell = Ephy.EmbedShell.get_default ();
    unowned Ephy.SearchEngineManager manager = shell.get_search_engine_manager ();

    unowned Ephy.SearchEngine default_engine = manager.default_engine;
    var test_engine = (Ephy.SearchEngine) Object.new (typeof (Ephy.SearchEngine),
                                                      "name", "com.oculusdesktop.web.EphyWebViewTest",
                                                      "url", "https://duckduckgo.com/?q=%s");
    manager.add_engine (test_engine);
    manager.default_engine = test_engine;
    assert_true (manager.default_engine == test_engine);
    verify_normalize_or_autosearch_urls (NORMALIZE_OR_AUTOSEARCH_TEST_DDG);

    test_engine.url = "https://www.google.com/?q=%s";

    verify_normalize_or_autosearch_urls (NORMALIZE_OR_AUTOSEARCH_TEST_GOOGLE);

    manager.delete_engine (test_engine);

    manager.default_engine = default_engine;
    assert_true (manager.default_engine == default_engine);
}

private uint back_forward_list_counter = 0;

private MainLoop setup_ensure_back_forward_list_changes (Ephy.WebView view) {
    back_forward_list_counter = 1;

    var loop = new MainLoop ();
    view.get_back_forward_list ().changed.connect ((list, added_item, removed_items) => {
        back_forward_list_counter--;

        if (back_forward_list_counter == 0)
            loop.quit ();
    });

    return loop;
}

private void ensure_back_forward_list_changes (MainLoop loop) {
    if (back_forward_list_counter != 0)
        loop.run ();

    assert_cmpuint (back_forward_list_counter, CompareOperator.EQ, 0);
}

private void test_ephy_web_view_provisional_load_failure_updates_back_forward_list (void* fixture) {
    unowned Ephy.WebView view = fixture_view;

    MainLoop loop = setup_ensure_back_forward_list_changes (view);
    unowned string bad_url = "https://localhost:2984375930/";

    view.load_url (bad_url);

    ensure_back_forward_list_changes (loop);

    unowned WebKit.BackForwardList list = view.get_back_forward_list ();
    assert_nonnull ((void*) list.get_current_item ());

    assert_cmpstr (bad_url, CompareOperator.EQ, list.get_current_item ().get_uri ());
}

private void visit_url_cb (Ephy.HistoryService service, Ephy.HistoryURL url) {
    if (url.url != "https://localhost:2984375932/")
        return;

    /* We are only loading an error page, this code should never be
     * reached. */
    assert_not_reached ();
}

private void test_ephy_web_view_error_pages_not_stored_in_history (void* fixture) {
    unowned Ephy.EmbedShell embed_shell = Ephy.EmbedShell.get_default ();

    unowned Ephy.WebView view = fixture_view;
    var loop = new MainLoop ();
    unowned string bad_url = "https://localhost:2984375932/";

    unowned Ephy.HistoryService history_service = embed_shell.get_global_history_service ();
    assert_nonnull ((void*) history_service);
    ulong visit_id = history_service.visit_url.connect (visit_url_cb);

    view.load_url (bad_url);

    ulong load_id = view.load_changed.connect ((web_view, load_event) => {
        if (load_event == WebKit.LoadEvent.FINISHED)
            loop.quit ();
    });

    loop.run ();
    view.disconnect (load_id);
    history_service.disconnect (visit_id);
}

private void spin (uint milliseconds) {
    var deadline = get_monotonic_time () + milliseconds * TimeSpan.MILLISECOND;
    while (get_monotonic_time () < deadline) {
        if (!MainContext.default ().iteration (false))
            Thread.usleep (1000);
    }
}

/* Closing the tab while about:applications is still reading the list of web apps must not log anything */
private void test_ephy_web_view_applications_closed_while_loading () {
    /* A web app whose desktop file is a pipe holds the reading of the list until the pipe is opened for writing */
    var profile = Ephy.web_application_get_profile_directory ("stalled");
    var desktop_file = Ephy.web_application_get_desktop_path ("stalled");
    assert_cmpint (DirUtils.create_with_parents (profile, 0700), CompareOperator.EQ, 0);
    assert_cmpint (DirUtils.create_with_parents (Path.get_dirname (desktop_file), 0700), CompareOperator.EQ, 0);
    assert_cmpint (Posix.mkfifo (desktop_file, 0600), CompareOperator.EQ, 0);

    var window = new Gtk.Window ();
    window.set_child (new_web_view ());
    var view = WeakRef (window.get_child ());
    ((Ephy.WebView) window.get_child ()).load_url ("about:applications");

    /* Opening without blocking succeeds only once the list is being read */
    int pipe = -1;
    var deadline = get_monotonic_time () + 30 * TimeSpan.SECOND;
    while ((pipe = Posix.open (desktop_file, Posix.O_WRONLY | Posix.O_NONBLOCK)) < 0) {
        assert_true (get_monotonic_time () < deadline);
        spin (10);
    }

    window.set_child (null);
    spin (100);
    assert_null (view.get ());

    Posix.close (pipe);
    spin (500);

    FileUtils.remove (desktop_file);
    DirUtils.remove (profile);
    window.destroy ();
}

/* Waits up to ten seconds for the tab's welcome view to be shown, or hidden */
private void wait_for_welcome (Ephy.Embed embed, bool shown) {
    var loop = new MainLoop ();
    uint tries = 0;

    Timeout.add (50, () => {
        if (embed.is_welcome_shown () != shown && ++tries < 200)
            return Source.CONTINUE;
        loop.quit ();
        return Source.REMOVE;
    });
    loop.run ();
    assert_true (embed.is_welcome_shown () == shown);
}

private void test_ephy_web_view_welcome () {
    unowned Ephy.HistoryService history_service = Ephy.EmbedShell.get_default ().get_global_history_service ();
    var loop = new MainLoop ();
    history_service.clear (null, () => loop.quit ());
    loop.run ();

    var view = new_web_view ();
    var embed = (Ephy.Embed) Object.new (typeof (Ephy.Embed), "web-view", view, "title", "New Tab");
    view.load_url ("about:overview");
    wait_for_welcome (embed, true);

    /* A first visit gives the overview something to show */
    history_service.add_url_visit ("https://example.com/", null, 1, Ephy.HistoryPageVisitType.TYPED, false);
    wait_for_welcome (embed, false);

    history_service.clear (null, null);
    wait_for_welcome (embed, true);
}

/* window.open () from a timer, without a user gesture */
private void test_ephy_web_view_popup_blocking () {
    unowned GLib.Settings web = Ephy.settings_get (Prefs.EPHY_PREFS_WEB_SCHEMA);

    foreach (bool allow in new bool[] { false, true }) {
        web.set_boolean (Prefs.EPHY_PREFS_WEB_ENABLE_POPUPS, allow);

        var view = (Ephy.WebView) TestC.object_ref_sink (new_web_view ());
        var loop = new MainLoop ();
        int asked = 0;

        view.create.connect (() => {
            asked++;
            Gtk.Widget? no_view = null;
            return no_view;
        });
        view.notify["title"].connect (() => {
            if (view.title == "done")
                loop.quit ();
        });
        view.load_html ("<script>setTimeout (() => { window.open ('about:blank'); document.title = 'done'; }, 100)</script>",
                        "http://127.0.0.1:12321/");
        loop.run ();

        assert_cmpint (asked, CompareOperator.EQ, allow ? 1 : 0);
    }

    web.reset (Prefs.EPHY_PREFS_WEB_ENABLE_POPUPS);
}

int main (string[] args) {
    /* FIXME: disable AC mode for now for WebView tests because CI doesn't support it. */
    Environment.set_variable ("WEBKIT_DISABLE_COMPOSITING_MODE", "1", false);

    TestBus.up ();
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
    /* Serves about: pages. It has to come before the first web process is started. */
    try {
        Ephy.Shell.get_default ().register (null);
    } catch (Error e) {
        error (e.message);
    }

    var server = (Soup.Server) Object.new (typeof (Soup.Server));
    server.add_handler (null, server_callback);
    try {
        server.listen_local (SERVER_PORT, Soup.ServerListenOptions.IPV4_ONLY);
    } catch (Error e) {
    }

    Test.add_func ("/embed/ephy-web-view/non_search_regex", test_ephy_web_view_non_search_regex);
    Test.add_func ("/embed/ephy-web-view/load_url", test_ephy_web_view_load_url);

    Test.add_func ("/embed/ephy-web-view/applications_closed_while_loading", test_ephy_web_view_applications_closed_while_loading);
    Test.add_func ("/embed/ephy-web-view/popup_blocking", test_ephy_web_view_popup_blocking);
    Test.add_func ("/embed/ephy-web-view/welcome", test_ephy_web_view_welcome);

    var suite = new TestSuite ("web-view");
    Fixtures.add (suite, "normalize_or_autosearch", set_up_view, test_ephy_web_view_normalize_or_autosearch, tear_down_view);
    Fixtures.add (suite, "provisional_load_failure_updates_back_forward_list", set_up_view, test_ephy_web_view_provisional_load_failure_updates_back_forward_list, tear_down_view);
    Fixtures.add (suite, "error-pages-not-stored-in-history", set_up_view, test_ephy_web_view_error_pages_not_stored_in_history, tear_down_view);
    TestSuite.get_root ().add_suite ((owned) suite);

    int ret = Test.run ();

    server = null;
    TestC.object_unref ((void*) Ephy.Shell.get_default ());
    Ephy.file_helpers_shutdown ();
    TestBus.down ();

    return ret;
}
