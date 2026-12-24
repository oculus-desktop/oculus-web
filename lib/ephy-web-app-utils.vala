/*
 *  Copyright © 2011 Igalia S.L.
 *  Copyright © 2022 Matthew Leeds
 *
 *  This file is part of Epiphany. GPL-3.0-or-later.
 */

/* Web apps are installed in the default data dir of the user. Every
 * app has its own profile directory. To create a web app, an ID needs
 * to be generated using the checksum of the given name.
 * The ID is used to uniquely identify the app.
 *
 *  - Name: the user-visible pretty app name
 *  - Normalized name: lowercase name
 *  - ID: SHA-1 of name
 *  - Epiphany App ID: com.oculusdesktop.web or com.oculusdesktop.web.Devel or com.oculusdesktop.web.Canary
 *  - GApplication ID: <epiphany-app-id>.WebApp_<id>
 *  - Profile directory: <user-data-dir>/<gapplication-id>
 *  - Desktop file: <user-data-dir>/xdg-desktop-portal/applications/<gapplication-id>.desktop
 *  - Icon: <user-data-dir>/xdg-desktop-portal/icon/<gapplication-id>.png
 *  - Sym link: <user-data-dir>/applications/<gapplication-id>.desktop
 *
 * Note that our ID and GApplication ID are different. Yes, this is confusing.
 *
 * System web applications have a profile dir without a desktop file.
 */

namespace Ephy {
    private const int WEBAPP_ERROR_FAILED = 1001;
    private const int WEBAPP_ERROR_EXISTS = 1002;

    private GLib.Quark webapp_quark () {
        return GLib.Quark.from_string ("webapp-error-quark");
    }

    [Compact]
    public class WebApplication {
        public string? id;
        public string? name;
        public string? icon_path;
        public string? tmp_icon_path;
        public string? url;
        public string? desktop_file; /* only used for legacy apps */
        public string? desktop_path;
        public uint64 install_date_uint64;
    }

    /*
     * NONE: A default web application installed in the user's home directory.
     * MOBILE_CAPABLE: Set when the meta tag "apple-mobile-web-app-capable" is set. Causes back/forward
     *   navigation buttons to be hidden.
     * SYSTEM: Set when the web application was installed under /usr via deb/rpm rather than in the user's
     *   home directory.
     */
    [CCode (has_type_id = false, cprefix = "EPHY_WEB_APPLICATION_")]
    public enum WebApplicationOptions {
        NONE,
        MOBILE_CAPABLE,
        SYSTEM
    }

    [CCode (has_type_id = false, cprefix = "EPHY_WEB_APP_")]
    public enum WebAppFound {
        FOUND,
        NOT_FOUND
    }

    [CCode (has_type_id = false, cprefix = "EPHY_WEB_APP_")]
    public enum WebAppNeedTmpIcon {
        NEED_TMP_ICON,
        NO_TMP_ICON /* avoid sync I/O, don't initialize app->tmp_icon_path */
    }

    public string web_application_get_app_id_from_name (string name) {
        return GLib.Checksum.compute_for_string (GLib.ChecksumType.SHA1, name);
    }

    private unowned string? get_app_id_from_gapplication_id (string name) {
        if (!name.has_prefix (Config.EPHY_WEB_APP_GAPPLICATION_ID_PREFIX)) {
            C.warning ("GApplication ID %s does not begin with required prefix %s",
                       name, Config.EPHY_WEB_APP_GAPPLICATION_ID_PREFIX);
            return null;
        }

        return name.offset (Config.EPHY_WEB_APP_GAPPLICATION_ID_PREFIX.length);
    }

    private string get_gapplication_id_from_id (string id) {
        string gapplication_id = Config.EPHY_WEB_APP_GAPPLICATION_ID_PREFIX + id;
        if (!GLib.Application.id_is_valid (gapplication_id))
            C.error ("Failed to get GApplication ID from app ID %s", id);

        return gapplication_id;
    }

    private string escape_exec_string (string str) {
        return str.replace ("%", "%%");
    }

    private string unescape_exec_string (string str) {
        return str.replace ("%%", "%");
    }

    private string get_app_desktop_filename (string id) {
        /* Warning: the GApplication ID must exactly match the desktop file's
         * basename. Don't overthink this or stuff will break, e.g. GNotification.
         */
        return get_gapplication_id_from_id (id) + ".desktop";
    }

