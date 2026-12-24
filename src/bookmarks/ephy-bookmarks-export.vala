/* -*- Mode: Vala; indent-tabs-mode: nil; tab-width: 4 -*- */
/*
 *  Copyright © 2016 Iulian-Gabriel Radu <iulian.radu67@gnome.org>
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

private static void insert_variant (Gvdb.Builder table, string key, GLib.Variant value) {
    unowned Gvdb.Item item = table.insert (key);
    item.set_value (value);
}

private static GLib.Variant build_variant (Ephy.Bookmark bookmark) {
    var builder = new GLib.VariantBuilder (new GLib.VariantType ("(xssxbas)"));

    builder.add ("x", bookmark.time_added);
    builder.add ("s", bookmark.title);
    builder.add ("s", bookmark.id);
    builder.add ("x", bookmark.get_server_time_modified ());
    builder.add ("b", bookmark.is_uploaded ());

    builder.open (new GLib.VariantType ("as"));
    for (var iter = bookmark.tags.get_begin_iter (); !iter.is_end (); iter = iter.next ())
        builder.add ("s", iter.get ());
    builder.close ();

    return builder.end ();
}

private static void add_to_tags_order_table (GLib.Variant variant, Gvdb.Builder table) {
    /* A duplicate of the variant is stored so Oculus Web can still access the
     * original one while running. */
    var builder = new GLib.VariantBuilder (new GLib.VariantType ("(sa(si))"));
    string tag = variant.get_child_value (0).get_string ();
    var children = variant.get_child_value (1);

    builder.add ("s", tag);
    builder.open (new GLib.VariantType ("a(si)"));

    for (size_t i = 0; i < children.n_children (); i++) {
        var child = children.get_child_value (i);

        builder.open (new GLib.VariantType ("(si)"));
        builder.add ("s", child.get_child_value (0).get_string ());
        builder.add ("i", child.get_child_value (1).get_int32 ());
        builder.close ();
    }

    builder.close ();
    insert_variant (table, tag, builder.end ());
}

private static void add_to_bookmarks_order_table (GLib.Variant variant, Gvdb.Builder table) {
    string type = variant.get_child_value (0).get_string ();
    string item = variant.get_child_value (1).get_string ();
    int index = variant.get_child_value (2).get_int32 ();

    insert_variant (table, type + ":" + item, new GLib.Variant ("(ssi)", type, item, index));
}

/* Like Chrome and Firefox, leave the ampersands of a query string bare, and escape only those that would be read
 * as the start of an entity. */
private static string escape_url (string url) {
    string escaped = url;

    try {
        escaped = new GLib.Regex ("&(?=#?[A-Za-z0-9]+;)").replace_literal (url, -1, 0, "&amp;");
    } catch (GLib.RegexError e) {
        C.warning ("Failed to escape %s: %s", url, e.message);
    }

    return escaped.replace ("\"", "&quot;").replace ("<", "&lt;").replace (">", "&gt;");
}

private static void add_bookmark_to_html (Ephy.Bookmark bookmark, GLib.StringBuilder html) {
    var tags = new GLib.StringBuilder ();

    for (var iter = bookmark.tags.get_begin_iter (); !iter.is_end (); iter = iter.next ()) {
        if (tags.len > 0)
            tags.append_c (',');
        tags.append (iter.get ().replace ("\\", "\\\\").replace (",", "\\,"));
    }

    html.append_printf ("<DT><A HREF=\"%s\" ADD_DATE=\"%ld\" TAGS=\"%s\">%s</A>\n",
                        escape_url (bookmark.get_url ()),
                        (long) bookmark.time_added,
                        GLib.Markup.escape_text (tags.str),
                        GLib.Markup.escape_text (bookmark.title ?? ""));
}

private static void write_gvdb (GLib.Task task, owned Gvdb.Builder root_table, string filename, GLib.Cancellable? cancellable) {
    Gvdb.table_write_contents_async (root_table, filename, false, cancellable, (object, result) => {
        try {
            Gvdb.table_write_contents_finish (root_table, result);
            task.return_boolean (true);
        } catch (GLib.Error e) {
            task.return_error ((owned) e);
        }
    });
}

private static void write_html (GLib.Task task, GLib.File file, GLib.Bytes bytes, GLib.Cancellable? cancellable) {
    file.replace_contents_bytes_async.begin (bytes, null, false, GLib.FileCreateFlags.REPLACE_DESTINATION, cancellable, (object, result) => {
        try {
            file.replace_contents_async.end (result, null);
            task.return_boolean (true);
        } catch (GLib.Error e) {
            task.return_error ((owned) e);
        }
    });
}

public void bookmarks_export (Ephy.BookmarksManager manager,
                              string filename,
                              bool with_bookmarks_order,
                              bool with_tags_order,
                              GLib.Cancellable? cancellable,
                              [CCode (scope = "async")] owned GLib.AsyncReadyCallback? callback) {
    if (filename.has_suffix (".gvdb")) {
        var root_table = new Gvdb.Builder (null, null);

        if (with_tags_order) {
            var table = new Gvdb.Builder (root_table, "tags-order");
            for (var iter = manager.get_tags_order ().get_begin_iter (); !iter.is_end (); iter = iter.next ())
                add_to_tags_order_table (iter.get (), table);
        }

        {
            var table = new Gvdb.Builder (root_table, "tags");
            for (var iter = manager.get_tags ().get_begin_iter (); !iter.is_end (); iter = iter.next ())
                table.insert (iter.get ());
        }

        if (with_bookmarks_order) {
            var table = new Gvdb.Builder (root_table, "bookmarks-order");
            for (var iter = manager.get_bookmarks_order ().get_begin_iter (); !iter.is_end (); iter = iter.next ())
                add_to_bookmarks_order_table (iter.get (), table);
        }

        {
            var table = new Gvdb.Builder (root_table, "bookmarks");
            for (var iter = manager.get_bookmarks ().get_begin_iter (); !iter.is_end (); iter = iter.next ()) {
                unowned Ephy.Bookmark bookmark = iter.get ();
                insert_variant (table, bookmark.get_url (), build_variant (bookmark));
            }
        }

        GLib.Task task = C.task_new (manager, cancellable, (owned) callback);
        task.set_static_name ("ephy_bookmarks_export");

        write_gvdb (task, (owned) root_table, filename, cancellable);
    } else {
        var html = new GLib.StringBuilder ("<!DOCTYPE NETSCAPE-Bookmark-file-1>\n");
        html.append ("<META HTTP-EQUIV=\"Content-Type\" CONTENT=\"text/html; charset=UTF-8\">\n");
        html.append ("<TITLE>Bookmarks</TITLE>\n");
        html.append ("<H1>Oculus Web Bookmarks</H1>\n");
        html.append ("<DL><p>\n");

        for (var iter = manager.get_bookmarks ().get_begin_iter (); !iter.is_end (); iter = iter.next ())
            add_bookmark_to_html (iter.get (), html);

        html.append ("</DL>\n");

        GLib.Task task = C.task_new (manager, cancellable, (owned) callback);
        task.set_static_name ("ephy_bookmarks_export");

        write_html (task, GLib.File.new_for_path (filename), new GLib.Bytes (html.str.data), cancellable);
    }
}

public bool bookmarks_export_finish (Ephy.BookmarksManager manager, GLib.AsyncResult result) throws GLib.Error {
    assert (GLib.Task.is_valid (result, manager));

    return ((GLib.Task) result).propagate_boolean ();
}

}
