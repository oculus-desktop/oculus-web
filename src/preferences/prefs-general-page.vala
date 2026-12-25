/* -*- Mode: C; tab-width: 2; indent-tabs-mode: nil; c-basic-offset: 2 -*- */

/* The general page of the preferences, prefs-general-page.blp */
public class PrefsGeneralPage : Adw.PreferencesPage {
    /* Web Application */
    private uint webapp_save_id;
    private unowned Gtk.Widget webapp_box;
    private unowned Gtk.Image webapp_icon;
    private unowned Gtk.Widget webapp_icon_row;
    private unowned Adw.EntryRow webapp_url_row;
    private unowned Adw.EntryRow webapp_title_row;
    private string? webapp_icon_path;

    /* Web Content */
    private unowned Adw.SwitchRow adblock_allow_row;
    private unowned Adw.SwitchRow popups_allow_row;
    private unowned Adw.SwitchRow cookie_banner_allow_row;

    /* Homepage */
    private unowned Gtk.Widget homepage_box;
    private unowned Gtk.CheckButton new_tab_homepage_radiobutton;
    private unowned Gtk.CheckButton blank_homepage_radiobutton;
    private unowned Gtk.CheckButton custom_homepage_radiobutton;
    private unowned Gtk.Entry custom_homepage_entry;

    /* Downloads */
    private unowned Gtk.Widget download_box;
    private unowned Adw.SwitchRow ask_on_download_row;
    private unowned Gtk.Widget download_folder_row;
    private unowned Gtk.Label download_folder_label;

    /* Search Engines */
    private unowned Gtk.Widget default_search_engines;
    private unowned Adw.ComboRow standard_search_engine;
    private unowned Adw.ComboRow incognito_search_engine;
    private unowned Gtk.Widget search_engine_group;
    private unowned Ephy.SearchEngineListBox search_engine_list_box;

    /* Session */
    private unowned Gtk.Widget session_box;
    private unowned Adw.SwitchRow start_in_incognito_mode_row;
    private unowned Adw.SwitchRow restore_session_row;

    /* Browsing */
    private unowned Gtk.Widget browsing_box;
    private unowned Adw.SwitchRow enable_mouse_gesture_row;
    private unowned Adw.SwitchRow enable_switch_to_new_tab;
    private unowned Adw.SwitchRow enable_navigation_gestures_row;

    /* Languages */
    private unowned Adw.PreferencesGroup lang_group;
    private unowned Gtk.ListBox lang_listbox;
    private unowned Adw.SwitchRow enable_spell_checking_row;
    private unowned Adw.ButtonRow add_language_row;

    /* Developer */
    private unowned Adw.PreferencesGroup dev_group;
    private unowned Adw.SwitchRow show_developer_actions_row;
    private unowned Adw.SwitchRow always_show_full_url_row;

    private unowned Granite.Dialog? add_lang_dialog;
    private unowned Gtk.ListView add_lang_list_view;

    private GLib.Cancellable? cancellable;

    public signal void webapp_additional_row_activated ();

    class construct {
        set_template_from_resource ("/com/oculusdesktop/web/gtk/prefs-general-page.ui");

        /* Web Application */
        bind_template_child_full ("webapp_box", false, 0);
        bind_template_child_full ("webapp_icon", false, 0);
        bind_template_child_full ("webapp_icon_row", false, 0);
        bind_template_child_full ("webapp_url_row", false, 0);
        bind_template_child_full ("webapp_title_row", false, 0);

        /* Web Content */
        bind_template_child_full ("adblock_allow_row", false, 0);
        bind_template_child_full ("popups_allow_row", false, 0);
        bind_template_child_full ("cookie_banner_allow_row", false, 0);

        /* Homepage */
        bind_template_child_full ("homepage_box", false, 0);
        bind_template_child_full ("new_tab_homepage_radiobutton", false, 0);
        bind_template_child_full ("blank_homepage_radiobutton", false, 0);
        bind_template_child_full ("custom_homepage_radiobutton", false, 0);
        bind_template_child_full ("custom_homepage_entry", false, 0);

        /* Downloads */
        bind_template_child_full ("download_box", false, 0);
        bind_template_child_full ("ask_on_download_row", false, 0);
        bind_template_child_full ("download_folder_row", false, 0);
        bind_template_child_full ("download_folder_label", false, 0);

        /* Search Engines */
        bind_template_child_full ("default_search_engines", false, 0);
        bind_template_child_full ("standard_search_engine", false, 0);
        bind_template_child_full ("incognito_search_engine", false, 0);
        bind_template_child_full ("search_engine_group", false, 0);
        bind_template_child_full ("search_engine_list_box", false, 0);

        /* Session */
        bind_template_child_full ("session_box", false, 0);
        bind_template_child_full ("start_in_incognito_mode_row", false, 0);
        bind_template_child_full ("restore_session_row", false, 0);

