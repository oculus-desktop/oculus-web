/*
 *  Copyright © 2002 Jorn Baayen
 *  Copyright © 2003, 2004 Marco Pesenti Gritti
 *  Copyright © 2004, 2005, 2006 Christian Persch
 *  Copyright © 2012 Igalia S.L.
 *
 *  This file is part of Epiphany. GPL-3.0-or-later.
 */

/* File related functions, including functions to launch, browse or move files atomically. */

namespace Ephy {
    [Flags]
    [CCode (has_type_id = false, cprefix = "EPHY_FILE_HELPERS_")]
    public enum FileHelpersFlags {
        [CCode (cname = "EPHY_FILE_HELPERS_NONE")]
        NONE,
        KEEP_DIR,
        PRIVATE_PROFILE,
        ENSURE_EXISTS,
        STEAL_DATA,
        TESTING_MODE
    }

    [CCode (has_type_id = false, cprefix = "EPHY_FILE_LAUNCH_URI_HANDLER_")]
    public enum FileLaunchUriHandlerType {
        FILE,
        DIRECTORY
    }

    private enum ProfileDirType {
        UNKNOWN,
        DEFAULT,
        WEB_APP,
        TEST
    }

    private string? profile_dir_global = null;
    private string? cache_dir_global = null;
    private string? config_dir_global = null;
    private string? tmp_dir_global = null;
    private ProfileDirType profile_dir_type;
    private Xdp.Portal? global_portal = null;

    public GLib.Quark file_helpers_error_quark;

    /* The temp dir for the running instance */
    public unowned string? file_tmp_dir () {
        if (tmp_dir_global == null) {
            string partial_name = "oculus-web-" + GLib.Environment.get_user_name () + "-XXXXXX";
            string full_name = GLib.Path.build_filename (GLib.Environment.get_tmp_dir (), partial_name);
            if (C.mkdtemp ((char*) full_name) != null)
                tmp_dir_global = (owned) full_name;
        }

        return tmp_dir_global;
    }

    private string file_download_dir () {
        unowned string? xdg_download_dir = GLib.Environment.get_user_special_dir (GLib.UserDirectory.DOWNLOAD);
        if (xdg_download_dir != null)
            return xdg_download_dir;

        /* If we don't have XDG user dirs info, return an educated guess. */
        return GLib.Path.build_filename (GLib.Environment.get_home_dir (), _("Downloads"));
    }

    /* A proper downloads destination from the download-dir GSettings key: an absolute path was set by the user,
     * "Desktop" means the desktop directory, and anything else the XDG downloads directory, or ~/Downloads. */
    public string file_get_downloads_dir () {
        string download_dir = settings_get (Prefs.EPHY_PREFS_STATE_SCHEMA).get_string (Prefs.EPHY_PREFS_STATE_DOWNLOAD_DIR);

        if (download_dir == "Desktop")
            return file_desktop_dir ();

        if (download_dir == "Downloads" || !GLib.Path.is_absolute (download_dir))
            return file_download_dir ();

        return download_dir;
    }

    /* The XDG desktop dir, or a default homedir/Desktop alternative. */
    public string file_desktop_dir () {
        unowned string? xdg_desktop_dir = GLib.Environment.get_user_special_dir (GLib.UserDirectory.DESKTOP);
        if (xdg_desktop_dir != null)
            return xdg_desktop_dir;

        /* If we don't have XDG user dirs info, return an educated guess. */
        return GLib.Path.build_filename (GLib.Environment.get_home_dir (), _("Desktop"));
    }

    public string file_get_display_name (GLib.File file) {
        string? path = file.get_path ();

        if (path == GLib.Environment.get_home_dir ())
            return _("Home");

        if (path == file_desktop_dir ())
            return _("Desktop");

        if (path == file_download_dir ())
            return _("Downloads");

        try {
            var info = file.query_info (GLib.FileAttribute.STANDARD_DISPLAY_NAME, GLib.FileQueryInfoFlags.NONE, null);
            return info.get_display_name ();
        } catch (GLib.Error e) {
            C.warning ("Failed to query display name for %s: %s", path, e.message);
            return file.get_basename ();
        }
    }

    /* A usable temp filename made from @base, which contains "XXXXXX", with an optional extension.
     * The file is not created. */
    public string? file_tmp_filename (string base_, string? extension) {
        string name = base_.dup ();

        int fd = GLib.FileUtils.mkstemp (name);
        if (fd == -1)
            return null;

        GLib.FileUtils.unlink (name);
        GLib.FileUtils.close (fd);

        if (extension != null)
            return name + "." + extension;

        return name;
    }

