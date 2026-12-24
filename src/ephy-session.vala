/*
 *  Copyright © 2002 Jorn Baayen
 *  Copyright © 2003, 2004 Marco Pesenti Gritti
 *  Copyright © 2003, 2004, 2005, 2006, 2008 Christian Persch
 *  Copyright © 2012 Igalia S.L.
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

/* EphySession: saves the open windows and tabs, restores them, and remembers closed tabs. */

namespace Ephy {

private const string SESSION_STATE = "type:session_state";

/* Lower than drawing events (HIGH_IDLE + 20), so that the main window is shown as soon as possible at startup */
private const int SESSION_LOAD_PRIORITY = GLib.Priority.HIGH_IDLE + 30;

private class TabViewTracker {
    private GLib.WeakRef view;

    public TabViewTracker (Ephy.TabView? tab_view) {
        view = GLib.WeakRef (tab_view);
    }

    public Ephy.TabView? get_tab_view () {
        return (Ephy.TabView?) view.get ();
    }

    public void set_tab_view (Ephy.TabView? tab_view) {
        view.set (tab_view);
    }
}

private class ClosedTab {
    public TabViewTracker tracker;
    public int position;
    public bool pinned;
    public string url;
    public WebKit.WebViewSessionState state;
}

private class SessionTab {
    public string? url;
    public string? title;
    public bool loading;
    public bool crashed;
    public bool pinned;
    public WebKit.WebViewSessionState? state;
}

private class SessionWindow {
    public int width;
    public int height;
    public bool is_maximized;
    public bool is_fullscreen;
    public GLib.List<SessionTab> tabs;
    public int active_tab;
}

/* What is written, collected in the main thread and written out in another one */
private class SaveData {
    public GLib.List<SessionWindow> windows;
}

/* Keeps the application running while a save is pending */
private class SaveHold {
    private unowned GLib.Application application;

    public SaveHold (GLib.Application application) {
        this.application = application;
        application.hold ();
    }

    ~SaveHold () {
        application.release ();
    }
}

private class SessionParser {
    private Ephy.Session session;
    private unowned Ephy.Window? window;
    private ulong destroy_id;
    private int active_tab;
    private bool is_first_tab;

    private const GLib.MarkupParser PARSER = {
        start_element,
        end_element,
        null,
        null,
        null
    };

    public SessionParser (Ephy.Session session) {
        this.session = session;
    }

    ~SessionParser () {
        /* This can only happen if the session state is malformed. */
        if (window != null)
            window.disconnect (destroy_id);
    }

    /* The context must not outlive this object */
    public GLib.MarkupParseContext create_context () {
        return new GLib.MarkupParseContext (PARSER, 0, this, null);
    }

    private void window_destroyed () {
        window = null;
    }

    private void parse_window (string[] names, string[] values) {
        int width = 0, height = 0;
        bool is_maximized = false;
        bool is_fullscreen = false;

        if (window != null) {
            /* This should only happen if the session state is malformed. */
            return;
        }

        var new_window = new Ephy.Window ();
        window = new_window;
        destroy_id = ((Gtk.Widget) window).destroy.connect (window_destroyed);

        for (int i = 0; names[i] != null; i++) {
            ulong int_value = 0;

            switch (names[i]) {
                case "width":
                    Ephy.string_to_int (values[i], &int_value);
                    width = (int) int_value;
                    break;
                case "height":
                    Ephy.string_to_int (values[i], &int_value);
                    height = (int) int_value;
                    break;
                case "is-maximized":
                    Ephy.string_to_int (values[i], &int_value);
                    is_maximized = int_value != 0;
                    break;
                case "is-fullscreen":
                    Ephy.string_to_int (values[i], &int_value);
                    is_fullscreen = int_value != 0;
                    break;
                case "active-tab":
                    Ephy.string_to_int (values[i], &int_value);
                    active_tab = (int) int_value;
                    break;
            }
        }

        if (width > 0 && height > 0)
            window.set_default_window_size (width, height);

        if (is_maximized)
            window.maximize ();

        if (is_fullscreen) {
            /* Treat fullscreen on session restore same as fullscreen action */
            window.show_fullscreen_header_bar ();
            window.fullscreen ();
        }
    }

