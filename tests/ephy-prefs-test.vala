/*
 *  This file is part of Epiphany. GPL-3.0-or-later.
 */

/* The preferences dialog: what each row shows of the settings, and what using it changes. */

private Ephy.Window window;

private unowned Settings web_settings () {
    return Ephy.settings_get (Prefs.EPHY_PREFS_WEB_SCHEMA);
}

private unowned Settings main_settings () {
    return Ephy.settings_get (Prefs.EPHY_PREFS_SCHEMA);
}

private Ephy.PrefsDialog open_prefs () {
    var dialog = (Ephy.PrefsDialog) Object.new (typeof (Ephy.PrefsDialog));
    dialog.set_parent_window (window);
    dialog.present (window);
    Ui.spin (200);
    assert_true (dialog.get_parent_window () == window);
    return dialog;
}

private void close_prefs (Ephy.PrefsDialog dialog) {
    dialog.force_close ();
    Ui.spin (100);
}

private unowned Gtk.Widget general (Ephy.PrefsDialog dialog) {
    return Ui.find (dialog, typeof (PrefsGeneralPage));
}

/* Flips a switch row and checks the setting follows, both ways */
private void check_switch (Gtk.Widget page, string title, Settings settings, string key, bool inverted = false) {
    unowned Adw.SwitchRow row = (Adw.SwitchRow) Ui.row (page, title);
    bool was = row.active;
    assert_true (was == (settings.get_boolean (key) != inverted));

    row.active = !was;
    assert_true (settings.get_boolean (key) == (!was != inverted));
    settings.set_boolean (key, was != inverted);
    Ui.spin (20);
    assert_true (row.active == was);
}

private void test_switches (void* fixture) {
    var dialog = open_prefs ();
    unowned Gtk.Widget page = general (dialog);

    check_switch (page, "Block Advertisements", web_settings (), Prefs.EPHY_PREFS_WEB_ENABLE_ADBLOCK);
    check_switch (page, "Block Popup Windows", web_settings (), Prefs.EPHY_PREFS_WEB_ENABLE_POPUPS, true);
    check_switch (page, "Block Cookie Banners", web_settings (), Prefs.EPHY_PREFS_WEB_ENABLE_COOKIE_BANNER, true);
    check_switch (page, "Ask Where to Save Files Before Downloading", web_settings (),
                  Prefs.EPHY_PREFS_WEB_ASK_ON_DOWNLOAD);
    check_switch (page, "Mouse Gestures", web_settings (), Prefs.EPHY_PREFS_WEB_ENABLE_MOUSE_GESTURES);
    check_switch (page, "Switch Immediately to New Tabs", web_settings (), Prefs.EPHY_PREFS_WEB_SWITCH_TO_NEW_TAB);
    check_switch (page, "Touch Navigation Gestures", web_settings (),
                  Prefs.EPHY_PREFS_WEB_ENABLE_NAVIGATION_GESTURES);
    check_switch (page, "Spell Checking", web_settings (), Prefs.EPHY_PREFS_WEB_ENABLE_SPELL_CHECKING);
    check_switch (page, "Show Developer Actions", web_settings (), Prefs.EPHY_PREFS_WEB_SHOW_DEVELOPER_ACTIONS);
    check_switch (page, "Always Show Full URL", web_settings (), Prefs.EPHY_PREFS_WEB_ALWAYS_SHOW_FULL_URL);

    /* Starting in incognito mode leaves no tabs to restore */
    unowned Adw.SwitchRow incognito = (Adw.SwitchRow) Ui.row (page, "Start in Incognito Mode");
    unowned Adw.SwitchRow restore = (Adw.SwitchRow) Ui.row (page, "Restore Tabs on Startup");
    incognito.active = true;
    assert_true (main_settings ().get_boolean (Prefs.EPHY_PREFS_START_IN_INCOGNITO_MODE));
    assert_false (restore.sensitive);
    incognito.active = false;
    assert_true (restore.sensitive);
    restore.active = true;
    assert_cmpstr (main_settings ().get_string (Prefs.EPHY_PREFS_RESTORE_SESSION_POLICY), CompareOperator.EQ, "always");
    restore.active = false;
    assert_cmpstr (main_settings ().get_string (Prefs.EPHY_PREFS_RESTORE_SESSION_POLICY), CompareOperator.EQ, "crashed");

    /* The download folder follows the setting */
    unowned Settings state = Ephy.settings_get (Prefs.EPHY_PREFS_STATE_SCHEMA);
    var folder = Path.build_filename (Ui.directory, "Elsewhere");
    DirUtils.create (folder, 0700);
    state.set_string (Prefs.EPHY_PREFS_STATE_DOWNLOAD_DIR, folder);
    Ui.spin (20);
    assert_true (Ui.has_label (Ui.row (page, "Default Download Folder"), "Elsewhere"));

    close_prefs (dialog);
}

