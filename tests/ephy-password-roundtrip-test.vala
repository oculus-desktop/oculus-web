/*
 *  This file is part of Epiphany. GPL-3.0-or-later.
 */

/* A login form is submitted, saved and filled back in, through the real web view, embed shell, password
 * manager and web process extension, so that both ends of every message between them are exercised. The
 * credentials are made up and live in a throwaway file keyring; the real keyring is never touched. */

private const string USERNAME = "alice";
private const string PASSWORD = "not-a-real-password";

private void server_callback (Soup.Server server, Soup.ServerMessage msg, string path,
                              HashTable<string, string>? query) {
    unowned string body = path != "/welcome"
                          ? "<title>login</title><form action='/welcome' method='post'>" +
                            "<input type='text' name='user' id='user'>" +
                            "<input type='password' name='pass' id='pass'></form>"
                          : "<title>welcome</title>";

    /* A page behind HTTP authentication */
    if (path == "/private" &&
        msg.get_request_headers ().get_one ("Authorization") !=
        "Basic " + Base64.encode ((USERNAME + ":" + PASSWORD).data)) {
        msg.set_status (Soup.Status.UNAUTHORIZED, null);
        msg.get_response_headers ().append ("WWW-Authenticate", "Basic realm=\"test\"");
        return;
    }

    msg.set_status (Soup.Status.OK, null);
    msg.set_response ("text/html", Soup.MemoryUse.COPY, body.data);
}

private unowned Granite.MessageDialog? find_message_dialog () {
    foreach (unowned Gtk.Widget toplevel in Gtk.Window.list_toplevels ()) {
        if (toplevel is Granite.MessageDialog && toplevel.visible)
            return (Granite.MessageDialog) toplevel;
    }

    return null;
}

private string evaluate (WebKit.WebView view, string script) {
    string? result = null;

    view.evaluate_javascript.begin (script, -1, null, null, null, (object, res) => {
        try {
            result = view.evaluate_javascript.end (res).to_string ();
        } catch (Error e) {
            result = "";
        }
    });
    while (result == null)
        MainContext.default ().iteration (true);

    return result;
}

private void spin (int milliseconds) {
    int64 end = get_monotonic_time () + milliseconds * 1000;

    while (get_monotonic_time () < end) {
        MainContext.default ().iteration (false);
        Thread.usleep (1000);
    }
}

private void load (WebKit.WebView view, string url) {
    view.load_uri (url);
    do {
        spin (100);
    } while (view.is_loading);
    /* The extension looks for forms after the load */
    spin (500);
}

/* A window for each test of one page, destroyed afterwards */
private Ephy.Window? window;

private void set_up_window (void* fixture) {
    window = new Ephy.Window ();
}

private void tear_down_window (void* fixture) {
    window.destroy ();
    window = null;
}

private void test_password_save_and_fill (void* fixture) {
    string url = server_origin + "/login";

    unowned Ephy.Embed embed = Ephy.Shell.get_default ().new_tab (window, null, 0);
    WebKit.WebView view = embed.web_view;
    window.present ();
    load (view, url);
    evaluate (view, "document.getElementById('user').value = '" + USERNAME + "';" +
                    "document.getElementById('pass').value = '" + PASSWORD + "';" +
                    "document.forms[0].requestSubmit(); ''");

    unowned Granite.MessageDialog? dialog = null;
    int64 end = get_monotonic_time () + 20 * TimeSpan.SECOND;
    while (dialog == null && get_monotonic_time () < end) {
        spin (50);
        dialog = find_message_dialog ();
    }
    assert_nonnull ((void*) dialog);
    assert_cmpstr (dialog.primary_text, CompareOperator.EQ, "Save Password?");

    /* The user answers "Save" */
    dialog.response (Response.ACCEPT);
    end = get_monotonic_time () + 20 * TimeSpan.SECOND;
    while (!FileUtils.test (Environment.get_variable ("SECRET_FILE_TEST_PATH"), FileTest.EXISTS) &&
           get_monotonic_time () < end)
        spin (50);
    assert_true (FileUtils.test (Environment.get_variable ("SECRET_FILE_TEST_PATH"), FileTest.EXISTS));

    end = get_monotonic_time () + 20 * TimeSpan.SECOND;
    string filled = "";
    do {
        load (view, url);
        filled = evaluate (view, "document.getElementById('user').value + ' ' +" +
                                 "document.getElementById('pass').value");
    } while (filled != USERNAME + " " + PASSWORD && get_monotonic_time () < end);
    assert_cmpstr (filled, CompareOperator.EQ, USERNAME + " " + PASSWORD);
}

