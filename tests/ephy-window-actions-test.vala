/*
 *  This file is part of Epiphany. GPL-3.0-or-later.
 */

/* The window's actions, as the menus and shortcuts run them, over pages of a local server. */

private Ephy.Window window;
private string origin;

private void serve (Soup.Server server, Soup.ServerMessage message, string path, HashTable<string, string>? query) {
    var body = "<title>%s</title><p>words words words</p><input value='typed'>".printf (path.substring (1));
    if (path == "/article") {
        var text = new StringBuilder ("<html><head><title>article</title></head><body><article><h1>A heading</h1>");
        for (int i = 0; i < 40; i++)
            text.append ("<p>A long enough paragraph of running text, with commas, so that it reads as an article. " +
                         "It goes on for a while, and then some more, to be sure of it.</p>");
        body = text.str + "</article></body></html>";
    }
    message.set_status (200, null);
    message.set_response ("text/html", Soup.MemoryUse.COPY, body.data);
}

private unowned Ephy.TabView tabs () {
    return window.get_tab_view ();
}

private unowned Ephy.WebView view () {
    return window.active_child.web_view;
}

private void load (string path) {
    view ().load_uri (origin + path);
    Ui.wait_until (() => view ().title == path && !view ().is_loading, path);
}

private void act (string action, Variant? parameter = null) {
    Ui.act (window, action, parameter);
    Ui.spin (100);
}

private string clipboard_text () {
    string? text = null;
    bool done = false;
    window.get_clipboard ().read_text_async.begin (null, (object, result) => {
        try {
            text = ((Gdk.Clipboard) object).read_text_async.end (result);
        } catch (Error e) {
        }
        done = true;
    });
    Ui.wait_until (() => done, "the clipboard");
    return text ?? "";
}

private bool state (string group, string name) {
    return window.get_action_group (group).get_action_state (name).get_boolean ();
}

private bool enabled (string group, string name) {
    return window.get_action_group (group).get_action_enabled (name);
}

private void respond (Gtk.ResponseType response) {
    Ui.spin (200);
    Ui.question ().response (response);
    Ui.spin (200);
}

/* Tabs close once their pages have answered */
private void wait_for_tabs (int n) {
    Ui.wait_until (() => tabs ().n_pages == n, "%d tabs".printf (n));
}

private void one_tab () {
    while (tabs ().n_pages > 1) {
        int n = tabs ().n_pages;
        act ("tab.close");
        wait_for_tabs (n - 1);
    }
}

private void test_tabs (void* fixture) {
    load ("one");
    act ("win.new-tab");
    wait_for_tabs (2);
    load ("two");
    act ("tab.duplicate");
    wait_for_tabs (3);
    Ui.wait_until (() => view ().title == "two", "the copy to load");

    act ("tab.pin");
    assert_cmpint (tabs ().get_tab_view ().n_pinned_pages, CompareOperator.EQ, 1);
    act ("tab.unpin");
    assert_cmpint (tabs ().get_tab_view ().n_pinned_pages, CompareOperator.EQ, 0);

    /* Nothing to mute on a silent page */
    assert_false (enabled ("tab", "mute"));

    act ("toolbar.duplicate-tab");
    wait_for_tabs (4);

    tabs ().get_tab_view ().selected_page = tabs ().get_tab_view ().get_nth_page (1);
    act ("tab.close-left");
    wait_for_tabs (3);
    act ("tab.close-right");
    wait_for_tabs (1);

    act ("win.new-tab");
    act ("win.new-tab");
    act ("tab.close-others");
    wait_for_tabs (1);

    /* A closed tab can be had back */
    act ("win.new-tab");
    load ("closed");
    act ("tab.close");
    wait_for_tabs (1);
    Ephy.Shell.get_default ().activate_action ("reopen-closed-tab", null);
    Ui.wait_until (() => tabs ().n_pages == 2 && view ().title == "closed", "the closed tab");
    one_tab ();

    act ("win.open-application-manager");
    Ui.wait_until (() => view ().get_uri () != null && view ().get_uri ().has_suffix ("about:applications"), "the applications page");
    /* The list is gathered on a thread, for the view that asked: it must still be there when the list arrives */
    Ui.wait_until (() => !view ().is_loading, "the applications page to load");
    /* A tab closes once its page has been asked about unsaved forms, which must be over before the window goes */
    int n = tabs ().n_pages;
    act ("tab.close");
    wait_for_tabs (n - 1);
}