    private void parse_embed (string[] names, string[] values) {
        unowned string? url = null;
        unowned string? title = null;
        unowned string? history = null;
        bool was_loading = false;
        bool crashed = false;
        bool is_blank_page = false;
        bool is_pin = false;

        if (window == null) {
            /* This can happen if the session is malformed, or if the window is
             * destroyed before the session finishes loading.
             */
            return;
        }

        unowned Adw.TabView tab_view = window.get_tab_view ().get_tab_view ();

        for (int i = 0; names[i] != null; i++) {
            switch (names[i]) {
                case "url":
                    url = values[i];
                    is_blank_page = url == "about:blank" || url == "about:overview";
                    break;
                case "title":
                    title = values[i];
                    break;
                case "loading":
                    was_loading = values[i] == "true";
                    break;
                case "crashed":
                    crashed = values[i] == "true";
                    break;
                case "history":
                    history = values[i];
                    break;
                case "pinned":
                    is_pin = values[i] == "true";
                    break;
            }
        }

        /* In the case that crash happens before we receive the URL from the server,
         * this will open an about:blank tab.
         * See http://bugzilla.gnome.org/show_bug.cgi?id=591294
         * Otherwise, if the web was fully loaded, it is reloaded again.
         */
        if ((!was_loading || is_blank_page) && !crashed) {
            var mode = Ephy.EmbedShell.get_default ().mode;
            bool delay_loading = false;
            WebKit.WebViewSessionState? state = null;

            if (mode == Ephy.EmbedShellMode.BROWSER || mode == Ephy.EmbedShellMode.STANDALONE) {
                delay_loading = Ephy.settings_get (Prefs.EPHY_PREFS_SCHEMA).get_boolean (
                    Prefs.EPHY_PREFS_RESTORE_SESSION_DELAYING_LOADS);
            }

            unowned Ephy.Embed embed = Ephy.Shell.get_default ().new_tab_full (title, null, window, null,
                                                                               Ephy.NewTabFlags.APPEND_LAST);

            tab_view.set_page_pinned (tab_view.get_page (embed), is_pin);

            unowned Ephy.WebView web_view = embed.web_view;
            if (history != null)
                state = new WebKit.WebViewSessionState (new GLib.Bytes.take (GLib.Base64.decode (history)));

            if (delay_loading) {
                var request = new WebKit.URIRequest (url);

                embed.set_delayed_load_request (request, state);
                web_view.set_placeholder (url, title);
            } else {
                if (state != null)
                    web_view.restore_session_state (state);

                unowned WebKit.BackForwardListItem? item = web_view.get_back_forward_list ().get_current_item ();
                if (item != null)
                    web_view.go_to_back_forward_list_item (item);
                else
                    web_view.load_url (url);
            }
        } else if (url != null && (was_loading || crashed)) {
            /* This page was loading during a UI process crash
             * (was_loading == TRUE) or a web process crash
             * (crashed == TRUE) and might make Epiphany crash again.
             */
            unowned Ephy.Embed embed = Ephy.Shell.get_default ().new_tab_full (title, null, window, null,
                                                                               Ephy.NewTabFlags.APPEND_LAST);

            embed.web_view.load_error_page (url, Ephy.WebViewErrorPage.PAGE_CRASH, null);
        }
    }

    private void start_element (GLib.MarkupParseContext context,
                                string element_name,
                                [CCode (array_length = false, array_null_terminated = true)] string[] names,
                                [CCode (array_length = false, array_null_terminated = true)] string[] values) throws GLib.MarkupError {
        if (element_name == "window") {
            parse_window (names, values);
            is_first_tab = true;
        } else if (element_name == "embed") {
            parse_embed (names, values);
        }
    }