private unowned Gtk.Widget? find_widget (Gtk.Widget widget, Type type, Type not_type = Type.INVALID) {
    if (widget.get_type ().is_a (type) && (not_type == Type.INVALID || !widget.get_type ().is_a (not_type)))
        return widget;

    for (unowned Gtk.Widget? child = widget.get_first_child (); child != null; child = child.get_next_sibling ()) {
        unowned Gtk.Widget? found = find_widget (child, type, not_type);
        if (found != null)
            return found;
    }

    return null;
}

private GLib.List<Ephy.PasswordRecord> saved_logins (string origin) {
    unowned Ephy.PasswordManager manager = Ephy.EmbedShell.get_default ().get_password_manager ();
    var records = new GLib.List<Ephy.PasswordRecord> ();
    bool done = false;

    manager.query (null, origin, null, null, null, null, false, null, (object, result) => {
        try {
            records = manager.query_finish (result);
        } catch (Error e) {
            assert_no_error (e);
        }
        done = true;
    });
    while (!done)
        MainContext.default ().iteration (true);

    return (owned) records;
}

private bool has_login (string origin, string? username, string password) {
    foreach (unowned Ephy.PasswordRecord record in saved_logins (origin)) {
        if (record.username == username && record.password == password)
            return true;
    }

    return false;
}

private void wait_for_login (string origin, string? username, string password) {
    /* The search waits its turn after the save */
    assert_true (has_login (origin, username, password));
}

private void save_login (string origin, string? username, string password, bool is_new) {
    Ephy.EmbedShell.get_default ().get_password_manager ().save (origin, origin, username, username, password,
                                                                 username != null ? "user" : null, "pass",
                                                                 is_new);
}

/* A form with no username field must not touch the accounts it cannot tell apart */
private void test_password_without_username () {
    string origin = "https://several.example";

    save_login (origin, "alice", "one", true);
    wait_for_login (origin, "alice", "one");
    save_login (origin, "bob", "two", true);
    wait_for_login (origin, "bob", "two");

    save_login (origin, null, "three", false);
    wait_for_login (origin, null, "three");
    assert_true (has_login (origin, "alice", "one"));
    assert_true (has_login (origin, "bob", "two"));
    assert_cmpuint (saved_logins (origin).length (), CompareOperator.EQ, 3);

    /* The entry without a username is the one the next password goes to */
    save_login (origin, null, "four", false);
    wait_for_login (origin, null, "four");
    assert_true (has_login (origin, "alice", "one"));
    assert_true (has_login (origin, "bob", "two"));
    assert_cmpuint (saved_logins (origin).length (), CompareOperator.EQ, 3);

    /* A password that is saved already changes nothing */
    save_login (origin, null, "two", false);
    spin (1500);
    assert_true (has_login (origin, null, "four"));
    assert_cmpuint (saved_logins (origin).length (), CompareOperator.EQ, 3);

    /* With a single account it is that account's password which changed */
    origin = "https://single.example";
    save_login (origin, "alice", "one", true);
    wait_for_login (origin, "alice", "one");
    save_login (origin, null, "two", false);
    wait_for_login (origin, "alice", "two");
    assert_cmpuint (saved_logins (origin).length (), CompareOperator.EQ, 1);
}

private Granite.MessageDialog ask_to_save (string origin, string username, string password, bool is_new) {
    var data = new Ephy.PasswordRequestData ();
    data.origin = origin;
    data.target_origin = origin;
    data.username = username;
    data.password = password;
    data.usernameField = "user";
    data.passwordField = "pass";
    data.isNew = is_new;
    Ephy.Shell.get_default ().password_form_submitted ((void*) (owned) data);
    spin (500);

    unowned Granite.MessageDialog? dialog = find_message_dialog ();
    assert_nonnull ((void*) dialog);

    return dialog;
}