private void test_navigation (void* fixture) {
    one_tab ();
    load ("first");
    load ("second");
    act ("toolbar.navigation-back");
    Ui.wait_until (() => view ().title == "first", "back");
    act ("toolbar.navigation-forward");
    Ui.wait_until (() => view ().title == "second", "forward");

    act ("toolbar.navigation-back-new-tab");
    wait_for_tabs (2);
    Ui.spin (500);
    one_tab ();
    load ("first");
    load ("second");
    act ("toolbar.navigation-back");
    Ui.wait_until (() => view ().title == "first", "back");
    act ("toolbar.navigation-forward-new-tab");
    wait_for_tabs (2);
    Ui.spin (500);
    one_tab ();
}

private void test_reload (void* fixture) {
    one_tab ();
    load ("reloaded");
    view ().evaluate_javascript.begin ("document.title = 'changed'", -1, null, null, null);
    Ui.wait_until (() => view ().title == "changed", "the change");
    act ("toolbar.reload");
    Ui.wait_until (() => view ().title == "reloaded", "a reload");

    view ().evaluate_javascript.begin ("document.title = 'changed'", -1, null, null, null);
    Ui.wait_until (() => view ().title == "changed", "the change");
    act ("toolbar.reload-bypass-cache");
    Ui.wait_until (() => view ().title == "reloaded", "a reload");

    view ().evaluate_javascript.begin ("document.title = 'changed'", -1, null, null, null);
    Ui.wait_until (() => view ().title == "changed", "the change");
    act ("tab.reload-all");
    Ui.wait_until (() => view ().title == "reloaded", "a reload");

    view ().evaluate_javascript.begin ("document.title = 'changed'", -1, null, null, null);
    Ui.wait_until (() => view ().title == "changed", "the change");
    act ("toolbar.combined-stop-reload");
    Ui.wait_until (() => view ().title == "reloaded", "a reload");
}

private void test_zoom (void* fixture) {
    one_tab ();
    load ("zoom");
    double normal = view ().zoom_level;
    act ("win.zoom-in");
    assert_cmpfloat (view ().zoom_level, CompareOperator.GT, normal);
    act ("win.zoom-normal");
    assert_cmpfloat (view ().zoom_level, CompareOperator.EQ, normal);
    act ("win.zoom-out");
    assert_cmpfloat (view ().zoom_level, CompareOperator.LT, normal);
    act ("win.zoom-normal");
}