    /* The profile directory, usually ~/.local/share/oculus-web */
    public unowned string? profile_dir () {
        return profile_dir_global;
    }

    /* The configuration directory, usually ~/.config/oculus-web */
    public unowned string? config_dir () {
        return config_dir_global;
    }

    /* The cache directory, usually ~/.cache/oculus-web */
    public unowned string? cache_dir () {
        return cache_dir_global;
    }

    public bool profile_dir_is_default () {
        return profile_dir_type == ProfileDirType.DEFAULT || profile_dir_type == ProfileDirType.TEST;
    }

    public bool profile_dir_is_web_application () {
        return profile_dir_type == ProfileDirType.WEB_APP;
    }

    public bool profile_dir_is_test () {
        return profile_dir_type == ProfileDirType.TEST;
    }

    public string? default_profile_dir () {
        if (profile_dir_type == ProfileDirType.TEST)
            return profile_dir ();

        return GLib.Path.build_filename (GLib.Environment.get_user_data_dir (), "oculus-web");
    }

    public string default_cache_dir () {
        if (profile_dir_type == ProfileDirType.TEST)
            return GLib.Path.build_filename (profile_dir (), "cache");

        return GLib.Path.build_filename (GLib.Environment.get_user_cache_dir (), "oculus-web");
    }

    public string default_config_dir () {
        if (profile_dir_type == ProfileDirType.TEST)
            return GLib.Path.build_filename (profile_dir (), "config");

        return GLib.Path.build_filename (GLib.Environment.get_user_config_dir (), "oculus-web");
    }

    /* Sets the profile dir and whether the running session is private. False if it couldn't be created or accessed. */
    public bool file_helpers_init (string? profile_dir, FileHelpersFlags flags) throws GLib.Error {
        bool ret = true;
        GLib.Error? error = null;

        file_helpers_error_quark = GLib.Quark.from_string ("ephy-file-helpers-error");

        bool private_profile = (flags & (FileHelpersFlags.PRIVATE_PROFILE | FileHelpersFlags.TESTING_MODE)) != 0;
        bool steal_data_from_profile = (flags & FileHelpersFlags.STEAL_DATA) != 0;

        if (profile_dir != null && !steal_data_from_profile) {
            if (GLib.Path.is_absolute (profile_dir))
                profile_dir_global = profile_dir;
            else
                profile_dir_global = GLib.File.new_for_path (profile_dir).get_path ();

            string app_file = GLib.Path.build_filename (profile_dir, ".app");
            if (GLib.FileUtils.test (app_file, GLib.FileTest.EXISTS)) {
                unowned string app_name = web_application_get_gapplication_id_from_profile_directory (profile_dir_global);
                cache_dir_global = GLib.Path.build_filename (GLib.Environment.get_user_cache_dir (), app_name);
                config_dir_global = GLib.Path.build_filename (GLib.Environment.get_user_config_dir (), app_name);
                profile_dir_type = ProfileDirType.WEB_APP;
            } else {
                cache_dir_global = GLib.Path.build_filename (profile_dir_global, "cache");
                config_dir_global = GLib.Path.build_filename (profile_dir_global, "config");
            }
        } else if (private_profile) {
            if (file_tmp_dir () == null) {
                throw new GLib.Error (file_helpers_error_quark, 0,
                                      _("Could not create a temporary directory in “%s”."),
                                      GLib.Environment.get_tmp_dir ());
            }

            profile_dir_global = GLib.Path.build_filename (file_tmp_dir (), "oculus-web");
            cache_dir_global = GLib.Path.build_filename (profile_dir_global, "cache");
            config_dir_global = GLib.Path.build_filename (profile_dir_global, "config");
            if ((flags & FileHelpersFlags.TESTING_MODE) != 0)
                profile_dir_type = ProfileDirType.TEST;
        }

        if (profile_dir_global == null) {
            profile_dir_type = ProfileDirType.DEFAULT;
            profile_dir_global = default_profile_dir ();
        }

        if (cache_dir_global == null)
            cache_dir_global = default_cache_dir ();

        if (config_dir_global == null)
            config_dir_global = default_config_dir ();

        if ((flags & FileHelpersFlags.ENSURE_EXISTS) != 0) {
            try {
                ensure_dir_exists (Ephy.profile_dir ());
            } catch (GLib.Error e) {
                error = e;
                ret = false;
            }
            try {
                ensure_dir_exists (Ephy.cache_dir ());
                ensure_dir_exists (Ephy.config_dir ());
                ensure_dir_exists (file_tmp_dir ());
            } catch (GLib.Error e) {
            }
        }

        if (steal_data_from_profile && profile_dir != null) {
            string[] files_to_copy = { Defines.EPHY_HISTORY_FILE, Defines.EPHY_BOOKMARKS_FILE };

            foreach (unowned string name in files_to_copy) {
                var source = GLib.File.new_for_path (GLib.Path.build_filename (profile_dir, name));
                var destination = GLib.File.new_for_path (GLib.Path.build_filename (profile_dir_global, name));

                try {
                    source.copy (destination, GLib.FileCopyFlags.OVERWRITE);
                } catch (GLib.Error e) {
                    GLib.print ("Error stealing file %s from profile: %s\n", name, e.message);
                }
            }
        }

        global_portal = new Xdp.Portal ();

        if (error != null)
            throw error;

        return ret;
    }

