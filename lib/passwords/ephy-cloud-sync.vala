/*
 *  This file is part of Oculus Web. GPL-3.0-or-later.
 */

namespace Ephy {
    /* "Sync passkeys and passwords with Mauborgne": the host's keyring service owns the setting, the offer and the
     * install, as a Flatpak can do none of those. An older system has no such service, and then nothing is offered. */
    public sealed class CloudSync : GLib.Object {
        private const string NAME = "com.oculusdesktop.KeyringCloudSync";
        private const string PATH = "/com/oculusdesktop/KeyringCloudSync";
        private const string INTERFACE = "com.oculusdesktop.KeyringCloudSync1";
        private const string PROPERTIES = "org.freedesktop.DBus.Properties";
        /* The person installs, approves and subscribes while the call waits */
        private const int TIMEOUT_MS = 10 * 60 * 1000;

        /* The service is there */
        public bool available { get; private set; }
        public bool enabled { get; private set; }

        private GLib.DBusConnection? connection;
        private uint changes;
        private uint watch;
        private bool known;
        private bool offering;

        public async void start () {
            try {
                connection = yield GLib.Bus.get (GLib.BusType.SESSION);
            } catch (GLib.IOError error) {
                C.debug ("No session bus: %s", error.message);
                return;
            }

            changes = connection.signal_subscribe (NAME, PROPERTIES, "PropertiesChanged", PATH, INTERFACE,
                                                   GLib.DBusSignalFlags.NONE, changed_cb);
            watch = GLib.Bus.watch_name_on_connection (connection, NAME, GLib.BusNameWatcherFlags.NONE,
                                                       appeared_cb, null);
            yield refresh ();
        }

        public void stop () {
            if (connection == null)
                return;

            connection.signal_unsubscribe (changes);
            GLib.Bus.unwatch_name (watch);
            connection = null;
        }

        private void appeared_cb (GLib.DBusConnection bus, string name, string owner) {
            refresh.begin ();
        }

        private void changed_cb (GLib.DBusConnection bus, string? sender, string path, string iface, string name,
                                 GLib.Variant parameters) {
            var value = parameters.get_child_value (1).lookup_value ("Enabled", GLib.VariantType.BOOLEAN);
            if (value != null)
                set_state (true, value.get_boolean ());
            else
                refresh.begin ();
        }

        private void set_state (bool is_available, bool is_enabled) {
            known = true;
            /* Both are in place before anyone is told of either */
            freeze_notify ();
            if (enabled != is_enabled)
                enabled = is_enabled;
            if (available != is_available)
                available = is_available;
            thaw_notify ();
        }

        /* Reads the setting again. Asking also starts the service. */
        public async void refresh () {
            if (connection == null)
                return;

            try {
                var reply = yield connection.call (NAME, PATH, PROPERTIES, "Get",
                                                   new GLib.Variant ("(ss)", INTERFACE, "Enabled"),
                                                   new GLib.VariantType ("(v)"), GLib.DBusCallFlags.NONE, -1);
                set_state (true, reply.get_child_value (0).get_variant ().get_boolean ());
            } catch (GLib.Error error) {
                C.debug ("No password sync: %s", error.message);
                set_state (false, false);
            }
        }

        /* Asks the service to offer sync. It decides whether to show anything, and remembers having been skipped or
         * cancelled; here it is only not asked again while it has not answered. */
        public async void offer (string parent_window) {
            if (offering || connection == null)
                return;
            offering = true;

            if (!known)
                yield refresh ();
            if (available && !enabled) {
                try {
                    yield connection.call (NAME, PATH, INTERFACE, "Offer", new GLib.Variant ("(s)", parent_window),
                                           new GLib.VariantType ("(b)"), GLib.DBusCallFlags.NONE, TIMEOUT_MS);
                    yield refresh ();
                } catch (GLib.Error error) {
                    C.debug ("Password sync was not offered: %s", error.message);
                }
            }
            offering = false;
        }

        /* Turning it on installs and sets up Mauborgne, which can take minutes and may be cancelled */
        public async bool request_change (bool on, string parent_window) {
            if (connection == null)
                return false;

            try {
                var reply = yield connection.call (NAME, PATH, INTERFACE, "SetEnabled",
                                                   new GLib.Variant ("(bs)", on, parent_window),
                                                   new GLib.VariantType ("(b)"), GLib.DBusCallFlags.NONE, TIMEOUT_MS);
                yield refresh ();
                return reply.get_child_value (0).get_boolean ();
            } catch (GLib.Error error) {
                C.warning ("Password sync could not be changed: %s", error.message);
                return false;
            }
        }
    }
}