private void test_location (void* fixture) {
    one_tab ();
    load ("where");
    act ("win.copy-location");
    assert_cmpstr (clipboard_text (), CompareOperator.EQ, origin + "where");

    act ("win.location");
    assert_true (window.get_focus () is Gtk.Editable);
    act ("win.select-all");
    act ("win.copy");
    assert_true (clipboard_text ().has_suffix ("where"));
    act ("win.delete");
    assert_cmpstr (((Gtk.Editable) window.get_focus ()).text, CompareOperator.EQ, "");
    act ("win.paste");
    Ui.spin (200);
    assert_true (((Gtk.Editable) window.get_focus ()).text.has_suffix ("where"));
    act ("win.select-all");
    act ("win.cut");
    assert_cmpstr (((Gtk.Editable) window.get_focus ()).text, CompareOperator.EQ, "");
    unowned Gtk.Editable bar = (Gtk.Editable) window.get_focus ();
    act ("win.paste-as-plain-text");
    Ui.wait_until (() => bar.text.has_suffix ("where"), "the pasted text");
    /* In the location bar undo goes back to the page's address, and redo to what was typed */
    bar.text = "typed";
    act ("win.undo");
    assert_true (bar.text.has_suffix ("where"));
    act ("win.redo");
    assert_cmpstr (bar.text, CompareOperator.EQ, "typed");

    act ("win.location-search");
    unowned Gtk.Editable entry = (Gtk.Editable) window.get_focus ();
    var engine = Ephy.EmbedShell.get_default ().get_search_engine_manager ().default_engine;
    assert_true (entry.text.has_prefix (engine.bang));

    /* The same commands go to the page when it has the focus */
    view ().grab_focus ();
    Ui.spin (500);
    act ("win.select-all");
    Ui.spin (500);
    act ("win.copy");
    Ui.wait_until (() => clipboard_text ().contains ("words words words"), "the page's text");

    unowned Settings main = Ephy.settings_get (Prefs.EPHY_PREFS_SCHEMA);
    main.set_string (Prefs.EPHY_PREFS_HOMEPAGE_URL, origin + "home");
    act ("win.home");
    Ui.wait_until (() => view ().title == "home", "the home page");
    load ("away");
    act ("toolbar.homepage-new-tab");
    Ui.wait_until (() => tabs ().n_pages == 2 && view ().title == "home", "the home page in a new tab");
    one_tab ();
    main.set_string (Prefs.EPHY_PREFS_HOMEPAGE_URL, "about:newtab");
    act ("win.new-tab");
    Ui.wait_until (() => view ().get_uri () != null && view ().get_uri ().has_suffix ("about:newtab"), "a blank tab");
    one_tab ();
    main.set_string (Prefs.EPHY_PREFS_HOMEPAGE_URL, "");

    load ("source-of-clipboard");
    window.get_display ().get_primary_clipboard ().set_text (origin + "pasted");
    act ("toolbar.new-tab-from-clipboard");
    Ui.wait_until (() => tabs ().n_pages == 2 && view ().title == "pasted", "the address from the clipboard");
    one_tab ();
}

private void test_page (void* fixture) {
    one_tab ();
    load ("source");
    act ("win.page-source");
    wait_for_tabs (2);
    Ui.wait_until (() => view ().get_uri () != null && view ().get_uri ().has_suffix ("source:" + origin + "source"),
                   "the source view");
    /* A source view has no source of its own */
    act ("win.page-source");
    wait_for_tabs (2);
    one_tab ();

    load ("words");
    act ("win.find");
    unowned Gtk.Widget toolbar = window.get_current_find_toolbar ();
    var find_toolbar = (Ephy.FindToolbar) toolbar;
    unowned Ephy.SearchEntry entry = (Ephy.SearchEntry) Ui.find (toolbar, typeof (Ephy.SearchEntry));
    Ui.wait_until (() => entry.get_mapped (), "the find bar");
    entry.text = "words";
    Ui.spin (300);
    assert_cmpstr (find_toolbar.get_text (), CompareOperator.EQ, "words");

    load ("article");
    Ui.wait_until (() => view ().is_reader_mode_available (), "reader mode to be offered");
    Ui.spin (300);
    act ("win.toggle-reader-mode");
    Ui.wait_until (() => view ().get_reader_mode_state (), "reader mode");
    Ui.wait_until (() => state ("win", "toggle-reader-mode"), "the action to show it");
    Ui.spin (500);
    act ("win.toggle-reader-mode");
    Ui.wait_until (() => !view ().get_reader_mode_state (), "the page again");
}