    private void end_element (GLib.MarkupParseContext context, string element_name) throws GLib.MarkupError {
        if (element_name == "window") {
            if (window == null) {
                /* This can happen if the session is malformed, or if the window is
                 * destroyed before the session finishes loading.
                 */
                return;
            }

            if (is_first_tab) {
                /* No tabs were restored from session state. */
                unowned Ephy.Embed embed = Ephy.Shell.get_default ().new_tab (window, null, 0);
                embed.web_view.load_homepage ();
            }

            unowned Ephy.TabView tab_view = window.get_tab_view ();
            if (active_tab < tab_view.n_pages)
                tab_view.select_nth_page (active_tab);

            if (Ephy.EmbedShell.get_default ().mode != Ephy.EmbedShellMode.TEST) {
                unowned Ephy.Embed active_child = window.active_child;

                active_child.grab_focus ();
                window.update_entry_focus (active_child.web_view);
                window.visible = true;
            }

            Ephy.EmbedShell.get_default ().restored_window ();

            window.disconnect (destroy_id);
            window = null;
            active_tab = 0;
        } else if (element_name == "embed") {
            is_first_tab = false;
        }
    }
}

public sealed class Session : GLib.Object {
    private GLib.Queue<ClosedTab> closed_tabs;
    private uint save_source_id;
    private bool closing;
    private bool dont_save;
    private bool loaded_page;

    public bool can_undo_tab_closed {
        get {
            return !closed_tabs.is_empty ();
        }
    }

    construct {
        GLib.debug ("EphySession initializing");

        closed_tabs = new GLib.Queue<ClosedTab> ();

        unowned Ephy.Shell shell = Ephy.Shell.get_default ();
        shell.window_added.connect (window_added_cb);
        shell.window_removed.connect (window_removed_cb);
    }

    public override void dispose () {
        GLib.debug ("EphySession disposing");

        forget_closed_tabs ();

        base.dispose ();
    }

    /* Helper functions */

    private static GLib.File get_session_file (string filename) {
        if (filename == SESSION_STATE)
            return GLib.File.new_for_path (GLib.Path.build_filename (Ephy.profile_dir (), "session_state.xml"));

        return GLib.File.new_for_path (filename);
    }

    private static void session_delete () {
        try {
            get_session_file (SESSION_STATE).delete ();
        } catch (GLib.Error error) {
        }
    }

    private void load_changed_cb (WebKit.WebView view, WebKit.LoadEvent load_event) {
        if (((Ephy.WebView) view).has_load_failed ())
            return;

        if (load_event == WebKit.LoadEvent.FINISHED)
            loaded_page = true;

        save ();
    }

    /* Closed tabs */

    private void forget_closed_tabs () {
        while (!closed_tabs.is_empty ())
            closed_tabs.pop_head ();
    }

    public void undo_close_tab () {
        unowned Ephy.Embed? embed = null;
        unowned Ephy.Embed new_tab;
        unowned Ephy.Window window;
        Ephy.NewTabFlags flags = Ephy.NewTabFlags.JUMP;

        ClosedTab? tab = closed_tabs.pop_head ();
        if (tab == null)
            return;

        GLib.debug ("UNDO CLOSE TAB: %s", tab.url);
        Ephy.TabView? tab_view = tab.tracker.get_tab_view ();
        if (tab_view != null) {
            int n_pages = tab_view.n_pages;

            if (tab.pinned) {
                flags |= Ephy.NewTabFlags.PINNED;
            } else if (tab.position <= 0) {
                /* Just prepend in the first position. */
                flags |= Ephy.NewTabFlags.FIRST;
            } else if (tab.position < n_pages) {
                /* Append after the preceding tab. */
                embed = (Ephy.Embed) tab_view.get_nth_page (tab.position - 1);
                flags |= Ephy.NewTabFlags.APPEND_AFTER;
            } else {
                /* Position is out of bounds; append in the last position. */
                flags |= Ephy.NewTabFlags.APPEND_LAST;
            }

            window = (Ephy.Window) tab_view.get_root ();
            new_tab = Ephy.Shell.get_default ().new_tab (window, embed, flags);
        } else {
            var new_window = new Ephy.Window ();
            window = new_window;
            new_tab = Ephy.Shell.get_default ().new_tab (window, null, flags);
            tab.tracker.set_tab_view (window.get_tab_view ());
        }

        unowned Ephy.WebView web_view = new_tab.web_view;
        web_view.restore_session_state (tab.state);
        unowned WebKit.BackForwardListItem? item = web_view.get_back_forward_list ().get_current_item ();
        if (item != null)
            web_view.go_to_back_forward_list_item (item);
        else
            web_view.load_url (tab.url);

        new_tab.grab_focus ();
        window.present ();

        if (closed_tabs.is_empty ())
            notify_property ("can-undo-tab-closed");
    }

