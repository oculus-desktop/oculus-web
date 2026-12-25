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

private const int BOOKMARKS_IMPORT_ERROR_TAGS = 1001;
private const int BOOKMARKS_IMPORT_ERROR_BOOKMARKS = 1002;

private static GLib.Quark import_error_quark () {
    return GLib.Quark.from_string ("BookmarksImportErrorQuark");
}

private static GLib.Error import_error (int code, string message) {
    return new GLib.Error.literal (import_error_quark (), code, message);
}

public const string FIREFOX_PROFILES_DIR = ".mozilla/firefox";
public const string FIREFOX_PROFILES_FILE = "profiles.ini";

private static GLib.Sequence<Ephy.Bookmark> get_bookmarks_from_table (Gvdb.Table table) {
    var bookmarks = new GLib.Sequence<Ephy.Bookmark> ();

    /* Iterate over all keys (url's) in the table. */
    foreach (unowned string url in table.get_names ()) {
        /* Obtain the corresponding GVariant. */
        GLib.Variant? value = table.get_value (url);
        if (value == null)
            continue;

        int64 time_added = value.get_child_value (0).get_int64 ();
        string title = value.get_child_value (1).get_string ();
        string id = value.get_child_value (2).get_string ();
        int64 server_time_modified = value.get_child_value (3).get_int64 ();
        bool is_uploaded = value.get_child_value (4).get_boolean ();
        var stored_tags = value.get_child_value (5);

        /* Add all stored tags in a GSequence. */
        var tags = new GLib.Sequence<string> ();
        for (size_t i = 0; i < stored_tags.n_children (); i++)
            tags.insert_sorted (stored_tags.get_child_value (i).get_string (), Ephy.Bookmark.tags_compare);

        /* Create the new bookmark. */
        var bookmark = new Ephy.Bookmark (url, title, (owned) tags, id);
        bookmark.time_added = time_added;
        bookmark.set_server_time_modified (server_time_modified);
        bookmark.set_is_uploaded (is_uploaded);
        bookmarks.prepend (bookmark);
    }

    return bookmarks;
}

public bool bookmarks_import (Ephy.BookmarksManager manager, string filename) throws GLib.Error {
    /* Create a new table to hold data stored in file.
     *
     * FIXME: This uses mmap so it's doing sync I/O, which is not cool. It's
     * not straightforward to fix, but it would be nice to have an async
     * constructor in GVDB. Then we could make ephy_bookmarks_import() async.
     */
    var root_table = new Gvdb.Table (filename, true);

    /* Add tags to the bookmark manager's sequence. */
    Gvdb.Table? table = root_table.get_table ("tags");
    if (table == null)
        throw import_error (BOOKMARKS_IMPORT_ERROR_TAGS,
                            _("File is not a valid Oculus Web bookmarks file: missing tags table"));

    /* Iterate over all keys (url's) in the table. */
    foreach (unowned string tag in table.get_names ())
        manager.create_tag (tag);

    /* Get tags order table */
    table = root_table.get_table ("tags-order");
    if (table != null) {
        foreach (unowned string name in table.get_names ()) {
            GLib.Variant? variant = table.get_value (name);
            if (variant != null)
                manager.tags_order_add_tag_variant ((owned) variant);
        }
    }

    /* Get bookmarks table */
    table = root_table.get_table ("bookmarks");
    if (table == null)
        throw import_error (BOOKMARKS_IMPORT_ERROR_BOOKMARKS,
                            _("File is not a valid Oculus Web bookmarks file: missing bookmarks table"));

    manager.add_bookmarks (get_bookmarks_from_table (table));

    /* Get bookmarks order table */
    table = root_table.get_table ("bookmarks-order");
    if (table != null) {
        foreach (unowned string name in table.get_names ()) {
            GLib.Variant? variant = table.get_value (name);
            if (variant != null)
                manager.add_to_bookmarks_order (variant.get_child_value (0).get_string (),
                                                variant.get_child_value (1).get_string (),
                                                variant.get_child_value (2).get_int32 ());
        }
    }

    return true;
}

