/*
 *  Copyright © 2012 Igalia S.L.
 *
 *  This file is part of Epiphany. GPL-3.0-or-later.
 */

private WebKit.NetworkSession network_session;
private string base_uri;

/* The watchdog runs from here until clear() */
private class SnapshotTestData {
    public MainLoop loop = new MainLoop ();
    public string? snapshot_path;
    public Error? error;
    private uint timeout_id;

    public SnapshotTestData () {
        timeout_id = Timeout.add_seconds_once (10, on_watchdog_timeout);
    }

    public void request (Ephy.SnapshotService service, WebKit.WebView view, Cancellable? cancellable) {
        service.get_snapshot_path_async (view, cancellable, (source, result) => {
            try {
                snapshot_path = ((Ephy.SnapshotService) source).get_snapshot_path_finish (result);
            } catch (Error e) {
                error = e;
            }
            loop.quit ();
        });
    }

    public void clear () {
        Source.remove (timeout_id);
    }
}

private void on_watchdog_timeout () {
    GLib.error ("Test timed out waiting for snapshot operation");
}

private WebKit.WebView create_web_view () {
    return (WebKit.WebView) Object.new (typeof (WebKit.WebView), "network-session", network_session);
}

private void server_callback (Soup.Server server, Soup.ServerMessage msg, string path,
                              HashTable<string, string>? query) {
    /* "/app" changes its own address while loading */
    unowned string html = path.has_suffix ("/app")
        ? "<html><body style='background-color: green;'><h1>Snapshot Test</h1><script>history.replaceState(null, '', '#inbox');</script></body></html>"
        : "<html><body style='background-color: green;'><h1>Snapshot Test</h1></body></html>";
    unowned Soup.MessageBody body = msg.get_response_body ();

    msg.set_status (Soup.Status.OK, null);
    body.append_take (html.data);
    body.complete ();
}

/* A view and a watched request for each test of one snapshot */
private WebKit.WebView? view;
private SnapshotTestData? data;

private void set_up (void* fixture) {
    view = create_web_view ();
    data = new SnapshotTestData ();
}

private void tear_down (void* fixture) {
    data.clear ();
    data = null;
    view = null;
}

private void test_snapshot (void* fixture) {
    unowned Ephy.SnapshotService service = Ephy.SnapshotService.get_default ();
    string url = base_uri + "/snapshot";

    view.load_uri (url);

    data.request (service, view, null);
    data.loop.run ();

    assert_no_error (data.error);
    assert_nonnull ((void*) data.snapshot_path);
    assert_true (FileUtils.test (data.snapshot_path, FileTest.EXISTS));
}

private void test_cached_snapshot (void* fixture) {
    unowned Ephy.SnapshotService service = Ephy.SnapshotService.get_default ();
    string url = base_uri + "/snapshot";

    unowned string? cached_path = service.lookup_cached_snapshot_path (url);
    assert_nonnull ((void*) cached_path);
    assert_true (FileUtils.test (cached_path, FileTest.EXISTS));

    view.load_uri (url);

    data.request (service, view, null);
    data.loop.run ();

    assert_no_error (data.error);
    assert_cmpstr (data.snapshot_path, CompareOperator.EQ, cached_path);
}

/* A page that changes its address after loading, as mail.google.com does, keeps its preview under the loaded one */
private void test_changed_address (void* fixture) {
    unowned Ephy.SnapshotService service = Ephy.SnapshotService.get_default ();
    string url = base_uri + "/app";
    view.load_uri (url);

    service.get_snapshot_path_for_page_async (view, url, null, (source, result) => {
        try {
            data.snapshot_path = ((Ephy.SnapshotService) source).get_snapshot_path_finish (result);
        } catch (Error e) {
            data.error = e;
        }
        data.loop.quit ();
    });
    data.loop.run ();

    assert_no_error (data.error);
    assert_true (view.get_uri ().has_suffix ("#inbox"));
    var name = Checksum.compute_for_string (ChecksumType.MD5, url) + ".jpg";
    assert_cmpstr (Path.get_basename (data.snapshot_path), CompareOperator.EQ, name);
    assert_true (FileUtils.test (data.snapshot_path, FileTest.EXISTS));
}

private class MultiSnapshotData {
    public MainLoop loop = new MainLoop ();
    public uint remaining = 3;

    public void request (Ephy.SnapshotService service, WebKit.WebView view) {
        service.get_snapshot_path_async (view, null, (source, result) => {
            string? path = null;

            try {
                path = ((Ephy.SnapshotService) source).get_snapshot_path_finish (result);
            } catch (Error e) {
                assert_no_error (e);
            }
            assert_nonnull ((void*) path);
            assert_true (FileUtils.test (path, FileTest.EXISTS));

            remaining--;
            if (remaining == 0)
                loop.quit ();
        });
    }
}

