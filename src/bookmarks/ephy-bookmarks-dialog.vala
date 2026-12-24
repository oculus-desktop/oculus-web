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

public sealed class Ephy.BookmarksDialog : Adw.Bin {
    private unowned Adw.ToastOverlay toast_overlay;
    private unowned Gtk.Widget edit_button;
    private unowned Gtk.Widget done_button;
    private unowned Gtk.Stack toplevel_stack;
    private unowned Gtk.ListBox bookmarks_list_box;
    private unowned Gtk.ListBox tag_detail_list_box;
    private unowned Gtk.ListBox searching_bookmarks_list_box;
    private unowned Gtk.Label tag_detail_label;
    private unowned Gtk.SearchEntry search_entry;
    private string? tag_detail_tag;

    private unowned Ephy.BookmarksManager manager;

    private bool is_editing;

    class construct {
        typeof (Granite.Placeholder).ensure ();
        set_template_from_resource ("/com/oculusdesktop/web/gtk/bookmarks-dialog.ui");

        bind_template_child_full ("toast_overlay", false, 0);
        bind_template_child_full ("empty_placeholder", false, 0);
        bind_template_child_full ("edit_button", false, 0);
        bind_template_child_full ("done_button", false, 0);
        bind_template_child_full ("toplevel_stack", false, 0);
        bind_template_child_full ("bookmarks_list_box", false, 0);
        bind_template_child_full ("tag_detail_list_box", false, 0);
        bind_template_child_full ("searching_bookmarks_list_box", false, 0);
        bind_template_child_full ("tag_detail_label", false, 0);
        bind_template_child_full ("search_entry", false, 0);

        bind_template_callback_full ("on_close_button_clicked", (GLib.Callback) on_close_button_clicked);
        bind_template_callback_full ("on_edit_button_clicked", (GLib.Callback) on_edit_button_clicked);
        bind_template_callback_full ("on_done_button_clicked", (GLib.Callback) on_done_button_clicked);
        bind_template_callback_full ("on_search_entry_changed", (GLib.Callback) on_search_entry_changed);
        bind_template_callback_full ("on_search_entry_key_pressed", (GLib.Callback) on_search_entry_key_pressed);
        bind_template_callback_full ("row_clicked_cb", (GLib.Callback) row_clicked_cb);

        install_action ("dialog.tag-detail-back", null, (widget, action_name, parameter) => {
            ((Ephy.BookmarksDialog) widget).tag_detail_back ();
        });
    }

