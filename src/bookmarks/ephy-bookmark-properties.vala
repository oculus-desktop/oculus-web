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

public sealed class Ephy.BookmarkProperties : Adw.Dialog {
    private unowned Ephy.BookmarksManager manager;
    private Ephy.Bookmark _bookmark;
    private bool _bookmark_is_new;

    private unowned Adw.HeaderBar header_bar;
    private unowned Adw.HeaderBar tag_header_bar;
    private unowned Adw.NavigationView navigation_view;
    private unowned Adw.EntryRow name_row;
    private unowned Adw.EntryRow address_row;
    private unowned Gtk.Widget cancel_button;
    private unowned Gtk.Widget add_button;
    private unowned Gtk.Widget remove_button;
    private unowned Adw.EntryRow add_tag_row;
    private unowned Gtk.ListBox tag_list;

    public Ephy.Bookmark bookmark {
        construct { _bookmark = value; }
    }

    public bool bookmark_is_new {
        construct { _bookmark_is_new = value; }
    }

    class construct {
        set_template_from_resource ("/com/oculusdesktop/web/gtk/bookmark-properties.ui");

        bind_template_child_full ("navigation_view", false, 0);
        bind_template_child_full ("name_row", false, 0);
        bind_template_child_full ("address_row", false, 0);
        bind_template_child_full ("cancel_button", false, 0);
        bind_template_child_full ("add_button", false, 0);
        bind_template_child_full ("remove_button", false, 0);
        bind_template_child_full ("add_tag_row", false, 0);
        bind_template_child_full ("tag_list", false, 0);
        bind_template_child_full ("header_bar", false, 0);
        bind_template_child_full ("tag_header_bar", false, 0);

        bind_template_callback_full ("on_tags_activated", (GLib.Callback) on_tags_activated);
        bind_template_callback_full ("on_add_tag_entry_changed", (GLib.Callback) on_add_tag_entry_changed);
        bind_template_callback_full ("on_add_tag_entry_activated", (GLib.Callback) on_add_tag_entry_activated);

        install_action ("bookmark-properties.add-tag", null, (widget, action_name, parameter) => {
            ((Ephy.BookmarkProperties) widget).add_tag ();
        });
        install_action ("bookmark-properties.remove-bookmark", null, (widget, action_name, parameter) => {
            ((Ephy.BookmarkProperties) widget).remove_bookmark ();
        });
        install_action ("bookmark-properties.save-bookmark", null, (widget, action_name, parameter) => {
            ((Ephy.BookmarkProperties) widget).save_bookmark ();
        });
    }

    construct {
        init_template ();

        navigation_view = (Adw.NavigationView) get_template_child (typeof (Ephy.BookmarkProperties), "navigation_view");
        name_row = (Adw.EntryRow) get_template_child (typeof (Ephy.BookmarkProperties), "name_row");
        address_row = (Adw.EntryRow) get_template_child (typeof (Ephy.BookmarkProperties), "address_row");
        cancel_button = (Gtk.Widget) get_template_child (typeof (Ephy.BookmarkProperties), "cancel_button");
        add_button = (Gtk.Widget) get_template_child (typeof (Ephy.BookmarkProperties), "add_button");
        remove_button = (Gtk.Widget) get_template_child (typeof (Ephy.BookmarkProperties), "remove_button");
        add_tag_row = (Adw.EntryRow) get_template_child (typeof (Ephy.BookmarkProperties), "add_tag_row");
        tag_list = (Gtk.ListBox) get_template_child (typeof (Ephy.BookmarkProperties), "tag_list");
        header_bar = (Adw.HeaderBar) get_template_child (typeof (Ephy.BookmarkProperties), "header_bar");
        tag_header_bar = (Adw.HeaderBar) get_template_child (typeof (Ephy.BookmarkProperties), "tag_header_bar");

        manager = Ephy.Shell.get_default ().get_bookmarks_manager ();

        tag_list.set_sort_func (tag_sort_func);

        /* Disable the "add-tag" action until text is inserted in the corresponding
         * entry */
        action_set_enabled ("bookmark-properties.add-tag", false);

        if (_bookmark_is_new)
            update_for_new_bookmark ();

        /* Set text for name entry */
        name_row.set_text (_bookmark.title);

        name_row.bind_property ("text", _bookmark, "title", GLib.BindingFlags.DEFAULT);

        /* Set text for address entry */
        address_row.set_text (Ephy.uri_decode (_bookmark.get_url ()));

        address_row.bind_property ("text", _bookmark, "bmkUri", GLib.BindingFlags.SYNC_CREATE, transform_bookmark_url);

        address_row.update_property (Gtk.AccessibleProperty.REQUIRED, true, -1);

        /* Create tag widgets */
        unowned GLib.Sequence<string> tags = manager.get_tags ();
        for (var iter = tags.get_begin_iter (); !iter.is_end (); iter = iter.next ()) {
            unowned string tag = iter.get ();
            bool selected = _bookmark.tags.lookup (tag, Ephy.Bookmark.tags_compare) != null;

            tag_list.insert (create_tag_widget (tag, selected), -1);
        }

        set_focus (name_row);
    }

