/* -*- Mode: C; tab-width: 2; indent-tabs-mode: nil; c-basic-offset: 2 -*- */
/*
 *  Copyright © 2000-2003 Marco Pesenti Gritti
 *  Copyright © 2003, 2004, 2005 Christian Persch
 *  Copyright © 2010, 2017 Igalia S.L.
 *
 *  This file is part of Epiphany.
 *
 *  Epiphany is free software: you can redistribute it and/or modify
 *  it under the terms of the GNU General Public License as published by
 *  the Free Software Foundation, either version 3 of the License, or
 *  (at your option) any later version.
 *
 *  Epiphany is distributed in the hope that it will be useful,
 *  but WITHOUT ANY WARRANTY; without even the implied warranty of
 *  MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 *  GNU General Public License for more details.
 *
 *  You should have received a copy of the GNU General Public License
 *  along with Epiphany.  If not, see <http://www.gnu.org/licenses/>.
 */

namespace Ephy {

/* The preferences dialog, prefs-dialog.blp */
public sealed class PrefsDialog : Adw.PreferencesDialog {
    private unowned PrefsGeneralPage general_page;

    private unowned Ephy.Window? parent_window;

    // only used without TECH_PREVIEW and CANARY, which have the page from the start
    private unowned PrefsFeaturesPage? features_page;

    class construct {
        set_template_from_resource ("/com/oculusdesktop/web/gtk/prefs-dialog.ui");

        bind_template_child_full ("general_page", false, 0);

        /* Template file callbacks */
        bind_template_callback_full ("on_closed", (GLib.Callback) on_closed);
        bind_template_callback_full ("on_autofill_row_activated", (GLib.Callback) on_autofill_row_activated);
        bind_template_callback_full ("on_clear_data_row_activated", (GLib.Callback) on_clear_data_row_activated);
        bind_template_callback_full ("on_manage_webapp_additional_urls_row_activated",
                                     (GLib.Callback) on_manage_webapp_additional_urls_row_activated);
    }

    construct {
        init_template ();

        general_page = (PrefsGeneralPage) get_template_child (typeof (PrefsDialog), "general_page");

        set_size_request (360, 200);
        general_page.get_search_engine_list_box ().add_search_engine_row_activated.connect (on_add_search_engine_row_activated);

        if (Config.TECH_PREVIEW != 0 || Config.CANARY != 0) {
            add ((Adw.PreferencesPage) GLib.Object.new (typeof (PrefsFeaturesPage), "dialog", this));
        } else {
            sync_features ();
            Ephy.settings_get (Prefs.EPHY_PREFS_UI_SCHEMA).changed[Prefs.EPHY_PREFS_UI_WEBKIT_FEATURES_PANEL].connect (on_features_setting_changed);
        }
    }

    public unowned Ephy.Window? get_parent_window () {
        return parent_window;
    }

    public void set_parent_window (Ephy.Window? window) {
        parent_window = window;
    }

    public void show_clear_data_view () {
        set_visible_page_name ("privacy-page");

        push_subpage (new ClearDataView ());
    }

    private static void on_closed (PrefsDialog self) {
        self.general_page.on_pd_close_request ();
    }

    private void on_add_search_engine_row_activated () {
        unowned Ephy.SearchEngineManager manager = Ephy.EmbedShell.get_default ().get_search_engine_manager ();

        var empty_engine = (Ephy.SearchEngine) GLib.Object.new (typeof (Ephy.SearchEngine),
                                                                "name", _("New search engine"),
                                                                "url", "https://www.example.com/search?q=%s");

        push_subpage (new PrefsSearchEnginePage (empty_engine, manager, true));
    }

    private static void on_autofill_row_activated (Gtk.Widget privacy_page, PrefsDialog self) {
        self.push_subpage (new AutoFillView ());
    }

    private static void on_manage_webapp_additional_urls_row_activated (Gtk.Widget general_page, PrefsDialog self) {
        self.push_subpage (new WebappAdditionalURLsDialog ());
    }

    private static void on_clear_data_row_activated (Gtk.Widget privacy_page, PrefsDialog self) {
        self.show_clear_data_view ();
    }

    private void on_features_setting_changed () {
        sync_features ();
    }

    private void sync_features () {
        bool enable_features = Ephy.settings_get (Prefs.EPHY_PREFS_UI_SCHEMA).get_boolean (Prefs.EPHY_PREFS_UI_WEBKIT_FEATURES_PANEL);

        if (enable_features && features_page == null) {
            var page = (PrefsFeaturesPage) GLib.Object.new (typeof (PrefsFeaturesPage), "dialog", this);
            features_page = page;
            add (page);
        } else if (features_page != null) {
            remove (features_page);
            features_page = null;
        }
    }
}

}