    construct {
        init_template ();

        var empty_placeholder = (Granite.Placeholder) get_template_child (typeof (Ephy.BookmarksDialog), "empty_placeholder");
        empty_placeholder.icon = new GLib.ThemedIcon ("ephy-starred-symbolic");

        toast_overlay = (Adw.ToastOverlay) get_template_child (typeof (Ephy.BookmarksDialog), "toast_overlay");
        edit_button = (Gtk.Widget) get_template_child (typeof (Ephy.BookmarksDialog), "edit_button");
        done_button = (Gtk.Widget) get_template_child (typeof (Ephy.BookmarksDialog), "done_button");
        toplevel_stack = (Gtk.Stack) get_template_child (typeof (Ephy.BookmarksDialog), "toplevel_stack");
        bookmarks_list_box = (Gtk.ListBox) get_template_child (typeof (Ephy.BookmarksDialog), "bookmarks_list_box");
        tag_detail_list_box = (Gtk.ListBox) get_template_child (typeof (Ephy.BookmarksDialog), "tag_detail_list_box");
        searching_bookmarks_list_box = (Gtk.ListBox) get_template_child (typeof (Ephy.BookmarksDialog), "searching_bookmarks_list_box");
        tag_detail_label = (Gtk.Label) get_template_child (typeof (Ephy.BookmarksDialog), "tag_detail_label");
        search_entry = (Gtk.SearchEntry) get_template_child (typeof (Ephy.BookmarksDialog), "search_entry");

        manager = Ephy.Shell.get_default ().get_bookmarks_manager ();

        if (manager.get_n_items () == 0) {
            toplevel_stack.set_visible_child_name ("empty-state");
            search_entry.set_visible (false);
            edit_button.set_visible (false);
        }

        searching_bookmarks_list_box.set_sort_func (list_box_sort_func);
        set_search_filter (searching_bookmarks_list_box, this);
        set_search_filter (tag_detail_list_box, this);

        unowned GLib.Sequence<string> tags = manager.get_tags ();
        for (var iter = tags.get_begin_iter (); !iter.is_end (); iter = iter.next ()) {
            unowned string tag = iter.get ();

            if (manager.has_bookmarks_with_tag (tag)) {
                var tag_row = create_tag_row (tag);
                set_row_is_editable (tag_row, false);
                searching_bookmarks_list_box.append (tag_row);
            }
        }

        unowned GLib.Sequence<Ephy.Bookmark> bookmarks = manager.get_bookmarks ();
        for (var iter = bookmarks.get_begin_iter (); !iter.is_end (); iter = iter.next ()) {
            var bookmark_row = create_bookmark_row (iter.get ());
            bookmark_row.set_can_move (false);
            searching_bookmarks_list_box.append (bookmark_row);
        }

        if (!manager.get_bookmarks_order ().is_empty ()) {
            populate_bookmarks_list_box ();
        } else {
            for (var iter = tags.get_begin_iter (); !iter.is_end (); iter = iter.next ()) {
                unowned string tag = iter.get ();

                if (manager.has_bookmarks_with_tag (tag))
                    bookmarks_list_box.append (create_tag_row (tag));
            }

            var untagged = manager.get_bookmarks_with_tag (null);
            for (var iter = untagged.get_begin_iter (); !iter.is_end (); iter = iter.next ())
                bookmarks_list_box.append (create_bookmark_row (iter.get ()));

            update_rows_movable (bookmarks_list_box);
            update_bookmarks_order ();
        }

        manager.bookmark_added.connect (bookmark_added_cb);
        manager.bookmark_removed.connect (bookmark_removed_cb);
        manager.tag_created.connect (tag_created_cb);
        manager.tag_deleted.connect (tag_deleted_cb);
        manager.bookmark_tag_added.connect (bookmark_tag_added_cb);
        manager.bookmark_tag_removed.connect (bookmark_tag_removed_cb);
        manager.sorted.connect (sorted_cb);
    }

    /* Static and unowned: the list box must not hold a reference on its parent */
    private static void set_search_filter (Gtk.ListBox list_box, Ephy.BookmarksDialog dialog) {
        unowned Ephy.BookmarksDialog self = dialog;

        list_box.set_filter_func ((row) => {
            string title_casefold = ((Adw.PreferencesRow) row).title.casefold ();
            string search_casefold = self.search_entry.get_text ().casefold ();

            return title_casefold.contains (search_casefold);
        });
    }

    private void tag_detail_back () {
        search_entry.set_text ("");
        toplevel_stack.set_visible_child_name ("default");
        tag_detail_list_box.remove_all ();
    }

    private void update_rows_movable (Gtk.ListBox list_box) {
        unowned Gtk.ListBoxRow? row;
        int n_rows = 0;

        while (list_box.get_row_at_index (n_rows) != null)
            n_rows++;

        for (int i = 0; (row = list_box.get_row_at_index (i)) != null; i++) {
            row.action_set_enabled ("row.move-up", i > 0);
            row.action_set_enabled ("row.move-down", i < n_rows - 1);

            if (row is Ephy.BookmarkRow)
                ((Ephy.BookmarkRow) row).set_movable (n_rows > 1);
            else if (row is Ephy.BookmarkTagRow)
                ((Ephy.BookmarkTagRow) row).set_movable (n_rows > 1);
        }
    }

    private void update_bookmarks_order () {
        unowned Gtk.ListBoxRow? row;

        manager.clear_bookmarks_order ();

        for (int i = 0; (row = bookmarks_list_box.get_row_at_index (i)) != null; i++) {
            if (row is Ephy.BookmarkRow)
                manager.add_to_bookmarks_order ("bookmark", ((Ephy.BookmarkRow) row).get_bookmark_url (), i);
            else
                manager.add_to_bookmarks_order ("tag", ((Ephy.BookmarkTagRow) row).tag, i);
        }

        manager.save_and_warn (true, false, manager.save_warn_on_error_cancellable ());
    }

    private void update_tags_order () {
        unowned Gtk.ListBoxRow? row;
        var urls = new GLib.Sequence<string> ();

        manager.tags_order_clear_tag (tag_detail_tag);

        for (int i = 0; (row = tag_detail_list_box.get_row_at_index (i)) != null; i++) {
            unowned string url = ((Ephy.BookmarkRow) row).get_bookmark_url ();

            urls.insert_sorted ("%i:%s".printf (i + 1, url), compare_strings);
        }

        manager.tags_order_add_tag (tag_detail_tag, (owned) urls);

        manager.save_and_warn (false, true, manager.save_warn_on_error_cancellable ());
    }

