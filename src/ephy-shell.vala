/*
 *  Copyright © 2000-2004 Marco Pesenti Gritti
 *  Copyright © 2003, 2004, 2006 Christian Persch
 *  Copyright © 2011 Igalia S.L.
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

/* EphyShell: the browser application. */

namespace Ephy {

/* Controls how new tabs/windows are created and handled */
[Flags]
[CCode (cprefix = "EPHY_NEW_TAB_", has_type_id = false)]
public enum NewTabFlags {
    /* Do not show the window where the new tab is attached */
    DONT_SHOW_WINDOW,
    /* Tabs */
    FIRST,
    APPEND_LAST,
    APPEND_AFTER,
    JUMP,
    PINNED
}

[CCode (cprefix = "EPHY_STARTUP_", has_type_id = false)]
public enum StartupMode {
    NEW_TAB,
    NEW_WINDOW
}

[Compact]
public class ShellStartupContext {
    public Ephy.StartupMode startup_mode;
    public string? session_filename;
    [CCode (array_length = false, array_null_terminated = true)]
    public string[]? arguments;

    public ShellStartupContext (Ephy.StartupMode startup_mode,
                                string? session_filename,
                                [CCode (array_length = false, array_null_terminated = true)] string[]? arguments) {
        this.startup_mode = startup_mode;
        this.session_filename = session_filename;
        if (arguments != null)
            this.arguments = GLib.strdupv (arguments);
    }
}

/*
 * We use these keys to conveniently fill and read from the dictionary variant
 * that is sent from the remote to the primary instance.
 */
private const int CTX_STARTUP_MODE = 0;
private const int CTX_SESSION_FILENAME = 1;
private const int CTX_ARGUMENTS = 2;

private const string STARTUP_CONTEXT_KEY = "ephy-shell-startup-context";

/* What is left to open of a call to open_uris() */
private class OpenURIsData {
    public unowned Ephy.Shell shell;
    public Ephy.Session? session;
    public unowned Ephy.Window? window;
    public string[]? uris;
    public Ephy.NewTabFlags flags;
    public unowned Ephy.Embed? previous_embed;
    public uint current_uri;
    public bool reuse_empty_tab;
    public uint source_id;

    ~OpenURIsData () {
        shell.release ();
    }
}

public sealed class Shell : Ephy.EmbedShell {
    /* globally accessible singleton */
    private static unowned Ephy.Shell? shell_instance = null;

    private Ephy.Session? session;
    private Ephy.Lockdown? lockdown;
    private Ephy.BookmarksManager? bookmarks_manager;
    private unowned GLib.NetworkMonitor? network_monitor;
    private Ephy.HistoryDialog? history_dialog;
    private Ephy.PrefsDialog? prefs_dialog;
    private Ephy.ShellStartupContext? local_startup_context;
    private Ephy.ShellStartupContext? remote_startup_context;
    private GLib.SList<uint> open_uris_idle_ids;
    private Ephy.WebApplication? webapp;

    private string? open_notification_id;
    private bool has_finished_startup;
    private bool checking_modified_forms;
    private int num_windows_with_modified_forms;

    private Gtk.CssProvider? style_provider;

    private GLib.List<unowned Ephy.Window> registered_windows; /* used for assertion only */

    construct {
        assert (shell_instance == null);
        shell_instance = this;
        add_weak_pointer ((void**) &shell_instance);
    }

    private const GLib.ActionEntry[] APP_ENTRIES = {
        { "new-window", new_window_activated },
        { "new-incognito", new_incognito_activated },
        { "import-bookmarks", import_bookmarks_activated },
        { "export-bookmarks", export_bookmarks_activated },
        { "import-passwords", import_passwords_activated },
        { "export-passwords", export_passwords_activated },
        { "history", history_activated },
        { "clear-data-view", clear_data_view_activated },
        { "preferences", preferences_activated },
        { "quit", quit_activated },
        { "show-downloads", show_downloads_activated },
        { "launch-app", launch_app_activated, "s" },
        { "close-all-tabs", close_all_tabs_activated }
    };

    private const GLib.ActionEntry[] NON_INCOGNITO_ENTRIES = {
        { "reopen-closed-tab", reopen_closed_tab_activated }
    };

    private const GLib.ActionEntry[] APP_MODE_ENTRIES = {
        { "new-window", new_window_activated },
        { "history", history_activated },
        { "clear-data-view", clear_data_view_activated },
        { "preferences", preferences_activated },
        { "quit", quit_activated },
        { "run-in-background", null, null, "false" },
        { "uninstall-web-app", uninstall_web_app_activated }
    };

    public static new unowned Ephy.Shell? get_default () {
        return shell_instance;
    }