private void test_homepage (void* fixture) {
    var dialog = open_prefs ();
    unowned Gtk.Widget page = general (dialog);
    unowned Gtk.CheckButton newtab = (Gtk.CheckButton) Ui.find (Ui.row (page, "Most Visited Pages"), typeof (Gtk.CheckButton));
    unowned Gtk.CheckButton blank = (Gtk.CheckButton) Ui.find (Ui.row (page, "Blank Page"), typeof (Gtk.CheckButton));
    unowned Gtk.CheckButton custom = (Gtk.CheckButton) Ui.find (Ui.row (page, "Custom"), typeof (Gtk.CheckButton));
    unowned Gtk.Entry entry = (Gtk.Entry) Ui.find (Ui.row (page, "Custom"), typeof (Gtk.Entry));

    blank.active = true;
    assert_cmpstr (main_settings ().get_string (Prefs.EPHY_PREFS_HOMEPAGE_URL), CompareOperator.EQ, "about:newtab");

    custom.active = true;
    assert_true (entry.sensitive);
    entry.text = "https://start.example/";
    assert_cmpstr (main_settings ().get_string (Prefs.EPHY_PREFS_HOMEPAGE_URL), CompareOperator.EQ,
                   "https://start.example/");

    newtab.active = true;
    Ui.spin (20);
    assert_cmpstr (main_settings ().get_string (Prefs.EPHY_PREFS_HOMEPAGE_URL), CompareOperator.EQ, "");
    assert_cmpstr (entry.text, CompareOperator.EQ, "");
    assert_false (entry.sensitive);

    /* The clear icon empties the entry */
    custom.active = true;
    entry.text = "https://other.example/";
    Signal.emit_by_name (entry, "icon-release", Gtk.EntryIconPosition.SECONDARY);
    assert_cmpstr (entry.text, CompareOperator.EQ, "");
    close_prefs (dialog);

    /* A custom page set before the dialog opens is shown */
    main_settings ().set_string (Prefs.EPHY_PREFS_HOMEPAGE_URL, "https://kept.example/");
    dialog = open_prefs ();
    entry = (Gtk.Entry) Ui.find (Ui.row (general (dialog), "Custom"), typeof (Gtk.Entry));
    assert_cmpstr (entry.text, CompareOperator.EQ, "https://kept.example/");
    assert_true (entry.sensitive);
    close_prefs (dialog);
    main_settings ().set_string (Prefs.EPHY_PREFS_HOMEPAGE_URL, "");
}

/* The language rows of the general page, in order */
private GenericArray<unowned Ephy.LangRow> languages (Ephy.PrefsDialog dialog) {
    var rows = new GenericArray<unowned Ephy.LangRow> ();
    var found_1 = Ui.all (dialog, typeof (Ephy.LangRow));
    foreach (unowned Gtk.Widget widget in found_1.data)
        rows.add ((Ephy.LangRow) widget);
    return rows;
}

private string codes () {
    return string.joinv (" ", web_settings ().get_strv (Prefs.EPHY_PREFS_WEB_LANGUAGE));
}