    private static int compare_strings (string a, string b) {
        return GLib.strcmp (a, b);
    }

    /* Tags used to only store their URL and not their index. If this is the case, the whole item is the URL. */
    private static string? url_of_order_item (string item) {
        string[] split = item.split_set (":", 2);
        unowned string index = split[0];

        for (int i = 0; i < index.length; i++) {
            if (!((unichar) index[i]).isdigit ())
                return item;
        }

        return split[1];
    }

    private static int tags_order_compare_func (string url1, string url2) {
        return GLib.strcmp (url_of_order_item (url1), url_of_order_item (url2));
    }

    private void update_tags_order_without_list_box (string tag, bool do_save) {
        GLib.Sequence<string>? current_order = manager.tags_order_get_tag (tag);

        /* Add URLs to the sequence from the existing variant. Skip bookmarks that
         * aren't in the tag anymore. */
        var urls = new GLib.Sequence<string> ();
        if (current_order != null) {
            for (var iter = current_order.get_begin_iter (); !iter.is_end (); iter = iter.next ()) {
                unowned string url = iter.get ();
                unowned Ephy.Bookmark? bookmark = manager.get_bookmark_by_url (url);

                if (bookmark == null || !bookmark.has_tag (tag))
                    continue;

                urls.insert_sorted ("%i:%s".printf (iter.get_position (), url), compare_strings);
            }
        }

        /* Add any bookmarks not already added to the sequence. */
        var bookmarks = manager.get_bookmarks_with_tag (tag);
        for (var iter = bookmarks.get_begin_iter (); !iter.is_end (); iter = iter.next ()) {
            unowned string url = iter.get ().get_url ();

            if (urls.lookup (url, tags_order_compare_func) == null)
                urls.insert_sorted ("%i:%s".printf (urls.get_length () + 1, url), compare_strings);
        }

        manager.tags_order_clear_tag (tag);
        manager.tags_order_add_tag (tag, (owned) urls);

        if (do_save)
            manager.save_and_warn (false, true, manager.save_warn_on_error_cancellable ());
    }

    private void row_moved_cb (Adw.ActionRow row, Adw.ActionRow dest_row) {
        int index = dest_row.get_index ();
        unowned Gtk.Widget? list_box = row.steal_data<unowned Gtk.Widget> ("list-box");
        unowned Gtk.Widget? dest_list_box = dest_row.get_parent ();
        string visible_child = toplevel_stack.get_visible_child_name ();

        if (list_box != dest_list_box)
            return;

        Adw.ActionRow keep = row;
        ((Gtk.ListBox) dest_list_box).remove (keep);
        ((Gtk.ListBox) dest_list_box).insert (keep, index);

        if (visible_child == "default") {
            update_bookmarks_order ();
            manager.sorted (null);
        } else {
            update_tags_order ();
            manager.sorted (tag_detail_tag);
        }
    }

    private void remove_bookmark_row (Gtk.ListBox list_box, string url) {
        unowned Gtk.ListBoxRow? row;

        for (int i = 0; (row = list_box.get_row_at_index (i)) != null; i++) {
            if (row is Ephy.BookmarkRow && ((Ephy.BookmarkRow) row).get_bookmark_url () == url) {
                list_box.remove (row);
                break;
            }
        }
    }

    private static void remove_tag_rows (Gtk.ListBox list_box, string tag) {
        unowned Gtk.ListBoxRow? row;

        for (int i = 0; (row = list_box.get_row_at_index (i)) != null; i++) {
            if (row is Ephy.BookmarkTagRow && ((Ephy.BookmarkTagRow) row).tag == tag)
                list_box.remove (row);
        }
    }

    private void remove_tag_row (string tag) {
        remove_tag_rows (bookmarks_list_box, tag);

        update_rows_movable (bookmarks_list_box);
        update_bookmarks_order ();

        remove_tag_rows (searching_bookmarks_list_box, tag);
    }

    private static bool has_tag_row (Gtk.ListBox list_box, string tag) {
        unowned Gtk.ListBoxRow? row;

        for (int i = 0; (row = list_box.get_row_at_index (i)) != null; i++) {
            if (row is Ephy.BookmarkTagRow && ((Ephy.BookmarkTagRow) row).tag == tag)
                return true;
        }

        return false;
    }

