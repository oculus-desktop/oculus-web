/*
 *  Copyright © 2000, 2001, 2002, 2003, 2004 Marco Pesenti Gritti
 *  Copyright © 2003, 2004 Christian Persch
 *  Copyright © 2011 Igalia S.L.
 *  Copyright © 2016 Iulian-Gabriel Radu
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

/* EphyWindow: the browser's main window. */

/* Vala registers this as the flags type EphyWindowChrome. */
[Flags]
public enum Ephy.WindowChrome {
    HEADER_BAR,
    MENU,
    LOCATION,
    TABSBAR,
    BOOKMARKS
}

namespace Ephy {

private const Ephy.WindowChrome WINDOW_CHROME_ALL = Ephy.WindowChrome.HEADER_BAR | Ephy.WindowChrome.MENU
                                                    | Ephy.WindowChrome.LOCATION | Ephy.WindowChrome.TABSBAR
                                                    | Ephy.WindowChrome.BOOKMARKS;

/* Make sure not to overlap with the one in ephy-lockdown.vala (1 << 8) */
private const uint SENS_FLAG_CHROME = 1 << 0;
private const uint SENS_FLAG_CONTEXT = 1 << 1;
private const uint SENS_FLAG_DOCUMENT = 1 << 2;
private const uint SENS_FLAG_LOADING = 1 << 3;
private const uint SENS_FLAG_IS_BLANK = 1 << 5;
private const uint SENS_FLAG_IS_INTERNAL_PAGE = 1 << 6;
private const uint SENS_FLAG_IS_OVERVIEW = 1 << 7;
private const uint SENS_FLAG_IS_SIDEBAR = 1 << 9;

private const int MAX_SPELL_CHECK_GUESSES = 4;

private const string[] SUPPORTED_MIME_TYPES = {
    "x-scheme-handler/http",
    "x-scheme-handler/https",
    "text/html",
    "application/xhtml+xml"
};

[CCode (has_target = false)]
private delegate void WindowActionFunc (GLib.SimpleAction action, GLib.Variant? parameter, void* user_data);

private struct WindowActionEntry {
    unowned string name;
    WindowActionFunc? activate;
    unowned string? parameter_type;
    unowned string? state;
    WindowActionFunc? change_state;
}

private class VerifyUrlData {
    public WebKit.WebView web_view;
    public WebKit.PolicyDecision decision;
    public WebKit.PolicyDecisionType decision_type;
}

private class ModifiedFormsData {
    public unowned Ephy.Window window;
    public uint embeds_to_check;
    public GLib.List<unowned Ephy.Embed> modified_embeds;
}

public sealed class Window : Adw.ApplicationWindow, Ephy.EmbedContainer, Ephy.Link {
    private static uint64 window_uid = 1;

    private unowned Adw.TabOverview overview;
    private unowned Ephy.FullscreenBox fullscreen_box;
    private unowned Ephy.HeaderBar header_bar;
    private unowned Ephy.TabView tab_view;
    private unowned Adw.TabBar tab_bar;
    private unowned Gtk.Revealer action_bar_revealer;
    private unowned Ephy.ActionBar action_bar;
    private unowned Adw.OverlaySplitView overlay_split_view;
    private unowned Ephy.BookmarksDialog bookmarks_dialog;
    private unowned Adw.ToastOverlay toast_overlay;
    private unowned Adw.Bin header_bin_top;
    private unowned Adw.Bin header_bin_bottom;
    private unowned Gtk.ShortcutController bubble_shortcut_controller;

    private GLib.HashTable<string, string>? action_labels;
    private GLib.HashTable<string, GLib.SimpleActionGroup>? action_groups;
    private unowned Ephy.Embed? active_embed;
    private GLib.WeakRef previous_embed;
    private Ephy.WindowChrome _chrome;
    private WebKit.HitTestResult? context_event;
    private WebKit.HitTestResult? hit_test_result;
    private uint idle_worker;
    private Ephy.LocationController? location_controller;
    private Ephy.MouseGestureController? mouse_gesture_controller;
    private Ephy.AdaptiveMode _adaptive_mode;
    private bool show_fullscreen_header_bar_flag;
    private uint64 uid;
    private unowned Gtk.Widget? switch_to_tab;
    private unowned Adw.Toast? switch_toast;
    private unowned Adw.Toast? download_start_toast;
    private GLib.Cancellable? cancellable;
    private GLib.ListModel? search_engine_model;
    private GLib.List<VerifyUrlData> pending_decisions;
    private ulong filters_initialized_id;

    private int current_width;
    private int current_height;

    private bool has_default_size;
    private bool maximized_state;
    private bool fullscreen_state;
    private bool closing;
    private bool _is_popup;
    private bool updating_address;
    private bool force_close;
    private bool checking_modified_forms;
    private bool checking_tab_modified_forms;
    private bool has_modified_forms;
    private bool confirmed_close_with_multiple_tabs;
    /* Hidden because it was closed while downloads were running, until the shell shows it again or quits */
    internal bool in_background;
    private bool present_on_insert;
    private bool go_to_previous_tab;

    class construct {
        set_template_from_resource ("/com/oculusdesktop/web/gtk/window.ui");

        bind_template_child_full ("overlay_split_view", false, 0);
        bind_template_child_full ("overview", false, 0);
        bind_template_child_full ("fullscreen_box", false, 0);
        bind_template_child_full ("header_bin_top", false, 0);
        bind_template_child_full ("header_bin_bottom", false, 0);
        bind_template_child_full ("header_bar", false, 0);
        bind_template_child_full ("tab_bar", false, 0);
        bind_template_child_full ("toast_overlay", false, 0);
        bind_template_child_full ("tab_view", false, 0);
        bind_template_child_full ("action_bar_revealer", false, 0);
        bind_template_child_full ("action_bar", false, 0);
        bind_template_child_full ("bookmarks_dialog", false, 0);
        bind_template_child_full ("bubble_shortcut_controller", false, 0);

        bind_template_callback_full ("notify_fullscreen_cb", (GLib.Callback) notify_fullscreen_cb);
        bind_template_callback_full ("show_sidebar_cb", (GLib.Callback) show_sidebar_cb);
        bind_template_callback_full ("notify_overview_open_cb", (GLib.Callback) notify_overview_open_cb);
        bind_template_callback_full ("create_tab_cb", (GLib.Callback) create_tab_cb);
        bind_template_callback_full ("pan_cb", (GLib.Callback) pan_cb);
        bind_template_callback_full ("scroll_cb", (GLib.Callback) scroll_cb);
    }

    construct {
        previous_embed = GLib.WeakRef (null);
        cancellable = null;

        init_template ();

        ((Gtk.Widget) this).realize.connect_after (realized);
        ((Gtk.Widget) this).unrealize.connect (unrealizing);

        overlay_split_view = (Adw.OverlaySplitView) get_template_child (typeof (Window), "overlay_split_view");
        overview = (Adw.TabOverview) get_template_child (typeof (Window), "overview");
        fullscreen_box = (Ephy.FullscreenBox) get_template_child (typeof (Window), "fullscreen_box");
        header_bin_top = (Adw.Bin) get_template_child (typeof (Window), "header_bin_top");
        header_bin_bottom = (Adw.Bin) get_template_child (typeof (Window), "header_bin_bottom");
        header_bar = (Ephy.HeaderBar) get_template_child (typeof (Window), "header_bar");
        tab_bar = (Adw.TabBar) get_template_child (typeof (Window), "tab_bar");
        toast_overlay = (Adw.ToastOverlay) get_template_child (typeof (Window), "toast_overlay");
        tab_view = (Ephy.TabView) get_template_child (typeof (Window), "tab_view");
        action_bar_revealer = (Gtk.Revealer) get_template_child (typeof (Window), "action_bar_revealer");
        action_bar = (Ephy.ActionBar) get_template_child (typeof (Window), "action_bar");
        bookmarks_dialog = (Ephy.BookmarksDialog) get_template_child (typeof (Window), "bookmarks_dialog");
        bubble_shortcut_controller = (Gtk.ShortcutController) get_template_child (typeof (Window), "bubble_shortcut_controller");

        uid = window_uid++;
        _adaptive_mode = Ephy.AdaptiveMode.NORMAL;
        go_to_previous_tab = true;

        var window_group = new Gtk.WindowGroup ();
        window_group.add_window (this);
        Ephy.Shell.get_default ().register_window (this);

        if (Config.TECH_PREVIEW != 0 || Config.CANARY != 0)
            add_css_class ("devel");
    }

    public Window () {
        Object (application: Ephy.Shell.get_default (), icon_name: Config.APPLICATION_ID);
    }

    ~Window () {
        unowned Ephy.Shell? shell = Ephy.Shell.get_default ();

        if (should_save_window_state ()) {
            unowned GLib.Settings settings = Ephy.settings_get (Prefs.EPHY_PREFS_STATE_SCHEMA);
            settings.set (Prefs.EPHY_PREFS_STATE_WINDOW_SIZE, "(ii)", current_width, current_height);
            settings.set_boolean ("is-maximized", maximized_state);
        }

        if (shell != null)
            shell.unregister_window (this);

        GLib.debug ("EphyWindow finalized %p", this);
    }

    /* Properties */

    [CCode (notify = false)]
    public Ephy.Embed active_child {
        get {
            return active_embed;
        }
        set {
            tab_view.select_page (value);
        }
    }

    public bool is_popup {
        get {
            return _is_popup;
        }
        construct set {
            _is_popup = value;
        }
    }

    [CCode (notify = false)]
    public Ephy.WindowChrome chrome {
        get {
            return _chrome;
        }
        set {
            if (_chrome == value)
                return;

            _chrome = value;
            if (closing)
                return;

            notify_property ("chrome");
            sync_chromes_visibility ();
        }
    }

    [CCode (notify = false)]
    public Ephy.AdaptiveMode adaptive_mode {
        get {
            return _adaptive_mode;
        }
        set {
            if (_adaptive_mode == value)
                return;

            _adaptive_mode = value;

            header_bar.set_adaptive_mode (value);

            sync_chromes_visibility ();

            Gtk.Widget bar = header_bar;
            if (value == Ephy.AdaptiveMode.NARROW) {
                header_bin_top.child = null;
                header_bin_bottom.child = bar;
                add_css_class ("narrow");
                action_bar_revealer.reveal_child = true;
                action_bar_revealer.visible = true;
            } else {
                header_bin_bottom.child = null;
                header_bin_top.child = bar;
                remove_css_class ("narrow");
                action_bar_revealer.visible = false;
            }

            notify_property ("adaptive-mode");
        }
    }

    /* EphyEmbedContainer */

    public int add_child (Ephy.Embed child, Ephy.Embed? parent, int position, bool jump_to, bool pinned) {
        assert (!_is_popup || tab_view.n_pages < 1);

        int ret = tab_view.add_tab (child, parent, position, jump_to, pinned);

        if (jump_to)
            update_entry_focus (child.web_view);

        return ret;
    }

    public void remove_child (Ephy.Embed child) {
        tab_view.close (child);
    }

    public GLib.List<weak Ephy.Embed> get_children () {
        var list = new GLib.List<weak Ephy.Embed> ();

        foreach (unowned Gtk.Widget page in tab_view.get_pages ())
            list.append ((Ephy.Embed) page);

        return list;
    }

    public uint get_n_children () {
        return tab_view.n_pages;
    }

    /* EphyLink */

    private static void open_link_dialog_response (bool discard,
                                                   Window? window,
                                                   Ephy.Embed? embed,
                                                   string? address,
                                                   Ephy.LinkFlags flags) {
        if (discard) {
            if (window != null && embed != null)
                ((Ephy.Link) window).open (address, embed, flags | Ephy.LinkFlags.DONT_PROMPT);
        } else if (window != null && (window._chrome & Ephy.WindowChrome.LOCATION) != 0) {
            unowned Ephy.TitleWidget title_widget = window.header_bar.get_title_widget ();

            if (title_widget is Ephy.LocationEntry)
                ((Ephy.LocationEntry) title_widget).reset ();
        }
    }

    private static void open_link_with_confirm (Window window,
                                                string? address,
                                                Ephy.Embed embed,
                                                Ephy.LinkFlags flags) {
        var window_ref = GLib.WeakRef (window);
        var embed_ref = GLib.WeakRef (embed);
        string? address_copy = address;

        embed.web_view.has_modified_forms (null, (object, result) => {
            bool has_modified_forms = false;

            try {
                has_modified_forms = ((Ephy.WebView) object).has_modified_forms_finish (result);
            } catch (GLib.Error error) {
            }

            var target = (Window?) window_ref.get ();
            var target_embed = (Ephy.Embed?) embed_ref.get ();

            if (target == null || target_embed == null)
                return;

            if (has_modified_forms) {
                var dialog = construct_confirm_close_dialog (_("Leave Website?"),
                                                             _("A form was modified and has not been submitted"),
                                                             _("_Discard Form"), target);
                dialog.response.connect ((response) => {
                    open_link_dialog_response (response == Response.ACCEPT, (Window?) window_ref.get (),
                                               (Ephy.Embed?) embed_ref.get (), address_copy, flags);
                });
                Ephy.message_dialog_present (dialog, Response.CANCEL, false);
                return;
            }

            ((Ephy.Link) target).open (address_copy, target_embed, flags | Ephy.LinkFlags.DONT_PROMPT);
        });
    }

    public override unowned Ephy.Embed? handle_open_link (string? address, Ephy.Embed? previous, Ephy.LinkFlags flags) {
        unowned Ephy.Embed? embed = previous;
        unowned Ephy.Embed new_embed;

        assert (address != null || (flags & (Ephy.LinkFlags.NEW_WINDOW | Ephy.LinkFlags.NEW_TAB | Ephy.LinkFlags.HOME_PAGE)) != 0);

        if (embed == null)
            embed = active_embed;

        /* Only check if navigating within an existing embed in the current window */
        if (embed != null &&
            (flags & (Ephy.LinkFlags.JUMP_TO | Ephy.LinkFlags.NEW_TAB | Ephy.LinkFlags.NEW_WINDOW | Ephy.LinkFlags.DONT_PROMPT)) == 0 &&
            Ephy.settings_get (Prefs.EPHY_PREFS_SCHEMA).get_boolean (Prefs.EPHY_PREFS_WARN_ON_CLOSE_UNSUBMITTED_DATA)) {
            open_link_with_confirm (this, address, embed, flags);
            return embed;
        }

        if (embed != null) {
            if ((flags & Ephy.LinkFlags.BOOKMARK) != 0)
                embed.web_view.set_visit_type (Ephy.HistoryPageVisitType.BOOKMARK);
            else if ((flags & Ephy.LinkFlags.TYPED) != 0)
                embed.web_view.set_visit_type (Ephy.HistoryPageVisitType.TYPED);
        }

        if (embed == null ||
            (flags & (Ephy.LinkFlags.JUMP_TO | Ephy.LinkFlags.NEW_TAB | Ephy.LinkFlags.NEW_WINDOW)) != 0) {
            Ephy.NewTabFlags ntflags = 0;
            unowned Window target_window = embed == null ? this : (Window) embed.get_root ();

            if ((flags & Ephy.LinkFlags.JUMP_TO) != 0)
                ntflags |= Ephy.NewTabFlags.JUMP;

            if ((flags & Ephy.LinkFlags.NEW_WINDOW) != 0 ||
                ((flags & Ephy.LinkFlags.NEW_TAB) != 0 && _is_popup))
                target_window = new_window ();

            if ((flags & Ephy.LinkFlags.NEW_TAB_APPEND_AFTER) != 0)
                ntflags |= Ephy.NewTabFlags.APPEND_AFTER;

            new_embed = Ephy.Shell.get_default ().new_tab (target_window, embed, ntflags);
        } else {
            new_embed = embed;
        }

        unowned Ephy.WebView web_view = new_embed.web_view;

        if (address != null) {
            web_view.load_url (address);
        } else if ((flags & Ephy.LinkFlags.NEW_TAB) != 0) {
            web_view.load_new_tab_page ();
        } else if ((flags & (Ephy.LinkFlags.NEW_WINDOW | Ephy.LinkFlags.HOME_PAGE)) != 0) {
            unowned Ephy.WebApplication? webapp = Ephy.Shell.get_default ().get_webapp ();

            if (webapp != null)
                web_view.load_url (webapp.url);
            else
                web_view.load_homepage ();
        }

        if (web_view.is_blank)
            focus_location_entry ();
        else
            new_embed.grab_focus ();

        return new_embed;
    }

    /* A new window: GTK holds the reference of a toplevel */
    private static unowned Window new_window () {
        var window = new Window ();
        unowned Window result = window;
        return result;
    }

    /* Dialogs */

    /* Response.ACCEPT is the confirmation; any other answer, Escape's included, is the cancelling one */
    private static Granite.MessageDialog construct_confirm_close_dialog (string title, string info, string action,
                                                                         Gtk.Widget parent) {
        var dialog = Ephy.message_dialog_new (parent, title, info, "dialog-warning");

        Ephy.message_dialog_add_button (dialog, _("_Cancel"), Response.CANCEL);
        Ephy.message_dialog_add_button (dialog, action, Response.ACCEPT, "destructive-action");

        return dialog;
    }

    /* Chrome */

    private bool is_fullscreen_lockdown () {
        return Ephy.settings_get (Prefs.EPHY_PREFS_LOCKDOWN_SCHEMA).get_boolean (Prefs.EPHY_PREFS_LOCKDOWN_FULLSCREEN) ||
               Ephy.EmbedShell.get_default ().mode == Ephy.EmbedShellMode.KIOSK;
    }

