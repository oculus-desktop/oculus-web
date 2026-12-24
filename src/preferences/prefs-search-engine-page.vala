/* -*- Mode: C; tab-width: 2; indent-tabs-mode: nil; c-basic-offset: 2 -*- */

/* The page to add or edit a search engine, prefs-search-engine-page.blp */
public class PrefsSearchEnginePage : Adw.NavigationPage {
    /* Widgets */
    private unowned Adw.EntryRow name_row;
    private unowned Adw.EntryRow address_row;
    private unowned Adw.EntryRow shortcut_row;
    private unowned Adw.ButtonRow button_row;

    private Ephy.SearchEngine? engine;

    public Ephy.SearchEngine search_engine { private get; construct; }
    public Ephy.SearchEngineManager manager { private get; construct; }
    public bool engine_is_new { private get; construct; }

    class construct {
        set_template_from_resource ("/com/oculusdesktop/web/gtk/prefs-search-engine-page.ui");

        bind_template_child_full ("name_row", false, 0);
        bind_template_child_full ("address_row", false, 0);
        bind_template_child_full ("shortcut_row", false, 0);
        bind_template_child_full ("button_row", false, 0);

        bind_template_callback_full ("on_button_row_activated", (GLib.Callback) on_button_row_activated);
    }

    construct {
        init_template ();

        name_row = (Adw.EntryRow) get_template_child (typeof (PrefsSearchEnginePage), "name_row");
        address_row = (Adw.EntryRow) get_template_child (typeof (PrefsSearchEnginePage), "address_row");
        shortcut_row = (Adw.EntryRow) get_template_child (typeof (PrefsSearchEnginePage), "shortcut_row");
        button_row = (Adw.ButtonRow) get_template_child (typeof (PrefsSearchEnginePage), "button_row");

        engine = search_engine;

        assert (engine != null);
        assert (manager != null);

        name_row.set_text (engine.name);
        address_row.set_text (engine.url);
        shortcut_row.set_text (engine.bang);

        name_row.update_property (Gtk.AccessibleProperty.REQUIRED, true, -1);
        address_row.update_property (Gtk.AccessibleProperty.REQUIRED, true, -1);

        if (engine_is_new) {
            set_title (_("Add Search Engine"));

            button_row.set_title (_("Add Search Engine"));
            button_row.add_css_class ("suggested-action");
        } else {
            set_title (_("Edit Search Engine"));

            button_row.set_title (_("Remove Search Engine"));
            button_row.add_css_class ("destructive-action");
        }

        name_row.notify["text"].connect (on_name_row_text_changed);
        address_row.notify["text"].connect (on_address_row_text_changed);
        shortcut_row.notify["text"].connect (on_shortcut_row_text_changed);

        on_manager_items_changed (0, 0, manager.get_n_items ());
        manager.items_changed.connect (on_manager_items_changed);
    }

    public PrefsSearchEnginePage (Ephy.SearchEngine search_engine, Ephy.SearchEngineManager manager, bool engine_is_new) {
        GLib.Object (search_engine: search_engine, manager: manager, engine_is_new: engine_is_new);
    }

    private static void set_row_as_invalid (Adw.EntryRow row, string error_message) {
        row.set_tooltip_text (error_message);
        row.add_css_class ("error");
        row.update_state (Gtk.AccessibleState.INVALID, Gtk.AccessibleInvalidState.TRUE, -1);
    }

    private static void set_row_as_valid (Adw.EntryRow row) {
        row.set_tooltip_text (null);
        row.remove_css_class ("error");
        row.reset_state (Gtk.AccessibleState.INVALID);
    }

    /* Returns whether @address is a valid search address, or else what is wrong with it in @error_message */
    private static bool validate_search_engine_address (string address, out unowned string? error_message) {
        error_message = null;

        if (address == "") {
            error_message = _("This field is required");
            return false;
        }

        if (!address.has_prefix ("http://") && !address.has_prefix ("https://")) {
            error_message = _("Address must start with either http:// or https://");
            return false;
        }

        var uri_friendly_pattern_address = new GLib.StringBuilder (address);
        /* As %s is not correctly percent-encoded, g_uri_parse() will fail here if it
         * is in the address. So workaround this by replacing the user-facing %s with
         * a percent-encoded %s.
         */
        uint search_terms_count = uri_friendly_pattern_address.replace ("%s", "%25s");
        if (search_terms_count == 0) {
            error_message = _("Address must contain the search term represented by %s");
            return false;
        } else if (search_terms_count > 1) {
            error_message = _("Address should not contain the search term several times");
            return false;
        }

        GLib.Uri uri;
        try {
            uri = GLib.Uri.parse (uri_friendly_pattern_address.str, GLib.UriFlags.PARSE_RELAXED);
        } catch (GLib.UriError e) {
            error_message = _("Address is not a valid URL");
            return false;
        }

        unowned string? host = uri.get_host ();
        if (host == null || host == "") {
            error_message = _("Address is not a valid URL. The address should look like https://www.example.com/search?q=%s");
            return false;
        }

        /* The address is valid. */
        return true;
    }

