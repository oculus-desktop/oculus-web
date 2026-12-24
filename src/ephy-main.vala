/*
 *  Copyright © 2000-2002 Marco Pesenti Gritti
 *  Copyright © 2006, 2008 Christian Persch
 *  Copyright © 2011, 2012 Igalia S.L.
 *
 *  This file is part of Epiphany.
 *
 *  Epiphany is free software: you can redistribute it and/or modify
 *  it under the terms of the GNU General Public License as published by
 *  the Free Software Foundation, either version 3 of the License, or
 *  (at your option) any later version.
 *
 *  Epiphany is distributed in the hope that it will be useful,
 *  but WITHOUT ANY WARRANTY; without even the implied warranty of
 *  MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 *  GNU General Public License for more details.
 *
 *  You should have received a copy of the GNU General Public License
 *  along with Epiphany.  If not, see <http://www.gnu.org/licenses/>.
 */

/* The oculus-web program: reads the command line and runs EphyShell. */

private static bool open_in_new_window = false;

private static string? session_filename = null;
[CCode (array_length = false, array_null_terminated = true)]
private static string[]? arguments = null;
private static string? application_to_delete = null;

private static bool private_instance = false;
private static bool incognito_mode = false;
private static bool application_mode = false;
private static bool automation_mode = false;
private static string? desktop_file_basename = null;
private static string? profile_directory = null;
private static string? search_term = null;
private static bool kiosk_mode = false;

private static int shutdown_signum = 0;

private static bool handle_shutdown_signal (int signum) {
    shutdown_signum = signum;

    /* Note that this function executes on the main loop AFTER the signal handler
     * has returned, so we don't have to worry about async signal safety.
     */
    Ephy.Shell.get_default ().try_quit ();

    /* Goals:
     *
     * (1) Shutdown safely and cleanly if signal is received once.
     * (2) Shutdown unsafely but immediately if signal is received twice.
     * (3) Always re-raise the signal so the parent process knows what happened.
     *
     * Removing this source is required by goals (2) and (3).
     */
    return GLib.Source.REMOVE;
}

private static bool application_mode_cb (string option_name, string? value, void* data) throws GLib.OptionError {
    application_mode = true;
    desktop_file_basename = value;
    return true;
}

private static bool option_version_cb (string option_name, string? value, void* data) throws GLib.OptionError {
    print ("%s %s\n", "Oculus Web", Config.VERSION);

    GLib.Process.exit (0);
}

/* If you're modifying this array then you need to update the manpage. */
private const GLib.OptionEntry[] option_entries = {
    { "new-window", 0, 0, GLib.OptionArg.NONE, ref open_in_new_window,
      N_("Open a new browser window instead of a new tab"), null },
    { "load-session", 'l', 0, GLib.OptionArg.FILENAME, ref session_filename,
      N_("Load the given session state file"), N_("FILE") },
    { "incognito-mode", 'i', 0, GLib.OptionArg.NONE, ref incognito_mode,
      N_("Start an instance with user data read-only"), null },
    { "private-instance", 'p', 0, GLib.OptionArg.NONE, ref private_instance,
      N_("Start a private instance with separate user data"), null },
    { "application-mode", 'a', GLib.OptionFlags.FILENAME | GLib.OptionFlags.OPTIONAL_ARG,
      GLib.OptionArg.CALLBACK, (void*) application_mode_cb,
      N_("Start a private instance in web application mode"), null },
    { "automation-mode", 0, 0, GLib.OptionArg.NONE, ref automation_mode,
      N_("Start a private instance for WebDriver control"), null },
    { "profile", 0, 0, GLib.OptionArg.STRING, ref profile_directory,
      N_("Custom profile directory for private instance"), N_("DIR") },
    { GLib.OPTION_REMAINING, '\0', 0, GLib.OptionArg.FILENAME_ARRAY, ref arguments,
      "", N_("URL …") },
    { "version", 0, GLib.OptionFlags.NO_ARG | GLib.OptionFlags.HIDDEN,
      GLib.OptionArg.CALLBACK, (void*) option_version_cb, null, null },
    { "delete-application", 0, GLib.OptionFlags.HIDDEN, GLib.OptionArg.STRING,
      ref application_to_delete, null, null },
    { "search", 0, 0, GLib.OptionArg.STRING, ref search_term, null, null },
    { "kiosk-mode", 0, 0, GLib.OptionArg.NONE, ref kiosk_mode, null, null },
    { null }
};

