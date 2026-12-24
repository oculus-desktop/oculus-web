/* -*- Mode: C; tab-width: 2; indent-tabs-mode: nil; c-basic-offset: 2 -*- */

/* The privacy page of the preferences, prefs-privacy-page.blp */
public class PrefsPrivacyPage : Adw.PreferencesPage {
    /* Web Tracking */
    private unowned Adw.SwitchRow enable_itp_row;
    private unowned Adw.SwitchRow enable_website_data_storage_row;

    /* Search Suggestions */
    private unowned Gtk.Widget search_suggestions_box;
    private unowned Adw.SwitchRow enable_search_suggestions_row;

    /* Passwords */
    private unowned Adw.SwitchRow remember_passwords_row;

    /* Autofill Data */
    private unowned Adw.SwitchRow autofill_data_row;

    public signal void clear_data_row_activated ();
    public signal void autofill_row_activated ();

    class construct {
        set_template_from_resource ("/com/oculusdesktop/web/gtk/prefs-privacy-page.ui");

        /* Web Tracking */
        bind_template_child_full ("enable_itp_row", false, 0);
        bind_template_child_full ("enable_website_data_storage_row", false, 0);

        /* Search Suggestions */
        bind_template_child_full ("search_suggestions_box", false, 0);
        bind_template_child_full ("enable_search_suggestions_row", false, 0);

        /* Passwords */
        bind_template_child_full ("remember_passwords_row", false, 0);

        /* Forms and Autofill */
        bind_template_child_full ("autofill_data_row", false, 0);

        /* Template file callbacks */
        bind_template_callback_full ("on_autofill_row_activated", (GLib.Callback) on_autofill_row_activated);
        bind_template_callback_full ("on_clear_data_row_activated", (GLib.Callback) on_clear_data_row_activated);
    }

    construct {
        var mode = Ephy.EmbedShell.get_default ().mode;

        init_template ();

        enable_itp_row = (Adw.SwitchRow) get_template_child (typeof (PrefsPrivacyPage), "enable_itp_row");
        enable_website_data_storage_row = (Adw.SwitchRow) get_template_child (typeof (PrefsPrivacyPage), "enable_website_data_storage_row");
        search_suggestions_box = (Gtk.Widget) get_template_child (typeof (PrefsPrivacyPage), "search_suggestions_box");
        enable_search_suggestions_row = (Adw.SwitchRow) get_template_child (typeof (PrefsPrivacyPage), "enable_search_suggestions_row");
        remember_passwords_row = (Adw.SwitchRow) get_template_child (typeof (PrefsPrivacyPage), "remember_passwords_row");
        autofill_data_row = (Adw.SwitchRow) get_template_child (typeof (PrefsPrivacyPage), "autofill_data_row");

        setup_privacy_page ();

        search_suggestions_box.set_visible (mode != Ephy.EmbedShellMode.APPLICATION);
    }

    private void setup_privacy_page () {
        unowned GLib.Settings web_settings = Ephy.settings_get (Prefs.EPHY_PREFS_WEB_SCHEMA);

        /* Web Tracking */
        web_settings.bind (Prefs.EPHY_PREFS_WEB_ENABLE_ITP, enable_itp_row, "active", GLib.SettingsBindFlags.DEFAULT);
        web_settings.bind (Prefs.EPHY_PREFS_WEB_ENABLE_WEBSITE_DATA_STORAGE, enable_website_data_storage_row, "active",
                           GLib.SettingsBindFlags.DEFAULT);

        /* Passwords */
        web_settings.bind (Prefs.EPHY_PREFS_WEB_REMEMBER_PASSWORDS, remember_passwords_row, "active", GLib.SettingsBindFlags.DEFAULT);

        /* Forms and Autofill */
        web_settings.bind (Prefs.EPHY_PREFS_WEB_AUTOFILL_DATA, autofill_data_row, "active", GLib.SettingsBindFlags.DEFAULT);

        /* Search Suggestions */
        Ephy.settings_get (Prefs.EPHY_PREFS_SCHEMA).bind (Prefs.EPHY_PREFS_USE_SEARCH_SUGGESTIONS,
                                                          enable_search_suggestions_row, "active",
                                                          GLib.SettingsBindFlags.DEFAULT);
    }

    private static void on_autofill_row_activated (Gtk.Widget row, PrefsPrivacyPage self) {
        self.autofill_row_activated ();
    }

    private static void on_clear_data_row_activated (Gtk.Widget row, PrefsPrivacyPage self) {
        self.clear_data_row_activated ();
    }
}