    private void on_name_row_text_changed () {
        unowned string new_name = name_row.get_text ();

        /* This is an edge case when you copy the whole name then paste it again in
         * place of the whole current name. GtkEntry will record a notify signal even
         * if the name didn't actually change. This could toggle the entry as invalid
         * because the engine would already exist, so don't go any further in this case.
         */
        if (engine.name == new_name)
            return;

        /* Name validation. */
        if (new_name == "") {
            set_row_as_invalid (name_row, _("A name is required"));
        } else if (manager.find_engine_by_name (new_name) != null) {
            set_row_as_invalid (name_row, _("This search engine already exists"));
        } else {
            set_row_as_valid (name_row);

            /* Let's not overwrite any existing bang, as that's likely not what is wanted.
             * For example when I wanted to rename my "wiktionary en" search engine that
             * had the !wte bang, it replaced the bang with !we, which is the one for
             * "Wikipedia (en)". That's just annoying, so only do it when there hasn't
             * been any bang added yet.
             */
            if (shortcut_row.get_text () == "") {
                string new_bang = Ephy.SearchEngine.build_bang_for_name (new_name);

                shortcut_row.set_text (new_bang);
                engine.bang = new_bang;
            }

            engine.name = new_name;

            if (!engine_is_new)
                manager.save_to_settings ();
        }
    }

    private void on_address_row_text_changed () {
        unowned string? validation_message;
        unowned string url = address_row.get_text ();

        /* Address in invalid. */
        if (!validate_search_engine_address (url, out validation_message)) {
            set_row_as_invalid (address_row, validation_message);
        } else { /* Address in valid. */
            set_row_as_valid (address_row);
            engine.url = url;

            if (!engine_is_new)
                manager.save_to_settings ();
        }

        address_row.set_title (url == "" ? _("Address (with search term as %s)") : _("Address"));
    }

    private void on_shortcut_row_text_changed () {
        unowned string bang = shortcut_row.get_text ();

        /* Checks if the bang already exists */
        if (bang != engine.bang && manager.has_bang (bang)) {
            set_row_as_invalid (shortcut_row, _("This shortcut is already used."));
        } else if (bang.index_of_char (' ') >= 0) {
            set_row_as_invalid (shortcut_row, _("Search shortcuts must not contain any space."));
        } else if (bang != "" && /* Empty bangs are allowed if none is wanted. */
                   (!bang.get_char ().ispunct () ||
                    /* "Punctuation" covers a wide range of symbols, with some
                     * of them that obviously don't make sense at all. So make
                     * sure those aren't allowed.
                     */
                    "(){}[].,".index_of_char (bang.get_char ()) >= 0)) {
            set_row_as_invalid (shortcut_row, _("Search shortcuts should start with a symbol such as !, # or @."));
        } else {
            set_row_as_valid (shortcut_row);
            engine.bang = bang;

            if (!engine_is_new)
                manager.save_to_settings ();
        }

        shortcut_row.set_title (bang == "" ? _("Shortcut (for example !ddg)") : _("Shortcut"));
    }

    private void on_manager_items_changed (uint position, uint removed, uint added) {
        uint n_items = manager.get_n_items ();

        /* We don't allow removing the engine if it's the last one, as it
         * doesn't make sense at all and just too much relies on having a
         * search engine available.
         */
        if (!engine_is_new)
            button_row.set_sensitive (n_items > 1);
    }

    private static void on_button_row_activated (Adw.ButtonRow button_row, PrefsSearchEnginePage self) {
        unowned Adw.PreferencesDialog prefs_dialog = (Adw.PreferencesDialog) self.get_ancestor (typeof (Adw.PreferencesDialog));

        if (!self.engine_is_new) {
            self.manager.delete_engine (self.engine);
            self.engine = null;
        } else {
            self.manager.add_engine (self.engine);
        }

        self.manager.save_to_settings ();
        prefs_dialog.pop_subpage ();
    }
}