private uint count_message_dialogs () {
    uint count = 0;

    foreach (unowned Gtk.Widget toplevel in Gtk.Window.list_toplevels ()) {
        if (toplevel is Granite.MessageDialog && toplevel.visible)
            count++;
    }

    return count;
}

private void test_password_one_dialog () {
    var first = new Ephy.Window ();
    var second = new Ephy.Window ();
    Ephy.Shell.get_default ().new_tab (first, null, 0);
    Ephy.Shell.get_default ().new_tab (second, null, 0);
    first.present ();
    second.present ();
    spin (500);

    Granite.MessageDialog dialog = ask_to_save ("https://windows.example", "alice", "one", true);
    assert_cmpuint (count_message_dialogs (), CompareOperator.EQ, 1);
    dialog.response (Response.CLOSE);
    spin (500);

    first.destroy ();
    second.destroy ();
}

private void test_password_edited_username (void* fixture) {
    Ephy.Shell.get_default ().new_tab (window, null, 0);
    window.present ();
    spin (500);

    string origin = "https://edited.example";
    save_login (origin, "alice", "one", true);
    wait_for_login (origin, "alice", "one");

    Granite.MessageDialog dialog = ask_to_save (origin, "alice", "two", false);
    var entry = (Adw.EntryRow) find_widget (dialog, typeof (Adw.EntryRow), typeof (Adw.PasswordEntryRow));
    entry.text = "bob";
    dialog.response (Response.ACCEPT);
    wait_for_login (origin, "bob", "two");
    assert_true (has_login (origin, "alice", "one"));

    /* The edited name is that of a saved account: its password is updated */
    dialog = ask_to_save (origin, "bobby", "three", true);
    entry = (Adw.EntryRow) find_widget (dialog, typeof (Adw.EntryRow), typeof (Adw.PasswordEntryRow));
    entry.text = "bob";
    dialog.response (Response.ACCEPT);
    wait_for_login (origin, "bob", "three");
    assert_true (has_login (origin, "alice", "one"));
    assert_cmpuint (saved_logins (origin).length (), CompareOperator.EQ, 2);
}

private unowned Adw.Banner? find_banner (Ephy.Embed embed) {
    return (Adw.Banner?) find_widget (embed, typeof (Adw.Banner));
}

private void test_password_insecure_banner (void* fixture) {
    unowned Ephy.Embed embed = Ephy.Shell.get_default ().new_tab (window, null, 0);
    Ephy.WebView view = embed.web_view;
    window.present ();

    for (int i = 0; i < 2; i++) {
        load (view, server_origin + "/banner%d".printf (i));
        assert_null ((void*) find_banner (embed));
        Ephy.EmbedShell.get_default ().password_form_focused (view.get_page_id (), true);
        assert_nonnull ((void*) find_banner (embed));
    }
}

/* A saved HTTP authentication password which is wrong must not be retried for ever */
private void test_password_wrong_http_auth (void* fixture) {
    Ephy.EmbedShell.get_default ().get_password_manager ().save (server_origin, server_origin, USERNAME, USERNAME,
                                                                 "wrong",
                                                                 "org.gnome.Epiphany.HTTPAuthCredentials.Username",
                                                                 "org.gnome.Epiphany.HTTPAuthCredentials.Password",
                                                                 true);
    wait_for_login (server_origin, USERNAME, "wrong");

    unowned Ephy.Embed embed = Ephy.Shell.get_default ().new_tab (window, null, 0);
    Ephy.WebView view = embed.web_view;
    window.present ();
    view.load_uri (server_origin + "/private");

    int64 end = get_monotonic_time () + 10 * TimeSpan.SECOND;
    while (!view.is_in_auth_dialog () && get_monotonic_time () < end)
        spin (50);
    assert_true (view.is_in_auth_dialog ());

    view.stop_loading ();
}

private string server_origin;