        /* Browsing */
        bind_template_child_full ("browsing_box", false, 0);
        bind_template_child_full ("enable_mouse_gesture_row", false, 0);
        bind_template_child_full ("enable_switch_to_new_tab", false, 0);
        bind_template_child_full ("enable_navigation_gestures_row", false, 0);

        /* Languages */
        bind_template_child_full ("lang_group", false, 0);
        bind_template_child_full ("lang_listbox", false, 0);
        bind_template_child_full ("enable_spell_checking_row", false, 0);

        /* Developer */
        bind_template_child_full ("dev_group", false, 0);
        bind_template_child_full ("show_developer_actions_row", false, 0);
        bind_template_child_full ("always_show_full_url_row", false, 0);

        /* Signals */
        bind_template_callback_full ("on_webapp_icon_row_activated", (GLib.Callback) on_webapp_icon_row_activated);
        bind_template_callback_full ("on_webapp_entry_changed", (GLib.Callback) on_webapp_entry_changed);
        bind_template_callback_full ("download_folder_row_activated_cb", (GLib.Callback) download_folder_row_activated_cb);
        bind_template_callback_full ("on_manage_webapp_additional_urls_row_activated",
                                     (GLib.Callback) on_manage_webapp_additional_urls_row_activated);
    }

    construct {
        var mode = Ephy.EmbedShell.get_default ().mode;

        typeof (Ephy.SearchEngineListBox).ensure ();

        init_template ();
        get_template_children ();

        setup_general_page ();

        cancellable = new GLib.Cancellable ();

        always_show_full_url_row.notify["active"].connect (on_always_show_full_url_row_active_changed);

        webapp_box.set_visible (mode == Ephy.EmbedShellMode.APPLICATION &&
                                !web_app_settings ().get_boolean (Prefs.EPHY_PREFS_WEB_APP_SYSTEM));
        webapp_icon_row.set_visible (!Xdp.Portal.running_under_sandbox ());
        webapp_url_row.set_visible (!Xdp.Portal.running_under_sandbox ());
        webapp_title_row.set_visible (!Xdp.Portal.running_under_sandbox ());
        default_search_engines.set_visible (mode != Ephy.EmbedShellMode.APPLICATION);
        homepage_box.set_visible (mode != Ephy.EmbedShellMode.APPLICATION);
        search_engine_group.set_visible (mode != Ephy.EmbedShellMode.APPLICATION);
        session_box.set_visible (mode != Ephy.EmbedShellMode.APPLICATION);
        browsing_box.set_visible (mode != Ephy.EmbedShellMode.APPLICATION);
    }

    private void get_template_children () {
        var type = typeof (PrefsGeneralPage);

        webapp_box = (Gtk.Widget) get_template_child (type, "webapp_box");
        webapp_icon = (Gtk.Image) get_template_child (type, "webapp_icon");
        webapp_icon_row = (Gtk.Widget) get_template_child (type, "webapp_icon_row");
        webapp_url_row = (Adw.EntryRow) get_template_child (type, "webapp_url_row");
        webapp_title_row = (Adw.EntryRow) get_template_child (type, "webapp_title_row");
        adblock_allow_row = (Adw.SwitchRow) get_template_child (type, "adblock_allow_row");
        popups_allow_row = (Adw.SwitchRow) get_template_child (type, "popups_allow_row");
        cookie_banner_allow_row = (Adw.SwitchRow) get_template_child (type, "cookie_banner_allow_row");
        homepage_box = (Gtk.Widget) get_template_child (type, "homepage_box");
        new_tab_homepage_radiobutton = (Gtk.CheckButton) get_template_child (type, "new_tab_homepage_radiobutton");
        blank_homepage_radiobutton = (Gtk.CheckButton) get_template_child (type, "blank_homepage_radiobutton");
        custom_homepage_radiobutton = (Gtk.CheckButton) get_template_child (type, "custom_homepage_radiobutton");
        custom_homepage_entry = (Gtk.Entry) get_template_child (type, "custom_homepage_entry");
        download_box = (Gtk.Widget) get_template_child (type, "download_box");
        ask_on_download_row = (Adw.SwitchRow) get_template_child (type, "ask_on_download_row");
        download_folder_row = (Gtk.Widget) get_template_child (type, "download_folder_row");
        download_folder_label = (Gtk.Label) get_template_child (type, "download_folder_label");
        default_search_engines = (Gtk.Widget) get_template_child (type, "default_search_engines");
        standard_search_engine = (Adw.ComboRow) get_template_child (type, "standard_search_engine");
        incognito_search_engine = (Adw.ComboRow) get_template_child (type, "incognito_search_engine");
        search_engine_group = (Gtk.Widget) get_template_child (type, "search_engine_group");
        search_engine_list_box = (Ephy.SearchEngineListBox) get_template_child (type, "search_engine_list_box");
        session_box = (Gtk.Widget) get_template_child (type, "session_box");
        start_in_incognito_mode_row = (Adw.SwitchRow) get_template_child (type, "start_in_incognito_mode_row");
        restore_session_row = (Adw.SwitchRow) get_template_child (type, "restore_session_row");
        browsing_box = (Gtk.Widget) get_template_child (type, "browsing_box");
        enable_mouse_gesture_row = (Adw.SwitchRow) get_template_child (type, "enable_mouse_gesture_row");
        enable_switch_to_new_tab = (Adw.SwitchRow) get_template_child (type, "enable_switch_to_new_tab");
        enable_navigation_gestures_row = (Adw.SwitchRow) get_template_child (type, "enable_navigation_gestures_row");
        lang_group = (Adw.PreferencesGroup) get_template_child (type, "lang_group");
        lang_listbox = (Gtk.ListBox) get_template_child (type, "lang_listbox");
        enable_spell_checking_row = (Adw.SwitchRow) get_template_child (type, "enable_spell_checking_row");
        dev_group = (Adw.PreferencesGroup) get_template_child (type, "dev_group");
        show_developer_actions_row = (Adw.SwitchRow) get_template_child (type, "show_developer_actions_row");
        always_show_full_url_row = (Adw.SwitchRow) get_template_child (type, "always_show_full_url_row");
    }