    private void sync_chromes_visibility () {
        if (closing)
            return;

        bool show_tabsbar = (_chrome & Ephy.WindowChrome.TABSBAR) != 0;
        bool is_wide = _adaptive_mode == Ephy.AdaptiveMode.NORMAL;
        bool fullscreen = base.is_fullscreen ();
        bool fullscreen_lockdown = is_fullscreen_lockdown ();

        header_bar.visible = !fullscreen_lockdown && (!fullscreen || show_fullscreen_header_bar_flag);
        tab_bar.visible = !fullscreen_lockdown &&
                          (show_tabsbar && is_wide && !_is_popup && (!fullscreen || show_fullscreen_header_bar_flag));
        action_bar.visible = !fullscreen_lockdown && !is_wide && (!fullscreen || show_fullscreen_header_bar_flag);
    }

    private void sync_tab_load_status (Ephy.WebView view) {
        if (closing)
            return;

        bool loading = view.ephy_is_loading ();

        /* disable print while loading, see bug #116344 */
        ephy_action_change_sensitivity_flags (lookup_action_in ("win", "print"), SENS_FLAG_LOADING, loading);

        if (!loading) {
            unowned GLib.SimpleAction action = lookup_action_in ("win", "toggle-reader-mode");
            action.set_enabled (false);
            action.set_state (new GLib.Variant.boolean (false));
        }

        lookup_action_in ("toolbar", "stop").set_enabled (loading);
        lookup_action_in ("toolbar", "combined-stop-reload").change_state (new GLib.Variant.boolean (loading));
    }

    private void sync_tab_security (Ephy.WebView view) {
        if (closing)
            return;

        Ephy.SecurityLevel security_level;
        unowned string? location;
        unowned GLib.TlsCertificate? certificate;
        GLib.TlsCertificateFlags errors;
        view.get_security_level (out security_level, out location, out certificate, out errors);

        header_bar.get_title_widget ().security_level = security_level;
    }

    private void notify_fullscreen_cb () {
        bool fullscreen = base.is_fullscreen ();

        fullscreen_state = fullscreen;

        unowned Ephy.Embed? embed = active_embed;

        if (embed != null && fullscreen) {
            /* sync status */
            sync_tab_load_status (embed.web_view);
            sync_tab_security (embed.web_view);
        }

        if (embed != null) {
            if (fullscreen)
                embed.entering_fullscreen ();
            else
                embed.leaving_fullscreen ();
        }

        fullscreen_box.fullscreen = fullscreen && show_fullscreen_header_bar_flag;

        overview.show_start_title_buttons = !fullscreen;
        overview.show_end_title_buttons = !fullscreen;

        sync_chromes_visibility ();

        lookup_action_in ("win", "fullscreen").set_state (new GLib.Variant.boolean (fullscreen));
        lookup_action_in ("win", "tabs-view").set_enabled (!fullscreen || show_fullscreen_header_bar_flag);

        if (!fullscreen)
            show_fullscreen_header_bar_flag = false;
    }

    /* Running in the background */

    private void request_background () {
        var portal = new Xdp.Portal ();
        var parent = Xdp.parent_new_gtk (this);
        Window window = this;

        portal.request_background.begin (parent, null, null, Xdp.BackgroundFlags.NONE, cancellable, (object, result) => {
            try {
                portal.request_background.end (result);
            } catch (GLib.Error error) {
                if (!(error is GLib.IOError.CANCELLED))
                    C.warning ("Could not request background: %s", error.message);
                return;
            }

            window.visible = false;

            string status = window.active_embed != null ? window.active_embed.title ?? "" : "";

            /* 96 is a limit by freedesktop portal */
            if (status.length > 96)
                status = EmbedC.strndup ((uint8*) status, 95);

            portal.set_background_status.begin (status, window.cancellable, (status_object, status_result) => {
                try {
                    portal.set_background_status.end (status_result);
                } catch (GLib.Error error) {
                    if (!(error is GLib.IOError.CANCELLED))
                        C.warning ("Could not set background status: %s", error.message);
                }
            });
        });
    }

    public override bool close_request () {
        if (Ephy.EmbedShell.get_default ().mode == Ephy.EmbedShellMode.APPLICATION &&
            Ephy.settings_get (Prefs.EPHY_PREFS_WEB_APP_SCHEMA).get_boolean (Prefs.EPHY_PREFS_WEB_APP_RUN_IN_BACKGROUND)) {
            if (Xdp.Portal.running_under_sandbox ())
                request_background ();
            else
                visible = false;

            return true;
        }

        return !try_close ();
    }

    /* Action sensitivity */

    private unowned GLib.SimpleAction lookup_action_in (string group, string name) {
        return (GLib.SimpleAction) action_groups.get (group).lookup_action (name);
    }

    private void update_link_actions_sensitivity (bool can_open) {
        lookup_action_in ("popup", "open-link-in-new-window").set_enabled (can_open);
        ephy_action_change_sensitivity_flags (lookup_action_in ("popup", "open-link-in-new-tab"), SENS_FLAG_CONTEXT, !can_open);
        lookup_action_in ("popup", "open-link-in-incognito-window").set_enabled (can_open);
    }

    private void update_edit_actions_sensitivity (bool hide) {
        unowned Gtk.Widget? widget = get_focus ();
        bool can_cut, can_copy, can_undo, can_redo, can_paste;

        if (widget is Gtk.Editable) {
            unowned Ephy.TitleWidget title_widget = header_bar.get_title_widget ();
            bool has_selection = ((Gtk.Editable) widget).get_selection_bounds (null, null);

            can_cut = has_selection;
            can_copy = has_selection;
            can_paste = true;
            can_undo = title_widget is Ephy.LocationEntry;
            can_redo = title_widget is Ephy.LocationEntry && ((Ephy.LocationEntry) title_widget).get_can_redo ();
        } else {
            assert (active_embed != null);

            unowned WebKit.EditorState state = ((WebKit.WebView) active_embed.web_view).get_editor_state ();

            can_cut = state.is_cut_available ();
            can_copy = state.is_copy_available ();
            can_paste = state.is_paste_available ();
            can_undo = state.is_undo_available ();
            can_redo = state.is_redo_available ();
        }

        lookup_action_in ("win", "cut").set_enabled (can_cut || hide);
        lookup_action_in ("win", "copy").set_enabled (can_copy || hide);
        lookup_action_in ("win", "paste").set_enabled (can_paste || hide);
        lookup_action_in ("win", "paste-as-plain-text").set_enabled (can_paste || hide);
        lookup_action_in ("win", "undo").set_enabled (can_undo || hide);
        lookup_action_in ("win", "redo").set_enabled (can_redo || hide);
    }

    private void enable_edit_actions_sensitivity () {
        if (closing)
            return;

        string[] names = { "cut", "copy", "paste", "paste-as-plain-text", "undo", "redo" };
        foreach (unowned string name in names)
            lookup_action_in ("win", name).set_enabled (true);
    }

    private static void change_combined_stop_reload_state (GLib.SimpleAction action, GLib.Variant? loading, void* user_data) {
        unowned Window window = (Window) user_data;
        unowned Ephy.ActionBarStart header_bar_start = window.header_bar.get_action_bar_start ();
        unowned Ephy.TitleWidget title_widget = window.header_bar.get_title_widget ();

        header_bar_start.change_combined_stop_reload_state (loading.get_boolean ());
        if (title_widget is Ephy.LocationEntry)
            ((Ephy.LocationEntry) title_widget).start_change_combined_stop_reload_state (loading.get_boolean ());

        action.set_state (loading);
    }

    private void set_default_actions_sensitive (uint flags, bool set) {
        string[] win_actions = {
            "save-as", "save-as-application", "screenshot", "print",
            "find", "find-prev", "find-next",
            "bookmark-page", "encoding", "page-source"
        };

        /* Page menu */
        foreach (unowned string name in win_actions)
            ephy_action_change_sensitivity_flags (lookup_action_in ("win", name), flags, set);

        /* Page context popup */
        ephy_action_change_sensitivity_flags (lookup_action_in ("popup", "context-bookmark-page"), flags, set);
        ephy_action_change_sensitivity_flags (lookup_action_in ("popup", "send-via-email"), flags, set);

        /* Toolbar */
        ephy_action_change_sensitivity_flags (lookup_action_in ("toolbar", "combined-stop-reload"), flags, set);
    }

    private void sync_tab_address (Ephy.WebView view) {
        unowned Ephy.TitleWidget title_widget = header_bar.get_title_widget ();
        unowned string? current_text = title_widget.address;

        if (closing || active_embed.web_view != view)
            return;

        unowned string address = view.get_display_address ();
        unowned string? typed_address = view.typed_address;
        bool is_internal_page = address.has_prefix ("about:") || address.has_prefix ("ephy-about:");

        set_default_actions_sensitive (SENS_FLAG_IS_BLANK, view.is_blank);
        set_default_actions_sensitive (SENS_FLAG_IS_INTERNAL_PAGE, is_internal_page);

        unowned Ephy.WebView active_view = active_embed.web_view;
        Ephy.SecurityLevel security_level;
        unowned string? security_location;
        unowned GLib.TlsCertificate? certificate;
        GLib.TlsCertificateFlags errors;
        active_view.get_security_level (out security_level, out security_location, out certificate, out errors);

        lookup_action_in ("win", "security-permissions").set_enabled (
            !(security_level == Ephy.SecurityLevel.LOCAL_PAGE || security_level == Ephy.SecurityLevel.TO_BE_DETERMINED));

        string? location;
        if ((active_view.is_blank || active_view.is_newtab () || active_view.is_overview ()) &&
            active_embed.get_typed_input () != null) {
            location = active_embed.get_typed_input ();
        } else {
            /* If there's a typed address, use that over address. Never
             * show URIs in the 'do_not_show_address' array. */
            location = typed_address ?? address;
            if (Ephy.embed_utils_is_no_show_address (location))
                location = null;
        }

        if (location != current_text)
            set_location (location);

        if (title_widget is Ephy.LocationEntry) {
            unowned Ephy.SiteMenuButton site_menu_button = (Ephy.SiteMenuButton) ((Ephy.LocationEntry) title_widget).get_site_menu_button ();
            unowned Ephy.BookmarksManager manager = Ephy.Shell.get_default ().get_bookmarks_manager ();

            site_menu_button.update_bookmark_item (manager.get_bookmark_by_url (active_view.get_address ()) != null);
        }
    }

    private void sync_tab_zoom (WebKit.WebView web_view) {
        bool can_zoom_in = true, can_zoom_out = true, can_zoom_normal = false;

        if (closing)
            return;

        double zoom = web_view.zoom_level;
        string zoom_str = "%.f%%".printf (zoom * 100);

        unowned Ephy.TitleWidget title_widget = header_bar.get_title_widget ();
        if (title_widget is Ephy.LocationEntry) {
            ((Ephy.LocationEntry) title_widget).set_zoom_level (zoom_str);
        } else {
            header_bar.get_action_bar_start ().set_zoom_level (zoom_str);
            action_bar.set_zoom_level (zoom_str);
        }

        if (zoom >= Defines.ZOOM_MAXIMAL)
            can_zoom_in = false;

        if (zoom <= Defines.ZOOM_MINIMAL)
            can_zoom_out = false;

        double magnification = EmbedC.web_view_get_magnification (web_view);

        if (zoom != Ephy.settings_get (Prefs.EPHY_PREFS_WEB_SCHEMA).get_double (Prefs.EPHY_PREFS_WEB_DEFAULT_ZOOM_LEVEL) ||
            (magnification - 1.0).abs () > 0.001)
            can_zoom_normal = true;

        lookup_action_in ("win", "zoom-in").set_enabled (can_zoom_in);
        lookup_action_in ("win", "zoom-out").set_enabled (can_zoom_out);
        lookup_action_in ("win", "zoom-normal").set_enabled (can_zoom_normal);
    }

    private void sync_tab_document_type (Ephy.WebView view) {
        if (closing)
            return;

        /* update zoom actions */
        sync_tab_zoom (view);

        var type = view.document_type;
        bool can_find = type != Ephy.WebViewDocumentType.IMAGE;
        bool is_image = type == Ephy.WebViewDocumentType.IMAGE;
        bool disable = type != Ephy.WebViewDocumentType.HTML;

        ephy_action_change_sensitivity_flags (lookup_action_in ("win", "encoding"), SENS_FLAG_DOCUMENT, disable);
        ephy_action_change_sensitivity_flags (lookup_action_in ("win", "page-source"), SENS_FLAG_DOCUMENT, is_image);
        ephy_action_change_sensitivity_flags (lookup_action_in ("win", "find"), SENS_FLAG_DOCUMENT, !can_find);
        ephy_action_change_sensitivity_flags (lookup_action_in ("win", "find-prev"), SENS_FLAG_DOCUMENT, !can_find);
        ephy_action_change_sensitivity_flags (lookup_action_in ("win", "find-next"), SENS_FLAG_DOCUMENT, !can_find);

        if (!can_find)
            active_embed.get_find_toolbar ().request_close ();
    }

    private void set_navigation_flags (Ephy.WebViewNavigationFlags flags) {
        lookup_action_in ("toolbar", "navigation-back").set_enabled ((flags & Ephy.WebViewNavigationFlags.BACK) != 0);
        lookup_action_in ("toolbar", "navigation-forward").set_enabled ((flags & Ephy.WebViewNavigationFlags.FORWARD) != 0);
    }

    private void sync_tab_navigation (Ephy.WebView view) {
        if (closing)
            return;

        set_navigation_flags (view.get_navigation_flags ());
    }

    private void sync_tab_is_blank (Ephy.WebView view) {
        if (closing)
            return;

        set_default_actions_sensitive (SENS_FLAG_IS_BLANK, view.is_blank);
    }

    private void sync_tab_title (Ephy.Embed embed) {
        if (closing)
            return;

        title = embed.title;
    }

    private void update_mute_action (WebKit.WebView web_view) {
        lookup_action_in ("tab", "mute").set_enabled (web_view.is_playing_audio);
    }

    /* Signal handlers of the active tab, connected and disconnected with it */

    private void on_address_notify (GLib.Object view, GLib.ParamSpec pspec) {
        sync_tab_address ((Ephy.WebView) view);
    }

    private void on_security_level_notify (GLib.Object view, GLib.ParamSpec pspec) {
        sync_tab_security ((Ephy.WebView) view);
    }

    private void on_document_type_notify (GLib.Object view, GLib.ParamSpec pspec) {
        sync_tab_document_type ((Ephy.WebView) view);
    }

    private void on_navigation_notify (GLib.Object view, GLib.ParamSpec pspec) {
        sync_tab_navigation ((Ephy.WebView) view);
    }

    private void on_is_blank_notify (GLib.Object view, GLib.ParamSpec pspec) {
        sync_tab_is_blank ((Ephy.WebView) view);
    }

    private void on_title_notify (GLib.Object embed, GLib.ParamSpec pspec) {
        sync_tab_title ((Ephy.Embed) embed);
    }

    private void on_zoom_notify (GLib.Object web_view, GLib.ParamSpec pspec) {
        sync_tab_zoom ((WebKit.WebView) web_view);
    }

    private void on_playing_audio_notify (GLib.Object web_view, GLib.ParamSpec pspec) {
        update_mute_action ((WebKit.WebView) web_view);
    }

    private void idle_unref_context_event_now () {
        GLib.debug ("Idle unreffing context event %p", context_event);

        context_event = null;
        idle_worker = 0;
    }

    private static void idle_unref_context_event (void* data) {
        unowned Window window = (Window) data;
        window.idle_unref_context_event_now ();
    }

    private void set_context_event (WebKit.HitTestResult? result) {
        if (idle_worker != 0) {
            GLib.Source.remove (idle_worker);
            idle_worker = 0;
        }

        context_event = result;
    }

    private void unset_context_event () {
        /* Unref the event from idle since we still need it
         * from the action callbacks which will run before idle.
         */
        if (idle_worker == 0 && context_event != null)
            idle_worker = EmbedC.idle_add_once (idle_unref_context_event, (void*) this);
    }

    private void context_menu_dismissed_cb (WebKit.WebView web_view) {
        GLib.debug ("Deactivating popup menu");

        enable_edit_actions_sensitivity ();

        web_view.context_menu_dismissed.disconnect (context_menu_dismissed_cb);

        unset_context_event ();
    }

    /* Context menu */

    private static string? ellipsize_string (string str, long max_length) {
        long length = str.char_count ();

        if (length == 0)
            return null;

        if (length < max_length)
            return str;

        return str.substring (0, str.index_of_nth_char (max_length)) + "…";
    }

    private static string format_search_label (string search_term) {
        string? ellipsized = ellipsize_string (search_term, 32);
        /* Convert each underscore to a double underscore. */
        string escaped = (ellipsized ?? "").replace ("_", "__");

        return _("Search the Web for “%s”").printf (escaped);
    }

    private static void append_separator (WebKit.ContextMenu context_menu) {
        context_menu.append (new WebKit.ContextMenuItem.separator ());
    }

    private void add_action_to_context_menu (WebKit.ContextMenu context_menu, string group, string detailed_name) {
        unowned GLib.SimpleActionGroup action_group = action_groups.get (group);
        string name = detailed_name;
        GLib.Variant? target = null;

        try {
            GLib.Action.parse_detailed_name (detailed_name, out name, out target);
        } catch (GLib.Error error) {
        }

        unowned string label = action_labels.get (name);
        if (label == "search-selection-placeholder") {
            unowned string search_term = target.get_string ();
            string search_label = format_search_label (search_term);

            context_menu.append (new WebKit.ContextMenuItem.from_gaction (action_group.lookup_action (name), search_label, target));
        } else if (label == "open-selection-placeholder") {
            append_separator (context_menu);
            context_menu.append (new WebKit.ContextMenuItem.from_gaction (action_group.lookup_action ("open-selection"),
                                                                          _("Open Link"), target));
            context_menu.append (new WebKit.ContextMenuItem.from_gaction (action_group.lookup_action ("open-selection-in-new-tab"),
                                                                          _("Open Link In New Tab"), target));
            context_menu.append (new WebKit.ContextMenuItem.from_gaction (action_group.lookup_action ("open-selection-in-new-window"),
                                                                          _("Open Link In New Window"), target));
            context_menu.append (new WebKit.ContextMenuItem.from_gaction (action_group.lookup_action ("open-selection-in-incognito-window"),
                                                                          _("Open Link In Incognito Window"), target));
        } else {
            context_menu.append (new WebKit.ContextMenuItem.from_gaction (action_group.lookup_action (name), _(label), target));
        }
    }