    private void bookmark_tag_added_cb (Ephy.Bookmark bookmark, string tag) {
        /* If the bookmark no longer has 0 tags, we remove it from the tags list box */
        if (bookmark.tags.get_length () == 1) {
            remove_bookmark_row (bookmarks_list_box, bookmark.get_url ());
            update_rows_movable (bookmarks_list_box);
        }

        /* If we are on the tag detail list box, then the user has toggled the state
         * of the tag widget multiple times. The first time the bookmark was removed
         * from the list box. Now we have to add it back. */
        if (toplevel_stack.get_visible_child_name () == "tag_detail" && tag_detail_tag == tag) {
            tag_detail_list_box.append (create_bookmark_row (bookmark));
            update_rows_movable (tag_detail_list_box);
            update_tags_order ();
        } else {
            update_tags_order_without_list_box (tag, true);
        }

        if (!has_tag_row (bookmarks_list_box, tag)) {
            bookmarks_list_box.prepend (create_tag_row (tag));
            update_rows_movable (bookmarks_list_box);
            update_bookmarks_order ();

            var tag_row = create_tag_row (tag);
            set_row_is_editable (tag_row, false);
            searching_bookmarks_list_box.append (tag_row);
        }
    }

    private void bookmark_tag_removed_cb (Ephy.Bookmark bookmark, string tag) {
        /* If the bookmark has 0 tags after removing one, we add it to the tags list
         * box */
        if (bookmark.tags.is_empty ()) {
            unowned Gtk.ListBoxRow? row;
            bool exists = false;

            for (int i = 0; (row = bookmarks_list_box.get_row_at_index (i)) != null; i++) {
                if (row is Ephy.BookmarkRow && ((Ephy.BookmarkRow) row).get_bookmark_url () == bookmark.get_url ()) {
                    exists = true;
                    break;
                }
            }

            if (!exists) {
                bookmarks_list_box.append (create_bookmark_row (bookmark));
                update_rows_movable (bookmarks_list_box);
            }
        }

        /* If we are on the tag detail list box of the tag that was removed, we
         * remove the bookmark from it to reflect the changes. */
        if (toplevel_stack.get_visible_child_name () == "tag_detail" && tag_detail_tag == tag) {
            remove_bookmark_row (tag_detail_list_box, bookmark.get_url ());
            update_rows_movable (tag_detail_list_box);
            update_tags_order ();

            /* If we removed the tag's last bookmark, switch back to the tags list. */
            if (!manager.has_bookmarks_with_tag (tag))
                tag_detail_back ();
        } else {
            update_tags_order_without_list_box (tag, true);
        }

        /* If the tag no longer contains bookmarks, remove it from the tags list */
        if (!manager.has_bookmarks_with_tag (tag))
            remove_tag_row (tag);
    }

    private Ephy.BookmarkRow create_bookmark_row (Ephy.Bookmark bookmark) {
        var row = new Ephy.BookmarkRow (bookmark);

        ((Ephy.BookmarkRow) row).move_row.connect (row_moved_cb);

        set_row_is_editable (row, is_editing);

        return row;
    }

    private void on_tag_row_activated (Adw.ActionRow row) {
        show_tag_detail (((Ephy.BookmarkTagRow) row).tag);
    }

    private Ephy.BookmarkTagRow create_tag_row (string tag) {
        var row = new Ephy.BookmarkTagRow (tag);

        set_row_is_editable (row, is_editing);

        ((Ephy.BookmarkTagRow) row).activated.connect (on_tag_row_activated);
        ((Ephy.BookmarkTagRow) row).move_row.connect (row_moved_cb);

        return row;
    }

    /* Static: the toast may live in the window, and must not hold a reference on the sidebar */
    private static void connect_undo (Adw.Toast toast, Ephy.Bookmark bookmark) {
        toast.button_clicked.connect (() => {
            unowned Ephy.BookmarksManager manager = Ephy.Shell.get_default ().get_bookmarks_manager ();

            if (manager.get_bookmark_by_url (bookmark.get_url ()) == null)
                manager.add_bookmark (bookmark);
        });
    }

