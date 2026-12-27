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
    private unowned Adw.SwitchRow sync_passwords_row;
    private bool showing_sync;
    private bool changing_sync;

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
        bind_template_child_full ("sync_passwords_row", false, 0);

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
        sync_passwords_row = (Adw.SwitchRow) get_template_child (typeof (PrefsPrivacyPage), "sync_passwords_row");

        setup_privacy_page ();
        setup_password_sync ();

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

    /* The setting is the keyring service's, one for passkeys and passwords alike */
    private void setup_password_sync () {
        unowned Ephy.CloudSync? cloud = Ephy.EmbedShell.get_default ().get_cloud_sync ();
        if (cloud == null)
            return;

        cloud.notify.connect (show_password_sync);
        sync_passwords_row.notify["active"].connect (sync_passwords_toggled);
        show_password_sync ();
        cloud.refresh.begin ();
    }

    private void show_password_sync () {
        unowned Ephy.CloudSync cloud = Ephy.EmbedShell.get_default ().get_cloud_sync ();
        sync_passwords_row.visible = cloud.available;
        /* Not while the person's choice is being carried out */
        if (changing_sync)
            return;

        showing_sync = true;
        sync_passwords_row.active = cloud.enabled;
        showing_sync = false;
        sync_passwords_row.subtitle = cloud.enabled
                                      ? _("On. New passkeys and saved passwords go to Mauborgne")
                                      : _("Use them on your other computers and your phone");
    }

    private void sync_passwords_toggled () {
        if (!showing_sync)
            change_password_sync.begin (sync_passwords_row.active);
    }

    private async void change_password_sync (bool on) {
        unowned Ephy.CloudSync cloud = Ephy.EmbedShell.get_default ().get_cloud_sync ();
        changing_sync = true;
        sync_passwords_row.sensitive = false;

        var parent_window = yield Ephy.Passkeys.window_handle ((Gtk.Window) get_root ());
        yield cloud.request_change (on, parent_window);

        changing_sync = false;
        sync_passwords_row.sensitive = true;
        /* Back to how it was, should it have failed or been cancelled */
        show_password_sync ();
    }

    private static void on_autofill_row_activated (Gtk.Widget row, PrefsPrivacyPage self) {
        self.autofill_row_activated ();
    }

    private static void on_clear_data_row_activated (Gtk.Widget row, PrefsPrivacyPage self) {
        self.clear_data_row_activated ();
    }
}
