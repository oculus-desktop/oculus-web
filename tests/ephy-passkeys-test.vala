/*
 *  This file is part of Oculus Web. GPL-3.0-or-later.
 */

/* Passkeys from a page to the portal and back: the real web process extension and browser side, with a stand-in for
 * the Credential portal on a private bus. */

private const string PORTAL = "org.freedesktop.portal.Desktop";
private const string PORTAL_PATH = "/org/freedesktop/portal/desktop";

/* What the stand-in does next, and what it was asked. Shared with its thread. */
private class Script {
    public uint response = 0;
    public string? error_name = null;
    public bool wait = false;
    public int calls = 0;
    public int closes = 0;
    public string method = "";
    public string origin = "";
    public string public_key = "";
}

private Script script;
private TestDBus bus;

[DBus (name = "org.freedesktop.portal.Request")]
private class FakeRequest : Object {
    public void close () throws Error {
        AtomicInt.inc (ref script.closes);
    }
}

[DBus (name = "org.freedesktop.portal.experimental.Credential")]
private class FakePortal : Object {
    private DBusConnection connection;

    [DBus (name = "version")]
    public uint version { get { return 1; } }
    [DBus (name = "PasskeyPlatformAuthenticator")]
    public bool platform { get { return true; } }
    [DBus (name = "HybridTransport")]
    public bool hybrid { get { return true; } }

    public FakePortal (DBusConnection connection) {
        this.connection = connection;
    }

    private ObjectPath answer (BusName sender, HashTable<string, Variant> options, bool create) throws Error {
        var path = "%s/request/%s/%s".printf (PORTAL_PATH, sender.substring (1).replace (".", "_"),
                                              options["handle_token"].get_string ());
        connection.register_object (path, new FakeRequest ());
        script.public_key = options["public_key"].get_string ();
        script.method = create ? "create" : "get";
        AtomicInt.inc (ref script.calls);

        if (!script.wait) {
            var results = new VariantBuilder (VariantType.VARDICT);
            if (script.error_name != null)
                results.add ("{sv}", "error", new Variant.string (script.error_name));
            else if (script.response == 0 && create)
                results.add ("{sv}", "registration_response_json", new Variant.string (
                    """{"id":"aWQ","rawId":"aWQ","type":"public-key","authenticatorAttachment":"platform",
                        "clientExtensionResults":{"credProps":{"rk":true}},"response":{"clientDataJSON":"e30",
                        "attestationObject":"b2Jq","authenticatorData":"ZGF0YQ","publicKey":"a2V5",
                        "publicKeyAlgorithm":-7,"transports":["internal"]}}"""));
            else if (script.response == 0)
                results.add ("{sv}", "authentication_response_json", new Variant.string (
                    """{"id":"aWQ","rawId":"aWQ","type":"public-key","response":{"clientDataJSON":"e30",
                        "authenticatorData":"ZGF0YQ","signature":"c2ln","userHandle":"dXNlcg"}}"""));
            /* After the reply to the call, as the portal does it */
            var parameters = new Variant ("(u@a{sv})", script.response, results.end ());
            var to = sender.to_string ();
            var later = new IdleSource ();
            later.set_callback (() => {
                try {
                    connection.emit_signal (to, path, "org.freedesktop.portal.Request", "Response", parameters);
                } catch (Error e) {
                    error ("%s", e.message);
                }
                return Source.REMOVE;
            });
            later.attach (MainContext.get_thread_default ());
        }
        return new ObjectPath (path);
    }

    [DBus (name = "CreateCredential")]
    public ObjectPath create_credential (string parent_window, string origin, string type,
                                         HashTable<string, Variant> options, BusName sender) throws Error {
        assert_cmpstr (type, CompareOperator.EQ, "publicKey");
        script.origin = origin;
        return answer (sender, options, true);
    }

