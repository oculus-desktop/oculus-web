/*
 *  Copyright © 2009 Xan López
 *
 *  This file is part of Epiphany. GPL-3.0-or-later.
 */

namespace Ephy.ProfileMigrator {
    private static int do_step_n = -1;
    private static int migration_version = -1;
    private static string? profile_directory = null;

    /* If adding anything to the migrators, you need to edit EPHY_PROFILE_MIGRATION_VERSION
     * in ephy-lib-defines.vala. */
    private const int MINIMUM_MIGRATION_VERSION = 37;

    [CCode (has_target = false)]
    private delegate void Migrator ();

    private static void migrate_pre_flatpak_webapps () {
        /* Rename webapp folder, desktop file name and content from
         *  org.gnome.Epiphany.WebApp-${id}
         * to
         *  ${APP_ID}.WebApp_${hash}
         *
         * The app id sometimes has a Devel or Canary suffix, and we need the
         * GApplication ID to have the app id as a prefix for the dynamic launcher
         * portal to work. Also change the hyphen to an underscore for friendliness
         * with D-Bus. The ${id} sometimes has the app name so that is what
         * differentiates it from ${hash}. Finally, we also move the .desktop file
         * and the icon to the locations used by xdg-desktop-portal, which is what we
         * will use for creating the desktop files going forward.
         */
        unowned string parent_directory_path = GLib.Environment.get_user_data_dir ();

        /* This migration is both not needed and not possible from within Flatpak. */
        if (Xdp.Portal.running_under_sandbox ())
            return;

        string portal_desktop_dir = GLib.Path.build_filename (GLib.Environment.get_user_data_dir (),
                                                              "xdg-desktop-portal", "applications");
        string portal_icon_dir = GLib.Path.build_filename (GLib.Environment.get_user_data_dir (),
                                                           "xdg-desktop-portal", "icons", "192x192");
        if (GLib.DirUtils.create_with_parents (portal_desktop_dir, 448) == -1)
            C.warning ("Failed to create portal desktop file dir: %s", GLib.strerror (GLib.errno));
        if (GLib.DirUtils.create_with_parents (portal_icon_dir, 448) == -1)
            C.warning ("Failed to create portal icon dir: %s", GLib.strerror (GLib.errno));

        GLib.FileEnumerator children;
        GLib.FileInfo? info;
        try {
            children = GLib.File.new_for_path (parent_directory_path).enumerate_children ("standard::name", 0);
            info = children.next_file ();
        } catch (GLib.Error error) {
            C.warning ("Cannot enumerate profile directory: %s", error.message);
            return;
        }

        while (info != null) {
            unowned string name = info.get_name ();

            if (name.has_prefix ("org.gnome.Epiphany.WebApp-"))
                migrate_webapp (name, portal_desktop_dir, portal_icon_dir);

            try {
                info = children.next_file ();
            } catch (GLib.Error error) {
                C.warning ("Cannot enumerate next file: %s", error.message);
                return;
            }
        }
    }

