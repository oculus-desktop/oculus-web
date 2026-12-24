/* -*- Mode: C; tab-width: 2; indent-tabs-mode: nil; c-basic-offset: 2 -*- */

namespace Ephy {

/* The base domains a web app also opens itself, webapp-additional-urls-dialog.blp */
[CCode (lower_case_csuffix = "webapp_additional_urls_dialog")]
public sealed class WebappAdditionalURLsDialog : Adw.NavigationPage {
    private unowned Adw.PreferencesGroup url_group;
    private unowned Adw.EntryRow add_row;
    private unowned Gtk.Button add_button;

    class construct {
        set_template_from_resource ("/com/oculusdesktop/web/gtk/webapp-additional-urls-dialog.ui");

        bind_template_child_full ("url_group", false, 0);
        bind_template_child_full ("add_row", false, 0);
        bind_template_child_full ("add_button", false, 0);

        bind_template_callback_full ("on_add_clicked", (GLib.Callback) on_add_clicked);
        bind_template_callback_full ("on_add_row_changed", (GLib.Callback) on_add_row_changed);
        bind_template_callback_full ("on_add_row_entry_activated", (GLib.Callback) on_add_row_entry_activated);
    }

    construct {
        init_template ();

        url_group = (Adw.PreferencesGroup) get_template_child (typeof (WebappAdditionalURLsDialog), "url_group");
        add_row = (Adw.EntryRow) get_template_child (typeof (WebappAdditionalURLsDialog), "add_row");
        add_button = (Gtk.Button) get_template_child (typeof (WebappAdditionalURLsDialog), "add_button");

        realize.connect (realize_dialog_cb);
    }

    private static unowned GLib.Settings web_app_settings () {
        return Ephy.settings_get (Prefs.EPHY_PREFS_WEB_APP_SCHEMA);
    }

    private static GLib.Uri parse_url (string url) throws GLib.UriError {
        if (url.index_of ("://") < 0)
            return GLib.Uri.parse ("http://" + url, GLib.UriFlags.PARSE_RELAXED);

        return GLib.Uri.parse (url, GLib.UriFlags.PARSE_RELAXED);
    }

    private void on_remove_clicked (Gtk.Button button) {
        unowned Adw.ActionRow row = (Adw.ActionRow) button.get_ancestor (typeof (Adw.ActionRow));

        string[] urls = web_app_settings ().get_strv (Prefs.EPHY_PREFS_WEB_APP_ADDITIONAL_URLS);
        string[] new_urls = Ephy.strv_remove (urls, row.get_title ());
        web_app_settings ().set_strv (Prefs.EPHY_PREFS_WEB_APP_ADDITIONAL_URLS, new_urls);

        url_group.remove (row);
    }

    private void add_row_internal (string url) {
        var row = new Adw.ActionRow ();

        row.set_use_markup (false);
        row.set_title (url);
        var remove_button = new Gtk.Button ();
        remove_button.clicked.connect (on_remove_clicked);
        remove_button.set_icon_name ("edit-delete-symbolic");
        remove_button.add_css_class ("flat");
        remove_button.set_tooltip_text (_("Remove URL"));
        remove_button.set_valign (Gtk.Align.CENTER);
        row.add_suffix (remove_button);

        url_group.add (row);
    }

    private static void on_add_clicked (Gtk.Button button, WebappAdditionalURLsDialog self) {
        unowned string url = self.add_row.get_text ();
        GLib.Uri uri;

        string[] urls = web_app_settings ().get_strv (Prefs.EPHY_PREFS_WEB_APP_ADDITIONAL_URLS);

        try {
            uri = parse_url (url);
        } catch (GLib.UriError e) {
            C.warning ("Could not parse url %s: %s", url, e.message);
            return;
        }

        string? base_domain = Ephy.uri_get_base_domain (uri.get_host ());
        if (base_domain == null) {
            C.warning ("Could not get base domain from host %s", uri.get_host ());
            return;
        }

        string[] lower_urls = {};
        foreach (unowned string existing in urls)
            lower_urls += existing.down ();

        if (base_domain in lower_urls)
            return;

        self.add_row_internal (base_domain);

        string[] new_urls = Ephy.strv_append (lower_urls, base_domain);
        web_app_settings ().set_strv (Prefs.EPHY_PREFS_WEB_APP_ADDITIONAL_URLS, new_urls);

        self.add_row.set_text ("");
    }

    private static void on_add_row_changed (Gtk.Editable editable, WebappAdditionalURLsDialog self) {
        bool valid = true;

        try {
            parse_url (editable.get_text ());
        } catch (GLib.UriError e) {
            valid = false;
        }

        self.add_button.set_sensitive (valid);
    }

    private static void on_add_row_entry_activated (Adw.EntryRow row, WebappAdditionalURLsDialog self) {
        self.add_button.activate ();
    }

    private void realize_dialog_cb () {
        string[] urls = web_app_settings ().get_strv (Prefs.EPHY_PREFS_WEB_APP_ADDITIONAL_URLS);

        foreach (unowned string url in urls)
            add_row_internal (url);
    }
}

}