    private void tab_closed (Ephy.TabView? tab_view, Ephy.Embed embed, int position, bool pinned) {
        unowned Ephy.WebView view = embed.web_view;

        if (!view.can_go_back () && !view.can_go_forward () &&
            (view.is_blank || view.is_newtab () || view.is_overview ()))
            return;

        var tab = new ClosedTab ();
        tab.url = view.get_address ();
        tab.position = position;
        tab.pinned = pinned;

        foreach (unowned ClosedTab closed in closed_tabs.head) {
            if (closed.tracker.get_tab_view () == tab_view) {
                tab.tracker = closed.tracker;
                break;
            }
        }
        if (tab.tracker == null)
            tab.tracker = new TabViewTracker (tab_view);

        tab.state = ((Ephy.Embed) view.get_parent ().get_parent ().get_parent ()).get_session_state ();

        closed_tabs.push_head ((owned) tab);

        if (closed_tabs.get_length () == 1)
            notify_property ("can-undo-tab-closed");

        GLib.debug ("Added: %s to the list (%u elements)", view.get_address (), closed_tabs.get_length ());
    }

    /* Watching the windows */

    private void tab_view_page_attached_cb (Adw.TabView tab_view, Adw.TabPage page, int position) {
        ((Ephy.Embed) page.child).web_view.load_changed.connect (load_changed_cb);
    }

    private void tab_view_page_detached_cb (Adw.TabView tab_view, Adw.TabPage page, int position) {
        unowned Ephy.Embed embed = (Ephy.Embed) page.child;

        /* The EphyTabView will be NULL if closing the last tab of a window, which
         * indicates the window is being destroyed. This is OK.
         */
        unowned Ephy.TabView? ephy_tab_view = (Ephy.TabView?) tab_view.get_parent ();

        save ();

        embed.web_view.load_changed.disconnect (load_changed_cb);

        tab_closed (ephy_tab_view, embed, position, page.pinned);
    }

    private void tab_view_page_reordered_cb (Adw.TabView tab_view, Adw.TabPage page, int position) {
        save ();
    }

    private void tab_view_notify_selected_page_cb (GLib.Object tab_view, GLib.ParamSpec pspec) {
        save ();
    }

    private static void session_maybe_open_window () {
        /* FIXME: maybe just check for normal windows? */
        if (Ephy.Shell.get_default ().get_n_windows () == 0) {
            var window = new Ephy.Window ();

            ((Ephy.Link) window).open (null, null, Ephy.LinkFlags.HOME_PAGE);
        }
    }

    private void window_added_cb (Gtk.Window window) {
        save ();

        if (!(window is Ephy.Window))
            return;

        unowned Adw.TabView tab_view = ((Ephy.Window) window).get_tab_view ().get_tab_view ();
        tab_view.page_attached.connect (tab_view_page_attached_cb);
        tab_view.page_detached.connect (tab_view_page_detached_cb);
        tab_view.page_reordered.connect (tab_view_page_reordered_cb);
        tab_view.notify["selected-page"].connect_after (tab_view_notify_selected_page_cb);
    }

    private void window_removed_cb (Gtk.Window window) {
        save ();

        /* NOTE: since the window will be destroyed anyway, we don't need to
         * disconnect our signal handlers from its components.
         */
    }

