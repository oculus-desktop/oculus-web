/*
 *  This file is part of Epiphany. GPL-3.0-or-later.
 */

/* The history, passwords, encoding, security and bookmark dialogs of a browser window. */

private Ephy.Window window;

/* A self-signed certificate for secure.example, public part only */
private const string CERTIFICATE =
    "-----BEGIN CERTIFICATE-----\n" +
    "MIIDOzCCAiOgAwIBAgIUSiNm1UeSfBjbe5eI/YJ7YUq+58gwDQYJKoZIhvcNAQEL\n" +
    "BQAwLzEXMBUGA1UEAwwOc2VjdXJlLmV4YW1wbGUxFDASBgNVBAoMC0V4YW1wbGUg\n" +
    "T3JnMCAXDTI2MTIyNTE4MjUzOFoYDzIxMjYxMjAxMTgyNTM4WjAvMRcwFQYDVQQD\n" +
    "DA5zZWN1cmUuZXhhbXBsZTEUMBIGA1UECgwLRXhhbXBsZSBPcmcwggEiMA0GCSqG\n" +
    "SIb3DQEBAQUAA4IBDwAwggEKAoIBAQDPRe3IfTFn61tu54RFPGOykqeC42ly1ZCS\n" +
    "KtMcMolSt9YHv/eG22n/wzVlQzG4JaEgdHoAngwgqduZ/2/IDQ7E4RmlusgYcogn\n" +
    "FybP9v23D+cNQPctdLXSPuTHS90evAdfYXQvPqLBf2r49Twpi0WL3E2Srjs51fHw\n" +
    "rW/au3gVjXCVK4g0WxoQIk1QdlPon/D93iymZCKbQUxTCWS9Fhn/RRZI4k2/qXkW\n" +
    "fL5Fpz0tCJEzwVGlTSMOKrr+pQv9IHzEJf4eQK8BRgCf63mO0PIFeEIzAQv+MbYZ\n" +
    "d08UPSW23q7DLAC9iNar8xMF8upaFRwfTfBJg09Hp8B1SdSZPMcRAgMBAAGjTTBL\n" +
    "MB0GA1UdDgQWBBQhmfo0GUao9W5dZoEZYStYjoOsbjAPBgNVHRMBAf8EBTADAQH/\n" +
    "MBkGA1UdEQQSMBCCDnNlY3VyZS5leGFtcGxlMA0GCSqGSIb3DQEBCwUAA4IBAQDB\n" +
    "gHwf1WB9gDnkTSjmzl0LK8oXHHh3x4ZsfQQRhVPyjeu8jORgVV/Baefv9jMN8vtG\n" +
    "AFhEraN5M+eTP6BmXvV9C5VcmUn7F1n+JLoconWy+avftdTkIqyRnvaNXmsppiJk\n" +
    "FpE3eh3BIPMDTSDIi6p3kPhwTvaVwLmKE8qQrRUsy2ZC5Gl0XDJz5/A71oIAvQw/\n" +
    "OJAMC7BCl2Uadeo+YIgMG9tbR/7Xnn2YrJfABnkxyr4JJXCvDnAq+wskOA84bBAz\n" +
    "3+TdFGWm0oL7Itr8c39svea93MbRut/MgCNIkMbxHpR0HIliikySV9Ftcpjgz7vZ\n" +
    "PpaGYKKzcgEfB7el/Vmj\n" +
    "\n-----END CERTIFICATE-----\n";

private unowned Ephy.HistoryService history () {
    return Ephy.EmbedShell.get_default ().get_global_history_service ();
}

private void visit (string url) {
    bool done = false;
    history ().add_visit (new Ephy.HistoryPageVisit (url, get_real_time (), Ephy.HistoryPageVisitType.TYPED), null,
                          (object, result) => {
        done = true;
    });
    Ui.wait_until (() => done, "the visit to be stored");
}