private void test_languages (void* fixture) {
    web_settings ().set_strv (Prefs.EPHY_PREFS_WEB_LANGUAGE, { "en-us", "de-DE", "system", "" });
    var dialog = open_prefs ();
    var rows = languages (dialog);
    assert_cmpint (rows.length, CompareOperator.EQ, 3);
    /* The country code is upper-cased, as older versions stored it all in lower case */
    assert_cmpstr (rows[0].get_code (), CompareOperator.EQ, "en-US");
    assert_true (rows[0].title.contains ("English"));
    assert_cmpstr (rows[1].title, CompareOperator.NE, "");
    assert_cmpstr (rows[1].title, CompareOperator.NE, rows[0].title);
    assert_true (rows[2].title.contains ("System language"));

    /* A middle row can move either way */
    assert_true (rows[1].activate_action ("row.move-down", null));
    assert_cmpstr (codes (), CompareOperator.EQ, "en-US system de-DE");
    rows = languages (dialog);
    assert_true (rows[2].activate_action ("row.move-up", null));
    rows = languages (dialog);
    assert_true (rows[0].activate_action ("row.move-down", null));
    assert_cmpstr (codes (), CompareOperator.EQ, "de-DE en-US system");
    rows = languages (dialog);
    assert_true (rows[1].activate_action ("row.move-up", null));
    assert_cmpstr (codes (), CompareOperator.EQ, "en-US de-DE system");

    rows = languages (dialog);
    Ui.button (rows[1], "Delete Language").clicked ();
    assert_cmpstr (codes (), CompareOperator.EQ, "en-US system");
    rows = languages (dialog);
    assert_cmpint (rows.length, CompareOperator.EQ, 2);
    Ui.button (rows[1], "Delete Language").clicked ();
    assert_cmpstr (codes (), CompareOperator.EQ, "en-US");

    /* The last language can't be removed */
    rows = languages (dialog);
    assert_cmpint (rows.length, CompareOperator.EQ, 1);
    assert_false (Ui.button (rows[0], "Delete Language").sensitive);

    /* Adding one: Add is off until something is chosen */
    unowned Adw.PreferencesRow add = Ui.row (general (dialog), "Add Language");
    unowned Gtk.ListBox list = (Gtk.ListBox) add.get_parent ();
    list.row_activated ((Gtk.ListBoxRow) add);
    Ui.spin (300);
    Gtk.Window? chooser = Ui.toplevel (typeof (Granite.Dialog));
    assert_nonnull (chooser);
    unowned Gtk.ListView view = (Gtk.ListView) Ui.find (chooser, typeof (Gtk.ListView));
    var model = view.model;
    assert_cmpuint (model.get_n_items (), CompareOperator.GT, 10);
    assert_false (Ui.button (chooser, "Add").sensitive);
    uint system = 0;
    for (uint i = 0; i < model.get_n_items (); i++) {
        if (((Gtk.StringObject) model.get_item (i)).string.has_suffix (":system"))
            system = i;
    }
    model.select_item (system, true);
    assert_true (Ui.button (chooser, "Add").sensitive);
    ((Granite.Dialog) chooser).response (Gtk.ResponseType.ACCEPT);
    /* The page forgets the dialog once nothing holds it */
    model = null;
    chooser = null;
    Ui.spin (100);
    assert_cmpstr (codes (), CompareOperator.EQ, "en-US system");
    rows = languages (dialog);
    assert_cmpint (rows.length, CompareOperator.EQ, 2);
    assert_true (Ui.button (rows[0], "Delete Language").sensitive);

    /* Cancelling adds nothing */
    list.row_activated ((Gtk.ListBoxRow) Ui.row (general (dialog), "Add Language"));
    Ui.spin (200);
    chooser = Ui.toplevel (typeof (Granite.Dialog));
    ((Granite.Dialog) chooser).response (Gtk.ResponseType.CANCEL);
    Ui.spin (100);
    assert_null (Ui.toplevel (typeof (Granite.Dialog)));
    assert_cmpstr (codes (), CompareOperator.EQ, "en-US system");
    close_prefs (dialog);
}

