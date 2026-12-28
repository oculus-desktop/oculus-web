/*
 *  Copyright © 2007 Xan Lopez
 *  Copyright © 2008 Jan Alonzo
 *  Copyright © 2009 Gustavo Noronha Silva
 *  Copyright © 2009 Igalia S.L.
 *  Copyright © 2009 Collabora Ltd.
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

namespace Ephy {

public enum EmbedTopWidgetPolicy {
    RETAIN_ON_TRANSITION,
    DESTROY_ON_TRANSITION
}

public sealed class Embed : Gtk.Box {
    private const int MAX_TITLE_LENGTH = 512; /* characters */
    /* The only statusbar context there is */
    private const uint TAB_MESSAGE_ID = 1;

    private class StatusbarMessage {
        public string text;
        public uint context_id;
        public uint message_id;
    }

    private Ephy.FindToolbar find_toolbar;
    private Gtk.Box top_widgets_vbox = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
    private GLib.SList<unowned Gtk.Widget> destroy_on_transition_list;
    private unowned Gtk.Overlay overlay;
    private unowned Gtk.Box welcome;
    private Ephy.HistoryService history_service;
    private ulong[] history_handler_ids = {};
    private GLib.Cancellable welcome_cancellable = new GLib.Cancellable ();
    private unowned Ephy.FloatingBar floating_bar;
    private unowned Gtk.ProgressBar? progress;
    private unowned Gtk.Label fullscreen_message_label;

    private string? _title;
    private WebKit.URIRequest? delayed_request;
    private WebKit.WebViewSessionState? delayed_state;
    private uint delayed_request_source_id;
    private string? typed_input;

    private GLib.List<StatusbarMessage> messages;

    private uint seq_message_id = 1;

    private uint pop_statusbar_later_source_id;
    private uint fullscreen_message_id;
    private uint clear_progress_source_id;

    private ulong status_handler_id;
    private ulong progress_update_handler_id;
    private bool inspector_loaded;
    private bool first_load_finished;
    private bool animate_reader_mode;
    private bool animate_search_engine = true;

    /* Property order matters: they are set in this order on construction, and the title needs the view */
    public unowned Ephy.WebView web_view { get; construct; }

    public string? title {
        get { return _title; }
        construct { update_title (value); }
    }

    public bool progress_bar_enabled { get; construct; default = true; }

    construct {
        set_orientation (Gtk.Orientation.VERTICAL);

        Ephy.EmbedShell.get_default ().window_restored.connect (restored_window_cb);

        this.map.connect (mapped_cb);

        /* Skeleton */
        var new_overlay = new Gtk.Overlay ();
        overlay = new_overlay;

        new_overlay.set_vexpand (true);
        new_overlay.set_child (new Gtk.GraphicsOffload (web_view));

        add_welcome ();

        /* Floating message popup for fullscreen mode. */
        var label = new Gtk.Label (null);
        fullscreen_message_label = label;
        label.set_name ("fullscreen-popup");
        label.set_halign (Gtk.Align.CENTER);
        label.set_valign (Gtk.Align.CENTER);
        label.set_can_target (false);
        label.set_visible (false);
        new_overlay.add_overlay (label);
        set_fullscreen_message (false);

        /* statusbar is hidden by default */
        var bar = new Ephy.FloatingBar ();
        floating_bar = bar;
        bar.set_halign (Gtk.Align.START);
        bar.set_valign (Gtk.Align.END);
        bar.set_visible (false);
        new_overlay.add_overlay (bar);

        if (progress_bar_enabled) {
            var progress_bar = new Gtk.ProgressBar ();
            progress = progress_bar;
            progress_bar.add_css_class ("osd");
            progress_bar.set_halign (Gtk.Align.FILL);
            progress_bar.set_valign (Gtk.Align.START);
            new_overlay.add_overlay (progress_bar);
        }

        find_toolbar = new Ephy.FindToolbar (web_view);
        find_toolbar.close.connect (find_toolbar_close_cb);

        append (find_toolbar);

        if (progress_bar_enabled)
            progress_update_handler_id = web_view.notify["estimated-load-progress"].connect (progress_update);

        append (top_widgets_vbox);
        append (new_overlay);

        web_view.notify["title"].connect (web_view_title_changed_cb);
        web_view.load_changed.connect (load_changed_cb);
        web_view.enter_fullscreen.connect (entering_fullscreen_cb);
        web_view.leave_fullscreen.connect (leaving_fullscreen_cb);

        status_handler_id = web_view.notify["status-message"].connect (status_message_notify_cb);

        /* The inspector */
        unowned WebKit.WebInspector inspector = web_view.get_inspector ();

        inspector.attach.connect (attach_inspector_cb);
        inspector.closed.connect (close_inspector_cb);

        if (web_view.is_controlled_by_automation) {
            /* Translators: this means WebDriver control. */
            var banner = new Adw.Banner (_("Oculus Web is being controlled by automation"));
            banner.set_revealed (true);

            add_top_widget (banner, EmbedTopWidgetPolicy.RETAIN_ON_TRANSITION);
        }

        var controller = new Gtk.EventControllerMotion ();
        controller.motion.connect (floating_bar_motion_cb);
        add_controller (controller);
    }

    /* What a new tab shows while there is no history to make an overview of */
    private void add_welcome () {
        var page = new Granite.Placeholder (_("Welcome to Oculus Web")) {
            description = _("Start browsing and your most-visited sites will appear here."),
            icon = new GLib.ThemedIcon (Config.APPLICATION_ID),
            hexpand = true,
            vexpand = true
        };

        page.append_button (new GLib.ThemedIcon ("system-search"), _("Search the Web"),
                            _("Type a search or an address"))
            .clicked.connect ((button) => button.activate_action ("win.location", null));
        page.append_button (new GLib.ThemedIcon ("user-bookmarks"), _("Import Bookmarks"),
                            _("Bring them from another browser"))
            .clicked.connect ((button) => button.activate_action ("app.import-bookmarks", null));

        /* The placeholder is only as big as what it holds; the box covers the page around it */
        var cover = new Gtk.Box (Gtk.Orientation.VERTICAL, 0) { visible = false };
        welcome = cover;
        cover.add_css_class (Granite.STYLE_CLASS_VIEW);
        cover.append (page);
        overlay.add_overlay (cover);

        history_service = Ephy.EmbedShell.get_default ().get_global_history_service ();
        history_handler_ids += history_service.urls_visited.connect (() => update_welcome ());
        history_handler_ids += history_service.url_deleted.connect (() => update_welcome ());
        history_handler_ids += history_service.host_deleted.connect (() => update_welcome ());
        history_handler_ids += history_service.cleared.connect (() => update_welcome ());
        web_view.notify["address"].connect (update_welcome);
        update_welcome ();
    }

    private void update_welcome () {
        if (!web_view.is_overview ()) {
            welcome.visible = false;
            return;
        }

        history_service.query_urls (Ephy.history_query_new_for_overview (), welcome_cancellable, (source, result) => {
            GLib.List<Ephy.HistoryURL> urls;
            try {
                urls = ((Ephy.HistoryService) source).query_urls_finish (result);
            } catch (GLib.Error error) {
                return;
            }

            bool show = urls == null && web_view.is_overview ();
            /* The page under the welcome view is empty: load it again now that it has something to show */
            bool reload = !show && welcome.visible && web_view.is_overview ();
            welcome.visible = show;
            if (reload)
                web_view.reload ();
        });
    }

    public bool is_welcome_shown () {
        return welcome.visible;
    }

    private void set_statusbar_label (string? label) {
        floating_bar.primary_label = label;

        if (label == null || label == "") {
            floating_bar.set_visible (false);
            floating_bar.set_halign (Gtk.Align.START);
            floating_bar.remove_css_class ("end");
        } else {
            floating_bar.set_visible (true);
        }
    }

    /* The statusbar is modelled on GtkStatusbar */
    private uint statusbar_push (uint context_id, string text) {
        assert (context_id != 0);

        var msg = new StatusbarMessage ();
        msg.text = text;
        msg.context_id = context_id;
        msg.message_id = seq_message_id++;

        uint message_id = msg.message_id;
        messages.prepend ((owned) msg);

        set_statusbar_label (text);

        return message_id;
    }

    private void statusbar_pop (uint context_id) {
        assert (context_id != 0);

        for (unowned GLib.List<StatusbarMessage> list = messages; list != null; list = list.next) {
            if (list.data.context_id == context_id) {
                messages.delete_link (list);
                break;
            }
        }

        set_statusbar_label (messages != null ? messages.data.text : null);
    }

    private void remove_from_destroy_list_cb (Gtk.Widget widget) {
        destroy_on_transition_list.remove (widget);
    }

    private void destroy_top_widgets () {
        foreach (unowned Gtk.Widget widget in destroy_on_transition_list) {
            widget.destroy.disconnect (remove_from_destroy_list_cb);
            top_widgets_vbox.remove (widget);
        }

        destroy_on_transition_list = null;
    }

    private void update_title (string? title) {
        string? new_title = title;

        if (new_title != null)
            new_title = new_title.strip ();

        if (new_title == null || new_title == "") {
            unowned string? address = web_view.get_address ();

            new_title = null;
            if (address != null && address != "about:blank")
                new_title = Ephy.embed_utils_get_title_from_address (address);

            if (new_title == null || new_title == "")
                new_title = _(Defines.BLANK_PAGE_TITLE);
        }

        _title = Ephy.string_shorten (new_title, MAX_TITLE_LENGTH);

        notify_property ("title");
    }

    private void web_view_title_changed_cb () {
        update_title (web_view.get_title ());
    }

    public unowned string? get_typed_input () {
        return typed_input;
    }

    public void set_typed_input (string? input) {
        typed_input = input;
    }

    public bool get_animate_reader_mode () {
        return animate_reader_mode;
    }

    public void set_animate_reader_mode (bool animate) {
        animate_reader_mode = animate;
    }

    public bool get_animate_search_engine () {
        return animate_search_engine;
    }

    public void set_animate_search_engine (bool animate) {
        animate_search_engine = animate;
    }

    private void load_changed_cb (WebKit.WebView view, WebKit.LoadEvent load_event) {
        switch (load_event) {
        case WebKit.LoadEvent.COMMITTED:
            destroy_top_widgets ();
            break;
        case WebKit.LoadEvent.FINISHED:
            unowned string? loaded_title = view.get_title ();

            first_load_finished = true;
            animate_search_engine = true;
            if (((Ephy.WebView) view).is_blank || loaded_title == null || loaded_title == "")
                update_title (null);
            break;
        case WebKit.LoadEvent.STARTED:
            if (first_load_finished)
                typed_input = null;
            break;
        default:
            break;
        }
    }

    public override bool grab_focus () {
        if (web_view != null)
            return web_view.grab_focus ();

        return false;
    }

    private void fullscreen_message_label_hide () {
        if (fullscreen_message_id != 0) {
            fullscreen_message_label.set_visible (false);
            GLib.Source.remove (fullscreen_message_id);
            fullscreen_message_id = 0;
        }
    }

    private static bool fullscreen_message_timeout_cb (void* data) {
        ((Embed) data).fullscreen_message_label_hide ();
        return GLib.Source.REMOVE;
    }

    public void entering_fullscreen () {
        if (!Ephy.settings_get (Prefs.EPHY_PREFS_LOCKDOWN_SCHEMA).get_boolean (Prefs.EPHY_PREFS_LOCKDOWN_FULLSCREEN)) {
            fullscreen_message_label.set_visible (true);

            if (fullscreen_message_id != 0)
                GLib.Source.remove (fullscreen_message_id);
            fullscreen_message_id = EmbedC.timeout_add_seconds (5, fullscreen_message_timeout_cb, this);
            GLib.Source.set_name_by_id (fullscreen_message_id, "[oculus-web] fullscreen_message_label_hide");
        }
    }

    public void leaving_fullscreen () {
        fullscreen_message_label_hide ();
    }

    private void remove_source (ref uint id) {
        if (id != 0) {
            GLib.Source.remove (id);
            id = 0;
        }
    }

    public override void dispose () {
        remove_source (ref pop_statusbar_later_source_id);
        remove_source (ref clear_progress_source_id);
        remove_source (ref delayed_request_source_id);
        remove_source (ref fullscreen_message_id);

        if (status_handler_id != 0) {
            web_view.disconnect (status_handler_id);
            status_handler_id = 0;
        }
        if (progress_update_handler_id != 0) {
            web_view.disconnect (progress_update_handler_id);
            progress_update_handler_id = 0;
        }

        delayed_request = null;
        delayed_state = null;

        welcome_cancellable.cancel ();
        foreach (ulong id in history_handler_ids)
            history_service.disconnect (id);
        history_handler_ids = {};

        base.dispose ();
    }

    private void find_toolbar_close_cb () {
        find_toolbar.do_close ();

        grab_focus ();
    }

    private bool attach_inspector_cb () {
        inspector_loaded = true;

        return false;
    }

    private void close_inspector_cb () {
        inspector_loaded = false;
    }

    private void set_fullscreen_message (bool is_html5_fullscreen) {
        /* Translators: 'ESC' and 'F11' are keyboard keys. */
        fullscreen_message_label.set_text (_("Press %s to exit fullscreen").printf (is_html5_fullscreen ? _("ESC") : _("F11")));
    }

    private bool entering_fullscreen_cb () {
        set_fullscreen_message (true);
        return false;
    }

    private bool leaving_fullscreen_cb () {
        set_fullscreen_message (false);
        return false;
    }

    private static void pop_statusbar_later_cb (void* data) {
        unowned Embed self = (Embed) data;

        self.statusbar_pop (TAB_MESSAGE_ID);
        self.pop_statusbar_later_source_id = 0;
    }

    private void status_message_notify_cb () {
        unowned string? message = web_view.status_message;

        if (message != null) {
            remove_source (ref pop_statusbar_later_source_id);
            statusbar_pop (TAB_MESSAGE_ID);
            statusbar_push (TAB_MESSAGE_ID, message);
        } else {
            /* A short timeout before hiding the statusbar ensures that while moving
             *  over a series of links, the overlay widget doesn't flicker on and off. */
            if (pop_statusbar_later_source_id == 0) {
                pop_statusbar_later_source_id = EmbedC.timeout_add_once (250, pop_statusbar_later_cb, this);
                GLib.Source.set_name_by_id (pop_statusbar_later_source_id, "[oculus-web] pop_statusbar_later_cb");
            }
        }
    }

    private static void clear_progress_cb (void* data) {
        unowned Embed self = (Embed) data;

        self.progress.set_visible (false);
        self.clear_progress_source_id = 0;
    }

    private void progress_update () {
        remove_source (ref clear_progress_source_id);

        unowned string? uri = web_view.get_uri ();
        if (uri == null || uri.has_prefix ("ephy-about:") || uri.has_prefix ("about:")) {
            progress.set_visible (false);
            return;
        }

        double fraction = web_view.get_estimated_load_progress ();
        bool loading = web_view.ephy_is_loading ();

        if (fraction == 1.0 || !loading) {
            clear_progress_source_id = EmbedC.timeout_add_once (500, clear_progress_cb, this);
            GLib.Source.set_name_by_id (clear_progress_source_id, "[oculus-web] clear_progress_cb");
        } else {
            progress.set_visible (true);
        }

        progress.set_fraction ((loading || fraction == 1.0) ? fraction : 0.0);
    }

    private static void load_delayed_request_if_mapped (void* data) {
        unowned Embed self = (Embed) data;

        self.delayed_request_source_id = 0;

        if (!self.get_mapped ())
            return;

        unowned Ephy.WebView view = self.web_view;
        if (self.delayed_state != null)
            view.restore_session_state (self.delayed_state);

        unowned WebKit.BackForwardListItem? item = view.get_back_forward_list ().get_current_item ();
        if (item != null)
            view.go_to_back_forward_list_item (item);
        else
            view.ephy_load_request (self.delayed_request);

        self.delayed_request = null;
        self.delayed_state = null;

        /* We have a binding to `is-loading` in `ephy_tab_view_add_tab ()` that depends on
         * whether the page is a placeholder (to avoid showing the spinner on tabs while restoring the session),
         * so after removing the placeholder we need to notify it again. */
        view.notify_property ("is-loading");
    }

    private void maybe_load_delayed_request () {
        if (delayed_request == null || delayed_request_source_id != 0)
            return;

        /* Add a very small delay before loading the request, so that if the user
         * is scrolling rapidly through a bunch of delayed tabs, we don't start
         * loading them all.
         */
        delayed_request_source_id = EmbedC.timeout_add_once (300, load_delayed_request_if_mapped, this);
        GLib.Source.set_name_by_id (delayed_request_source_id, "[oculus-web] load_delayed_request_if_mapped");
    }

    private void restored_window_cb () {
        if (!get_mapped ())
            return;

        maybe_load_delayed_request ();
    }

    private void mapped_cb () {
        maybe_load_delayed_request ();
    }

    private void floating_bar_motion_cb (double x, double y) {
        Graphene.Rect bounds;

        if (!floating_bar.get_visible ())
            return;

        bool computed = floating_bar.compute_bounds (this, out bounds);
        assert (computed);

        if (!floating_bar.contains (x - bounds.origin.x, y - bounds.origin.y))
            return;

        if (floating_bar.get_halign () == Gtk.Align.START) {
            floating_bar.set_halign (Gtk.Align.END);
            floating_bar.add_css_class ("end");
            overlay.queue_allocate ();
        } else {
            floating_bar.set_halign (Gtk.Align.START);
            floating_bar.remove_css_class ("end");
        }
    }

    public unowned Ephy.FindToolbar get_find_toolbar () {
        return find_toolbar;
    }

    /* Adds widget to the top of the embed. */
    public void add_top_widget (Gtk.Widget widget, EmbedTopWidgetPolicy policy) {
        if (policy == EmbedTopWidgetPolicy.DESTROY_ON_TRANSITION) {
            destroy_on_transition_list.prepend (widget);

            widget.destroy.connect (remove_from_destroy_list_cb);
        }

        top_widgets_vbox.prepend (widget);
    }

    /* Removes a widget added with add_top_widget() and not removed by other means. */
    public void remove_top_widget (Gtk.Widget widget) {
        if (destroy_on_transition_list.find (widget) != null) {
            widget.destroy.disconnect (remove_from_destroy_list_cb);
            destroy_on_transition_list.remove (widget);
        }

        top_widgets_vbox.remove (widget);
    }

    /* The request that should be loaded when the tab this embed is on is switched to. */
    public void set_delayed_load_request (WebKit.URIRequest request, WebKit.WebViewSessionState? state) {
        delayed_state = null;

        delayed_request = request;
        if (state != null)
            delayed_state = state;
    }

    public bool has_load_pending () {
        return delayed_request != null;
    }

    public bool inspector_is_loaded () {
        return inspector_loaded;
    }

    public WebKit.WebViewSessionState get_session_state () {
        if (delayed_state != null)
            return delayed_state;
        return web_view.get_session_state ();
    }
}

}
