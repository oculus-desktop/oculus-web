/*
 *  This file is part of Epiphany. GPL-3.0-or-later.
 */

/* The website data page of the preferences, over the cookies and local storage a local site really left behind. */

private const string COOKIES = "Cookies";
private const string STORAGE = "Local storage data";

private string origin;

private void server_callback (Soup.Server server, Soup.ServerMessage msg, string path,
                              HashTable<string, string>? query) {
    msg.set_status (Soup.Status.OK, null);
    msg.get_response_headers ().append ("Set-Cookie", "a=1; Max-Age=3600");
    msg.set_response ("text/html", Soup.MemoryUse.COPY,
                      "<script>localStorage.setItem('k', 'v'); document.title = 'stored';</script>".data);
}

private void spin (uint milliseconds) {
    var loop = new MainLoop ();
    Timeout.add (milliseconds, () => {
        loop.quit ();
        return Source.REMOVE;
    });
    loop.run ();
}

private void widgets_of_type (Gtk.Widget widget, Type type, GenericArray<unowned Gtk.Widget> found) {
    if (!widget.get_child_visible () || !widget.visible)
        return;
    if (widget.get_type ().is_a (type))
        found.add (widget);
    for (unowned Gtk.Widget? child = widget.get_first_child (); child != null; child = child.get_next_sibling ())
        widgets_of_type (child, type, found);
}

private unowned Gtk.CheckButton? check (Gtk.Widget view, string label) {
    var found = new GenericArray<unowned Gtk.Widget> ();
    widgets_of_type (view, typeof (Gtk.CheckButton), found);
    foreach (unowned Gtk.Widget widget in found) {
        unowned Gtk.CheckButton button = (Gtk.CheckButton) widget;
        if (button.label == label)
            return button;
    }
    return null;
}

/* The rows come once WebKit has listed the data, and leave while it lists it again */
private unowned Gtk.CheckButton wait_for (Gtk.Widget view, string label) {
    for (int i = 0; i < 200; i++) {
        unowned Gtk.CheckButton? button = check (view, label);
        if (button != null)
            return button;
        spin (50);
    }
    error ("No row named %s", label);
}

private uint count (Gtk.Widget view, string label) {
    var found = new GenericArray<unowned Gtk.Widget> ();
    widgets_of_type (view, typeof (Gtk.CheckButton), found);
    uint n = 0;
    foreach (unowned Gtk.Widget widget in found) {
        if (((Gtk.CheckButton) widget).label == label)
            n++;
    }
    return n;
}

private void expand_all (Gtk.Widget view) {
    var found = new GenericArray<unowned Gtk.Widget> ();
    widgets_of_type (view, typeof (Gtk.TreeExpander), found);
    foreach (unowned Gtk.Widget widget in found)
        ((Gtk.TreeExpander) widget).list_row.expanded = true;
    spin (200);
}

private uint stored (WebKit.WebsiteDataTypes types) {
    var loop = new MainLoop ();
    uint n = 0;
    unowned WebKit.WebsiteDataManager manager =
        Ephy.EmbedShell.get_default ().get_network_session ().get_website_data_manager ();

    manager.fetch.begin (types, null, (object, result) => {
        try {
            n = manager.fetch.end (result).length ();
        } catch (Error e) {
            assert_no_error (e);
        }
        loop.quit ();
    });
    loop.run ();
    return n;
}