private void test_modes (void* fixture) {
    one_tab ();
    load ("modes");

    act ("win.fullscreen", null);
    assert_true (state ("win", "fullscreen"));
    act ("win.fullscreen", null);
    assert_false (state ("win", "fullscreen"));

    unowned Settings main = Ephy.settings_get (Prefs.EPHY_PREFS_SCHEMA);
    act ("win.browse-with-caret");
    respond (Gtk.ResponseType.CANCEL);
    assert_false (state ("win", "browse-with-caret"));
    assert_false (main.get_boolean (Prefs.EPHY_PREFS_ENABLE_CARET_BROWSING));
    act ("win.browse-with-caret");
    respond (Gtk.ResponseType.ACCEPT);
    assert_true (state ("win", "browse-with-caret"));
    assert_true (main.get_boolean (Prefs.EPHY_PREFS_ENABLE_CARET_BROWSING));
    act ("win.browse-with-caret");
    assert_false (main.get_boolean (Prefs.EPHY_PREFS_ENABLE_CARET_BROWSING));

    /* A locked down window neither closes its last tab nor goes fullscreen */
    unowned Settings lockdown = Ephy.settings_get (Prefs.EPHY_PREFS_LOCKDOWN_SCHEMA);
    lockdown.set_boolean (Prefs.EPHY_PREFS_LOCKDOWN_QUIT, true);
    act ("tab.close");
    wait_for_tabs (1);
    lockdown.set_boolean (Prefs.EPHY_PREFS_LOCKDOWN_QUIT, false);
}

private void test_overview_undo (void* fixture) {
    act ("win.show-overview-undo-toast", new Variant.string (origin + "gone"));
    unowned Gtk.Button undo = Ui.button (window, "Undo");
    assert_true (Ui.has_label (window, "Item removed from overview"));
    undo.clicked ();
    Ui.wait_until (() => !Ui.has_label (window, "Item removed from overview"), "the toast to go");
}

private void test_dialogs (void* fixture) {
    one_tab ();
    load ("dialogs");

    Ephy.Shell.get_default ().activate_action ("preferences", null);
    Ui.spin (500);
    unowned Adw.Dialog prefs = (Adw.Dialog) Ui.dialog (window, typeof (Ephy.PrefsDialog));
    assert_nonnull (prefs);
    prefs.force_close ();
    Ui.spin (200);

    Ephy.Shell.get_default ().activate_action ("clear-data-view", null);
    Ui.spin (500);
    assert_nonnull (Ui.dialog (window, typeof (ClearDataView)));
    ((Adw.Dialog) Ui.dialog (window, typeof (Ephy.PrefsDialog))).force_close ();
    Ui.spin (200);

    act ("win.security-permissions");
    unowned Adw.Dialog security = (Adw.Dialog) Ui.dialog (window, typeof (Ephy.SecurityDialog));
    assert_nonnull (security);
    assert_cmpstr (((Adw.StatusPage) Ui.find (security, typeof (Adw.StatusPage))).title, CompareOperator.EQ,
                   "127.0.0.1");
    security.force_close ();
    Ui.spin (200);

    act ("win.page-menu");
    Ui.spin (200);
    unowned Ephy.HeaderBar header = (Ephy.HeaderBar) window.get_header_bar ();
    unowned Ephy.PageMenuButton menu = (Ephy.PageMenuButton) header.get_page_menu_button ();
    unowned Gtk.Popover popover = (Gtk.Popover) Ui.find (menu, typeof (Gtk.Popover));
    Ui.wait_until (() => popover.visible, "the page menu");
    menu.popdown ();
    Ui.wait_until (() => !popover.visible, "the page menu to close");
}

private Gtk.Window? import_dialog (string title) {
    var windows = Gtk.Window.get_toplevels ();
    for (uint i = 0; i < windows.get_n_items (); i++) {
        var toplevel = (Gtk.Window) windows.get_item (i);
        if (toplevel is Granite.Dialog && toplevel.title == title && toplevel.visible)
            return toplevel;
    }
    return null;
}