private uint stored_urls () {
    uint n = 0;
    bool done = false;
    var substrings = new GLib.List<string> ();
    history ().find_urls (-1, -1, uint.MAX, 0, (owned) substrings, Ephy.HistorySortType.MOST_RECENTLY_VISITED, null,
                          (object, result) => {
        try {
            n = ((Ephy.HistoryService) object).find_urls_finish (result).length ();
        } catch (Error e) {
            assert_no_error (e);
        }
        done = true;
    });
    Ui.wait_until (() => done, "the history");
    return n;
}

private uint rows (Gtk.Widget dialog) {
    return Ui.all (dialog, typeof (Ephy.HistoryDialogRow)).length;
}

private string clipboard_text () {
    string? text = null;
    bool done = false;
    window.get_clipboard ().read_text_async.begin (null, (object, result) => {
        try {
            text = ((Gdk.Clipboard) object).read_text_async.end (result);
        } catch (Error e) {
            assert_no_error (e);
        }
        done = true;
    });
    Ui.wait_until (() => done, "the clipboard");
    return text ?? "";
}

private void respond (Gtk.ResponseType response) {
    Ui.spin (200);
    Ui.question ().response (response);
    Ui.spin (200);
}

private void test_history (void* fixture) {
    for (int i = 1; i <= 4; i++)
        visit ("https://site%d.example/page".printf (i));

    Ephy.Shell.get_default ().activate_action ("history", null);
    Ui.spin (500);
    unowned Adw.Dialog dialog = (Adw.Dialog) Ui.dialog (window, typeof (Ephy.HistoryDialog));
    assert_nonnull (dialog);
    Ui.wait_until (() => rows (dialog) == 4, "four rows");

    /* Searching */
    unowned Gtk.SearchEntry entry = (Gtk.SearchEntry) Ui.find (dialog, typeof (Gtk.SearchEntry));
    entry.text = "site3";
    Ui.wait_until (() => rows (dialog) == 1, "one search result");
    entry.text = "nothing-like-this";
    Ui.wait_until (() => rows (dialog) == 0, "no search results");
    entry.text = "";
    Ui.wait_until (() => rows (dialog) == 4, "the rows again");

    unowned Ephy.HistoryDialogRow first = (Ephy.HistoryDialogRow) Ui.find (dialog, typeof (Ephy.HistoryDialogRow));
    ((Gtk.Button) first.get_copy_url_button ()).clicked ();
    assert_cmpstr (clipboard_text (), CompareOperator.EQ, first.url);

    /* A row opens its page in a new tab */
    int tabs = window.get_tab_view ().n_pages;
    ((Gtk.ListBox) first.get_parent ()).row_activated (first);
    Ui.spin (100);
    assert_cmpint (window.get_tab_view ().n_pages, CompareOperator.EQ, tabs + 1);

    /* Selecting: the buttons follow what is checked */
    Ui.button (dialog, "Select Items").clicked ();
    unowned Gtk.Button open = Ui.button (dialog, "Open");
    unowned Gtk.Button remove = Ui.button (dialog, "Delete");
    assert_false (open.sensitive);
    assert_false (remove.sensitive);
    ((Gtk.ListBox) first.get_parent ()).row_activated (first);
    assert_true (((Gtk.CheckButton) first.get_check_button ()).active);
    assert_true (open.sensitive);
    Ui.button (dialog, "Select All").clicked ();
    tabs = window.get_tab_view ().n_pages;
    open.clicked ();
    Ui.spin (100);
    assert_cmpint (window.get_tab_view ().n_pages, CompareOperator.EQ, tabs + 4);
    Ui.button (dialog, "Select None").clicked ();
    assert_false (remove.sensitive);

    /* Deleting one */
    ((Gtk.ListBox) first.get_parent ()).row_activated (first);
    remove.clicked ();
    Ui.wait_until (() => rows (dialog) == 3, "a row to go");
    assert_cmpuint (stored_urls (), CompareOperator.EQ, 3);

    /* Cancelling selection unchecks everything */
    Ui.button (dialog, "Select Items").clicked ();
    first = (Ephy.HistoryDialogRow) Ui.find (dialog, typeof (Ephy.HistoryDialogRow));
    ((Gtk.CheckButton) first.get_check_button ()).active = true;
    Ui.button (dialog, "Cancel").clicked ();
    assert_false (((Gtk.CheckButton) first.get_check_button ()).active);

    /* Clearing what a search shows leaves the rest */
    entry.text = first.url.replace ("https://", "");
    Ui.wait_until (() => rows (dialog) == 1, "one row");
    Ui.button (dialog, "Clear").clicked ();
    respond (Gtk.ResponseType.ACCEPT);
    Ui.wait_until (() => rows (dialog) == 0, "the row to go");
    assert_cmpuint (stored_urls (), CompareOperator.EQ, 2);

    entry.text = "";
    Ui.wait_until (() => rows (dialog) == 2, "the others");
    Ui.button (dialog, "Clear").clicked ();
    respond (Gtk.ResponseType.CANCEL);
    assert_cmpuint (stored_urls (), CompareOperator.EQ, 2);
    Ui.button (dialog, "Clear").clicked ();
    respond (Gtk.ResponseType.ACCEPT);
    Ui.wait_until (() => rows (dialog) == 0, "an empty history");
    assert_cmpuint (stored_urls (), CompareOperator.EQ, 0);
    assert_false (Ui.button (dialog, "Select Items").sensitive);

    dialog.force_close ();
    Ui.spin (100);
}

