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

[CCode (cname = "EphyBookmarksManager")]
public sealed class Ephy.BookmarksManager : GLib.Object, GLib.ListModel {
    private GLib.Cancellable? cancellable;

    private GLib.Sequence<Ephy.Bookmark> bookmarks = new GLib.Sequence<Ephy.Bookmark> ();
    private GLib.Sequence<string> tags = new GLib.Sequence<string> ();
    private GLib.Sequence<GLib.Variant> bookmarks_order = new GLib.Sequence<GLib.Variant> ();
    private GLib.Sequence<GLib.Variant> tags_order = new GLib.Sequence<GLib.Variant> ();

    private string gvdb_filename;
    /* Set when the file could be neither read nor copied aside, so must not be replaced */
    private bool save_blocked;

    public signal void bookmark_added (Ephy.Bookmark bookmark);
    public signal void bookmark_removed (Ephy.Bookmark bookmark);
    public signal void bookmark_title_changed (Ephy.Bookmark bookmark);
    public signal void bookmark_url_changed (Ephy.Bookmark bookmark);
    public signal void bookmark_tag_added (Ephy.Bookmark bookmark, string tag);
    public signal void bookmark_tag_removed (Ephy.Bookmark bookmark, string tag);
    public signal void tag_created (string tag);
    public signal void tag_deleted (string tag);
    public signal void sorted (string? view);

    construct {
        unowned Ephy.EmbedShell? shell = Ephy.EmbedShell.get_default ();

        cancellable = new GLib.Cancellable ();

        gvdb_filename = GLib.Path.build_filename (Ephy.profile_dir (), Defines.EPHY_BOOKMARKS_FILE);

        tags.insert_sorted (_("Favorites"), Ephy.Bookmark.tags_compare);

        /* Loading writes nothing: the search provider loads the file while the browser may be saving it */
        if (GLib.FileUtils.test (gvdb_filename, GLib.FileTest.EXISTS)) {
            try {
                Ephy.bookmarks_import (this, gvdb_filename);
            } catch (GLib.Error e) {
                C.warning ("Failed to load bookmarks from %s: %s", gvdb_filename, e.message);
                /* The next save replaces the file */
                save_blocked = !set_aside (gvdb_filename);
            }
        }

        if (shell != null) {
            unowned WebKit.FaviconDatabase? database = shell.get_favicon_database ();

            if (database != null)
                database.favicon_changed.connect (favicon_changed_cb);
        }
    }

    /* Keeps a copy of an unreadable bookmarks file, without replacing earlier copies */
    private static bool set_aside (string filename) {
        var source = GLib.File.new_for_path (filename);

        for (int i = 1; i <= 100; i++) {
            string copy = i == 1 ? filename + ".unreadable" : "%s.unreadable-%d".printf (filename, i);

            try {
                source.copy (GLib.File.new_for_path (copy), GLib.FileCopyFlags.NONE);
                C.warning ("The unreadable bookmarks file was copied to %s", copy);
                return true;
            } catch (GLib.Error e) {
                if (!(e is GLib.IOError.EXISTS)) {
                    C.warning ("Failed to copy %s aside: %s", filename, e.message);
                    break;
                }

                /* Loaded before: it has its copy */
                if (same_contents (filename, copy))
                    return true;
            }
        }

        return false;
    }

    private static bool same_contents (string first, string second) {
        try {
            return new GLib.MappedFile (first, false).get_bytes ().compare (
                new GLib.MappedFile (second, false).get_bytes ()) == 0;
        } catch (GLib.FileError e) {
            return false;
        }
    }

    public BookmarksManager () {
        GLib.Object ();
    }

    public override void dispose () {
        if (cancellable != null) {
            cancellable.cancel ();
            cancellable = null;
        }

        base.dispose ();
    }

    private void favicon_changed_cb (string page_uri, string favicon_uri) {
        for (var iter = bookmarks.get_begin_iter (); !iter.is_end (); iter = iter.next ()) {
            unowned Ephy.Bookmark bookmark = iter.get ();
            unowned string? url = bookmark.get_url ();

            if (url != null && (url == page_uri || page_uri.has_prefix (url)))
                bookmark.start_loading_icon ();
        }
    }

    private void bookmark_title_changed_cb (GLib.Object object, GLib.ParamSpec pspec) {
        bookmark_title_changed ((Ephy.Bookmark) object);
    }

    private void bookmark_url_changed_cb (GLib.Object object, GLib.ParamSpec pspec) {
        bookmark_url_changed ((Ephy.Bookmark) object);
    }

    private void bookmark_tag_added_cb (Ephy.Bookmark bookmark, string tag) {
        bookmark_tag_added (bookmark, tag);
    }

    private void bookmark_tag_removed_cb (Ephy.Bookmark bookmark, string tag) {
        bookmark_tag_removed (bookmark, tag);
    }

    private void watch_bookmark (Ephy.Bookmark bookmark) {
        bookmark.notify["title"].connect (bookmark_title_changed_cb);
        bookmark.notify["bmkUri"].connect (bookmark_url_changed_cb);
        bookmark.tag_added.connect (bookmark_tag_added_cb);
        bookmark.tag_removed.connect (bookmark_tag_removed_cb);
    }

