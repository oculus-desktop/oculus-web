/* -*- Mode: C; tab-width: 2; indent-tabs-mode: nil; c-basic-offset: 2 -*- */
/*
 *  Copyright © 2020 Andrei Lisita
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

/* A language in the languages list of the general page, lang-row.blp */
public sealed class LangRow : Adw.ActionRow {
    private unowned Gtk.Image drag_handle;
    private unowned Gtk.Button delete_button;
    private unowned Gtk.MenuButton move_menu_button;

    private string? code;

    public signal void delete_button_clicked ();
    public signal void move_row (LangRow dest_row);

    class construct {
        set_template_from_resource ("/com/oculusdesktop/web/gtk/lang-row.ui");

        install_action ("row.move-up", null, (Gtk.WidgetActionActivateFunc) move_up_cb);
        install_action ("row.move-down", null, (Gtk.WidgetActionActivateFunc) move_down_cb);

        bind_template_child_full ("drag_handle", false, 0);
        bind_template_child_full ("delete_button", false, 0);
        bind_template_child_full ("move_menu_button", false, 0);

        bind_template_callback_full ("drag_prepare_cb", (GLib.Callback) drag_prepare_cb);
        bind_template_callback_full ("drag_begin_cb", (GLib.Callback) drag_begin_cb);
        bind_template_callback_full ("on_delete_button_clicked", (GLib.Callback) on_delete_button_clicked);
    }

    construct {
        init_template ();

        drag_handle = (Gtk.Image) get_template_child (typeof (LangRow), "drag_handle");
        delete_button = (Gtk.Button) get_template_child (typeof (LangRow), "delete_button");
        move_menu_button = (Gtk.MenuButton) get_template_child (typeof (LangRow), "move_menu_button");

        var target = new Gtk.DropTarget (typeof (LangRow), Gdk.DragAction.MOVE);
        target.set_preload (true);
        target.drop.connect (drop_cb);
        add_controller (target);
    }

    public LangRow () {
    }

    public void set_code (string? code) {
        this.code = code;
    }

    public unowned string? get_code () {
        return code;
    }

    public void set_delete_sensitive (bool sensitive) {
        delete_button.set_sensitive (sensitive);
    }

    public void set_movable (bool movable) {
        drag_handle.set_sensitive (movable);
        move_menu_button.set_sensitive (movable);
    }

    private static void move_up_cb (Gtk.Widget widget, string action_name, GLib.Variant? parameter) {
        move_by (widget, -1);
    }

    private static void move_down_cb (Gtk.Widget widget, string action_name, GLib.Variant? parameter) {
        move_by (widget, 1);
    }

    private static void move_by (Gtk.Widget widget, int offset) {
        unowned LangRow self = (LangRow) widget;
        unowned Gtk.ListBox list_box = (Gtk.ListBox) self.get_parent ();
        int index = self.get_index () + offset;
        unowned Gtk.ListBoxRow? other_row = list_box.get_row_at_index (index);

        if (other_row == null)
            return;

        self.move_row ((LangRow) other_row);
    }

    private static Gdk.ContentProvider drag_prepare_cb (LangRow self, double x, double y) {
        var value = GLib.Value (typeof (LangRow));
        value.set_object (self);
        return new Gdk.ContentProvider.for_value (value);
    }

    private static void drag_begin_cb (LangRow self, Gdk.Drag drag) {
        int width = self.get_width ();
        int height = self.get_height ();

        var drag_list = new Gtk.ListBox ();
        drag_list.set_size_request (width, height);
        drag_list.add_css_class ("boxed-list");

        var drag_row = new LangRow ();
        drag_row.set_code (self.code);
        drag_row.set_use_markup (false);
        drag_row.set_title (self.get_title ());

        drag_list.append (drag_row);

        var drag_icon = new Gtk.DragIcon.get_for_drag (drag);
        drag_icon.add_css_class ("boxed-list");
        drag_icon.set_child (drag_list);
    }

    private bool drop_cb (GLib.Value value, double x, double y) {
        if (!value.holds (typeof (LangRow)))
            return false;

        unowned LangRow source = (LangRow) value.get_object ();

        source.move_row (this);

        return true;
    }

    private static void on_delete_button_clicked (Gtk.Button button, LangRow self) {
        self.delete_button_clicked ();
    }
}

}