    private void bookmark_added_cb (Ephy.Bookmark bookmark) {
        unowned GLib.Sequence<string> tags = bookmark.tags;

        if (tags.is_empty ()) {
            bookmarks_list_box.append (create_bookmark_row (bookmark));
            update_rows_movable (bookmarks_list_box);
            update_bookmarks_order ();
        } else {
            for (var iter = tags.get_begin_iter (); !iter.is_end (); iter = iter.next ()) {
                unowned string tag = iter.get ();

                update_tags_order_without_list_box (tag, false);

                if (!has_tag_row (bookmarks_list_box, tag)) {
                    bookmarks_list_box.prepend (create_tag_row (tag));
                    update_rows_movable (bookmarks_list_box);
                    update_bookmarks_order ();

                    var row = create_tag_row (tag);
                    row.set_editable (false);
                    searching_bookmarks_list_box.append (row);
                }
            }
        }

        manager.save_and_warn (false, true, manager.save_warn_on_error_cancellable ());

        var row = create_bookmark_row (bookmark);
        row.set_can_move (false);
        searching_bookmarks_list_box.append (row);

        if (toplevel_stack.get_visible_child_name () == "empty-state") {
            toplevel_stack.set_visible_child_name ("default");
            search_entry.set_visible (true);
            edit_button.set_visible (true);
        } else if (toplevel_stack.get_visible_child_name () == "tag_detail") {
            if (bookmark.has_tag (tag_detail_tag)) {
                tag_detail_list_box.append (create_bookmark_row (bookmark));
                update_rows_movable (tag_detail_list_box);
            }
        }
    }

    private void bookmark_removed_cb (Ephy.Bookmark bookmark) {
        unowned Ephy.Window window = (Ephy.Window) get_root ();
        unowned Gtk.Window? active_window = Ephy.Shell.get_default ().get_active_window ();

        remove_bookmark_row (bookmarks_list_box, bookmark.get_url ());
        remove_bookmark_row (tag_detail_list_box, bookmark.get_url ());
        remove_bookmark_row (searching_bookmarks_list_box, bookmark.get_url ());

        update_rows_movable (bookmarks_list_box);
        update_rows_movable (tag_detail_list_box);

        if (manager.get_n_items () == 0) {
            toplevel_stack.set_visible_child_name ("empty-state");
            search_entry.set_visible (false);
            edit_button.set_visible (false);
            set_is_editing (false);
        } else if (toplevel_stack.get_visible_child_name () == "tag_detail" &&
                   !manager.has_bookmarks_with_tag (tag_detail_tag)) {
            /* If we removed the tag's last bookmark, switch back to the tags list. */
            tag_detail_back ();
        }

        unowned GLib.Sequence<string> tags = manager.get_tags ();
        for (var iter = tags.get_begin_iter (); !iter.is_end (); iter = iter.next ()) {
            unowned string tag = iter.get ();

            update_tags_order_without_list_box (tag, false);

            /* If the tag no longer contains bookmarks, remove it from the tags list */
            if (!manager.has_bookmarks_with_tag (tag))
                remove_tag_row (tag);
        }

        update_bookmarks_order ();
        manager.save_and_warn (false, true, manager.save_warn_on_error_cancellable ());

        if ((Gtk.Window) window == active_window) {
            var toast = new Adw.Toast (_("Bookmark removed"));

            toast.set_button_label (_("_Undo"));

            connect_undo (toast, bookmark);

            if (window.get_show_sidebar ())
                toast_overlay.add_toast ((owned) toast);
            else
                window.add_toast ((owned) toast);
        }
    }

    private void tag_created_cb (string tag) {
        bookmarks_list_box.prepend (create_tag_row (tag));
        update_rows_movable (bookmarks_list_box);
        update_bookmarks_order ();

        var tag_row = create_tag_row (tag);
        set_row_is_editable (tag_row, false);
        searching_bookmarks_list_box.append (tag_row);
    }

    private static bool remove_first_tag_row (Gtk.ListBox list_box, string tag) {
        unowned Gtk.ListBoxRow? row;

        for (int i = 0; (row = list_box.get_row_at_index (i)) != null; i++) {
            if (row is Ephy.BookmarkTagRow && ((Ephy.BookmarkTagRow) row).tag == tag) {
                list_box.remove (row);
                return true;
            }
        }

        return false;
    }

    private void tag_deleted_cb (string tag) {
        if (remove_first_tag_row (bookmarks_list_box, tag))
            update_rows_movable (bookmarks_list_box);

        update_bookmarks_order ();

        remove_first_tag_row (searching_bookmarks_list_box, tag);

        if (toplevel_stack.get_visible_child_name () == "tag_detail" && tag_detail_tag == tag)
            tag_detail_back ();

        manager.tags_order_clear_tag (tag);
        manager.save_and_warn (false, true, manager.save_warn_on_error_cancellable ());
    }