    public void file_helpers_shutdown () {
        profile_dir_global = null;
        cache_dir_global = null;
        config_dir_global = null;

        if (tmp_dir_global != null) {
            C.debug ("[ ephy-file-helpers.vala ] shutdown: delete tmp_dir %s", tmp_dir_global);
            try {
                file_delete_dir_recursively (tmp_dir_global);
            } catch (GLib.Error e) {
            }
            tmp_dir_global = null;
        }

        global_portal = null;
    }

    /* True if @dir exists and is a directory, creating it if need be. */
    public bool ensure_dir_exists (string dir) throws GLib.Error {
        if (GLib.FileUtils.test (dir, GLib.FileTest.EXISTS) &&
            !GLib.FileUtils.test (dir, GLib.FileTest.IS_DIR)) {
            throw new GLib.Error (file_helpers_error_quark, 0,
                                  _("The file “%s” exists. Please move it out of the way."), dir);
        }

        if (!GLib.FileUtils.test (dir, GLib.FileTest.EXISTS)) {
            if (GLib.DirUtils.create_with_parents (dir, 488) == 0) {
                /* The same string, not merely an equal one */
                if ((void*) dir == (void*) profile_dir ()) {
                    /* We need to set the .migrated file to the
                     * current profile migration version,
                     * otherwise the next time the browser runs
                     * things might go awry. */
                    profile_utils_set_migration_version (Defines.EPHY_PROFILE_MIGRATION_VERSION);
                }
            } else {
                throw new GLib.Error (file_helpers_error_quark, 0, _("Failed to create directory “%s”."), dir);
            }
        }

        return true;
    }

    private bool launch_application (GLib.AppInfo app, GLib.List<GLib.File> files, Gdk.Display? display) {
        unowned Gdk.Display? target = display;

        if (target == null) {
            unowned GLib.Application application = GLib.Application.get_default ();
            unowned Gtk.Window? window = ((Gtk.Application) application).get_active_window ();

            if (window != null)
                target = window.get_display ();
            if (target == null)
                target = Gdk.Display.get_default ();
        }

        var context = target.get_app_launch_context ();

        try {
            return app.launch (files, context);
        } catch (GLib.Error e) {
            C.warning ("Failed to launch %s: %s", app.get_display_name (), e.message);
            return false;
        }
    }

    /* Launches @file with the default handler for @mime_type, or for the file if that is null. */
    public bool file_launch_uri_handler (GLib.File file, string? mime_type, Gdk.Display? display,
                                         FileLaunchUriHandlerType type) {
        /* Launch via URI handler only under sandbox or when user interaction is
         * required, because this way loses focus stealing prevention. There's no
         * other way to open a file when sandboxed, and focus stealing prevention
         * becomes the responsibility of the portal in this case anyway.
         */
        if (Xdp.Portal.running_under_sandbox ()) {
            string uri = file.get_uri ();

            if (type == FileLaunchUriHandlerType.DIRECTORY)
                open_directory_via_flatpak_portal (uri, OpenUriFlags.NONE);
            else
                open_uri_via_flatpak_portal (uri, OpenUriFlags.NONE);
            return true;
        }

        GLib.AppInfo? app = null;
        string? message = null;

        if (mime_type != null)
            app = GLib.AppInfo.get_default_for_type (mime_type, true);
        if (app == null) {
            try {
                app = file.query_default_handler (null);
            } catch (GLib.Error e) {
                message = e.message;
            }
        }

        if (app == null) {
            C.warning ("No available application to open %s: %s", file.get_path (), message);
            return false;
        }

        var list = new GLib.List<GLib.File> ();
        list.append (file);

        return launch_application (app, list, display);
    }