private unowned Ephy.SearchEngineManager engines () {
    return Ephy.EmbedShell.get_default ().get_search_engine_manager ();
}

private unowned Gtk.Widget search_page (Ephy.PrefsDialog dialog) {
    return Ui.find (dialog, typeof (PrefsSearchEnginePage));
}

private unowned Adw.EntryRow entry_row (Gtk.Widget page, string title) {
    var found_2 = Ui.all (page, typeof (Adw.EntryRow));
    foreach (unowned Gtk.Widget widget in found_2.data) {
        if (((Adw.EntryRow) widget).title.has_prefix (title))
            return (Adw.EntryRow) widget;
    }
    error ("No entry %s", title);
}

private void test_search_engines (void* fixture) {
    var dialog = open_prefs ();
    unowned Gtk.Widget page = general (dialog);
    uint before = engines ().get_n_items ();
    assert_cmpuint (before, CompareOperator.GT, 1);

    /* Choosing the engines */
    unowned Adw.ComboRow standard = (Adw.ComboRow) Ui.row (page, "Search Engine");
    unowned Adw.ComboRow incognito = (Adw.ComboRow) Ui.row (page, "Incognito Search Engine");
    var second = (Ephy.SearchEngine) engines ().get_item (1);
    standard.selected = 1;
    assert_cmpstr (main_settings ().get_string (Prefs.EPHY_PREFS_DEFAULT_SEARCH_ENGINE), CompareOperator.EQ, second.name);
    assert_true (engines ().default_engine == second);
    incognito.selected = 0;
    incognito.selected = 1;
    assert_true (engines ().incognito_engine == second);

    /* A new one */
    unowned Ephy.SearchEngineListBox box = (Ephy.SearchEngineListBox) Ui.find (dialog, typeof (Ephy.SearchEngineListBox));
    assert_nonnull (box.find_row_for_engine (second));
    ((Adw.ButtonRow) Ui.row (box, "Add Search Engine")).activated ();
    Ui.spin (200);
    unowned Gtk.Widget editor = search_page (dialog);
    unowned Adw.EntryRow name = entry_row (editor, "Name");
    unowned Adw.EntryRow address = entry_row (editor, "Address");
    unowned Adw.EntryRow shortcut = entry_row (editor, "Shortcut");

    name.text = "";
    assert_true (name.has_css_class ("error"));
    name.text = second.name;
    assert_true (name.has_css_class ("error"));
    name.text = "Example Search";
    assert_false (name.has_css_class ("error"));

    string[] bad = { "", "ftp://example.org/%s", "https://example.org/", "https://example.org/%s%s", "https://?q=%s" };
    foreach (unowned string url in bad) {
        address.text = url;
        assert_true (address.has_css_class ("error"));
        assert_nonnull (address.tooltip_text);
    }
    address.text = "https://example.org/find?q=%s";
    assert_false (address.has_css_class ("error"));

    string[] bad_bangs = { "abc", "! x", "(x", ((Ephy.SearchEngine) engines ().get_item (0)).bang };
    foreach (unowned string bang in bad_bangs) {
        if (bang == "")
            continue;
        shortcut.text = bang;
        assert_true (shortcut.has_css_class ("error"));
    }
    shortcut.text = "!zz";
    assert_false (shortcut.has_css_class ("error"));

    ((Adw.ButtonRow) Ui.row (editor, "Add Search Engine")).activated ();
    Ui.spin (300);
    assert_cmpuint (engines ().get_n_items (), CompareOperator.EQ, before + 1);
    unowned Ephy.SearchEngine? added = engines ().find_engine_by_name ("Example Search");
    assert_nonnull (added);
    assert_cmpstr (added.url, CompareOperator.EQ, "https://example.org/find?q=%s");
    assert_cmpstr (added.bang, CompareOperator.EQ, "!zz");

    /* Editing it saves as it goes, and it can be removed */
    unowned Gtk.Widget row = box.find_row_for_engine (added);
    assert_nonnull (row);
    ((Gtk.Button) Ui.find (row, typeof (Gtk.Button))).clicked ();
    Ui.spin (300);
    editor = search_page (dialog);
    entry_row (editor, "Name").text = "Renamed Search";
    entry_row (editor, "Address").text = "https://example.org/other?q=%s";
    entry_row (editor, "Shortcut").text = "!yy";
    assert_nonnull (engines ().find_engine_by_name ("Renamed Search"));
    assert_cmpstr (added.bang, CompareOperator.EQ, "!yy");
    assert_cmpstr (added.url, CompareOperator.EQ, "https://example.org/other?q=%s");

    ((Adw.ButtonRow) Ui.row (editor, "Remove Search Engine")).activated ();
    Ui.spin (300);
    assert_cmpuint (engines ().get_n_items (), CompareOperator.EQ, before);
    assert_null (engines ().find_engine_by_name ("Renamed Search"));
    close_prefs (dialog);
}

