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

[CCode (cname = "EphyBookmark")]
public sealed class Ephy.Bookmark : GLib.Object {
    private string? _url;
    private string? _title;
    private GLib.Sequence<string> _tags = new GLib.Sequence<string> ();
    private int64 _time_added;

    private Gdk.Texture? _icon;
    private bool icon_loading_started;
    private GLib.Cancellable? icon_cancellable;

    /* Kept from Firefox Sync, so that bookmarks files keep their format */
    private string? _id;
    private int64 server_time_modified;

    public signal void tag_added (string tag);
    public signal void tag_removed (string tag);

    public int64 time_added {
        get { return _time_added; }
        set construct { _time_added = value >= 0 ? value : GLib.get_real_time (); }
    }

    public GLib.Icon? icon {
        get { return _icon; }
    }

    public string id {
        get { return _id; }
        set construct {
            return_if_fail (value != null);
            _id = value;
        }
    }

    public string? title {
        get { return _title; }
        set construct { _title = value; }
    }

    public string? bmkUri {
        get { return _url; }
        set construct { set_url (value); }
    }

    /* The setter takes ownership of the sequence */
    public GLib.Sequence<string> tags {
        get { return _tags; }
        set construct {
            if (value != null) {
                void* taken = (void*) value;
                _tags = (GLib.Sequence<string>) (owned) taken;
            } else
                _tags = new GLib.Sequence<string> ();
        }
    }

    /* Takes ownership of @tags, a GSequence of strings */
    public Bookmark (string? url, string? title, owned GLib.Sequence<string> tags, string id) {
        GLib.Object (time_added: GLib.get_real_time (),
                     title: title,
                     bmkUri: url,
                     id: id);
        _tags = (owned) tags;
    }

    public override void dispose () {
        if (icon_cancellable != null) {
            icon_cancellable.cancel ();
            icon_cancellable = null;
        }

        _icon = null;

        base.dispose ();
    }

    private async void load_icon (WebKit.FaviconDatabase database) {
        Gdk.Texture texture;

        try {
            texture = yield database.get_favicon (_url, icon_cancellable);
        } catch (GLib.Error e) {
            icon_cancellable = null;
            icon_loading_started = false;
            if (!(e is GLib.IOError.CANCELLED) &&
                !(e is WebKit.FaviconDatabaseError.FAVICON_NOT_FOUND) &&
                !(e is WebKit.FaviconDatabaseError.FAVICON_UNKNOWN))
                C.warning ("Failed to load favicon for %s: %s", _url, e.message);
            return;
        }

        icon_cancellable = null;

        if (_icon != texture) {
            _icon = texture;
            notify_property ("icon");
        }
    }

    public void start_loading_icon () {
        unowned Ephy.EmbedShell shell = Ephy.EmbedShell.get_default ();

        /* TODO: The search provider should ideally return favicons to GNOME Shell.
         * Until then, no need to start lookups here. Ideally the search provider
         * should look up only favicons that are actually needed for search results.
         */
        if (_url != null && _icon == null && !icon_loading_started &&
            shell.mode != Ephy.EmbedShellMode.SEARCH_PROVIDER) {
            unowned WebKit.FaviconDatabase database = shell.get_favicon_database ();

            icon_loading_started = true;
            assert (icon_cancellable == null);
            icon_cancellable = new GLib.Cancellable ();

            load_icon.begin (database);
        }
    }

    public void set_url (string? url) {
        if (_url == url)
            return;

        _url = url;

        if (icon_cancellable != null) {
            icon_cancellable.cancel ();
            icon_cancellable = null;
        }
        icon_loading_started = false;
        if (_icon != null) {
            _icon = null;
            notify_property ("icon");
        }

        start_loading_icon ();
    }

    public unowned string? get_url () {
        return _url;
    }

    public void set_is_uploaded (bool uploaded) {
        /* FIXME: This is no longer used for Firefox Sync, but bookmarks import/export
         * expects it. We need to delete it and write a migrator for bookmarks. */
    }

    public bool is_uploaded () {
        /* FIXME: This is no longer used for Firefox Sync, but bookmarks import/export
         * expects it. We need to delete it and write a migrator for bookmarks. */
        return false;
    }

    public void add_tag (string tag) {
        var tag_iter = _tags.search (tag, tags_compare);
        var prev_tag_iter = tag_iter.prev ();

        if (prev_tag_iter.is_end () || prev_tag_iter.get () != tag)
            tag_iter.insert_before (tag);

        tag_added (tag);
    }

    public void remove_tag (string tag) {
        var tag_iter = _tags.lookup (tag, tags_compare);

        if (tag_iter != null)
            tag_iter.remove ();

        tag_removed (tag);
    }

    public bool has_tag (string tag) {
        return _tags.lookup (tag, tags_compare) != null;
    }

    public static int bookmarks_compare_func (Ephy.Bookmark bookmark1, Ephy.Bookmark bookmark2) {
        unowned string favorites = _("Favorites");

        if (bookmark1.has_tag (favorites) && !bookmark2.has_tag (favorites))
            return -1;
        if (!bookmark1.has_tag (favorites) && bookmark2.has_tag (favorites))
            return 1;

        string title1 = bookmark1.title.casefold ();
        string title2 = bookmark2.title.casefold ();
        int result = GLib.strcmp (title1, title2);
        if (result != 0)
            return result;

        result = GLib.strcmp (bookmark1.get_url (), bookmark2.get_url ());
        if (result != 0)
            return result;

        return (int) (bookmark2.time_added - bookmark1.time_added);
    }

    public static int tags_compare (string tag1, string tag2) {
        int result = GLib.strcmp (tag1, tag2);
        int result_casefolded = GLib.strcmp (tag1.casefold (), tag2.casefold ());

        if (result == 0)
            return 0;

        unowned string favorites = _("Favorites");
        if (tag1 == favorites)
            return -1;
        if (tag2 == favorites)
            return 1;

        if (result_casefolded == 0)
            return result;

        return result_casefolded;
    }

    public static string generate_random_id () {
        unowned Ephy.BookmarksManager manager = Ephy.Shell.get_default ().get_bookmarks_manager ();

        while (true) {
            string id = Ephy.secret_utils_get_random_id ();

            /* Check if the generated id isn't used already. */
            if (manager.get_bookmark_by_id (id) == null)
                return id;
        }
    }

    public int64 get_server_time_modified () {
        return server_time_modified;
    }

    public void set_server_time_modified (int64 server_time_modified) {
        this.server_time_modified = server_time_modified;
    }
}