private unowned Ephy.PasswordManager passwords () {
    return Ephy.EmbedShell.get_default ().get_password_manager ();
}

private GLib.List<Ephy.PasswordRecord> logins () {
    var records = new GLib.List<Ephy.PasswordRecord> ();
    bool done = false;
    passwords ().query (null, null, null, null, null, null, false, null, (object, result) => {
        try {
            records = passwords ().query_finish (result);
        } catch (Error e) {
            assert_no_error (e);
        }
        done = true;
    });
    Ui.wait_until (() => done, "the passwords");
    return (owned) records;
}

private GenericArray<unowned Gtk.Widget> expanders (Gtk.Widget dialog) {
    return Ui.all (dialog, typeof (Adw.ExpanderRow));
}

private void test_passwords (void* fixture) {
    passwords ().save ("https://one.example", "https://one.example", "alice", "alice", "first", "user", "pass", true);
    passwords ().save ("https://two.example", "https://two.example", "bob", "bob", "second", "user", "pass", true);
    assert_cmpuint (logins ().length (), CompareOperator.EQ, 2);

    Ui.act (window, "win.passwords");
    Ui.spin (500);
    unowned Adw.Dialog dialog = (Adw.Dialog) Ui.dialog (window, typeof (Ephy.PasswordsView));
    assert_nonnull (dialog);
    Ui.wait_until (() => expanders (dialog).length == 2, "two passwords");

    var found = expanders (dialog);
    unowned Adw.ExpanderRow alice = (Adw.ExpanderRow) found[0];
    assert_cmpstr (alice.title, CompareOperator.EQ, "https://one.example");
    assert_cmpstr (alice.subtitle, CompareOperator.EQ, "alice");

    Ui.button (alice, "Copy password").clicked ();
    assert_cmpstr (clipboard_text (), CompareOperator.EQ, "first");
    Ui.button (alice, "Copy username").clicked ();
    assert_cmpstr (clipboard_text (), CompareOperator.EQ, "alice");

    /* Search */
    unowned Ephy.DataView data = (Ephy.DataView) Ui.find (dialog, typeof (Ephy.DataView));
    unowned Gtk.SearchEntry entry = (Gtk.SearchEntry) Ui.find (data, typeof (Gtk.SearchEntry));
    entry.text = "bob";
    Ui.wait_until (() => data.search_text == "bob", "the search");
    Ui.spin (200);
    assert_true (data.has_search_results);
    assert_false (found[0].get_child_visible ());
    assert_true (found[1].get_child_visible ());
    entry.text = "nobody";
    Ui.wait_until (() => data.search_text == "nobody", "the search");
    assert_false (data.has_search_results);
    entry.text = "";
    Ui.spin (300);

    /* Editing */
    var entries = Ui.all (alice, typeof (Adw.EntryRow));
    unowned Adw.EntryRow username = (Adw.EntryRow) entries[0];
    unowned Adw.EntryRow password = (Adw.EntryRow) entries[1];
    username.text = "carol";
    username.apply ();
    assert_cmpstr (alice.subtitle, CompareOperator.EQ, "carol");
    password.text = "changed";
    password.apply ();
    Ui.spin (800);
    bool edited = false;
    var records = logins ();
    foreach (unowned Ephy.PasswordRecord record in records) {
        if (record.username == "carol" && record.password == "changed")
            edited = true;
    }
    assert_true (edited);

    /* Removing one */
    Ui.wait_until (() => expanders (dialog).length == 2, "the refreshed list");
    Ui.button (expanders (dialog)[0], "Remove Password").clicked ();
    Ui.wait_until (() => expanders (dialog).length == 1, "a password to go");
    assert_cmpuint (logins ().length (), CompareOperator.EQ, 1);

    /* Clearing all asks first */
    unowned Gtk.Button clear = Ui.button (dialog, "Clear All");
    clear.clicked ();
    respond (Gtk.ResponseType.CANCEL);
    assert_cmpuint (logins ().length (), CompareOperator.EQ, 1);
    clear.clicked ();
    respond (Gtk.ResponseType.ACCEPT);
    Ui.wait_until (() => expanders (dialog).length == 0, "an empty list");
    Ui.wait_until (() => logins ().length () == 0, "the passwords to be forgotten");
    assert_false (data.has_data);

    dialog.force_close ();
    Ui.spin (100);
}