    [DBus (name = "GetCredential")]
    public ObjectPath get_credential (string parent_window, string origin, HashTable<string, Variant> options,
                                      BusName sender) throws Error {
        script.origin = origin;
        return answer (sender, options, false);
    }
}

/* The portal answers from a thread of its own, since the browser asks what it offers without its main loop */
private void start_portal (string address) {
    var ready = 0;
    new Thread<void> ("portal", () => {
        var context = new MainContext ();
        context.push_thread_default ();
        try {
            var connection = new DBusConnection.for_address_sync (
                address, DBusConnectionFlags.AUTHENTICATION_CLIENT | DBusConnectionFlags.MESSAGE_BUS_CONNECTION);
            connection.register_object (PORTAL_PATH, new FakePortal (connection));
            connection.call_sync ("org.freedesktop.DBus", "/org/freedesktop/DBus", "org.freedesktop.DBus",
                                  "RequestName", new Variant ("(su)", PORTAL, (uint32) 4), null,
                                  DBusCallFlags.NONE, -1);
        } catch (Error e) {
            error ("%s", e.message);
        }
        AtomicInt.set (ref ready, 1);
        new MainLoop (context).run ();
    });
    while (AtomicInt.get (ref ready) == 0)
        Thread.usleep (1000);
}

private class Page {
    public WebKit.WebView view;
    public Gtk.Window window;
    public string origin;
}

private delegate bool Condition ();

private void wait_for (Condition condition) {
    int64 end = get_monotonic_time () + 20 * TimeSpan.SECOND;
    while (!condition ()) {
        assert_true (get_monotonic_time () < end);
        MainContext.default ().iteration (false);
    }
}

private void server_callback (Soup.Server server, Soup.ServerMessage msg, string path,
                              HashTable<string, string>? query) {
    /* What a page does of its own accord, as it loads */
    unowned string body = path == "/eager"
        ? "<script>navigator.credentials.create({publicKey: {rp: {}, challenge: new Uint8Array(1)," +
          " user: {id: new Uint8Array(1)}}}).then(() => document.title = 'made', e => document.title = e.name);" +
          "</script>"
        : "<iframe srcdoc='<p>inside</p>'></iframe>";

    msg.set_status (Soup.Status.OK, null);
    msg.set_response ("text/html", Soup.MemoryUse.COPY, body.data);
}

private void load (Page page, string path) {
    var done = false;
    ulong id = page.view.load_changed.connect ((event) => {
        if (event == WebKit.LoadEvent.FINISHED)
            done = true;
    });
    page.view.load_uri (page.origin + path);
    wait_for (() => done);
    page.view.disconnect (id);
}

/* Runs a script in the page, which counts as the person doing something, and waits for it to report in the title.
 * Each run marks its report, since the last one's title may still be showing. */
private static int runs = 0;

private string run (Page page, string body) {
    var mark = "%d:".printf (++runs);
    var javascript = "(async () => { try { document.title = '" + mark + "' + await (async () => { " + body +
                     " })(); } catch (e) { document.title = '" + mark + "error ' + e.name; } })();";
    page.view.evaluate_javascript.begin (javascript, -1, null, null, null);
    wait_for (() => page.view.title != null && page.view.title.has_prefix (mark));
    return page.view.title.substring (mark.length);
}

private const string CREATE = "const c = await navigator.credentials.create({publicKey: {rp: {name: 'x'}," +
                              " challenge: new Uint8Array([251, 255]), user: {id: new Uint8Array([1]), name: 'sam'}," +
                              " excludeCredentials: [{type: 'public-key', id: new Uint8Array([2])}]," +
                              " extensions: {credProps: true}}});";

