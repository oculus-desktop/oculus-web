/* -*- Mode: C; tab-width: 2; indent-tabs-mode: nil; c-basic-offset: 2 -*- */
/*
 *  Copyright © 2019 Purism SPC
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

/* A searchable view of stored data with loading, empty and no-results states. Its template is data-view.blp; the
 * templates that use it name the type and set its properties. */
public class DataView : Adw.Bin, Gtk.Buildable {
    private unowned Granite.Toast toast;
    private unowned Adw.ToolbarView box;
    private unowned Gtk.Widget? child_widget;
    private unowned Gtk.Widget? _clear_button;
    private unowned Gtk.SearchBar search_bar;
    private unowned Gtk.SearchEntry search_entry;
    private unowned Gtk.ToggleButton search_button;
    private unowned Gtk.Stack stack;
    private unowned Granite.Placeholder empty_page;
    private unowned Adw.HeaderBar top_bar;
    private unowned Gtk.ActionBar bottom_bar;

    private bool _is_loading;
    private bool _has_data;
    private bool _has_search_results;
    private bool _can_clear;
    private string? _search_text;
    private string? _search_description;

    public string? search_description {
        get { return _search_description; }
        set {
            _search_description = value;
            update_property (Gtk.AccessibleProperty.DESCRIPTION, _search_description, -1);
        }
    }

    public string empty_title {
        get { return empty_page.title; }
        set { empty_page.title = value; }
    }

    public string? empty_description {
        get { return empty_page.description; }
        set { empty_page.description = value ?? ""; }
    }

    public string? search_text {
        get { return _search_text; }
    }

    public bool is_loading {
        get { return _is_loading; }
        [CCode (notify = false)]
        set {
            if (_is_loading == value)
                return;

            _is_loading = value;
            update ();
            notify_property ("is-loading");
        }
    }

    public bool has_data {
        get { return _has_data; }
        [CCode (notify = false)]
        set {
            if (_has_data == value)
                return;

            _has_data = value;
            update ();
            notify_property ("has-data");
        }
    }

    public bool has_search_results {
        get { return _has_search_results; }
        [CCode (notify = false)]
        set {
            if (_has_search_results == value)
                return;

            _has_search_results = value;
            update ();
            notify_property ("has-search-results");
        }
    }

    public bool can_clear {
        get { return _can_clear; }
        [CCode (notify = false)]
        set {
            if (_can_clear == value)
                return;

            _can_clear = value;
            update ();
            notify_property ("can-clear");
        }
    }

    public Gtk.Widget? clear_button {
        get { return _clear_button; }
        set {
            if (_clear_button == value)
                return;

            _clear_button = value;
            update ();
        }
    }

    class construct {
        typeof (Granite.Placeholder).ensure ();
        typeof (Granite.Toast).ensure ();
        set_template_from_resource ("/com/oculusdesktop/web/gtk/data-view.ui");

        bind_template_child_full ("toast", false, 0);
        bind_template_child_full ("no_results_page", false, 0);
        bind_template_child_full ("box", false, 0);
        bind_template_child_full ("empty_page", false, 0);
        bind_template_child_full ("search_bar", false, 0);
        bind_template_child_full ("search_button", false, 0);
        bind_template_child_full ("search_entry", false, 0);
        bind_template_child_full ("spinner", false, 0);
        bind_template_child_full ("stack", false, 0);
        bind_template_child_full ("top_bar", false, 0);
        bind_template_child_full ("bottom_bar", false, 0);

        bind_template_callback_full ("on_search_entry_changed", (GLib.Callback) on_search_entry_changed);

        add_binding (Gdk.Key.F, Gdk.ModifierType.CONTROL_MASK, find_shortcut_cb, null);
    }

    construct {
        init_template ();

        toast = (Granite.Toast) get_template_child (typeof (DataView), "toast");
        box = (Adw.ToolbarView) get_template_child (typeof (DataView), "box");
        empty_page = (Granite.Placeholder) get_template_child (typeof (DataView), "empty_page");
        search_bar = (Gtk.SearchBar) get_template_child (typeof (DataView), "search_bar");
        search_button = (Gtk.ToggleButton) get_template_child (typeof (DataView), "search_button");
        search_entry = (Gtk.SearchEntry) get_template_child (typeof (DataView), "search_entry");
        stack = (Gtk.Stack) get_template_child (typeof (DataView), "stack");
        top_bar = (Adw.HeaderBar) get_template_child (typeof (DataView), "top_bar");
        bottom_bar = (Gtk.ActionBar) get_template_child (typeof (DataView), "bottom_bar");

        search_bar.connect_entry (search_entry);

        empty_page.icon = new GLib.ThemedIcon (Config.APPLICATION_ID + "-symbolic");
        var no_results_page = (Granite.Placeholder) get_template_child (typeof (DataView), "no_results_page");
        no_results_page.icon = new GLib.ThemedIcon ("edit-find-symbolic");

        update ();
    }

    private void update () {
        bool data = _has_data && child_widget != null && child_widget.get_visible ();

        if (_is_loading) {
            stack.set_visible_child_name ("loading");
        } else if (search_button.get_active ()) {
            if (data && _has_search_results)
                stack.set_visible_child (child_widget);
            else
                stack.set_visible_child_name ("no-results");
        } else {
            if (data)
                stack.set_visible_child (child_widget);
            else
                stack.set_visible_child_name ("empty");
        }

        if (_clear_button != null)
            _clear_button.set_sensitive (data && _can_clear);

        search_button.set_sensitive (data);
    }

    private static void on_search_entry_changed (Gtk.SearchEntry entry, DataView self) {
        self._search_text = entry.get_text ();
        self.notify_property ("search-text");
    }

    private static bool find_shortcut_cb (Gtk.Widget widget, GLib.Variant? args) {
        unowned DataView self = (DataView) widget;

        self.search_bar.set_search_mode (!self.search_bar.get_search_mode ());

        return Gdk.EVENT_STOP;
    }

    public void add_child (Gtk.Builder builder, GLib.Object child, string? type) {
        unowned Gtk.Widget? widget = child as Gtk.Widget;

        // box is not set while the view's own template is being built
        if (box == null || widget == null) {
            base.add_child (builder, child, type);
            return;
        }

        switch (type) {
        case "top-start":
            top_bar.pack_start (widget);
            return;
        case "top-end":
            top_bar.pack_end (widget);
            return;
        case "bottom-start":
            bottom_bar.pack_start (widget);
            return;
        case "bottom-end":
            bottom_bar.pack_end (widget);
            return;
        }

        assert (child_widget == null);

        child_widget = widget;
        stack.add_child (child_widget);

        update ();
    }

    /* A short notice over the view; a new one takes the place of the one showing */
    public void show_toast (string title) {
        toast.title = title;
        toast.send_notification ();
    }
}

}
