/*
 *  This file is part of Oculus Web. GPL-3.0-or-later.
 */

/* Where syncing shows in the browser: the offer when a password is saved or used, and the switch in the preferences.
 * A real window and pages, with stand-ins for Mauborgne and the keyring's sync service on the test's private bus. */

private const string USERNAME = "alice";
private const string PASSWORD = "not-a-real-password";
private const string SWITCH_TITLE = "Sync Passkeys and Passwords with Mauborgne";

private FakeMauborgne mauborgne;
private FakeCloudSync service;
private Ephy.Window window;
private string server_origin;

private void server_callback (Soup.Server server, Soup.ServerMessage msg, string path,
                              HashTable<string, string>? query) {
    unowned string body = path != "/welcome"
                          ? "<title>login</title><form action='/welcome' method='post'>" +
                            "<input type='text' name='user' id='user'>" +
                            "<input type='password' name='pass' id='pass'></form>"
                          : "<title>welcome</title>";

    if (path.has_prefix ("/private") &&
        msg.get_request_headers ().get_one ("Authorization") !=
        "Basic " + Base64.encode ((USERNAME + ":" + PASSWORD).data)) {
        msg.set_status (Soup.Status.UNAUTHORIZED, null);
        /* A realm of its own for each path, or WebKit sends what it already knows */
        msg.get_response_headers ().append ("WWW-Authenticate", "Basic realm=\"%s\"".printf (path));
        return;
    }

    msg.set_status (Soup.Status.OK, null);
    msg.set_response ("text/html", Soup.MemoryUse.COPY, body.data);
}

private unowned Ephy.PasswordManager passwords () {
    return Ephy.EmbedShell.get_default ().get_password_manager ();
}

private uint saved_count () {
    uint count = 0;
    bool done = false;
    passwords ().query (null, null, null, null, null, null, false, null, (object, result) => {
        try {
            count = passwords ().query_finish (result).length ();
        } catch (Error e) {
            assert_no_error (e);
        }
        done = true;
    });
    Ui.wait_until (() => done, "the saved passwords");
    return count;
}

private unowned Ephy.Embed open_page (string path) {
    unowned Ephy.Embed embed = Ephy.Shell.get_default ().new_tab (window, null, Ephy.NewTabFlags.JUMP);
    embed.web_view.load_uri (server_origin + path);
    return embed;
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
    Ui.wait_until (() => result != null, "the script");
    return result;
}

private void load (WebKit.WebView view) {
    Ui.wait_until (() => !view.is_loading && view.uri != null, "the page");
    /* The extension looks for forms after the load */
    Ui.spin (500);
}

private void submit (WebKit.WebView view, string password) {
    evaluate (view, "document.getElementById('user').value = '" + USERNAME + "';" +
                    "document.getElementById('pass').value = '" + password + "';" +
                    "document.forms[0].requestSubmit(); ''");
}

private void forget_passwords () {
    passwords ().forget_all ();
    Ui.wait_until (() => saved_count () == 0, "an empty keyring");
}

private void set_up (void* fixture) {
    service.offers = 0;
    service.changes = 0;
    service.cancel = false;
    forget_passwords ();
    Ephy.settings_get (Prefs.EPHY_PREFS_WEB_SCHEMA).set_boolean (Prefs.EPHY_PREFS_WEB_REMEMBER_PASSWORDS, true);
    window = Ui.new_window ();
}

private void tear_down (void* fixture) {
    Ui.close_windows ();
}

/* "Save Password?", and then the same page filled from what was saved */
private void test_save_and_use (void* fixture) {
    unowned Ephy.Embed embed = open_page ("/login");
    Ephy.WebView view = embed.web_view;
    load (view);
    submit (view, PASSWORD);
    Gtk.Dialog question = Ui.question ();
    assert_cmpint (service.offers, CompareOperator.EQ, 0);
    question.response (Response.ACCEPT);
    Ui.wait_until (() => service.offers >= 1, "the offer on saving");

    Ui.wait_until (() => saved_count () == 1, "the saved password");
    view.load_uri (server_origin + "/login");
    load (view);
    Ui.wait_until (() => service.offers >= 2, "the offer on filling");

    /* Choosing the account from the list */
    int offers = service.offers;
    view.select_password_user (0, USERNAME);
    Ui.wait_until (() => service.offers > offers, "the offer on choosing an account");
}

