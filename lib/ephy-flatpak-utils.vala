/*
 *  Copyright © 2017 Igalia S.L.
 *
 *  This file is part of Epiphany. GPL-3.0-or-later.
 */

namespace Ephy {
    [Flags]
    [CCode (has_type_id = false, cprefix = "EPHY_OPEN_URI_FLAGS_")]
    public enum OpenUriFlags {
        [CCode (cname = "EPHY_OPEN_URI_FLAGS_NONE")]
        NONE,
        REQUIRE_USER_INTERACTION
    }

    private void open_uri_via_portal (string uri, bool is_dir, bool require_consent) {
        unowned GLib.Application application = GLib.Application.get_default ();
        unowned Gtk.Window window = ((Gtk.Application) application).get_active_window ();
        var parent = Xdp.parent_new_gtk (window);
        unowned Xdp.Portal portal = get_portal ();
        var flags = require_consent ? Xdp.OpenUriFlags.ASK : Xdp.OpenUriFlags.NONE;

        if (is_dir) {
            portal.open_directory.begin (parent, uri, flags, null, (source, result) => {
                try {
                    ((Xdp.Portal) source).open_directory.end (result);
                } catch (GLib.Error e) {
                    if (!(e is GLib.IOError.CANCELLED))
                        C.warning ("%s", e.message);
                }
            });
        } else {
            portal.open_uri.begin (parent, uri, flags, null, (source, result) => {
                try {
                    ((Xdp.Portal) source).open_uri.end (result);
                } catch (GLib.Error e) {
                    if (!(e is GLib.IOError.CANCELLED))
                        C.warning ("%s", e.message);
                }
            });
        }
    }

    public void open_uri_via_flatpak_portal (string uri, OpenUriFlags flags) {
        open_uri_via_portal (uri, false, (flags & OpenUriFlags.REQUIRE_USER_INTERACTION) != 0);
    }

    public void open_directory_via_flatpak_portal (string uri, OpenUriFlags flags) {
        open_uri_via_portal (uri, true, (flags & OpenUriFlags.REQUIRE_USER_INTERACTION) != 0);
    }

    private size_t portal_available = 0;

    public bool can_install_web_apps () {
        const size_t MISSING = 1;
        const size_t FOUND = 2;

        if (GLib.Once.init_enter (&portal_available)) {
            GLib.Variant? version = null;

            try {
                var proxy = new GLib.DBusProxy.for_bus_sync (GLib.BusType.SESSION, GLib.DBusProxyFlags.NONE, null,
                                                             "org.freedesktop.portal.Desktop",
                                                             "/org/freedesktop/portal/desktop",
                                                             "org.freedesktop.DBus.Properties");
                version = proxy.call_sync ("Get",
                                           new GLib.Variant ("(ss)", "org.freedesktop.portal.DynamicLauncher", "version"),
                                           GLib.DBusCallFlags.NONE, -1);
            } catch (GLib.Error e) {
            }

            if (version != null) {
                GLib.Variant value = version.get_child_value (0).get_child_value (0);
                C.debug ("Found version %d of the dynamic launcher portal", (int) value.get_uint32 ());
                GLib.Once.init_leave (&portal_available, FOUND);
            } else {
                GLib.Once.init_leave (&portal_available, MISSING);
            }
        }

        return portal_available == FOUND;
    }
}