    /* Saving */

    public void close () {
        GLib.debug ("ephy_session_close");

        /* If there's a save pending, cancel it and save the session now since
         * after closing the session the saving is no longer allowed.
         */
        if (save_source_id != 0) {
            GLib.Source.remove (save_source_id);
            save_source_id = 0;
        }

        if (closing)
            return;

        closing = true;

        save_timeout ();

        dont_save = true;
    }

    private SessionTab session_tab_new (Ephy.Embed embed, Ephy.TabView tab_view) {
        unowned Ephy.WebView web_view = embed.web_view;
        var error_page = web_view.get_error_page ();
        var tab = new SessionTab ();

        unowned string address = web_view.get_address ();
        /* Do not store ephy-about: URIs, they are not valid for loading. */
        if (address.has_prefix (Defines.EPHY_ABOUT_SCHEME)) {
            tab.url = "about" + address.substring (Defines.EPHY_ABOUT_SCHEME.length);
        } else if (address == "about:blank") {
            /* EphyWebView address is NULL between load_uri() and WEBKIT_LOAD_STARTED,
             * but WebKitWebView knows the pending API request URL, so use that instead of about:blank.
             */
            tab.url = web_view.get_uri ();
        } else {
            tab.url = address;
        }

        tab.title = embed.title;
        tab.loading = web_view.ephy_is_loading () && !embed.has_load_pending () && !closing;
        tab.crashed = error_page == Ephy.WebViewErrorPage.PAGE_CRASH || error_page == Ephy.WebViewErrorPage.PROCESS_CRASH;
        tab.state = embed.get_session_state ();
        tab.pinned = tab_view.get_is_pinned (embed);

        return tab;
    }

    private SessionWindow? session_window_new (Ephy.Window window) {
        var tabs = window.get_children ();

        /* Do not save an empty EphyWindow.
         * This only happens when the window was newly opened.
         */
        if (tabs == null)
            return null;

        var session_window = new SessionWindow ();
        window.get_default_size (out session_window.width, out session_window.height);
        session_window.is_maximized = window.window_is_maximized ();
        session_window.is_fullscreen = window.window_is_fullscreen ();

        unowned Ephy.TabView tab_view = window.get_tab_view ();
        foreach (unowned Ephy.Embed embed in tabs)
            session_window.tabs.append (session_tab_new (embed, tab_view));

        session_window.active_tab = tab_view.selected_index;

        return session_window;
    }

    private SaveData save_data_new () {
        var data = new SaveData ();

        foreach (unowned Gtk.Window window in Ephy.Shell.get_default ().get_windows ()) {
            var session_window = session_window_new ((Ephy.Window) window);
            if (session_window != null)
                data.windows.append ((owned) session_window);
        }

        return data;
    }

    private static bool should_save_url (string? url) {
        /* NULL URLs are possible when an invalid URL is opened by JS.
         * E.g. <script>win = window.open("blah", "WIN");</script>
         */
        if (url == null)
            return false;

        /* Blank URLs can occur in some situations. Just ignore these, as they
         * are harmless and not an indicator of a corrupted session.
         */
        if (url == "")
            return false;

        return !url.has_prefix ("blob:") && !url.has_prefix ("data:");
    }

    private static int write_tab (Xml.TextWriter writer, SessionTab tab) {
        int ret;

        if (!should_save_url (tab.url))
            return 0;

        ret = writer.start_element ("embed");
        if (ret < 0)
            return ret;

        ret = writer.write_attribute ("url", tab.url);
        if (ret < 0)
            return ret;

        ret = writer.write_attribute ("title", tab.title ?? "");
        if (ret < 0)
            return ret;

        if (tab.loading) {
            ret = writer.write_attribute ("loading", "true");
            if (ret < 0)
                return ret;
        }

        if (tab.pinned) {
            ret = writer.write_attribute ("pinned", "true");
            if (ret < 0)
                return ret;
        }

        if (tab.crashed) {
            ret = writer.write_attribute ("crashed", "true");
            if (ret < 0)
                return ret;
        }

        if (tab.state != null) {
            GLib.Bytes? bytes = tab.state.serialize ();
            if (bytes != null)
                writer.write_attribute ("history", GLib.Base64.encode (bytes.get_data ()));
        }

        return writer.end_element (); /* embed */
    }