    /* The result points into @profile_dir */
    public unowned string? web_application_get_gapplication_id_from_profile_directory (string profile_dir) {
        /* Just get the basename */
        int slash = profile_dir.last_index_of_char ('/');
        if (slash < 0) {
            C.warning ("Profile directory %s is not a valid path", profile_dir);
            return null;
        }

        unowned string name = profile_dir.offset (slash + 1);

        /* Legacy web app support */
        if (name.has_prefix ("app-"))
            name = name.offset (4);

        if (!name.has_prefix (Config.EPHY_WEB_APP_GAPPLICATION_ID_PREFIX)) {
            C.warning ("Profile directory %s does not begin with required web app prefix %s",
                       profile_dir, Config.EPHY_WEB_APP_GAPPLICATION_ID_PREFIX);
            return null;
        }

        return name;
    }

    private unowned string? get_app_id_from_profile_directory (string profile_dir) {
        unowned string? gapplication_id = web_application_get_gapplication_id_from_profile_directory (profile_dir);
        return gapplication_id != null ? get_app_id_from_gapplication_id (gapplication_id) : null;
    }

    private string web_application_get_directory_under (string id, string path) {
        return GLib.Path.build_filename (path, get_gapplication_id_from_id (id));
    }

    /* Where the profile for @id is meant to be stored. */
    public string web_application_get_profile_directory (string id) {
        return web_application_get_directory_under (id, GLib.Environment.get_user_data_dir ());
    }

    private bool delete_app_dir (string dir) {
        try {
            file_delete_dir_recursively (dir);
        } catch (GLib.Error e) {
            C.warning ("Failed to recursively delete %s: %s", dir, e.message);
            return false;
        }
        return true;
    }

    /* Deletes all the data associated with a web application. @out_app_found is set to NOT_FOUND if that
     * failed because the app is not installed. */
    public bool web_application_delete (string id, WebAppFound* out_app_found) {
        unowned Xdp.Portal portal = get_portal ();

        if (out_app_found != null)
            *out_app_found = WebAppFound.FOUND;

        string profile_dir = web_application_get_profile_directory (id);

        /* If there's no profile dir for this app, it means it does not
         * exist. */
        if (!GLib.FileUtils.test (profile_dir, GLib.FileTest.IS_DIR)) {
            C.warning ("No application with id '%s' is installed.", id);
            if (out_app_found != null)
                *out_app_found = WebAppFound.NOT_FOUND;
            return false;
        }

        if (!delete_app_dir (profile_dir))
            return false;
        C.debug ("[ ephy-web-app-utils.vala ] Deleted application profile.");

        string cache_dir = web_application_get_directory_under (id, GLib.Environment.get_user_cache_dir ());
        if (GLib.FileUtils.test (cache_dir, GLib.FileTest.IS_DIR)) {
            if (!delete_app_dir (cache_dir))
                return false;
            C.debug ("[ ephy-web-app-utils.vala ] Deleted application cache directory.");
        }

        string config_dir = web_application_get_directory_under (id, GLib.Environment.get_user_config_dir ());
        if (GLib.FileUtils.test (config_dir, GLib.FileTest.IS_DIR)) {
            if (!delete_app_dir (config_dir))
                return false;
            C.debug ("[ ephy-web-app-utils.vala ] Deleted application config directory.");
        }

        string desktop_file = get_app_desktop_filename (id);

        try {
            portal.dynamic_launcher_uninstall (desktop_file);
        } catch (GLib.Error e) {
            C.warning ("Failed to uninstall desktop file using portal: %s", e.message);
            return false;
        }

        C.debug ("[ ephy-web-app-utils.vala ] Deleted application launcher %s.", desktop_file);

        return true;
    }

    /* The same, from the .desktop file name (with the extension). */
    public bool web_application_delete_by_desktop_file_id (string desktop_file_id, WebAppFound* out_app_found) {
        string gapp_id = desktop_file_id;
        if (desktop_file_id.has_suffix (".desktop"))
            gapp_id = desktop_file_id.substring (0, desktop_file_id.length - ".desktop".length);

        unowned string? id = get_app_id_from_gapplication_id (gapp_id);
        assert (id != null);

        return web_application_delete (id, out_app_found);
    }