    private static void add_item_to_context_menu (WebKit.ContextMenu context_menu, WebKit.ContextMenuItem? item) {
        if (item != null)
            context_menu.append (item);
    }

    private static WebKit.ContextMenuItem? find_item_in_context_menu (WebKit.ContextMenu context_menu,
                                                                      WebKit.ContextMenuAction action) {
        foreach (unowned WebKit.ContextMenuItem item in context_menu.get_items ()) {
            if (item.get_stock_action () == action)
                return item;
        }

        return null;
    }

    private static GLib.List<WebKit.ContextMenuItem> find_spelling_guess_context_menu_items (WebKit.ContextMenu context_menu) {
        var items = new GLib.List<WebKit.ContextMenuItem> ();
        int i = 0;

        foreach (unowned WebKit.ContextMenuItem item in context_menu.get_items ()) {
            /* Spelling guesses are always at the beginning of the context menu, so
             * we can break the loop as soon as we find the first item that is not
             * spelling guess.
             */
            if (i++ >= MAX_SPELL_CHECK_GUESSES || item.get_stock_action () != WebKit.ContextMenuAction.SPELLING_GUESS)
                break;

            items.append (item);
        }

        return items;
    }

    private static bool should_show_copy_outside_editable (WebKit.WebView view) {
        return view.get_editor_state ().is_copy_available ();
    }

    private bool populate_context_menu (WebKit.WebView web_view,
                                        WebKit.ContextMenu context_menu,
                                        WebKit.HitTestResult result) {
        WebKit.ContextMenuItem? input_methods_item = null;
        WebKit.ContextMenuItem? insert_emoji_item = null;
        WebKit.ContextMenuItem? copy_image_item = null;
        WebKit.ContextMenuItem? play_pause_item = null;
        WebKit.ContextMenuItem? mute_item = null;
        WebKit.ContextMenuItem? toggle_controls_item = null;
        WebKit.ContextMenuItem? toggle_loop_item = null;
        WebKit.ContextMenuItem? fullscreen_item = null;
        WebKit.ContextMenuItem? paste_as_plain_text_item = null;
        WebKit.ContextMenuItem? delete_item = null;
        var spelling_guess_items = new GLib.List<WebKit.ContextMenuItem> ();
        bool is_document = false;
        bool is_image = false;
        bool is_media = false;
        bool is_downloadable_video = false;
        bool is_downloadable_audio = false;
        bool is_selected_text = false;
        bool can_search_selection = false;
        bool can_open_selection = false;
        string? search_selection_action_name = null;
        string? open_selection_action_name = null;
        unowned string? selected_text = null;
        bool is_password = false;
        uint64 frame_id = 0;

        if (is_fullscreen_lockdown () ||
            Ephy.settings_get (Prefs.EPHY_PREFS_LOCKDOWN_SCHEMA).get_boolean (Prefs.EPHY_PREFS_LOCKDOWN_CONTEXT_MENU))
            return true;

        if (result.context_is_image ()) {
            is_image = true;
            copy_image_item = find_item_in_context_menu (context_menu, WebKit.ContextMenuAction.COPY_IMAGE_TO_CLIPBOARD);
        }

        if (result.context_is_editable ()) {
            paste_as_plain_text_item = find_item_in_context_menu (context_menu, WebKit.ContextMenuAction.PASTE_AS_PLAIN_TEXT);
            input_methods_item = find_item_in_context_menu (context_menu, WebKit.ContextMenuAction.INPUT_METHODS);
            insert_emoji_item = find_item_in_context_menu (context_menu, WebKit.ContextMenuAction.INSERT_EMOJI);
            spelling_guess_items = find_spelling_guess_context_menu_items (context_menu);
            delete_item = find_item_in_context_menu (context_menu, WebKit.ContextMenuAction.DELETE);
        }

        if (result.context_is_media ()) {
            is_media = true;
            play_pause_item = find_item_in_context_menu (context_menu, WebKit.ContextMenuAction.MEDIA_PLAY);
            if (play_pause_item == null)
                play_pause_item = find_item_in_context_menu (context_menu, WebKit.ContextMenuAction.MEDIA_PAUSE);
            mute_item = find_item_in_context_menu (context_menu, WebKit.ContextMenuAction.MEDIA_MUTE);
            toggle_controls_item = find_item_in_context_menu (context_menu, WebKit.ContextMenuAction.TOGGLE_MEDIA_CONTROLS);
            toggle_loop_item = find_item_in_context_menu (context_menu, WebKit.ContextMenuAction.TOGGLE_MEDIA_LOOP);
            fullscreen_item = find_item_in_context_menu (context_menu, WebKit.ContextMenuAction.ENTER_VIDEO_FULLSCREEN);

            if (find_item_in_context_menu (context_menu, WebKit.ContextMenuAction.DOWNLOAD_VIDEO_TO_DISK) != null)
                is_downloadable_video = true;
            else if (find_item_in_context_menu (context_menu, WebKit.ContextMenuAction.DOWNLOAD_AUDIO_TO_DISK) != null)
                is_downloadable_audio = true;
        }

        /* The variant belongs to the menu, so the string stays valid */
        unowned GLib.Variant? user_data = context_menu.get_user_data ();
        var dict = new GLib.VariantDict (user_data);
        GLib.Variant? selection = dict.lookup_value ("SelectedText", GLib.VariantType.STRING);
        if (selection != null)
            selected_text = selection.get_string ();
        dict.lookup ("IsPassword", "b", out is_password);
        dict.lookup ("FrameID", "t", out frame_id);

        if (selected_text != null && selected_text != "") {
            is_selected_text = true;

            var value = new GLib.Variant.string (selected_text);
            if (Ephy.embed_utils_address_is_valid (selected_text)) {
                open_selection_action_name = GLib.Action.print_detailed_name ("open-selection", value);
                can_open_selection = true;
            } else {
                search_selection_action_name = GLib.Action.print_detailed_name ("search-selection", value);
                can_search_selection = true;
            }
        }

        context_menu.remove_all ();

        set_context_event (result);

        var mode = Ephy.EmbedShell.get_default ().mode;
        bool app_mode = mode == Ephy.EmbedShellMode.APPLICATION;
        bool incognito_mode = mode == Ephy.EmbedShellMode.INCOGNITO;

        update_edit_actions_sensitivity (false);

        if (result.context_is_link ()) {
            unowned string uri = result.get_link_uri ();

            update_edit_actions_sensitivity (true);
            update_link_actions_sensitivity (Ephy.embed_utils_address_is_valid (uri));

            if (!app_mode)
                add_action_to_context_menu (context_menu, "popup", "open-link-in-new-tab");

            add_action_to_context_menu (context_menu, "popup", "open-link-in-new-window");
            if (!incognito_mode)
                add_action_to_context_menu (context_menu, "popup", "open-link-in-incognito-window");
            append_separator (context_menu);

            if (should_show_copy_outside_editable (web_view))
                add_action_to_context_menu (context_menu, "win", "copy");
            if (can_search_selection && !app_mode)
                add_action_to_context_menu (context_menu, "popup", search_selection_action_name);
            append_separator (context_menu);
            add_action_to_context_menu (context_menu, "popup", "download-link-as");

            if (uri.has_prefix ("mailto:"))
                add_action_to_context_menu (context_menu, "popup", "copy-email-address");
            else
                add_action_to_context_menu (context_menu, "popup", "copy-link-address");
            add_action_to_context_menu (context_menu, "popup", "send-via-email");
            add_action_to_context_menu (context_menu, "popup", "add-link-to-bookmarks");
        } else if (result.context_is_editable ()) {
            bool has_guesses = false;

            /* FIXME: Add a Spelling Suggestions... submenu. Utilize
             * WEBKIT_CONTEXT_MENU_ACTION_NO_GUESSES_FOUND,
             * WEBKIT_CONTEXT_MENU_ACTION_IGNORE_SPELLING, and
             * WEBKIT_CONTEXT_MENU_ACTION_LEARN_SPELLING. */
            foreach (unowned WebKit.ContextMenuItem item in spelling_guess_items) {
                context_menu.append (item);
                has_guesses = true;
            }

            if (has_guesses)
                append_separator (context_menu);

            update_edit_actions_sensitivity (false);

            add_action_to_context_menu (context_menu, "win", "undo");
            add_action_to_context_menu (context_menu, "win", "redo");
            append_separator (context_menu);
            add_action_to_context_menu (context_menu, "win", "cut");
            add_action_to_context_menu (context_menu, "win", "copy");
            add_action_to_context_menu (context_menu, "win", "paste");
            if (paste_as_plain_text_item != null)
                add_action_to_context_menu (context_menu, "win", "paste-as-plain-text");
            add_item_to_context_menu (context_menu, delete_item);
            append_separator (context_menu);
            add_action_to_context_menu (context_menu, "win", "select-all");

            if (is_password && Ephy.EmbedShell.get_default ().should_remember_passwords ()) {
                var target = new GLib.Variant.uint64 (frame_id);
                string generate_password_action_name = GLib.Action.print_detailed_name ("generate-password", target);

                append_separator (context_menu);
                add_action_to_context_menu (context_menu, "win", generate_password_action_name);
            }

            if (can_search_selection)
                add_action_to_context_menu (context_menu, "popup", search_selection_action_name);

            if (can_open_selection)
                add_action_to_context_menu (context_menu, "popup", open_selection_action_name);

            if (input_methods_item != null || insert_emoji_item != null)
                append_separator (context_menu);
            add_item_to_context_menu (context_menu, input_methods_item);
            add_item_to_context_menu (context_menu, insert_emoji_item);
        } else {
            is_document = true;

            update_edit_actions_sensitivity (true);

            if (should_show_copy_outside_editable (web_view))
                add_action_to_context_menu (context_menu, "win", "copy");
            if (can_search_selection && !app_mode)
                add_action_to_context_menu (context_menu, "popup", search_selection_action_name);
            if (can_open_selection)
                add_action_to_context_menu (context_menu, "popup", open_selection_action_name);
            if (should_show_copy_outside_editable (web_view) || can_search_selection)
                append_separator (context_menu);

            if (!is_selected_text && !is_image && !is_media) {
                add_action_to_context_menu (context_menu, "toolbar", "navigation-back");
                add_action_to_context_menu (context_menu, "toolbar", "navigation-forward");
                add_action_to_context_menu (context_menu, "toolbar", "reload");
                append_separator (context_menu);
            }

            if (!app_mode && !is_image && !is_media)
                add_action_to_context_menu (context_menu, "popup", "context-bookmark-page");
        }

        /* Oculus: the pane adds the action only where Ask is there: not with AI off, nor in private windows */
        if (is_selected_text && !is_password && action_groups.get ("win").lookup_action ("ask-selection") != null) {
            append_separator (context_menu);
            add_action_to_context_menu (context_menu, "win", GLib.Action.print_detailed_name ("ask-selection",
                                                                                             new GLib.Variant.string (selected_text)));
            append_separator (context_menu);
        }

        if (is_image) {
            append_separator (context_menu);
            add_action_to_context_menu (context_menu, "popup", "save-image-as");
            add_item_to_context_menu (context_menu, copy_image_item);
            add_action_to_context_menu (context_menu, "popup", "copy-image-location");
            if (!app_mode)
                add_action_to_context_menu (context_menu, "popup", "view-image");
            add_action_to_context_menu (context_menu, "popup", "set-image-as-background");
        }

        if (is_media) {
            add_item_to_context_menu (context_menu, play_pause_item);
            add_item_to_context_menu (context_menu, mute_item);
            add_item_to_context_menu (context_menu, toggle_controls_item);
            add_item_to_context_menu (context_menu, toggle_loop_item);
            add_item_to_context_menu (context_menu, fullscreen_item);
            append_separator (context_menu);
            if (is_downloadable_video) {
                if (!app_mode) {
                    add_action_to_context_menu (context_menu, "popup", "open-video-in-new-window");
                    add_action_to_context_menu (context_menu, "popup", "open-video-in-new-tab");
                }
                add_action_to_context_menu (context_menu, "popup", "save-video-as");
                add_action_to_context_menu (context_menu, "popup", "copy-video-location");
            } else if (is_downloadable_audio) {
                if (!app_mode) {
                    add_action_to_context_menu (context_menu, "popup", "open-audio-in-new-window");
                    add_action_to_context_menu (context_menu, "popup", "open-audio-in-new-tab");
                }
                add_action_to_context_menu (context_menu, "popup", "save-audios-as");
                add_action_to_context_menu (context_menu, "popup", "copy-audio-location");
            }
        }

        web_view.context_menu_dismissed.connect (context_menu_dismissed_cb);

        if (!app_mode) {
            if (is_document && !is_image && !is_media) {
                append_separator (context_menu);
                add_action_to_context_menu (context_menu, "popup", "send-via-email");
            }

            append_separator (context_menu);
            add_action_to_context_menu (context_menu, "win", "save-as");
            add_action_to_context_menu (context_menu, "win", "screenshot");

            if (Ephy.settings_get (Prefs.EPHY_PREFS_WEB_SCHEMA).get_boolean (Prefs.EPHY_PREFS_WEB_SHOW_DEVELOPER_ACTIONS)) {
                append_separator (context_menu);
                unowned string? uri = web_view.get_uri ();
                if (uri != null && !uri.contains (Defines.EPHY_VIEW_SOURCE_SCHEME))
                    add_action_to_context_menu (context_menu, "win", "page-source");

                context_menu.append (new WebKit.ContextMenuItem.from_stock_action (WebKit.ContextMenuAction.INSPECT_ELEMENT));
            }
        }

        return false;
    }

    /* Navigation */

    private bool save_target_uri () {
        unowned string? location = null;
        uint context = hit_test_result.context;
        bool retval = false;

        GLib.debug ("save_target_uri: context %u", context);

        /* shift+click saves the link target */
        if ((context & WebKit.HitTestResultContext.LINK) != 0)
            location = hit_test_result.link_uri;
        /* Note: pressing enter to submit a form synthesizes a mouse click event */
        /* shift+click saves the non-link image */
        else if ((context & WebKit.HitTestResultContext.IMAGE) != 0 &&
                 (context & WebKit.HitTestResultContext.EDITABLE) == 0)
            location = hit_test_result.image_uri;

        if (location != null) {
            GLib.debug ("Location: %s", location);

            retval = Ephy.embed_utils_address_is_valid (location);
            if (retval) {
                var download = new Ephy.Download.for_uri (location);
                download.set_action (Ephy.DownloadActionType.OPEN);
                Ephy.EmbedShell.get_default ().get_downloads_manager ().add_download (download);
            }
        }

        return retval;
    }

    private void mouse_target_changed_cb (WebKit.WebView web_view, WebKit.HitTestResult result, uint modifiers) {
        hit_test_result = result;
    }

    private void web_process_terminated_cb (WebKit.WebView web_view, WebKit.WebProcessTerminationReason reason) {
        unfullscreen ();
    }

    private void window_properties_geometry_changed (GLib.Object object, GLib.ParamSpec pspec) {
        unowned Gdk.Rectangle? geometry = ((WebKit.WindowProperties) object).geometry;

        if (geometry.width > 0 && geometry.height > 0)
            set_default_size (geometry.width, geometry.height);
    }

    private void configure_for_view (WebKit.WebView web_view) {
        Ephy.WindowChrome new_chrome = 0;
        unowned WebKit.WindowProperties properties = web_view.get_window_properties ();

        if (properties.toolbar_visible)
            new_chrome |= Ephy.WindowChrome.HEADER_BAR;

        if (Ephy.EmbedShell.get_default ().mode != Ephy.EmbedShellMode.APPLICATION) {
            unowned GLib.Object lentry = header_bar.get_title_widget ();
            ((Gtk.Editable) lentry).set_editable (false);

            if (properties.menubar_visible)
                new_chrome |= Ephy.WindowChrome.MENU;
            if (properties.locationbar_visible)
                new_chrome |= Ephy.WindowChrome.LOCATION;
        }

        unowned Gdk.Rectangle? geometry = properties.geometry;
        if (geometry.width > 0 && geometry.height > 0)
            set_default_size (geometry.width, geometry.height);

        if (!properties.resizable)
            resizable = false;

        _is_popup = true;
        chrome = new_chrome;
        properties.notify["geometry"].connect (window_properties_geometry_changed);
    }

    private void web_view_ready_cb (WebKit.WebView web_view, WebKit.WebView parent_web_view) {
        unowned Window window = (Window) web_view.get_root ();
        unowned Window parent_view_window = (Window) parent_web_view.get_root ();

        if (window != parent_view_window) {
            window.configure_for_view (web_view);
            ((Ephy.WebView) parent_web_view).new_window (web_view);
        }

        window.visible = true;
    }

    /* Connected by hand: WebKit takes the new view without owning it, which a Vala handler cannot say */
    private static unowned Gtk.Widget? create_web_view_thunk (WebKit.WebView web_view,
                                                              WebKit.NavigationAction navigation_action,
                                                              Window window) {
        return window.create_web_view_cb (web_view, navigation_action);
    }