    public override void dispose () {
        if (cancellable != null) {
            cancellable.cancel ();
            cancellable = null;
        }

        if (add_lang_dialog != null)
            add_lang_dialog.destroy ();

        base.dispose ();
    }

    public void on_pd_close_request () {
        if (webapp_save_id != 0) {
            GLib.Source.remove (webapp_save_id);
            webapp_save_id = 0;
            save_web_application ();
        }
    }

    /* Used by EphyAddOpenSearchButton to scroll to the just added engine. */
    public unowned Ephy.SearchEngineListBox get_search_engine_list_box () {
        return search_engine_list_box;
    }

    private static unowned GLib.Settings main_settings () {
        return Ephy.settings_get (Prefs.EPHY_PREFS_SCHEMA);
    }

    private static unowned GLib.Settings web_settings () {
        return Ephy.settings_get (Prefs.EPHY_PREFS_WEB_SCHEMA);
    }

    private static unowned GLib.Settings state_settings () {
        return Ephy.settings_get (Prefs.EPHY_PREFS_STATE_SCHEMA);
    }

    private static unowned GLib.Settings web_app_settings () {
        return Ephy.settings_get (Prefs.EPHY_PREFS_WEB_APP_SCHEMA);
    }

    /* Languages */

    private static int get_list_box_length (Gtk.ListBox list_box) {
        int i = -1;

        while (list_box.get_row_at_index (++i) != null) {
        }

        return i;
    }

    private void language_editor_update_rows_movable () {
        unowned Gtk.ListBoxRow? row;
        int n_rows = get_list_box_length (lang_listbox) - 1;
        int i = 0;

        while ((row = lang_listbox.get_row_at_index (i++)) != null) {
            unowned Ephy.LangRow? lang_row = row as Ephy.LangRow;

            if (lang_row == null)
                continue;

            /* i is already past this row */
            lang_row.action_set_enabled ("row.move-up", i > 1);
            lang_row.action_set_enabled ("row.move-down", i < n_rows);
            lang_row.set_movable (n_rows > 1);
        }
    }

    private void language_editor_update_pref () {
        int len = get_list_box_length (lang_listbox);
        string[] codes = {};

        for (int index = 0; index < len - 1; index++) {
            unowned string? code = ((Ephy.LangRow) lang_listbox.get_row_at_index (index)).get_code ();

            if (code != null)
                codes += code;
        }

        web_settings ().set_strv (Prefs.EPHY_PREFS_WEB_LANGUAGE, codes);
    }

    private void language_editor_add_activated (Gtk.ListBoxRow activated_row) {
        if (add_language_row != activated_row)
            return;

        if (add_lang_dialog == null)
            create_add_language_dialog ();
    }

    private void language_editor_add_function_buttons () {
        var row = new Adw.ButtonRow ();

        row.set_title (_("Add Language"));
        row.set_start_icon_name ("list-add-symbolic");

        lang_listbox.append (row);
        add_language_row = row;

        lang_listbox.row_activated.connect (language_editor_add_activated);
    }

    private void language_editor_update_state () {
        int length = get_list_box_length (lang_listbox);

        /* If there's only one language row in the list we want to make its
         * remove button insensitive */
        if (length == 2) {
            ((Ephy.LangRow) lang_listbox.get_row_at_index (0)).set_delete_sensitive (false);
            return;
        }

        for (int index = 0; index < length - 1; index++)
            ((Ephy.LangRow) lang_listbox.get_row_at_index (index)).set_delete_sensitive (true);
    }

    private void language_editor_delete_button_clicked_cb (Ephy.LangRow row) {
        lang_listbox.remove (row);
        language_editor_update_pref ();
        language_editor_update_state ();
        language_editor_update_rows_movable ();
    }

