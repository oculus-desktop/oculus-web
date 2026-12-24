/* -*- Mode: C; tab-width: 2; indent-tabs-mode: nil; c-basic-offset: 2 -*- */
/*
 *  Copyright © 2014, 2015 Igalia S.L.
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

/*
 * A dialog to show basic TLS connection information, which allows opening the certificate dialog for more detail. It
 * can also be used to show that a connection does not use TLS at all.
 */
namespace Ephy {

public sealed class SecurityDialog : Adw.Dialog {
    /* The order matters: the address is applied before the rest */
    private string? _address;
    public string address {
        construct { _address = value; }
    }
    private GLib.TlsCertificate? _certificate;
    public GLib.TlsCertificate certificate {
        construct { _certificate = value; }
    }
    private Ephy.SecurityLevel _security_level;
    public Ephy.SecurityLevel security_level {
        construct { _security_level = value; }
    }
    private GLib.TlsCertificateFlags _tls_errors;
    public GLib.TlsCertificateFlags tls_errors {
        construct { _tls_errors = value; }
    }

    private string? decoded_hostname;
    private unowned Adw.StatusPage status_page;
    private unowned Gtk.Button certificate_button;
    private unowned Gtk.ListBox listbox;
    private unowned Adw.ComboRow ad_combo_row;
    private unowned Adw.ComboRow notification_combo_row;
    private unowned Adw.ComboRow save_password_combo_row;
    private unowned Adw.ComboRow access_location_combo_row;
    private unowned Adw.ComboRow access_microphone_combo_row;
    private unowned Adw.ComboRow access_webcam_combo_row;
    private unowned Adw.ComboRow access_display_combo_row;
    private unowned Adw.ComboRow autoplay_combo_row;

    class construct {
        set_template_from_resource ("/com/oculusdesktop/web/gtk/security-dialog.ui");

        bind_template_child_full ("status_page", false, 0);
        bind_template_child_full ("listbox", false, 0);
        bind_template_child_full ("certificate_button", false, 0);

        bind_template_callback_full ("certificate_button_clicked_cb", (GLib.Callback) certificate_button_clicked_cb);
    }

    construct {
        init_template ();
        status_page = (Adw.StatusPage) get_template_child (typeof (SecurityDialog), "status_page");
        listbox = (Gtk.ListBox) get_template_child (typeof (SecurityDialog), "listbox");
        certificate_button = (Gtk.Button) get_template_child (typeof (SecurityDialog), "certificate_button");

        add_permission_rows ();

        apply_address (_address);
        apply_security_level (_security_level);

        if (_certificate == null)
            certificate_button.set_visible (false);
    }

    /* C gets the floating reference from create(); this keeps Vala's implicit constructor off its name */
    [CCode (cname = "ephy_security_dialog_new_unused")]
    private SecurityDialog () {
    }

    [CCode (cname = "ephy_security_dialog_new")]
    public static unowned Gtk.Widget create (string address,
                                             GLib.TlsCertificate? certificate,
                                             GLib.TlsCertificateFlags tls_errors,
                                             Ephy.SecurityLevel security_level) {
        return (Gtk.Widget) DialogsC.object_new (typeof (SecurityDialog),
                                                 "address", address,
                                                 "certificate", certificate,
                                                 "security-level", security_level,
                                                 "tls-errors", tls_errors,
                                                 null);
    }

    private void add_permission_rows () {
        /* TRANSLATORS: This is a permission toggle in the Security & Permissions dialog. */
        ad_combo_row = add_permission_combo_row (_("Advertisements"), true, null);
        ad_combo_row.notify["selected"].connect (on_ad_combo_row_changed);
        listbox.append (ad_combo_row);
        /* TRANSLATORS: This is a permission toggle in the Security & Permissions dialog. */
        notification_combo_row = add_permission_combo_row (_("Notifications"), false, null);
        notification_combo_row.notify["selected"].connect (on_notification_combo_row_changed);
        listbox.append (notification_combo_row);
        /* TRANSLATORS: This is a permission toggle in the Security & Permissions dialog. */
        save_password_combo_row = add_permission_combo_row (_("Password Saving"), false, null);
        save_password_combo_row.notify["selected"].connect (on_save_password_combo_row_changed);
        listbox.append (save_password_combo_row);
        /* TRANSLATORS: This is a permission toggle in the Security & Permissions dialog. */
        access_location_combo_row = add_permission_combo_row (_("Location Access"), false, null);
        access_location_combo_row.notify["selected"].connect (on_access_location_combo_row_changed);
        listbox.append (access_location_combo_row);
        /* TRANSLATORS: This is a permission toggle in the Security & Permissions dialog. */
        access_microphone_combo_row = add_permission_combo_row (_("Microphone Access"), false, null);
        access_microphone_combo_row.notify["selected"].connect (on_access_microphone_combo_row_changed);
        listbox.append (access_microphone_combo_row);
        /* TRANSLATORS: This is a permission toggle in the Security & Permissions dialog. */
        access_webcam_combo_row = add_permission_combo_row (_("Webcam Access"), false, null);
        access_webcam_combo_row.notify["selected"].connect (on_access_webcam_combo_row_changed);
        listbox.append (access_webcam_combo_row);
        /* TRANSLATORS: This is a permission toggle in the Security & Permissions dialog. */
        access_display_combo_row = add_permission_combo_row (_("Display Access"), false, null);
        access_display_combo_row.notify["selected"].connect (on_access_display_combo_row_changed);
        listbox.append (access_display_combo_row);
        /* TRANSLATORS: This is a permission toggle in the Security & Permissions dialog. */
        autoplay_combo_row = add_permission_combo_row (_("Media Autoplay"), false, _("Without Sound"));
        autoplay_combo_row.notify["selected"].connect (on_autoplay_policy_combo_row_changed);
        listbox.append (autoplay_combo_row);
    }