    private string build_exec_string (string profile_dir, string address) {
        string raw = "oculus-web --application-mode --profile=%s %s".printf (GLib.Shell.quote (profile_dir),
                                                                             GLib.Shell.quote (address));

        return escape_exec_string (raw);
    }

    private bool create_desktop_file (string id, string address, string profile_dir, string install_token) throws GLib.Error {
        unowned Xdp.Portal portal = get_portal ();
        string filename = get_app_desktop_filename (id);

        var file = new GLib.KeyFile ();
        file.set_value ("Desktop Entry", "Exec", build_exec_string (profile_dir, address));
        file.set_value ("Desktop Entry", "StartupNotify", "true");
        file.set_value ("Desktop Entry", "Terminal", "false");
        file.set_value ("Desktop Entry", "Type", "Application");
        file.set_value ("Desktop Entry", "StartupWMClass", Config.EPHY_WEB_APP_GAPPLICATION_ID_PREFIX + id);
        file.set_value ("Desktop Entry", "X-Purism-FormFactor", "Workstation;Mobile;");

        try {
            portal.dynamic_launcher_install (install_token, filename, file.to_data ());
        } catch (GLib.Error e) {
            try {
                file_delete_dir_recursively (profile_dir);
            } catch (GLib.Error e2) {
            }
            e.message = _("Failed to install desktop file %s: ").printf (filename) + e.message;
            throw e;
        }

        C.debug ("[ ephy-web-app-utils.vala ] Created application launcher %s.", filename);

        return true;
    }

    /* Creates a new web application for @address. */
    public bool web_application_create (string id, string address, string install_token,
                                        WebApplicationOptions options) throws GLib.Error {
        /* If there's already a WebApp profile for the contents of this
         * view, do nothing. */
        string profile_dir = web_application_get_profile_directory (id);
        if (GLib.FileUtils.test (profile_dir, GLib.FileTest.IS_DIR)) {
            throw new GLib.Error (webapp_quark (), WEBAPP_ERROR_EXISTS,
                                  _("Profile directory %s already exists"), profile_dir);
        }

        /* Create the profile directory, populate it. */
        if (GLib.DirUtils.create_with_parents (profile_dir, 488) == -1) {
            throw new GLib.Error (webapp_quark (), WEBAPP_ERROR_FAILED,
                                  _("Failed to create directory %s"), profile_dir);
        }

        /* Skip migration for new web apps. */
        profile_utils_set_migration_version_for_profile_dir (Defines.EPHY_PROFILE_MIGRATION_VERSION, profile_dir);

        /* Create an .app file. */
        string app_file = GLib.Path.build_filename (profile_dir, ".app");
        int fd = C.open (app_file, C.O_WRONLY | C.O_CREAT | C.O_TRUNC, 0644);
        if (fd < 0) {
            throw new GLib.Error (webapp_quark (), WEBAPP_ERROR_FAILED,
                                  _("Failed to create .app file: %s"), GLib.strerror (GLib.errno));
        }
        GLib.FileUtils.close (fd);

        /* Create the desktop file. */
        create_desktop_file (id, address, profile_dir, install_token);

        web_application_initialize_settings (profile_dir, options);

        return true;
    }

    public string? web_application_ensure_for_app_info (GLib.AppInfo app_info) {
        string id = web_application_get_app_id_from_name (app_info.get_name ());
        string profile_dir = web_application_get_profile_directory (id);

        /* Create the profile directory, populate it. */
        if (GLib.DirUtils.create (profile_dir, 488) == -1) {
            if (GLib.errno == C.EEXIST)
                return profile_dir;

            C.debug ("Failed to create directory '%s' for app id '%s': %s",
                     profile_dir, id, GLib.strerror (GLib.errno));
            return null;
        }

        /* Skip migration for new web apps. */
        profile_utils_set_migration_version_for_profile_dir (Defines.EPHY_PROFILE_MIGRATION_VERSION, profile_dir);

        /* Create an .app file. */
        string app_file = GLib.Path.build_filename (profile_dir, ".app");
        int fd = C.open (app_file, C.O_WRONLY | C.O_CREAT | C.O_TRUNC, 0644);
        if (fd < 0) {
            C.warning ("Failed to create .app file in '%s': %s", profile_dir, GLib.strerror (GLib.errno));
            return null;
        }
        GLib.FileUtils.close (fd);

        /* Create the desktop file. */
        if (app_info is GLib.DesktopAppInfo) {
            var source = GLib.File.new_for_path (((GLib.DesktopAppInfo) app_info).get_filename ());
            var dest = GLib.File.new_for_path (GLib.Path.build_filename (profile_dir, get_app_desktop_filename (id)));

            try {
                source.copy (dest, GLib.FileCopyFlags.NONE);
            } catch (GLib.Error e) {
                C.warning ("Couldn't copy desktop file: %s", e.message);
            }

            web_application_initialize_settings (profile_dir, WebApplicationOptions.SYSTEM);
        }

        return profile_dir;
    }