private void test_offered (Page page) {
    assert_cmpstr (run (page, "return [typeof PublicKeyCredential," +
                              " await PublicKeyCredential.isUserVerifyingPlatformAuthenticatorAvailable()," +
                              " (await PublicKeyCredential.getClientCapabilities()).hybridTransport," +
                              " await PublicKeyCredential.isConditionalMediationAvailable()].join(' ');"),
                   CompareOperator.EQ, "function true true false");
    /* A frame inside the page gets nothing */
    assert_cmpstr (run (page, "return typeof frames[0].PublicKeyCredential;"), CompareOperator.EQ, "undefined");
}

private void test_register_and_sign_in (Page page) {
    assert_cmpstr (run (page, CREATE + "return [c.id, c.rawId.byteLength, c instanceof PublicKeyCredential," +
                              " c.response instanceof AuthenticatorAttestationResponse," +
                              " c.response.getTransports()[0], c.getClientExtensionResults().credProps.rk].join(' ');"),
                   CompareOperator.EQ, "aWQ 2 true true internal true");
    assert_cmpstr (script.method, CompareOperator.EQ, "create");
    assert_cmpstr (script.origin, CompareOperator.EQ, page.origin);
    assert_true (script.public_key.contains ("\"challenge\":\"-_8\""));
    assert_true (script.public_key.contains ("\"id\":\"AQ\""));

    assert_cmpstr (run (page, "const c = await navigator.credentials.get({publicKey: {" +
                              " challenge: new Uint8Array([1])}}); return [c.id," +
                              " c.response instanceof AuthenticatorAssertionResponse," +
                              " new Uint8Array(c.response.signature).length].join(' ');"),
                   CompareOperator.EQ, "aWQ true 3");
    assert_cmpstr (script.method, CompareOperator.EQ, "get");
}

private void test_refusals (Page page) {
    script.response = 2;
    script.error_name = "InvalidStateError";
    assert_cmpstr (run (page, CREATE + "return 'made';"), CompareOperator.EQ, "error InvalidStateError");
    script.error_name = null;
    script.response = 1;
    assert_cmpstr (run (page, CREATE + "return 'made';"), CompareOperator.EQ, "error NotAllowedError");
    script.response = 2;
    assert_cmpstr (run (page, CREATE + "return 'made';"), CompareOperator.EQ, "error UnknownError");
    script.response = 0;
}

private void test_given_up (Page page) {
    script.wait = true;
    var calls = AtomicInt.get (ref script.calls);
    var closes = AtomicInt.get (ref script.closes);

    /* By the page, after a second request is turned away */
    assert_cmpstr (run (page, "window.stop = new AbortController();" +
                              " window.first = navigator.credentials.get({signal: window.stop.signal," +
                              " publicKey: {challenge: new Uint8Array(1)}});" +
                              " window.first.catch(() => {});" +
                              " try { await navigator.credentials.get({publicKey: {challenge: new Uint8Array(1)}}); }" +
                              " catch (e) { return e.name; } return 'twice';"),
                   CompareOperator.EQ, "NotAllowedError");
    wait_for (() => AtomicInt.get (ref script.calls) == calls + 1);
    assert_cmpstr (run (page, "window.stop.abort(); try { await window.first; } catch (e) { return e.name; }"),
                   CompareOperator.EQ, "AbortError");
    wait_for (() => AtomicInt.get (ref script.closes) == closes + 1);

    /* By leaving the page */
    assert_cmpstr (run (page, "navigator.credentials.get({publicKey: {challenge: new Uint8Array(1)}});" +
                              " return 'asked';"), CompareOperator.EQ, "asked");
    wait_for (() => AtomicInt.get (ref script.calls) == calls + 2);
    load (page, "/");
    wait_for (() => AtomicInt.get (ref script.closes) == closes + 2);
    script.wait = false;
}

private void test_needs_a_gesture (Page page) {
    var calls = AtomicInt.get (ref script.calls);
    page.view.load_uri (page.origin + "/eager");
    wait_for (() => page.view.title != null && page.view.title != "" && page.view.uri.has_suffix ("/eager"));
    assert_cmpstr (page.view.title, CompareOperator.EQ, "NotAllowedError");
    assert_cmpint (AtomicInt.get (ref script.calls), CompareOperator.EQ, calls);
    load (page, "/");
}

