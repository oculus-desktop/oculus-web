/*
 *  Copyright (c) 2013 Igalia S.L.
 *
 *  This file is part of Epiphany. GPL-3.0-or-later.
 */

public static int main (string[] args) {
    GLib.Environment.set_variable ("GIO_USE_VFS", "local", true);

    C.debug ("started %s", args[0]);

    /* Initialize the i18n stuff */
    GLib.Intl.setlocale (GLib.LocaleCategory.ALL, "");
    GLib.Intl.bindtextdomain (Config.GETTEXT_PACKAGE, Config.LOCALEDIR);
    GLib.Intl.bind_textdomain_codeset (Config.GETTEXT_PACKAGE, "UTF-8");
    GLib.Intl.textdomain (Config.GETTEXT_PACKAGE);

    try {
        Ephy.file_helpers_init (null, Ephy.FileHelpersFlags.NONE);
    } catch (GLib.Error error) {
        printerr ("%s\n", error.message);
        return 1;
    }

    var webapp_provider = new Ephy.WebAppProviderService ();
    int status = webapp_provider.run (args);

    Ephy.file_helpers_shutdown ();

    C.debug ("stopping %s with status %d", args[0], status);

    return status;
}