    public GLib.KeyFile? web_application_get_desktop_keyfile (string id) throws GLib.Error {
        unowned Xdp.Portal portal = get_portal ();

        string? contents = portal.dynamic_launcher_get_desktop_entry (get_app_desktop_filename (id));
        if (contents == null)
            return null;

        var key_file = new GLib.KeyFile ();
        key_file.load_from_data (contents, (size_t) (-1), GLib.KeyFileFlags.NONE);

        return key_file;
    }

    public void web_application_setup_from_profile_directory (string profile_directory) {
        unowned string? gapplication_id = web_application_get_gapplication_id_from_profile_directory (profile_directory);
        if (gapplication_id == null)
            C.error ("Failed to get GApplication ID from profile directory %s", profile_directory);

        /* FIXME: is this actually necessary? Probably not? */
        GLib.Environment.set_prgname (gapplication_id);

        unowned string? id = get_app_id_from_gapplication_id (gapplication_id);
        if (id == null)
            C.error ("Failed to get app ID from GApplication ID %s", gapplication_id);

        /* Get display name from desktop file */
        GLib.KeyFile? desktop_keyfile = null;
        string? message = null;
        try {
            desktop_keyfile = web_application_get_desktop_keyfile (id);
        } catch (GLib.Error e) {
            message = e.message;
        }

        if (desktop_keyfile == null) {
            C.warning ("Required desktop file '%s' not available: %s", gapplication_id, message);
        } else {
            string? name = null;
            try {
                name = desktop_keyfile.get_string ("Desktop Entry", "Name");
            } catch (GLib.KeyFileError e) {
            }
            if (name == null)
                C.warning ("Missing name in desktop file '%s'", gapplication_id);
            else
                GLib.Environment.set_application_name (name);
        }
    }

    public void web_application_setup_from_desktop_file (GLib.DesktopAppInfo desktop_info) {
        unowned GLib.AppInfo app_info = desktop_info;
        GLib.Environment.set_prgname (app_info.get_name ());
        GLib.Environment.set_application_name (app_info.get_display_name ());
    }

    public void web_application_launch (string id) {
        string desktop_basename = get_app_desktop_filename (id);
        try {
            C.dynamic_launcher_launch (get_portal (), desktop_basename, null);
        } catch (GLib.Error e) {
            C.warning ("Failed to launch app '%s': %s", desktop_basename, e.message);
        }
    }

    private string? web_application_get_tmp_icon_path (string desktop_path) throws GLib.Error {
        unowned Xdp.Portal portal = get_portal ();

        /* This function is only useful inside the sandbox since the icon file on the
         * host is inaccessible in that case.
         */
        assert (Xdp.Portal.running_under_sandbox ());

        string desktop_basename = GLib.Path.get_basename (desktop_path);
        string? icon_format;
        GLib.Variant? icon_v = C.dynamic_launcher_get_icon (portal, desktop_basename, out icon_format, null);
        if (icon_v == null)
            return null;

        string tmp_file_name = file_tmp_filename (".ephy-webapp-icon-XXXXXX", icon_format);
        string tmp_file_path = GLib.Path.build_filename (file_tmp_dir (), tmp_file_name);

        GLib.Icon? icon = GLib.Icon.deserialize (icon_v);
        if (icon == null)
            throw new GLib.IOError.INVALID_DATA ("Icon deserialization failed");

        if (!(icon is GLib.BytesIcon))
            throw new GLib.IOError.INVALID_DATA ("Unexpected icon type: %s", icon.get_type ().name ());

        GLib.Bytes bytes = ((GLib.BytesIcon) icon).get_bytes ();
        int fd = C.open (tmp_file_path, C.O_WRONLY | C.O_CREAT | C.O_TRUNC, 0600);
        if (fd == -1) {
            int errsv = GLib.errno;
            throw new GLib.Error (GLib.IOError.quark (), C.io_error_from_errno (errsv),
                                  "Failed to create tmpfile ‘%s’: %s", tmp_file_path, GLib.strerror (errsv));
        }

        var stream = new GLib.UnixOutputStream (fd, true);
        /* Use write_all() instead of write_bytes() so we don't have to worry about
         * partial writes (https://gitlab.gnome.org/GNOME/glib/-/issues/570).
         */
        stream.write_all (bytes.get_data (), null);
        stream.close ();

        return tmp_file_path;
    }