int main (string[] args) {
    string? directory = null;
    try {
        directory = DirUtils.make_tmp ("ephy-password-roundtrip-XXXXXX");
    } catch (FileError e) {
    }
    string keyring = Path.build_filename (directory, "keyring");
    string profile = Path.build_filename (directory, "profile");

    Environment.set_variable ("GSETTINGS_BACKEND", "memory", true);
    /* Before anything can reach libsecret */
    Environment.set_variable ("SECRET_BACKEND", "file", true);
    Environment.set_variable ("SECRET_FILE_TEST_PATH", keyring, true);
    Environment.set_variable ("SECRET_FILE_TEST_PASSWORD", "test", true);
    Environment.set_variable ("WEBKIT_DISABLE_COMPOSITING_MODE", "1", false);
    Environment.set_variable ("XDG_DATA_HOME", directory, true);
    Environment.set_variable ("XDG_CONFIG_HOME", directory, true);
    Environment.set_variable ("XDG_CACHE_HOME", directory, true);

    TestBus.up ();
    unowned string[] argv = args;
    Gtk.test_init (ref argv);
    /* Warnings from the sandbox-less test environment (thumbnails, accessibility bus) are not failures */
    Log.set_always_fatal (LogLevelFlags.LEVEL_CRITICAL | LogLevelFlags.LEVEL_ERROR);
    Ephy.debug_init ();
    /* A throwaway profile, but not a "testing" one: those save passwords to the session collection, which
     * the file keyring does not have */
    try {
        if (!Ephy.file_helpers_init (profile, Ephy.FileHelpersFlags.ENSURE_EXISTS))
            return 1;
    } catch (Error e) {
        return 1;
    }
    /* Not the test mode, which never gets the content filters ready */
    Ephy.Shell._create_instance (Ephy.EmbedShellMode.BROWSER);
    Ephy.Shell.get_default ().set_flags (ApplicationFlags.NON_UNIQUE);
    try {
        Ephy.Shell.get_default ().register (null);
    } catch (Error e) {
        assert_no_error (e);
    }

    /* The window holds page loads back until the content filters are ready: have none to fetch */
    Ephy.settings_get (Prefs.EPHY_PREFS_WEB_SCHEMA).set_boolean (Prefs.EPHY_PREFS_WEB_ENABLE_ADBLOCK, false);
    string[] no_filters = {};
    Ephy.settings_get (Prefs.EPHY_PREFS_SCHEMA).set_strv (Prefs.EPHY_PREFS_CONTENT_FILTERS, no_filters);

    /* No other question may come before the one about the password */
    Ephy.settings_get (Prefs.EPHY_PREFS_SCHEMA).set_boolean (Prefs.EPHY_PREFS_ASK_FOR_DEFAULT, false);

    var server = (Soup.Server) Object.new (typeof (Soup.Server));
    server.add_handler (null, server_callback);
    try {
        server.listen_local (0, Soup.ServerListenOptions.IPV4_ONLY);
    } catch (Error e) {
        assert_no_error (e);
    }
    SList<Uri> uris = server.get_uris ();
    server_origin = "http://127.0.0.1:%d".printf (uris.data.get_port ());

    Ephy.EmbedShell.get_default ().get_web_context ().initialize_web_process_extensions.connect_after ((context) => {
        context.set_web_process_extensions_directory (Config.BUILD_ROOT + "/embed/web-process-extension");
    });

    Test.add_func ("/embed/password/without-username", test_password_without_username);
    Test.add_func ("/embed/password/one-dialog", test_password_one_dialog);
    var suite = new TestSuite ("password-page");
    Fixtures.add (suite, "save-and-fill", set_up_window, test_password_save_and_fill, tear_down_window);
    Fixtures.add (suite, "edited-username", set_up_window, test_password_edited_username, tear_down_window);
    Fixtures.add (suite, "insecure-banner", set_up_window, test_password_insecure_banner, tear_down_window);
    Fixtures.add (suite, "wrong-http-auth", set_up_window, test_password_wrong_http_auth, tear_down_window);
    TestSuite.get_root ().add_suite ((owned) suite);

    int result = Test.run ();

    Ephy.file_helpers_shutdown ();
    try {
        Ephy.file_delete_dir_recursively (directory);
    } catch (Error e) {
    }

    /* The bus is left to go with this process (GTestDBus sees to that): a web process still running when it goes
     * dies before writing its coverage */

    /* Leave without tearing down the shell and its web processes, which now and then hangs */
    TestC.fflush (null);
    TestC.flush_coverage ();
    TestC.exit_now (result);
    return result;
}
