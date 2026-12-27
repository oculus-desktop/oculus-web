/* SPDX-License-Identifier: GPL-3.0-or-later */

/* The browser's side of passkeys (ADR 0048): pages' requests go to the XDG Credential portal, whose service asks the
 * person and holds the keys. */

namespace Ephy.Passkeys {
    private const string PORTAL = "org.freedesktop.portal.Desktop";
    private const string PATH = "/org/freedesktop/portal/desktop";
    private const string CREDENTIAL = "org.freedesktop.portal.experimental.Credential";
    private const string REQUEST = "org.freedesktop.portal.Request";

    /* Not the Cancellable itself: an async method that takes one and throws nothing returns nothing once it is
     * cancelled, and the page is owed an answer */
    private class Open {
        public GLib.Cancellable stop = new GLib.Cancellable ();
    }

    /* The request each view has open */
    private GLib.HashTable<WebKit.WebView, Open>? pending = null;
    private uint next_token = 0;

    /* 1 passkeys at all, 2 kept on this computer, 4 from a phone. 0 where there is no portal for them. */
    public uint features () {
        try {
            var connection = GLib.Bus.get_sync (GLib.BusType.SESSION);
            var reply = connection.call_sync (PORTAL, PATH, "org.freedesktop.DBus.Properties", "GetAll",
                                              new GLib.Variant ("(s)", CREDENTIAL), new GLib.VariantType ("(a{sv})"),
                                              GLib.DBusCallFlags.NONE, 2000);
            var properties = reply.get_child_value (0);
            if (properties.lookup_value ("version", GLib.VariantType.UINT32) == null)
                return 0;

            uint found = 1;
            var platform = properties.lookup_value ("PasskeyPlatformAuthenticator", GLib.VariantType.BOOLEAN);
            if (platform != null && platform.get_boolean ())
                found |= 2;
            var hybrid = properties.lookup_value ("HybridTransport", GLib.VariantType.BOOLEAN);
            if (hybrid != null && hybrid.get_boolean ())
                found |= 4;
            return found;
        } catch (GLib.Error e) {
            GLib.debug ("No passkeys: %s", e.message);
            return 0;
        }
    }

    /* Frees the view for its next request at once. The page hears of an abort before the request here has wound
     * down, and may ask again straight away. */
    private void give_up (WebKit.WebView view, Open open) {
        if (pending.lookup (view) == open)
            pending.remove (view);
        open.stop.cancel ();
    }

    /* The window, as dialogs of other programs are told which one to attach to */
    public async string window_handle (Gtk.Window window) {
        var surface = window.get_surface () as Gdk.Wayland.Toplevel;
        if (surface == null)
            return "";

        string handle = "";
        SourceFunc resume = window_handle.callback;
        bool asked = surface.export_handle ((toplevel, exported) => {
            handle = "wayland:" + exported;
            GLib.Idle.add ((owned) resume);
        });
        if (!asked)
            return "";
        yield;
        return handle;
    }