    private string? key_file_get_optional (GLib.KeyFile key_file, string key) {
        try {
            return key_file.get_string ("Desktop Entry", key);
        } catch (GLib.KeyFileError e) {
            return null;
        }
    }

    private string? url_from_exec (string? exec) {
        if (exec == null)
            return null;

        try {
            string[] argv;
            GLib.Shell.parse_argv (exec, out argv);
            return unescape_exec_string (argv[argv.length - 1]);
        } catch (GLib.ShellError e) {
            return null;
        }
    }

    private uint64 creation_time (string path) {
        var file = GLib.File.new_for_path (path);
        try {
            var info = file.query_info (GLib.FileAttribute.TIME_CREATED, GLib.FileQueryInfoFlags.NONE, null);
            return info.get_attribute_uint64 (GLib.FileAttribute.TIME_CREATED);
        } catch (GLib.Error e) {
            return 0;
        }
    }

    public WebApplication? web_application_for_profile_directory (string profile_dir, WebAppNeedTmpIcon need_tmp_icon) {
        unowned string? id = get_app_id_from_profile_directory (profile_dir);
        if (id == null)
            return null;

        var app = new WebApplication ();
        app.id = id;
        app.desktop_path = web_application_get_desktop_path (id);

        if (can_install_web_apps ()) {
            GLib.KeyFile? key_file = null;
            string? message = null;
            try {
                key_file = web_application_get_desktop_keyfile (id);
            } catch (GLib.Error e) {
                message = e.message;
            }
            if (key_file == null) {
                C.warning ("Failed to get desktop keyfile for id %s from portal: %s", id, message);
                return null;
            }

            app.name = key_file_get_optional (key_file, "Name");
            app.icon_path = key_file_get_optional (key_file, "Icon");

            if (Xdp.Portal.running_under_sandbox () && need_tmp_icon == WebAppNeedTmpIcon.NEED_TMP_ICON) {
                try {
                    app.tmp_icon_path = web_application_get_tmp_icon_path (app.desktop_path);
                } catch (GLib.Error e) {
                    C.warning ("Failed to get tmp icon path for app %s: %s", app.id, e.message);
                }
            }

            app.url = url_from_exec (key_file_get_optional (key_file, "Exec"));
            app.install_date_uint64 = creation_time (profile_dir);

            return app;
        }

        /* sandbox should take the code path above */
        if (Xdp.Portal.running_under_sandbox ()) {
            C.warning ("Oculus Web is sandboxed but the DynamicLauncher portal is unavailable; can't use web app functionality");
            return null;
        }

        var desktop_info = new GLib.DesktopAppInfo.from_filename (app.desktop_path);
        if (desktop_info == null)
            return null;

        app.name = desktop_info.get_name ();
        app.icon_path = desktop_info.get_string ("Icon");
        app.url = url_from_exec (desktop_info.get_commandline ());
        app.install_date_uint64 = creation_time (app.desktop_path);

        return app;
    }

    /* The names of the web app profile directories in the user data dir */
    private string[] web_application_names () {
        string[] names = {};
        var parent = GLib.File.new_for_path (GLib.Environment.get_user_data_dir ());

        try {
            var children = parent.enumerate_children ("standard::name", 0, null);
            while (true) {
                GLib.FileInfo? info = null;
                try {
                    info = children.next_file (null);
                } catch (GLib.Error e) {
                }
                if (info == null)
                    break;

                if (info.get_name ().has_prefix (Config.EPHY_WEB_APP_GAPPLICATION_ID_PREFIX))
                    names += info.get_name ();
            }
        } catch (GLib.Error e) {
        }

        return names;
    }