    public static void _create_instance (Ephy.EmbedShellMode mode) {
        unowned string? id;

        assert (shell_instance == null);

        if (mode == Ephy.EmbedShellMode.APPLICATION) {
            unowned string profile_dir = Ephy.profile_dir ();

            id = Ephy.web_application_get_gapplication_id_from_profile_directory (profile_dir);
            if (id == null)
                GLib.error ("Cannot start web app instance: %s is not a valid profile directory", profile_dir);
        } else {
            id = Config.APPLICATION_ID;
        }

        var shell = GLib.Object.new (typeof (Ephy.Shell),
                                     "application-id", id,
                                     "mode", mode,
                                     "resource-base-path", "/com/oculusdesktop/web");

        /* The caller owns the instance, and releases it when the application has run */
        shell.ref ();
    }

    public override void constructed () {
        bool start_in_incognito = Ephy.settings_get (Prefs.EPHY_PREFS_SCHEMA).get_boolean (
            Prefs.EPHY_PREFS_START_IN_INCOGNITO_MODE);
        bool is_unique;

        if (mode == Ephy.EmbedShellMode.APPLICATION)
            is_unique = true;
        else if (start_in_incognito)
            is_unique = mode == Ephy.EmbedShellMode.INCOGNITO;
        else
            is_unique = mode == Ephy.EmbedShellMode.BROWSER;

        if (!is_unique)
            flags |= GLib.ApplicationFlags.NON_UNIQUE;

        /* FIXME: not sure if this is the best place to put this stuff. */
        lockdown = new Ephy.Lockdown ();

        base.constructed ();
    }

    private static void update_stylesheet_accent () {
        const string[] NAMES = { "strawberry", "orange", "banana", "lime", "mint",
                                 "blueberry", "grape", "bubblegum", "cocoa", "slate" };
        const uint32[] COLORS = { 0xc6262e, 0xf37329, 0xf9c440, 0x68b723, 0x28bca3,
                                  0x3689e6, 0xa56de2, 0xde3e80, 0x715344, 0x667885 };
        unowned string best = "blueberry";
        double best_distance = double.MAX;
        Gdk.RGBA accent = Granite.Settings.get_default ().accent_color;

        for (int i = 0; i < NAMES.length; i++) {
            double dr = accent.red * 255 - ((COLORS[i] >> 16) & 0xff);
            double dg = accent.green * 255 - ((COLORS[i] >> 8) & 0xff);
            double db = accent.blue * 255 - (COLORS[i] & 0xff);
            double distance = dr * dr + dg * dg + db * db;

            if (distance < best_distance) {
                best_distance = distance;
                best = NAMES[i];
            }
        }

        Gtk.Settings.get_default ().gtk_theme_name = "io.elementary.stylesheet.%s".printf (best);
    }

    private void set_accel (string detailed_action_name, string accel) {
        set_accels_for_action (detailed_action_name, { accel });
    }

    private static bool run_in_background_get_mapping (GLib.Value value, GLib.Variant variant, void* user_data) {
        value.set_variant (variant);
        return true;
    }

    private static GLib.Variant run_in_background_set_mapping (GLib.Value value,
                                                               GLib.VariantType expected_type,
                                                               void* user_data) {
        return new GLib.Variant.boolean (value.get_variant ().get_boolean ());
    }

    public override void startup () {
        /* Apply elementary stylesheet instead of default Adwaita stylesheet.
         * This needs to be before calling the parent startup() to work.
         */
        if (is_desktop_pantheon ())
            Granite.init ();

        base.startup ();

        if (is_desktop_pantheon ()) {
            /* If we are under Pantheon set the icon-theme and cursor-theme accordingly. */
            unowned Gtk.Settings settings = Gtk.Settings.get_default ();

            settings.gtk_icon_theme_name = "elementary";
            settings.gtk_cursor_theme_name = "elementary";

            /* The elementary stylesheet styles the libadwaita widgets; use the variant that matches the system
             * accent colour */
            update_stylesheet_accent ();
            Granite.Settings.get_default ().notify["accent-color"].connect (() => update_stylesheet_accent ());

            style_provider = new Gtk.CssProvider ();
            /* The resources are part of the browser's binary, so the tests do not have them */
            try {
                size_t size;
                uint32 resource_flags;

                GLib.resources_get_info ("/com/oculusdesktop/web/style-elementary.css",
                                         GLib.ResourceLookupFlags.NONE, out size, out resource_flags);
                style_provider.load_from_resource ("/com/oculusdesktop/web/style-elementary.css");
            } catch (GLib.Error error) {
            }

            C.add_css_provider (Gdk.Display.get_default (), style_provider,
                                                       Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION);
        }

        /* We're not remoting; start our services */

        if (mode != Ephy.EmbedShellMode.APPLICATION) {
            add_action_entries (APP_ENTRIES, this);

            if (mode != Ephy.EmbedShellMode.INCOGNITO && mode != Ephy.EmbedShellMode.AUTOMATION) {
                add_action_entries (NON_INCOGNITO_ENTRIES, this);
                get_session ().bind_property ("can-undo-tab-closed", lookup_action ("reopen-closed-tab"),
                                              "enabled", GLib.BindingFlags.SYNC_CREATE);
            }

            /* Actions that are disabled in app mode */
            set_accel ("app.new-incognito", "<Primary><Shift>n");
            set_accel ("app.reopen-closed-tab", "<Primary><Shift>t");
            set_accel ("app.import-bookmarks", "<Primary><Shift>m");
            set_accel ("app.export-bookmarks", "<Primary><Shift>x");
        } else {
            webapp = Ephy.web_application_for_profile_directory (Ephy.profile_dir (),
                                                                 Ephy.WebAppNeedTmpIcon.NO_TMP_ICON);

            add_action_entries (APP_MODE_ENTRIES, this);

            var shortcuts = lookup_action ("shortcuts") as GLib.SimpleAction;
            if (shortcuts != null)
                shortcuts.set_enabled (false);

            Ephy.settings_get (Prefs.EPHY_PREFS_WEB_APP_SCHEMA).bind_with_mapping (
                Prefs.EPHY_PREFS_WEB_APP_RUN_IN_BACKGROUND,
                lookup_action ("run-in-background"),
                "state",
                GLib.SettingsBindFlags.DEFAULT,
                run_in_background_get_mapping,
                run_in_background_set_mapping,
                this,
                null);
        }

        /* Actions that are available in both app mode and browser mode */
        set_accel ("app.new-window", "<Primary>n");
        set_accel ("app.history", "<Primary>h");
        set_accel ("app.clear-data-view", "<Primary><Shift>Delete");
        set_accel ("app.preferences", "<Primary>comma");
        set_accel ("app.quit", "<Primary>q");

        unowned Ephy.DownloadsManager downloads_manager = get_downloads_manager ();
        downloads_manager.download_completed.connect (background_download_ended_cb);
        downloads_manager.download_failed.connect (background_download_ended_cb);
    }