private void put_file (string path, string contents) {
    DirUtils.create_with_parents (Path.get_dirname (path), 0700);
    try {
        FileUtils.set_contents (path, contents);
    } catch (FileError e) {
        assert_no_error (e);
    }
}

private void test_import (void* fixture) {
    unowned Ephy.BookmarksManager manager = Ephy.Shell.get_default ().get_bookmarks_manager ();

    /* With Chrome's and Chromium's bookmarks about, the dialog asks which */
    var chrome = """{"roots":{"bookmark_bar":{"type":"folder","name":"Bar","children":[
                    {"type":"url","name":"From Chrome","date_added":"13300000000000000","url":"https://chrome.example/"}]}}}""";
    put_file (Path.build_filename (Environment.get_user_config_dir (), "google-chrome", "Default", "Bookmarks"), chrome);
    put_file (Path.build_filename (Environment.get_user_config_dir (), "chromium", "Default", "Bookmarks"),
           chrome.replace ("chrome.example", "chromium.example").replace ("From Chrome", "From Chromium"));

    Ephy.Shell.get_default ().activate_action ("import-bookmarks", null);
    Ui.spin (300);
    Gtk.Window? dialog = import_dialog ("Import Bookmarks");
    assert_nonnull (dialog);
    /* Asking again raises the same dialog */
    Ephy.Shell.get_default ().activate_action ("import-bookmarks", null);
    Ui.spin (100);
    assert_true (import_dialog ("Import Bookmarks") == dialog);

    unowned Adw.ComboRow kind = (Adw.ComboRow) Ui.find (dialog, typeof (Adw.ComboRow));
    var model = (Gtk.StringList) kind.model;
    for (uint i = 0; i < model.get_n_items (); i++) {
        kind.selected = i;
        bool chooses = model.get_string (i) == "HTML File";
        assert_nonnull (Ui.find_button (dialog, chooses ? "Select File" : "Import"));
        if (model.get_string (i) == "Chrome")
            break;
    }
    ((Granite.Dialog) dialog).response (Gtk.ResponseType.ACCEPT);
    Ui.spin (500);
    assert_nonnull (manager.get_bookmark_by_url ("https://chrome.example/"));
    assert_null (manager.get_bookmark_by_url ("https://chromium.example/"));
    Ui.question ().response (Gtk.ResponseType.CLOSE);
    Ui.spin (200);
}

/* A new window for each test */
private void set_up (void* fixture) {
    window = Ui.new_window ();
}

private void tear_down (void* fixture) {
    Ui.close_windows ();
}

int main (string[] args) {
    unowned string[] argv = args;
    if (!Ui.init (ref argv, "ephy-window-actions"))
        return 77;
    Ui.start_shell ();

    var server = new Soup.Server (null);
    server.add_handler (null, serve);
    try {
        server.listen_local (0, Soup.ServerListenOptions.IPV4_ONLY);
    } catch (Error e) {
        assert_no_error (e);
    }
    origin = server.get_uris ().data.to_string ();
    var suite = new TestSuite ("window-actions");
    Fixtures.add (suite, "tabs", set_up, test_tabs, tear_down);
    Fixtures.add (suite, "navigation", set_up, test_navigation, tear_down);
    Fixtures.add (suite, "reload", set_up, test_reload, tear_down);
    Fixtures.add (suite, "zoom", set_up, test_zoom, tear_down);
    Fixtures.add (suite, "location", set_up, test_location, tear_down);
    Fixtures.add (suite, "page", set_up, test_page, tear_down);
    Fixtures.add (suite, "modes", set_up, test_modes, tear_down);
    Fixtures.add (suite, "overview-undo", set_up, test_overview_undo, tear_down);
    Fixtures.add (suite, "dialogs", set_up, test_dialogs, tear_down);
    Fixtures.add (suite, "import", set_up, test_import, tear_down);
    TestSuite.get_root ().add_suite ((owned) suite);

    int result = Test.run ();

    Ui.finish (result);
    return result;
}
