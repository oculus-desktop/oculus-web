/*
 *  Copyright © 2010 Igalia S.L.
 *
 *  This file is part of Epiphany. GPL-3.0-or-later.
 */

namespace Ephy {
    private GLib.HashTable<string, GLib.Settings>? settings_table = null;
    private bool settings_is_web_process = false;

    private struct RelocatableSchema {
        public unowned string schema;
        public unowned string path;
        public bool is_webapp_only;
    }

    private const RelocatableSchema[] RELOCATABLE_SCHEMAS = {
        { Prefs.EPHY_PREFS_STATE_SCHEMA, "state/", false },
        { Prefs.EPHY_PREFS_WEB_SCHEMA, "web/", false },
        { Prefs.EPHY_PREFS_WEB_APP_SCHEMA, "webapp/", true }
    };

    public void settings_set_is_web_process_extension () {
        assert (!settings_is_web_process);

        settings_is_web_process = true;
    }

    private void settings_init () {
        if (settings_table != null)
            return;

        unowned string? profile_directory = profile_dir ();
        if (profile_directory == null)
            C.error ("ephy-settings used before ephy_file_helpers_init");

        settings_table = new GLib.HashTable<string, GLib.Settings> (str_hash, str_equal);

        string base_path;
        if (profile_dir_is_web_application ()) {
            unowned string web_app_name = web_application_get_gapplication_id_from_profile_directory (profile_directory);
            base_path = GLib.Path.build_path ("/", "/com/oculusdesktop/web/web-apps/", web_app_name);
        } else {
            base_path = "/com/oculusdesktop/web/";
        }

        foreach (unowned RelocatableSchema relocatable in RELOCATABLE_SCHEMAS) {
            if (!profile_dir_is_web_application () && relocatable.is_webapp_only)
                continue;

            string path = GLib.Path.build_path ("/", base_path, relocatable.path);
            settings_table.insert (relocatable.schema, new GLib.Settings.with_path (relocatable.schema, path));
        }
    }

    public void settings_shutdown () {
        settings_table = null;
    }

    public unowned GLib.Settings? settings_get (string schema) {
        assert (!settings_is_web_process);

        settings_init ();

        unowned GLib.Settings? gsettings = settings_table.lookup (schema);
        if (gsettings != null)
            return gsettings;

        if (schema == Prefs.EPHY_PREFS_WEB_APP_SCHEMA) {
            /* EPHY_PREFS_WEB_APP_SCHEMA won't be added to the settings table if the
             * ephy_profile_dir_is_web_application() is FALSE. But we can still get
             * here in EPHY_EMBED_SHELL_MODE_APPLICATION if the profile dir is broken
             * such that its .app file is missing. This includes any web apps created by
             * Epiphany 3.30 or earlier that were migrated to 3.32 before 3.32.3 before
             * the main profile migration. This generally means anybody using Epiphany
             * only for web apps has wound up with broken web apps after the migration.
             *
             * We can only crash, but it's nicer to crash here rather than crash later.
             *
             * https://gitlab.gnome.org/GNOME/epiphany/issues/713
             */
            C.error ("Oculus Web is trying to access web app settings outside web app"
                     + " mode. Your web app may be broken. If so, you must delete it and"
                     + " recreate it.");
        }

        /* schema must not be relocatable, or g_settings_new() will crash. */
        foreach (unowned RelocatableSchema relocatable in RELOCATABLE_SCHEMAS)
            assert (schema != relocatable.schema);

        var created = new GLib.Settings (schema);
        gsettings = created;
        settings_table.insert (schema, created);

        return gsettings;
    }
}