private unowned Ephy.WebView view () {
    return window.active_child.web_view;
}

/* The action does nothing until the tab holds an HTML document, so it is asked again until the dialog is up */
private unowned Adw.Dialog open_encoding () {
    Ui.wait_until (() => {
        Ui.act (window, "win.encoding");
        return Ui.find (window, typeof (Ephy.EncodingDialog)) != null;
    }, "the encoding dialog");
    return (Adw.Dialog) Ui.find (window, typeof (Ephy.EncodingDialog));
}

private void test_encoding (void* fixture) {
    /* Blank and about: pages have no encoding to choose, so the page comes from a server */
    var server = new Soup.Server (null);
    server.add_handler (null, (server, message, path, query) => {
        message.set_status (200, null);
        message.set_response ("text/html", Soup.MemoryUse.COPY, "<title>Encoded page</title>".data);
    });
    try {
        server.listen_local (0, Soup.ServerListenOptions.IPV4_ONLY);
    } catch (Error e) {
        assert_no_error (e);
    }
    view ().load_uri (server.get_uris ().data.to_string () + "encoded");
    Ui.wait_until (() => view ().title == "Encoded page", "the page");

    unowned Adw.Dialog dialog = open_encoding ();
    assert_nonnull (dialog);
    unowned Gtk.Switch automatic = (Gtk.Switch) Ui.find (dialog, typeof (Gtk.Switch));
    unowned Gtk.Stack stack = (Gtk.Stack) Ui.find (dialog, typeof (Gtk.Stack));
    assert_true (automatic.active);
    assert_false (stack.sensitive);

    automatic.active = false;
    assert_true (stack.sensitive);
    Ui.button (dialog, "Show All…").clicked ();
    var found = Ui.all (stack, typeof (Ephy.EncodingRow));
    assert_cmpuint (found.length, CompareOperator.GT, 10);
    unowned Ephy.EncodingRow chosen = (Ephy.EncodingRow) found[found.length - 1];
    unowned Gtk.ListBoxRow row = (Gtk.ListBoxRow) chosen.get_parent ();
    ((Gtk.ListBox) row.get_parent ()).row_activated (row);
    assert_cmpstr (view ().get_custom_charset (), CompareOperator.EQ, chosen.encoding.encoding);
    dialog.force_close ();
    Ui.spin (100);

    /* The choice is shown again, with the recent and related encodings */
    dialog = open_encoding ();
    automatic = (Gtk.Switch) Ui.find (dialog, typeof (Gtk.Switch));
    assert_false (automatic.active);
    assert_cmpuint (Ui.all (dialog, typeof (Ephy.EncodingRow)).length, CompareOperator.GT, found.length);
    automatic.active = true;
    assert_null (view ().get_custom_charset ());
    dialog.force_close ();
    Ui.spin (100);
}