    private unowned Gtk.Widget create_web_view_cb (WebKit.WebView web_view, WebKit.NavigationAction navigation_action) {
        Ephy.NewTabFlags flags;
        unowned Window target_window;

        if (Ephy.EmbedShell.get_default ().mode != Ephy.EmbedShellMode.APPLICATION &&
            (Ephy.settings_get (Prefs.EPHY_PREFS_SCHEMA).get_boolean (Prefs.EPHY_PREFS_NEW_WINDOWS_IN_TABS) ||
             Ephy.settings_get (Prefs.EPHY_PREFS_LOCKDOWN_SCHEMA).get_boolean (Prefs.EPHY_PREFS_LOCKDOWN_FULLSCREEN))) {
            target_window = this;
            flags = Ephy.NewTabFlags.JUMP | Ephy.NewTabFlags.APPEND_AFTER;
        } else {
            target_window = new_window ();
            flags = Ephy.NewTabFlags.DONT_SHOW_WINDOW;
        }

        unowned Ephy.Embed embed = Ephy.Shell.get_default ().new_tab_full (null,
                                                                           web_view,
                                                                           target_window,
                                                                           embed_of (web_view),
                                                                           flags);
        if (target_window == this)
            embed.grab_focus ();

        unowned Ephy.WebView new_web_view = embed.web_view;
        C.signal_connect_object (new_web_view, "ready-to-show", (GLib.Callback) ready_to_show_cb, web_view, 0);

        return new_web_view;
    }

    private static void ready_to_show_cb (WebKit.WebView web_view, WebKit.WebView parent_web_view) {
        ((Window) web_view.get_root ()).web_view_ready_cb (web_view, parent_web_view);
    }

    /* The EphyEmbed of one of its web views */
    private static unowned Ephy.Embed embed_of (WebKit.WebView view) {
        return (Ephy.Embed) view.get_parent ().get_parent ().get_parent ();
    }

    private static bool accept_navigation_policy_decision (WebKit.WebView web_view,
                                                           WebKit.PolicyDecision decision,
                                                           string uri) {
        var adblock_permission = Ephy.Permission.UNDECIDED;
        var autoplay_permission = Ephy.Permission.UNDECIDED;
        unowned Ephy.EmbedShell shell = Ephy.EmbedShell.get_default ();
        string? origin = Ephy.uri_to_security_origin (uri);

        if (origin != null) {
            adblock_permission = shell.get_permissions_manager ().get_permission (Ephy.PermissionType.SHOW_ADS, origin);
            autoplay_permission = shell.get_permissions_manager ().get_permission (Ephy.PermissionType.AUTOPLAY_POLICY, origin);
        }

        shell.get_filters_manager ().refresh_ucm_filters (web_view.get_user_content_manager (),
                                                          adblock_permission == Ephy.Permission.DENY ||
                                                          adblock_permission == Ephy.Permission.UNDECIDED);

        WebKit.AutoplayPolicy autoplay;
        switch (autoplay_permission) {
            case Ephy.Permission.PERMIT:
                autoplay = WebKit.AutoplayPolicy.ALLOW;
                break;
            case Ephy.Permission.DENY:
                autoplay = WebKit.AutoplayPolicy.DENY;
                break;
            default:
                autoplay = WebKit.AutoplayPolicy.ALLOW_WITHOUT_SOUND;
                break;
        }

        var website_policies = (WebKit.WebsitePolicies) GLib.Object.new (typeof (WebKit.WebsitePolicies), "autoplay", autoplay);
        decision.use_with_policies (website_policies);

        return true;
    }

    private static GLib.HashTable<string, string> load_auto_open_schemes_table () {
        var table = new GLib.HashTable<string, string> (GLib.str_hash, GLib.str_equal);
        var value = Ephy.settings_get (Prefs.EPHY_PREFS_WEB_SCHEMA).get_value (Prefs.EPHY_PREFS_WEB_AUTO_OPEN_SCHEMES);
        var iter = value.iterator ();
        string uri, scheme;

        while (iter.next ("(ss)", out uri, out scheme))
            table.insert (uri, scheme);

        return table;
    }

    private static bool url_should_open_automatically (string opener_origin, string navigation_uri) {
        GLib.Uri uri;

        try {
            uri = GLib.Uri.parse (navigation_uri, GLib.UriFlags.NONE);
        } catch (GLib.Error error) {
            C.warning ("Failed to parse URI %s: %s", navigation_uri, error.message);
            return false;
        }

        if (Ephy.EmbedShell.get_default ().mode == Ephy.EmbedShellMode.INCOGNITO)
            return false;

        var table = load_auto_open_schemes_table ();
        return table.get (opener_origin) == uri.get_scheme ();
    }

    private static void add_auto_open_scheme (string opener_uri, string target_scheme) {
        assert (Ephy.EmbedShell.get_default ().mode != Ephy.EmbedShellMode.INCOGNITO);

        var table = load_auto_open_schemes_table ();
        var builder = new GLib.VariantBuilder (new GLib.VariantType ("a(ss)"));

        table.foreach ((key, value) => {
            builder.add ("(ss)", key, value);
        });
        builder.add ("(ss)", opener_uri, target_scheme);

        Ephy.settings_get (Prefs.EPHY_PREFS_WEB_SCHEMA).set_value (Prefs.EPHY_PREFS_WEB_AUTO_OPEN_SCHEMES, builder.end ());
    }

    /* Additional user interaction is required to prevent malicious websites
     * from launching URL handler application's on the user's computer without
     * explicit user consent. Notably, websites can download malicious files
     * without consent, so they should not be able to also open those files
     * without user interaction.
     */
    private static void ask_to_open_externally (Window window,
                                                string opener_origin,
                                                string target_scheme,
                                                WebKit.URIRequest request) {
        /* The closure holds the window and the request until the dialog is answered */
        Window target = window;
        WebKit.URIRequest target_request = request;
        string origin = opener_origin;
        string scheme = target_scheme;

        GLib.Idle.add (() => {
            string body = _("Allow “%s” to open the “%s” link in an external app").printf (origin, scheme);
            var dialog = Ephy.message_dialog_new (target, _("Open in External App?"), body, "dialog-question");
            Adw.SwitchRow? always_allow_switch = null;

            Ephy.message_dialog_add_button (dialog, _("_Cancel"), Response.CANCEL);
            Ephy.message_dialog_add_button (dialog, _("_Open Link"), Response.ACCEPT, "suggested-action");

            if (Ephy.EmbedShell.get_default ().mode != Ephy.EmbedShellMode.INCOGNITO) {
                var group = new Adw.PreferencesGroup ();
                group.hexpand = true;
                always_allow_switch = new Adw.SwitchRow ();
                always_allow_switch.title = _("Always Allow");
                group.add (always_allow_switch);
                dialog.custom_bin.append (group);
            }

            dialog.response.connect ((response) => {
                if (response == Response.ACCEPT) {
                    var file = GLib.File.new_for_uri (target_request.get_uri ());
                    bool always_allow = always_allow_switch != null ? always_allow_switch.active : false;

                    if (always_allow)
                        add_auto_open_scheme (origin, scheme);

                    Ephy.file_launch_uri_handler (file, null, target.get_display (), Ephy.FileLaunchUriHandlerType.FILE);
                }
            });

            Ephy.message_dialog_present (dialog, Response.CANCEL, false);

            return false;
        });
    }

    private bool decide_navigation_policy (WebKit.WebView web_view,
                                           WebKit.PolicyDecision decision,
                                           WebKit.PolicyDecisionType decision_type) {
        assert (decision_type != WebKit.PolicyDecisionType.RESPONSE);

        unowned WebKit.NavigationAction navigation_action = ((WebKit.NavigationPolicyDecision) decision).get_navigation_action ();
        unowned WebKit.URIRequest request = navigation_action.get_request ();
        unowned string request_uri = request.get_uri ();

        if (!Ephy.embed_utils_address_has_web_scheme (request_uri)) {
            unowned string? view_uri = web_view.get_uri ();

            decision.ignore ();

            if (view_uri == null)
                return true;

            string? opener_origin = Ephy.uri_to_security_origin (view_uri);
            if (opener_origin == null)
                return true;

            if (url_should_open_automatically (opener_origin, request_uri)) {
                var file = GLib.File.new_for_uri (request_uri);
                Ephy.file_launch_uri_handler (file, null, get_display (), Ephy.FileLaunchUriHandlerType.FILE);
            } else {
                try {
                    var uri = GLib.Uri.parse (request_uri, GLib.UriFlags.NONE);
                    ask_to_open_externally (this, opener_origin, uri.get_scheme (), request);
                } catch (GLib.Error error) {
                    C.warning ("Could not parse ask permission uri %s: %s", request_uri, error.message);
                }
            }

            return true;
        }

        if (decision_type == WebKit.PolicyDecisionType.NEW_WINDOW_ACTION &&
            !Ephy.settings_get (Prefs.EPHY_PREFS_WEB_SCHEMA).get_boolean (Prefs.EPHY_PREFS_WEB_ENABLE_POPUPS) &&
            !navigation_action.is_user_gesture ()) {
            decision.ignore ();
            return true;
        }

        var navigation_type = navigation_action.get_navigation_type ();

        if (Ephy.EmbedShell.get_default ().mode == Ephy.EmbedShellMode.APPLICATION) {
            if (!get_visible ()) {
                if (Ephy.web_application_is_uri_allowed (request_uri)) {
                    visible = true;
                } else {
                    Ephy.file_open_uri_in_default_browser (request_uri, get_display ());
                    decision.ignore ();

                    destroy ();

                    return true;
                }
            }

            if (navigation_type == WebKit.NavigationType.LINK_CLICKED ||
                (navigation_type == WebKit.NavigationType.OTHER && navigation_action.is_user_gesture ())) {
                if (Ephy.web_application_is_uri_allowed (request_uri))
                    return accept_navigation_policy_decision (web_view, decision, request_uri);

                Ephy.file_open_uri_in_default_browser (request_uri, get_display ());
                decision.ignore ();

                return true;
            }
        }

        if (navigation_type == WebKit.NavigationType.LINK_CLICKED) {
            Ephy.NewTabFlags flags = 0;
            unowned Window target_window = this;
            bool inherit_session = false;

            uint button = navigation_action.get_mouse_button ();
            uint state = navigation_action.get_modifiers ();

            ((Ephy.WebView) web_view).set_visit_type (Ephy.HistoryPageVisitType.LINK);

            /* New tab in new window for shift+click */
            if (button == Gdk.BUTTON_PRIMARY && state == Gdk.ModifierType.SHIFT_MASK &&
                !Ephy.settings_get (Prefs.EPHY_PREFS_LOCKDOWN_SCHEMA).get_boolean (Prefs.EPHY_PREFS_LOCKDOWN_FULLSCREEN)) {
                target_window = new_window ();
            }
            /* New background tab in existing window for middle click and
             * control+click */
            else if (button == Gdk.BUTTON_MIDDLE ||
                     (button == Gdk.BUTTON_PRIMARY && state == Gdk.ModifierType.CONTROL_MASK)) {
                flags |= Ephy.NewTabFlags.APPEND_AFTER;

                if (Ephy.settings_get (Prefs.EPHY_PREFS_WEB_SCHEMA).get_boolean (Prefs.EPHY_PREFS_WEB_SWITCH_TO_NEW_TAB))
                    flags |= Ephy.NewTabFlags.JUMP;
            }
            /* New active tab in existing window for control+shift+click */
            else if (button == Gdk.BUTTON_PRIMARY && state == (Gdk.ModifierType.SHIFT_MASK | Gdk.ModifierType.CONTROL_MASK)) {
                flags |= Ephy.NewTabFlags.APPEND_AFTER;
                inherit_session = true;
            }
            /* Alt+click means download URI */
            else if (button == Gdk.BUTTON_PRIMARY && state == Gdk.ModifierType.ALT_MASK) {
                if (save_target_uri ()) {
                    decision.ignore ();
                    return true;
                }
            } else {
                return accept_navigation_policy_decision (web_view, decision, request_uri);
            }

            unowned Ephy.Embed new_embed = Ephy.Shell.get_default ().new_tab_full (null, null, target_window, active_embed, flags);
            unowned Ephy.WebView new_view = new_embed.web_view;

            if (inherit_session) {
                new_view.restore_session_state (web_view.get_session_state ());

                if (button == Gdk.BUTTON_PRIMARY)
                    active_child = new_embed;
            }
            new_view.ephy_load_request (request);

            decision.ignore ();

            return true;
        }

        return accept_navigation_policy_decision (web_view, decision, request_uri);
    }

    private void filters_initialized_cb (GLib.Object object, GLib.ParamSpec pspec) {
        unowned Ephy.FiltersManager filters_manager = (Ephy.FiltersManager) object;

        /* This function is only ever invoked after initialization has completed. */
        assert (filters_manager.is_initialized);

        filters_manager.disconnect (filters_initialized_id);

        foreach (unowned VerifyUrlData data in pending_decisions)
            decide_navigation_policy (data.web_view, data.decision, data.decision_type);
        pending_decisions = new GLib.List<VerifyUrlData> ();
    }

    private bool decide_policy_cb (WebKit.WebView web_view,
                                   WebKit.PolicyDecision decision,
                                   WebKit.PolicyDecisionType decision_type) {
        /* Response policy decisions are handled in EphyWebView instead. */
        if (decision_type != WebKit.PolicyDecisionType.NAVIGATION_ACTION &&
            decision_type != WebKit.PolicyDecisionType.NEW_WINDOW_ACTION)
            return false;

        /* We don't want to allow HTTP requests before the adblocker is ready, except
         * for internal Epiphany pages, which should never be delayed.
         */
        unowned string? uri = web_view.get_uri ();
        if (uri != null && !uri.has_prefix ("ephy-about:")) {
            unowned Ephy.FiltersManager filters_manager = Ephy.EmbedShell.get_default ().get_filters_manager ();

            if (!filters_manager.is_initialized) {
                /* Queue request while filters initialization is in progress. */
                var data = new VerifyUrlData ();
                data.web_view = web_view;
                data.decision = decision;
                data.decision_type = decision_type;
                pending_decisions.append ((owned) data);

                if (filters_initialized_id == 0)
                    filters_initialized_id = filters_manager.notify["is-initialized"].connect (filters_initialized_cb);

                return true;
            }
        }

        return decide_navigation_policy (web_view, decision, decision_type);
    }

    private void progress_update (GLib.Object object, GLib.ParamSpec pspec) {
        unowned Ephy.WebView web_view = (Ephy.WebView) object;
        double progress = web_view.estimated_load_progress;
        bool loading = web_view.ephy_is_loading ();

        if (Ephy.embed_utils_is_no_show_address (web_view.get_address ()))
            loading = false;

        ((Ephy.LocationEntry) header_bar.get_title_widget ()).set_progress (progress, loading);
    }

    private void load_changed_cb (WebKit.WebView view, WebKit.LoadEvent load_event) {
        sync_tab_load_status ((Ephy.WebView) view);
        sync_tab_address ((Ephy.WebView) view);
    }

    /* Search engines */

    private void on_search_engine_model_items_changed (uint position, uint removed, uint added) {
        unowned GLib.SimpleAction action = lookup_action_in ("win", "add-search-engine");
        uint n_items = search_engine_model.get_n_items ();
        unowned Ephy.TitleWidget title_widget = header_bar.get_title_widget ();

        assert (title_widget is Ephy.LocationEntry);

        unowned Ephy.SiteMenuButton site_menu_button = (Ephy.SiteMenuButton) ((Ephy.LocationEntry) title_widget).get_site_menu_button ();

        /* Only enable the action/item if there is any search engine that can be added. */
        action.set_enabled (n_items != 0);

        if (n_items != 0) {
            site_menu_button.append_description (_("Search Engine Available"));

            if (n_items == 1) {
                var link = (Ephy.OpensearchAutodiscoveryLink) search_engine_model.get_item (0);
                /* TRANSLATORS: %s is the name of the search engine for this row in the popover. */
                site_menu_button.update_search_engine_item (_("Add “%s”").printf (link.name), false);
            } else {
                site_menu_button.update_search_engine_item (_("Add Search Engine"), true);
            }

            if (active_embed.get_animate_search_engine ()) {
                site_menu_button.animate_search_engine ();
                active_embed.set_animate_search_engine (false);
            }
        } else {
            site_menu_button.update_search_engine_item (_("Add Search Engine"), false);
        }
    }

    /* Filter out the links corresponding to any matching search engine that was just added or removed. */
    private void on_search_engine_items_changed (uint position, uint removed, uint added) {
        unowned Gtk.Filter filter = ((Gtk.FilterListModel) search_engine_model).get_filter ();

        if (added > 0)
            filter.changed (Gtk.FilterChange.MORE_STRICT);
        if (removed > 0)
            filter.changed (Gtk.FilterChange.LESS_STRICT);
    }

    /* The idea here is to detect when a search engine is added from the OpenSearch
     * button, and to remove its corresponding autodiscovery link from our model
     * so that it do not show up anymore in the list, for each tab.
     */
    private static bool filter_opensearch_links (GLib.Object item) {
        unowned GLib.ListModel manager = Ephy.EmbedShell.get_default ().get_search_engine_manager ();
        unowned Ephy.OpensearchAutodiscoveryLink link = (Ephy.OpensearchAutodiscoveryLink) item;
        uint n_engines = manager.get_n_items ();

        for (uint i = 0; i < n_engines; i++) {
            var engine = (Ephy.SearchEngine) manager.get_item (i);

            /* Filter out any autodiscovery link for which there is a corresponding engine. */
            if (engine.matches_by_autodiscovery_link (link))
                return false;
        }

        return true;
    }

    private void set_search_engine_model (GLib.ListModel model) {
        unowned GLib.ListModel manager = Ephy.EmbedShell.get_default ().get_search_engine_manager ();

        /* search_engine_model being null happens when setting the model initially */
        if (search_engine_model != null) {
            /* First, avoid having previous models from other web view
             * still update the visibility of the button when browsing
             * to new pages.
             */
            search_engine_model.items_changed.disconnect (on_search_engine_model_items_changed);
            manager.items_changed.disconnect (on_search_engine_items_changed);
        }

        /* Now setup everything back again with the new model. */
        var filter = new Gtk.CustomFilter (filter_opensearch_links);
        search_engine_model = new Gtk.FilterListModel (model, filter);
        manager.items_changed.connect (on_search_engine_items_changed);
        on_search_engine_model_items_changed (0, 0, search_engine_model.get_n_items ());
        search_engine_model.items_changed.connect (on_search_engine_model_items_changed);
    }