    [CCode (type = "GtkWidget*")]
    public BookmarkProperties (Ephy.Bookmark bookmark, bool bookmark_is_new) {
        GLib.Object (bookmark: bookmark, bookmark_is_new: bookmark_is_new);
    }

    [CCode (type = "GtkWidget*")]
    public BookmarkProperties.for_window (Ephy.Window window) {
        unowned Ephy.BookmarksManager manager = Ephy.Shell.get_default ().get_bookmarks_manager ();
        unowned Ephy.Embed embed = ((Ephy.EmbedContainer) window).active_child;
        unowned string address = embed.web_view.get_address ();
        Ephy.Bookmark? bookmark = manager.get_bookmark_by_url (address);
        bool is_new = bookmark == null;

        if (is_new) {
            string id = Ephy.Bookmark.generate_random_id ();
            var tags = new GLib.Sequence<string> ();

            bookmark = new Ephy.Bookmark (address, embed.title, (owned) tags, id);
        }

        GLib.Object (bookmark: bookmark, bookmark_is_new: is_new);
    }

    [CCode (type = "GtkWidget*")]
    public BookmarkProperties.for_link (Ephy.Window window, string link) {
        unowned Ephy.BookmarksManager manager = Ephy.Shell.get_default ().get_bookmarks_manager ();
        Ephy.Bookmark? bookmark = manager.get_bookmark_by_url (link);
        bool is_new = bookmark == null;

        if (is_new) {
            string id = Ephy.Bookmark.generate_random_id ();
            var tags = new GLib.Sequence<string> ();

            bookmark = new Ephy.Bookmark (link, link, (owned) tags, id);
        }

        GLib.Object (bookmark: bookmark, bookmark_is_new: is_new);
    }

    ~BookmarkProperties () {
        manager.save_and_warn (false, false, manager.save_warn_on_error_cancellable ());
    }

    public unowned Gtk.Widget get_add_tag_button () {
        return add_tag_row;
    }

    private static int tag_sort_func (Gtk.ListBoxRow child1, Gtk.ListBoxRow child2) {
        return Ephy.Bookmark.tags_compare (((Adw.PreferencesRow) child1).title,
                                           ((Adw.PreferencesRow) child2).title);
    }

    private void tag_widget_button_clicked_cb (Gtk.Button button) {
        unowned Adw.ActionRow row = (Adw.ActionRow) button.get_ancestor (typeof (Adw.ActionRow));

        manager.delete_tag (row.title);

        tag_list.remove (row);
    }

    private void on_check_button_toggled (Gtk.CheckButton button) {
        unowned Adw.ActionRow row = (Adw.ActionRow) button.get_ancestor (typeof (Adw.ActionRow));

        if (!button.active)
            _bookmark.remove_tag (row.title);
        else
            _bookmark.add_tag (row.title);
    }