    /* The directory is either org.gnome.Epiphany.WebApp-name-checksum or
     * org.gnome.Epiphany.WebApp-checksum but unfortunately name can include a
     * hyphen */
    private static void migrate_webapp (string name, string portal_desktop_dir, string portal_icon_dir) {
        unowned string parent_directory_path = GLib.Environment.get_user_data_dir ();
        string checksum = name.substring (name.last_index_of_char ('-') + 1);

        if (checksum == "") {
            C.warning ("Web app ID %s is broken: should end with checksum, not hyphen", name);
            return;
        }
        string new_name = Config.APPLICATION_ID + ".WebApp_" + checksum;

        /* Rename profile directory */
        string old_desktop_path_name = parent_directory_path + GLib.Path.DIR_SEPARATOR_S + name;
        string new_desktop_path_name = parent_directory_path + GLib.Path.DIR_SEPARATOR_S + new_name;
        C.debug ("[ ephy-profile-migrator.vala ] migrate_profile_directories: moving '%s' to '%s'",
                 old_desktop_path_name, new_desktop_path_name);
        if (GLib.FileUtils.rename (old_desktop_path_name, new_desktop_path_name) == -1) {
            C.warning ("Cannot rename web application directory from '%s' to '%s'",
                       old_desktop_path_name, new_desktop_path_name);
            return;
        }

        /* Rename cache directory */
        string old_cache_path = GLib.Environment.get_user_cache_dir () + GLib.Path.DIR_SEPARATOR_S + name;
        string new_cache_path = GLib.Environment.get_user_cache_dir () + GLib.Path.DIR_SEPARATOR_S + new_name;
        if (GLib.FileUtils.test (old_cache_path, GLib.FileTest.IS_DIR) &&
            GLib.FileUtils.rename (old_cache_path, new_cache_path) == -1) {
            C.warning ("Cannot rename web application cache directory from '%s' to '%s'", old_cache_path, new_cache_path);
        }

        /* Rename config directory */
        string old_config_path = GLib.Environment.get_user_config_dir () + GLib.Path.DIR_SEPARATOR_S + name;
        string new_config_path = GLib.Environment.get_user_config_dir () + GLib.Path.DIR_SEPARATOR_S + new_name;
        if (GLib.FileUtils.test (old_config_path, GLib.FileTest.IS_DIR) &&
            GLib.FileUtils.rename (old_config_path, new_config_path) == -1) {
            C.warning ("Cannot rename web application config directory from '%s' to '%s'", old_config_path, new_config_path);
        }

        /* Create new desktop file */
        string old_desktop_file_name = parent_directory_path + GLib.Path.DIR_SEPARATOR_S + new_name +
                                       GLib.Path.DIR_SEPARATOR_S + name + ".desktop";
        string new_desktop_file_name = portal_desktop_dir + GLib.Path.DIR_SEPARATOR_S + new_name + ".desktop";

        /* Fix paths in desktop file */
        string old_data;
        try {
            GLib.FileUtils.get_contents (old_desktop_file_name, out old_data);
        } catch (GLib.FileError error) {
            C.warning ("Cannot read contents of '%s': %s", old_desktop_file_name, error.message);
            return;
        }
        string new_data = Ephy.string_find_and_replace (old_data, name, new_name);
        var keyfile = new GLib.KeyFile ();
        try {
            keyfile.load_from_data (new_data, -1,
                                    GLib.KeyFileFlags.KEEP_COMMENTS | GLib.KeyFileFlags.KEEP_TRANSLATIONS);
        } catch (GLib.KeyFileError error) {
            C.warning ("Cannot load old desktop file %s as key file: %s", old_desktop_file_name, error.message);
            C.warning ("Key file contents:\n%s\n", new_data);
            return;
        }
        /* The StartupWMClass will not always have been corrected by the
         * find-and-replace above, since it has the form
         * org.gnome.Epiphany.WebApp-<normalized_name>-<checksum> whereas the
         * gapplication id sometimes omits the <normalized_name> part
         */
        keyfile.set_string (GLib.KeyFileDesktop.GROUP, GLib.KeyFileDesktop.KEY_STARTUP_WM_CLASS, new_name);

        /* Correct the Icon= key */
        string? icon = null;
        try {
            icon = keyfile.get_string (GLib.KeyFileDesktop.GROUP, GLib.KeyFileDesktop.KEY_ICON);
        } catch (GLib.KeyFileError error) {
            C.warning ("Failed to get Icon key from %s: %s", old_desktop_file_name, error.message);
        }
        if (icon != null && icon.has_suffix (Defines.EPHY_WEB_APP_ICON_NAME)) {
            string new_icon = portal_icon_dir + GLib.Path.DIR_SEPARATOR_S + new_name + ".png";
            if (GLib.FileUtils.rename (icon, new_icon) == -1) {
                C.warning ("Cannot rename icon from '%s' to '%s'", icon, new_icon);
                return;
            }
            C.debug ("[ ephy-profile-migrator.vala ] migrate_profile_directories: setting Icon to %s", new_icon);
            keyfile.set_string (GLib.KeyFileDesktop.GROUP, GLib.KeyFileDesktop.KEY_ICON, new_icon);
        }

        string? tryexec = null;
        try {
            tryexec = keyfile.get_string (GLib.KeyFileDesktop.GROUP, GLib.KeyFileDesktop.KEY_TRY_EXEC);
        } catch (GLib.KeyFileError error) {
        }
        if (tryexec == null)
            keyfile.set_string (GLib.KeyFileDesktop.GROUP, GLib.KeyFileDesktop.KEY_TRY_EXEC, "oculus-web");

        try {
            keyfile.save_to_file (new_desktop_file_name);
        } catch (GLib.FileError error) {
            C.warning ("Failed to save desktop file %s", error.message);
            return;
        }

        try {
            GLib.File.new_for_path (old_desktop_file_name).delete ();
        } catch (GLib.Error error) {
            C.warning ("Cannot delete old desktop file: %s", error.message);
            return;
        }

        /* Remove old symlink */
        string app_desktop_file_name = GLib.Environment.get_user_data_dir () + GLib.Path.DIR_SEPARATOR_S +
                                       "applications" + GLib.Path.DIR_SEPARATOR_S + name + ".desktop";
        if (GLib.FileUtils.remove (app_desktop_file_name) == -1) {
            C.warning ("Cannot remove old desktop file symlink '%s'", app_desktop_file_name);
            return;
        }

        /* Create new symlink */
        app_desktop_file_name = GLib.Environment.get_user_data_dir () + GLib.Path.DIR_SEPARATOR_S +
                                "applications" + GLib.Path.DIR_SEPARATOR_S + new_name + ".desktop";
        string relative_path = ".." + GLib.Path.DIR_SEPARATOR_S + "xdg-desktop-portal" + GLib.Path.DIR_SEPARATOR_S +
                               "applications" + GLib.Path.DIR_SEPARATOR_S + new_name + ".desktop";

        try {
            GLib.File.new_for_path (app_desktop_file_name).make_symbolic_link (relative_path);
        } catch (GLib.Error error) {
            C.warning ("Cannot create symlink to new desktop file %s: %s", new_desktop_file_name, error.message);
        }
    }