private static unowned Ephy.Bookmark? get_existing_bookmark (string url,
                                                             GLib.Sequence<string> tags,
                                                             Ephy.BookmarksManager manager) {
    unowned GLib.Sequence<Ephy.Bookmark> bookmarks = manager.get_bookmarks ();
    unowned Ephy.Bookmark? existing_bookmark = null;

    for (var iter = bookmarks.get_begin_iter (); !iter.is_end (); iter = iter.next ()) {
        unowned Ephy.Bookmark bookmark = iter.get ();

        if (bookmark.get_url () != url)
            continue;

        existing_bookmark = bookmark;

        /* If the bookmark already exists, add any tags the imported bookmark has
         * that the existing one doesn't. */
        for (var tags_iter = tags.get_begin_iter (); !tags_iter.is_end (); tags_iter = tags_iter.next ()) {
            unowned string tag = tags_iter.get ();

            if (bookmark.tags.lookup (tag, Ephy.Bookmark.tags_compare) == null)
                bookmark.add_tag (tag);
        }
    }

    return existing_bookmark;
}

private static void load_tags_for_bookmark (Ephy.SQLiteConnection connection,
                                            Ephy.Bookmark bookmark,
                                            int bookmark_id) {
    unowned Ephy.BookmarksManager manager = Ephy.Shell.get_default ().get_bookmarks_manager ();
    Ephy.SQLiteStatement? statement = null;
    const string STATEMENT = "SELECT tag.title " +
                             "FROM moz_bookmarks b, moz_bookmarks tag " +
                             "WHERE b.fk=(SELECT fk FROM moz_bookmarks WHERE id=?) " +
                             "AND b.title IS NULL " +
                             "AND tag.id=b.parent " +
                             "ORDER BY tag.title ";

    try {
        statement = connection.create_statement (STATEMENT, Ephy.SQLiteStatementLifetime.SHORT_LIVED);
    } catch (GLib.Error e) {
        C.warning ("[Bookmark %d] Could not build tags query statement: %s", bookmark_id, e.message);
        return;
    }

    try {
        statement.bind_int (0, bookmark_id);
    } catch (GLib.Error e) {
        C.warning ("[Bookmark %d] Could not bind tag id in statement: %s", bookmark_id, e.message);
        return;
    }

    try {
        while (statement.step ()) {
            unowned string tag = statement.get_column_as_string (0);

            if (!manager.tag_exists (tag))
                manager.create_tag (tag);

            bookmark.add_tag (tag);
        }
    } catch (GLib.Error e) {
        C.warning ("[Bookmark %d] Could not execute tags query statement: %s", bookmark_id, e.message);
    }
}

private static bool read_firefox_bookmarks (Ephy.SQLiteConnection connection,
                                            Ephy.BookmarksManager manager,
                                            GLib.Error** error) {
    const string STATEMENT = "SELECT b.id, p.url, b.title, b.dateAdded, b.guid, g.title " +
                             "FROM moz_bookmarks b " +
                             "JOIN moz_places p ON b.fk=p.id " +
                             "JOIN moz_bookmarks g ON b.parent=g.id " +
                             "WHERE b.type=1 AND p.url NOT LIKE 'about%' " +
                             "               AND p.url NOT LIKE 'place%' " +
                             "               AND b.title IS NOT NULL " +
                             "ORDER BY p.url ";
    Ephy.SQLiteStatement? statement = null;

    try {
        statement = connection.create_statement (STATEMENT, Ephy.SQLiteStatementLifetime.SHORT_LIVED);
    } catch (GLib.Error e) {
        C.warning ("Could not build bookmarks query statement: %s", e.message);
        BookmarksC.set_error_literal (error, import_error_quark (), BOOKMARKS_IMPORT_ERROR_BOOKMARKS,
                                      _("Firefox bookmarks could not be retrieved!"));
        return false;
    }

    var bookmarks = new GLib.Sequence<Ephy.Bookmark> ();
    try {
        while (statement.step ()) {
            int bookmark_id = statement.get_column_as_int (0);
            unowned string url = statement.get_column_as_string (1);
            unowned string? title = statement.get_column_as_string (2);
            int64 time_added = statement.get_column_as_int64 (3);
            unowned string guid = statement.get_column_as_string (4);
            unowned string? parent_title = statement.get_column_as_string (5);

            /* The bookmark outlives the row the strings point into */
            var tags = new GLib.Sequence<string> ();
            var bookmark = new Ephy.Bookmark (url, title, (owned) tags, guid);
            bookmark.time_added = time_added;
            /* The folder's name in Firefox */
            if (parent_title == "Mobile Bookmarks")
                bookmark.add_tag (_("Mobile"));
            load_tags_for_bookmark (connection, bookmark, bookmark_id);

            unowned Ephy.Bookmark? existing = get_existing_bookmark (bookmark.get_url (), bookmark.tags, manager);
            bookmarks.prepend (existing != null ? existing : bookmark);
        }
    } catch (GLib.Error e) {
        C.warning ("Could not execute bookmarks query statement: %s", e.message);
        BookmarksC.set_error_literal (error, import_error_quark (), BOOKMARKS_IMPORT_ERROR_BOOKMARKS,
                                      _("Firefox bookmarks could not be retrieved!"));
        return false;
    }

    manager.add_bookmarks (bookmarks);
    return true;
}