private static void maximize_fd_limit () {
    /* We need a relatively high number of file descriptors per web process. The
     * default limit of 1024 will be exceeded with relatively small numbers of
     * open tabs. Let's increase as far as we can. Note this code cannot safely
     * go into WebKit because it will break applications that use select().
     *
     * https://gitlab.gnome.org/GNOME/epiphany/-/issues/2010
     */
    ProgramC.ResourceLimit limit;

    if (ProgramC.get_resource_limit (ProgramC.RLIMIT_NOFILE, out limit) == -1) {
        C.warning ("Failed to read file descriptor limit: %s", GLib.strerror (GLib.errno));
        return;
    }

    limit.rlim_cur = limit.rlim_max;
    if (ProgramC.set_resource_limit (ProgramC.RLIMIT_NOFILE, limit) == -1)
        C.warning ("Failed to set file descriptor limit: %s", GLib.strerror (GLib.errno));
}

/* Returns the exit status, or -1 if the arguments of "-remote" were accepted */
private static int translate_remote_arguments (ref string[] args) {
    if (args.length != 3) {
        print ("-remote allows exactly one argument\n");
        return 1;
    }

    int opening = args[2].index_of_char ('(');
    int closing = args[2].index_of_char (')');

    if (opening <= 0 || closing < 0 || opening + 1 >= closing) {
        print ("Invalid argument for -remote\n");
        return 1;
    }

    string command = args[2].substring (0, opening).strip ();

    /* See http://lxr.mozilla.org/seamonkey/source/xpfe/components/xremote/src/XRemoteService.cpp
     * for the commands that mozilla supports; we'll just support openURL here.
     */
    if (command.ascii_casecmp ("openURL") != 0) {
        print ("-remote command \"%s\" not supported\n", command);
        return 1;
    }

    string[] arg_list = args[2].substring (opening + 1, closing - opening - 1).strip ().split (",");
    if (arg_list.length == 0) {
        print ("Invalid argument for -remote\n");
        return 1;
    }

    /* replace arguments */
    args = { args[0], arg_list[0].strip () };

    return -1;
}