private void test_privacy (void* fixture) {
    var dialog = open_prefs ();
    dialog.set_visible_page_name ("privacy-page");
    unowned Gtk.Widget page = Ui.find (dialog, typeof (PrefsPrivacyPage));

    check_switch (page, "Intelligent Tracking Prevention", web_settings (), Prefs.EPHY_PREFS_WEB_ENABLE_ITP);
    check_switch (page, "Website Data Storage", web_settings (), Prefs.EPHY_PREFS_WEB_ENABLE_WEBSITE_DATA_STORAGE);
    check_switch (page, "Remember Passwords", web_settings (), Prefs.EPHY_PREFS_WEB_REMEMBER_PASSWORDS);
    check_switch (page, "Autofill Forms", web_settings (), Prefs.EPHY_PREFS_WEB_AUTOFILL_DATA);
    check_switch (page, "Search Suggestions", main_settings (), Prefs.EPHY_PREFS_USE_SEARCH_SUGGESTIONS);

    ((Adw.ActionRow) Ui.row (page, "Website Data")).activated ();
    Ui.spin (300);
    assert_nonnull (Ui.find (dialog, typeof (ClearDataView)));
    dialog.pop_subpage ();
    Ui.spin (300);

    ((Adw.ActionRow) Ui.row (page, "Autofill Data")).activated ();
    Ui.spin (300);
    assert_nonnull (Ui.find (dialog, typeof (Ephy.AutoFillView)));
    close_prefs (dialog);

    dialog = open_prefs ();
    dialog.show_clear_data_view ();
    Ui.spin (300);
    assert_cmpstr (((Marble.SettingsView) Ui.find (dialog, typeof (Marble.SettingsView))).visible_page_name, CompareOperator.EQ, "privacy-page");
    assert_nonnull (Ui.find (dialog, typeof (ClearDataView)));
    close_prefs (dialog);
}

private string? stored (Ephy.AutofillField field) {
    var loop = new MainLoop ();
    string? value = null;
    Ephy.autofill_storage_get (field, null, (object, result) => {
        try {
            value = Ephy.autofill_storage_get_finish (result);
        } catch (Error e) {
            assert_no_error (e);
        }
        loop.quit ();
    });
    loop.run ();
    return value;
}

private Ephy.AutoFillView open_autofill (Ephy.PrefsDialog dialog) {
    var view = (Ephy.AutoFillView) Object.new (typeof (Ephy.AutoFillView));
    dialog.push_subpage (view);
    Ui.spin (500);
    return view;
}