    /* The active tab */

    private void connect_active_embed () {
        assert (active_embed != null);

        unowned Ephy.Embed embed = active_embed;
        unowned Ephy.WebView view = embed.web_view;
        unowned Ephy.TitleWidget title_widget = header_bar.get_title_widget ();

        /* This doesn't change the value returned by ephy_web_view_get_location_entry_has_focus(). */
        view.grab_focus ();

        sync_tab_security (view);
        sync_tab_document_type (view);
        sync_tab_load_status (view);
        sync_tab_is_blank (view);
        sync_tab_navigation (view);
        sync_tab_title (embed);
        sync_tab_address (view);

        sync_tab_zoom (view);

        if (title_widget is Ephy.LocationEntry) {
            unowned Ephy.LocationEntry lentry = (Ephy.LocationEntry) title_widget;

            lentry.set_progress (view.estimated_load_progress, view.ephy_is_loading ());
            view.notify["estimated-load-progress"].connect (progress_update);

            /* Only update the search engine model if the title widget is a location entry.
             * Otherwise, the site menu button won't be available. */
            unowned Ephy.SiteMenuButton site_menu_button = (Ephy.SiteMenuButton) lentry.get_site_menu_button ();
            set_search_engine_model (view.get_opensearch_engines ());

            if (view.get_location_entry_has_focus ()) {
                lentry.grab_focus_without_selecting ();
                lentry.set_cursor_position (view.get_location_entry_position ());
            }

            if (embed.get_animate_reader_mode ()) {
                site_menu_button.animate_reader_mode ();
                embed.set_animate_reader_mode (false);
            }
        }

        view.notify["is-playing-audio"].connect (on_playing_audio_notify);
        view.notify["zoom-level"].connect (on_zoom_notify);
        view.notify["magnification"].connect (on_zoom_notify);
        ToolbarC.signal_connect_object (view, "create", (GLib.Callback) create_web_view_thunk, this, 0);
        view.decide_policy.connect (decide_policy_cb);
        embed.notify["title"].connect (on_title_notify);
        view.notify["address"].connect (on_address_notify);
        view.notify["security-level"].connect (on_security_level_notify);
        view.notify["document-type"].connect (on_document_type_notify);
        view.load_changed.connect (load_changed_cb);
        view.notify["navigation"].connect (on_navigation_notify);
        view.notify["is-blank"].connect (on_is_blank_notify);
        view.context_menu.connect (populate_context_menu);
        view.mouse_target_changed.connect (mouse_target_changed_cb);
        view.web_process_terminated.connect (web_process_terminated_cb);

        update_mute_action (view);

        mouse_gesture_controller.set_web_view (view);

        notify_property ("active-child");
    }

    private void disconnect_active_embed () {
        assert (active_embed != null);

        unowned Ephy.Embed embed = active_embed;
        unowned Ephy.WebView view = embed.web_view;
        unowned Ephy.TitleWidget title_widget = header_bar.get_title_widget ();

        if (title_widget is Ephy.LocationEntry) {
            unowned Ephy.LocationEntry lentry = (Ephy.LocationEntry) title_widget;
            unowned GLib.Object editable = title_widget;

            view.set_location_entry_has_focus (lentry.entry_has_focus ());
            view.set_location_entry_position (((Gtk.Editable) editable).get_position ());

            unowned Ephy.SiteMenuButton site_menu_button = (Ephy.SiteMenuButton) lentry.get_site_menu_button ();
            if (site_menu_button.is_animating ())
                site_menu_button.cancel_animation ();
        }

        mouse_gesture_controller.unset_web_view ();

        view.notify["estimated-load-progress"].disconnect (progress_update);
        view.notify["zoom-level"].disconnect (on_zoom_notify);
        view.notify["magnification"].disconnect (on_zoom_notify);
        ToolbarC.signal_handlers_disconnect_matched (view, GLib.SignalMatchType.FUNC | GLib.SignalMatchType.DATA, 0, 0, null,
                                                     (void*) create_web_view_thunk, this);
        view.decide_policy.disconnect (decide_policy_cb);
        embed.notify["title"].disconnect (on_title_notify);
        view.notify["address"].disconnect (on_address_notify);
        view.notify["security-level"].disconnect (on_security_level_notify);
        view.notify["document-type"].disconnect (on_document_type_notify);
        view.load_changed.disconnect (load_changed_cb);
        view.notify["navigation"].disconnect (on_navigation_notify);
        view.notify["is-blank"].disconnect (on_is_blank_notify);
        view.context_menu.disconnect (populate_context_menu);
        view.mouse_target_changed.disconnect (mouse_target_changed_cb);
        view.web_process_terminated.disconnect (web_process_terminated_cb);
    }

    private void set_active_tab (Ephy.Embed new_embed) {
        assert (new_embed.get_root () == this);

        unowned Ephy.Embed? old_embed = active_embed;

        if (old_embed == new_embed)
            return;

        if (old_embed != null) {
            /* This function is called when the active tab is closed, since a new one
             * has to be set. This causes issues with setting previous_embed, since
             * the previous embed has been closed. checking_tab_modified_forms is briefly
             * true when a tab is being closed, so we make sure it's false before setting
             * previous_embed. That way, we know it wasn't closed.
             */
            if (!checking_tab_modified_forms)
                previous_embed.set (old_embed);

            disconnect_active_embed ();
        }

        active_embed = new_embed;

        if (new_embed != null)
            connect_active_embed ();
    }

    private void tab_view_setup_menu_cb (Adw.TabView view, Adw.TabPage? page) {
        unowned Ephy.WebView? web_view = null;
        int n_pages = 0;
        int n_pinned_pages = 0;
        int position = 0;
        bool pinned = false;
        bool overview_open = overview.open;

        if (page != null) {
            web_view = ((Ephy.Embed) page.child).web_view;
            n_pages = view.n_pages;
            n_pinned_pages = view.n_pinned_pages;
            position = view.get_page_position (page);
            pinned = page.pinned;
        }

        bool none = page == null;
        lookup_action_in ("toolbar", "reload").set_enabled (!overview_open || !none);

        /* enable/disable close others/left/right */
        /* If there's no page, enable all actions so that we don't interfere with hotkeys */
        lookup_action_in ("tab", "close-left").set_enabled (none || position > n_pinned_pages);
        lookup_action_in ("tab", "close-right").set_enabled (none || (position < n_pages - 1 && !pinned));
        lookup_action_in ("tab", "close-others").set_enabled (none || (n_pages > n_pinned_pages + 1 && !pinned));
        lookup_action_in ("tab", "reload-all").set_enabled (none || n_pages > 1);
        lookup_action_in ("tab", "pin").set_enabled (none || !pinned);
        lookup_action_in ("tab", "unpin").set_enabled (none || pinned);

        bool muted = web_view != null && web_view.is_muted;
        lookup_action_in ("tab", "mute").set_state (new GLib.Variant.boolean (muted));
    }

    private static void remove_child_later (Ephy.Embed embed) {
        Ephy.Embed widget = embed;

        GLib.Idle.add (() => {
            ((Ephy.EmbedContainer) widget.get_root ()).remove_child (widget);
            return false;
        });
    }

    private void download_only_load_cb (Ephy.WebView view) {
        if (tab_view.n_pages == 1) {
            view.load_homepage ();
            return;
        }

        remove_child_later (embed_of (view));
    }

    private void update_reader_mode (Ephy.WebView view, bool update_entry) {
        if (active_embed == null || view.get_parent () == null)
            return;

        bool active = view.get_display_address ().has_prefix (Defines.EPHY_READER_SCHEME);
        bool enabled = view.is_reader_mode_available () || active;

        if (active_embed.web_view != view) {
            embed_of (view).set_animate_reader_mode (enabled && !active);
            return;
        }

        unowned GLib.SimpleAction action = lookup_action_in ("win", "toggle-reader-mode");
        action.set_enabled (enabled);
        action.set_state (new GLib.Variant.boolean (active));

        unowned Ephy.TitleWidget title_widget = header_bar.get_title_widget ();
        if (!(title_widget is Ephy.LocationEntry))
            return;

        unowned Ephy.SiteMenuButton site_menu_button = (Ephy.SiteMenuButton) ((Ephy.LocationEntry) title_widget).get_site_menu_button ();

        if (update_entry && enabled && !active)
            site_menu_button.animate_reader_mode ();

        if (enabled)
            site_menu_button.append_description (_("Reader Mode Available"));
    }

    private void reader_mode_cb (GLib.Object view, GLib.ParamSpec pspec) {
        update_reader_mode ((Ephy.WebView) view, true);
    }

    /* Permissions */

    private static void set_permission (Ephy.PermissionType permission_type, string origin, bool response) {
        unowned Ephy.PermissionsManager manager = Ephy.EmbedShell.get_default ().get_permissions_manager ();
        var permission = response ? Ephy.Permission.PERMIT : Ephy.Permission.DENY;

        if (Ephy.permission_is_stored_by_permissions_manager (permission_type)) {
            manager.set_permission (permission_type, origin, permission);
        } else if (permission_type == Ephy.PermissionType.ACCESS_WEBCAM_AND_MICROPHONE) {
            manager.set_permission (Ephy.PermissionType.ACCESS_WEBCAM, origin, permission);
            manager.set_permission (Ephy.PermissionType.ACCESS_MICROPHONE, origin, permission);
        }
    }

    private static void permission_dialog_get_text (Ephy.PermissionType permission_type,
                                                    string origin,
                                                    WebKit.PermissionRequest request,
                                                    out string title,
                                                    out string message) {
        string bold_origin = GLib.Markup.printf_escaped ("<b>%s</b>", origin);

        switch (permission_type) {
            case Ephy.PermissionType.SHOW_NOTIFICATIONS:
                /* Translators: Notification policy for a specific site. */
                title = _("Notification Request");
                /* Translators: Notification policy for a specific site. */
                message = _("The page at “%s” would like to send you notifications").printf (bold_origin);
                break;
            case Ephy.PermissionType.ACCESS_LOCATION:
                /* Translators: Geolocation policy for a specific site. */
                title = _("Location Access Request");
                /* Translators: Geolocation policy for a specific site. */
                message = _("The page at “%s” would like to know your location").printf (bold_origin);
                break;
            case Ephy.PermissionType.ACCESS_MICROPHONE:
                /* Translators: Microphone policy for a specific site. */
                title = _("Microphone Access Request");
                /* Translators: Microphone policy for a specific site. */
                message = _("The page at “%s” would like to use your microphone").printf (bold_origin);
                break;
            case Ephy.PermissionType.ACCESS_WEBCAM:
                /* Translators: Webcam policy for a specific site. */
                title = _("Webcam Access Request");
                /* Translators: Webcam policy for a specific site. */
                message = _("The page at “%s” would like to use your webcam").printf (bold_origin);
                break;
            case Ephy.PermissionType.ACCESS_WEBCAM_AND_MICROPHONE:
                /* Translators: Webcam and microphone policy for a specific site. */
                title = _("Webcam and Microphone Access Request");
                /* Translators: Webcam and microphone policy for a specific site. */
                message = _("The page at “%s” would like to use your webcam and microphone").printf (bold_origin);
                break;
            case Ephy.PermissionType.ACCESS_DISPLAY:
                /* Translators: Display access policy for a specific site. */
                title = "Display Access Request";
                /* Translators: Display access policy for a specific site. */
                message = "The page at “%s” would like to share your screen".printf (bold_origin);
                break;
            case Ephy.PermissionType.WEBSITE_DATA_ACCESS:
                unowned WebKit.WebsiteDataAccessPermissionRequest data_request = (WebKit.WebsiteDataAccessPermissionRequest) request;
                unowned string requesting_domain = data_request.get_requesting_domain ();
                unowned string current_domain = data_request.get_current_domain ();
                /* Translators: Storage access policy for a specific site. */
                title = _("Website Data Access Request");
                /* Translators: Storage access policy for a specific site. */
                message = _("The page at “%s” would like to access its own data (including cookies) while browsing “%s”. This will allow “%s” to track your activity on “%s”.").printf (
                    requesting_domain, current_domain, requesting_domain, current_domain);
                break;
            case Ephy.PermissionType.CLIPBOARD:
                /* Translators: Clipboard policy for a specific site. */
                title = _("Clipboard Access Request");
                /* Translators: Clipboard policy for a specific site. */
                message = _("The page at “%s” would like to access your clipboard").printf (bold_origin);
                break;
            default:
                assert_not_reached ();
        }
    }

    private void permission_requested_cb (Ephy.WebView view,
                                          Ephy.PermissionType permission_type,
                                          WebKit.PermissionRequest request,
                                          string origin) {
        if (!get_visible ())
            return;

        string title, message;
        permission_dialog_get_text (permission_type, origin, request, out title, out message);

        var dialog = Ephy.message_dialog_new (this, title, "", "dialog-question");
        dialog.secondary_label.use_markup = true;
        dialog.secondary_text = message;

        Ephy.message_dialog_add_button (dialog, _("_Ask Later"), Response.CLOSE);
        Ephy.message_dialog_add_button (dialog, _("_Deny"), Response.REJECT, "destructive-action");
        Ephy.message_dialog_add_button (dialog, _("_Allow"), Response.ACCEPT, "suggested-action");

        connect_permission_dialog (dialog, permission_type, request, origin);

        Ephy.message_dialog_present (dialog, Response.CLOSE, true);
    }

    private static void connect_permission_dialog (Gtk.Dialog dialog,
                                                   Ephy.PermissionType permission_type,
                                                   WebKit.PermissionRequest request,
                                                   string origin) {
        WebKit.PermissionRequest pending = request;
        string pending_origin = origin;

        dialog.response.connect ((response) => {
            if (response == Response.ACCEPT) {
                pending.allow ();
                set_permission (permission_type, pending_origin, true);
            } else if (response == Response.REJECT) {
                pending.deny ();
                set_permission (permission_type, pending_origin, false);
            }
        });
    }

    /* Tabs */

    private void tab_view_page_attached_cb (Adw.TabView view, Adw.TabPage page, int position) {
        unowned Ephy.Embed embed = (Ephy.Embed) page.child;

        GLib.debug ("page-attached tab view %p embed %p position %d", view, embed, position);

        embed.web_view.download_only_load.connect_after (download_only_load_cb);
        embed.web_view.permission_requested.connect_after (permission_requested_cb);
        embed.web_view.notify["reader-mode"].connect_after (reader_mode_cb);

        if (present_on_insert) {
            present_on_insert = false;

            /* The closure holds the window until it has run */
            GLib.Idle.add (() => {
                present ();
                return false;
            });
        }
    }

    private void tab_view_page_detached_cb (Adw.TabView view, Adw.TabPage page, int position) {
        unowned Gtk.Widget content = page.child;

        GLib.debug ("page-detached tab view %p embed %p position %d", view, content, position);

        if (closing)
            return;

        unowned Ephy.WebView web_view = ((Ephy.Embed) content).web_view;
        web_view.download_only_load.disconnect (download_only_load_cb);
        web_view.permission_requested.disconnect (permission_requested_cb);
        web_view.notify["reader-mode"].disconnect (reader_mode_cb);

        if (tab_view.n_pages == 0)
            active_embed = null;
    }

    private void close_tab (Ephy.Embed tab) {
        var mode = Ephy.EmbedShell.get_default ().mode;
        unowned Ephy.WebView view = tab.web_view;
        bool keep_window_open = false;

        /* This function can be called many times for the same embed if the
         * web process (or network process) has hung. E.g. the user could
         * click the close button several times. This is difficult to guard
         * against elsewhere.
         */
        if (tab.get_data<void*> ("ephy-window-close-tab-closed") != null)
            return;

        if (mode != Ephy.EmbedShellMode.AUTOMATION)
            keep_window_open = Ephy.settings_get (Prefs.EPHY_PREFS_UI_SCHEMA).get_boolean (Prefs.EPHY_PREFS_UI_KEEP_WINDOW_OPEN);

        if (keep_window_open && tab_view.n_pages == 1) {
            if (view.is_blank || view.is_newtab () || view.is_overview ())
                return;

            ((Ephy.Link) this).open (null, null, Ephy.LinkFlags.NEW_TAB);
        }

        tab.set_data<void*> ("ephy-window-close-tab-closed", (void*) 1);

        /* If that was the last tab, destroy the window.
         * If we're in web app mode, run the logic to determine whether to close or
         * run in the background. This will happen if the user presses Ctrl+W.
         *
         * Beware: closing could be true now, after destroying the
         * tab, even if it wasn't at the start of this function.
         */
        if (!closing && tab_view.n_pages == 0 && !overview.open) {
            if (mode == Ephy.EmbedShellMode.APPLICATION)
                close_request ();
            else
                destroy ();

            return;
        }

        /* If the user just closed a new tab, go back to the last focused tab, but
         * only if it's still attached to this window. */
        var previous = (Ephy.Embed?) previous_embed.get ();
        if (go_to_previous_tab && view.is_overview () && previous != null && previous.is_ancestor (tab_view)) {
            tab_view.select_page (previous);
            previous_embed.set (null);
        }
        go_to_previous_tab = true;
    }