    private void background_download_ended_cb (Ephy.Download download) {
        quit_if_downloads_done ();
    }

    /* Windows closed while downloads were running stay hidden until the downloads end */

    internal bool has_background_windows () {
        foreach (unowned Gtk.Window window in get_windows ()) {
            unowned Ephy.Window? ephy_window = window as Ephy.Window;
            if (ephy_window != null && ephy_window.in_background)
                return true;
        }

        return false;
    }

    internal void restore_background_windows () {
        foreach (unowned Gtk.Window window in get_windows ()) {
            unowned Ephy.Window? ephy_window = window as Ephy.Window;
            if (ephy_window != null && ephy_window.in_background) {
                /* A Ctrl+Q that hid the windows is over */
                checking_modified_forms = false;
                ephy_window.in_background = false;
                ephy_window.visible = true;
            }
        }
    }

    internal void quit_if_downloads_done () {
        if (get_downloads_manager ().has_active_downloads () || !has_background_windows ())
            return;

        foreach (unowned Gtk.Window window in get_windows ()) {
            unowned Ephy.Window? ephy_window = window as Ephy.Window;
            if (ephy_window != null && !ephy_window.in_background)
                return;
        }

        unowned Ephy.Session? session = get_session ();
        if (session != null)
            session.close ();

        checking_modified_forms = false;

        GLib.List<unowned Gtk.Window> windows = get_windows ().copy ();
        foreach (unowned Gtk.Window window in windows) {
            if (window is Ephy.Window)
                window.destroy ();
        }

        quit ();
    }

    /* Actions */

    private void new_window_activated (GLib.SimpleAction action, GLib.Variant? parameter) {
        window_cmd_new_window (null, null, null);
    }

    private void new_incognito_activated (GLib.SimpleAction action, GLib.Variant? parameter) {
        window_cmd_new_incognito_window (null, null, null);
    }

    private void reopen_closed_tab_activated (GLib.SimpleAction action, GLib.Variant? parameter) {
        window_cmd_reopen_closed_tab (null, null, null);
    }

    private void import_bookmarks_activated (GLib.SimpleAction action, GLib.Variant? parameter) {
        window_cmd_import_bookmarks (null, null, get_active_window ());
    }

    private void export_bookmarks_activated (GLib.SimpleAction action, GLib.Variant? parameter) {
        window_cmd_export_bookmarks (null, null, get_active_window ());
    }

    private void import_passwords_activated (GLib.SimpleAction action, GLib.Variant? parameter) {
        window_cmd_import_passwords (null, null, get_active_window ());
    }

    private void export_passwords_activated (GLib.SimpleAction action, GLib.Variant? parameter) {
        window_cmd_export_passwords (null, null, get_active_window ());
    }

    private void history_activated (GLib.SimpleAction action, GLib.Variant? parameter) {
        window_cmd_show_history (null, null, get_active_window ());
    }

    private void clear_data_view_activated (GLib.SimpleAction action, GLib.Variant? parameter) {
        window_cmd_show_clear_data_view (null, null, get_active_window ());
    }

    private void preferences_activated (GLib.SimpleAction action, GLib.Variant? parameter) {
        window_cmd_show_preferences (null, null, get_active_window ());
    }

    private void quit_activated (GLib.SimpleAction action, GLib.Variant? parameter) {
        window_cmd_quit (null, null, null);
    }