/* "Save Password?" says where the password goes */
private void test_question_text (void* fixture) {
    unowned Ephy.CloudSync cloud = Ephy.EmbedShell.get_default ().get_cloud_sync ();
    unowned Ephy.Embed embed = open_page ("/login");
    load (embed.web_view);
    submit (embed.web_view, PASSWORD);
    Gtk.Dialog question = Ui.question ();
    assert_true (Ui.has_label (question, "only on your device"));
    question.response (Response.CLOSE);
    Ui.wait_until (() => Ui.toplevel (typeof (Granite.MessageDialog)) == null, "the question to go");

    service.change (true);
    Ui.wait_until (() => cloud.enabled, "sync to be on");
    embed.web_view.load_uri (server_origin + "/login");
    load (embed.web_view);
    submit (embed.web_view, PASSWORD);
    question = Ui.question ();
    assert_true (Ui.has_label (question, "and in Mauborgne"));
    assert_false (Ui.has_label (question, "only on your device"));
    screenshot ("save-synced", question);
    question.response (Response.CLOSE);
    service.change (false);
    Ui.wait_until (() => !cloud.enabled, "sync to be off");
}

private bool has_password (string password) {
    bool found = false;
    bool done = false;
    passwords ().query (null, server_origin, null, USERNAME, null, null, false, null, (object, result) => {
        try {
            foreach (unowned Ephy.PasswordRecord record in passwords ().query_finish (result))
                found = found || record.password == password;
        } catch (Error e) {
            assert_no_error (e);
        }
        done = true;
    });
    Ui.wait_until (() => done, "the saved passwords");
    return found;
}

/* Once "Save" was the answer for a site, a changed password is taken without asking */
private void test_silent_save (void* fixture) {
    unowned Ephy.PermissionsManager permissions = Ephy.EmbedShell.get_default ().get_permissions_manager ();
    permissions.set_permission (Ephy.PermissionType.SAVE_PASSWORD, server_origin, Ephy.Permission.PERMIT);
    passwords ().save (server_origin, server_origin, USERNAME, null, "old", "user", "pass", true);

    unowned Ephy.Embed embed = open_page ("/login");
    load (embed.web_view);
    Ui.spin (500);
    service.offers = 0;
    submit (embed.web_view, "another");
    Ui.wait_until (() => has_password ("another"), "the saved password");
    Ui.wait_until (() => service.offers >= 1, "the offer");
    permissions.set_permission (Ephy.PermissionType.SAVE_PASSWORD, server_origin, Ephy.Permission.UNDECIDED);
}

/* The browser's own sign-in dialog, saving what is typed, and then a saved one used */
private void test_http_auth (void* fixture) {
    unowned Ephy.Embed embed = open_page ("/private-save");
    Ephy.WebView view = embed.web_view;
    /* WebKit's dialog, which offers no names to find its parts by: the user name then the password, the box to
     * remember them, and Cancel then the button that signs in */
    unowned Gtk.Widget? found = null;
    Ui.wait_until (() => {
        var widgets = Ui.all (view, typeof (Gtk.Widget));
        foreach (unowned Gtk.Widget widget in widgets.data) {
            if (widget.get_type ().name () == "WebKitAuthenticationDialog")
                found = widget;
        }
        return found != null && Ui.all (found, typeof (Gtk.Entry)).length == 2;
    }, "the sign-in dialog");
    var entries = Ui.all (found, typeof (Gtk.Entry));
    ((Gtk.Editable) entries[0]).text = USERNAME;
    ((Gtk.Editable) entries[1]).text = PASSWORD;
    ((Gtk.CheckButton) Ui.find (found, typeof (Gtk.CheckButton))).active = true;
    var buttons = Ui.all (found, typeof (Gtk.Button));
    ((Gtk.Button) buttons[buttons.length - 1]).clicked ();
    /* Saving offers, and so may using what was just saved on the same page */
    Ui.wait_until (() => service.offers >= 1, "the offer on saving");
    Ui.wait_until (() => saved_count () == 1, "the saved password");
    Ui.spin (1000);

    service.offers = 0;
    open_page ("/private-use");
    Ui.wait_until (() => service.offers >= 1, "the offer on using it");
}

private void test_not_remembering (void* fixture) {
    Ephy.settings_get (Prefs.EPHY_PREFS_WEB_SCHEMA).set_boolean (Prefs.EPHY_PREFS_WEB_REMEMBER_PASSWORDS, false);
    Ephy.offer_password_sync.begin (window);
    Ephy.offer_password_sync.begin (null);
    Ui.spin (300);
    assert_cmpint (service.offers, CompareOperator.EQ, 0);
}

private Ephy.PrefsDialog open_prefs () {
    var dialog = (Ephy.PrefsDialog) Object.new (typeof (Ephy.PrefsDialog));
    dialog.set_parent_window (window);
    dialog.present (window);
    Ui.spin (300);
    return dialog;
}