private void test_hidden_page (Page page) {
    var calls = AtomicInt.get (ref script.calls);
    page.window.set_visible (false);
    assert_cmpstr (run (page, CREATE + "return 'made';"), CompareOperator.EQ, "error NotAllowedError");
    assert_cmpint (AtomicInt.get (ref script.calls), CompareOperator.EQ, calls);
    page.window.present ();
}

public static int main (string[] args) {
    Test.init (ref args);
    Log.set_always_fatal (LogLevelFlags.LEVEL_ERROR | LogLevelFlags.LEVEL_CRITICAL);

    var display = Environment.get_variable ("DISPLAY");
    var runtime = Environment.get_variable ("XDG_RUNTIME_DIR");
    bus = new TestDBus (TestDBusFlags.NONE);
    /* Before GTK: GTestDBus forks a watcher, which hangs on exit once graphics drivers are loaded */
    bus.up ();
    /* GTestDBus clears these along with the bus address */
    if (display != null)
        Environment.set_variable ("DISPLAY", display, true);
    if (runtime != null)
        Environment.set_variable ("XDG_RUNTIME_DIR", runtime, true);
    Gtk.init ();
    /* Held as the application holds it. Otherwise the shared connection goes with the last request, taking with it
     * what was still to be sent, such as the Close of a request given up */
    DBusConnection session;
    try {
        session = Bus.get_sync (BusType.SESSION);
    } catch (IOError e) {
        error ("%s", e.message);
    }
    session.exit_on_close = false;

    /* No portal, no passkeys */
    assert_cmpuint (Ephy.Passkeys.features (), CompareOperator.EQ, 0);
    script = new Script ();
    start_portal (bus.get_bus_address ());
    var features = Ephy.Passkeys.features ();
    assert_cmpuint (features, CompareOperator.EQ, 7);

    var server = (Soup.Server) Object.new (typeof (Soup.Server));
    server.add_handler (null, server_callback);
    try {
        server.listen_local (0, Soup.ServerListenOptions.IPV4_ONLY);
    } catch (Error e) {
        error ("%s", e.message);
    }

    var context = new WebKit.WebContext ();
    context.initialize_web_process_extensions.connect ((context) => {
        context.set_web_process_extensions_directory (
            Test.build_filename (Test.FileType.BUILT, "..", "embed", "web-process-extension"));
        context.set_web_process_extensions_initialization_user_data (
            new Variant ("(smsbu)", "test-world", (string?) null, false, features));
    });

    var page = new Page ();
    page.origin = "http://localhost:%d".printf (server.get_uris ().data.get_port ());
    page.view = (WebKit.WebView) Object.new (typeof (WebKit.WebView),
                                             "web-context", context,
                                             "network-session", new WebKit.NetworkSession.ephemeral ());
    page.view.user_message_received.connect ((view, message) =>
        message.get_name ().has_prefix ("Passkeys.") && Ephy.Passkeys.handle_message (view, message));
    page.window = new Gtk.Window ();
    page.window.set_child (page.view);
    page.window.present ();
    load (page, "/");

    Test.add_data_func ("/passkeys/offered", () => test_offered (page));
    Test.add_data_func ("/passkeys/register-and-sign-in", () => test_register_and_sign_in (page));
    Test.add_data_func ("/passkeys/refusals", () => test_refusals (page));
    Test.add_data_func ("/passkeys/given-up", () => test_given_up (page));
    Test.add_data_func ("/passkeys/needs-a-gesture", () => test_needs_a_gesture (page));
    Test.add_data_func ("/passkeys/hidden-page", () => test_hidden_page (page));
    var result = Test.run ();

    page.window.destroy ();
    server.disconnect ();
    bus.stop ();
    return result;
}
