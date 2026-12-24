/* -*- Mode: Vala; indent-tabs-mode: nil; tab-width: 4 -*- */
/*
 *  Copyright © 2016 Iulian-Gabriel Radu <iulian.radu67@gmail.com>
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

public sealed class Ephy.BookmarkRow : Adw.ActionRow {
    private Ephy.Bookmark? _bookmark;

    private unowned Gtk.Image favicon_image;
    private unowned Gtk.Widget drag_handle;
    private unowned Gtk.Widget remove_button;
    private unowned Gtk.Widget properties_button;
    private unowned Gtk.Widget move_menu_button;

    private bool can_move = true;

    public signal void move_row (Adw.ActionRow dest_row);

    public Ephy.Bookmark bookmark {
        get { return _bookmark; }
        construct { _bookmark = value; }
    }

    class construct {
        set_template_from_resource ("/com/oculusdesktop/web/gtk/bookmark-row.ui");

        bind_template_child_full ("favicon_image", false, 0);
        bind_template_child_full ("drag_handle", false, 0);
        bind_template_child_full ("remove_button", false, 0);
        bind_template_child_full ("properties_button", false, 0);
        bind_template_child_full ("move_menu_button", false, 0);

        bind_template_callback_full ("on_row_activated", (GLib.Callback) on_row_activated);
        bind_template_callback_full ("drag_prepare_cb", (GLib.Callback) drag_prepare_cb);
        bind_template_callback_full ("drag_begin_cb", (GLib.Callback) drag_begin_cb);
        bind_template_callback_full ("ephy_bookmark_row_remove_button_clicked_cb", (GLib.Callback) remove_button_clicked_cb);
        bind_template_callback_full ("ephy_bookmark_row_properties_button_clicked_cb", (GLib.Callback) properties_button_clicked_cb);
        bind_template_callback_full ("drop_cb", (GLib.Callback) drop_cb);

        install_action ("row.move-up", null, (widget, action_name, parameter) => {
            ((Ephy.BookmarkRow) widget).move_by (-1);
        });
        install_action ("row.move-down", null, (widget, action_name, parameter) => {
            ((Ephy.BookmarkRow) widget).move_by (1);
        });
    }

    construct {
        init_template ();

        favicon_image = (Gtk.Image) get_template_child (typeof (Ephy.BookmarkRow), "favicon_image");
        drag_handle = (Gtk.Widget) get_template_child (typeof (Ephy.BookmarkRow), "drag_handle");
        remove_button = (Gtk.Widget) get_template_child (typeof (Ephy.BookmarkRow), "remove_button");
        properties_button = (Gtk.Widget) get_template_child (typeof (Ephy.BookmarkRow), "properties_button");
        move_menu_button = (Gtk.Widget) get_template_child (typeof (Ephy.BookmarkRow), "move_menu_button");

        _bookmark.bind_property ("title", this, "title", GLib.BindingFlags.SYNC_CREATE, transform_bookmark_title);
        _bookmark.bind_property ("icon", favicon_image, "gicon", GLib.BindingFlags.SYNC_CREATE);

        _bookmark.notify["title"].connect (on_bookmark_changed);
        _bookmark.notify["bmkUri"].connect (on_bookmark_changed);

        unowned GLib.Settings lockdown = Ephy.settings_get (Prefs.EPHY_PREFS_LOCKDOWN_SCHEMA);
        lockdown.bind (Prefs.EPHY_PREFS_LOCKDOWN_BOOKMARK_EDITING, remove_button, "visible",
                       GLib.SettingsBindFlags.GET | GLib.SettingsBindFlags.INVERT_BOOLEAN);
        lockdown.bind (Prefs.EPHY_PREFS_LOCKDOWN_BOOKMARK_EDITING, properties_button, "visible",
                       GLib.SettingsBindFlags.GET | GLib.SettingsBindFlags.INVERT_BOOLEAN);
    }

    [CCode (type = "GtkWidget*")]
    public BookmarkRow (Ephy.Bookmark bookmark) {
        GLib.Object (bookmark: bookmark);
    }

    public override void dispose () {
        _bookmark = null;

        base.dispose ();
    }

    public override void map () {
        base.map ();

        _bookmark.start_loading_icon ();
    }

    private void on_bookmark_changed () {
        changed ();
    }

    /* Static: a closure holding the row would keep it alive as long as the bookmark */
    private static bool transform_bookmark_title (GLib.Binding binding, GLib.Value from_value, ref GLib.Value to_value) {
        var row = (Ephy.BookmarkRow) binding.dup_target ();
        unowned string? title = from_value.get_string ();

        if (title == null || title == "") {
            unowned string? url = row._bookmark.get_url ();

            to_value.set_string (url);
            row.set_tooltip_text (url);
        } else {
            to_value.set_string (title);
            row.set_tooltip_text (title);
        }

        return true;
    }

    private void move_by (int offset) {
        unowned Gtk.ListBox list_box = (Gtk.ListBox) get_parent ();
        unowned Gtk.ListBoxRow? other_row = list_box.get_row_at_index (get_index () + offset);

        if (other_row == null)
            return;

        set_data<unowned Gtk.Widget> ("list-box", list_box);
        move_row ((Adw.ActionRow) other_row);
    }

    private static void on_row_activated (Ephy.BookmarkRow self) {
        self.open ((Ephy.LinkFlags) 0);
    }

    private static void remove_button_clicked_cb (Ephy.BookmarkRow self) {
        unowned Ephy.BookmarksManager manager = Ephy.Shell.get_default ().get_bookmarks_manager ();

        manager.remove_bookmark (self._bookmark);
    }

    private static void properties_button_clicked_cb (Ephy.BookmarkRow self) {
        var dialog = new Ephy.BookmarkProperties (self._bookmark, false);

        ((Adw.Dialog) dialog).present (self.get_parent ());
    }

    private static Gdk.ContentProvider drag_prepare_cb (Ephy.BookmarkRow self, double x, double y) {
        GLib.Value value = GLib.Value (typeof (Adw.ActionRow));
        value.set_object (self);

        return new Gdk.ContentProvider.for_value (value);
    }

    private static void drag_begin_cb (Ephy.BookmarkRow self, Gdk.Drag drag) {
        var drag_list = new Gtk.ListBox ();
        drag_list.set_size_request (self.get_width (), self.get_height ());
        drag_list.add_css_class ("boxed-list");

        drag_list.append (new Ephy.BookmarkRow (self._bookmark));

        unowned Gtk.DragIcon drag_icon = (Gtk.DragIcon) BookmarksC.drag_icon_get_for_drag (drag);
        drag_icon.add_css_class ("boxed-list");
        drag_icon.set_child (drag_list);
    }

    private static bool drop_cb (Ephy.BookmarkRow self, GLib.Value* value, double x, double y) {
        if (!value->holds (typeof (Adw.ActionRow)))
            return false;

        unowned Adw.ActionRow source = (Adw.ActionRow) value->get_object ();
        source.set_data<unowned Gtk.Widget> ("list-box", source.get_parent ());
        GLib.Signal.emit_by_name (source, "move-row", self);

        return true;
    }

    public unowned string? get_bookmark_url () {
        return _bookmark.get_url ();
    }

    public void open (Ephy.LinkFlags flags) {
        unowned Gtk.Widget window = get_ancestor (typeof (Ephy.Window));

        ((Ephy.Link) window).open (_bookmark.get_url (), null, flags | Ephy.LinkFlags.BOOKMARK);
        grab_focus ();
    }

    public void set_editable (bool editable) {
        remove_button.set_visible (editable);
        properties_button.set_visible (editable);

        if (can_move) {
            drag_handle.set_visible (editable);
            move_menu_button.set_visible (editable);
        }
    }

    public void set_can_move (bool can_move) {
        this.can_move = can_move;

        drag_handle.set_visible (can_move);
        move_menu_button.set_visible (can_move);
    }

    public void set_movable (bool movable) {
        if (!can_move)
            return;

        drag_handle.set_sensitive (movable);
        move_menu_button.set_sensitive (movable);
    }
}