private Ephy.Permission permission (Ephy.PermissionType type, string origin) {
    return Ephy.EmbedShell.get_default ().get_permissions_manager ().get_permission (type, origin);
}

private void test_security (void* fixture) {
    TlsCertificate certificate;
    try {
        certificate = new TlsCertificate.from_pem (CERTIFICATE, -1);
    } catch (Error e) {
        error ("%s", e.message);
    }

    unowned Adw.Dialog dialog = (Adw.Dialog) Ephy.SecurityDialog.create ("https://secure.example/x", certificate,
                                                                         (TlsCertificateFlags) 0,
                                                                         Ephy.SecurityLevel.STRONG_SECURITY);
    dialog.present (window);
    Ui.spin (300);
    unowned Adw.StatusPage status = (Adw.StatusPage) Ui.find (dialog, typeof (Adw.StatusPage));
    assert_cmpstr (status.title, CompareOperator.EQ, "secure.example");
    assert_true (status.description.contains ("secure"));

    /* Each row is a permission of this site */
    string origin = "https://secure.example";
    Ephy.PermissionType[] types = {
        Ephy.PermissionType.SHOW_NOTIFICATIONS, Ephy.PermissionType.SAVE_PASSWORD,
        Ephy.PermissionType.ACCESS_LOCATION, Ephy.PermissionType.ACCESS_MICROPHONE,
        Ephy.PermissionType.ACCESS_WEBCAM, Ephy.PermissionType.ACCESS_DISPLAY, Ephy.PermissionType.AUTOPLAY_POLICY
    };
    string[] titles = {
        "Notifications", "Password Saving", "Location Access", "Microphone Access", "Webcam Access",
        "Display Access", "Media Autoplay"
    };
    for (int i = 0; i < types.length; i++) {
        unowned Adw.ComboRow combo = (Adw.ComboRow) Ui.row (dialog, titles[i]);
        combo.selected = 0;
        assert_cmpint ((int) permission (types[i], origin), CompareOperator.EQ, (int) Ephy.Permission.PERMIT);
        combo.selected = 1;
        assert_cmpint ((int) permission (types[i], origin), CompareOperator.EQ, (int) Ephy.Permission.DENY);
        combo.selected = 2;
        assert_cmpint ((int) permission (types[i], origin), CompareOperator.EQ, (int) Ephy.Permission.UNDECIDED);
    }

    /* Advertisements only remember what differs from the setting for every site */
    unowned Adw.ComboRow ads = (Adw.ComboRow) Ui.row (dialog, "Advertisements");
    ads.selected = 1;
    assert_cmpint ((int) permission (Ephy.PermissionType.SHOW_ADS, origin), CompareOperator.EQ, (int) Ephy.Permission.DENY);
    ads.selected = 0;
    assert_cmpint ((int) permission (Ephy.PermissionType.SHOW_ADS, origin), CompareOperator.EQ, (int) Ephy.Permission.UNDECIDED);

    /* The certificate */
    Ui.button (dialog, "View Certificate…").clicked ();
    Ui.spin (300);
    unowned Adw.Dialog details = (Adw.Dialog) Ui.dialog (window, typeof (Ephy.CertificateDialog));
    assert_nonnull (details);
    assert_true (Ui.has_label (details, "has been verified"));
    assert_true (Ui.has_label (details, "No problems have been detected"));
    assert_true (Ui.has_label (details, "secure.example"));
    unowned Adw.ButtonRow more = (Adw.ButtonRow) Ui.row (details, "Show More");
    more.activated ();
    assert_false (more.get_ancestor (typeof (Adw.PreferencesGroup)).visible);
    details.force_close ();
    dialog.force_close ();
    Ui.spin (100);

    /* A certificate with errors says each of them */
    var flags = TlsCertificateFlags.BAD_IDENTITY | TlsCertificateFlags.EXPIRED | TlsCertificateFlags.UNKNOWN_CA |
                TlsCertificateFlags.GENERIC_ERROR | TlsCertificateFlags.REVOKED | TlsCertificateFlags.INSECURE |
                TlsCertificateFlags.NOT_ACTIVATED;
    var broken = new Ephy.CertificateDialog ("https://secure.example/", certificate, flags,
                                             Ephy.SecurityLevel.UNACCEPTABLE_CERTIFICATE);
    broken.present (window);
    Ui.spin (300);
    assert_true (Ui.has_label (broken, "has not been verified"));
    assert_true (Ui.has_label (broken, "does not match this website"));
    assert_true (Ui.has_label (broken, "has expired"));
    assert_true (Ui.has_label (broken, "has been revoked"));
    assert_true (Ui.has_label (broken, "still in the future"));
    broken.force_close ();

    /* A page without TLS has no certificate to show */
    dialog = (Adw.Dialog) Ephy.SecurityDialog.create ("http://plain.example/", null, (TlsCertificateFlags) 0,
                                                      Ephy.SecurityLevel.NO_SECURITY);
    dialog.present (window);
    Ui.spin (200);
    status = (Adw.StatusPage) Ui.find (dialog, typeof (Adw.StatusPage));
    assert_true (status.description.contains ("no security"));
    unowned Gtk.Button? view_certificate = Ui.find_button (dialog, "View Certificate…");
    assert_true (view_certificate == null || !view_certificate.visible);
    dialog.force_close ();
    Ui.spin (100);
}