    private static int write_window (Xml.TextWriter writer, SessionWindow window) {
        int ret;
        int last_pinned_tab = -1;
        var policy = Ephy.settings_get (Prefs.EPHY_PREFS_SCHEMA).get_enum (Prefs.EPHY_PREFS_RESTORE_SESSION_POLICY);
        bool only_pinned_tabs = policy == Ephy.PrefsRestoreSessionPolicy.CRASHED;

        if (only_pinned_tabs) {
            foreach (unowned SessionTab tab in window.tabs) {
                if (!tab.pinned)
                    break;
                last_pinned_tab++;
            }

            if (last_pinned_tab == -1)
                return 0;
        }

        ret = writer.start_element ("window");
        if (ret < 0)
            return ret;

        ret = writer.write_attribute ("width", window.width.to_string ());
        if (ret < 0)
            return ret;

        ret = writer.write_attribute ("height", window.height.to_string ());
        if (ret < 0)
            return ret;

        ret = writer.write_attribute ("is-maximized", window.is_maximized ? "1" : "0");
        if (ret < 0)
            return ret;

        ret = writer.write_attribute ("is-fullscreen", window.is_fullscreen ? "1" : "0");
        if (ret < 0)
            return ret;

        if (last_pinned_tab != -1 && window.active_tab >= last_pinned_tab)
            window.active_tab = last_pinned_tab + 1;

        ret = writer.write_attribute ("active-tab", window.active_tab.to_string ());
        if (ret < 0)
            return ret;

        /* It does not make sense to save a window without tabs. This probably
         * indicates Epiphany has crashed on startup. We would clobber the good
         * session state file if we were to continue.
         *
         * So, set a failure status here. If write_tab() is called in the loop below,
         * it will overwrite this.
         *
         * https://gitlab.gnome.org/GNOME/epiphany/-/issues/2825
         */
        ret = -1;

        foreach (unowned SessionTab tab in window.tabs) {
            /* Pinned tabs are sorted before unpinned tabs, so we can stop checking
             * after the first unpinned tab.
             */
            if (only_pinned_tabs && !tab.pinned)
                break;

            ret = write_tab (writer, tab);
            if (ret < 0)
                break;
        }
        if (ret < 0)
            return ret;

        if (only_pinned_tabs && last_pinned_tab != -1) {
            /* We are in EPHY_PREFS_RESTORE_SESSION_POLICY_NEVER with pinned tabs
             * Create a new overview page after the pinned tab
             */
            var overview_tab = new SessionTab ();
            overview_tab.url = "about:overview";
            overview_tab.title = "";

            write_tab (writer, overview_tab);
        }

        return writer.end_element (); /* window */
    }

    /* Returns the document, or null if it could not be written */
    private static string? write_session (SaveData data) {
        var buffer = new Xml.Buffer ();
        var writer = new Xml.TextWriter.memory (buffer);

        if (writer.set_indent (true) < 0 || writer.set_indent_string ("\t ") < 0 ||
            writer.start_document ("1.0") < 0 ||
            /* create and set the root node for the session */
            writer.start_element ("session") < 0)
            return null;

        /* iterate through all the windows */
        foreach (unowned SessionWindow window in data.windows) {
            if (write_window (writer, window) < 0)
                return null;
        }

        if (writer.end_element () < 0 || /* session */
            writer.end_document () < 0)
            return null;

        /* The writer buffers until it is freed */
        writer = null;

        return buffer.content ();
    }