    private static int list_box_sort_func (Gtk.ListBoxRow row1, Gtk.ListBoxRow row2) {
        unowned string title1 = ((Adw.PreferencesRow) row1).title;
        unowned string title2 = ((Adw.PreferencesRow) row2).title;

        if (row1 is Ephy.BookmarkTagRow && row2 is Ephy.BookmarkTagRow)
            return Ephy.Bookmark.tags_compare (title1, title2);

        if (row1 is Ephy.BookmarkRow && row2 is Ephy.BookmarkRow)
            return Ephy.Bookmark.bookmarks_compare_func (((Ephy.BookmarkRow) row1).bookmark,
                                                         ((Ephy.BookmarkRow) row2).bookmark);

        if (row1 is Ephy.BookmarkTagRow)
            return -1;
        if (row2 is Ephy.BookmarkTagRow)
            return 1;

        return GLib.strcmp (title1, title2);
    }

    private void show_tag_detail (string tag) {
        GLib.Sequence<string>? tag_order = manager.tags_order_get_tag (tag);

        if (tag_order != null) {
            populate_tag_detail_list_box (tag_order);
        } else {
            var bookmarks = manager.get_bookmarks_with_tag (tag);
            for (var iter = bookmarks.get_begin_iter (); !iter.is_end (); iter = iter.next ())
                tag_detail_list_box.append (create_bookmark_row (iter.get ()));

            update_rows_movable (tag_detail_list_box);
        }

        tag_detail_label.set_label (tag);

        toplevel_stack.set_visible_child_name ("tag_detail");
        search_entry.set_text ("");
        search_entry.set_state_flags (Gtk.StateFlags.NORMAL, true);

        tag_detail_tag = tag;

        update_tags_order ();
    }

    private static void row_clicked_cb (Gtk.GestureClick gesture, int n_click, double x, double y, Ephy.BookmarksDialog self) {
        uint button = gesture.get_current_button ();

        if (button != Gdk.BUTTON_PRIMARY && button != Gdk.BUTTON_MIDDLE) {
            gesture.set_state (Gtk.EventSequenceState.DENIED);
            return;
        }

        unowned Gtk.ListBox list = (Gtk.ListBox) gesture.get_widget ();

        gesture.set_state (Gtk.EventSequenceState.CLAIMED);

        unowned Gtk.ListBoxRow? row = list.get_row_at_y ((int) y);
        if (row == null)
            return;

        if (row is Ephy.BookmarkRow) {
            Gdk.ModifierType modifiers = gesture.get_current_event_state () & Gtk.accelerator_get_default_mod_mask ();
            Ephy.LinkFlags flags = Ephy.link_flags_from_modifiers (modifiers, button == Gdk.BUTTON_MIDDLE);

            ((Ephy.BookmarkRow) row).open (flags);

            /* Close the bookmarks sidebar if flags == 0, since this indicates we are not opening the link in a new tab. */
            if (flags == 0)
                ((Ephy.Window) self.get_root ()).toggle_bookmarks ();
        } else {
            self.show_tag_detail (((Ephy.BookmarkTagRow) row).tag);
        }
    }

    private static void set_row_is_editable (Gtk.Widget row, bool editable) {
        if (row is Ephy.BookmarkRow)
            ((Ephy.BookmarkRow) row).set_editable (editable);
        else if (row is Ephy.BookmarkTagRow)
            ((Ephy.BookmarkTagRow) row).set_editable (editable);
    }

    public void set_is_editing (bool is_editing) {
        bool has_bookmarks = manager.get_n_items () > 0;
        unowned Gtk.ListBoxRow? row;

        this.is_editing = is_editing;

        edit_button.set_visible (has_bookmarks && !is_editing);
        done_button.set_visible (has_bookmarks && is_editing);

        for (int i = 0; (row = bookmarks_list_box.get_row_at_index (i)) != null; i++)
            set_row_is_editable (row, is_editing);
        for (int i = 0; (row = tag_detail_list_box.get_row_at_index (i)) != null; i++)
            set_row_is_editable (row, is_editing);
        for (int i = 0; (row = searching_bookmarks_list_box.get_row_at_index (i)) != null; i++) {
            if (row is Ephy.BookmarkRow)
                set_row_is_editable (row, is_editing);
        }
    }