/* Not `throws`: the caller takes the error through a pointer */
public bool bookmarks_import_from_firefox (Ephy.BookmarksManager manager,
                                           string profile,
                                           GLib.Error** error = null) {
    bool ret = true;
    string filename = GLib.Path.build_filename (GLib.Environment.get_home_dir (),
                                                FIREFOX_PROFILES_DIR,
                                                profile,
                                                "places.sqlite");

    var connection = new Ephy.SQLiteConnection (Ephy.SQLiteConnectionMode.MEMORY, filename);
    GLib.Error* open_error = null;
    connection.open (&open_error);
    if (open_error != null) {
        C.warning ("Could not open database at %s: %s", filename, open_error->message);
        BookmarksC.error_free (open_error);
        BookmarksC.set_error_literal (error, import_error_quark (), BOOKMARKS_IMPORT_ERROR_BOOKMARKS,
                                      _("Firefox bookmarks database could not be opened. Close Firefox and try again."));
        ret = false;
    } else {
        ret = read_firefox_bookmarks (connection, manager, error);
    }

    connection.close ();

    return ret;
}

private class BookmarkData {
    public GLib.GenericArray<string?> tags = new GLib.GenericArray<string?> ();
    public GLib.StringBuilder? title;
    public string? add_date;
}

private class HtmlParser {
    public GLib.Queue<string> tags_stack = new GLib.Queue<string> ();
    public GLib.HashTable<string, BookmarkData> urls_table = new GLib.HashTable<string, BookmarkData> (GLib.str_hash, GLib.str_equal);
    public GLib.GenericArray<string> tags = new GLib.GenericArray<string> ();
    public GLib.GenericArray<string> urls = new GLib.GenericArray<string> ();
    private unowned BookmarkData? current_bookmark;
    private bool read_title;
    private GLib.StringBuilder? folder_name;

    public void start_element (GLib.MarkupParseContext context,
                               string element_name,
                               [CCode (array_length = false, array_null_terminated = true, type = "const gchar**")] string[] attribute_names,
                               [CCode (array_length = false, array_null_terminated = true, type = "const gchar**")] string[] attribute_values) throws GLib.MarkupError {
        if (element_name == "H3") {
            folder_name = new GLib.StringBuilder ();
        } else if (element_name == "A") {
            unowned string? href = null;
            unowned string? add_date = null;
            unowned string? tag_list = null;
            unowned string? tag = tags_stack.peek_head ();

            for (int i = 0; attribute_names[i] != null; i++) {
                if (attribute_names[i] == "HREF")
                    href = attribute_values[i];
                else if (attribute_names[i] == "ADD_DATE")
                    add_date = attribute_values[i];
                else if (attribute_names[i] == "TAGS")
                    tag_list = attribute_values[i];
            }

            if (href == null)
                return;

            read_title = true;

            unowned BookmarkData? existing = urls_table.lookup (href);
            if (existing != null) {
                /* Duplicate URL: merge the tags, keep the first title and date. */
                existing.tags.add (tag);
                add_tag_list (tag_list, existing);
                current_bookmark = null;
            } else {
                var bookmark = new BookmarkData ();
                bookmark.tags.add (tag);
                add_tag_list (tag_list, bookmark);
                bookmark.add_date = add_date;
                current_bookmark = bookmark;
                urls_table.insert (href, (owned) bookmark);
                urls.add (href);
            }
        }
    }