    /* The response JSON, or an error named after the DOMException the page gets */
    private async string request (string method, string origin, string json, string parent_window,
                                  Open open, out bool succeeded) {
        unowned GLib.Cancellable cancellable = open.stop;
        succeeded = false;
        try {
            var connection = yield GLib.Bus.get (GLib.BusType.SESSION);
            var token = "oculus_web_%u_%u".printf (++next_token, GLib.Random.next_int ());
            var sender = connection.get_unique_name ().substring (1).replace (".", "_");
            var handle = "%s/request/%s/%s".printf (PATH, sender, token);

            uint response = 2;
            GLib.Variant? results = null;
            bool answered = false;
            SourceFunc resume = request.callback;
            bool waiting = false;
            /* Subscribed before the call, so that a quick answer is not missed */
            uint subscription = connection.signal_subscribe (PORTAL, REQUEST, "Response", handle, null,
                                                             GLib.DBusSignalFlags.NONE,
                                                             (c, s, o, i, n, parameters) => {
                parameters.get ("(u@a{sv})", out response, out results);
                answered = true;
                if (waiting) {
                    waiting = false;
                    GLib.Idle.add (() => {
                        resume ();
                        return false;
                    });
                }
            });

            var options = new GLib.VariantBuilder (GLib.VariantType.VARDICT);
            options.add ("{sv}", "handle_token", new GLib.Variant.string (token));
            options.add ("{sv}", "public_key", new GLib.Variant.string (json));
            var arguments = method == "create"
                            ? new GLib.Variant ("(sss@a{sv})", parent_window, origin, "publicKey", options.end ())
                            : new GLib.Variant ("(ss@a{sv})", parent_window, origin, options.end ());
            ulong cancels = 0;
            try {
                yield connection.call (PORTAL, PATH, CREDENTIAL,
                                       method == "create" ? "CreateCredential" : "GetCredential",
                                       arguments, new GLib.VariantType ("(o)"), GLib.DBusCallFlags.NONE, -1);

                /* A closed request gets no Response */
                cancels = cancellable.cancelled.connect (() => {
                    connection.call.begin (PORTAL, handle, REQUEST, "Close", null, null, GLib.DBusCallFlags.NONE, -1);
                    if (waiting) {
                        waiting = false;
                        GLib.Idle.add (() => {
                            resume ();
                            return false;
                        });
                    }
                });
                if (cancellable.is_cancelled ()) {
                    connection.call.begin (PORTAL, handle, REQUEST, "Close", null, null, GLib.DBusCallFlags.NONE, -1);
                } else if (!answered) {
                    waiting = true;
                    yield;
                }
            } finally {
                if (cancels != 0)
                    cancellable.disconnect (cancels);
                connection.signal_unsubscribe (subscription);
            }

            if (cancellable.is_cancelled ())
                return "NotAllowedError";

            var key = method == "create" ? "registration_response_json" : "authentication_response_json";
            if (response == 0 && results != null) {
                var answer = results.lookup_value (key, GLib.VariantType.STRING);
                if (answer != null) {
                    succeeded = true;
                    return answer.get_string ();
                }
            }

            var error = results != null ? results.lookup_value ("error", GLib.VariantType.STRING) : null;
            if (error != null)
                return error.get_string ();
            return response == 1 ? "NotAllowedError" : "UnknownError";
        } catch (GLib.Error e) {
            GLib.warning ("The passkey request failed: %s", e.message);
            return "UnknownError";
        }
    }

    private bool same_origin (string? uri, string origin) {
        if (uri == null)
            return false;

        try {
            var parsed = GLib.Uri.parse (uri, GLib.UriFlags.NONE);
            var port = parsed.get_port ();
            if ((parsed.get_scheme () == "https" && port == 443) || (parsed.get_scheme () == "http" && port == 80))
                port = -1;
            return origin == "%s://%s%s".printf (parsed.get_scheme (), parsed.get_host () ?? "",
                                                port > 0 ? ":%d".printf (port) : "");
        } catch (GLib.UriError e) {
            return false;
        }
    }

    private void reply (WebKit.UserMessage message, bool succeeded, string answer) {
        message.send_reply (new WebKit.UserMessage ("Passkeys.Response",
                                                    new GLib.Variant ("(bs)", succeeded, answer)));
    }

    private async void answer (WebKit.WebView view, WebKit.UserMessage message, string method, string origin,
                               string json) {
        var open = new Open ();
        pending.insert (view, open);
        /* Leaving the page gives the request up */
        ulong leaves = view.load_changed.connect ((event) => {
            if (event == WebKit.LoadEvent.STARTED)
                give_up (view, open);
        });
        ulong closes = view.unrealize.connect (() => give_up (view, open));

        var parent_window = yield window_handle ((Gtk.Window) view.get_root ());
        bool succeeded;
        var result = yield request (method, origin, json, parent_window, open, out succeeded);

        view.disconnect (leaves);
        view.disconnect (closes);
        if (pending.lookup (view) == open)
            pending.remove (view);
        reply (message, succeeded, result);
    }

    /* Messages from the web process extension */
    public bool handle_message (WebKit.WebView view, WebKit.UserMessage message) {
        if (pending == null)
            pending = new GLib.HashTable<WebKit.WebView, Open> (null, null);

        if (message.get_name () == "Passkeys.Abort") {
            var open = pending.lookup (view);
            if (open != null)
                give_up (view, open);
            return true;
        }

        unowned GLib.Variant? parameters = message.get_parameters ();
        if (parameters == null || parameters.get_type_string () != "(sss)")
            return false;

        unowned string method;
        unowned string origin;
        unowned string json;
        parameters.get ("(&s&s&s)", out method, out origin, out json);

        /* Only the page in front of the person, one request at a time */
        if (!view.get_mapped () || !same_origin (view.get_uri (), origin) || pending.lookup (view) != null) {
            reply (message, false, "NotAllowedError");
            return true;
        }

        answer.begin (view, message, method, origin, json);
        return true;
    }
}