    private static void delete_file (string path) {
        if (GLib.FileUtils.unlink (path) == -1 && GLib.errno != Posix.ENOENT)
            C.warning ("Failed to delete %s: %s", path, GLib.strerror (GLib.errno));
    }

    private static void migrate_gsb_db () {
        delete_file (GLib.Path.build_filename (Ephy.default_cache_dir (), "gsb-threats.db"));
        delete_file (GLib.Path.build_filename (Ephy.default_cache_dir (), "gsb-threats.db-journal"));
    }

    private static void migrate_search_engines () {
        if (Ephy.profile_dir_is_default ())
            Ephy.settings_get (Prefs.EPHY_PREFS_SCHEMA).reset (Prefs.EPHY_PREFS_SEARCH_ENGINES);
    }

    /* A migrator that is removed is replaced by one that does nothing. Only remove migrators
     * that support particularly ancient versions.
     *
     * Note that you can only remove a migrator from the list if
     * all earlier migrators have also been removed and you bump
     * MINIMUM_MIGRATION_VERSION. Otherwise, that would mess up tracking of
     * which migrators have been run. */

    private static void migrate_add_pinned_column () {
        string filename = GLib.Path.build_filename (Ephy.default_profile_dir (), Defines.EPHY_HISTORY_FILE);
        var db = new Ephy.SQLiteConnection (Ephy.SQLiteConnectionMode.READWRITE, filename);
        GLib.Error? error = null;

        if (!db.open (&error)) {
            if (!(error is GLib.IOError.NOT_FOUND))
                C.warning ("Failed to open history database: %s", error.message);
            return;
        }

        try {
            db.execute ("ALTER TABLE urls ADD COLUMN pinned INTEGER DEFAULT 0");
        } catch (GLib.Error e) {
            /* Ignore duplicate column errors — the column may already exist. */
        }
    }

    private static void migrate_session_state_backup () {
        delete_file (GLib.Path.build_filename (Ephy.profile_dir (), "session_state.xml~"));
    }

    private static void migrate_auto_open_urls () {
        /* This is a profile-specific setting, so why are we resetting it only for
         * the default profile? Because the goal here is to clear auto-open URLs
         * leaked when in incognito mode. Incognito mode always forces the default
         * profile, so there's no need to clear the setting in other profiles.
         */
        if (Ephy.profile_dir_is_default ())
            Ephy.settings_get (Prefs.EPHY_PREFS_WEB_SCHEMA).reset (Prefs.EPHY_PREFS_WEB_AUTO_OPEN_SCHEMES);
    }