    private static void check_tab_modified_forms (Window window, Ephy.Embed tab, Adw.TabPage tab_page) {
        var window_ref = GLib.WeakRef (window);
        var page_ref = GLib.WeakRef (tab_page);
        Ephy.Embed embed = tab;

        embed.web_view.has_modified_forms (null, (object, result) => {
            var target = (Window?) window_ref.get ();
            var page = (Adw.TabPage?) page_ref.get ();

            if (target != null)
                target.checking_tab_modified_forms = true;

            bool has_modified_forms = false;
            try {
                has_modified_forms = ((Ephy.WebView) object).has_modified_forms_finish (result);
            } catch (GLib.Error error) {
            }

            if (target == null || page == null)
                return;

            unowned Adw.TabView view = target.tab_view.get_tab_view ();

            if (!has_modified_forms) {
                if (target.tab_view.get_selected_page () != embed)
                    target.previous_embed.set (null);

                view.close_page_finish (page, true);
                target.checking_tab_modified_forms = false;
                target.close_tab (embed);
            } else {
                var dialog = construct_confirm_close_dialog (_("Leave Website?"),
                                                             _("A form was modified and has not been submitted"),
                                                             _("_Discard Form"), target);

                dialog.response.connect ((response) => {
                    var dialog_window = (Window?) window_ref.get ();
                    var dialog_page = (Adw.TabPage?) page_ref.get ();

                    if (dialog_window == null || dialog_page == null)
                        return;

                    unowned Adw.TabView dialog_view = dialog_window.tab_view.get_tab_view ();

                    if (response == Response.ACCEPT) {
                        /* It's safe to close the tab immediately because we are only checking a
                         * single tab for modified forms here. There is an entirely separate
                         * codepath for checking modified forms when closing the whole window,
                         * see check_modified_forms().
                         */
                        if (dialog_window.tab_view.get_selected_page () != embed)
                            dialog_window.go_to_previous_tab = false;

                        dialog_view.close_page_finish (dialog_page, true);
                        dialog_window.checking_tab_modified_forms = false;
                        dialog_window.close_tab (embed);
                    } else {
                        dialog_view.close_page_finish (dialog_page, false);
                    }
                });
                Ephy.message_dialog_present (dialog, Response.CANCEL, false);
            }
        });
    }

    private void run_downloads_in_background (int num) {
        var notification = new GLib.Notification (_("Download operation"));
        notification.set_default_action ("app.show-downloads");
        notification.add_button (_("Show details"), "app.show-downloads");
        notification.set_body (ngettext ("%d download operation active",
                                         "%d download operations active",
                                         num).printf (num));

        Ephy.Shell.get_default ().send_shell_notification ("progress", notification);
    }

    private bool check_and_run_downloads_in_background () {
        unowned Ephy.DownloadsManager manager = Ephy.EmbedShell.get_default ().get_downloads_manager ();

        unowned Ephy.Shell shell = Ephy.Shell.get_default ();
        bool active = manager.has_active_downloads ();

        /* Once one window is in the background, the others follow it, even if the downloads are done by now */
        if (!active && !shell.has_background_windows ())
            return false;

        if (active)
            run_downloads_in_background ((int) manager.get_downloads ().length ());

        in_background = true;
        visible = false;
        shell.quit_if_downloads_done ();
        return true;
    }

    private bool tab_view_close_page_cb (Adw.TabView view, Adw.TabPage page) {
        unowned Ephy.Embed embed = (Ephy.Embed) page.child;

        if (tab_view.n_pages == 1) {
            if (is_fullscreen_lockdown () ||
                Ephy.settings_get (Prefs.EPHY_PREFS_LOCKDOWN_SCHEMA).get_boolean (Prefs.EPHY_PREFS_LOCKDOWN_QUIT)) {
                view.close_page_finish (page, false);
                return true;
            }

            /* Never prompt the user before closing in automation mode */
            if (Ephy.EmbedShell.get_default ().mode == Ephy.EmbedShellMode.AUTOMATION)
                close_tab (embed);

            /* Last window, check ongoing downloads before closing the tab */
            if (Ephy.Shell.get_default ().get_n_windows () == 1) {
                if (check_and_run_downloads_in_background ()) {
                    view.close_page_finish (page, false);
                    return true;
                }
            }
        }

        if (Ephy.settings_get (Prefs.EPHY_PREFS_SCHEMA).get_boolean (Prefs.EPHY_PREFS_WARN_ON_CLOSE_UNSUBMITTED_DATA)) {
            /* The modified forms check runs in the web process, which is problematic
             * because we don't want our codepath for closing a web view to depend on
             * executing web process code, in case the web process has hung. (This can
             * also be caused by a network process hang!) We'll assume the process has
             * been hung if there's no response after one second.
             */
            check_tab_modified_forms (this, embed, page);
            return true;
        }

        close_tab (embed);

        return false;
    }

    private unowned Adw.TabView? tab_view_create_window_cb (Adw.TabView view) {
        unowned Window window = new_window ();

        window.present_on_insert = true;

        return window.tab_view.get_tab_view ();
    }

    public void update_entry_focus (Ephy.WebView view) {
        unowned string? address = view.get_address ();

        if (!Ephy.embed_utils_is_no_show_address (address) && !view.is_newtab () && !view.is_overview ())
            return;

        unowned Ephy.TitleWidget title_widget = header_bar.get_title_widget ();

        if (title_widget is Ephy.LocationEntry)
            ((Ephy.LocationEntry) title_widget).grab_focus_without_selecting ();
    }

    private void tab_view_notify_selected_page_cb (GLib.Object object, GLib.ParamSpec pspec) {
        if (closing)
            return;

        int page_num = tab_view.selected_index;

        if (page_num < 0)
            return;

        GLib.debug ("switch-page tab view %p position %d", tab_view, page_num);

        /* get the new tab */
        unowned Ephy.Embed embed = (Ephy.Embed) tab_view.get_nth_page (page_num);
        unowned Ephy.WebView view = embed.web_view;

        /* update new tab */
        set_active_tab (embed);

        update_reader_mode (view, false);
    }

    private void tab_view_notify_n_pages_cb (GLib.Object object, GLib.ParamSpec pspec) {
        lookup_action_in ("tab", "close").set_enabled (tab_view.n_pages > 0);
    }

    private void setup_tab_view () {
        unowned Adw.TabView view = tab_view.get_tab_view ();

        view.notify["selected-page"].connect_after (tab_view_notify_selected_page_cb);
        view.notify["n-pages"].connect_after (tab_view_notify_n_pages_cb);
        view.create_window.connect (tab_view_create_window_cb);
        view.setup_menu.connect (tab_view_setup_menu_cb);
        view.close_page.connect (tab_view_close_page_cb);
        view.page_attached.connect (tab_view_page_attached_cb);
        view.page_detached.connect (tab_view_page_detached_cb);
    }

    /* Default browser */

    private static void set_as_default_browser () {
        var info = new GLib.DesktopAppInfo (Config.APPLICATION_ID + ".desktop");
        if (info == null)
            return;

        foreach (unowned string type in SUPPORTED_MIME_TYPES) {
            try {
                info.set_as_default_for_type (type);
                GLib.debug ("Set '%s' as the default application for '%s'", info.get_name (), type);
            } catch (GLib.Error error) {
                C.warning ("Failed to set '%s' as the default application for secondary content type '%s': %s",
                           info.get_name (), type, error.message);
            }
        }
    }

    /* Static: its handlers must not share a closure block with anything that holds the window */
    private static void connect_default_browser_dialog (Gtk.Dialog dialog) {
        dialog.response.connect ((response) => {
            if (response == Response.ACCEPT)
                set_as_default_browser ();
            else if (response == Response.REJECT)
                Ephy.settings_get (Prefs.EPHY_PREFS_SCHEMA).set_boolean (Prefs.EPHY_PREFS_ASK_FOR_DEFAULT, false);
        });
    }

    private void show_default_browser_dialog () {
        unowned string body;

        if (Config.TECH_PREVIEW == 0)
            body = _("Use Oculus Web as your default web browser and for opening external links");
        else
            body = _("Use Oculus Web Technology Preview as your default web browser and for opening external links");

        var dialog = Ephy.message_dialog_new (this, _("Set as Default Browser?"), body, Config.APPLICATION_ID);

        Ephy.message_dialog_add_button (dialog, _("_Ask Again Later"), Response.CLOSE);
        Ephy.message_dialog_add_button (dialog, _("_No"), Response.REJECT, "destructive-action");
        Ephy.message_dialog_add_button (dialog, _("_Yes"), Response.ACCEPT, "suggested-action");

        connect_default_browser_dialog (dialog);

        Ephy.message_dialog_present (dialog, Response.CLOSE, true);
    }

    private void add_default_browser_question () {
        /* Ensure the main window is already mapped as otherwise the dialog
         * might show below the main window */
        GLib.Idle.add (() => {
            show_default_browser_dialog ();
            return false;
        });
    }

    private static bool is_browser_default () {
        var info = GLib.AppInfo.get_default_for_type (SUPPORTED_MIME_TYPES[0], true);

        return info != null && info.get_id () == Config.APPLICATION_ID + ".desktop";
    }

    /* GObject and GtkWidget */

    public override void dispose () {
        GLib.debug ("EphyWindow dispose %p", this);

        /* Only do these once */
        if (!closing) {
            closing = true;

            cancellable.cancel ();
            cancellable = null;

            set_context_event (null);

            hit_test_result = null;
            mouse_gesture_controller = null;
            search_engine_model = null;

            previous_embed.set (null);
            action_labels = null;
            action_groups = null;
        }

        base.dispose ();
    }

    [CCode (cname = "ephy_window_set_default_size")]
    public void set_default_window_size (int width, int height) {
        set_default_size (width, height);
        has_default_size = true;
    }

    public override void show () {
        /* Showing any window brings back all that downloads kept running */
        in_background = false;
        Ephy.Shell.get_default ().restore_background_windows ();

        if (_is_popup) {
            base.show ();
            return;
        }

        unowned GLib.Settings state = Ephy.settings_get (Prefs.EPHY_PREFS_STATE_SCHEMA);
        maximized_state = state.get_boolean ("is-maximized");
        if (maximized_state) {
            maximize ();
        } else if (!has_default_size) {
            state.get (Prefs.EPHY_PREFS_STATE_WINDOW_SIZE, "(ii)", out current_width, out current_height);

            if (current_width > 0 && current_height > 0)
                set_default_size (current_width, current_height);

            has_default_size = true;
        }

        base.show ();

        /* Check for default browser */
        if (Ephy.settings_get (Prefs.EPHY_PREFS_SCHEMA).get_boolean (Prefs.EPHY_PREFS_ASK_FOR_DEFAULT) &&
            !is_browser_default () &&
            !Ephy.profile_dir_is_web_application ())
            add_default_browser_question ();
    }

    private void compute_size_cb (Gdk.ToplevelSize size) {
        unowned Gdk.Surface surface = get_surface ();
        var state = ((Gdk.Toplevel) surface).state;

        maximized_state = base.is_maximized ();

        if ((state & (Gdk.ToplevelState.FULLSCREEN |
                      Gdk.ToplevelState.MAXIMIZED |
                      Gdk.ToplevelState.TILED |
                      Gdk.ToplevelState.TOP_TILED |
                      Gdk.ToplevelState.RIGHT_TILED |
                      Gdk.ToplevelState.BOTTOM_TILED |
                      Gdk.ToplevelState.LEFT_TILED |
                      Gdk.ToplevelState.MINIMIZED)) != 0) {
            current_width = surface.get_width ();
            current_height = surface.get_height ();
        } else {
            get_default_size (out current_width, out current_height);
        }
    }

    /* Handlers rather than overrides of the vfuncs: base.realize () would be GtkNative's realize () */
    private void realized (Gtk.Widget widget) {
        ((Gdk.Toplevel) get_surface ()).compute_size.connect (compute_size_cb);
    }

    private void unrealizing (Gtk.Widget widget) {
        ((Gdk.Toplevel) get_surface ()).compute_size.disconnect (compute_size_cb);
    }

    private bool should_save_window_state () {
        if (_is_popup)
            return false;

        if (Ephy.profile_dir_is_default () ||
            Ephy.EmbedShell.get_default ().mode == Ephy.EmbedShellMode.APPLICATION) {
            /* The goal here is to save the window size in GSettings if it is the final
             * window. At this point, it's already being destroyed and isn't included in
             * the count of active windows. */
            unowned Ephy.Shell? shell = Ephy.Shell.get_default ();
            return shell != null && shell.get_n_windows () == 0;
        }

        return false;
    }

    /* Location */

    private void sync_user_input_cb (GLib.Object object, GLib.ParamSpec pspec) {
        GLib.debug ("sync_user_input_cb");

        if (updating_address)
            return;

        unowned string? address = ((Ephy.LocationController) object).address;

        updating_address = true;
        assert (active_embed != null);
        active_embed.web_view.typed_address = address;
        updating_address = false;
    }

    private unowned Ephy.Embed? controller_open_link_cb (Ephy.Link controller,
                                                         string? address,
                                                         Ephy.Embed? embed,
                                                         Ephy.LinkFlags flags) {
        return open (address, embed, flags);
    }

    private void setup_location_controller () {
        location_controller = (Ephy.LocationController) GLib.Object.new (typeof (Ephy.LocationController),
                                                                         "window", this,
                                                                         "title-widget", header_bar.get_title_widget ());
        location_controller.notify["address"].connect (sync_user_input_cb);
        location_controller.open_link.connect (controller_open_link_cb);
    }

    /* Downloads */

    private void download_start_toast_dismissed_cb () {
        download_start_toast = null;
    }

    private void download_added_cb (Ephy.Download download) {
        var toast = new Adw.Toast (_("Download started"));
        download_start_toast = toast;
        toast.dismissed.connect (download_start_toast_dismissed_cb);
        toast_overlay.add_toast ((owned) toast);
    }

    private static void connect_open_folder (Adw.Toast toast, GLib.File file) {
        GLib.File folder_file = file;

        toast.button_clicked.connect (() => {
            var launcher = new Gtk.FileLauncher (folder_file);
            unowned Gtk.Window? active_window = Ephy.Shell.get_default ().get_active_window ();

            launcher.open_containing_folder.begin (active_window, null, (object, result) => {
                try {
                    launcher.open_containing_folder.end (result);
                } catch (GLib.Error error) {
                    C.warning ("Failed to open containing folder: %s", error.message);
                }
            });
        });
    }

    /* Every window hears of it; only the most recently used one says so */
    private bool shows_app_toasts () {
        foreach (unowned Gtk.Window window in Ephy.Shell.get_default ().get_windows ()) {
            if (window is Ephy.Window)
                return window == this;
        }

        return false;
    }

    private void download_completed_cb (Ephy.DownloadsManager downloads_manager, Ephy.Download download) {
        var toast = new Adw.Toast (_("Download finished"));
        unowned string? path = download.destination;

        if (path == null || !shows_app_toasts ())
            return;

        if (download_start_toast != null)
            download_start_toast.dismiss ();
        toast.button_label = _("_Open Folder");

        connect_open_folder (toast, GLib.File.new_for_path (path));
        toast_overlay.add_toast ((owned) toast);
    }

    /* Passwords */

    private static unowned Ephy.Shell? save_password_shell;

    private static void save_password_cb (Ephy.EmbedShell embed_shell, void* data) {
        /* This owns the data: it is freed with the dialog, or here if there is none */
        void* taken = data;
        Ephy.PasswordRequestData request_data = (Ephy.PasswordRequestData) (owned) taken;
        unowned Gtk.Window? window = Ephy.Shell.get_default ().get_active_window ();

        if (window == null || !window.get_visible ())
            return;

        unowned string where = Ephy.EmbedShell.get_default ().syncs_passwords ()
            ? _("Passwords are saved on your device and in Mauborgne. Deleting one here does not delete it from Mauborgne.")
            : _("Passwords are saved only on your device and can be removed at any time.");
        var dialog = Ephy.message_dialog_new (window, _("Save Password?"), where,
                                              "dialog-password");
        Ephy.message_dialog_add_button (dialog, _("Not Now"), Response.CLOSE);
        Ephy.message_dialog_add_button (dialog, _("Never Save"), Response.REJECT, "destructive-action");
        Ephy.message_dialog_add_button (dialog, _("Save"), Response.ACCEPT, "suggested-action");

        var prefs_group = new Adw.PreferencesGroup ();
        prefs_group.hexpand = true;
        dialog.custom_bin.append (prefs_group);

        string? detected_username = request_data.username;
        if (request_data.username != null) {
            var username_entry = new Adw.EntryRow ();
            username_entry.title = _("Username");
            username_entry.text = request_data.username;
            prefs_group.add (username_entry);
            username_entry.changed.connect ((entry) => {
                request_data.username = entry.get_text ();
            });
        }

        var password_entry = new Adw.PasswordEntryRow ();
        password_entry.title = _("Password");
        password_entry.text = request_data.password;
        prefs_group.add (password_entry);
        password_entry.changed.connect ((entry) => {
            request_data.password = entry.get_text ();
        });

        dialog.response.connect ((response) => {
            if (response == Response.REJECT) {
                Ephy.EmbedShell.get_default ().get_permissions_manager ().set_permission (Ephy.PermissionType.SAVE_PASSWORD,
                                                                                           request_data.origin,
                                                                                           Ephy.Permission.DENY);
            }

            if (response != Response.ACCEPT)
                return;

            unowned Ephy.PasswordManager manager = Ephy.EmbedShell.get_default ().get_password_manager ();
            if (request_data.username != detected_username) {
                /* Not the account the page named, whose saved login stays as it is */
                manager.save_login (request_data.origin, request_data.target_origin, request_data.username,
                                    request_data.password, request_data.usernameField, request_data.passwordField);
            } else {
                manager.save (request_data.origin, request_data.target_origin, request_data.username,
                              request_data.username, request_data.password, request_data.usernameField,
                              request_data.passwordField, request_data.isNew);
            }
            Ephy.offer_password_sync.begin (Ephy.Shell.get_default ().get_active_window ());
        });
        Ephy.message_dialog_present (dialog, Response.CLOSE, true);
    }

    /* Overview, sidebar and scrolling */