    private void show_downloads_activated (GLib.SimpleAction action, GLib.Variant? parameter) {
        unowned Ephy.DownloadsManager manager = get_downloads_manager ();
        unowned Gtk.Window window = get_active_window ();

        withdraw_open_notification ();

        window.visible = true;
        manager.show_downloads ();
    }

    private void launch_app_activated (GLib.SimpleAction action, GLib.Variant? parameter) {
        Ephy.web_application_launch (parameter.get_string ());
    }

    private void close_all_tabs_activated (GLib.SimpleAction action, GLib.Variant? parameter) {
        window_cmd_close_all_tabs (null, null, get_active_window ());
    }

    private void uninstall_web_app_activated (GLib.SimpleAction action, GLib.Variant? parameter) {
        var dialog = Ephy.message_dialog_new (get_active_window (), _("Uninstall Web App?"),
                                              _("This web appʼs data will be permanently deleted"), "dialog-warning");

        Ephy.message_dialog_add_button (dialog, _("_Cancel"), Response.CANCEL);
        Ephy.message_dialog_add_button (dialog, _("_Uninstall"), Response.ACCEPT, "destructive-action");

        dialog.response.connect (uninstall_web_app_response);
        Ephy.message_dialog_present (dialog, Response.CANCEL, true);
    }

    private static void uninstall_web_app_response (Gtk.Dialog dialog, int response) {
        if (response != Response.ACCEPT)
            return;

        unowned Ephy.Shell shell = Ephy.Shell.get_default ();
        unowned Ephy.WebApplication web_app = shell.get_webapp ();

        Ephy.web_application_delete (web_app.id, null);
        shell.try_quit ();
    }

    /* Startup */

    private void startup_continue (Ephy.ShellStartupContext ctx) {
        unowned Ephy.Session? session = get_session ();
        bool new_window_option = ctx.startup_mode == Ephy.StartupMode.NEW_WINDOW;
        unowned Gtk.Window? active_window = get_active_window ();

        if (ctx.session_filename != null) {
            assert (session != null);
            session.load.begin (ctx.session_filename, null);
        } else if (new_window_option && remote_startup_context != null) {
            if (ctx.arguments != null) {
                open_uris (ctx.arguments, ctx.startup_mode);
            } else {
                /* If there are no URLs passed in arguments but the --new-window option
                 * has been used, then open the homepage */
                string[] default_uris = {
                    Ephy.settings_get (Prefs.EPHY_PREFS_SCHEMA).get_string (Prefs.EPHY_PREFS_HOMEPAGE_URL)
                };
                open_uris (default_uris, ctx.startup_mode);
            }
        } else if (active_window != null && (ctx.arguments == null || mode == Ephy.EmbedShellMode.APPLICATION)) {
            /* If the application already has an active window and:
             *   Option 1: the --new-window option was not passed
             *   Option 2: mode is application
             * then we should just present it.
             * This can happen for example if the user starts a long download and then
             * closes the browser or the web app is running in background.
             * The window will still remain active and presenting it will have a
             * session-resumed feel for the user. */
            active_window.present ();
        } else if (ctx.arguments != null || session == null) {
            /* Don't queue any window openings if no extra arguments given,
             * since session autoresume will open one for us. */
            open_uris (ctx.arguments, ctx.startup_mode);
        } else if (get_n_windows () == 0) {
            var window = new Ephy.Window ();
            ((Ephy.Link) window).open (null, null, Ephy.LinkFlags.HOME_PAGE);
        }

        if (mode == Ephy.EmbedShellMode.KIOSK && active_window != null)
            active_window.fullscreen ();

        has_finished_startup = true;
    }

    private static unowned Gtk.Widget create_web_view_for_automation_cb () {
        unowned Ephy.Shell shell = Ephy.Shell.get_default ();
        unowned Ephy.Window window = (Ephy.Window) shell.get_active_window ();
        unowned Ephy.Embed? embed = window.active_child;

        if (embed != null) {
            unowned Ephy.WebView web_view = embed.web_view;

            if (window.get_n_children () == 1 &&
                web_view.get_visit_type () == Ephy.HistoryPageVisitType.HOMEPAGE) {
                embed.grab_focus ();
                return web_view;
            }
        }

        unowned Ephy.Embed new_embed = shell.new_tab (window, null, Ephy.NewTabFlags.JUMP);
        new_embed.grab_focus ();
        return new_embed.web_view;
    }

    private static void automation_started_cb (WebKit.WebContext web_context, WebKit.AutomationSession automation) {
        var info = new WebKit.ApplicationInfo ();

        info.set_name ("OculusWeb");
        info.set_version (Config.EPHY_MAJOR_VERSION, Config.EPHY_MINOR_VERSION, Config.EPHY_MICRO_VERSION);
        automation.set_application_info (info);

        ToolbarC.signal_connect (automation, "create-web-view", (GLib.Callback) create_web_view_for_automation_cb, null);
    }

