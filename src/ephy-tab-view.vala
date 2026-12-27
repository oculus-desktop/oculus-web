/* -*- Mode: C; tab-width: 2; indent-tabs-mode: nil; c-basic-offset: 2 -*- */
/*
 *  Copyright © 2020 Alexander Mikhaylenko <exalm7659@gmail.com>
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

[CCode (cname = "EphyTabViewCallback")]
public delegate void TabViewCallback (Gtk.Widget widget);

public sealed class TabView : Adw.Bin {
    private const int MAX_NUMBER_OF_URLS = 20;

    private unowned Adw.TabView tab_view;
    private unowned Adw.TabBar? tab_bar;
    private unowned Adw.TabOverview? tab_overview;
    private unowned Adw.TabPage? current_page;

    public int n_pages {
        get { return tab_view.get_n_pages (); }
    }

    public int selected_index {
        get {
            unowned Adw.TabPage? page = tab_view.get_selected_page ();

            if (page == null)
                return -1;

            return tab_view.get_page_position (page);
        }
    }

    class construct {
        set_template_from_resource ("/com/oculusdesktop/web/gtk/tab-view.ui");

        bind_template_child_full ("tab_view", false, 0);

        /* The template connects these swapped: the tab view comes first */
        bind_template_callback_full ("notify_n_pages_cb", (GLib.Callback) notify_n_pages_cb);
        bind_template_callback_full ("notify_selected_page_cb", (GLib.Callback) notify_selected_page_cb);
        bind_template_callback_full ("setup_menu_cb", (GLib.Callback) setup_menu_cb);
        bind_template_callback_full ("indicator_activated_cb", (GLib.Callback) indicator_activated_cb);
    }

    construct {
        init_template ();
        tab_view = (Adw.TabView) get_template_child (typeof (TabView), "tab_view");

        /* https://gitlab.gnome.org/GNOME/epiphany/-/issues/2296 */
        tab_view.remove_shortcuts (Adw.TabViewShortcuts.CONTROL_HOME | Adw.TabViewShortcuts.CONTROL_END |
                                   Adw.TabViewShortcuts.CONTROL_SHIFT_HOME | Adw.TabViewShortcuts.CONTROL_SHIFT_END);
    }

    private static void notify_n_pages_cb (TabView self) {
        self.notify_property ("n-pages");
    }

    private static void notify_selected_page_cb (TabView self) {
        unowned Adw.TabPage? page = ((Adw.TabView) self.get_template_child (typeof (TabView), "tab_view")).get_selected_page ();

        if (page != null)
            page.set_needs_attention (false);

        self.notify_property ("selected-index");
    }

    private static void indicator_activated_cb (TabView self, Adw.TabPage page) {
        unowned Ephy.WebView view = ((Ephy.Embed) page.get_child ()).web_view;

        view.set_is_muted (!view.get_is_muted ());
    }

    private static void setup_menu_cb (TabView self, Adw.TabPage? page) {
        self.current_page = page;
    }

    private unowned Adw.TabPage? current_tab_page () {
        if (current_page != null)
            return current_page;

        return tab_view.get_selected_page ();
    }

    public void next () {
        tab_view.select_next_page ();
    }

    public void pin () {
        tab_view.set_page_pinned (current_tab_page (), true);
    }

    public void unpin () {
        tab_view.set_page_pinned (current_tab_page (), false);
    }

    public void close (Gtk.Widget widget) {
        tab_view.close_page (tab_view.get_page (widget));
    }

    public void close_selected () {
        tab_view.close_page (current_tab_page ());
    }

    public void close_left () {
        tab_view.close_pages_before (current_tab_page ());
    }

    public void close_right () {
        tab_view.close_pages_after (current_tab_page ());
    }

    public void close_other () {
        tab_view.close_other_pages (current_tab_page ());
    }

    public void close_all () {
        close_other ();
        close_selected ();
    }

    [CCode (cname = "ephy_tab_view_foreach")]
    public void for_each (TabViewCallback callback) {
        int n = tab_view.get_n_pages ();

        for (int i = 0; i < n; i++)
            callback (tab_view.get_nth_page (i).get_child ());
    }

    public int get_page_index (Gtk.Widget widget) {
        return tab_view.get_page_position (tab_view.get_page (widget));
    }

    public unowned Gtk.Widget get_nth_page (int index) {
        return tab_view.get_nth_page (index).get_child ();
    }

    public void select_nth_page (int index) {
        tab_view.set_selected_page (tab_view.get_nth_page (index));
    }

    public bool select_page (Gtk.Widget widget) {
        unowned Adw.TabPage? page = tab_view.get_page (widget);

        if (page != null)
            tab_view.set_selected_page (page);

        return page != null;
    }

    public unowned Gtk.Widget? get_selected_page () {
        unowned Adw.TabPage? page = tab_view.get_selected_page ();

        if (page == null)
            return null;

        return page.get_child ();
    }

    public unowned Adw.TabView get_tab_view () {
        return tab_view;
    }

    public GLib.List<unowned Gtk.Widget> get_pages () {
        var list = new GLib.List<unowned Gtk.Widget> ();
        int n = tab_view.get_n_pages ();

        for (int i = 0; i < n; i++)
            list.prepend (tab_view.get_nth_page (i).get_child ());

        list.reverse ();
        return (owned) list;
    }

    public bool get_is_pinned (Gtk.Widget widget) {
        return tab_view.get_page (widget).get_pinned ();
    }

    private static void update_title_cb (Adw.TabPage page) {
        unowned Ephy.Embed embed = (Ephy.Embed) page.get_child ();
        unowned Ephy.WebView view = embed.web_view;
        unowned string? title = embed.title;

        if (!embed.has_load_pending () && !page.get_selected () && page.get_pinned ())
            page.set_needs_attention (true);

        if (title != null && title.length > 0) {
            page.set_title (title);
            return;
        }

        unowned string address = view.get_display_address ();

        if (view.ephy_is_loading () && !Ephy.embed_utils_is_no_show_address (address))
            page.set_title (address);
    }

    private static void update_icon_cb (Adw.TabPage page) {
        unowned Ephy.WebView view = ((Ephy.Embed) page.get_child ()).web_view;
        unowned GLib.Icon? icon = view.icon;
        GLib.Icon? placeholder_icon = null;

        if (icon != null) {
            page.set_icon (icon);
            return;
        }

        unowned string? favicon_name = ephy_get_fallback_favicon_name (view.get_uri (), Ephy.FaviconType.NO_MISSING_PLACEHOLDER);

        if (favicon_name != null)
            placeholder_icon = new GLib.ThemedIcon (favicon_name);

        page.set_icon (placeholder_icon);
    }

    private static void update_uri_cb (Adw.TabPage page) {
        unowned Ephy.WebView view = ((Ephy.Embed) page.get_child ()).web_view;

        update_icon_cb (page);

        page.set_keyword (view.get_uri ());
    }

    private static void update_indicator_cb (Adw.TabPage page) {
        unowned Ephy.WebView view = ((Ephy.Embed) page.get_child ()).web_view;
        GLib.Icon? icon = null;

        if (view.is_playing_audio) {
            if (view.get_is_muted ())
                icon = new GLib.ThemedIcon ("ephy-audio-muted-symbolic");
            else
                icon = new GLib.ThemedIcon ("ephy-audio-playing-symbolic");
        }

        page.set_indicator_icon (icon);
    }

    private static bool is_loading_transform_cb (GLib.Binding binding, GLib.Value* from_value, GLib.Value* to_value, void* data) {
        unowned Ephy.Embed embed = (Ephy.Embed) data;
        unowned string address = embed.web_view.get_address ();

        if (address.has_prefix ("about:") || address.has_prefix ("ephy-about:"))
            to_value->set_boolean (false);
        else
            to_value->set_boolean (from_value->get_boolean () && !embed.has_load_pending ());
        return true;
    }

    public int add_tab (Ephy.Embed embed, Ephy.Embed? parent, int position, bool jump_to, bool pinned) {
        unowned Adw.TabPage page;

        if (pinned) {
            if (position < 0)
                page = tab_view.append_pinned (embed);
            else
                page = tab_view.insert_pinned (embed, position);
        } else if (parent != null) {
            page = tab_view.add_page (embed, tab_view.get_page (parent));
        } else if (position < 0) {
            page = tab_view.append (embed);
        } else {
            page = tab_view.insert (embed, position);
        }

        if (jump_to)
            tab_view.set_selected_page (page);

        unowned Ephy.WebView view = embed.web_view;

        page.set_indicator_activatable (true);

        DialogsC.bind_property_full (view, "is-loading", page, "loading", GLib.BindingFlags.SYNC_CREATE,
                                     is_loading_transform_cb, null, (void*) embed, null);

        int swapped = (int) GLib.ConnectFlags.SWAPPED;
        C.signal_connect_object (embed, "notify::title", (GLib.Callback) update_title_cb, page, swapped);
        C.signal_connect_object (view, "notify::display-address", (GLib.Callback) update_title_cb, page, swapped);
        C.signal_connect_object (view, "notify::icon", (GLib.Callback) update_icon_cb, page, swapped);
        C.signal_connect_object (view, "notify::uri", (GLib.Callback) update_uri_cb, page, swapped);
        C.signal_connect_object (view, "notify::is-playing-audio", (GLib.Callback) update_indicator_cb, page, swapped);
        C.signal_connect_object (view, "notify::is-muted", (GLib.Callback) update_indicator_cb, page, swapped);

        update_title_cb (page);
        update_uri_cb (page);
        update_indicator_cb (page);

        return tab_view.get_page_position (page);
    }

    public unowned Gtk.Widget? get_current_page () {
        unowned Adw.TabPage? page = current_tab_page ();

        if (page == null)
            return null;

        return page.get_child ();
    }

    /* The return value tells libadwaita that the drop was taken */
    private bool drag_drop_cb (Adw.TabPage page, GLib.Value value) {
        if (Ephy.settings_get (Prefs.EPHY_PREFS_LOCKDOWN_SCHEMA).get_boolean (Prefs.EPHY_PREFS_LOCKDOWN_ARBITRARY_URL))
            return true;

        unowned Ephy.Embed? embed = (Ephy.Embed) page.get_child ();
        unowned Ephy.Link window = (Ephy.Link) get_root ();

        if (value.holds (typeof (GLib.File))) {
            unowned GLib.File file = (GLib.File) value.get_object ();

            window.open (file.get_uri (), embed, embed != null ? 0 : Ephy.LinkFlags.NEW_TAB);
        } else if (value.holds (typeof (Gdk.FileList))) {
            unowned Gdk.FileList file_list = (Gdk.FileList) value.get_boxed ();
            var files = file_list.get_files ();
            int i = 0;

            for (unowned GLib.SList<weak GLib.File> l = files; l != null && i < MAX_NUMBER_OF_URLS; l = l.next) {
                window.open (l.data.get_uri (), embed, (embed != null && i == 0) ? 0 : Ephy.LinkFlags.NEW_TAB);
                i++;
            }
        } else if (value.holds (typeof (string))) {
            string[] split = value.get_string ().split ("\n", MAX_NUMBER_OF_URLS);

            for (int i = 0; i < split.length && split[i] != ""; i++) {
                string normalized = Ephy.embed_utils_normalize_or_autosearch_address (split[i]);

                window.open (normalized, embed, (embed != null && i == 0) ? 0 : Ephy.LinkFlags.NEW_TAB);
            }
        } else {
            assert_not_reached ();
        }

        return true;
    }

    private void visibility_policy_changed_cb () {
        Ephy.EmbedShellMode mode = Ephy.EmbedShell.get_default ().mode;
        int policy;

        if (is_desktop_pantheon ())
            policy = Ephy.PrefsUITabsBarVisibilityPolicy.ALWAYS;
        else
            policy = Ephy.settings_get (Prefs.EPHY_PREFS_UI_SCHEMA).get_enum (Prefs.EPHY_PREFS_UI_TABS_BAR_VISIBILITY_POLICY);

        tab_bar.set_autohide (policy != Ephy.PrefsUITabsBarVisibilityPolicy.ALWAYS);
        tab_bar.set_visible (mode != Ephy.EmbedShellMode.APPLICATION &&
                             policy != Ephy.PrefsUITabsBarVisibilityPolicy.NEVER);
    }

    private void expand_changed_cb () {
        bool expand = Ephy.settings_get (Prefs.EPHY_PREFS_UI_SCHEMA).get_boolean (Prefs.EPHY_PREFS_UI_EXPAND_TABS_BAR);

        tab_bar.set_expand_tabs (expand);
    }

    private static bool is_layout_reversed () {
        string? layout = Gtk.Settings.get_default ().gtk_decoration_layout;

        if (layout == null)
            return false;

        string[] parts = layout.split (":", 2);

        /* Invalid layout, don't even try */
        if (parts.length < 2)
            return false;

        return parts[0].contains ("close");
    }

    private void notify_decoration_layout_cb () {
        bool inverted = is_layout_reversed ();

        if (tab_bar != null)
            tab_bar.set_inverted (inverted);

        if (tab_overview != null)
            tab_overview.set_inverted (inverted);
    }

    public void set_tab_bar (Adw.TabBar tab_bar) {
        this.tab_bar = tab_bar;

        /* The look; where the tabs' settings differ from Marble's defaults they are set below */
        Marble.style_tab_bar (tab_bar, Marble.TabStyle.LINED);
        tab_bar.set_autohide (true);
        tab_bar.set_expand_tabs (true);

        tab_bar.setup_extra_drop_target (Gdk.DragAction.COPY, { typeof (string), typeof (GLib.File), typeof (Gdk.FileList) });

        tab_bar.extra_drag_drop.connect (drag_drop_cb);

        if (is_desktop_pantheon ()) {
            tab_bar.set_autohide (false);
            tab_bar.set_expand_tabs (false);

            var button = new Gtk.Button.from_icon_name ("list-add-symbolic");
            /* Translators: tooltip for the new tab button */
            button.set_tooltip_text (_("Open a new tab"));
            button.set_action_name ("win.new-tab");

            tab_bar.set_start_action_widget (button);
        } else {
            unowned GLib.Settings ui = Ephy.settings_get (Prefs.EPHY_PREFS_UI_SCHEMA);
            int swapped = (int) GLib.ConnectFlags.SWAPPED;

            C.signal_connect_object (ui, "changed::" + Prefs.EPHY_PREFS_UI_TABS_BAR_VISIBILITY_POLICY,
                                     (GLib.Callback) on_visibility_policy_changed, this, swapped);
            C.signal_connect_object (ui, "changed::" + Prefs.EPHY_PREFS_UI_EXPAND_TABS_BAR,
                                     (GLib.Callback) on_expand_changed, this, swapped);

            visibility_policy_changed_cb ();
            expand_changed_cb ();
        }

        Gtk.Settings.get_default ().notify["gtk-decoration-layout"].connect (notify_decoration_layout_cb);

        visibility_policy_changed_cb ();
        notify_decoration_layout_cb ();
    }

    private static void on_visibility_policy_changed (TabView self) {
        self.visibility_policy_changed_cb ();
    }

    private static void on_expand_changed (TabView self) {
        self.expand_changed_cb ();
    }

    public void set_tab_overview (Adw.TabOverview tab_overview) {
        this.tab_overview = tab_overview;

        tab_overview.setup_extra_drop_target (Gdk.DragAction.COPY, { typeof (string), typeof (GLib.File), typeof (Gdk.FileList) });

        tab_overview.extra_drag_drop.connect (drag_drop_cb);

        notify_decoration_layout_cb ();
    }
}

}