private void test_clear_data () {
    unowned Settings settings = Ephy.settings_get (Prefs.EPHY_PREFS_SCHEMA);
    settings.set_int (Prefs.EPHY_PREFS_ACTIVE_CLEAR_DATA_ITEMS, 0);

    var web_view = (Ephy.WebView) Ephy.WebView.new_view ();
    var page_window = new Gtk.Window ();
    page_window.child = web_view;
    page_window.present ();
    web_view.load_uri (origin);
    for (int i = 0; i < 200 && web_view.title != "stored"; i++)
        spin (50);
    assert_cmpstr (web_view.title, CompareOperator.EQ, "stored");
    spin (1000);
    assert_cmpuint (stored (WebKit.WebsiteDataTypes.COOKIES), CompareOperator.EQ, 1);
    assert_cmpuint (stored (WebKit.WebsiteDataTypes.LOCAL_STORAGE), CompareOperator.EQ, 1);

    var view = new ClearDataView ();
    var window = new Adw.Window ();
    window.set_default_size (600, 600);
    var navigation = new Adw.NavigationView ();
    navigation.add (view);
    window.content = navigation;
    window.present ();

    unowned Gtk.CheckButton cookies = wait_for (view, COOKIES);
    assert_false (cookies.active);
    assert_cmpuint (count (view, "127.0.0.1"), CompareOperator.EQ, 0);

    /* Checking a kind checks its sites, and is remembered */
    expand_all (view);
    assert_cmpuint (count (view, "127.0.0.1"), CompareOperator.GE, 2);
    cookies = wait_for (view, COOKIES);
    cookies.active = true;
    spin (100);
    unowned Gtk.CheckButton site = wait_for (view, "127.0.0.1");
    assert_true (site.active);
    assert_cmpint (settings.get_int (Prefs.EPHY_PREFS_ACTIVE_CLEAR_DATA_ITEMS), CompareOperator.EQ, 0x001);

    /* Unchecking a site unchecks its kind; checking the last one checks it again */
    site.active = false;
    spin (100);
    assert_false (wait_for (view, COOKIES).active);
    site.active = true;
    spin (100);
    assert_true (wait_for (view, COOKIES).active);

    /* Only the checked kind is cleared */
    var found = new GenericArray<unowned Gtk.Widget> ();
    widgets_of_type (view, typeof (Gtk.Button), found);
    unowned Gtk.Button? clear = null;
    foreach (unowned Gtk.Widget widget in found) {
        if (((Gtk.Button) widget).label == "_Clear Data")
            clear = (Gtk.Button) widget;
    }
    assert_nonnull ((void*) clear);
    clear.clicked ();
    assert_cmpstr (web_view.title, CompareOperator.EQ, "stored");
    spin (1000);
    assert_cmpuint (stored (WebKit.WebsiteDataTypes.COOKIES), CompareOperator.EQ, 0);
    assert_cmpuint (stored (WebKit.WebsiteDataTypes.LOCAL_STORAGE), CompareOperator.EQ, 1);

    /* A search opens the kinds it finds sites in */
    unowned Gtk.CheckButton storage = wait_for (view, STORAGE);
    assert_false (storage.active);
    var entries = new GenericArray<unowned Gtk.Widget> ();
    var bars = new GenericArray<unowned Gtk.Widget> ();
    widgets_of_type (view, typeof (Gtk.SearchBar), bars);
    ((Gtk.SearchBar) bars[0]).search_mode_enabled = true;
    spin (300);
    widgets_of_type (view, typeof (Gtk.SearchEntry), entries);
    ((Gtk.SearchEntry) entries[0]).text = "127.0";
    spin (1000);
    assert_nonnull ((void*) check (view, "127.0.0.1"));

    /* A search that finds no site leaves the kinds, and a checked kind it hides sites of is not cleared whole */
    ((Gtk.SearchEntry) entries[0]).text = "nowhere";
    spin (1000);
    assert_null ((void*) check (view, "127.0.0.1"));
    wait_for (view, STORAGE).active = true;
    spin (100);
    clear.clicked ();
    spin (1000);
    assert_cmpuint (stored (WebKit.WebsiteDataTypes.LOCAL_STORAGE), CompareOperator.EQ, 1);

    window.destroy ();
    page_window.destroy ();
}

int main (string[] args) {
    string? directory = null;
    try {
        directory = DirUtils.make_tmp ("ephy-clear-data-XXXXXX");
    } catch (FileError e) {
    }

    Environment.set_variable ("GSETTINGS_BACKEND", "memory", true);
    Environment.set_variable ("WEBKIT_DISABLE_COMPOSITING_MODE", "1", false);
    Environment.set_variable ("XDG_DATA_HOME", directory, true);
    Environment.set_variable ("XDG_CONFIG_HOME", directory, true);
    Environment.set_variable ("XDG_CACHE_HOME", directory, true);

    TestBus.up ();
    unowned string[] argv = args;
    Gtk.test_init (ref argv);
    Log.set_always_fatal (LogLevelFlags.LEVEL_CRITICAL | LogLevelFlags.LEVEL_ERROR);
    Ephy.debug_init ();
    try {
        if (!Ephy.file_helpers_init (Path.build_filename (directory, "profile"), Ephy.FileHelpersFlags.ENSURE_EXISTS))
            return 1;
    } catch (Error e) {
        return 1;
    }
    Ephy.Shell._create_instance (Ephy.EmbedShellMode.BROWSER);
    Ephy.Shell.get_default ().set_flags (ApplicationFlags.NON_UNIQUE);
    try {
        Ephy.Shell.get_default ().register (null);
    } catch (Error e) {
        assert_no_error (e);
    }
    Ephy.settings_get (Prefs.EPHY_PREFS_WEB_SCHEMA).set_boolean (Prefs.EPHY_PREFS_WEB_ENABLE_ADBLOCK, false);

    string[] no_filters = {};
    Ephy.settings_get (Prefs.EPHY_PREFS_SCHEMA).set_strv (Prefs.EPHY_PREFS_CONTENT_FILTERS, no_filters);

    var server = (Soup.Server) Object.new (typeof (Soup.Server));
    server.add_handler (null, server_callback);
    try {
        server.listen_local (0, Soup.ServerListenOptions.IPV4_ONLY);
    } catch (Error e) {
        assert_no_error (e);
    }
    SList<Uri> uris = server.get_uris ();
    origin = "http://127.0.0.1:%d/".printf (uris.data.get_port ());

    Ephy.EmbedShell.get_default ().get_web_context ().initialize_web_process_extensions.connect_after ((context) => {
        context.set_web_process_extensions_directory (Config.BUILD_ROOT + "/embed/web-process-extension");
    });

    Test.add_func ("/src/preferences/clear-data", test_clear_data);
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