    private void portal_check () {
        if (get_net_monitor ().get_connectivity () == GLib.NetworkConnectivity.PORTAL) {
            unowned Gtk.Window? window = get_active_window ();

            if (window != null) {
                ((Ephy.Link) window).open ("http://nmcheck.gnome.org/", null,
                                               Ephy.LinkFlags.NEW_TAB | Ephy.LinkFlags.JUMP_TO);
            }
        }
    }

    private void connectivity_changed (GLib.Object monitor, GLib.ParamSpec pspec) {
        portal_check ();
    }

    public override void activate () {
        if (!is_desktop_gnome () && !is_desktop_pantheon ()) {
            get_net_monitor ().notify["connectivity"].connect (connectivity_changed);
            portal_check ();
        }

        if (mode == Ephy.EmbedShellMode.AUTOMATION)
            get_web_context ().automation_started.connect (automation_started_cb);

        withdraw_open_notification ();

        if (remote_startup_context == null) {
            unowned Ephy.Session? session = get_session ();

            /* We are activating the primary instance for the first time. If we
             * have a saved session, resume it first, then run any startup
             * commands. Otherwise, run them now.
             */
            if (session != null) {
                unowned Ephy.ShellStartupContext ctx = local_startup_context;

                session.resume.begin (null, (object, result) => {
                    try {
                        ((Ephy.Session) object).resume.end (result);
                    } catch (GLib.Error error) {
                    }
                    Ephy.Shell.get_default ().startup_continue (ctx);
                });
            } else {
                startup_continue (local_startup_context);
            }
        } else {
            /* We are activating the primary instance in response to the launch
             * of a secondary instance. Execute the commands immediately. We
             * have to be careful because if we don't handle the commands
             * immediately, the remote startup context could be invalidated by
             * the launch of another remote instance.
             */
            startup_continue (remote_startup_context);
            remote_startup_context = null;
        }
    }

    public override void add_platform_data (GLib.VariantBuilder builder) {
        base.add_platform_data (builder);

        if (!get_is_remote ())
            return;

        /*
         * We create an array variant that contains only the elements in
         * ctx that are non-NULL.
         */
        assert (local_startup_context != null);
        unowned Ephy.ShellStartupContext ctx = local_startup_context;
        if (ctx.startup_mode == 0 && ctx.session_filename == null && ctx.arguments == null)
            return;

        var ctx_builder = new GLib.VariantBuilder (GLib.VariantType.ARRAY);
        if (ctx.startup_mode != 0)
            ctx_builder.add ("{iv}", CTX_STARTUP_MODE, new GLib.Variant.byte ((uint8) ctx.startup_mode));

        if (ctx.session_filename != null)
            ctx_builder.add ("{iv}", CTX_SESSION_FILENAME, new GLib.Variant.string (ctx.session_filename));

        /*
         * If there are no URIs specified, pass an empty string, so that
         * the primary instance opens a new window.
         */
        if (ctx.arguments != null) {
            ctx_builder.add ("{iv}", CTX_ARGUMENTS,
                             new GLib.Variant.strv (ctx.arguments[0:GLib.strv_length (ctx.arguments)]));
        }

        builder.add ("{sv}", STARTUP_CONTEXT_KEY, ctx_builder.end ());
    }

    public override void before_emit (GLib.Variant platform_data) {
        Ephy.ShellStartupContext? ctx = null;
        GLib.Variant? value = platform_data.lookup_value (STARTUP_CONTEXT_KEY, null);

        if (value != null) {
            /*
             * Iterate over the startup context variant and fill the members
             * that were wired. Everything else is just NULL.
             */
            ctx = new Ephy.ShellStartupContext (Ephy.StartupMode.NEW_TAB, null, null);

            foreach (GLib.Variant entry in value) {
                int key = entry.get_child_value (0).get_int32 ();
                GLib.Variant ctx_value = entry.get_child_value (1).get_variant ();

                switch (key) {
                    case CTX_STARTUP_MODE:
                        ctx.startup_mode = (Ephy.StartupMode) ctx_value.get_byte ();
                        break;
                    case CTX_SESSION_FILENAME:
                        ctx.session_filename = ctx_value.get_string ();
                        break;
                    case CTX_ARGUMENTS:
                        ctx.arguments = ctx_value.dup_strv ();
                        break;
                    default:
                        assert_not_reached ();
                }
            }
        }

        /* We have already processed and discarded any previous remote startup contexts. */
        assert (remote_startup_context == null);
        remote_startup_context = (owned) ctx;

        base.before_emit (platform_data);
    }

    /* Static: a closure made in a method would keep the shell alive */
    private static void arm_die_timeout () {
        GLib.Timeout.add_seconds (30, () => {
            GLib.error ("One or more EphyWindow objects are still alive long after Oculus Web shutdown was requested. This is a bug.");
        });
    }