    private void language_editor_move_row_cb (Ephy.LangRow row, Ephy.LangRow dest_row) {
        int index = dest_row.get_index ();
        Ephy.LangRow moved = row;

        lang_listbox.remove (moved);
        lang_listbox.insert (moved, index);

        language_editor_update_pref ();
        language_editor_update_rows_movable ();
    }

    private void language_editor_add (string code, string desc) {
        int len = get_list_box_length (lang_listbox);

        for (int index = 0; index < len - 1; index++) {
            unowned string? row_code = ((Ephy.LangRow) lang_listbox.get_row_at_index (index)).get_code ();

            if (row_code != null && row_code == code)
                return;
        }

        var row = new Ephy.LangRow ();

        row.set_code (code);
        row.set_use_markup (false);
        row.set_title (desc);

        row.delete_button_clicked.connect (language_editor_delete_button_clicked_cb);
        row.move_row.connect (language_editor_move_row_cb);

        lang_listbox.insert (row, len - 1);
        language_editor_update_rows_movable ();
    }

    private static void on_setup_list_item (Gtk.SignalListItemFactory factory, GLib.Object item) {
        var label = new Gtk.Label (null);

        label.set_xalign (0);

        ((Gtk.ListItem) item).set_child (label);
    }

    private static void on_bind_list_item (Gtk.SignalListItemFactory factory, GLib.Object item) {
        unowned Gtk.ListItem list_item = (Gtk.ListItem) item;
        unowned Gtk.Label label = (Gtk.Label) list_item.get_child ();
        unowned string lang_string = ((Gtk.StringObject) list_item.get_item ()).get_string ();

        label.set_text (lang_string.split_set (":")[0]);
    }

    private static void on_teardown_list_item (Gtk.SignalListItemFactory factory, GLib.Object item) {
        ((Gtk.ListItem) item).set_child (null);
    }

    private void on_add_lang_dialog_response (int response) {
        unowned Granite.Dialog dialog = add_lang_dialog;

        assert (dialog != null);

        /* Cancel, or Escape */
        if (response != Response.ACCEPT) {
            dialog.destroy ();
            return;
        }

        unowned Gtk.SelectionModel selection_model = add_lang_list_view.get_model ();
        Gtk.Bitset selection = selection_model.get_selection ();
        Gtk.BitsetIter iter;
        uint i;

        iter = Gtk.BitsetIter ();
        for (bool valid = iter.init_first (selection, out i); valid; valid = iter.next (out i)) {
            var item = (Gtk.StringObject) selection_model.get_item (i);
            string[] parts = item.get_string ().split_set (":");

            language_editor_add (parts[1], parts[0]);
        }

        language_editor_update_pref ();
        language_editor_update_state ();

        dialog.destroy ();
    }

    private void on_add_lang_dialog_destroyed () {
        add_lang_dialog = null;
    }

    private static string system_languages_description () {
        string[] sys_langs = Ephy.langs_get_languages ();
        string system = string.joinv (", ", sys_langs);

        return ngettext ("System language (%s)", "System languages (%s)", sys_langs.length).printf (system);
    }

    // Static, so that the handler does not keep a reference on the page
    private static void connect_selection_changed (Gtk.SelectionModel selection_model, Gtk.Widget add_button) {
        selection_model.selection_changed.connect ((model, position, n_items) => {
            add_button.set_sensitive (n_items > 0);
        });
    }

    private void create_add_language_dialog () {
        var builder = new Gtk.Builder.from_resource ("/com/oculusdesktop/web/gtk/prefs-lang-dialog.ui");
        var dialog = new Granite.Dialog ();
        dialog.title = _("Add Language");
        dialog.modal = true;
        dialog.destroy_with_parent = true;
        dialog.transient_for = get_root () as Gtk.Window;
        dialog.set_default_size (380, 420);
        dialog.get_content_area ().append ((Gtk.Widget) builder.get_object ("add_language_box"));

        unowned Gtk.Widget cancel_button = dialog.add_button (_("_Cancel"), Response.CANCEL);
        unowned Gtk.Widget add_button = dialog.add_button (_("_Add"), Response.ACCEPT);
        add_button.add_css_class ("suggested-action");
        add_button.set_sensitive (false);
        cancel_button.grab_focus ();

        unowned Gtk.ListView list_view = (Gtk.ListView) builder.get_object ("languages_list_view");
        add_lang_list_view = list_view;

        var factory = new Gtk.SignalListItemFactory ();
        list_view.set_factory (factory);

        factory.setup.connect (on_setup_list_item);
        factory.bind.connect (on_bind_list_item);
        factory.teardown.connect (on_teardown_list_item);

        var string_list = new Gtk.StringList (null);

        foreach (unowned string locale in Gnome.get_all_locales ()) {
            string? language_code = null;
            string? country_code = null;

            if (!parse_locale (locale, out language_code, out country_code))
                break;

            if (language_code == null)
                break;

            string? language_name = Gnome.get_language_from_locale (locale, locale);

            string shortened_locale = country_code != null ? "%s-%s".printf (language_code, country_code)
                                      : language_code;

            string_list.append ((language_name ?? "(null)") + ":" + shortened_locale);
        }

        string_list.append (system_languages_description () + ":system");

        var sorter = new Gtk.CustomSorter (sort_languages_func);
        var sort_model = new Gtk.SortListModel (string_list, sorter);

        var selection_model = new Gtk.MultiSelection (sort_model);
        list_view.set_model (selection_model);

        connect_selection_changed (selection_model, add_button);

        dialog.response.connect (on_add_lang_dialog_response);
        ((Gtk.Widget) dialog).destroy.connect (on_add_lang_dialog_destroyed);

        add_lang_dialog = dialog;
        dialog.present ();
    }