private void test_autofill (void* fixture) {
    var dialog = open_prefs ();
    var view = open_autofill (dialog);

    unowned Adw.EntryRow first = (Adw.EntryRow) Ui.row (view, "First Name");
    unowned Adw.EntryRow number = null;
    var found_3 = Ui.all (view, typeof (Adw.EntryRow));
    foreach (unowned Gtk.Widget widget in found_3.data)
        number = (Adw.EntryRow) widget;
    unowned Adw.ComboRow country = (Adw.ComboRow) Ui.row (view, "Country");
    var combos = Ui.all (view, typeof (Adw.ComboRow));
    unowned Adw.ComboRow card = (Adw.ComboRow) combos[1];

    first.text = "Ada";
    number.text = "4111111111111111";
    country.selected = 2;
    card.selected = 3;
    Ui.spin (500);
    assert_cmpstr (stored (Ephy.AutofillField.FIRSTNAME), CompareOperator.EQ, "Ada");
    assert_cmpstr (stored (Ephy.AutofillField.CARD_NUMBER), CompareOperator.EQ, "4111111111111111");
    assert_cmpstr (stored (Ephy.AutofillField.COUNTRY), CompareOperator.EQ, "Albania");
    assert_cmpstr (stored (Ephy.AutofillField.COUNTRY_CODE), CompareOperator.EQ, "AL");
    assert_cmpstr (stored (Ephy.AutofillField.CARD_TYPE_CODE), CompareOperator.EQ, "V");

    /* What was stored is shown again */
    dialog.pop_subpage ();
    Ui.spin (300);
    view = open_autofill (dialog);
    first = (Adw.EntryRow) Ui.row (view, "First Name");
    assert_cmpstr (first.text, CompareOperator.EQ, "Ada");

    /* Clearing asks first */
    Ui.button (view, "Clear All").clicked ();
    Ui.spin (300);
    Gtk.Window? question = Ui.toplevel (typeof (Granite.MessageDialog));
    assert_nonnull (question);
    ((Gtk.Dialog) question).response (Gtk.ResponseType.CANCEL);
    Ui.spin (100);
    assert_cmpstr (first.text, CompareOperator.EQ, "Ada");
    Ui.button (view, "Clear All").clicked ();
    Ui.spin (300);
    question = Ui.toplevel (typeof (Granite.MessageDialog));
    ((Gtk.Dialog) question).response (Gtk.ResponseType.ACCEPT);
    Ui.spin (500);
    assert_cmpstr (first.text, CompareOperator.EQ, "");
    assert_cmpstr (stored (Ephy.AutofillField.FIRSTNAME) ?? "", CompareOperator.EQ, "");
    close_prefs (dialog);
}

private void test_appearance (void* fixture) {
    var dialog = open_prefs ();
    unowned Gtk.Widget page = Ui.find (dialog, typeof (PrefsAppearancePage));
    unowned Settings reader = Ephy.settings_get (Prefs.EPHY_PREFS_READER_SCHEMA);

    unowned Adw.ExpanderRow custom = (Adw.ExpanderRow) Ui.row (page, "Use Custom Fonts");
    custom.enable_expansion = true;
    assert_false (web_settings ().get_boolean (Prefs.EPHY_PREFS_WEB_USE_GNOME_FONTS));
    unowned Gtk.FontDialogButton sans =
        (Gtk.FontDialogButton) Ui.find (Ui.row (page, "Sans Serif Font"), typeof (Gtk.FontDialogButton));
    sans.font_desc = Pango.FontDescription.from_string ("Monospace 17");
    assert_cmpstr (web_settings ().get_string (Prefs.EPHY_PREFS_WEB_SANS_SERIF_FONT), CompareOperator.EQ,
                   "Monospace 17");

    unowned Adw.ComboRow style = (Adw.ComboRow) Ui.row (page, "Font Style");
    style.selected = 1;
    assert_cmpstr (reader.get_string (Prefs.EPHY_PREFS_READER_FONT_STYLE), CompareOperator.EQ, "serif");
    reader.set_string (Prefs.EPHY_PREFS_READER_FONT_STYLE, "sans");
    Ui.spin (20);
    assert_cmpuint (style.selected, CompareOperator.EQ, 0);
    unowned Adw.ComboRow scheme = (Adw.ComboRow) Ui.row (page, "Color Scheme");
    scheme.selected = 1;
    assert_cmpstr (reader.get_string (Prefs.EPHY_PREFS_READER_COLOR_SCHEME), CompareOperator.EQ, "dark");
    scheme.selected = 0;
    assert_cmpstr (reader.get_string (Prefs.EPHY_PREFS_READER_COLOR_SCHEME), CompareOperator.EQ, "light");

    check_switch (page, "Use Custom Stylesheet", web_settings (), Prefs.EPHY_PREFS_WEB_ENABLE_USER_CSS);
    check_switch (page, "Use Custom JavaScript", web_settings (), Prefs.EPHY_PREFS_WEB_ENABLE_USER_JS);

    unowned Adw.ComboRow zoom = (Adw.ComboRow) Ui.row (page, "Default Zoom Level");
    zoom.selected = 0;
    assert_cmpfloat (web_settings ().get_double (Prefs.EPHY_PREFS_WEB_DEFAULT_ZOOM_LEVEL), CompareOperator.EQ,
                     Ephy.zoom_get_value (0));
    close_prefs (dialog);
}