private unowned Ephy.BookmarksManager bookmarks () {
    return Ephy.Shell.get_default ().get_bookmarks_manager ();
}

private Ephy.BookmarksDialog sidebar () {
    return (Ephy.BookmarksDialog) Ui.find (window, typeof (Ephy.BookmarksDialog));
}

private uint mapped (Gtk.Widget widget, Type type) {
    uint n = 0;
    var found = Ui.all (widget, type);
    foreach (unowned Gtk.Widget child in found.data) {
        if (child.get_mapped ())
            n++;
    }
    return n;
}

private void test_bookmarks (void* fixture) {
    var server = new Soup.Server (null);
    server.add_handler (null, (server, message, path, query) => {
        message.set_status (200, null);
        message.set_response ("text/html", Soup.MemoryUse.COPY, "<title>Served page</title>".data);
    });
    try {
        server.listen_local (0, Soup.ServerListenOptions.IPV4_ONLY);
    } catch (Error e) {
        assert_no_error (e);
    }
    var address = server.get_uris ().data.to_string () + "bookmarked";
    view ().load_uri (address);
    Ui.wait_until (() => view ().title == "Served page", "the page");

    /* Bookmarking the page */
    Ui.act (window, "win.bookmark-page");
    Ui.spin (300);
    unowned Adw.Dialog properties = (Adw.Dialog) Ui.dialog (window, typeof (Ephy.BookmarkProperties));
    assert_nonnull (properties);
    unowned Adw.EntryRow name = (Adw.EntryRow) Ui.row (properties, "Name");
    unowned Adw.EntryRow url = (Adw.EntryRow) Ui.row (properties, "Address");
    assert_cmpstr (name.text, CompareOperator.EQ, "Served page");
    assert_cmpstr (url.text, CompareOperator.EQ, address);
    url.text = "nonsense";
    assert_true (url.has_css_class ("error"));
    url.text = "";
    assert_true (url.has_css_class ("error"));
    url.text = "https://";
    assert_true (url.has_css_class ("error"));
    url.text = address;
    assert_false (url.has_css_class ("error"));
    name.text = "Kept";

    /* With a new tag */
    ((Adw.ActionRow) Ui.row (properties, "Tags")).activated ();
    Ui.spin (300);
    unowned Adw.EntryRow tag = (Adw.EntryRow) Ui.row (properties, "Add Tag");
    tag.text = "Reading";
    tag.entry_activated ();
    assert_cmpstr (tag.text, CompareOperator.EQ, "");
    assert_nonnull (Ui.find_row (properties, "Reading"));
    Ui.act (properties, "bookmark-properties.save-bookmark");
    Ui.spin (500);
    unowned Ephy.Bookmark? bookmark = bookmarks ().get_bookmark_by_url (address);
    assert_nonnull (bookmark);
    assert_cmpstr (bookmark.title, CompareOperator.EQ, "Kept");
    assert_true (bookmark.has_tag ("Reading"));
    assert_true (bookmarks ().tag_exists ("Reading"));

    var plain = new Ephy.Bookmark ("https://plain.example/", "Plain", new Sequence<string> (), "plain-bookmark");
    bookmarks ().add_bookmark (plain);

    /* The sidebar: a row for the tag and one for the untagged bookmark */
    Ui.act (window, "win.bookmarks");
    Ui.spin (500);
    var dialog = sidebar ();
    assert_true (window.get_show_sidebar ());
    Ui.wait_until (() => mapped (dialog, typeof (Ephy.BookmarkTagRow)) == 1, "the tag row");
    assert_cmpuint (mapped (dialog, typeof (Ephy.BookmarkRow)), CompareOperator.EQ, 1);

    /* Editing mode shows the row buttons */
    Ui.button (dialog, "Edit").clicked ();
    Ui.spin (100);
    assert_nonnull (Ui.find_button (dialog, "Done"));
    Ui.button (dialog, "Done").clicked ();

    /* Into the tag and back */
    unowned Ephy.BookmarkTagRow tag_row = (Ephy.BookmarkTagRow) Ui.find (dialog, typeof (Ephy.BookmarkTagRow));
    tag_row.activated ();
    Ui.spin (500);
    assert_true (Ui.has_label (dialog, "Reading"));
    assert_cmpuint (mapped (dialog, typeof (Ephy.BookmarkRow)), CompareOperator.EQ, 1);
    Ui.act (dialog, "dialog.tag-detail-back");
    Ui.spin (500);

    /* Search finds bookmarks and tags by name */
    unowned Gtk.SearchEntry search = (Gtk.SearchEntry) Ui.find (dialog, typeof (Gtk.SearchEntry));
    search.text = "Kept";
    Ui.spin (500);
    assert_cmpuint (mapped (dialog, typeof (Ephy.BookmarkRow)), CompareOperator.EQ, 1);
    search.text = "zzzz";
    Ui.spin (500);
    assert_cmpuint (mapped (dialog, typeof (Ephy.BookmarkRow)), CompareOperator.EQ, 0);
    search.text = "";
    Ui.spin (500);

    /* A new tag and its removal show up */
    bookmarks ().create_tag ("Later");
    Ui.spin (300);
    assert_cmpuint (mapped (dialog, typeof (Ephy.BookmarkTagRow)), CompareOperator.EQ, 2);
    plain.add_tag ("Later");
    Ui.spin (300);
    assert_cmpuint (mapped (dialog, typeof (Ephy.BookmarkRow)), CompareOperator.EQ, 0);
    plain.remove_tag ("Later");
    Ui.spin (300);
    assert_cmpuint (mapped (dialog, typeof (Ephy.BookmarkRow)), CompareOperator.EQ, 1);
    bookmarks ().delete_tag ("Later");
    Ui.spin (300);
    assert_false (bookmarks ().tag_exists ("Later"));

    /* A click on a row's remove button removes, and the toast puts it back */
    bookmarks ().remove_bookmark (plain);
    Ui.spin (300);
    assert_null (bookmarks ().get_bookmark_by_url ("https://plain.example/"));
    assert_cmpuint (mapped (dialog, typeof (Ephy.BookmarkRow)), CompareOperator.EQ, 0);
    Ui.button (window, "Undo").clicked ();
    Ui.spin (300);
    assert_nonnull (bookmarks ().get_bookmark_by_url ("https://plain.example/"));

    /* The bookmarked page opens from its row */
    view ().load_uri ("about:blank");
    Ui.spin (300);
    unowned Ephy.BookmarkTagRow reading = (Ephy.BookmarkTagRow) Ui.find (dialog, typeof (Ephy.BookmarkTagRow));
    reading.activated ();
    Ui.spin (300);
    Ephy.BookmarkRow? target = null;
    var found = Ui.all (dialog, typeof (Ephy.BookmarkRow));
    foreach (unowned Gtk.Widget widget in found.data) {
        if (widget.get_mapped () && ((Ephy.BookmarkRow) widget).bookmark.title == "Kept")
            target = (Ephy.BookmarkRow) widget;
    }
    assert_nonnull (target);
    target.activated ();
    Ui.wait_until (() => view ().title == "Served page", "the bookmarked page");

    /* Its properties, from the same page: it exists, so it can be removed */
    if (window.get_show_sidebar ())
        Ui.act (window, "win.bookmarks");
    Ui.spin (300);
    Ui.act (window, "win.bookmark-page");
    Ui.spin (300);
    properties = (Adw.Dialog) Ui.dialog (window, typeof (Ephy.BookmarkProperties));
    assert_cmpstr (((Adw.EntryRow) Ui.row (properties, "Name")).text, CompareOperator.EQ, "Kept");
    Ui.act (properties, "bookmark-properties.remove-bookmark");
    Ui.spin (500);
    assert_null (bookmarks ().get_bookmark_by_url (address));
    assert_false (window.get_show_sidebar ());
    server.disconnect ();
}