    private static bool parse_locale (string locale, out string? language_code, out string? country_code) {
        void* language = null;
        void* country = null;

        bool parsed = Gnome.parse_locale (locale, &language, &country, null, null);

        language_code = take_string (language);
        country_code = take_string (country);

        return parsed;
    }

    private static string? take_string (void* string_pointer) {
        if (string_pointer == null)
            return null;

        unowned string borrowed = (string) string_pointer;
        string copy = borrowed;
        C.free (string_pointer);
        return copy;
    }

    private static int sort_languages_func (void* lang1, void* lang2) {
        return ((Gtk.StringObject) lang1).get_string ().collate (((Gtk.StringObject) lang2).get_string ());
    }

    private static string? language_for_locale (string locale) {
        /* Before calling gnome_get_language_from_locale() we have to convert
         * from web locales (e.g. es-ES) to UNIX (e.g. es_ES.UTF-8).
         */
        string unix_locale = locale.delimit ("-", '_') + ".UTF-8";

        return Gnome.get_language_from_locale (unix_locale, unix_locale);
    }

    private static string normalize_locale (string locale) {
        /* The result we store in prefs looks like es-ES or en-US. We don't
         * store codeset (not used in Accept-Langs) and we store with hyphen
         * instead of underscore (ditto). So here we just uppercase the
         * country code, converting e.g. es-es to es-ES. We have to do this
         * because older versions of Epiphany stored locales as entirely
         * lowercase.
         */
        int hyphen = locale.index_of_char ('-');

        if (hyphen < 0)
            return locale;

        return locale.substring (0, hyphen) + locale.substring (hyphen).ascii_up ();
    }

    private void init_lang_listbox () {
        string[] list = web_settings ().get_strv (Prefs.EPHY_PREFS_WEB_LANGUAGE);

        language_editor_add_function_buttons ();

        /* Fill languages editor */
        foreach (unowned string code in list) {
            if (code == "system") {
                language_editor_add ("system", system_languages_description ());
            } else if (code != "") {
                string normalized_locale = normalize_locale (code);
                string? language_name = language_for_locale (normalized_locale);

                language_editor_add (normalized_locale, language_name ?? normalized_locale);
            }
        }

        language_editor_update_state ();
    }

    /* Downloads */

    private static void download_folder_row_activated_cb (PrefsGeneralPage self) {
        var dialog = new Gtk.FileDialog ();
        dialog.set_title (_("Select a Directory"));

        string downloads_path = Ephy.file_get_downloads_dir ();

        dialog.set_initial_folder (downloads_path != "" ? GLib.File.new_for_path (downloads_path) : null);

        dialog.select_folder.begin ((Gtk.Window) self.get_root (), self.cancellable, (obj, res) => {
            try {
                GLib.File? file = dialog.select_folder.end (res);
                string? path = file != null ? file.get_path () : null;

                if (path != null)
                    state_settings ().set_string (Prefs.EPHY_PREFS_STATE_DOWNLOAD_DIR, path);
            } catch (GLib.Error e) {
            }
        });
    }

    private static bool download_folder_get_mapping (GLib.Value value, GLib.Variant variant, void* user_data) {
        var dir = GLib.File.new_for_path (Ephy.file_get_downloads_dir ());

        value.set_string (Ephy.file_get_display_name (dir));

        return true;
    }

    private static bool restore_session_get_mapping (GLib.Value value, GLib.Variant variant, void* user_data) {
        /* FIXME: Is it possible to somehow use EPHY_PREFS_RESTORE_SESSION_POLICY_ALWAYS here? */
        value.set_boolean (variant.get_string () == "always");
        return true;
    }

    private static GLib.Variant restore_session_set_mapping (GLib.Value value, GLib.VariantType expected_type, void* user_data) {
        /* FIXME: Is it possible to somehow use EphyPrefsRestoreSessionPolicy here? */
        return new GLib.Variant.string (value.get_boolean () ? "always" : "crashed");
    }

    /* Web Application */

