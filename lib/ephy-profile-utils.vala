/*
 *  Copyright © 2009 Xan López
 *
 *  This file is part of Epiphany. GPL-3.0-or-later.
 */

namespace Ephy {
    private const string PROFILE_MIGRATION_FILE = ".migrated";
    private const string PROFILE_MIGRATOR = "ephy-profile-migrator";

    public int profile_utils_get_migration_version_for_profile_dir (string profile_directory) {
        int latest = 0;
        string migrated_file = GLib.Path.build_filename (profile_directory, PROFILE_MIGRATION_FILE);

        if (GLib.FileUtils.test (migrated_file, GLib.FileTest.EXISTS)) {
            string? contents = null;
            try {
                GLib.FileUtils.get_contents (migrated_file, out contents);
            } catch (GLib.FileError e) {
            }

            int result = 0;
            if (contents != null)
                result = C.sscanf (contents, "%d", &latest);

            if (result != 1)
                latest = 0;
        }

        return latest;
    }

    public int profile_utils_get_migration_version () {
        return profile_utils_get_migration_version_for_profile_dir (profile_dir ());
    }

    public bool profile_utils_set_migration_version_for_profile_dir (int version, string profile_directory) {
        string migrated_file = GLib.Path.build_filename (profile_directory, PROFILE_MIGRATION_FILE);

        try {
            return GLib.FileUtils.set_contents (migrated_file, version.to_string ());
        } catch (GLib.FileError e) {
            C.debug ("[ ephy-profile-utils.vala ] Couldn't store migration version %d in %s", version, migrated_file);
            return false;
        }
    }

    public bool profile_utils_set_migration_version (int version) {
        return profile_utils_set_migration_version_for_profile_dir (version, profile_dir ());
    }

    public bool profile_utils_do_migration (string? profile_directory, int test_to_run, bool debug) {
        /* If we're not trying to run a migration step in a test and there
         * is nothing to migrate, don't spawn the migrator at all. */
        if (test_to_run == -1 &&
            Defines.EPHY_PROFILE_MIGRATION_VERSION ==
            profile_utils_get_migration_version_for_profile_dir (profile_directory != null ? profile_directory : profile_dir ())) {
            return true;
        }

        string program = Config.PKGLIBEXECDIR + "/" + PROFILE_MIGRATOR;
        if (Config.DEVELOPER_MODE != 0 || debug)
            program = Config.BUILD_ROOT + "/src/" + PROFILE_MIGRATOR;

        string[] argv = { program, "-v", Defines.EPHY_PROFILE_MIGRATION_VERSION.to_string () };

        if (test_to_run != -1) {
            argv += "-d";
            argv += test_to_run.to_string ();
        }

        if (profile_directory != null) {
            argv += "-p";
            argv += profile_directory;
        }

        string[] envp = GLib.Environ.set_variable (GLib.Environ.get (), "EPHY_LOG_MODULES", "ephy-profile", true);
        int status;

        try {
            GLib.Process.spawn_sync (null, argv, envp, GLib.SpawnFlags.SEARCH_PATH, null, null, null, out status);
        } catch (GLib.SpawnError e) {
            C.warning ("Failed to run migrator: %s", e.message);
            return false;
        }

        return status == 0;
    }

    /* Oculus: brings across the data of an earlier version or of GNOME Web (oculus/migrate.vala), which does nothing
     * when there is nothing to bring. Every program that opens the profile runs it first. */
    public void profile_utils_migrate_app_data () {
        string program = Config.PKGLIBEXECDIR + "/oculus-web-migrate";
        if (Config.DEVELOPER_MODE != 0)
            program = Config.BUILD_ROOT + "/oculus/oculus-web-migrate";

        string[] argv = { program, "--new-app-id", Config.APPLICATION_ID };

        try {
            GLib.Process.spawn_sync (null, argv, null, 0, null);
        } catch (GLib.SpawnError e) {
            C.warning ("Could not run the data migration: %s", e.message);
        }
    }
}