private static int run (ref string[] args) {
    GLib.DesktopAppInfo? desktop_info = null;

    if (Config.DEVELOPER_MODE != 0)
        GLib.Environment.set_variable ("GSETTINGS_SCHEMA_DIR", Config.BUILD_ROOT + "/data", false);

    GLib.Environment.set_variable ("PULSE_PROP_application.icon_name", Config.APPLICATION_ID, true);

    /* Initialize the i18n stuff */
    GLib.Intl.bindtextdomain (Config.GETTEXT_PACKAGE, Config.LOCALEDIR);
    GLib.Intl.bind_textdomain_codeset (Config.GETTEXT_PACKAGE, "UTF-8");
    GLib.Intl.textdomain (Config.GETTEXT_PACKAGE);

    /* check libxml2 API version epiphany was compiled with against the
     * version we're running with.
     */
    ProgramC.xml_check_version (ProgramC.LIBXML_VERSION);

    Ephy.debug_set_fatal_criticals ();

    /* If we're given -remote arguments, translate them */
    if (args.length >= 2 && args[1] == "-remote") {
        int status = translate_remote_arguments (ref args);
        if (status != -1)
            return status;
    }

    /* Initialize our debug helpers */
    Ephy.debug_init ();

    var option_context = new GLib.OptionContext ("");
    var option_group = new GLib.OptionGroup ("oculus-web", "Oculus Web", N_("Oculus Web options"));

    option_group.set_translation_domain (Config.GETTEXT_PACKAGE);
    option_group.add_entries (option_entries);
    option_context.set_main_group ((owned) option_group);

    try {
        option_context.parse_strv (ref args);
    } catch (GLib.OptionError error) {
        print ("Failed to parse arguments: %s\n", error.message);
        return 1;
    }

    /* Some argument sanity checks*/
    if (application_to_delete != null && args.length > 3) {
        print ("Cannot pass any other parameter when using --delete-application\n");
        return 1;
    }

    if (private_instance && application_mode) {
        print ("Cannot use --private-instance and --application-mode at the same time\n");
        return 1;
    }

    if (private_instance && profile_directory != null) {
        print ("Cannot use --private-instance and --profile at the same time\n");
        return 1;
    }

    if (automation_mode && (private_instance || incognito_mode || application_mode || profile_directory != null)) {
        print ("Cannot use --automation-mode and --private-instance, --incognito-mode, --application-mode, or --profile at the same time\n");
        return 1;
    }

    if (application_mode && profile_directory != null &&
        !GLib.FileUtils.test (profile_directory, GLib.FileTest.IS_DIR)) {
        print ("--profile must be an existing directory when --application-mode is requested\n");
        return 1;
    }

    if (application_mode && profile_directory == null) {
        if (desktop_file_basename != null) {
            if (Xdp.Portal.running_under_sandbox ()) {
                print ("In sandbox, no desktop file can be passed to --application-mode\n");
                return 1;
            } else {
                desktop_info = new GLib.DesktopAppInfo (desktop_file_basename);

                if (desktop_info != null)
                    profile_directory = Ephy.web_application_ensure_for_app_info (desktop_info);
                else
                    C.warning ("Could not instantiate GDesktopAppInfo for '%s'", desktop_file_basename);

                if (profile_directory == null) {
                    print ("Invalid desktop file passed to --application-mode\n");
                    return 1;
                }
            }
        }
    }

    if (application_mode && profile_directory == null) {
        print ("--profile must be used when --application-mode is requested without desktop file path\n");
        return 1;
    }

    if (incognito_mode && profile_directory == null)
        profile_directory = Ephy.default_profile_dir ();

    /* Required for bubblewrap sandbox. */
    Ephy.FileHelpersFlags flags = Ephy.FileHelpersFlags.ENSURE_EXISTS;

    if (incognito_mode || private_instance || application_mode || automation_mode)
        flags |= Ephy.FileHelpersFlags.PRIVATE_PROFILE;
    if (incognito_mode)
        flags |= Ephy.FileHelpersFlags.STEAL_DATA;

    /* On the first start, bring across the data of an earlier Oculus Web or of GNOME Web, and give web apps the new ID
     * (ADR 0040). It has to run before the profile folder is created and before any setting is read. */
    if (!incognito_mode && !private_instance && !automation_mode)
        Ephy.profile_utils_migrate_app_data ();

    try {
        Ephy.file_helpers_init (profile_directory, flags);
    } catch (GLib.Error error) {
        GLib.error ("Fatal initialization error: %s", error.message);
    }

    if (Ephy.settings_get (Prefs.EPHY_PREFS_SCHEMA).get_boolean (Prefs.EPHY_PREFS_START_IN_INCOGNITO_MODE) &&
        !application_mode && !open_in_new_window)
        incognito_mode = true;

    /* Run the migration in all cases, except when running a private
     *  instance without a given profile directory or running in
     *  incognito or automation mode. */
    if (!(private_instance && profile_directory == null) && !incognito_mode && !automation_mode) {
        /* If the migration fails we don't really want to continue. */
        if (!Ephy.profile_utils_do_migration (profile_directory, -1, false)) {
            print ("Failed to run the migrator process, Oculus Web will now abort.\n");
            return 1;
        }
    }

    /* Ignore arguments in automation mode */
    if (automation_mode)
        arguments = null;

    bool arbitrary_url = Ephy.settings_get (Prefs.EPHY_PREFS_LOCKDOWN_SCHEMA).get_boolean (
        Prefs.EPHY_PREFS_LOCKDOWN_ARBITRARY_URL);

    if (arguments != null && arbitrary_url) {
        print ("URL loading is locked down.\n");
        return 1;
    }

    /* convert arguments to uris or at least to utf8 */
    if (arguments != null) {
        try {
            arguments = Ephy.string_commandline_args_to_uris (arguments);
        } catch (GLib.Error error) {
            print ("Could not convert to UTF-8: %s!\n", error.message);
            return 1;
        }
    }

    /* Delete the requested web application, if any. Must happen after
     * ephy_file_helpers_init (). */
    if (application_to_delete != null) {
        Ephy.web_application_delete (application_to_delete, null);
        return 0;
    }

    /* Now create the shell */
    Ephy.EmbedShellMode mode;
    if (private_instance) {
        mode = Ephy.EmbedShellMode.PRIVATE;
    } else if (incognito_mode) {
        mode = Ephy.EmbedShellMode.INCOGNITO;
    } else if (automation_mode) {
        mode = Ephy.EmbedShellMode.AUTOMATION;
    } else if (application_mode) {
        mode = Ephy.EmbedShellMode.APPLICATION;

        if (desktop_info != null) {
            Ephy.web_application_setup_from_desktop_file (desktop_info);
            desktop_info = null;
        } else {
            Ephy.web_application_setup_from_profile_directory (profile_directory);
        }
    } else if (profile_directory != null) {
        /* This mode exists purely for letting EphyShell know it should
         * not consider this instance part of the unique application
         * represented by the BROWSER mode.
         */
        mode = Ephy.EmbedShellMode.STANDALONE;
    } else if (kiosk_mode) {
        mode = Ephy.EmbedShellMode.KIOSK;
    } else {
        mode = Ephy.EmbedShellMode.BROWSER;
    }

    if (mode == Ephy.EmbedShellMode.BROWSER || mode == Ephy.EmbedShellMode.INCOGNITO) {
        GLib.Environment.set_prgname ("oculus-web");
        GLib.Environment.set_application_name ("Oculus Web");

        Gtk.Window.set_default_icon_name (Config.APPLICATION_ID);
    }

    maximize_fd_limit ();

    Ephy.Shell._create_instance (mode);

    if (search_term != null) {
        string[] all = {};
        if (arguments != null) {
            for (int i = 0; arguments[i] != null; i++)
                all += arguments[i];
        }
        all += Ephy.embed_utils_autosearch_address (search_term);
        arguments = (owned) all;
        search_term = null;
    }

    var ctx = new Ephy.ShellStartupContext (open_in_new_window ? Ephy.StartupMode.NEW_WINDOW : Ephy.StartupMode.NEW_TAB,
                                            session_filename,
                                            arguments);
    arguments = null;

    unowned Ephy.Shell shell = Ephy.Shell.get_default ();
    shell.set_startup_context ((owned) ctx);

    GLib.Unix.signal_add (Posix.Signal.INT, () => handle_shutdown_signal (Posix.Signal.INT));
    GLib.Unix.signal_add (Posix.Signal.TERM, () => handle_shutdown_signal (Posix.Signal.TERM));

    int status = shell.run (args);
    Ephy.secret_queue_flush ();

    /* Ensure the EphyShell really gets destroyed. This should be the final reference. */
    shell.unref ();
    assert (Ephy.Shell.get_default () == null);

    return status;
}

private static int main (string[] argv) {
    string[] args = GLib.strdupv (argv);
    int status = run (ref args);

    Ephy.settings_shutdown ();
    Ephy.file_helpers_shutdown ();
    Xml.Parser.cleanup ();

    if (shutdown_signum != 0)
        Posix.raise (shutdown_signum);

    return status;
}