    private void notify_overview_open_cb () {
        bool overview_open = overview.open;
        string[] win_actions = {
            "bookmarks",
            "browse-with-caret",
            "location",
            "location-search",
            "select-all",
            "toggle-inspector",
            "toggle-reader-mode"
        };
        string[] toolbar_actions = {
            "reload-bypass-cache",
            "navigation-back",
            "navigation-forward"
        };

        foreach (unowned string name in win_actions)
            ephy_action_change_sensitivity_flags (lookup_action_in ("win", name), SENS_FLAG_IS_OVERVIEW, overview_open);

        lookup_action_in ("toolbar", "reload").set_enabled (!overview_open);

        foreach (unowned string name in toolbar_actions)
            ephy_action_change_sensitivity_flags (lookup_action_in ("toolbar", name), SENS_FLAG_IS_OVERVIEW, overview_open);

        set_default_actions_sensitive (SENS_FLAG_IS_OVERVIEW, overview_open);
    }

    private void show_sidebar_cb () {
        bool shown = overlay_split_view.show_sidebar;
        unowned Adw.TabView view = tab_view.get_tab_view ();
        string[] win_actions = {
            "home",
            "new-tab",
            "location",
            "location-search",
            "tabs-view",
            "show-downloads",
            "zoom-in",
            "zoom-out",
            "zoom-normal",
            "toggle-inspector",
            "toggle-reader-mode"
        };
        string[] toolbar_actions = {
            "stop",
            "reload",
            "reload-bypass-cache",
            "navigation-back",
            "navigation-forward"
        };
        string[] tab_actions = { "close", "duplicate" };

        foreach (unowned string name in win_actions)
            ephy_action_change_sensitivity_flags (lookup_action_in ("win", name), SENS_FLAG_IS_SIDEBAR, shown);
        foreach (unowned string name in toolbar_actions)
            ephy_action_change_sensitivity_flags (lookup_action_in ("toolbar", name), SENS_FLAG_IS_SIDEBAR, shown);
        foreach (unowned string name in tab_actions)
            ephy_action_change_sensitivity_flags (lookup_action_in ("tab", name), SENS_FLAG_IS_SIDEBAR, shown);

        if (shown) {
            view.shortcuts = Adw.TabViewShortcuts.NONE;
        } else {
            view.shortcuts = Adw.TabViewShortcuts.ALL_SHORTCUTS;
            view.remove_shortcuts (Adw.TabViewShortcuts.CONTROL_HOME | Adw.TabViewShortcuts.CONTROL_END |
                                   Adw.TabViewShortcuts.CONTROL_SHIFT_HOME | Adw.TabViewShortcuts.CONTROL_SHIFT_END);
        }

        set_default_actions_sensitive (SENS_FLAG_IS_SIDEBAR, shown);
    }

    private unowned Adw.TabPage create_tab_cb () {
        unowned Adw.TabView view = tab_view.get_tab_view ();

        window_cmd_new_tab (null, null, this);

        return view.selected_page;
    }

    private bool scroll_cb (double dx, double dy) {
        action_bar_revealer.reveal_child = dy < 0;

        return false;
    }

    private void pan_cb (Gtk.PanDirection direction, double offset) {
        action_bar_revealer.reveal_child = direction == Gtk.PanDirection.DOWN;
    }

    private void shortcuts_action_cb () {
        unowned Adw.Dialog? dialog = get_visible_dialog ();

        /* The action is the application's: only the window showing the dialog has something to add */
        if (!(dialog is Adw.ShortcutsDialog))
            return;

        if (Ephy.can_install_web_apps ()) {
            var section = new Adw.ShortcutsSection (C_("shortcuts dialog", "Web App"));
            var item = new Adw.ShortcutsItem (C_("shortcuts dialog", "Install Site as Web App"), "<Shift><Primary>A");

            section.add ((owned) item);
            ((Adw.ShortcutsDialog) dialog).add ((owned) section);
        }

        /* Oculus: only where Ask is there: not with AI off, nor in private windows */
        if (action_groups.get ("win").lookup_action ("toggle-ask") != null) {
            var section = new Adw.ShortcutsSection (C_("shortcuts dialog", "Ask"));
            var item = new Adw.ShortcutsItem (C_("shortcuts dialog", "Ask About This Page"), "<Primary><Alt>A");

            section.add ((owned) item);
            ((Adw.ShortcutsDialog) dialog).add ((owned) section);
        }
    }

    /* Oculus: Ask about this page (ADR 0040, oculus/ask.vala). The pane reads the page itself; the window only tells
     * it which page is open. */
    private static void install_ask (Window window) {
        /* The pane must not keep its own window alive */
        unowned Window weak_window = window;
        unowned Adw.ToastOverlay overlay = window.toast_overlay;
        Gtk.Widget content = overlay.child;

        overlay.child = null;
        var host = new Oculus.AskHost (content, window.action_groups.get ("win"), () => {
            return weak_window.active_embed != null ? (WebKit.WebView) weak_window.active_embed.web_view : null;
        });
        overlay.child = host;
        host.follow (window, "active-child");
    }

    /* Actions and accelerators */

    private void add_entries (string prefix, WindowActionEntry[] entries) {
        var group = new GLib.SimpleActionGroup ();

        foreach (unowned WindowActionEntry? entry in entries) {
            GLib.VariantType? parameter_type = entry.parameter_type != null ? new GLib.VariantType (entry.parameter_type) : null;
            GLib.SimpleAction action;

            if (entry.state != null) {
                try {
                    action = new GLib.SimpleAction.stateful (entry.name, parameter_type,
                                                             GLib.Variant.parse (null, entry.state));
                } catch (GLib.Error error) {
                    assert_not_reached ();
                }
            } else {
                action = new GLib.SimpleAction (entry.name, parameter_type);
            }

            connect_entry (action, entry.activate, entry.change_state, (void*) this);
            group.add_action (action);
        }

        action_groups.insert (prefix, group);
    }

    /* Static, with a bare pointer: the window owns its actions, so their handlers must not hold it */
    private static void connect_entry (GLib.SimpleAction action, WindowActionFunc? activate,
                                       WindowActionFunc? change_state, void* window) {
        if (activate != null) {
            action.activate.connect ((source, parameter) => {
                activate (source, parameter, window);
            });
        }

        if (change_state != null) {
            action.change_state.connect ((source, value) => {
                change_state (source, value, window);
            });
        }
    }

    private void add_window_actions () {
        WindowActionEntry[] window_entries = {
            { "page-menu", window_cmd_page_menu },
            { "new-tab", window_cmd_new_tab },
            { "open", window_cmd_open },
            { "save-as", window_cmd_save_as },
            { "save-as-application", window_cmd_save_as_application },
            { "screenshot", window_cmd_screenshot },
            { "show-overview-undo-toast", window_cmd_show_overview_undo_toast, "s" },
            { "undo-overview-remove", window_cmd_undo_overview_remove, "s" },
            { "open-application-manager", window_cmd_open_application_manager },
            { "undo", window_cmd_undo },
            { "redo", window_cmd_redo },
            { "cut", window_cmd_cut },
            { "copy", window_cmd_copy },
            { "paste", window_cmd_paste },
            { "paste-as-plain-text", window_cmd_paste_as_plain_text },
            { "delete", window_cmd_delete },
            { "zoom-in", window_cmd_zoom_in },
            { "zoom-out", window_cmd_zoom_out },
            { "zoom-normal", window_cmd_zoom_normal },
            { "print", window_cmd_print },
            { "find", window_cmd_find },
            { "find-prev", window_cmd_find_prev },
            { "find-next", window_cmd_find_next },
            { "bookmark-page", window_cmd_bookmark_page },
            { "bookmarks", window_cmd_bookmarks },
            { "add-search-engine", window_cmd_add_search_engine, "as" },
            { "show-downloads", window_cmd_show_downloads },
            { "encoding", window_cmd_encoding },
            { "privacy-report", window_cmd_privacy_report },
            { "passwords", window_cmd_passwords },
            { "page-source", window_cmd_page_source },
            { "toggle-inspector", window_cmd_toggle_inspector },
            { "security-permissions", window_cmd_security_and_permissions },
            { "generate-password", window_cmd_generate_password, "t" },

            { "select-all", window_cmd_select_all },

            { "location", window_cmd_go_location },
            { "location-search", window_cmd_location_search },
            { "copy-location", window_cmd_copy_location },
            { "home", window_cmd_go_home },
            { "tabs-view", window_cmd_go_tabs_view },
            { "switch-new-tab", window_cmd_switch_new_tab },

            /* Toggle actions */
            { "toggle-reader-mode", null, null, "false", window_cmd_toggle_reader_mode },
            { "browse-with-caret", null, null, "false", window_cmd_change_browse_with_caret_state },
            { "fullscreen", null, null, "false", window_cmd_change_fullscreen_state }
        };

        WindowActionEntry[] tab_entries = {
            { "duplicate", window_cmd_tabs_duplicate },
            { "close", window_cmd_tabs_close },
            { "close-left", window_cmd_tabs_close_left },
            { "close-right", window_cmd_tabs_close_right },
            { "close-others", window_cmd_tabs_close_others },
            { "reload-all", window_cmd_tabs_reload_all_tabs },
            { "pin", window_cmd_tabs_pin },
            { "unpin", window_cmd_tabs_unpin },
            { "mute", null, null, "false", window_cmd_change_tabs_mute_state }
        };

        WindowActionEntry[] toolbar_entries = {
            { "duplicate-tab", window_cmd_tabs_duplicate },
            { "navigation-back", window_cmd_navigation },
            { "navigation-back-new-tab", window_cmd_navigation_new_tab },
            { "navigation-forward", window_cmd_navigation },
            { "navigation-forward-new-tab", window_cmd_navigation_new_tab },
            { "homepage-new-tab", window_cmd_homepage_new_tab },
            { "new-tab-from-clipboard", window_cmd_new_tab_from_clipboard },

            { "stop", window_cmd_stop },
            { "reload", window_cmd_reload },
            { "reload-bypass-cache", window_cmd_reload_bypass_cache },
            { "always-stop", window_cmd_stop },
            { "combined-stop-reload", window_cmd_combined_stop_reload, null, "false", change_combined_stop_reload_state }
        };

        WindowActionEntry[] popup_entries = {
            { "context-bookmark-page", window_cmd_bookmark_page },
            /* Links. */
            { "open-link-in-new-window", context_cmd_link_in_new_window },
            { "open-link-in-new-tab", context_cmd_link_in_new_tab },
            { "open-link-in-incognito-window", context_cmd_link_in_incognito_window },
            { "download-link-as", context_cmd_download_link_as },
            { "copy-link-address", context_cmd_copy_link_address },
            { "copy-email-address", context_cmd_copy_link_address },
            { "send-via-email", context_cmd_send_via_email },
            { "add-link-to-bookmarks", context_cmd_add_link_to_bookmarks },

            /* Images. */
            { "view-image", context_cmd_view_image_in_new_tab },
            { "copy-image-location", context_cmd_copy_image_location },
            { "save-image-as", context_cmd_save_image_as },
            { "set-image-as-background", context_cmd_set_image_as_background },

            /* Video. */
            { "open-video-in-new-window", context_cmd_media_in_new_window },
            { "open-video-in-new-tab", context_cmd_media_in_new_tab },
            { "save-video-as", context_cmd_save_media_as },
            { "copy-video-location", context_cmd_copy_media_location },

            /* Audio. */
            { "open-audio-in-new-window", context_cmd_media_in_new_window },
            { "open-audio-in-new-tab", context_cmd_media_in_new_tab },
            { "save-audios-as", context_cmd_save_media_as },
            { "copy-audio-location", context_cmd_copy_media_location },

            /* Selection */
            { "search-selection", context_cmd_search_selection, "s" },
            { "open-selection", context_cmd_open_selection, "s" },
            { "open-selection-in-new-tab", context_cmd_open_selection_in_new_tab, "s" },
            { "open-selection-in-new-window", context_cmd_open_selection_in_new_window, "s" },
            { "open-selection-in-incognito-window", context_cmd_open_selection_in_incognito_window, "s" }
        };

        add_entries ("win", window_entries);
        add_entries ("tab", tab_entries);
        add_entries ("toolbar", toolbar_entries);
        add_entries ("popup", popup_entries);

        action_groups.foreach ((prefix, group) => {
            insert_action_group (prefix, group);
        });
    }

    private void add_action_labels () {
        action_labels = new GLib.HashTable<string, string> (GLib.str_hash, GLib.str_equal);

        /* Undo, redo. */
        action_labels.insert ("undo", N_("_Undo"));
        action_labels.insert ("redo", N_("Re_do"));

        /* Edit. */
        action_labels.insert ("cut", N_("Cu_t"));
        action_labels.insert ("copy", N_("_Copy"));
        action_labels.insert ("paste", N_("_Paste"));
        action_labels.insert ("paste-as-plain-text", N_("_Paste Text Only"));
        action_labels.insert ("select-all", N_("Select _All"));
        action_labels.insert ("ask-selection", N_("As_k About Selection"));
        action_labels.insert ("generate-password", N_("Generate _Password"));

        action_labels.insert ("send-via-email", N_("S_end Link by Email…"));
        action_labels.insert ("add-link-to-bookmarks", N_("Add _Link to Bookmarks"));

        action_labels.insert ("reload", N_("_Reload"));
        action_labels.insert ("navigation-back", N_("_Back"));
        action_labels.insert ("navigation-forward", N_("_Forward"));

        /* Bookmarks */
        action_labels.insert ("context-bookmark-page", N_("Add Boo_kmark…"));

        /* Links. */
        action_labels.insert ("open-link-in-new-window", N_("Open Link in New _Window"));
        action_labels.insert ("open-link-in-new-tab", N_("Open Link in New _Tab"));
        action_labels.insert ("open-link-in-incognito-window", N_("Open Link in I_ncognito Window"));
        action_labels.insert ("download-link-as", N_("_Save Link As…"));
        action_labels.insert ("copy-link-address", N_("_Copy Link Address"));
        action_labels.insert ("copy-email-address", N_("_Copy E-mail Address"));

        /* Images. */
        action_labels.insert ("view-image", N_("View _Image in New Tab"));
        action_labels.insert ("copy-image-location", N_("Copy I_mage Address"));
        action_labels.insert ("save-image-as", N_("_Save Image As…"));
        action_labels.insert ("set-image-as-background", N_("Set as _Wallpaper"));

        /* Video. */
        action_labels.insert ("open-video-in-new-window", N_("Open Video in New _Window"));
        action_labels.insert ("open-video-in-new-tab", N_("Open Video in New _Tab"));
        action_labels.insert ("save-video-as", N_("_Save Video As…"));
        action_labels.insert ("copy-video-location", N_("_Copy Video Address"));

        /* Audio. */
        action_labels.insert ("open-audio-in-new-window", N_("Open Audio in New _Window"));
        action_labels.insert ("open-audio-in-new-tab", N_("Open Audio in New _Tab"));
        action_labels.insert ("save-audios-as", N_("_Save Audio As…"));
        action_labels.insert ("copy-audio-location", N_("_Copy Audio Address"));

        /* Selection */
        action_labels.insert ("search-selection", "search-selection-placeholder");
        action_labels.insert ("open-selection", "open-selection-placeholder");

        action_labels.insert ("save-as", N_("Save Pa_ge As…"));
        action_labels.insert ("screenshot", N_("_Take Screenshot…"));
        action_labels.insert ("page-source", N_("_Page Source"));
    }

    private static void set_accels () {
        var app = (Gtk.Application) GLib.Application.get_default ();

        /* Browser-reserved shortcuts that must always be handled by the window before
         * web content sees them (registered in GTK_PHASE_CAPTURE via GtkApplication).
         */
        app.set_accels_for_action ("win.new-tab", { "<Primary>T" });
        app.set_accels_for_action ("win.location", { "F6", "Go", "OpenURL" });
        app.set_accels_for_action ("win.home", { "<alt>Home" });
        app.set_accels_for_action ("tab.close", { "<Primary>W" });

        if (Gtk.Widget.get_default_direction () == Gtk.TextDirection.LTR) {
            app.set_accels_for_action ("toolbar.navigation-back", { "<alt>Left", "<alt>KP_Left", "<alt>KP_4", "Back" });
            app.set_accels_for_action ("toolbar.navigation-forward", { "<alt>Right", "<alt>KP_Right", "<alt>KP_6", "Forward" });
        } else {
            app.set_accels_for_action ("toolbar.navigation-back", { "<alt>Right", "<alt>KP_Right", "<alt>KP_6", "Back" });
            app.set_accels_for_action ("toolbar.navigation-forward", { "<alt>Left", "<alt>KP_Left", "<alt>KP_4", "Forward" });
        }
    }

    private void add_bubble_accel (string action_and_target, string[] accelerators) {
        foreach (unowned string accelerator in accelerators) {
            var trigger = Gtk.ShortcutTrigger.parse_string (accelerator);
            assert (trigger != null);

            bubble_shortcut_controller.add_shortcut (new Gtk.Shortcut (trigger, new Gtk.NamedAction (action_and_target)));
        }
    }