    /* Returns the floating row; the caller appends it to the list */
    private static unowned Adw.ComboRow add_permission_combo_row (string name, bool no_ask, string? third_option_name) {
        unowned Adw.ComboRow widget = (Adw.ComboRow) DialogsC.object_new (typeof (Adw.ComboRow), null);
        widget.set_use_markup (false);
        widget.set_title (name);

        var list = new Gtk.StringList (null);
        list.append (_("Allow"));
        list.append (_("Deny"));
        if (!no_ask)
            list.append (third_option_name == null ? _("Ask") : third_option_name);

        widget.set_model (list);

        return widget;
    }

    private void set_permission_ads_combo_row_state (Ephy.PermissionsManager permissions_manager, string origin) {
        unowned GLib.Settings web_settings = Ephy.settings_get (Prefs.EPHY_PREFS_WEB_SCHEMA);

        switch (permissions_manager.get_permission (Ephy.PermissionType.SHOW_ADS, origin)) {
        case Ephy.Permission.UNDECIDED:
            ad_combo_row.set_selected ((uint) web_settings.get_boolean (Prefs.EPHY_PREFS_WEB_ENABLE_ADBLOCK));
            break;
        case Ephy.Permission.DENY:
            ad_combo_row.set_selected (1);
            break;
        case Ephy.Permission.PERMIT:
            ad_combo_row.set_selected (0);
            break;
        }
    }

    private static void set_permission_combo_row_state (Ephy.PermissionsManager permissions_manager,
                                                        Ephy.PermissionType permission_type,
                                                        string origin,
                                                        Adw.ComboRow widget) {
        switch (permissions_manager.get_permission (permission_type, origin)) {
        case Ephy.Permission.PERMIT:
            widget.set_selected (0);
            break;
        case Ephy.Permission.DENY:
            widget.set_selected (1);
            break;
        case Ephy.Permission.UNDECIDED:
            widget.set_selected (2);
            break;
        }
    }

    private void apply_address (string address) {
        try {
            var uri = GLib.Uri.parse (address, GLib.UriFlags.PARSE_RELAXED);
            status_page.set_title (uri.get_host ());
        } catch (GLib.UriError e) {
        }

        string? decoded_url = Ephy.uri_decode (address);
        if (decoded_url == null)
            decoded_url = address;
        decoded_hostname = Ephy.uri_get_decoded_host (decoded_url);

        string? origin = Ephy.uri_to_security_origin (address);
        if (origin == null)
            return;

        unowned Ephy.PermissionsManager permissions_manager = Ephy.EmbedShell.get_default ().get_permissions_manager ();
        set_permission_ads_combo_row_state (permissions_manager, origin);
        set_permission_combo_row_state (permissions_manager, Ephy.PermissionType.SHOW_NOTIFICATIONS, origin, notification_combo_row);
        set_permission_combo_row_state (permissions_manager, Ephy.PermissionType.SAVE_PASSWORD, origin, save_password_combo_row);
        set_permission_combo_row_state (permissions_manager, Ephy.PermissionType.ACCESS_LOCATION, origin, access_location_combo_row);
        set_permission_combo_row_state (permissions_manager, Ephy.PermissionType.ACCESS_MICROPHONE, origin, access_microphone_combo_row);
        set_permission_combo_row_state (permissions_manager, Ephy.PermissionType.ACCESS_WEBCAM, origin, access_webcam_combo_row);
        set_permission_combo_row_state (permissions_manager, Ephy.PermissionType.ACCESS_DISPLAY, origin, access_display_combo_row);
        set_permission_combo_row_state (permissions_manager, Ephy.PermissionType.AUTOPLAY_POLICY, origin, autoplay_combo_row);
    }