    /* The installed web applications. Free with ephy_web_application_free_application_list. */
    public GLib.List<WebApplication> web_application_get_application_list () {
        var applications = new GLib.List<WebApplication> ();

        foreach (unowned string name in web_application_names ()) {
            string profile_dir = GLib.Path.build_filename (GLib.Environment.get_user_data_dir (), name);
            var app = web_application_for_profile_directory (profile_dir, WebAppNeedTmpIcon.NEED_TMP_ICON);
            if (app != null) {
                if (GLib.FileUtils.test (GLib.Path.build_filename (profile_dir, ".app"), GLib.FileTest.EXISTS))
                    applications.prepend ((owned) app);
            }
        }

        applications.reverse ();
        return applications;
    }

    public void web_application_free_application_list (owned GLib.List<WebApplication> list) {
    }

    /* The installed web applications' .desktop filenames, which the WebAppProvider service returns over D-Bus:
     * under Flatpak we have no access to the files themselves. */
    [CCode (array_length = false, array_null_terminated = true)]
    public string[] web_application_get_desktop_id_list () {
        string[] ids = {};

        foreach (unowned string name in web_application_names ())
            ids += name + ".desktop";

        return ids;
    }

    public bool web_application_exists (string id) {
        return GLib.FileUtils.test (web_application_get_profile_directory (id), GLib.FileTest.IS_DIR);
    }

    public void web_application_initialize_settings (string profile_directory, WebApplicationOptions options) {
        string name = GLib.Path.get_basename (profile_directory);
        var settings = new GLib.Settings.with_path (Prefs.EPHY_PREFS_WEB_SCHEMA, "/com/oculusdesktop/web/web/");

        string path = GLib.Path.build_path ("/", "/com/oculusdesktop/web/web-apps/", name, "web/");
        var web_app_settings = new GLib.Settings.with_path (Prefs.EPHY_PREFS_WEB_SCHEMA, path);

        foreach (unowned string key in Prefs.ephy_prefs_web_schema)
            web_app_settings.set_value (key, settings.get_value (key));

        settings = new GLib.Settings.with_path (Prefs.EPHY_PREFS_STATE_SCHEMA, "/com/oculusdesktop/web/state/");

        path = GLib.Path.build_path ("/", "/com/oculusdesktop/web/web-apps/", name, "state/");
        web_app_settings = new GLib.Settings.with_path (Prefs.EPHY_PREFS_STATE_SCHEMA, path);

        foreach (unowned string key in Prefs.ephy_prefs_state_schema)
            web_app_settings.set_value (key, settings.get_value (key));

        if (options != WebApplicationOptions.NONE) {
            path = GLib.Path.build_path ("/", "/com/oculusdesktop/web/web-apps/", name, "webapp/");
            web_app_settings = new GLib.Settings.with_path (Prefs.EPHY_PREFS_WEB_APP_SCHEMA, path);

            if ((options & WebApplicationOptions.MOBILE_CAPABLE) != 0)
                web_app_settings.set_boolean (Prefs.EPHY_PREFS_WEB_APP_SHOW_NAVIGATION_BUTTONS, true);

            if ((options & WebApplicationOptions.SYSTEM) != 0)
                web_app_settings.set_boolean (Prefs.EPHY_PREFS_WEB_APP_SYSTEM, true);
        }
    }

    private bool urls_have_same_base_domain (string a_url, string b_url) {
        GLib.Uri a_uri, b_uri;

        try {
            a_uri = GLib.Uri.parse (a_url, GLib.UriFlags.PARSE_RELAXED);
            if (a_uri.get_host () == null)
                return false;

            b_uri = GLib.Uri.parse (b_url, GLib.UriFlags.PARSE_RELAXED);
            if (b_uri.get_host () == null)
                return false;
        } catch (GLib.UriError e) {
            return false;
        }

        if (a_uri.get_scheme () != b_uri.get_scheme ())
            return false;

        if (a_uri.get_port () != b_uri.get_port ())
            return false;

        /* Compare base domains */
        string? a_base = uri_get_base_domain (a_uri.get_host ());
        string? b_base = uri_get_base_domain (b_uri.get_host ());

        if (a_base == null || b_base == null)
            return false;

        return a_base.ascii_casecmp (b_base) == 0;
    }