    private static void save_session_sync (GLib.Task task,
                                           GLib.Object source_object,
                                           void* task_data,
                                           GLib.Cancellable? cancellable) {
        unowned SaveData data = (SaveData) task_data;
        string? contents = write_session (data);

        if (contents != null) {
            try {
                get_session_file (SESSION_STATE).replace_contents (contents.data, null, false, 0, null, null);
            } catch (GLib.Error error) {
                C.warning ("Error saving session: %s", error.message);
            }
        }

        task.return_boolean (true);
    }

    private void save_in_thread (owned SaveData data) {
        unowned Ephy.Shell shell = Ephy.Shell.get_default ();
        /* The data is freed by the callback, in the main thread
         * (https://gitlab.gnome.org/GNOME/glib/-/issues/1346) */
        SaveData save_data = data;

        shell.hold ();

        var task = new GLib.Task (this, null, (object, result) => {
            shell.release ();
            save_data = null;
        });
        task.set_task_data ((void*) save_data, null);
        task.run_in_thread (save_session_sync);
    }

    private bool save_timeout () {
        unowned Ephy.Shell shell = Ephy.Shell.get_default ();

        save_source_id = 0;

        if (!loaded_page)
            return false;

        var data = save_data_new ();

        if (shell.get_n_windows () == 0) {
            session_delete ();
            return false;
        }

        save_in_thread ((owned) data);

        return false;
    }

    public void save () {
        if (save_source_id != 0)
            return;

        if (dont_save)
            return;

        /* Schedule the save to occur one second in the future to ensure we don't
         * repeatedly write to disk when opening or closing many tabs at once.
         */
        var hold = new SaveHold (Ephy.Shell.get_default ());
        save_source_id = GLib.Timeout.add_seconds (1, () => {
            /* The closure holds the application until the source is gone */
            assert (hold != null);
            return save_timeout ();
        }, GLib.Priority.DEFAULT_IDLE);
    }

    /* Loading */

    public async bool load_from_stream (GLib.InputStream stream, GLib.Cancellable? cancellable) throws GLib.Error {
        unowned Ephy.Shell shell = Ephy.Shell.get_default ();
        var parser = new SessionParser (this);
        var context = parser.create_context ();
        var buffer = new uint8[1024];

        shell.hold ();
        dont_save = true;

        try {
            while (true) {
                ssize_t bytes_read = yield stream.read_async (buffer, SESSION_LOAD_PRIORITY, cancellable);
                if (bytes_read == 0)
                    break;

                context.parse ((string) buffer, bytes_read);
            }

            context.end_parse ();
        } catch (GLib.Error error) {
            dont_save = false;
            /* If the session fails to load for whatever reason,
             * delete the file and open an empty window.
             */
            session_delete ();
            session_maybe_open_window ();
            shell.release ();
            throw error;
        }

        dont_save = false;
        save ();
        shell.release ();

        return true;
    }

    public async bool load (string filename, GLib.Cancellable? cancellable) throws GLib.Error {
        unowned Ephy.Shell shell = Ephy.Shell.get_default ();

        GLib.debug ("ephy_session_load %s", filename);

        shell.hold ();

        try {
            var stream = yield get_session_file (filename).read_async (SESSION_LOAD_PRIORITY, cancellable);

            return yield load_from_stream (stream, cancellable);
        } finally {
            shell.release ();
        }
    }

    public async bool resume (GLib.Cancellable? cancellable) throws GLib.Error {
        GLib.debug ("ephy_session_resume");

        bool has_session_state = get_session_file (SESSION_STATE).query_exists ();

        /* If we are auto-resuming, and we never want to
         * restore the session, clobber the session state
         * file.
         */
        if (!has_session_state)
            session_maybe_open_window ();
        else if (Ephy.Shell.get_default ().get_n_windows () == 0)
            yield load (SESSION_STATE, cancellable);

        return true;
    }

    public void clear () {
        var windows = Ephy.Shell.get_default ().get_windows ().copy ();
        foreach (unowned Gtk.Window window in windows)
            window.destroy ();

        forget_closed_tabs ();

        save ();
    }

    public bool is_closing () {
        return closing;
    }
}

}
