/* -*- Mode: C; tab-width: 2; indent-tabs-mode: nil; c-basic-offset: 2 -*- */
/*
 *  Copyright © 2000, 2001, 2002, 2003 Marco Pesenti Gritti
 *  Copyright © 2003, 2004 Christian Persch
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

namespace Ephy {

public sealed class EncodingDialog : Adw.Dialog {
    private unowned Ephy.Window _parent_window;
    public Ephy.Window parent_window {
        get { return _parent_window; }
        construct { _parent_window = value; }
    }

    private unowned Ephy.Encodings encodings;
    private unowned Ephy.Embed? embed;
    private bool update_embed_tag;
    private bool update_view_tag;
    private string? selected_encoding;
    private ulong active_child_id;
    private ulong load_changed_id;

    /* from the UI file */
    private unowned Gtk.Stack type_stack;
    private unowned Gtk.Switch default_switch;
    private unowned Gtk.ListBox list_box;
    private unowned Gtk.ListBox recent_list_box;
    private unowned Gtk.ListBox related_list_box;
    private unowned Gtk.Widget recent_box;
    private unowned Gtk.Widget related_box;

    class construct {
        set_template_from_resource ("/com/oculusdesktop/web/gtk/encoding-dialog.ui");

        bind_template_child_full ("type_stack", false, 0);
        bind_template_child_full ("default_switch", false, 0);
        bind_template_child_full ("list_box", false, 0);
        bind_template_child_full ("recent_list_box", false, 0);
        bind_template_child_full ("related_list_box", false, 0);
        bind_template_child_full ("recent_box", false, 0);
        bind_template_child_full ("related_box", false, 0);

        bind_template_callback_full ("default_switch_toggled_cb", (GLib.Callback) default_switch_toggled_cb);
        bind_template_callback_full ("row_activated_cb", (GLib.Callback) row_activated_cb);
        bind_template_callback_full ("show_all_button_clicked_cb", (GLib.Callback) show_all_button_clicked_cb);

        add_binding_action (Gdk.Key.Escape, 0, "window.close", null);
    }

    construct {
        init_template ();
        type_stack = (Gtk.Stack) get_template_child (typeof (EncodingDialog), "type_stack");
        default_switch = (Gtk.Switch) get_template_child (typeof (EncodingDialog), "default_switch");
        list_box = (Gtk.ListBox) get_template_child (typeof (EncodingDialog), "list_box");
        recent_list_box = (Gtk.ListBox) get_template_child (typeof (EncodingDialog), "recent_list_box");
        related_list_box = (Gtk.ListBox) get_template_child (typeof (EncodingDialog), "related_list_box");
        recent_box = (Gtk.Widget) get_template_child (typeof (EncodingDialog), "recent_box");
        related_box = (Gtk.Widget) get_template_child (typeof (EncodingDialog), "related_box");

        encodings = Ephy.EmbedShell.get_default ().get_encodings ();

        var store = new GLib.ListStore (typeof (Ephy.Encoding));
        foreach (unowned Ephy.Encoding encoding in encodings.get_all ())
            store.insert_sorted (encoding, sort_list_store);

        list_box.bind_model (store, create_list_box_row);

        active_child_id = _parent_window.notify["active-child"].connect (sync_embed);
        attach_embed ();

        /* selected encoding */
        unowned WebKit.WebView view = embed.web_view;
        selected_encoding = view.get_custom_charset ();

        default_switch.bind_property ("active", type_stack, "sensitive", GLib.BindingFlags.INVERT_BOOLEAN);

        /* recent */
        var recent = encodings.get_recent ();
        if (recent != null) {
            recent.sort (sort_encodings);
            foreach (unowned Ephy.Encoding encoding in recent)
                recent_list_box.append (new Ephy.EncodingRow (encoding));
        } else {
            recent_box.set_visible (false);
        }

        /* related */
        var related = new GLib.List<unowned Ephy.Encoding> ();
        if (selected_encoding != null) {
            unowned Ephy.Encoding node = encodings.get_encoding (selected_encoding, true);

            related = encodings.get_encodings ((Ephy.LanguageGroup) node.language_groups);
        }
        if (related != null) {
            related.sort (sort_encodings);
            foreach (unowned Ephy.Encoding encoding in related)
                related_list_box.append (new Ephy.EncodingRow (encoding));
        } else {
            related_box.set_visible (false);
        }

        /* update list_boxes */
        sync_encoding_against_embed ();
    }

    /* C gets the floating reference from create(); this keeps Vala's implicit constructor off its name */
    [CCode (cname = "ephy_encoding_dialog_new_unused")]
    private EncodingDialog () {
    }

    [CCode (cname = "ephy_encoding_dialog_new")]
    public static unowned Ephy.EncodingDialog create (Ephy.Window window) {
        return (Ephy.EncodingDialog) DialogsC.object_new (typeof (EncodingDialog), "parent-window", window, null);
    }

    public override void dispose () {
        if (active_child_id != 0) {
            GLib.SignalHandler.disconnect (_parent_window, active_child_id);
            active_child_id = 0;
        }

        if (embed != null)
            detach_embed ();

        base.dispose ();
    }

    private static void select_encoding_row (Gtk.ListBox list_box, Ephy.Encoding encoding) {
        unowned string? target_encoding = encoding.encoding;
        unowned Gtk.ListBoxRow? row;
        int i = 0;

        while ((row = list_box.get_row_at_index (i++)) != null) {
            unowned Ephy.EncodingRow encoding_row = (Ephy.EncodingRow) row.get_child ();

            if (GLib.strcmp (encoding_row.encoding.encoding, target_encoding) == 0) {
                encoding_row.set_selected (true);

                list_box.select_row (row);
                /* TODO scroll to row */

                break;
            }
        }
    }

    private static void clean_selected_list_box (Gtk.ListBox list_box) {
        unowned Gtk.ListBoxRow? row;
        int i = 0;

        while ((row = list_box.get_row_at_index (i++)) != null)
            ((Ephy.EncodingRow) row.get_child ()).set_selected (false);
    }

    private void clean_selected () {
        clean_selected_list_box (list_box);
        clean_selected_list_box (recent_list_box);
        clean_selected_list_box (related_list_box);
    }

    private void sync_encoding_against_embed () {
        update_embed_tag = true;

        unowned WebKit.WebView view = embed.web_view;
        unowned string? charset = view.get_custom_charset ();
        bool is_automatic = charset == null;

        clean_selected ();

        if (!is_automatic) {
            unowned Ephy.Encoding node = encodings.get_encoding (charset, true);

            /* Select the current encoding in the lists. */
            select_encoding_row (list_box, node);
            select_encoding_row (recent_list_box, node);
            select_encoding_row (related_list_box, node);

            /* TODO scroll the view so the active encoding is visible */
        }
        default_switch.set_active (is_automatic);
        default_switch.set_state (is_automatic);
        type_stack.set_sensitive (!is_automatic);

        update_embed_tag = false;
    }

    private void embed_net_stop_cb (WebKit.WebView view, WebKit.LoadEvent load_event) {
        if (!((Ephy.WebView) view).ephy_is_loading ())
            sync_encoding_against_embed ();
    }

    private void detach_embed () {
        if (embed == null)
            return;

        GLib.SignalHandler.disconnect (embed.web_view, load_changed_id);
        load_changed_id = 0;

        embed.remove_weak_pointer ((void**) (&this.embed));
        embed = null;
    }

    private void attach_embed () {
        unowned Ephy.Embed child = ((Ephy.EmbedContainer) _parent_window).active_child;

        load_changed_id = child.web_view.load_changed.connect (embed_net_stop_cb);

        embed = child;
        embed.add_weak_pointer ((void**) (&this.embed));
    }

    private void sync_embed () {
        detach_embed ();
        attach_embed ();
        sync_encoding_against_embed ();
    }

    private void activate_choice () {
        unowned WebKit.WebView view = embed.web_view;

        if (default_switch.get_active ()) {
            view.set_custom_charset (null);
        } else if (selected_encoding != null) {
            view.set_custom_charset (selected_encoding);

            encodings.add_recent (selected_encoding);
        }
    }

    private static void row_activated_cb (Gtk.ListBox box, Gtk.ListBoxRow row, EncodingDialog self) {
        if (self.update_embed_tag || self.update_view_tag)
            return;

        self.update_view_tag = true;

        unowned Ephy.EncodingRow encoding_row = (Ephy.EncodingRow) row.get_child ();
        self.selected_encoding = encoding_row.encoding.encoding;

        self.clean_selected ();
        encoding_row.set_selected (true);

        self.activate_choice ();

        self.update_view_tag = false;
    }

    private static bool default_switch_toggled_cb (Gtk.Switch default_switch, bool state, EncodingDialog self) {
        if (self.update_embed_tag || self.update_view_tag) {
            default_switch.set_state (!state);              /* cancel switch change */
            return true;
        }

        self.update_view_tag = true;

        default_switch.set_active (state);
        default_switch.set_state (state);

        /* TODO if state == false && selected_encoding == NULL, select safe default in list, or find another solution */
        if (state)
            self.clean_selected ();
        self.activate_choice ();

        self.update_view_tag = false;

        return true;
    }

    private static void show_all_button_clicked_cb (Gtk.Button show_all_button, EncodingDialog self) {
        self.type_stack.set_visible_child_name ("scrolled-window");
    }

    private static int sort_list_store (GLib.Object a, GLib.Object b) {
        return GLib.strcmp (((Ephy.Encoding) a).title_elided, ((Ephy.Encoding) b).title_elided);
    }

    private static Gtk.Widget create_list_box_row (GLib.Object object) {
        return new Ephy.EncodingRow ((Ephy.Encoding) object);
    }

    private static int sort_encodings (Ephy.Encoding a, Ephy.Encoding b) {
        return Posix.strcmp (a.collation_key, b.collation_key);
    }
}

}
