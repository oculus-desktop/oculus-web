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

/* The preferences dialog: the pages in Marble's settings view, tabs in the header bar and search */
public sealed class PrefsDialog : Adw.Dialog {
    private Marble.SettingsView view;
    private unowned PrefsGeneralPage general_page;

    private unowned Ephy.Window? parent_window;

    // only used without TECH_PREVIEW and CANARY, which have the page from the start
    private unowned PrefsFeaturesPage? features_page;

    construct {
        title = _("Preferences");
        content_width = 640;
        content_height = 580;
        set_size_request (360, 200);

        view = new Marble.SettingsView () {
            title = _("Preferences")
        };
        child = view;

        var narrow = new Adw.Breakpoint (Adw.BreakpointCondition.parse ("max-width: 500px"));
        narrow.add_setter (view, "narrow", true);
        add_breakpoint (narrow);

        var general = (PrefsGeneralPage) GLib.Object.new (typeof (PrefsGeneralPage));
        general_page = general;
        general.webapp_additional_row_activated.connect (on_manage_webapp_additional_urls_row_activated);
        general.get_search_engine_list_box ().add_search_engine_row_activated.connect (on_add_search_engine_row_activated);
        add_page (general);

        var privacy = (PrefsPrivacyPage) GLib.Object.new (typeof (PrefsPrivacyPage));
        privacy.autofill_row_activated.connect (on_autofill_row_activated);
        privacy.clear_data_row_activated.connect (show_clear_data_view);
        add_page (privacy);

        add_page ((Adw.PreferencesPage) GLib.Object.new (typeof (PrefsAppearancePage)));

        closed.connect (on_closed);

        if (Config.TECH_PREVIEW != 0 || Config.CANARY != 0) {
            add_features_page ();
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

    public void set_visible_page_name (string name) {
        view.visible_page_name = name;
    }

    public void push_subpage (Adw.NavigationPage page) {
        view.push_subpage (page);
    }

    public void pop_subpage () {
        view.pop_subpage ();
    }

    public void add_toast (Granite.Toast toast) {
        view.add_toast (toast);
    }

    public void show_clear_data_view () {
        set_visible_page_name ("privacy-page");

        push_subpage (new ClearDataView ());
    }

    private void add_page (Adw.PreferencesPage page) {
        view.add_page (page, page.name, page.title);
    }

    private unowned PrefsFeaturesPage add_features_page () {
        var page = (PrefsFeaturesPage) GLib.Object.new (typeof (PrefsFeaturesPage), "dialog", this);
        add_page (page);

        // Only one breakpoint applies, the last added that fits: the narrower one does both jobs
        var compact = new Adw.Breakpoint (Adw.BreakpointCondition.parse ("max-width: 600px"));
        compact.add_setter (page, "adaptive-mode", Ephy.AdaptiveMode.NARROW);
        add_breakpoint (compact);

        var narrow = new Adw.Breakpoint (Adw.BreakpointCondition.parse ("max-width: 500px"));
        narrow.add_setter (page, "adaptive-mode", Ephy.AdaptiveMode.NARROW);
        narrow.add_setter (view, "narrow", true);
        add_breakpoint (narrow);

        unowned PrefsFeaturesPage added = page;
        return added;
    }

    private void on_closed () {
        general_page.on_pd_close_request ();
    }

    private void on_add_search_engine_row_activated () {
        unowned Ephy.SearchEngineManager manager = Ephy.EmbedShell.get_default ().get_search_engine_manager ();

        var empty_engine = (Ephy.SearchEngine) GLib.Object.new (typeof (Ephy.SearchEngine),
                                                                "name", _("New search engine"),
                                                                "url", "https://www.example.com/search?q=%s");

        push_subpage (new PrefsSearchEnginePage (empty_engine, manager, true));
    }

    private void on_autofill_row_activated () {
        push_subpage (new AutoFillView ());
    }

    private void on_manage_webapp_additional_urls_row_activated () {
        push_subpage (new WebappAdditionalURLsDialog ());
    }

    private void on_features_setting_changed () {
        sync_features ();
    }

    private void sync_features () {
        bool enable_features = Ephy.settings_get (Prefs.EPHY_PREFS_UI_SCHEMA).get_boolean (Prefs.EPHY_PREFS_UI_WEBKIT_FEATURES_PANEL);

        if (enable_features && features_page == null) {
            features_page = add_features_page ();
        } else if (features_page != null) {
            view.remove_page (features_page);
            features_page = null;
        }
    }
}

}