    /* Website-overridable shortcuts handled in GTK_PHASE_BUBBLE so that the
     * focused WebKitWebView receives key events first and the browser only handles
     * them if the web page does not.
     */
    private void add_bubble_accels () {
        /* Page Menu accels */
        add_bubble_accel ("win.page-menu", { "F10" });
        add_bubble_accel ("win.open", { "<Primary>O" });
        add_bubble_accel ("win.save-as", { "<Primary>S" });
        add_bubble_accel ("win.save-as-application", { "<shift><Primary>A" });
        add_bubble_accel ("win.screenshot", { "<shift><Primary>S" });
        add_bubble_accel ("win.undo", { "<Primary>Z" });
        add_bubble_accel ("win.redo", { "<shift><Primary>Z" });
        add_bubble_accel ("win.copy", { "<Primary>C" });
        add_bubble_accel ("win.cut", { "<Primary>X" });
        add_bubble_accel ("win.paste", { "<Primary>V" });
        add_bubble_accel ("win.paste-as-plain-text", { "<shift><Primary>V" });
        add_bubble_accel ("win.zoom-in", { "<Primary>plus", "<Primary>KP_Add", "<Primary>equal", "ZoomIn" });
        add_bubble_accel ("win.zoom-out", { "<Primary>minus", "<Primary>KP_Subtract", "ZoomOut" });
        add_bubble_accel ("win.zoom-normal", { "<Primary>0", "<Primary>KP_0" });
        add_bubble_accel ("win.print", { "<Primary>P" });
        add_bubble_accel ("win.find", { "<Primary>F" });
        add_bubble_accel ("win.find-prev", { "<shift><Primary>G" });
        add_bubble_accel ("win.find-next", { "<Primary>G" });
        add_bubble_accel ("win.bookmark-page", { "AddFavorite", "<Primary>D" });
        add_bubble_accel ("win.bookmarks", { "<alt><Primary>D" });
        add_bubble_accel ("win.show-downloads", { "<shift><Primary>Y" });
        add_bubble_accel ("win.page-source", { "<Primary>U" });
        add_bubble_accel ("win.toggle-inspector", { "<shift><Primary>I", "F12" });
        add_bubble_accel ("win.toggle-reader-mode", { "<alt><Primary>r" });

        add_bubble_accel ("win.select-all", { "<Primary>A" });

        add_bubble_accel ("win.send-to", { "Send" });
        add_bubble_accel ("win.location", { "<Primary>L", "<alt>D" });
        add_bubble_accel ("win.location-search", { "<Primary>K" });
        add_bubble_accel ("win.copy-location", { "<shift><Primary>C" });
        add_bubble_accel ("win.tabs-view", { "<shift><Primary>O" });

        /* Toggle actions */
        add_bubble_accel ("win.browse-with-caret", { "F7" });
        add_bubble_accel ("win.fullscreen", { "F11" });

        /* Navigation */
        add_bubble_accel ("toolbar.stop", { "Escape", "Stop" });
        add_bubble_accel ("toolbar.reload", { "<Primary>R", "F5", "Refresh", "Reload" });
        add_bubble_accel ("toolbar.reload-bypass-cache", { "<shift><Primary>R", "<shift>F5" });

        /* Tabs */
        add_bubble_accel ("tab.duplicate", { "<shift><Primary>K" });
        add_bubble_accel ("tab.mute", { "<Primary>M" });
    }

    private static bool browse_with_caret_get_mapping (GLib.Value value, GLib.Variant variant, void* data) {
        value.set_variant (variant);

        return true;
    }

    public override void constructed () {
        base.constructed ();

        cancellable = new GLib.Cancellable ();
        action_groups = new GLib.HashTable<string, GLib.SimpleActionGroup> (GLib.str_hash, GLib.str_equal);

        add_window_actions ();
        add_action_labels ();
        set_accels ();

        setup_tab_view ();
        overview.view = tab_view.get_tab_view ();
        tab_view.set_tab_overview (overview);
        tab_bar.view = tab_view.get_tab_view ();
        tab_view.set_tab_bar (tab_bar);

        unowned Ephy.Shell shell = Ephy.Shell.get_default ();
        var mode = shell.mode;

        /* Once for all windows, or every window would ask about the same password */
        if (save_password_shell != shell) {
            save_password_shell = shell;
            shell.password_form_submitted.connect (save_password_cb);
        }

        /* Setup incognito mode style */
        if (mode == Ephy.EmbedShellMode.INCOGNITO)
            add_css_class ("incognito-mode");
        else if (mode == Ephy.EmbedShellMode.AUTOMATION)
            add_css_class ("automation-mode");

        setup_location_controller ();

        /* Oculus: Ask about this page, in ordinary browser windows (also with --profile) only: not in private windows,
         * web apps or automation */
        if (mode == Ephy.EmbedShellMode.BROWSER || mode == Ephy.EmbedShellMode.STANDALONE)
            install_ask (this);

        /* other notifiers */
        var shortcuts = (GLib.SimpleAction) shell.lookup_action ("shortcuts");
        if (shortcuts != null)
            shortcuts.activate.connect (shortcuts_action_cb);

        /* Get only, so there is no set mapping */
        GLib.SettingsBindSetMappingShared? no_set_mapping = null;
        Ephy.settings_get (Prefs.EPHY_PREFS_SCHEMA).bind_with_mapping (
            Prefs.EPHY_PREFS_ENABLE_CARET_BROWSING,
            lookup_action_in ("win", "browse-with-caret"), "state",
            GLib.SettingsBindFlags.GET | GLib.SettingsBindFlags.GET_NO_CHANGES,
            browse_with_caret_get_mapping, no_set_mapping, null, null);

        /* Disable actions not needed for popup mode. */
        ephy_action_change_sensitivity_flags (lookup_action_in ("win", "new-tab"), SENS_FLAG_CHROME, _is_popup);
        ephy_action_change_sensitivity_flags (lookup_action_in ("popup", "open-link-in-new-tab"), SENS_FLAG_CHROME, _is_popup);

        Ephy.WindowChrome new_chrome = WINDOW_CHROME_ALL;

        if (mode == Ephy.EmbedShellMode.APPLICATION) {
            string[] disabled_actions = {
                "open",
                "save-as-application",
                "encoding",
                "toggle-reader-mode",
                "bookmark-page",
                "add-search-engine",
                "new-tab",
                "home",
                "location-search",
                "tabs-view",
                "open-application-manager"
            };

            location_controller.editable = false;

            ephy_action_change_sensitivity_flags (lookup_action_in ("popup", "context-bookmark-page"), SENS_FLAG_CHROME, true);

            foreach (unowned string name in disabled_actions)
                ephy_action_change_sensitivity_flags (lookup_action_in ("win", name), SENS_FLAG_CHROME, true);

            new_chrome &= ~(Ephy.WindowChrome.LOCATION | Ephy.WindowChrome.TABSBAR | Ephy.WindowChrome.BOOKMARKS);
        } else if (mode == Ephy.EmbedShellMode.INCOGNITO) {
            ephy_action_change_sensitivity_flags (lookup_action_in ("win", "privacy-report"), SENS_FLAG_CHROME, true);
        } else if (mode == Ephy.EmbedShellMode.AUTOMATION) {
            location_controller.editable = false;
        }

        mouse_gesture_controller = new Ephy.MouseGestureController (this);

        chrome = new_chrome;

        add_bubble_accels ();

        unowned Ephy.DownloadsManager downloads_manager = shell.get_downloads_manager ();
        downloads_manager.download_added.connect (download_added_cb);
        downloads_manager.download_completed.connect (download_completed_cb);
    }

    /* Public API */

    public unowned Ephy.TabView get_tab_view () {
        return tab_view;
    }

    public void toggle_tab_overview () {
        overview.open = !overview.open;
    }

    public unowned Gtk.Widget get_current_find_toolbar () {
        return active_embed.get_find_toolbar ();
    }

    /* Unlike ephy_web_view_load_url(), this activates the embed. */
    public void load_url (string url) {
        ((Ephy.Link) this).open (url, null, 0);
    }

    public void focus_location_entry () {
        if ((_chrome & Ephy.WindowChrome.LOCATION) == 0)
            return;

        unowned Ephy.TitleWidget title_widget = header_bar.get_title_widget ();

        if (title_widget is Ephy.LocationEntry)
            ((Ephy.LocationEntry) title_widget).focus_entry ();
    }

    /* Focuses the location entry and sets the text to the default search engine's bang. */
    public void location_search () {
        unowned GLib.Object entry = header_bar.get_title_widget ();
        unowned Ephy.EmbedShell embed_shell = (Ephy.EmbedShell) get_application ();
        unowned Ephy.SearchEngineManager manager = embed_shell.get_search_engine_manager ();
        Ephy.SearchEngine search_engine;

        if (Ephy.EmbedShell.get_default ().mode == Ephy.EmbedShellMode.INCOGNITO)
            search_engine = manager.incognito_engine;
        else
            search_engine = manager.default_engine;

        if (entry is Ephy.LocationEntry)
            ((Ephy.LocationEntry) entry).grab_focus_without_selecting ();

        string entry_text = search_engine.bang + " ";

        set_focus ((Gtk.Widget) entry);
        ((Gtk.Editable) entry).set_text (entry_text);
        ((Gtk.Editable) entry).set_position (entry_text.length);
    }

    public void copy_location () {
        if (active_embed == null)
            return;

        unowned string? address = get_location ();

        if (address == null || address == "")
            return;

        Gdk.Display.get_default ().get_clipboard ().set_text (address);

        toast_overlay.add_toast (new Adw.Toast (_("Page URL copied")));
    }

    /* A zoom of 1.0 corresponds to 100% zoom (normal size). */
    public void set_zoom (double zoom) {
        if (active_embed == null)
            return;

        unowned WebKit.WebView web_view = active_embed.web_view;
        double current_zoom = web_view.zoom_level;
        double level = zoom;

        if (level == Defines.ZOOM_IN)
            level = Ephy.zoom_get_changed_zoom_level ((float) current_zoom, 1);
        else if (level == Defines.ZOOM_OUT)
            level = Ephy.zoom_get_changed_zoom_level ((float) current_zoom, -1);

        /* Use default zoom value if zoom is not set */
        if (level == 0) {
            EmbedC.web_view_set_magnification (web_view, 1.0);
            level = Ephy.settings_get (Prefs.EPHY_PREFS_WEB_SCHEMA).get_double (Prefs.EPHY_PREFS_WEB_DEFAULT_ZOOM_LEVEL);
        }

        if (level != current_zoom)
            web_view.zoom_level = level;
    }

    public unowned WebKit.HitTestResult? get_context_event () {
        return context_event;
    }

    public unowned string? get_location () {
        return location_controller.address;
    }

    public void set_location (string? address) {
        if (updating_address)
            return;

        updating_address = true;
        location_controller.address = address;
        updating_address = false;
    }

    public unowned Ephy.LocationController get_location_controller () {
        return location_controller;
    }

    public unowned Gtk.Widget get_header_bar () {
        return header_bar;
    }

    public void handle_quit_with_modified_forms () {
        /* Closing may drop the last other reference while this is still running */
        Window alive = this;
        unowned Ephy.Shell shell = Ephy.Shell.get_default ();

        if (!shell.get_checking_modified_forms ()) {
            alive.force_close = true;
            alive.try_close ();
            alive.force_close = false;
        } else {
            int windows = shell.get_num_windows_with_modified_forms ();

            shell.set_num_windows_with_modified_forms (windows - 1);
        }
    }

    public uint get_has_modified_forms () {
        return (uint) has_modified_forms;
    }

    private static void finish_window_close_after_modified_forms_check (ModifiedFormsData data) {
        /* Need to schedule future destruction of the EphyWindow to ensure its child
         * dialog that's displaying the close confirmation warning gets
         * destroyed first.
         */
        Window window = data.window;

        GLib.Idle.add (() => {
            window.handle_quit_with_modified_forms ();
            return false;
        });
        window.has_modified_forms = false;
    }

    private static void continue_window_close_after_modified_forms_check (ModifiedFormsData data) {
        data.window.checking_modified_forms = false;

        if (data.modified_embeds != null) {
            /* Jump to the current tab with modified forms */
            data.window.active_child = data.modified_embeds.data;

            data.modified_embeds.delete_link (data.modified_embeds);

            var dialog = construct_confirm_close_dialog (_("Leave Website?"),
                                                         _("A form was modified and has not been submitted"),
                                                         _("_Discard Form"), data.window);
            dialog.response.connect ((response) => {
                if (response == Response.ACCEPT) {
                    continue_window_close_after_modified_forms_check (data);
                    return;
                }

                unowned Ephy.Shell shell = Ephy.Shell.get_default ();

                data.window.has_modified_forms = false;
                shell.set_checking_modified_forms (false);
                shell.set_num_windows_with_modified_forms (0);
                /* Quitting was cancelled, so no window stays hidden */
                shell.restore_background_windows ();
            });
            Ephy.message_dialog_present (dialog, Response.CANCEL, false);

            return;
        }

        /* Quitting from the background may destroy the window, so hold it */
        Window window = data.window;
        if (window.check_and_run_downloads_in_background ())
            window.has_modified_forms = false;
        else
            finish_window_close_after_modified_forms_check (data);
    }

    private static void check_embed_modified_forms (ModifiedFormsData data, Ephy.Embed embed) {
        embed.web_view.has_modified_forms (null, (object, result) => {
            unowned Ephy.WebView view = (Ephy.WebView) object;

            data.embeds_to_check--;

            bool modified = false;
            try {
                modified = view.has_modified_forms_finish (result);
            } catch (GLib.Error error) {
            }

            if (modified) {
                data.modified_embeds.prepend (embed_of (view));
                data.window.has_modified_forms = true;
            }

            if (data.embeds_to_check > 0)
                return;

            continue_window_close_after_modified_forms_check (data);
        });
    }

    /* This checks an entire window to see if it contains any tab with
     * modified forms. There is an entirely separate codepath for checking whether
     * a single tab has modified forms, see tab_view_close_page_cb().
     */
    private void check_modified_forms () {
        var data = new ModifiedFormsData ();
        data.window = this;
        data.embeds_to_check = tab_view.n_pages;

        var tabs = get_children ();
        if (tabs == null)
            return;

        checking_modified_forms = true;

        foreach (unowned Ephy.Embed embed in tabs)
            check_embed_modified_forms (data, embed);
    }

    private static void confirm_close_with_multiple_tabs (Window window) {
        var dialog = construct_confirm_close_dialog (_("Close Multiple Tabs?"),
                                                     _("If this window is closed, all open tabs will be lost"),
                                                     _("C_lose Tabs"), window);
        unowned Window weak_window = window;

        dialog.response.connect ((response) => {
            if (response != Response.ACCEPT)
                return;

            weak_window.confirmed_close_with_multiple_tabs = true;
            ((Gtk.Window) weak_window).close ();
        });
        Ephy.message_dialog_present (dialog, Response.CANCEL, false);
    }

    public bool can_close () {
        /* We ignore the delete_event if the disable_quit lockdown has been set
         */
        if (is_fullscreen_lockdown () ||
            Ephy.settings_get (Prefs.EPHY_PREFS_LOCKDOWN_SCHEMA).get_boolean (Prefs.EPHY_PREFS_LOCKDOWN_QUIT))
            return false;

        if (checking_modified_forms) {
            /* stop window close */
            return false;
        }

        if (!force_close &&
            Ephy.settings_get (Prefs.EPHY_PREFS_SCHEMA).get_boolean (Prefs.EPHY_PREFS_WARN_ON_CLOSE_UNSUBMITTED_DATA) &&
            tab_view.n_pages > 0) {
            check_modified_forms ();
            /* stop window close */
            return false;
        }

        unowned Ephy.Shell shell = Ephy.Shell.get_default ();
        unowned Ephy.Session? session = shell.get_session ();
        if (shell.get_n_windows () > 1 &&
            tab_view.n_pages > 1 &&
            !(session != null && session.is_closing ()) &&
            !confirmed_close_with_multiple_tabs) {
            confirm_close_with_multiple_tabs (this);

            /* stop window close */
            return false;
        }

        if (shell.get_n_windows () == 1) {
            if (check_and_run_downloads_in_background ()) {
                /* stop window close */
                return false;
            }

            if (session != null)
                session.close ();
        }

        return true;
    }

    /* Tries to close the window, which might refuse because of ongoing downloads or unsubmitted forms. */
    [CCode (cname = "ephy_window_close")]
    public bool try_close () {
        bool closable = can_close ();

        if (closable)
            destroy ();

        return closable;
    }

    public void show_fullscreen_header_bar () {
        show_fullscreen_header_bar_flag = true;
    }

    [CCode (cname = "ephy_window_is_maximized")]
    public bool window_is_maximized () {
        return maximized_state;
    }

    [CCode (cname = "ephy_window_is_fullscreen")]
    public bool window_is_fullscreen () {
        return fullscreen_state;
    }

    /* False for fullscreen video, which is not the "full" fullscreen mode. */
    public bool is_fully_fullscreen () {
        return base.is_fullscreen () && show_fullscreen_header_bar_flag;
    }

    public uint64 get_uid () {
        return uid;
    }

    public unowned GLib.ActionGroup? get_action_group (string prefix) {
        return action_groups != null ? (GLib.ActionGroup?) action_groups.get (prefix) : null;
    }

    public unowned GLib.ListModel? get_search_engine_model () {
        return search_engine_model;
    }

    public bool get_sidebar_shown () {
        return overlay_split_view.show_sidebar;
    }

    private void drop_toast (GLib.Object tab) {
        if (switch_toast != null) {
            unowned Adw.Toast toast = switch_toast;
            switch_toast = null;
            toast.dismiss ();
        }
    }

    private void toast_dismissed_cb () {
        if (switch_to_tab != null)
            switch_to_tab.weak_unref (drop_toast);
        switch_to_tab = null;
    }

    public void switch_to_new_tab_toast (Gtk.Widget tab) {
        if (_adaptive_mode != Ephy.AdaptiveMode.NARROW)
            return;

        var toast = new Adw.Toast (_("New tab opened"));
        switch_toast = toast;
        toast.dismissed.connect (toast_dismissed_cb);
        switch_to_tab = tab;
        switch_to_tab.weak_ref (drop_toast);
        toast.button_label = _("Switch");
        toast.action_name = "win.switch-new-tab";
        toast_overlay.add_toast ((owned) toast);
    }

    public void switch_to_new_tab () {
        tab_view.select_page (switch_to_tab);
    }

    public bool get_show_sidebar () {
        return overlay_split_view.show_sidebar;
    }

    public void toggle_bookmarks () {
        bool state = !overlay_split_view.show_sidebar;
        overlay_split_view.show_sidebar = state;

        if (state) {
            bookmarks_dialog.set_is_editing (false);
            bookmarks_dialog.focus_search ();
        } else {
            bookmarks_dialog.clear_search ();

            /* Set the navigation flags so the buttons don't become sensitive when exiting. */
            set_navigation_flags (active_embed.web_view.get_navigation_flags ());
        }
    }

    public void add_toast (owned Adw.Toast toast) {
        toast_overlay.add_toast ((owned) toast);
    }
}

}