private void test_privacy_report (void* fixture) {
    Ui.act (window, "win.privacy-report");
    unowned Adw.Dialog dialog = (Adw.Dialog) Ui.dialog (window, typeof (Ephy.PrivacyReport));
    assert_true (Ui.has_label (dialog, "prevented 0 trackers"));
    unowned Gtk.Stack stack = (Gtk.Stack) Ui.find (dialog, typeof (Gtk.Stack));
    assert_cmpstr (stack.visible_child_name, CompareOperator.EQ, "no-trackers-page");
    dialog.force_close ();
    Ui.spin (100);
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
    if (!Ui.init (ref argv, "ephy-dialogs"))
        return 77;
    Ui.start_shell ();
    var suite = new TestSuite ("dialogs");
    Fixtures.add (suite, "history-dialog", set_up, test_history, tear_down);
    Fixtures.add (suite, "passwords-view", set_up, test_passwords, tear_down);
    Fixtures.add (suite, "encoding-dialog", set_up, test_encoding, tear_down);
    Fixtures.add (suite, "security-dialog", set_up, test_security, tear_down);
    Fixtures.add (suite, "bookmarks", set_up, test_bookmarks, tear_down);
    Fixtures.add (suite, "privacy-report", set_up, test_privacy_report, tear_down);
    TestSuite.get_root ().add_suite ((owned) suite);

    int result = Test.run ();

    Ui.finish (result);
    return result;
}
