/* -*- Mode: C; tab-width: 2; indent-tabs-mode: nil; c-basic-offset: 2 -*- */
/*
 *  Copyright © 2012 Igalia S.L.
 *  Copyright © 2021 Collabora Ltd.
 *  Copyright © Corentin Noël <corentin.noel@collabora.com>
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

/* A dialog to show SSL certificate information */
namespace Ephy {

public sealed class CertificateDialog : Adw.Dialog {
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

    construct {
        set_content_height (500);
        set_content_width (450);

        var grid = new Gtk.Grid ();
        grid.set_row_spacing (6);
        grid.set_column_spacing (12);

        var icon = new Gtk.Image ();
        icon.set_pixel_size (48);
        grid.attach (icon, 0, 0, 1, 2);

        var title_label = new Gtk.Label (null);
        title_label.set_use_markup (true);
        title_label.set_wrap (true);
        title_label.set_xalign (0.0f);
        grid.attach_next_to (title_label, icon, Gtk.PositionType.RIGHT, 1, 1);

        var text = new Gtk.Label (null);
        text.set_wrap (true);
        text.set_xalign (0.0f);
        text.set_yalign (0.0f);
        grid.attach_next_to (text, title_label, Gtk.PositionType.BOTTOM, 1, 1);

        var box = new Gtk.Box (Gtk.Orientation.VERTICAL, 12);
        box.set_margin_top (12);
        box.set_margin_bottom (12);
        box.set_margin_start (12);
        box.set_margin_end (12);
        box.append (grid);

        var clamp = new Adw.Clamp ();
        clamp.set_child (box);

        var scrolled_window = new Gtk.ScrolledWindow ();
        scrolled_window.set_policy (Gtk.PolicyType.NEVER, Gtk.PolicyType.AUTOMATIC);
        scrolled_window.set_child (clamp);

        var toolbar_view = new Adw.ToolbarView ();
        toolbar_view.add_top_bar (new Adw.HeaderBar ());
        toolbar_view.set_content (scrolled_window);
        set_child (toolbar_view);

        set_title (Ephy.uri_decode (_address));

        var simple_certificate = new Gcr.SimpleCertificate (_certificate.certificate.data);
        var page = create_page (simple_certificate);
        page.set_vexpand (true);
        box.append (page);

        unowned string? icon_name = Ephy.security_level_to_icon_name (_security_level);
        if (icon_name != null)
            icon.set_from_gicon (new GLib.ThemedIcon.with_default_fallbacks (icon_name));

        title_label.set_markup ("<span weight=\"bold\" size=\"large\">%s</span>".printf (
                                    _tls_errors == 0 ?
                                    _("The identity of this website has been verified.") :
                                    _("The identity of this website has not been verified.")));

        if (_tls_errors != 0) {
            text.set_text (get_error_messages_from_tls_errors (_tls_errors));
        } else {
            switch (_security_level) {
            case Ephy.SecurityLevel.STRONG_SECURITY:
                /* Message on certificate dialog */
                text.set_text (_("No problems have been detected with your connection."));
                break;
            case Ephy.SecurityLevel.TO_BE_DETERMINED:
            case Ephy.SecurityLevel.NO_SECURITY:
            case Ephy.SecurityLevel.UNACCEPTABLE_CERTIFICATE:
            case Ephy.SecurityLevel.LOCAL_PAGE:
            default:
                assert_not_reached ();
            }
        }
    }

    public CertificateDialog (string address,
                              GLib.TlsCertificate certificate,
                              GLib.TlsCertificateFlags tls_errors,
                              Ephy.SecurityLevel security_level) {
        GLib.Object (address: address, certificate: certificate, security_level: security_level, tls_errors: tls_errors);
    }

    private static string bytes_to_display (GLib.Bytes bytes) {
        unowned uint8[] input = bytes.get_data ();
        var result = new StringBuilder.sized (input.length * 2 + 1);
        const string HEXC = "0123456789ABCDEF";

        for (int i = 0; i < input.length; i++) {
            if (i > 0)
                result.append_c (' ');

            result.append_c (HEXC[input[i] >> 4 & 0xf]);
            result.append_c (HEXC[input[i] & 0xf]);
        }

        return result.str;
    }