    public override void shutdown () {
        /* Refusing to shut down when requested is perhaps controversial, but it's
         * important to ensure that no EphyWindows are leaked, so let's just keep
         * going if any windows are still outstanding. This probably means some async
         * operation has a ref on the window.
         *
         * Why is it important to ensure windows are not leaked when shutting down?
         * It's probably not. But it *is* important to ensure windows are not leaked
         * in general, and this is a good way to do that. Example motivating bug:
         * https://gitlab.gnome.org/GNOME/epiphany/-/issues/2130
         *
         * If you are debugging a crash here, it probably means something is
         * waiting for something else somewhere. Sometimes this could indicate that
         * the web process is broken and unable to process messages or run JavaScript.
         * Good luck.
         */
        arm_die_timeout ();
        while (registered_windows != null)
            GLib.MainContext.default ().iteration (true);

        base.shutdown ();
    }

    public void register_window (Ephy.Window window) {
        registered_windows.prepend (window);
    }

    public void unregister_window (Ephy.Window window) {
        registered_windows.remove (window);
    }

    public override void dispose () {
        GLib.debug ("EphyShell disposing");

        history_dialog = null;
        session = null;
        lockdown = null;
        prefs_dialog = null;
        network_monitor = null;
        bookmarks_manager = null;
        webapp = null;

        withdraw_open_notification ();

        /* Removing a source frees its data, which releases the hold it had on the application */
        foreach (uint id in open_uris_idle_ids)
            GLib.Source.remove (id);
        open_uris_idle_ids = null;

        style_provider = null;

        base.dispose ();
    }

    /* Tabs */

    private static void notification_view_clicked (WebKit.WebView notification_view) {
        foreach (unowned Gtk.Window window in Ephy.Shell.get_default ().get_windows ()) {
            unowned Ephy.TabView tab_view = ((Ephy.Window) window).get_tab_view ();
            int n_pages = tab_view.n_pages;

            for (int i = 0; i < n_pages; i++) {
                unowned Ephy.Embed embed = (Ephy.Embed) tab_view.get_nth_page (i);

                if (embed.web_view == notification_view) {
                    tab_view.select_page (embed);
                    window.present ();
                    return;
                }
            }
        }
    }

    private static void watch_notification (WebKit.Notification notification, WebKit.WebView web_view) {
        var view = new NotificationView (web_view);

        notification.clicked.connect (() => {
            WebKit.WebView? notification_view = view.get_web_view ();

            if (notification_view != null)
                notification_view_clicked (notification_view);
        });
    }

    private static bool show_notification_cb (WebKit.WebView web_view, WebKit.Notification notification) {
        watch_notification (notification, web_view);

        return false;
    }

    /* Create a new tab, and the parent window when necessary */
    public unowned Ephy.Embed new_tab_full (string? title,
                                            WebKit.WebView? related_view,
                                            Ephy.Window? window,
                                            Ephy.Embed? previous_embed,
                                            Ephy.NewTabFlags flags) {
        unowned Gtk.Widget web_view;
        bool jump_to = Ephy.NewTabFlags.JUMP in flags;
        bool pinned = Ephy.NewTabFlags.PINNED in flags;
        int position = -1;
        unowned Ephy.Embed? parent = null;
        unowned Ephy.Window? target = window;

        if (target == null)
            target = (Ephy.Window) get_active_window ();

        GLib.debug ("Opening new tab window %p parent-embed %p jump-to:%s",
                    target, previous_embed, jump_to ? "t" : "f");

        if (Ephy.NewTabFlags.APPEND_AFTER in flags) {
            if (previous_embed != null)
                parent = previous_embed;
            else
                C.warning ("Requested to append new tab after parent, but 'previous_embed' was NULL");
        }

        if (Ephy.NewTabFlags.FIRST in flags)
            position = 0;

        if (related_view != null)
            web_view = Ephy.WebView.new_view_with_related_view (related_view);
        else
            web_view = Ephy.WebView.new_view ();

        ((WebKit.WebView) web_view).show_notification.connect (show_notification_cb);

        /* Floating, until the window takes it */
        unowned Ephy.Embed embed = (Ephy.Embed) EmbedC.object_new (
            typeof (Ephy.Embed),
            "web-view", web_view,
            "title", title,
            "progress-bar-enabled", mode == Ephy.EmbedShellMode.APPLICATION,
            null);
        target.add_child (embed, parent, position, jump_to, pinned);

        if (!(Ephy.NewTabFlags.DONT_SHOW_WINDOW in flags) && mode != Ephy.EmbedShellMode.TEST)
            target.visible = true;

        if (has_finished_startup && !jump_to)
            target.switch_to_new_tab_toast (embed);

        return embed;
    }

    public unowned Ephy.Embed new_tab (Ephy.Window? parent_window,
                                       Ephy.Embed? previous_embed,
                                       Ephy.NewTabFlags flags) {
        return new_tab_full (null, null, parent_window, previous_embed, flags);
    }

    /* Objects the shell owns */

    public unowned Ephy.Session? get_session () {
        if (mode == Ephy.EmbedShellMode.APPLICATION || mode == Ephy.EmbedShellMode.INCOGNITO ||
            mode == Ephy.EmbedShellMode.AUTOMATION)
            return null;

        if (session == null)
            session = new Ephy.Session ();

        return session;
    }