    private bool save_web_application () {
        bool changed = false;
        unowned Ephy.WebApplication? webapp = Ephy.Shell.get_default ().get_webapp ();

        webapp_save_id = 0;

        if (webapp == null)
            return GLib.Source.REMOVE;

        unowned string text = webapp_url_row.get_text ();
        if (webapp.url != text) {
            webapp.url = text;
            changed = true;
        }

        text = webapp_title_row.get_text ();
        if (webapp.name != text) {
            webapp.name = text;
            changed = true;
        }

        if (webapp.icon_path != webapp_icon_path) {
            webapp.icon_path = webapp_icon_path;
            changed = true;
        }

        if (changed) {
            Ephy.web_application_save (webapp);
            Ephy.Shell.get_default ().resync_title_boxes (webapp.name, webapp.url);
        }

        return GLib.Source.REMOVE;
    }

    private void schedule_save_web_application () {
        if (Ephy.Shell.get_default ().get_webapp () == null)
            return;

        if (webapp_save_id != 0)
            GLib.Source.remove (webapp_save_id);
        webapp_save_id = GLib.Timeout.add_seconds (1, save_web_application);
    }

    private void update_webapp_icon (string? icon_path) {
        Gdk.Pixbuf icon;

        try {
            icon = new Gdk.Pixbuf.from_file (icon_path);
        } catch (GLib.Error e) {
            return;
        }

        webapp_icon.set_from_gicon (icon);
        webapp_icon.set_pixel_size (32);

        webapp_icon_path = icon_path;
    }

    private static void on_webapp_entry_changed (Gtk.Editable editable, PrefsGeneralPage self) {
        self.schedule_save_web_application ();
    }

    private static void on_webapp_icon_row_activated (Gtk.Widget button, PrefsGeneralPage self) {
        var dialog = new Gtk.FileDialog ();
        var filters = new GLib.ListStore (typeof (Gtk.FileFilter));

        var images_filter = new Gtk.FileFilter ();
        images_filter.name = _("Supported Image Files");
        filters.append (images_filter);

        foreach (unowned Gdk.PixbufFormat format in Gdk.Pixbuf.get_formats ()) {
            if (format.is_disabled () || !format.is_writable ())
                continue;

            var filter = new Gtk.FileFilter ();
            filter.name = format.get_description ();

            foreach (unowned string mime_type in format.get_mime_types ()) {
                images_filter.add_mime_type (mime_type);
                filter.add_mime_type (mime_type);
            }

            filters.append (filter);
        }

        dialog.set_filters (filters);

        dialog.open.begin ((Gtk.Window) self.get_root (), self.cancellable, (obj, res) => {
            try {
                GLib.File? file = dialog.open.end (res);

                if (file == null)
                    return;

                self.update_webapp_icon (file.get_path ());
                self.schedule_save_web_application ();
            } catch (GLib.Error e) {
            }
        });
    }

    private static void on_manage_webapp_additional_urls_row_activated (Gtk.Widget row, PrefsGeneralPage self) {
        self.webapp_additional_row_activated ();
    }

    /* Homepage */

    private void custom_homepage_entry_changed () {
        unowned string text = custom_homepage_entry.get_text ();

        if (custom_homepage_radiobutton.get_active ()) {
            main_settings ().set_string (Prefs.EPHY_PREFS_HOMEPAGE_URL, text);
        } else if (new_tab_homepage_radiobutton.get_active ()) {
            main_settings ().set_string (Prefs.EPHY_PREFS_HOMEPAGE_URL, text);
            custom_homepage_entry.set_sensitive (true);
            custom_homepage_entry.grab_focus ();
        }
    }

    private static void custom_homepage_entry_icon_released (Gtk.Entry entry, Gtk.EntryIconPosition icon_pos) {
        if (icon_pos == Gtk.EntryIconPosition.SECONDARY)
            entry.set_text ("");
    }

    private static bool new_tab_homepage_get_mapping (GLib.Value value, GLib.Variant variant, void* user_data) {
        if (variant.get_string () == "")
            value.set_boolean (true);

        return true;
    }

    private static GLib.Variant? new_tab_homepage_set_mapping (GLib.Value value, GLib.VariantType expected_type, void* user_data) {
        unowned PrefsGeneralPage self = (PrefsGeneralPage) user_data;

        if (!value.get_boolean ())
            return null;

        /* In case the new tab button is pressed while there's text in the custom homepage entry */
        self.custom_homepage_entry.set_text ("");
        self.custom_homepage_entry.set_sensitive (false);

        return new GLib.Variant.string ("");
    }

    private static bool blank_homepage_get_mapping (GLib.Value value, GLib.Variant variant, void* user_data) {
        if (variant.get_string () == "about:newtab")
            value.set_boolean (true);

        return true;
    }

    private static GLib.Variant? blank_homepage_set_mapping (GLib.Value value, GLib.VariantType expected_type, void* user_data) {
        unowned PrefsGeneralPage self = (PrefsGeneralPage) user_data;

        if (!value.get_boolean ())
            return null;

        self.custom_homepage_entry.set_text ("");

        return new GLib.Variant.string ("about:newtab");
    }