    private Adw.ActionRow create_tag_widget (string tag, bool selected) {
        bool default_tag = tag == _("Favorites");
        var widget = new Adw.ActionRow ();

        if (default_tag)
            widget.add_prefix (new Gtk.Image.from_icon_name ("ephy-heart-filled-symbolic"));

        var check_button = new Gtk.CheckButton ();
        check_button.set_valign (Gtk.Align.CENTER);
        check_button.update_property (Gtk.AccessibleProperty.LABEL, _("Select current tag"), -1);
        check_button.add_css_class ("selection-mode");
        check_button.set_active (selected);
        check_button.toggled.connect (on_check_button_toggled);
        widget.add_prefix (check_button);
        widget.set_activatable_widget (check_button);

        widget.set_use_markup (false);
        widget.set_title (tag);

        if (!default_tag) {
            var button = new Gtk.Button.from_icon_name ("edit-delete-symbolic");
            button.update_property (Gtk.AccessibleProperty.LABEL, _("Remove current tag"), -1);
            button.set_valign (Gtk.Align.CENTER);
            button.add_css_class ("flat");
            widget.add_suffix (button);
            button.clicked.connect (tag_widget_button_clicked_cb);
        }

        return widget;
    }

    private void add_tag () {
        string text = add_tag_row.get_text ();

        /* Create new tag with the given title if this bookmark isn't new. */
        /* If the bookmark is new, the tag will be added to the manager if the
         * bookmark is also added. */
        if (!_bookmark_is_new)
            manager.create_tag (text);

        /* Add tag to the bookmark's list of tags. */
        _bookmark.add_tag (text);

        /* Create a new widget for the new tag */
        tag_list.insert (create_tag_widget (text, true), -1);

        /* Empty entry and disable button's action until new text is inserted */
        add_tag_row.set_text ("");

        add_tag_row.grab_focus ();
    }

    private void remove_bookmark () {
        unowned Adw.Dialog dialog = (Adw.Dialog) get_ancestor (typeof (Adw.Dialog));

        manager.remove_bookmark (_bookmark);

        dialog.close ();
    }

    private void save_bookmark () {
        for (var iter = _bookmark.tags.get_begin_iter (); !iter.is_end (); iter = iter.next ()) {
            unowned string tag = iter.get ();

            if (!manager.tag_exists (tag))
                manager.create_tag (tag);
        }

        manager.add_bookmark (_bookmark);

        close ();
    }

    private void update_for_new_bookmark () {
        unowned Adw.NavigationPage default_page = navigation_view.find_page ("default");

        default_page.set_title (_("Add Bookmark"));
        header_bar.set_show_end_title_buttons (false);
        tag_header_bar.set_show_end_title_buttons (false);
        remove_button.get_parent ().set_visible (false);
        cancel_button.set_visible (true);
        add_button.set_visible (true);
    }

    private static void on_tags_activated (Adw.ActionRow row, Ephy.BookmarkProperties self) {
        self.navigation_view.push_by_tag ("tags");
    }

    private static void on_add_tag_entry_changed (Adw.EntryRow row, Ephy.BookmarkProperties self) {
        unowned string text = self.add_tag_row.get_text ();

        self.action_set_enabled ("bookmark-properties.add-tag", !(self.manager.tag_exists (text) || text == ""));
    }

    private static void on_add_tag_entry_activated (Adw.EntryRow row, Ephy.BookmarkProperties self) {
        unowned string text = row.get_text ();

        if (!self.manager.tag_exists (text) && text != "")
            self.add_tag ();
    }

    private static bool transform_bookmark_url (GLib.Binding binding, GLib.Value from_value, ref GLib.Value to_value) {
        var address_row = (Gtk.Widget) binding.dup_source ();
        unowned string address = from_value.get_string ();
        unowned string? error_message = null;
        GLib.Uri? uri = null;

        try {
            uri = GLib.Uri.parse (address, GLib.UriFlags.PARSE_RELAXED);
        } catch (GLib.Error e) {
        }

        if (address == "")
            error_message = _("This field is required");
        else if (!address.has_prefix ("http://") && !address.has_prefix ("https://"))
            error_message = _("Address must start with either http:// or https://");
        else if (uri == null || uri.get_host () == null || uri.get_host () == "")
            error_message = _("Address is not a valid URL");

        if (error_message != null) {
            address_row.set_tooltip_text (error_message);
            address_row.add_css_class ("error");

            return false;
        }

        to_value.set_string (address);
        address_row.set_tooltip_text (null);
        address_row.remove_css_class ("error");

        return true;
    }
}