    public bool web_application_is_uri_allowed (string uri) {
        var webapp = web_application_for_profile_directory (profile_dir (), WebAppNeedTmpIcon.NO_TMP_ICON);
        bool matched = false;

        if (webapp == null)
            C.error ("Failed to get web application for profile directory %s", profile_dir ());

        if (uri.has_prefix ("blob:") || uri.has_prefix ("data:"))
            return true;

        if (urls_have_same_base_domain (uri, webapp.url))
            return true;

        if (uri == "about:blank")
            return true;

        unowned string? scheme = GLib.Uri.peek_scheme (uri);
        if (scheme == null)
            return false;

        string[] urls = settings_get (Prefs.EPHY_PREFS_WEB_APP_SCHEMA).get_strv (Prefs.EPHY_PREFS_WEB_APP_ADDITIONAL_URLS);
        for (int i = 0; i < urls.length && !matched; i++) {
            if (!urls[i].contains ("://"))
                matched = urls_have_same_base_domain (uri, "%s://%s".printf (scheme, urls[i]));
            else
                matched = urls_have_same_base_domain (uri, urls[i]);
        }

        return matched;
    }

    public bool web_application_save (WebApplication app) {
        bool changed = false;
        bool saved = false;

        assert (!Xdp.Portal.running_under_sandbox ());

        var keyfile = new GLib.KeyFile ();
        try {
            string contents;
            GLib.FileUtils.get_contents (app.desktop_path, out contents);
            keyfile.load_from_data (contents, (size_t) (-1), GLib.KeyFileFlags.NONE);
        } catch (GLib.FileError e) {
            C.warning ("Failed to load desktop file of web application: %s", e.message);
            return false;
        } catch (GLib.KeyFileError e) {
        }

        if (key_file_get_optional (keyfile, "Name") != app.name) {
            changed = true;
            keyfile.set_string ("Desktop Entry", "Name", app.name);
        }

        string? icon = key_file_get_optional (keyfile, "Icon");
        if (icon != app.icon_path) {
            changed = true;
            var new_icon = GLib.File.new_for_path (app.icon_path);
            var old_icon = GLib.File.new_for_path (icon);
            new_icon.copy_async.begin (old_icon, GLib.FileCopyFlags.OVERWRITE, GLib.Priority.DEFAULT, null, null,
                                       (source, result) => {
                try {
                    ((GLib.File) source).copy_async.end (result);
                } catch (GLib.Error e) {
                    C.warning ("Failed to update web app icon: %s", e.message);
                }
            });
        }

        string? exec = null;
        try {
            exec = keyfile.get_value ("Desktop Entry", "Exec");
        } catch (GLib.KeyFileError e) {
        }

        if (url_from_exec (exec) != app.url) {
            string profile_dir = web_application_get_profile_directory (app.id);

            changed = true;
            keyfile.set_value ("Desktop Entry", "Exec", build_exec_string (profile_dir, app.url));
        }

        if (changed) {
            char* resolved_path = C.realpath (app.desktop_path, null);
            if (resolved_path == null) {
                C.warning ("Failed to save web application %s: failed to resolve path %s: %s",
                           app.name, app.desktop_path, GLib.strerror (GLib.errno));
                return false;
            }

            try {
                saved = keyfile.save_to_file ((string) resolved_path);
            } catch (GLib.FileError e) {
                C.warning ("Failed to save web application %s desktop file %s: %s",
                           app.name, (string) resolved_path, e.message);
            }
            C.free (resolved_path);
        }

        return saved;
    }

    public bool web_application_is_system (WebApplication app) {
        string name = GLib.Path.get_basename (web_application_get_profile_directory (app.id));
        string path = GLib.Path.build_path ("/", "/com/oculusdesktop/web/web-apps/", name, "webapp/");
        var web_app_settings = new GLib.Settings.with_path (Prefs.EPHY_PREFS_WEB_APP_SCHEMA, path);

        return web_app_settings.get_boolean (Prefs.EPHY_PREFS_WEB_APP_SYSTEM);
    }

    public string web_application_get_desktop_path (string id) {
        /* Note: When running under Flatpak, this path is wrong since the
         * $XDG_DATA_HOME will be different than on the host. Under Flatpak we only
         * get the basename from this path and ignore the rest.
         */
        return GLib.Path.build_filename (GLib.Environment.get_user_data_dir (), "applications",
                                         get_app_desktop_filename (id));
    }
}
