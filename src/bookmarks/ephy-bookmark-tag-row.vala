/* -*- Mode: Vala; indent-tabs-mode: nil; tab-width: 4 -*- */
/*
 *  Copyright © 2026 Epiphany Contributors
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

public sealed class Ephy.BookmarkTagRow : Adw.ActionRow {
    private unowned Gtk.Image tag_image;
    private unowned Gtk.Widget drag_handle;
    private unowned Gtk.Widget move_menu_button;

    public signal void move_row (Adw.ActionRow dest_row);

    public string tag { get; construct; default = ""; }

    class construct {
        set_template_from_resource ("/com/oculusdesktop/web/gtk/bookmark-tag-row.ui");

        bind_template_child_full ("tag_image", false, 0);
        bind_template_child_full ("drag_handle", false, 0);
        bind_template_child_full ("move_menu_button", false, 0);

        bind_template_callback_full ("on_drag_prepare", (GLib.Callback) on_drag_prepare);
        bind_template_callback_full ("on_drag_begin", (GLib.Callback) on_drag_begin);
        bind_template_callback_full ("on_target_drop", (GLib.Callback) on_target_drop);

        install_action ("row.move-up", null, (widget, action_name, parameter) => {
            ((Ephy.BookmarkTagRow) widget).move_by (-1);
        });
        install_action ("row.move-down", null, (widget, action_name, parameter) => {
            ((Ephy.BookmarkTagRow) widget).move_by (1);
        });
    }

    construct {
        init_template ();

        tag_image = (Gtk.Image) get_template_child (typeof (Ephy.BookmarkTagRow), "tag_image");
        drag_handle = (Gtk.Widget) get_template_child (typeof (Ephy.BookmarkTagRow), "drag_handle");
        move_menu_button = (Gtk.Widget) get_template_child (typeof (Ephy.BookmarkTagRow), "move_menu_button");

        if (tag == _("Favorites"))
            tag_image.set_from_icon_name ("ephy-heart-filled-symbolic");
    }

    [CCode (type = "GtkWidget*")]
    public BookmarkTagRow (string tag) {
        GLib.Object (tag: tag);
    }

    private void move_by (int offset) {
        unowned Gtk.ListBox list_box = (Gtk.ListBox) get_parent ();
        unowned Gtk.ListBoxRow? other_row = list_box.get_row_at_index (get_index () + offset);

        if (other_row == null)
            return;

        set_data<unowned Gtk.Widget> ("list-box", list_box);
        move_row ((Adw.ActionRow) other_row);
    }

    private static Gdk.ContentProvider on_drag_prepare (Ephy.BookmarkTagRow self, double x, double y) {
        GLib.Value value = GLib.Value (typeof (Adw.ActionRow));
        value.set_object (self);

        return new Gdk.ContentProvider.for_value (value);
    }

    private static void on_drag_begin (Ephy.BookmarkTagRow self, Gdk.Drag drag) {
        var drag_list = new Gtk.ListBox ();
        drag_list.set_size_request (self.get_width (), self.get_height ());
        drag_list.add_css_class ("boxed-list");

        drag_list.append (new Ephy.BookmarkTagRow (self.tag));

        unowned Gtk.DragIcon drag_icon = (Gtk.DragIcon) BookmarksC.drag_icon_get_for_drag (drag);
        drag_icon.add_css_class ("boxed-list");
        drag_icon.set_child (drag_list);
    }

    private static bool on_target_drop (Ephy.BookmarkTagRow self, GLib.Value* value, double x, double y) {
        if (!value->holds (typeof (Adw.ActionRow)))
            return false;

        unowned Adw.ActionRow source = (Adw.ActionRow) value->get_object ();
        source.set_data<unowned Gtk.Widget> ("list-box", source.get_parent ());
        GLib.Signal.emit_by_name (source, "move-row", self);

        return true;
    }

    public void set_editable (bool editable) {
        drag_handle.set_visible (editable);
        move_menu_button.set_visible (editable);
    }

    public void set_movable (bool movable) {
        drag_handle.set_sensitive (movable);
        move_menu_button.set_sensitive (movable);
    }
}