    public unowned Ephy.BookmarksManager get_bookmarks_manager () {
        if (bookmarks_manager == null)
            bookmarks_manager = new Ephy.BookmarksManager ();

        return bookmarks_manager;
    }

    public unowned GLib.NetworkMonitor get_net_monitor () {
        if (network_monitor == null)
            network_monitor = GLib.NetworkMonitor.get_default ();

        return network_monitor;
    }

    private void history_dialog_closed () {
        history_dialog = null;
    }

    public unowned Ephy.HistoryDialog get_history_dialog () {
        if (history_dialog == null) {
            unowned Ephy.HistoryService service = Ephy.EmbedShell.get_default ().get_global_history_service ();

            history_dialog = (Ephy.HistoryDialog) Ephy.HistoryDialog.create (service);
            history_dialog.closed.connect (history_dialog_closed);
        }

        return history_dialog;
    }

    private void prefs_dialog_closed () {
        prefs_dialog = null;
    }

    public unowned Ephy.PrefsDialog get_prefs_dialog () {
        if (prefs_dialog == null) {
            prefs_dialog = (Ephy.PrefsDialog) GLib.Object.new (typeof (Ephy.PrefsDialog));
            prefs_dialog.closed.connect (prefs_dialog_closed);
        }

        return prefs_dialog;
    }

    /* Takes the context that is used during activation of a new instance */
    public void set_startup_context (owned Ephy.ShellStartupContext ctx) {
        assert (local_startup_context == null);

        local_startup_context = (owned) ctx;
    }

    /* Closing */

    public bool get_checking_modified_forms () {
        return checking_modified_forms;
    }

    public void set_checking_modified_forms (bool is_checking) {
        checking_modified_forms = is_checking;
    }

    private void finish_closing_after_modified_forms_check () {
        unowned GLib.List<Gtk.Window> windows = get_windows ();
        unowned Ephy.Session? session = get_session ();

        if (session != null)
            session.close ();

        checking_modified_forms = false;
        while (windows != null) {
            unowned Ephy.Window window = (Ephy.Window) windows.data;

            windows = windows.next;
            window.handle_quit_with_modified_forms ();
        }
        quit ();
    }

    public int get_num_windows_with_modified_forms () {
        return num_windows_with_modified_forms;
    }

    public void set_num_windows_with_modified_forms (int windows) {
        num_windows_with_modified_forms = windows;

        if (num_windows_with_modified_forms == 0 && checking_modified_forms)
            finish_closing_after_modified_forms_check ();
    }

    public uint get_n_windows () {
        return get_windows ().length ();
    }

    private void withdraw_open_notification () {
        if (open_notification_id != null) {
            withdraw_notification (open_notification_id);
            open_notification_id = null;
        }
    }

    public bool close_all_windows () {
        bool retval = true;
        unowned Ephy.Session? session = get_session ();
        unowned GLib.List<Gtk.Window> windows = get_windows ();

        checking_modified_forms = true;
        num_windows_with_modified_forms = (int) get_n_windows ();
        while (windows != null) {
            unowned Ephy.Window window = (Ephy.Window) windows.data;

            windows = windows.next;

            /* Check if the window already has modified forms. This prevents
             * showing the modified forms dialog multiple times, which could happen
             * if the user attempts to quit multiple times.
             */
            if (window.get_has_modified_forms () != 0) {
                retval = false;
                continue;
            }

            if (!window.can_close ())
                retval = false;
            else
                num_windows_with_modified_forms--;
        }

        withdraw_open_notification ();

        if (retval) {
            if (session != null)
                session.close ();

            windows = get_windows ();
            while (windows != null) {
                unowned Ephy.Window window = (Ephy.Window) windows.data;

                windows = windows.next;
                /* The last window may hide itself for the downloads instead */
                if (!window.try_close ())
                    retval = false;
            }
        }

        return retval;
    }

    public void try_quit () {
        if (close_all_windows ())
            quit ();
    }

    /* Opening URIs */

    private OpenURIsData open_uris_data_new ([CCode (array_length = false, array_null_terminated = true)] string[]? uris,
                                             Ephy.StartupMode startup_mode) {
        var data = new OpenURIsData ();
        data.shell = this;
        data.session = get_session ();
        if (uris != null)
            data.uris = GLib.strdupv (uris);

        bool fullscreen_lockdown =
            Ephy.settings_get (Prefs.EPHY_PREFS_LOCKDOWN_SCHEMA).get_boolean (Prefs.EPHY_PREFS_LOCKDOWN_FULLSCREEN) ||
            mode == Ephy.EmbedShellMode.KIOSK;

        data.flags |= Ephy.NewTabFlags.JUMP;

        if (startup_mode == Ephy.StartupMode.NEW_WINDOW && !fullscreen_lockdown) {
            var window = new Ephy.Window ();
            data.window = window;
        } else {
            data.window = (Ephy.Window?) get_active_window ();
            data.reuse_empty_tab = true;

            if (data.window != null && !fullscreen_lockdown &&
                data.window.is_fullscreen () && !data.window.is_fully_fullscreen ())
                data.window.unfullscreen ();
        }

        hold ();

        return data;
    }