    private void apply_security_level (Ephy.SecurityLevel security_level) {
        string address_text = GLib.Markup.printf_escaped ("<span weight=\"bold\">%s</span>", decoded_hostname);
        status_page.set_title (decoded_hostname);

        switch (security_level) {
        case Ephy.SecurityLevel.UNACCEPTABLE_CERTIFICATE:
            /* Label in certificate dialog when site is untrusted. %s is a URL. */
            status_page.set_description (_("This web site’s digital identification is not trusted. You may have connected to an attacker pretending to be %s").printf (address_text));
            break;
        case Ephy.SecurityLevel.NO_SECURITY:
            /* Label in certificate dialog when site uses HTTP. %s is a URL. */
            status_page.set_description (_("This site has no security. An attacker could see any information you send, or control the content that you see"));
            break;
        case Ephy.SecurityLevel.STRONG_SECURITY:
            status_page.set_description (/* Label in certificate dialog on secure sites. */
                                         _("Your connection seems to be secure"));
            break;
        case Ephy.SecurityLevel.TO_BE_DETERMINED:
        case Ephy.SecurityLevel.LOCAL_PAGE:
        default:
            assert_not_reached ();
        }

        status_page.set_icon_name (Ephy.security_level_to_icon_name (security_level));
    }

    private static void certificate_button_clicked_cb (Gtk.Button button, SecurityDialog self) {
        var dialog = new Ephy.CertificateDialog (self._address, self._certificate, self._tls_errors, self._security_level);

        dialog.present ((Gtk.Widget) self.get_root ());
    }

    private void on_ad_combo_row_changed () {
        unowned GLib.Settings web_settings = Ephy.settings_get (Prefs.EPHY_PREFS_WEB_SCHEMA);
        Ephy.Permission permission = Ephy.Permission.UNDECIDED;
        bool global_flag = web_settings.get_boolean (Prefs.EPHY_PREFS_WEB_ENABLE_ADBLOCK);
        bool state = ad_combo_row.get_selected () == 1;

        string? origin = Ephy.uri_to_security_origin (_address);
        if (origin == null)
            return;

        unowned Ephy.PermissionsManager permissions_manager = Ephy.EmbedShell.get_default ().get_permissions_manager ();

        if (global_flag != state)
            permission = state ? Ephy.Permission.DENY : Ephy.Permission.PERMIT;

        permissions_manager.set_permission (Ephy.PermissionType.SHOW_ADS, origin, permission);
    }

    private void handle_permission_combo_row_changed (Adw.ComboRow row, Ephy.PermissionType permission_type) {
        Ephy.Permission permission;

        string? origin = Ephy.uri_to_security_origin (_address);
        if (origin == null)
            return;

        unowned Ephy.PermissionsManager permissions_manager = Ephy.EmbedShell.get_default ().get_permissions_manager ();

        switch (row.get_selected ()) {
        case 0:
            permission = Ephy.Permission.PERMIT;
            break;
        case 2:
            permission = Ephy.Permission.UNDECIDED;
            break;
        case 1:
        default:
            permission = Ephy.Permission.DENY;
            break;
        }

        permissions_manager.set_permission (permission_type, origin, permission);
    }

    private void on_notification_combo_row_changed () {
        handle_permission_combo_row_changed (notification_combo_row, Ephy.PermissionType.SHOW_NOTIFICATIONS);
    }

    private void on_save_password_combo_row_changed () {
        handle_permission_combo_row_changed (save_password_combo_row, Ephy.PermissionType.SAVE_PASSWORD);
    }

    private void on_access_location_combo_row_changed () {
        handle_permission_combo_row_changed (access_location_combo_row, Ephy.PermissionType.ACCESS_LOCATION);
    }

    private void on_access_microphone_combo_row_changed () {
        handle_permission_combo_row_changed (access_microphone_combo_row, Ephy.PermissionType.ACCESS_MICROPHONE);
    }

    private void on_access_webcam_combo_row_changed () {
        handle_permission_combo_row_changed (access_webcam_combo_row, Ephy.PermissionType.ACCESS_WEBCAM);
    }

    private void on_access_display_combo_row_changed () {
        handle_permission_combo_row_changed (access_display_combo_row, Ephy.PermissionType.ACCESS_DISPLAY);
    }

    private void on_autoplay_policy_combo_row_changed () {
        handle_permission_combo_row_changed (autoplay_combo_row, Ephy.PermissionType.AUTOPLAY_POLICY);
    }
}

}