    private static void on_close_button_clicked (Gtk.Button button) {
        ((Ephy.Window) button.get_root ()).toggle_bookmarks ();
    }

    private static void on_edit_button_clicked (Gtk.Button button, Ephy.BookmarksDialog self) {
        self.set_is_editing (true);
    }

    private static void on_done_button_clicked (Gtk.Button button, Ephy.BookmarksDialog self) {
        self.set_is_editing (false);
    }

    private static bool has_mapped_row (Gtk.ListBox list_box) {
        unowned Gtk.ListBoxRow? row;

        for (int i = 0; (row = list_box.get_row_at_index (i)) != null; i++) {
            if (row.get_mapped ())
                return true;
        }

        return false;
    }

    private static void on_search_entry_changed (Gtk.SearchEntry entry, Ephy.BookmarksDialog self) {
        bool has_bookmarks = self.manager.get_n_items () > 0;
        bool tag_detail_has_row = self.tag_detail_list_box.get_row_at_index (0) != null;

        self.tag_detail_list_box.invalidate_filter ();
        self.searching_bookmarks_list_box.invalidate_filter ();

        if (entry.get_text () == "") {
            if (!has_bookmarks)
                self.toplevel_stack.set_visible_child_name ("empty-state");
            else if (tag_detail_has_row)
                self.toplevel_stack.set_visible_child_name ("tag_detail");
            else
                self.toplevel_stack.set_visible_child_name ("default");

            return;
        }

        if (tag_detail_has_row) {
            self.toplevel_stack.set_visible_child_name ("tag_detail");

            if (has_mapped_row (self.tag_detail_list_box))
                return;
        } else {
            self.toplevel_stack.set_visible_child_name ("searching_bookmarks");

            if (has_mapped_row (self.searching_bookmarks_list_box))
                return;
        }

        self.toplevel_stack.set_visible_child_name ("empty-state");
    }

    private static bool on_search_entry_key_pressed (Gtk.EventControllerKey key_controller,
                                                     uint keyval,
                                                     uint keycode,
                                                     Gdk.ModifierType state,
                                                     Ephy.BookmarksDialog self) {
        if (keyval == Gdk.Key.Escape) {
            ((Ephy.Window) self.get_ancestor (typeof (Ephy.Window))).toggle_bookmarks ();
            return true;
        }

        return false;
    }

    private void populate_bookmarks_list_box () {
        unowned GLib.Sequence<GLib.Variant> order = manager.get_bookmarks_order ();

        for (var iter = order.get_begin_iter (); !iter.is_end (); iter = iter.next ()) {
            unowned GLib.Variant variant = iter.get ();
            string type = variant.get_child_value (0).get_string ();
            string item = variant.get_child_value (1).get_string ();
            int index = variant.get_child_value (2).get_int32 ();
            Gtk.Widget row;

            if (type == "bookmark") {
                unowned Ephy.Bookmark? bookmark = manager.get_bookmark_by_url (item);
                if (bookmark == null)
                    continue;

                row = create_bookmark_row (bookmark);
            } else {
                row = create_tag_row (item);
            }

            bookmarks_list_box.insert (row, index);
        }

        update_rows_movable (bookmarks_list_box);
    }

    private void populate_tag_detail_list_box (GLib.Sequence<string> order) {
        for (var iter = order.get_begin_iter (); !iter.is_end (); iter = iter.next ()) {
            string? url = url_of_order_item (iter.get ());
            unowned Ephy.Bookmark? bookmark = url != null ? manager.get_bookmark_by_url (url) : null;

            if (bookmark != null)
                tag_detail_list_box.append (create_bookmark_row (bookmark));
        }

        update_rows_movable (tag_detail_list_box);
    }

    private void sorted_cb (string? view) {
        if (view == null) {
            bookmarks_list_box.remove_all ();
            populate_bookmarks_list_box ();
        } else if (tag_detail_tag == view) {
            GLib.Sequence<string>? order = manager.tags_order_get_tag (view);

            tag_detail_list_box.remove_all ();

            if (order != null)
                populate_tag_detail_list_box (order);
        }
    }

    [CCode (cname = "ephy_bookmarks_dialog_focus")]
    public void focus_search () {
        search_entry.grab_focus ();
    }

    public void clear_search () {
        search_entry.delete_text (0, -1);
    }
}