    private bool open_uris_idle (OpenURIsData data) {
        unowned Ephy.Embed? embed = null;
        Ephy.NewTabFlags page_flags = 0;
        bool reusing_empty_tab = false;

        if (data.window == null) {
            var window = new Ephy.Window ();
            data.window = window;
        } else if (data.previous_embed != null) {
            page_flags |= Ephy.NewTabFlags.APPEND_AFTER;
        } else if (data.reuse_empty_tab) {
            embed = data.window.active_child;
            /* Only load a new page in this embed if it was showing or loading the homepage */
            if (embed != null) {
                unowned Ephy.WebView view = embed.web_view;

                if (view.get_visit_type () == Ephy.HistoryPageVisitType.HOMEPAGE ||
                    view.is_overview () ||
                    view.is_newtab () ||
                    view.is_blank)
                    reusing_empty_tab = true;
            }
        }

        unowned string? url = data.uris != null ? data.uris[data.current_uri] : null;
        if (!reusing_empty_tab) {
            embed = new_tab_full (null, null, data.window, data.previous_embed, data.flags | page_flags);
        }

        if (url != null && url != "" && Ephy.embed_utils_address_is_valid (url)) {
            embed.web_view.load_url (url);

            /* When reusing an empty tab, the focus is in the location entry */
            if (reusing_empty_tab || Ephy.NewTabFlags.JUMP in data.flags)
                embed.grab_focus ();

            if (Ephy.NewTabFlags.JUMP in data.flags && mode != Ephy.EmbedShellMode.TEST)
                data.window.present ();
        } else {
            embed.web_view.load_new_tab_page ();
            if (Ephy.NewTabFlags.JUMP in data.flags)
                data.window.focus_location_entry ();
        }

        /* Set address from the very beginning. Looks odd in app mode if it appears later on. */
        unowned Ephy.HeaderBar header_bar = (Ephy.HeaderBar) data.window.get_header_bar ();
        header_bar.get_title_widget ().address = url;

        data.current_uri++;
        data.previous_embed = embed;

        bool more = data.uris != null && data.uris[data.current_uri] != null;
        if (!more)
            open_uris_idle_ids.remove (data.source_id);

        return more;
    }

    /* A pending idle holds the application, not a reference on the shell */
    private static uint add_open_uris_idle (OpenURIsData data) {
        return GLib.Idle.add (() => data.shell.open_uris_idle (data));
    }

    public void open_uris ([CCode (array_length = false, array_null_terminated = true, type = "const char**")] string[]? uris,
                           Ephy.StartupMode startup_mode) {
        var data = open_uris_data_new (uris, startup_mode);

        data.source_id = add_open_uris_idle (data);

        open_uris_idle_ids.prepend (data.source_id);
    }

    public void send_shell_notification (string id, GLib.Notification notification) {
        withdraw_open_notification ();

        open_notification_id = id;
        send_notification (id, notification);
    }

    public bool startup_finished () {
        return has_finished_startup;
    }

    public unowned Ephy.WebView? get_web_view (uint64 id) {
        foreach (unowned Gtk.Window window in get_windows ()) {
            unowned Ephy.TabView tab_view = ((Ephy.Window) window).get_tab_view ();

            for (int i = 0; i < tab_view.n_pages; i++) {
                unowned Ephy.WebView web_view = ((Ephy.Embed) tab_view.get_nth_page (i)).web_view;

                if (web_view.get_uid () == id)
                    return web_view;
            }
        }

        return null;
    }

    public unowned Ephy.WebView? get_active_web_view () {
        unowned Gtk.Window? window = get_active_window ();

        if (window == null)
            return null;

        return ((Ephy.Embed) ((Ephy.Window) window).get_tab_view ().get_selected_page ()).web_view;
    }

    public unowned Ephy.WebApplication? get_webapp () {
        return webapp;
    }

    public void resync_title_boxes (string? title, string? address) {
        assert (mode == Ephy.EmbedShellMode.APPLICATION);

        foreach (unowned Gtk.Window window in get_windows ()) {
            unowned Ephy.HeaderBar header_bar = (Ephy.HeaderBar) ((Ephy.Window) window).get_header_bar ();
            var title_box = header_bar.get_title_widget () as Ephy.TitleBox;
            assert (title_box != null);

            title_box.reset (title, address);
            window.title = title;
        }
    }
}

/* The view a web notification came from, without keeping it alive */
private class NotificationView {
    private GLib.WeakRef view;

    public NotificationView (WebKit.WebView web_view) {
        view = GLib.WeakRef (web_view);
    }

    public WebKit.WebView? get_web_view () {
        return (WebKit.WebView?) view.get ();
    }
}

}