    public bool file_open_uri_in_default_browser (string uri, Gdk.Display? display) {
        var file = GLib.File.new_for_uri (uri);
        return file_launch_uri_handler (file, "x-scheme-handler/http", display, FileLaunchUriHandlerType.FILE);
    }

    /* Launches the default application for browsing directories to point to @file. */
    public bool file_browse_to (GLib.File file, Gdk.Display? display) {
        return file_launch_uri_handler (file, "inode/directory", display, FileLaunchUriHandlerType.DIRECTORY);
    }

    /* Like rm -rf @directory. */
    public bool file_delete_dir_recursively (string directory) throws GLib.Error {
        var dir = GLib.Dir.open (directory, 0);
        unowned string? file_name;

        while ((file_name = dir.read_name ()) != null) {
            string file_path = GLib.Path.build_filename (directory, file_name);
            if (GLib.FileUtils.test (file_path, GLib.FileTest.IS_DIR)) {
                file_delete_dir_recursively (file_path);
            } else if (GLib.FileUtils.unlink (file_path) == -1) {
                int errsv = GLib.errno;
                throw new GLib.Error (GLib.IOError.quark (), C.io_error_from_errno (errsv),
                                      _("Error removing file %s: %s"), file_path, GLib.strerror (errsv));
            }
        }

        if (GLib.DirUtils.remove (directory) == -1) {
            int errsv = GLib.errno;
            throw new GLib.Error (GLib.IOError.quark (), C.io_error_from_errno (errsv),
                                  _("Error removing directory %s: %s"), directory, GLib.strerror (errsv));
        }

        return true;
    }

    /* Useful for preventing directory traversal. The result must not contain any
     * path separators ('/'), must not be '.' or '..' or anything clever like './',
     * and must not be an empty string.
     */
    public string sanitize_filename (string? filename) {
        if (filename == null || filename == "")
            return _("Unnamed Download");

        string result = filename.replace (GLib.Path.DIR_SEPARATOR_S, "_");

        if (result == "." || result == "..")
            return _("Unnamed Download");

        return truncate_filename (result);
    }

    /* Shortens a long name to what the filesystem takes, keeping its extension */
    private string truncate_filename (string name) {
        /* NAME_MAX, less room for WebKit's ".wkdownload" and a "(n)" */
        const int MAX_BYTES = 255 - 16;
        const int MAX_EXTENSION_BYTES = 32;

        if (name.length <= MAX_BYTES)
            return name;

        string extension = "";
        int dot = name.last_index_of_char ('.');
        if (dot > 0 && name.length - dot <= MAX_EXTENSION_BYTES) {
            /* Keep ".tar.gz" and the like whole */
            int tar = name.last_index_of (".tar.");
            if (tar > 0 && tar + 4 == dot)
                dot = tar;
            extension = name.substring (dot);
        }

        /* Do not cut a character in half */
        int end = MAX_BYTES - extension.length;
        while (end > 0 && (name[end] & 0xC0) == 0x80)
            end--;

        return name.substring (0, end) + extension;
    }

    public void open_default_instance_window () {
        try {
            GLib.Process.spawn_command_line_async ("oculus-web --new-window");
        } catch (GLib.SpawnError e) {
            C.warning ("Couldn't open default instance: %s", e.message);
        }
    }

    public void open_incognito_window (string? uri) {
        string quoted_profile_dir = GLib.Shell.quote (profile_dir ());
        string command;

        if (uri != null)
            command = "oculus-web --incognito-mode --profile %s -- %s".printf (quoted_profile_dir, GLib.Shell.quote (uri));
        else
            command = "oculus-web --incognito-mode --new-window --profile %s".printf (quoted_profile_dir);

        try {
            GLib.Process.spawn_command_line_async (command);
        } catch (GLib.SpawnError e) {
            C.warning ("Couldn't open link in incognito window: %s", e.message);
        }
    }

    public unowned Xdp.Portal? get_portal () {
        return global_portal;
    }
}