    private void unwatch_bookmark (Ephy.Bookmark bookmark) {
        bookmark.notify["title"].disconnect (bookmark_title_changed_cb);
        bookmark.notify["bmkUri"].disconnect (bookmark_url_changed_cb);
        bookmark.tag_added.disconnect (bookmark_tag_added_cb);
        bookmark.tag_removed.disconnect (bookmark_tag_removed_cb);
    }

    private void add_bookmark_internal (Ephy.Bookmark bookmark, bool should_save) {
        var iter = bookmarks.insert_sorted (bookmark, Ephy.Bookmark.bookmarks_compare_func);

        /* Update list */
        items_changed (iter.get_position (), 0, 1);

        bookmark_added (bookmark);
        watch_bookmark (bookmark);

        if (should_save)
            save_and_warn (false, false, cancellable);
    }

    public void add_bookmark (Ephy.Bookmark bookmark) {
        add_bookmark_internal (bookmark, true);
    }

    /* Skips URLs that are bookmarked already: the file holds one bookmark for each URL */
    public void add_bookmarks (GLib.Sequence<Ephy.Bookmark> bookmarks) {
        var urls = new GLib.GenericSet<string> (GLib.str_hash, GLib.str_equal);

        for (var iter = this.bookmarks.get_begin_iter (); !iter.is_end (); iter = iter.next ())
            urls.add (iter.get ().get_url ());

        for (var iter = bookmarks.get_begin_iter (); !iter.is_end (); iter = iter.next ()) {
            unowned Ephy.Bookmark bookmark = iter.get ();

            if (urls.contains (bookmark.get_url ()))
                continue;

            urls.add (bookmark.get_url ());
            add_bookmark_internal (bookmark, false);
        }
    }

    public void remove_bookmark (Ephy.Bookmark bookmark) {
        var iter = bookmarks.get_begin_iter ();

        while (!iter.is_end () && iter.get ().id != bookmark.id)
            iter = iter.next ();
        assert (!iter.is_end ());

        /* Ensure the bookmark is removed from our list before the signal is emitted,
         * because this is the bookmark REMOVED signal after all, so callers expect
         * it to be already gone.
         */
        Ephy.Bookmark keep = bookmark;
        int position = iter.get_position ();
        iter.remove ();
        items_changed (position, 1, 0);
        bookmark_removed (keep);

        save_and_warn (false, false, cancellable);

        unwatch_bookmark (keep);
    }

    public unowned Ephy.Bookmark? get_bookmark_by_url (string url) {
        for (var iter = bookmarks.get_begin_iter (); !iter.is_end (); iter = iter.next ()) {
            unowned Ephy.Bookmark bookmark = iter.get ();

            if (bookmark.get_url () == url)
                return bookmark;
        }

        return null;
    }

    public unowned Ephy.Bookmark? get_bookmark_by_id (string id) {
        for (var iter = bookmarks.get_begin_iter (); !iter.is_end (); iter = iter.next ()) {
            unowned Ephy.Bookmark bookmark = iter.get ();

            if (bookmark.id == id)
                return bookmark;
        }

        return null;
    }

    public void create_tag (string tag) {
        var tag_iter = tags.search (tag, Ephy.Bookmark.tags_compare);
        var prev_tag_iter = tag_iter.prev ();

        if (prev_tag_iter.is_end () || prev_tag_iter.get () != tag) {
            tag_iter.insert_before (tag);
            tag_created (tag);
        }
    }

    public void delete_tag (string tag) {
        if (tag == _("Favorites"))
            return;

        var iter = tags.lookup (tag, Ephy.Bookmark.tags_compare);
        assert (iter != null);
        iter.remove ();

        /* Also remove the tag from each bookmark if they have it */
        for (var b = bookmarks.get_begin_iter (); !b.is_end (); b = b.next ())
            b.get ().remove_tag (tag);

        tag_deleted (tag);
    }

    public bool tag_exists (string tag) {
        return tags.lookup (tag, Ephy.Bookmark.tags_compare) != null;
    }

    public unowned GLib.Sequence<Ephy.Bookmark> get_bookmarks () {
        return bookmarks;
    }

    public GLib.Sequence<Ephy.Bookmark> get_bookmarks_with_tag (string? tag) {
        var result = new GLib.Sequence<Ephy.Bookmark> ();

        for (var iter = bookmarks.get_begin_iter (); !iter.is_end (); iter = iter.next ()) {
            unowned Ephy.Bookmark bookmark = iter.get ();

            if (tag == null ? bookmark.tags.is_empty () : bookmark.has_tag (tag))
                result.insert_sorted (bookmark, Ephy.Bookmark.bookmarks_compare_func);
        }

        return result;
    }

    public bool has_bookmarks_with_tag (string? tag) {
        return !get_bookmarks_with_tag (tag).is_empty ();
    }

    public unowned GLib.Sequence<string> get_tags () {
        return tags;
    }

    public unowned GLib.Sequence<GLib.Variant> get_bookmarks_order () {
        return bookmarks_order;
    }