    /* A comma separated TAGS attribute, in which a backslash escapes a comma or itself */
    private void add_tag_list (string? list, BookmarkData bookmark) {
        if (list == null)
            return;

        var tag = new GLib.StringBuilder ();
        bool escaped = false;
        unichar c;

        for (int i = 0; list.get_next_char (ref i, out c);) {
            if (escaped) {
                if (c != ',' && c != '\\')
                    tag.append_c ('\\');
                tag.append_unichar (c);
                escaped = false;
            } else if (c == '\\') {
                escaped = true;
            } else if (c == ',') {
                add_listed_tag (tag.str, bookmark);
                tag.truncate ();
            } else {
                tag.append_unichar (c);
            }
        }

        if (escaped)
            tag.append_c ('\\');
        add_listed_tag (tag.str, bookmark);
    }

    private void add_listed_tag (string text, BookmarkData bookmark) {
        string tag = text.strip ();

        if (tag == "")
            return;

        tags.add (tag);
        bookmark.tags.add (tag);
    }

    public void end_element (GLib.MarkupParseContext context, string element_name) throws GLib.MarkupError {
        if (element_name == "H3") {
            /* Pushed even when empty, to pair with the folder's </DL> */
            if (folder_name != null) {
                tags_stack.push_head (folder_name.str);
                if (folder_name.len > 0)
                    tags.add (folder_name.str);
                folder_name = null;
            }
        } else if (element_name == "A") {
            read_title = false;
            current_bookmark = null;
        } else if (element_name == "DL") {
            tags_stack.pop_head ();
        }
    }

    public void text (GLib.MarkupParseContext context, string text, size_t text_len) throws GLib.MarkupError {
        if (folder_name != null)
            folder_name.append_len (text, (ssize_t) text_len);

        /* The text of a bookmark may arrive in multiple chunks (e.g. around
         * entities), so append to the title instead of overwriting it.
         */
        if (read_title && current_bookmark != null) {
            if (current_bookmark.title == null)
                current_bookmark.title = new GLib.StringBuilder ();
            current_bookmark.title.append_len (text, (ssize_t) text_len);
        }
    }
}

private static string replace_str (string src, string find, string replace) {
    return string.joinv (replace, src.split (find));
}

/* Browsers leave some ampersands bare, mostly in URLs, which GMarkup rejects. Entities are left for it to decode. */
private static string escape_bare_ampersands (string html) throws GLib.Error {
    var regex = new GLib.Regex ("&(?!(?:amp|lt|gt|quot|apos|#[0-9]+|#x[0-9a-fA-F]+);)");

    return regex.replace_literal (html, -1, 0, "&amp;");
}

public bool bookmarks_import_from_html (Ephy.BookmarksManager manager, string filename) throws GLib.Error {
    GLib.MappedFile mapped;

    try {
        mapped = new GLib.MappedFile (filename, false);
    } catch (GLib.Error e) {
        throw import_error (BOOKMARKS_IMPORT_ERROR_BOOKMARKS,
                            _("HTML bookmarks database could not be opened: %s").printf (e.message));
    }

    char* contents = mapped.get_contents ();
    if (contents == null)
        throw import_error (BOOKMARKS_IMPORT_ERROR_BOOKMARKS,
                            _("HTML bookmarks database could not be read."));

    /* The mapping is not NUL terminated */
    string buf = BookmarksC.strndup (contents, mapped.get_length ());

    buf = replace_str (buf, "<DT>", "");
    buf = replace_str (buf, "<p>", "");
    if (!buf.validate ())
        throw import_error (BOOKMARKS_IMPORT_ERROR_BOOKMARKS,
                            _("HTML bookmarks database could not be read."));
    buf = escape_bare_ampersands (buf);
    buf = replace_str (buf, "<HR>", "<HR/>");

    var data = new HtmlParser ();
    GLib.MarkupParser parser = { data.start_element, data.end_element, data.text, null, null };
    var context = new GLib.MarkupParseContext (parser, 0, data, null);
    try {
        context.parse (buf, buf.length);
    } catch (GLib.Error e) {
        throw import_error (BOOKMARKS_IMPORT_ERROR_BOOKMARKS,
                            _("HTML bookmarks database could not be parsed: %s").printf (e.message));
    }

    for (uint i = 0; i < data.tags.length; i++)
        manager.create_tag (data.tags[i]);

    var bookmarks = new GLib.Sequence<Ephy.Bookmark> ();
    for (uint i = 0; i < data.urls.length; i++) {
        string guid = Ephy.Bookmark.generate_random_id ();
        unowned string url = data.urls[i];
        unowned BookmarkData bookmark_data = data.urls_table.lookup (url);
        unowned string title = bookmark_data.title != null ? bookmark_data.title.str : url;
        int64 time_added = bookmark_data.add_date != null ? int64.parse (bookmark_data.add_date, 10) : 0;

        var tags = new GLib.Sequence<string> ();
        for (uint j = 0; j < bookmark_data.tags.length; j++) {
            unowned string? tag = bookmark_data.tags[j];
            if (tag != null && tag != "" && tags.lookup (tag, Ephy.Bookmark.tags_compare) == null)
                tags.insert_sorted (tag, Ephy.Bookmark.tags_compare);
        }

        if (get_existing_bookmark (url, tags, manager) == null) {
            var bookmark = new Ephy.Bookmark (url, title, (owned) tags, guid);
            bookmark.time_added = time_added;
            bookmark.set_server_time_modified (time_added);

            bookmarks.prepend (bookmark);
        }
    }
    manager.add_bookmarks (bookmarks);

    return true;
}

