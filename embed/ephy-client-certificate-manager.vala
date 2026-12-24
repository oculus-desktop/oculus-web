/*
 *  Copyright © 2024 Jan-Michael Brummer <jan-michael.brummer1@volkswagen.de>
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

private class ClientCertificate {
    public string label;
    public Gck.Slot slot;
}

/* The state of one request. Pending operations and dialogs hold references on it, so it outlives its manager; once
 * the manager is freed, the cancellable is cancelled and they do nothing. */
private class CertificateRequest : GLib.Object {
    private WebKit.WebView? web_view;
    private WebKit.AuthenticationRequest? request;
    private Gck.Session? session;
    private GLib.List<ClientCertificate> certificates;
    private GLib.Cancellable cancellable = new GLib.Cancellable ();
    private GLib.List<Gck.Object> objects;
    private string? password;
    private string? current_label;
    private WebKit.CredentialPersistence persistence;

    public CertificateRequest (WebKit.WebView web_view, WebKit.AuthenticationRequest request) {
        this.web_view = web_view;
        this.request = request;
    }

    public void start () {
        Gck.modules_initialize_registered_async.begin (cancellable, (obj, res) => {
            try {
                var modules = Gck.modules_initialize_registered_async.end (res);
                if (!cancellable.is_cancelled ())
                    modules_initialized (modules);
            } catch (GLib.Error e) {
                if (e is GLib.IOError.CANCELLED)
                    return;
                C.warning ("Could not initialize registered PKCS #11 modules: %s", e.message);
                cancel_authentication ();
            }
        });
    }

    public void shutdown () {
        cancellable.cancel ();
        password = null;
        current_label = null;
        web_view = null;
        request = null;
        session = null;
        certificates = null;
        objects = null;
    }

    public void request_pin (WebKit.WebView view, WebKit.AuthenticationRequest pin_request) {
        if (GLib.strcmp (web_view.get_uri (), view.get_uri ()) == 0 && password != null)
            pin_request.authenticate (new WebKit.Credential.for_certificate_pin (password, persistence));
        else
            cancel_authentication ();
    }

    private void cancel_authentication () {
        if (request == null)
            return;

        request.authenticate (new WebKit.Credential (" ", "", WebKit.CredentialPersistence.NONE));
    }

    private static bool is_this_a_slot_nobody_loves (Gck.Slot slot) {
        var slot_info = slot.get_info ();

        /* The p11-kit CA trusts do use their filesystem paths for description. */
        if (slot_info.slot_description.has_prefix ("/"))
            return true;

        return slot_info.slot_description == "SSH Keys" ||
               slot_info.slot_description == "Secret Store" ||
               slot_info.slot_description == "User Key Storage";
    }

    private void logout () {
        session.logout_async.begin (cancellable, (obj, res) => {
            try {
                ((Gck.Session) obj).logout_async.end (res);
            } catch (GLib.Error e) {
                if (!(e is GLib.IOError.CANCELLED))
                    C.warning ("Error during client certificate session logout: %s", e.message);
            }
        });
    }

    private void process_next_object () {
        if (objects == null) {
            cancel_authentication ();
            logout ();
            return;
        }

        Gck.Object object = objects.data;
        objects.remove_link (objects);

        ulong[] attr_types = { EmbedC.CKA_ID, EmbedC.CKA_LABEL, EmbedC.CKA_ISSUER, EmbedC.CKA_VALUE, EmbedC.CKA_CLASS };

        object.get_async.begin (attr_types, cancellable, (obj, res) => {
            try {
                var attrs = object.get_async.end (res);
                if (!cancellable.is_cancelled ())
                    object_details (attrs);
            } catch (GLib.Error e) {
                if (cancellable.is_cancelled ())
                    return;
                if (!(e is GLib.IOError.CANCELLED))
                    C.warning ("Error getting PKCS #11 object attributes: %s", e.message);
                process_next_object ();
            }
        });
    }