    private static bool custom_homepage_get_mapping (GLib.Value value, GLib.Variant variant, void* user_data) {
        unowned string setting = variant.get_string ();

        if (setting != "" && setting != "about:newtab")
            value.set_boolean (true);
        return true;
    }

    private static GLib.Variant? custom_homepage_set_mapping (GLib.Value value, GLib.VariantType expected_type, void* user_data) {
        unowned PrefsGeneralPage self = (PrefsGeneralPage) user_data;

        if (!value.get_boolean ()) {
            self.custom_homepage_entry.set_sensitive (false);
            self.custom_homepage_entry.set_text ("");
            return null;
        }

        self.custom_homepage_entry.set_sensitive (true);
        self.custom_homepage_entry.grab_focus ();

        // copied, as setting the text replaces the buffer it is in
        string setting = self.custom_homepage_entry.get_text ();
        if (setting == "")
            return null;

        self.custom_homepage_entry.set_text (setting);

        return new GLib.Variant.string (setting);
    }

    /* Search engines */

    private static bool search_engine_get_mapping (GLib.Value value, GLib.Variant variant, void* user_data) {
        unowned Ephy.SearchEngineManager manager = Ephy.EmbedShell.get_default ().get_search_engine_manager ();
        unowned string text = variant.get_string ();

        for (uint i = 0; i < manager.get_n_items (); i++) {
            var engine = (Ephy.SearchEngine) manager.get_item (i);

            if (engine.name == text) {
                value.set_uint (i);
                return true;
            }
        }

        return false;
    }

    private static GLib.Variant? default_search_engine_set_mapping (GLib.Value value, GLib.VariantType expected_type, void* user_data) {
        unowned Ephy.SearchEngineManager manager = Ephy.EmbedShell.get_default ().get_search_engine_manager ();
        uint i = value.get_uint ();

        if (i >= manager.get_n_items ())
            return null;

        var engine = (Ephy.SearchEngine) manager.get_item (i);
        assert (engine != null);

        manager.default_engine = engine;
        return new GLib.Variant.string (engine.name);
    }

    private static GLib.Variant? incognito_search_engine_set_mapping (GLib.Value value, GLib.VariantType expected_type, void* user_data) {
        unowned Ephy.SearchEngineManager manager = Ephy.EmbedShell.get_default ().get_search_engine_manager ();
        uint i = value.get_uint ();

        if (i >= manager.get_n_items ())
            return null;

        var engine = (Ephy.SearchEngine) manager.get_item (i);
        assert (engine != null);

        manager.incognito_engine = engine;
        return new GLib.Variant.string (engine.name);
    }

    private void init_search_engines () {
        unowned Ephy.SearchEngineManager manager = Ephy.EmbedShell.get_default ().get_search_engine_manager ();

        /* Default */
        standard_search_engine.set_expression (new Gtk.PropertyExpression (typeof (Ephy.SearchEngine), null, "name"));
        standard_search_engine.set_model (manager);

        PrefsC.settings_bind_with_mapping (main_settings (), Prefs.EPHY_PREFS_DEFAULT_SEARCH_ENGINE, standard_search_engine, "selected",
                                            GLib.SettingsBindFlags.DEFAULT,
                                            search_engine_get_mapping, default_search_engine_set_mapping, null, null);

        /* Incognito */
        incognito_search_engine.set_expression (new Gtk.PropertyExpression (typeof (Ephy.SearchEngine), null, "name"));
        incognito_search_engine.set_model (manager);

        PrefsC.settings_bind_with_mapping (main_settings (), Prefs.EPHY_PREFS_INCOGNITO_SEARCH_ENGINE, incognito_search_engine, "selected",
                                            GLib.SettingsBindFlags.DEFAULT,
                                            search_engine_get_mapping, incognito_search_engine_set_mapping, null, null);
    }