private uint switches_off_default (Gtk.Widget page) {
    uint n = 0;
    var found_4 = Ui.all (page, typeof (Gtk.Button));
    foreach (unowned Gtk.Widget widget in found_4.data) {
        if (widget.tooltip_text == "Reset to default" && widget.sensitive)
            n++;
    }
    return n;
}

private void test_features (void* fixture) {
    unowned Settings ui = Ephy.settings_get (Prefs.EPHY_PREFS_UI_SCHEMA);
    var dialog = open_prefs ();

    ui.set_boolean (Prefs.EPHY_PREFS_UI_WEBKIT_FEATURES_PANEL, true);
    Ui.spin (300);
    unowned Gtk.Widget page = Ui.find (dialog, typeof (PrefsFeaturesPage));
    assert_nonnull (page);
    uint changed = switches_off_default (page);
    unowned Adw.ButtonRow reset_all = (Adw.ButtonRow) Ui.row (page, "Reset All");

    unowned Gtk.Switch first = (Gtk.Switch) Ui.find (page, typeof (Gtk.Switch));
    unowned Gtk.Widget row = first.get_ancestor (typeof (Adw.ActionRow));
    unowned Gtk.Button reset = Ui.button (row, "Reset to default");
    bool was = first.active;

    first.active = !was;
    Ui.spin (20);
    assert_true (reset.sensitive);
    assert_true (reset_all.sensitive);
    assert_cmpuint (switches_off_default (page), CompareOperator.EQ, changed + 1);
    reset.clicked ();
    Ui.spin (20);
    assert_true (first.active == was);
    assert_false (reset.sensitive);

    first.active = !was;
    Ui.spin (20);
    reset_all.activated ();
    Ui.spin (200);
    assert_true (first.active == was);
    assert_false (reset_all.sensitive);

    /* The toast's Undo puts back what Reset All changed */
    unowned Gtk.Button undo = Ui.button (dialog, "Undo");
    undo.clicked ();
    Ui.spin (200);
    assert_true (first.active == !was);
    assert_true (reset_all.sensitive);
    first.active = was;

    ui.set_boolean (Prefs.EPHY_PREFS_UI_WEBKIT_FEATURES_PANEL, false);
    Ui.spin (300);
    assert_null (Ui.find (dialog, typeof (PrefsFeaturesPage)));
    close_prefs (dialog);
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
    if (!Ui.init (ref argv, "ephy-prefs"))
        return 77;
    Ui.start_shell ();
    var suite = new TestSuite ("preferences");
    Fixtures.add (suite, "switches", set_up, test_switches, tear_down);
    Fixtures.add (suite, "homepage", set_up, test_homepage, tear_down);
    Fixtures.add (suite, "languages", set_up, test_languages, tear_down);
    Fixtures.add (suite, "search-engines", set_up, test_search_engines, tear_down);
    Fixtures.add (suite, "privacy", set_up, test_privacy, tear_down);
    Fixtures.add (suite, "autofill", set_up, test_autofill, tear_down);
    Fixtures.add (suite, "appearance", set_up, test_appearance, tear_down);
    Fixtures.add (suite, "features", set_up, test_features, tear_down);
    TestSuite.get_root ().add_suite ((owned) suite);

    int result = Test.run ();

    Ui.finish (result);
    return result;
}