    private void object_details (Gck.Attributes attrs) {
        ulong cka_class;

        if (!attrs.find_ulong (EmbedC.CKA_CLASS, out cka_class)) {
            C.warning ("Skipping a PKCS #11 object without CKA_CLASS");
            process_next_object ();
            return;
        }

        if (cka_class != EmbedC.CKO_CERTIFICATE) {
            process_next_object ();
            return;
        }

        unowned Gck.Attribute? attr = attrs.find (EmbedC.CKA_VALUE);
        unowned Gck.Attribute? attr_id = attrs.find (EmbedC.CKA_ID);
        unowned Gck.Attribute? attr_label = attrs.find (EmbedC.CKA_LABEL);

        if (attr == null || attr.get_data ().length == 0) {
            process_next_object ();
            return;
        }

        var builder = new Gck.Builder (Gck.BuilderFlags.NONE);

        if (attr_id != null && attr_id.get_data ().length > 0) {
            builder.add_data (EmbedC.CKA_ID, attr_id.get_data ());
        } else if (attr_label != null && attr_label.get_data ().length > 0) {
            unowned uint8[] data = attr_label.get_data ();
            var label = EmbedC.strndup (data, data.length);

            builder.add_string (EmbedC.CKA_LABEL, label);
        } else {
            process_next_object ();
            return;
        }

        var uri_data = new Gck.UriData ();
        uri_data.attributes = builder.end ();
        uri_data.token_info = session.get_slot ().get_token_info ();
        var uri = uri_data.build (EmbedC.GCK_URI_FOR_OBJECT_ON_TOKEN);

        GLib.TlsCertificate tls_cert;
        try {
            tls_cert = new GLib.TlsCertificate.from_pkcs11_uris (uri + ";type=cert", uri + ";type=private");
        } catch (GLib.Error e) {
            /* Do not log an error here as 'cert' and 'priv' does not need to
             * match. That's just guessing here.
             */
            process_next_object ();
            return;
        }

        request.authenticate (new WebKit.Credential.for_certificate (tls_cert, persistence));
        logout ();
    }

    private void logged_in () {
        var enumerator = session.enumerate_objects (new Gck.Attributes.empty ());

        enumerator.next_async.begin (-1, cancellable, (obj, res) => {
            try {
                var found = enumerator.next_async.end (res);
                if (cancellable.is_cancelled ())
                    return;
                objects = (owned) found;
            } catch (GLib.Error e) {
                if (cancellable.is_cancelled ())
                    return;
                if (!(e is GLib.IOError.CANCELLED))
                    C.warning ("Error getting client certificate object: %s", e.message);
                cancel_authentication ();
                return;
            }

            process_next_object ();
        });
    }

    private void pin_response (Gtk.Editable entry, int response) {
        if (cancellable.is_cancelled ())
            return;

        if (response != Response.ACCEPT) {
            cancel_authentication ();
            return;
        }

        assert (password == null);
        password = entry.get_text ();
        session.login_async.begin (EmbedC.CKU_USER, password.data, cancellable, (obj, res) => {
            try {
                ((Gck.Session) obj).login_async.end (res);
                if (!cancellable.is_cancelled ())
                    logged_in ();
            } catch (GLib.Error e) {
                if (cancellable.is_cancelled ())
                    return;
                if (!(e is GLib.IOError.CANCELLED))
                    C.warning ("Error during client certificate session login: %s", e.message);
                cancel_authentication ();
            }
        });
    }

    private void session_opened (Gck.Slot slot) {
        var info = slot.get_token_info ();
        var body = _("Please enter PIN for %s, to authenticate at %s:%d.").printf (info.label,
                                                                                  request.get_host (),
                                                                                  (int) request.get_port ());

        var dialog = Ephy.message_dialog_new ((Gtk.Widget?) web_view.get_root (), _("PIN required"), body,
                                              "dialog-password");

        Ephy.message_dialog_add_button (dialog, _("_Cancel"), Response.CANCEL);
        Ephy.message_dialog_add_button (dialog, _("_Login"), Response.ACCEPT, "suggested-action");

        var entry = new Adw.PasswordEntryRow ();
        entry.add_css_class ("card");
        ((Gtk.Text) entry.get_delegate ()).set_activates_default (true);

        entry.set_title (_("PIN"));
        dialog.custom_bin.append (entry);

        dialog.response.connect ((d, response) => { pin_response (entry, response); });

        Ephy.message_dialog_present (dialog, Response.ACCEPT, true, entry);
    }

    private void selection_response (int response) {
        unowned Gck.Slot? slot = null;

        if (cancellable.is_cancelled ())
            return;

        if (response != Response.ACCEPT) {
            cancel_authentication ();
            return;
        }

        foreach (unowned ClientCertificate cert in certificates) {
            if (GLib.strcmp (cert.label, current_label) == 0) {
                slot = cert.slot;
                break;
            }
        }

        if (slot == null) {
            C.warning ("Unknown certificate label selected, abort!");
            return;
        }

        Gck.Slot chosen = slot;
        chosen.open_session_async.begin (Gck.SessionOptions.READ_ONLY, null, cancellable, (obj, res) => {
            try {
                var opened = chosen.open_session_async.end (res);
                if (cancellable.is_cancelled ())
                    return;
                session = opened;
                session_opened (chosen);
            } catch (GLib.Error e) {
                if (cancellable.is_cancelled ())
                    return;
                if (!(e is GLib.IOError.CANCELLED))
                    C.warning ("Could not open client certificate session: %s", e.message);
                cancel_authentication ();
            }
        });
    }

    private void radio_button_toggled (Gtk.CheckButton button) {
        if (button.get_active ()) {
            unowned Adw.ActionRow row = (Adw.ActionRow) button.get_ancestor (typeof (Adw.ActionRow));

            current_label = row.get_title ();
        }
    }

