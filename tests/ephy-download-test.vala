/*
 *  Copyright © 2011 Igalia S.L.
 *
 *  This file is part of Epiphany. GPL-3.0-or-later.
 */

/* Not run: see meson.build */

private const string HTML_STRING = "testing-ephy-download";
private Uri base_uri;

private string get_uri_for_path (string path) {
    try {
        return Uri.parse_relative (base_uri, path, UriFlags.NONE).to_string ();
    } catch (UriError e) {
        assert_no_error (e);
        return "";
    }
}

private void server_callback (Soup.Server server, Soup.ServerMessage msg, string path,
                              HashTable<string, string>? query) {
    unowned Soup.MessageBody body = msg.get_response_body ();

    msg.set_status (path == "/cancelled" ? Soup.Status.BAD_GATEWAY : Soup.Status.OK, null);
    body.append (Soup.MemoryUse.COPY, HTML_STRING.data);
    body.complete ();
}

private class Fixture {
    public MainLoop loop = new MainLoop ();
    public Ephy.Download download;
    public string destination;
    public string source;

    public Fixture () {
        string tmp_filename = Ephy.file_tmp_filename (".ephy-download-XXXXXX", null);

        source = get_uri_for_path ("/default");
        download = new Ephy.Download.for_uri (source);
        destination = Path.build_filename (Ephy.file_tmp_dir (), tmp_filename);
        download.destination = destination;
    }
}

private void test_ephy_download_new () {
    var fixture = new Fixture ();

    assert_true (((Object) fixture.download) is Ephy.Download);
}

private void test_ephy_download_new_for_uri () {
    var fixture = new Fixture ();
    unowned WebKit.URIRequest request = fixture.download.get_webkit_download ().get_request ();

    assert_nonnull ((void*) request);
    assert_cmpstr (fixture.source, CompareOperator.EQ, request.get_uri ());
}

private void test_ephy_download_start () {
    var fixture = new Fixture ();

    ulong id = fixture.download.completed.connect ((download) => {
        assert_true (FileUtils.test (download.destination, FileTest.EXISTS));
        fixture.loop.quit ();
    });

    fixture.loop.run ();
    fixture.download.disconnect (id);
}

int main (string[] args) {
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
    try {
        Ephy.Shell.get_default ().register (null);
    } catch (Error e) {
    }

    var server = (Soup.Server) Object.new (typeof (Soup.Server));
    try {
        server.listen_local (0, Soup.ServerListenOptions.IPV4_ONLY);
    } catch (Error e) {
    }
    SList<Uri> uris = server.get_uris ();
    base_uri = uris.data;

    server.add_handler (null, server_callback);

    Test.add_func ("/embed/ephy-download/new", test_ephy_download_new);
    Test.add_func ("/embed/ephy-download/new_for_uri", test_ephy_download_new_for_uri);
    Test.add_func ("/embed/ephy-download/start", test_ephy_download_start);

    int ret = Test.run ();

    TestC.object_unref ((void*) Ephy.Shell.get_default ());
    Ephy.file_helpers_shutdown ();

    return ret;
}
