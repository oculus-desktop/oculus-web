/*
 *  Copyright (c) 2013 Igalia S.L.
 *
 *  This file is part of Epiphany. GPL-3.0-or-later.
 */

public static int main (string[] args) {
    /* Initialize the i18n stuff */
    GLib.Intl.setlocale (GLib.LocaleCategory.ALL, "");
    GLib.Intl.bindtextdomain (Config.GETTEXT_PACKAGE, Config.LOCALEDIR);
    GLib.Intl.bind_textdomain_codeset (Config.GETTEXT_PACKAGE, "UTF-8");
    GLib.Intl.textdomain (Config.GETTEXT_PACKAGE);

    Ephy.profile_utils_migrate_app_data ();

    try {
        Ephy.file_helpers_init (null, Ephy.FileHelpersFlags.NONE);
    } catch (GLib.Error error) {
        printerr ("%s\n", error.message);
        return 1;
    }

    Ephy.debug_set_fatal_criticals ();

    int status;
    {
        var search_provider = new Ephy.SearchProvider ();
        status = search_provider.run (args);
    }

    Ephy.file_helpers_shutdown ();

    return status;
}