    private static bool run_migrators () {
        Migrator[] migrators = {
            /* 37 */ migrate_pre_flatpak_webapps,
            /* 38 */ migrate_gsb_db,
            /* 39 */ migrate_search_engines,
            /* 40 */ migrate_add_pinned_column,
            /* 41 */ migrate_session_state_backup,
            /* 42 */ migrate_auto_open_urls,
        };
        assert (Defines.EPHY_PROFILE_MIGRATION_VERSION - MINIMUM_MIGRATION_VERSION + 1 == migrators.length);

        /* If there's no profile dir, there's nothing to migrate. */
        if (!GLib.FileUtils.test (Ephy.profile_dir (), GLib.FileTest.EXISTS | GLib.FileTest.IS_DIR))
            return true;

        if (do_step_n != -1) {
            if (do_step_n > Defines.EPHY_PROFILE_MIGRATION_VERSION ||
                do_step_n < MINIMUM_MIGRATION_VERSION) {
                stdout.printf ("Invalid migration step %d\n", do_step_n);
                return false;
            }

            C.debug ("[ ephy-profile-migrator.vala ] Running only migrator: %d", do_step_n);
            migrators[do_step_n - MINIMUM_MIGRATION_VERSION] ();

            return true;
        }

        /* The minimum previous migration version is exactly one less than the
         * smallest version we still support.
         */
        int previous = int.max (Ephy.profile_utils_get_migration_version (), MINIMUM_MIGRATION_VERSION - 1);

        C.debug ("[ ephy-profile-migrator.vala ] Running migrators up to version %d, current migration version is %d.",
                 Defines.EPHY_PROFILE_MIGRATION_VERSION, previous);

        for (int i = previous + 1; i <= Defines.EPHY_PROFILE_MIGRATION_VERSION; i++) {
            C.debug ("[ ephy-profile-migrator.vala ] Running migrator: %d of %d", i, Defines.EPHY_PROFILE_MIGRATION_VERSION);
            migrators[i - MINIMUM_MIGRATION_VERSION] ();
        }

        if (!Ephy.profile_utils_set_migration_version (Defines.EPHY_PROFILE_MIGRATION_VERSION)) {
            C.debug ("[ ephy-profile-migrator.vala ] Failed to store the current migration version");
            return false;
        }

        return true;
    }
}

public static int main (string[] args) {
    GLib.Intl.setlocale (GLib.LocaleCategory.ALL, "");
    GLib.Intl.bindtextdomain (Config.GETTEXT_PACKAGE, Config.LOCALEDIR);
    GLib.Intl.bind_textdomain_codeset (Config.GETTEXT_PACKAGE, "UTF-8");
    GLib.Intl.textdomain (Config.GETTEXT_PACKAGE);

    GLib.OptionEntry[] option_entries = {
        { "do-step", 'd', 0, GLib.OptionArg.INT, ref Ephy.ProfileMigrator.do_step_n,
          N_("Executes only the n-th migration step"), null },
        { "version", 'v', 0, GLib.OptionArg.INT, ref Ephy.ProfileMigrator.migration_version,
          N_("Specifies the required version for the migrator"), null },
        { "profile-dir", 'p', 0, GLib.OptionArg.FILENAME, ref Ephy.ProfileMigrator.profile_directory,
          N_("Specifies the profile where the migrator should run"), null },
        { null }
    };

    var option_group = new GLib.OptionGroup ("ephy-profile-migrator",
                                             N_("Oculus Web profile migrator"),
                                             N_("Oculus Web profile migrator options"));
    option_group.set_translation_domain (Config.GETTEXT_PACKAGE);
    option_group.add_entries (option_entries);

    var option_context = new GLib.OptionContext ("");
    option_context.set_main_group ((owned) option_group);

    try {
        option_context.parse (ref args);
    } catch (GLib.OptionError error) {
        print ("Failed to parse arguments: %s\n", error.message);
        return 1;
    }

    if (Ephy.ProfileMigrator.migration_version != -1 &&
        Ephy.ProfileMigrator.migration_version != Defines.EPHY_PROFILE_MIGRATION_VERSION) {
        print ("Version mismatch, version %d requested but our version is %d\n",
               Ephy.ProfileMigrator.migration_version, Defines.EPHY_PROFILE_MIGRATION_VERSION);
        return 1;
    }

    Ephy.debug_init ();

    unowned string? profile_directory = Ephy.ProfileMigrator.profile_directory;
    var flags = profile_directory != null ? Ephy.FileHelpersFlags.PRIVATE_PROFILE : Ephy.FileHelpersFlags.NONE;

    try {
        if (!Ephy.file_helpers_init (profile_directory, flags)) {
            C.debug ("[ ephy-profile-migrator.vala ] Something wrong happened with ephy_file_helpers_init()");
            return -1;
        }
    } catch (GLib.Error error) {
        C.debug ("[ ephy-profile-migrator.vala ] Something wrong happened with ephy_file_helpers_init()");
        return -1;
    }

    return Ephy.ProfileMigrator.run_migrators () ? 0 : 1;
}