    private void setup_general_page () {
        unowned GLib.Settings settings = main_settings ();
        unowned GLib.Settings web = web_settings ();

        /* Web Application */
        unowned Ephy.WebApplication? webapp = Ephy.Shell.get_default ().get_webapp ();
        if (webapp != null && !Xdp.Portal.running_under_sandbox () &&
            !web_app_settings ().get_boolean (Prefs.EPHY_PREFS_WEB_APP_SYSTEM)) {
            update_webapp_icon (webapp.icon_path);
            webapp_url_row.set_text (webapp.url);
            webapp_title_row.set_text (webapp.name);
        }

        /* Web Content */
        web.bind (Prefs.EPHY_PREFS_WEB_ENABLE_ADBLOCK, adblock_allow_row, "active", GLib.SettingsBindFlags.DEFAULT);
        web.bind (Prefs.EPHY_PREFS_WEB_ENABLE_POPUPS, popups_allow_row, "active", GLib.SettingsBindFlags.INVERT_BOOLEAN);
        web.bind (Prefs.EPHY_PREFS_WEB_ENABLE_COOKIE_BANNER, cookie_banner_allow_row, "active",
                  GLib.SettingsBindFlags.INVERT_BOOLEAN);

        /* Homepage */
        PrefsC.settings_bind_with_mapping (settings, Prefs.EPHY_PREFS_HOMEPAGE_URL, new_tab_homepage_radiobutton, "active",
                                    GLib.SettingsBindFlags.DEFAULT,
                                    new_tab_homepage_get_mapping, new_tab_homepage_set_mapping, (void*) this, null);
        PrefsC.settings_bind_with_mapping (settings, Prefs.EPHY_PREFS_HOMEPAGE_URL, blank_homepage_radiobutton, "active",
                                    GLib.SettingsBindFlags.DEFAULT,
                                    blank_homepage_get_mapping, blank_homepage_set_mapping, (void*) this, null);
        PrefsC.settings_bind_with_mapping (settings, Prefs.EPHY_PREFS_HOMEPAGE_URL, custom_homepage_radiobutton, "active",
                                    GLib.SettingsBindFlags.DEFAULT,
                                    custom_homepage_get_mapping, custom_homepage_set_mapping, (void*) this, null);

        if (custom_homepage_radiobutton.get_active ()) {
            custom_homepage_entry.set_sensitive (true);
            custom_homepage_entry.set_text (settings.get_string (Prefs.EPHY_PREFS_HOMEPAGE_URL));
        } else {
            custom_homepage_entry.set_sensitive (false);
            custom_homepage_entry.set_text ("");
        }

        custom_homepage_entry.changed.connect (custom_homepage_entry_changed);
        custom_homepage_entry.icon_release.connect (custom_homepage_entry_icon_released);

        /* Downloads */
        PrefsC.settings_bind_with_mapping (state_settings (), Prefs.EPHY_PREFS_STATE_DOWNLOAD_DIR, download_folder_label, "label",
                                             GLib.SettingsBindFlags.GET,
                                             download_folder_get_mapping, null, (void*) this, null);
        web.bind (Prefs.EPHY_PREFS_WEB_ASK_ON_DOWNLOAD, ask_on_download_row, "active", GLib.SettingsBindFlags.DEFAULT);

        /* Session */
        settings.bind (Prefs.EPHY_PREFS_START_IN_INCOGNITO_MODE, start_in_incognito_mode_row, "active",
                       GLib.SettingsBindFlags.DEFAULT);
        PrefsC.settings_bind_with_mapping (settings, Prefs.EPHY_PREFS_RESTORE_SESSION_POLICY, restore_session_row, "active",
                                    GLib.SettingsBindFlags.DEFAULT,
                                    restore_session_get_mapping, restore_session_set_mapping, null, null);
        /* After the binding above, which ties "sensitive" to whether its key can be written and would replace this */
        settings.bind (Prefs.EPHY_PREFS_START_IN_INCOGNITO_MODE, restore_session_row, "sensitive",
                       GLib.SettingsBindFlags.GET | GLib.SettingsBindFlags.INVERT_BOOLEAN);

        /* Browsing */
        web.bind (Prefs.EPHY_PREFS_WEB_ENABLE_MOUSE_GESTURES, enable_mouse_gesture_row, "active", GLib.SettingsBindFlags.DEFAULT);
        web.bind (Prefs.EPHY_PREFS_WEB_SWITCH_TO_NEW_TAB, enable_switch_to_new_tab, "active", GLib.SettingsBindFlags.DEFAULT);
        web.bind (Prefs.EPHY_PREFS_WEB_ENABLE_NAVIGATION_GESTURES, enable_navigation_gestures_row, "active",
                  GLib.SettingsBindFlags.DEFAULT);

        /* Languages */
        web.bind (Prefs.EPHY_PREFS_WEB_ENABLE_SPELL_CHECKING, enable_spell_checking_row, "active",
                  GLib.SettingsBindFlags.DEFAULT);

        /* Developer */
        web.bind (Prefs.EPHY_PREFS_WEB_SHOW_DEVELOPER_ACTIONS, show_developer_actions_row, "active",
                  GLib.SettingsBindFlags.DEFAULT);
        web.bind (Prefs.EPHY_PREFS_WEB_ALWAYS_SHOW_FULL_URL, always_show_full_url_row, "active",
                  GLib.SettingsBindFlags.DEFAULT);

        init_lang_listbox ();
        init_search_engines ();
    }

    private static void on_always_show_full_url_row_active_changed (GLib.Object row, GLib.ParamSpec pspec) {
        unowned Ephy.Window window = (Ephy.Window) ((Gtk.Widget) row).get_ancestor (typeof (Ephy.Window));
        unowned Ephy.HeaderBar header_bar = (Ephy.HeaderBar) window.get_header_bar ();
        unowned Ephy.LocationEntry? location_entry = ((GLib.Object) header_bar.get_title_widget ()) as Ephy.LocationEntry;

        if (location_entry != null)
            location_entry.update_url_button_style ();
    }
}
