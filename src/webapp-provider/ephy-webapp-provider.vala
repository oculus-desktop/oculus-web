/*
 *  Copyright (c) 2021 Matthew Leeds <mwleeds@protonmail.com>
 *
 *  This file is part of Epiphany. GPL-3.0-or-later.
 */

namespace Ephy {
    [DBus (name = "com.oculusdesktop.web.WebAppProvider.Error")]
    public errordomain WebappProviderError {
        FAILED,
        INVALID_ARGS,
        NOT_INSTALLED
    }

    /* The interface used for handling Oculus Web web apps in GNOME Software, or other
     * clients (version 1). */
    [DBus (name = "com.oculusdesktop.web.WebAppProvider")]
    public class WebAppProvider : GLib.Object {
        private unowned WebAppProviderService app;

        internal WebAppProvider (WebAppProviderService app) {
            this.app = app;
        }

        /* The API version number, to be incremented for backwards compatible
         * changes so clients can determine which features are available. For
         * backwards incompatible changes, the interface name will change. */
        public uint version {
            get { return 1; }
        }

        /* The set of installed Oculus Web web applications, as .desktop file names with
         * the suffix. The caller can use them with g_desktop_app_info_new() if outside
         * the sandbox. */
        public void get_installed_apps (out string[] webapps) throws GLib.DBusError, GLib.IOError {
            C.debug ("%s", GLib.Log.METHOD);

            app.hold ();
            webapps = Ephy.web_application_get_desktop_id_list ();
            app.release ();
        }

        /* Installs a web app and returns the id (with ".desktop" suffix) of its desktop
         * file. This is expected to be used by trusted system components such as GNOME
         * Software, which can acquire an @install_token using the portal method
         * org.freedesktop.portal.DynamicLauncher.RequestInstallToken(). This allows Oculus
         * Web to install the web app without user interaction and despite being sandboxed,
         * as the user already clicked "Install" in Software.
         *
         * The icon given to RequestInstallToken() is used, and the name given to that
         * method should match the @name given here. */
        public void install (string url, string name, string install_token, out string desktop_file_id)
                             throws WebappProviderError, GLib.DBusError, GLib.IOError {
            C.debug ("%s", GLib.Log.METHOD);
            desktop_file_id = "";

            app.hold ();
            try {
                /* We need an install token acquired by a trusted system component such as
                 * gnome-software because otherwise the Flatpak/Snap sandbox prevents us from
                 * installing the app without using a portal (which would not be appropriate
                 * since we are not the focused application). We use the same code path
                 * when not running under a sandbox too. */
                if (install_token == "")
                    throw new WebappProviderError.INVALID_ARGS (_("The install_token is required for the Install() method"));

                try {
                    GLib.Uri.is_valid (url, GLib.UriFlags.PARSE_RELAXED);
                } catch (GLib.UriError error) {
                    throw new WebappProviderError.INVALID_ARGS (_("The url passed was not valid: ‘%s’").printf (url));
                }

                if (name == "")
                    throw new WebappProviderError.INVALID_ARGS (_("The name passed was not valid"));

                string id = Ephy.web_application_get_app_id_from_name (name);

                try {
                    Ephy.web_application_create (id, url, install_token, Ephy.WebApplicationOptions.NONE);
                } catch (GLib.Error error) {
                    throw new WebappProviderError.FAILED (_("Installing the web application ‘%s’ (%s) failed: %s")
                                                          .printf (name, url, error.message));
                }

                desktop_file_id = GLib.Path.get_basename (Ephy.web_application_get_desktop_path (id));
            } finally {
                app.release ();
            }
        }

        /* Uninstalls a web app. @desktop_file_id is just a filename, not a full path, the
         * same one returned by GetInstalledApps(). */
        public void uninstall (string desktop_file_id) throws WebappProviderError, GLib.DBusError, GLib.IOError {
            C.debug ("%s", GLib.Log.METHOD);

            app.hold ();
            try {
                if (!desktop_file_id.has_suffix (".desktop") ||
                    !desktop_file_id.has_prefix (Config.EPHY_WEB_APP_GAPPLICATION_ID_PREFIX)) {
                    throw new WebappProviderError.INVALID_ARGS (_("The desktop file ID passed ‘%s’ was not valid")
                                                                .printf (desktop_file_id));
                }

                Ephy.WebAppFound app_found = Ephy.WebAppFound.FOUND;
                if (!Ephy.web_application_delete_by_desktop_file_id (desktop_file_id, &app_found)) {
                    if (app_found == Ephy.WebAppFound.NOT_FOUND) {
                        throw new WebappProviderError.NOT_INSTALLED (_("The web application ‘%s’ does not exist")
                                                                     .printf (desktop_file_id));
                    }
                    throw new WebappProviderError.FAILED (_("The web application ‘%s’ could not be deleted")
                                                          .printf (desktop_file_id));
                }
            } finally {
                app.release ();
            }
        }
    }

    public sealed class WebAppProviderService : GLib.Application {
        private const uint INACTIVITY_TIMEOUT = 60 * 1000; /* One minute, in milliseconds */

        private uint registration_id;

        public WebAppProviderService () {
            /* Note the application ID is constant for release/devel/canary builds
             * because we want to always use the same well-known D-Bus name. */
            GLib.Object (application_id: "com.oculusdesktop.web.WebAppProvider");
        }

        construct {
            flags = GLib.ApplicationFlags.IS_SERVICE;
            set_inactivity_timeout (INACTIVITY_TIMEOUT);
        }

        public override bool dbus_register (GLib.DBusConnection connection, string object_path) throws GLib.Error {
            C.debug ("registering at object path %s", object_path);

            if (!base.dbus_register (connection, object_path))
                return false;

            registration_id = connection.register_object (object_path, new WebAppProvider (this));

            return true;
        }

        public override void dbus_unregister (GLib.DBusConnection connection, string object_path) {
            C.debug ("unregistering at object path %s", object_path);

            if (registration_id != 0) {
                connection.unregister_object (registration_id);
                registration_id = 0;
            }

            base.dbus_unregister (connection, object_path);
        }
    }
}