    private static Gtk.Widget create_section_row (GLib.Object item) {
        unowned Gcr.CertificateField field = (Gcr.CertificateField) item;
        var row = new Adw.ActionRow ();
        row.add_css_class ("property");
        row.set_title (field.get_label ());
        row.set_use_markup (false);
        row.set_subtitle_selectable (true);

        GLib.Type value_type = field.get_value_type ();
        var val = GLib.Value (value_type);
        field.get_value (ref val);

        if (value_type.is_a (typeof (string))) {
            row.set_subtitle (val.get_string ());
        } else if (value_type.is_a (typeof (string[]))) {
            row.set_subtitle (string.joinv ("\n", (string[]) val.get_boxed ()));
        } else if (value_type.is_a (typeof (GLib.Bytes))) {
            row.set_subtitle (bytes_to_display ((GLib.Bytes) val.get_boxed ()));
            row.add_css_class ("monospace");
        }

        return row;
    }

    private static Gtk.Widget create_section (Gcr.CertificateSection section) {
        /* Sadly there is no way to disable markup processing for the title. */
        var group = new Adw.PreferencesGroup ();
        group.set_title (GLib.Markup.escape_text (section.get_label ()));

        var listbox = new Gtk.ListBox ();
        listbox.set_selection_mode (Gtk.SelectionMode.NONE);
        listbox.add_css_class ("boxed-list");
        group.add (listbox);

        listbox.bind_model (section.get_fields (), create_section_row);

        return group;
    }

    private static Gtk.Widget create_page (Gcr.Certificate certificate) {
        var box = new Gtk.Box (Gtk.Orientation.VERTICAL, 12);

        var primary_info = new Gtk.Box (Gtk.Orientation.VERTICAL, 12);
        box.append (primary_info);

        var reveal_button_row = new Adw.ButtonRow ();
        reveal_button_row.set_title (_("Show More"));
        reveal_button_row.set_end_icon_name ("view-more-horizontal-symbolic");
        reveal_button_row.set_use_underline (true);

        var preferences_group = new Adw.PreferencesGroup ();
        preferences_group.add (reveal_button_row);

        box.append (preferences_group);

        var secondary_info = new Gtk.Box (Gtk.Orientation.VERTICAL, 12);
        secondary_info.set_visible (false);
        box.append (secondary_info);

        var size_group = new Gtk.SizeGroup (Gtk.SizeGroupMode.HORIZONTAL);
        size_group.add_widget (primary_info);
        size_group.add_widget (secondary_info);

        foreach (unowned Gcr.CertificateSection section in certificate.get_interface_elements ()) {
            var widget = create_section (section);

            if ((section.get_flags () & Gcr.CertificateSectionFlags.IMPORTANT) != 0)
                primary_info.append (widget);
            else
                secondary_info.append (widget);
        }

        reveal_button_row.activated.connect ((button) => {
            button.get_ancestor (typeof (Adw.PreferencesGroup)).set_visible (false);
            secondary_info.set_visible (true);
        });

        return box;
    }

    private static string get_error_messages_from_tls_errors (GLib.TlsCertificateFlags tls_errors) {
        var errors = new GenericArray<unowned string> ();

        if ((tls_errors & GLib.TlsCertificateFlags.BAD_IDENTITY) != 0)
            errors.add (_("The certificate does not match this website"));

        if ((tls_errors & GLib.TlsCertificateFlags.EXPIRED) != 0)
            errors.add (_("The certificate has expired"));

        if ((tls_errors & GLib.TlsCertificateFlags.UNKNOWN_CA) != 0)
            errors.add (_("The signing certificate authority is not known"));

        if ((tls_errors & GLib.TlsCertificateFlags.GENERIC_ERROR) != 0)
            errors.add (_("The certificate contains errors"));

        if ((tls_errors & GLib.TlsCertificateFlags.REVOKED) != 0)
            errors.add (_("The certificate has been revoked"));

        if ((tls_errors & GLib.TlsCertificateFlags.INSECURE) != 0)
            errors.add (_("The certificate is signed using a weak signature algorithm"));

        if ((tls_errors & GLib.TlsCertificateFlags.NOT_ACTIVATED) != 0)
            errors.add (_("The certificate activation time is still in the future"));

        if (errors.length == 1)
            return errors[0];

        var message = new StringBuilder ();
        for (int i = 0; i < errors.length; i++) {
            message.append_printf ("• %s", errors[i]);
            if (i < errors.length - 1)
                message.append_c ('\n');
        }

        return message.str;
    }
}

}