    private static int sort_bookmarks_order (GLib.Variant variant_1, GLib.Variant variant_2) {
        return variant_1.get_child_value (2).get_int32 () - variant_2.get_child_value (2).get_int32 ();
    }

    public void add_to_bookmarks_order (string type, string item, int index) {
        var variant = new GLib.Variant ("(ssi)", type, item, index);
        bookmarks_order.insert_sorted (variant, sort_bookmarks_order);
    }

    public void clear_bookmarks_order () {
        bookmarks_order = new GLib.Sequence<GLib.Variant> ();
    }

    public unowned GLib.Sequence<GLib.Variant> get_tags_order () {
        return tags_order;
    }

    public GLib.Sequence<string>? tags_order_get_tag (string? tag) {
        for (var iter = tags_order.get_begin_iter (); !iter.is_end (); iter = iter.next ()) {
            unowned GLib.Variant variant = iter.get ();

            if (variant.get_child_value (0).get_string () == tag) {
                var urls = new GLib.Sequence<string> ();
                var children = variant.get_child_value (1);

                for (size_t i = 0; i < children.n_children (); i++)
                    urls.append (children.get_child_value (i).get_child_value (0).get_string ());

                return urls;
            }
        }

        return null;
    }

    public void tags_order_clear_tag (string? tag) {
        for (var iter = tags_order.get_begin_iter (); !iter.is_end (); iter = iter.next ()) {
            if (iter.get ().get_child_value (0).get_string () == tag) {
                iter.remove ();
                return;
            }
        }
    }

    public void tags_order_add_tag (string tag, owned GLib.Sequence<string> urls) {
        var builder = new GLib.VariantBuilder (new GLib.VariantType ("(sa(si))"));

        builder.add ("s", tag);
        builder.open (new GLib.VariantType ("a(si)"));

        for (var iter = urls.get_begin_iter (); !iter.is_end (); iter = iter.next ()) {
            builder.open (new GLib.VariantType ("(si)"));
            builder.add ("s", iter.get ());
            builder.add ("i", iter.get_position ());
            builder.close ();
        }

        builder.close ();
        tags_order.append (builder.end ());
    }

    public void tags_order_add_tag_variant (owned GLib.Variant variant) {
        tags_order.append ((owned) variant);
    }

    public static void save_warn_on_error_cb (GLib.Object? object, GLib.AsyncResult result, void* user_data) {
        try {
            ((Ephy.BookmarksManager) object).save_finish (result);
        } catch (GLib.Error e) {
            C.warning ("%s", e.message);
        }
    }

    public unowned GLib.Cancellable? save_warn_on_error_cancellable () {
        return cancellable;
    }

    /* save() with save_warn_on_error_cb(). Static callback, so that it can be used from destructors. */
    internal void save_and_warn (bool with_bookmarks_order, bool with_tags_order, GLib.Cancellable? cancellable) {
        save (with_bookmarks_order, with_tags_order, cancellable, warn_on_error);
    }

    private static void warn_on_error (GLib.Object? object, GLib.AsyncResult result) {
        save_warn_on_error_cb (object, result, null);
    }

    public void save (bool with_bookmarks_order,
                      bool with_tags_order,
                      GLib.Cancellable? cancellable,
                      [CCode (scope = "async")] owned GLib.AsyncReadyCallback? callback) {
        GLib.Task task = C.task_new (this, cancellable, (owned) callback);
        task.set_static_name ("ephy_bookmarks_manager_save");

        if (save_blocked) {
            task.return_error (new GLib.IOError.FAILED ("Not replacing the unreadable bookmarks file %s", gvdb_filename));
            return;
        }

        Ephy.bookmarks_export (this, gvdb_filename, with_bookmarks_order, with_tags_order, cancellable, (object, result) => {
            try {
                Ephy.bookmarks_export_finish ((Ephy.BookmarksManager) object, result);
                task.return_boolean (true);
            } catch (GLib.Error e) {
                task.return_error ((owned) e);
            }
        });
    }

    public bool save_finish (GLib.AsyncResult result) throws GLib.Error {
        assert (GLib.Task.is_valid (result, this));

        return ((GLib.Task) result).propagate_boolean ();
    }

    public bool save_sync () throws GLib.Error {
        var context = new GLib.MainContext ();
        var main_loop = new GLib.MainLoop (context, false);
        bool result = false;
        GLib.Error? error = null;

        context.push_thread_default ();
        save (false, false, null, (object, res) => {
            try {
                result = save_finish (res);
            } catch (GLib.Error e) {
                error = e;
            }
            main_loop.quit ();
        });
        main_loop.run ();
        context.pop_thread_default ();

        if (error != null)
            throw error;

        return result;
    }

    public GLib.Type get_item_type () {
        return typeof (Ephy.Bookmark);
    }

    public uint get_n_items () {
        return bookmarks.get_length ();
    }

    public GLib.Object? get_item (uint position) {
        if (position >= bookmarks.get_length ())
            return null;

        return bookmarks.get_iter_at_pos ((int) position).get ();
    }
}