    private void remember_decision_selected (GLib.Object row, GLib.ParamSpec pspec) {
        switch (((Adw.ComboRow) row).get_selected ()) {
        case 1:
            persistence = WebKit.CredentialPersistence.FOR_SESSION;
            break;
        case 2:
            persistence = WebKit.CredentialPersistence.PERMANENT;
            break;
        default:
            persistence = WebKit.CredentialPersistence.NONE;
            break;
        }
    }

    private void selection_dialog () {
        unowned string? realm = request.get_realm ();
        string body;

        /* In case there are no certificates, retrigger authentication */
        if (certificates.length () == 0) {
            cancel_authentication ();
            return;
        }

        if (realm != null && realm.length > 0) {
            body = _("The website %s:%d requests that you provide a certificate for authentication for %s.").printf (
                request.get_host (), (int) request.get_port (), realm);
        } else {
            body = _("The website %s:%d requests that you provide a certificate for authentication.").printf (
                request.get_host (), (int) request.get_port ());
        }

        var dialog = Ephy.message_dialog_new ((Gtk.Widget?) web_view.get_root (), _("Select certificate"), body,
                                              "application-certificate");

        Ephy.message_dialog_add_button (dialog, _("_Cancel"), Response.CANCEL);
        Ephy.message_dialog_add_button (dialog, _("_Select"), Response.ACCEPT, "suggested-action");

        var listbox = new Gtk.ListBox ();
        listbox.set_selection_mode (Gtk.SelectionMode.NONE);
        listbox.add_css_class ("content");

        unowned Gtk.CheckButton? check_button_group = null;
        foreach (unowned ClientCertificate certificate in certificates) {
            var row = new Adw.ActionRow ();
            row.set_title (certificate.label);

            var check_button = new Gtk.CheckButton ();
            check_button.set_valign (Gtk.Align.CENTER);
            check_button.toggled.connect ((button) => { radio_button_toggled (button); });
            row.add_prefix (check_button);
            row.set_activatable_widget (check_button);
            check_button.set_group (check_button_group);

            listbox.append (row);

            if (check_button_group == null) {
                check_button_group = check_button;
                check_button.set_active (true);
            }
        }

        var box = new Gtk.Box (Gtk.Orientation.VERTICAL, 12);
        box.append (listbox);

        var option_listbox = new Gtk.ListBox ();
        option_listbox.set_selection_mode (Gtk.SelectionMode.NONE);
        option_listbox.add_css_class ("content");
        var remember_decision_combo_row = new Adw.ComboRow ();
        remember_decision_combo_row.set_title (_("Remember Decision"));

        var list = new Gtk.StringList (null);
        list.append (_("Never"));
        list.append (_("For Session"));
        list.append (_("Permanently"));

        remember_decision_combo_row.set_model (list);
        remember_decision_combo_row.notify["selected"].connect (remember_decision_selected);
        remember_decision_combo_row.set_selected (1);
        option_listbox.append (remember_decision_combo_row);
        box.append (option_listbox);

        dialog.custom_bin.append (box);

        dialog.response.connect ((d, response) => { selection_response (response); });

        Ephy.message_dialog_present (dialog, Response.ACCEPT, true);
    }

    private void modules_initialized (GLib.List<Gck.Module> modules) {
        var slots = Gck.modules_get_slots (modules, true);

        foreach (unowned Gck.Slot slot in slots) {
            string label;

            if (is_this_a_slot_nobody_loves (slot))
                continue;

            var info = slot.get_token_info ();
            if (info == null) {
                /* This happens when the slot has no token inserted. */
                continue;
            }

            if ((info.flags & EmbedC.CKF_TOKEN_INITIALIZED) == 0)
                continue;

            if (info.label != null && info.label != "") {
                label = info.label;
            } else if (info.model != null && info.model != "") {
                GLib.info ("The client token doesn't have a valid label, falling back to model.");
                label = info.model;
            } else {
                GLib.info ("The client token has neither valid label nor model, using Unknown.");
                label = "(Unknown)";
            }

            var certificate = new ClientCertificate ();
            certificate.label = label;
            certificate.slot = slot;
            certificates.append ((owned) certificate);
        }

        /* Time to create user dialog */
        selection_dialog ();
    }
}

[Compact (opaque = true)]
public class ClientCertificateManager {
    private CertificateRequest pending;

    private ClientCertificateManager (WebKit.WebView web_view, WebKit.AuthenticationRequest request) {
        pending = new CertificateRequest (web_view, request);
    }

    ~ClientCertificateManager () {
        pending.shutdown ();
    }

    public static ClientCertificateManager request_certificate (WebKit.WebView web_view,
                                                                WebKit.AuthenticationRequest request) {
        var self = new ClientCertificateManager (web_view, request);
        self.pending.start ();

        return self;
    }

    public void request_certificate_pin (WebKit.WebView web_view, WebKit.AuthenticationRequest request) {
        pending.request_pin (web_view, request);
    }
}

}