private void test_many_snapshots () {
    unowned Ephy.SnapshotService service = Ephy.SnapshotService.get_default ();
    var views = new GenericArray<WebKit.WebView> ();
    var mdata = new MultiSnapshotData ();
    string[] paths = { "/page1", "/page2", "/page3" };

    uint timeout_id = Timeout.add_seconds_once (15, on_watchdog_timeout);

    for (int i = 0; i < 3; i++) {
        string url = base_uri + paths[i];
        var view = create_web_view ();

        views.add (view);
        view.load_uri (url);
        mdata.request (service, view);
    }

    mdata.loop.run ();

    Source.remove (timeout_id);
}

private void check_cancelled (SnapshotTestData data) {
    assert_null ((void*) data.snapshot_path);
    assert_error (data.error, IOError.quark (), IOError.CANCELLED);
}

private void test_snapshot_with_cancellable (void* fixture) {
    unowned Ephy.SnapshotService service = Ephy.SnapshotService.get_default ();
    string url = base_uri + "/with-cancellable";
    var cancellable = new Cancellable ();

    view.load_uri (url);

    data.request (service, view, cancellable);
    cancellable.cancel ();
    data.loop.run ();

    check_cancelled (data);
}

private void test_already_cancelled_snapshot (void* fixture) {
    unowned Ephy.SnapshotService service = Ephy.SnapshotService.get_default ();
    string url = base_uri + "/already-cancelled";
    var cancellable = new Cancellable ();

    view.load_uri (url);

    cancellable.cancel ();
    data.request (service, view, cancellable);
    data.loop.run ();

    check_cancelled (data);
}

private void test_delete_snapshot (void* fixture) {
    unowned Ephy.SnapshotService service = Ephy.SnapshotService.get_default ();
    string url = base_uri + "/to-delete";

    view.load_uri (url);

    data.request (service, view, null);
    data.loop.run ();

    assert_no_error (data.error);
    assert_nonnull ((void*) data.snapshot_path);
    assert_true (FileUtils.test (data.snapshot_path, FileTest.EXISTS));
    string saved_path = data.snapshot_path;

    service.delete_snapshot_for_url (url);

    /* Allow async delete callback to run */
    while (FileUtils.test (saved_path, FileTest.EXISTS))
        MainContext.default ().iteration (true);

    assert_false (FileUtils.test (saved_path, FileTest.EXISTS));
}

int main (string[] args) {
    /* Disable accelerated compositing for headless CI environments */
    Environment.set_variable ("WEBKIT_DISABLE_COMPOSITING_MODE", "1", false);
    Environment.set_variable ("GSETTINGS_BACKEND", "memory", true);
    Environment.set_variable ("NO_AT_BRIDGE", "1", true);
    Environment.set_variable ("GTK_A11Y", "none", true);

    TestBus.up ();
    Test.init (ref args);
    Test.log_set_fatal_handler (TestUtils.log_fatal_func);
    Gtk.init ();

    Ephy.debug_init ();

    try {
        Ephy.file_helpers_init (null, Ephy.FileHelpersFlags.TESTING_MODE | Ephy.FileHelpersFlags.ENSURE_EXISTS);
    } catch (Error e) {
        GLib.error ("Something wrong happened with ephy_file_helpers_init(): %s", e.message);
    }

    var server = (Soup.Server) Object.new (typeof (Soup.Server));
    server.add_handler (null, server_callback);
    try {
        server.listen_local (0, (Soup.ServerListenOptions) 0);
    } catch (Error e) {
        assert_no_error (e);
    }

    SList<Uri> uris = server.get_uris ();
    assert_nonnull ((void*) uris);
    base_uri = uris.data.to_string ();

    network_session = new WebKit.NetworkSession (Ephy.profile_dir (), Ephy.cache_dir ());

    Test.add_func ("/lib/ephy-snapshot-service/test_many_snapshots", test_many_snapshots);

    var suite = new TestSuite ("snapshot");
    Fixtures.add (suite, "test_snapshot", set_up, test_snapshot, tear_down);
    Fixtures.add (suite, "test_cached_snapshot", set_up, test_cached_snapshot, tear_down);
    Fixtures.add (suite, "test_changed_address", set_up, test_changed_address, tear_down);
    Fixtures.add (suite, "test_snapshot_with_cancellable", set_up, test_snapshot_with_cancellable, tear_down);
    Fixtures.add (suite, "test_already_cancelled_snapshot", set_up, test_already_cancelled_snapshot, tear_down);
    Fixtures.add (suite, "test_delete_snapshot", set_up, test_delete_snapshot, tear_down);
    TestSuite.get_root ().add_suite ((owned) suite);

    int ret = Test.run ();

    server.disconnect ();
    network_session = null;
    Ephy.file_helpers_shutdown ();
    TestBus.down ();

    return ret;
}