private static void chrome_add_child (Json.Node element_node, GLib.Sequence<Ephy.Bookmark> bookmarks) {
    unowned Json.Object? object = element_node.get_object ();

    if (object == null)
        return;

    unowned string? title = object.get_string_member ("name");
    unowned string? type = object.get_string_member ("type");
    unowned string? time = object.has_member ("date_added") ? object.get_string_member ("date_added") : null;

    if (type == "url") {
        unowned string? url = object.get_string_member ("url");

        if (title != null && url != null && !url.has_prefix ("chrome://")) {
            string guid = Ephy.Bookmark.generate_random_id ();
            var tags = new GLib.Sequence<string> ();
            int64 time_added = time != null ? int64.parse (time, 0) : 0;

            var bookmark = new Ephy.Bookmark (url, title, (owned) tags, guid);
            bookmark.time_added = time_added;
            bookmark.set_server_time_modified (time_added);

            bookmarks.prepend (bookmark);
        }
    } else if (type == "folder") {
        chrome_import_folder (object, bookmarks);
    }
}

private static void chrome_import_folder (Json.Object? object, GLib.Sequence<Ephy.Bookmark> bookmarks) {
    if (object == null)
        return;

    if (object.get_string_member ("type") != "folder")
        return;

    unowned Json.Array? children = object.get_array_member ("children");
    if (children != null) {
        for (uint i = 0; i < children.get_length (); i++)
            chrome_add_child (children.get_element (i), bookmarks);
    }
}

public bool bookmarks_import_from_chrome (Ephy.BookmarksManager manager, string filename) throws GLib.Error {
    var parser = new Json.Parser ();

    parser.load_from_file (filename);

    unowned Json.Node? root = parser.get_root ();
    unowned Json.Object? object = root != null ? root.get_object () : null;
    unowned Json.Object? roots_object = object != null ? object.get_object_member ("roots") : null;
    if (roots_object == null)
        throw import_error (BOOKMARKS_IMPORT_ERROR_BOOKMARKS, _("Bookmarks file could not be parsed:"));

    var bookmarks = new GLib.Sequence<Ephy.Bookmark> ();

    roots_object.foreach_member ((roots, member_name, member_node) => {
        chrome_import_folder (member_node.get_object (), bookmarks);
    });

    var iter = bookmarks.get_begin_iter ();
    while (!iter.is_end ()) {
        var next = iter.next ();
        unowned Ephy.Bookmark bookmark = iter.get ();
        unowned Ephy.Bookmark? existing_bookmark = get_existing_bookmark (bookmark.get_url (), bookmark.tags, manager);

        if (existing_bookmark != null) {
            iter.insert_before (existing_bookmark);
            iter.remove ();
        }
        iter = next;
    }

    manager.add_bookmarks (bookmarks);

    return true;
}

}
