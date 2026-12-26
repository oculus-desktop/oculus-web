/*
 *  This file is part of Epiphany. GPL-3.0-or-later.
 */

/* Loads the real web process extension into a plain web view and plays the UI
 * process with stubbed credentials; no password manager and no keyring.
 *
 * A form in a frame asks for a password, and the frame moves to another origin
 * before the answer is there. The answer must not reach the new document. */

private const string SECRET = "secret-of-the-first-origin";
private const string OWN_PASSWORD = "password-of-the-second-origin";

private class Fixture {
    public WebKit.WebView view;
    public string first_origin;
    public string second_origin;
    public WebKit.UserMessage? first_query;
    public WebKit.UserMessage? second_query;
}

private void server_callback (Soup.Server server, Soup.ServerMessage msg, string path,
                              HashTable<string, string>? query) {
    unowned string body;

    if (path == "/") {
        /* The top document stays where it is, so its origin keeps matching. */
        body = "<iframe src='/login'></iframe>" +
               "<script>onmessage = e => document.title = e.data;</script>";
    } else {
        body = "<form><input type='text' name='user'><input type='password' name='pass' id='pass'></form>" +
               "<script>setInterval(() => { const v = document.getElementById('pass').value;" +
               " if (v) parent.postMessage(v, '*'); }, 50);</script>";
    }

    msg.set_status (Soup.Status.OK, null);
    msg.set_response ("text/html", Soup.MemoryUse.COPY, body.data);
}

private string listen_on_loopback (Soup.Server server) {
    server.add_handler (null, server_callback);
    try {
        server.listen_local (0, Soup.ServerListenOptions.IPV4_ONLY);
    } catch (Error e) {
        assert_no_error (e);
    }

    SList<Uri> uris = server.get_uris ();

    return "http://127.0.0.1:%d".printf (uris.data.get_port ());
}

private void reply_password (WebKit.UserMessage message, string password) {
    message.send_reply (new WebKit.UserMessage ("PasswordManager.QueryPasswordResponse",
                                                new Variant ("(msms)", "alice", password)));
}

private bool user_message_received (Fixture test, WebKit.UserMessage message) {
    unowned string name = message.get_name ();
    unowned Variant parameters = message.get_parameters ();

    if (name == "PasswordManager.QueryUsernames") {
        string[] usernames = { "alice" };

        message.send_reply (new WebKit.UserMessage ("PasswordManager.QueryUsernamesResponse",
                                                    new Variant.strv (usernames)));
        return true;
    }

    if (name == "PasswordManager.QueryPassword") {
        unowned string origin;

        /* The type the UI process insists on; anything else and nothing is filled in. */
        assert_cmpstr (parameters.get_type_string (), CompareOperator.EQ, "(ssmsmsms)");
        parameters.get_child (0, "&s", out origin);
        if (origin == test.first_origin && test.first_query == null) {
            string script = "document.querySelector('iframe').src = '%s/login';".printf (test.second_origin);

            test.first_query = message;
            test.view.evaluate_javascript.begin (script, -1, null, null, null);
        } else if (origin == test.second_origin && test.second_query == null) {
            test.second_query = message;
        }
        return true;
    }

    return true;
}

private void initialize_web_process_extensions (WebKit.WebContext context) {
    string directory = Test.build_filename (Test.FileType.BUILT, "..", "embed", "web-process-extension");

    context.set_web_process_extensions_directory (directory);
    context.set_web_process_extensions_initialization_user_data (new Variant ("(smsbu)", "test-world",
                                                                             (string?) null, true, 0));
}

private void wait_for_queries (Fixture test) {
    int64 end = get_monotonic_time () + 20 * TimeSpan.SECOND;

    while (test.first_query == null && get_monotonic_time () < end)
        MainContext.default ().iteration (false);
    assert_nonnull ((void*) test.first_query);

    end = get_monotonic_time () + 20 * TimeSpan.SECOND;
    while (test.second_query == null && get_monotonic_time () < end)
        MainContext.default ().iteration (false);
    assert_nonnull ((void*) test.second_query);
}

private void test_password_reply_after_navigation () {
    var first = (Soup.Server) Object.new (typeof (Soup.Server));
    var second = (Soup.Server) Object.new (typeof (Soup.Server));
    var context = new WebKit.WebContext ();
    var session = new WebKit.NetworkSession.ephemeral ();
    var test = new Fixture ();

    test.first_origin = listen_on_loopback (first);
    test.second_origin = listen_on_loopback (second);

    context.initialize_web_process_extensions.connect (initialize_web_process_extensions);
    test.view = (WebKit.WebView) Object.new (typeof (WebKit.WebView),
                                             "web-context", context,
                                             "network-session", session);
    /* Disconnected below: the view and the fixture would otherwise keep each other */
    ulong id = test.view.user_message_received.connect ((view, message) => user_message_received (test, message));

    var window = new Gtk.Window ();
    window.set_child (test.view);
    window.present ();

    test.view.load_uri (test.first_origin);
    wait_for_queries (test);

    /* The keyring answers late for the first origin, then for the second. */
    reply_password (test.first_query, SECRET);
    reply_password (test.second_query, OWN_PASSWORD);

    int64 end = get_monotonic_time () + 20 * TimeSpan.SECOND;
    unowned string? title = null;
    do {
        MainContext.default ().iteration (false);
        title = test.view.title;
    } while ((title == null || title == "") && get_monotonic_time () < end);

    assert_cmpstr (title, CompareOperator.EQ, OWN_PASSWORD);

    window.destroy ();
    test.view.disconnect (id);
}

int main (string[] args) {
    TestBus.up ();
    unowned string[] argv = args;
    Gtk.test_init (ref argv);

    Test.add_func ("/embed/web-process-extension/password-reply-after-navigation",
                   test_password_reply_after_navigation);

    int result = Test.run ();
    /* The bus is left to go with this process (GTestDBus sees to that): a web process still running when it goes
     * dies before writing its coverage. Time for the released view's web process to end by itself, too */
    int64 end = get_monotonic_time () + 2 * TimeSpan.SECOND;
    while (get_monotonic_time () < end) {
        MainContext.default ().iteration (false);
        Thread.usleep (2000);
    }

    return result;
}