private void screenshot (string name, Gtk.Window? of = null) {
    unowned Gtk.Window shot = of ?? window;
    unowned string? folder = Environment.get_variable ("SYNC_SHOTS");
    if (folder == null)
        return;

    /* As on an Oculus desktop, where these come from the session */
    Gtk.Settings.get_default ().gtk_icon_theme_name = "elementary";
    Gtk.Settings.get_default ().gtk_font_name = "Inter 9";
    Ui.spin (600);
    var paintable = new Gtk.WidgetPaintable (shot);
    var snapshot = new Gtk.Snapshot ();
    paintable.snapshot (snapshot, shot.get_width (), shot.get_height ());
    shot.get_renderer ().render_texture (snapshot.to_node (), null).save_to_png (
        Path.build_filename (folder, name + ".png"));
}

private void test_switch (void* fixture) {
    var dialog = open_prefs ();
    dialog.set_visible_page_name ("privacy-page");
    Ui.spin (300);
    unowned Adw.SwitchRow row = (Adw.SwitchRow) Ui.row (dialog, SWITCH_TITLE);
    Ui.wait_until (() => row.visible, "the switch");
    assert_false (row.active);
    assert_cmpstr (row.subtitle, CompareOperator.EQ, "Use them on your other computers and your phone");
    /* Scrolls it into view */
    row.grab_focus ();
    screenshot ("switch-off");

    row.active = true;
    Ui.wait_until (() => service.changes == 1 && row.sensitive, "sync to be turned on");
    assert_true (row.active);
    assert_cmpstr (row.subtitle, CompareOperator.EQ, "On. New passkeys and saved passwords go to Mauborgne");
    screenshot ("switch-on");
    /* The shell's own syncing sends what is saved from now on */
    passwords ().save ("https://example.com", "https://example.com", USERNAME, null, PASSWORD, null, null, true);
    Ui.wait_until (() => mauborgne.password_of (USERNAME) == PASSWORD, "the password in Mauborgne");

    /* Cancelled, so back to on */
    service.cancel = true;
    row.active = false;
    Ui.wait_until (() => service.changes == 2 && row.sensitive, "the answer");
    assert_true (row.active);

    /* Turned off elsewhere */
    service.change (false);
    Ui.wait_until (() => !row.active, "the switch to follow");
    assert_cmpint (service.changes, CompareOperator.EQ, 2);

    /* An older system */
    service.down ();
    Ephy.EmbedShell.get_default ().get_cloud_sync ().refresh.begin ();
    Ui.wait_until (() => !row.visible, "the switch to go");
    screenshot ("switch-unavailable");
    service.up ();
    Ui.wait_until (() => row.visible, "the switch to come back");
    dialog.force_close ();
    Ui.spin (100);
}

private void test_private_window (void* fixture) {
    Ephy.offer_password_sync.begin (window);
    Ui.spin (300);
    assert_cmpint (service.offers, CompareOperator.EQ, 0);
}

int main (string[] args) {
    bool private_mode = args.length > 1 && args[1] == "private";
    if (private_mode)
        args.length = 1;

    if (!Ui.init (ref args, "ephy-password-sync"))
        return 77;

    mauborgne = new FakeMauborgne ();
    mauborgne.up ();
    service = new FakeCloudSync ();
    service.up ();
    Ui.start_shell (private_mode ? Ephy.EmbedShellMode.INCOGNITO : Ephy.EmbedShellMode.BROWSER);

    var server = new Soup.Server ("server-header", "test");
    server.add_handler (null, server_callback);
    try {
        server.listen_local (0, Soup.ServerListenOptions.IPV4_ONLY);
    } catch (Error e) {
        assert_no_error (e);
    }
    server_origin = "http://127.0.0.1:%d".printf (server.get_uris ().data.get_port ());

    var suite = new TestSuite (private_mode ? "password-sync-private" : "password-sync");
    if (private_mode) {
        Fixtures.add (suite, "no-offer", set_up, test_private_window, tear_down);
    } else {
        Fixtures.add (suite, "save-and-use", set_up, test_save_and_use, tear_down);
        Fixtures.add (suite, "question-text", set_up, test_question_text, tear_down);
        Fixtures.add (suite, "silent-save", set_up, test_silent_save, tear_down);
        Fixtures.add (suite, "http-auth", set_up, test_http_auth, tear_down);
        Fixtures.add (suite, "not-remembering", set_up, test_not_remembering, tear_down);
        Fixtures.add (suite, "switch", set_up, test_switch, tear_down);
    }
    TestSuite.get_root ().add_suite ((owned) suite);

    Ui.finish (Test.run ());
    return 0;
}
