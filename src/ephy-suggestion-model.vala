/*
 * Copyright © 2017 Christian Hergert <chergert@redhat.com>
 *
 * GPL-3.0-or-later.
 */

namespace Ephy {
    /* The rows of the location entry's popover, and of the search provider */
    public sealed class SuggestionModel : GLib.Object, GLib.ListModel {
        private const int MAX_SEARCH_ENGINES_SUGGESTIONS = 5;
        private const int MAX_URL_ENTRIES = 25;

        private const char QUERY_SCOPE_ALL = ' ';
        private const char QUERY_SCOPE_TABS = '%';
        private const char QUERY_SCOPE_SUGGESTIONS = '?';
        private const char QUERY_SCOPE_BOOKMARKS = '*';
        private const char QUERY_SCOPE_HISTORY = '^';
        private const int MAX_QUERY_SCOPES = 4;

        private class QueryData {
            public string query;
            public char scope;
            public bool include_search_engines;
            public GLib.Sequence<Ephy.Suggestion> tabs = new GLib.Sequence<Ephy.Suggestion> ();
            public GLib.Sequence<Ephy.Suggestion> bookmarks = new GLib.Sequence<Ephy.Suggestion> ();
            public GLib.Sequence<Ephy.Suggestion> history = new GLib.Sequence<Ephy.Suggestion> ();
            public GLib.Sequence<Ephy.Suggestion> search_engine_suggestions = new GLib.Sequence<Ephy.Suggestion> ();
            public int active_sources;
            public GLib.Task task;

            public QueryData (string query, bool include_search_engines) {
                this.include_search_engines = include_search_engines;

                /* Split the search string. */
                if (query.length > 1 && query[1] == ' ' &&
                    (query[0] == QUERY_SCOPE_TABS ||
                     query[0] == QUERY_SCOPE_BOOKMARKS ||
                     query[0] == QUERY_SCOPE_HISTORY ||
                     query[0] == QUERY_SCOPE_SUGGESTIONS)) {
                    this.query = query.substring (2);
                    scope = query[0];
                    active_sources = 1;
                } else {
                    this.query = query;
                    scope = QUERY_SCOPE_ALL;
                    active_sources = MAX_QUERY_SCOPES;
                }
            }
        }

        private GLib.Sequence<string>? urls;
        private GLib.Sequence<Ephy.Suggestion> items = new GLib.Sequence<Ephy.Suggestion> ();
        private GLib.Cancellable? icon_cancellable;
        private uint num_custom_entries;

        public Ephy.BookmarksManager bookmarks_manager { get; construct set; }
        public Ephy.HistoryService history_service { get; construct set; }

        public SuggestionModel (Ephy.HistoryService history_service, Ephy.BookmarksManager bookmarks_manager) {
            GLib.Object (history_service: history_service, bookmarks_manager: bookmarks_manager);
        }

        ~SuggestionModel () {
            if (icon_cancellable != null)
                icon_cancellable.cancel ();
        }

        public GLib.Type get_item_type () {
            return typeof (Ephy.Suggestion);
        }

        public uint get_n_items () {
            return items.get_length ();
        }

        public GLib.Object? get_item (uint position) {
            var iter = items.get_iter_at_pos ((int) position);
            if (iter.is_end ())
                return null;

            return iter.get ();
        }

        private bool should_add_bookmark_to_model (string search_string, string title, string location,
                                                   GLib.Sequence<string> tags) {
            string search_casefold = search_string.casefold ();
            string title_casefold = title.casefold ();
            string location_casefold = location.casefold ();
            var tag_string = new GLib.StringBuilder ();

            for (var iter = tags.get_begin_iter (); !iter.is_end (); iter = iter.next ()) {
                if (!iter.is_begin ())
                    tag_string.append_c (' ');
                tag_string.append (iter.get ());
            }

            string tag_string_casefold = tag_string.str.casefold ();

            foreach (unowned string term in search_casefold.split (" ", -1)) {
                if (!title_casefold.contains (term) &&
                    !location_casefold.contains (term) &&
                    !tag_string_casefold.contains (term))
                    return false;
            }

            return true;
        }

        private static void load_favicon (GLib.Cancellable? cancellable, Ephy.Suggestion suggestion, string url) {
            unowned WebKit.FaviconDatabase database = Ephy.EmbedShell.get_default ().get_favicon_database ();

            database.get_favicon.begin (url, cancellable, (object, result) => {
                try {
                    Gdk.Texture? texture = database.get_favicon.end (result);
                    if (texture == null)
                        return;

                    int w = texture.get_width ();
                    int h = texture.get_height ();
                    var favicon = new Cairo.ImageSurface (Cairo.Format.ARGB32, w, h);
                    unowned uint8[] pixels = (uint8[]) favicon.get_data ();
                    texture.download (pixels, favicon.get_stride ());
                    favicon.mark_dirty ();

                    favicon.set_device_scale ((double) w / 16, (double) h / 16);

                    suggestion.set_favicon (favicon);
                } catch (GLib.Error e) {
                }
            });
        }

        private bool append_suggestion (Ephy.Suggestion suggestion) {
            unowned string uri = suggestion.get_uri ();

            /* urls is in order of appending, not sorted, as it always was */
            var found = urls.lookup (uri, (a, b) => GLib.strcmp (a, b));
            if (found != null)
                return false;

            if (num_custom_entries < MAX_URL_ENTRIES) {
                items.append (suggestion);
                urls.append (uri);

                load_favicon (icon_cancellable, suggestion, uri);
                num_custom_entries++;

                return true;
            }

            return false;
        }

        private uint add_search_engines (string query) {
            unowned Ephy.SearchEngineManager manager = Ephy.EmbedShell.get_default ().get_search_engine_manager ();
            uint added;

            for (added = 0; added < manager.get_n_items (); added++) {
                var engine = (Ephy.SearchEngine) manager.get_item (added);
                unowned string engine_name = engine.name;
                string address = engine.build_search_address (query);
                string escaped_title = GLib.Markup.escape_text (engine_name);
                string? markup = Dzl.fuzzy_highlight (escaped_title, query, false);
                var suggestion = new Ephy.Suggestion (markup, engine_name, address, false);

                try {
                    var uri = GLib.Uri.parse (address, GLib.UriFlags.PARSE_RELAXED);
                    address = "%s://%s/".printf (uri.get_scheme (), uri.get_host () ?? "(null)");
                } catch (GLib.UriError e) {
                }

                load_favicon (icon_cancellable, suggestion, address);

                items.append (suggestion);
            }

            return added;
        }

        /* Appends the suggestions of one source, until one is a duplicate or the limit is reached */
        private uint append_all (GLib.Sequence<Ephy.Suggestion> source) {
            uint added = 0;

            for (var iter = source.get_begin_iter (); !iter.is_end (); iter = iter.next ()) {
                if (!append_suggestion (iter.get ()))
                    break;
                added++;
            }

            return added;
        }

        private void query_collection_done (QueryData data) {
            uint added = 0;

            if (--data.active_sources != 0)
                return;

            /* A query that a newer one has replaced may finish after it, and must not take its rows away */
            if (data.task.return_error_if_cancelled ())
                return;

            if (icon_cancellable != null)
                icon_cancellable.cancel ();
            icon_cancellable = new GLib.Cancellable ();

            uint removed = items.get_length ();

            urls = new GLib.Sequence<string> ();
            items = new GLib.Sequence<Ephy.Suggestion> ();
            num_custom_entries = 0;

            if (data.query.length > 0) {
                /* Search results have the following order:
                 * - Open Tabs
                 * - Search Suggestions
                 * - Bookmarks
                 * - History
                 * - Search Engines
                 */
                for (var iter = data.tabs.get_begin_iter (); !iter.is_end (); iter = iter.next ()) {
                    items.append (iter.get ());
                    added++;
                }

                added += append_all (data.search_engine_suggestions);
                added += append_all (data.bookmarks);
                added += append_all (data.history);

                if (data.scope == QUERY_SCOPE_ALL && data.include_search_engines)
                    added += add_search_engines (data.query);
            }

            items_changed (0, removed, added);

            data.task.return_boolean (true);
        }

        private void tabs_query (QueryData data) {
            var application = (Gtk.Application) Ephy.EmbedShell.get_default ();
            unowned GLib.List<Gtk.Window> windows = application.get_windows ();

            for (uint win_idx = 0; win_idx < windows.length (); win_idx++) {
                var window = (Ephy.Window) windows.nth_data (win_idx);

                unowned Ephy.TabView tab_view = window.get_tab_view ();
                int n_pages = tab_view.n_pages;
                int selected = tab_view.selected_index;

                for (int i = 0; i < n_pages; i++) {
                    if (win_idx == 0 && i == selected)
                        continue;

                    var embed = (Ephy.Embed) tab_view.get_nth_page (i);
                    unowned Ephy.WebView webview = embed.web_view;
                    unowned string display_address = webview.get_display_address ();
                    string address = "ephy-tab://%d@%d".printf (i, (int) win_idx);
                    string title = webview.title ?? "";

                    string query_casefold = data.query.casefold ();

                    if (title.casefold ().contains (query_casefold) ||
                        display_address.casefold ().contains (query_casefold)) {
                        string escaped_address = GLib.Markup.escape_text (display_address);

                        if (escaped_address.has_prefix (Defines.EPHY_ABOUT_SCHEME))
                            escaped_address = "about" + escaped_address.substring (Defines.EPHY_ABOUT_SCHEME.length);

                        string escaped_title = GLib.Markup.escape_text (title);
                        string? markup = Dzl.fuzzy_highlight (escaped_title, data.query, false);
                        var suggestion = new Ephy.Suggestion.with_custom_subtitle (markup, title, escaped_address,
                                                                                   address);
                        suggestion.set_secondary_icon ("go-jump-symbolic");

                        data.tabs.append (suggestion);
                    }
                }
            }

            query_collection_done (data);
        }

        private void bookmarks_query (QueryData data) {
            unowned GLib.Sequence<Ephy.Bookmark> bookmarks = bookmarks_manager.get_bookmarks ();

            for (var iter = bookmarks.get_begin_iter (); !iter.is_end (); iter = iter.next ()) {
                unowned Ephy.Bookmark bookmark = iter.get ();

                unowned string url = bookmark.get_url ();
                unowned string? title = bookmark.title;
                if (title == null || title.length == 0)
                    title = url;

                if (should_add_bookmark_to_model (data.query, title, url, bookmark.tags)) {
                    string pretty_url = url.has_prefix (Defines.EPHY_ABOUT_SCHEME) ?
                                        "about" + url.substring (Defines.EPHY_ABOUT_SCHEME.length) : url;

                    string escaped_title = GLib.Markup.escape_text (title);
                    string? markup = Dzl.fuzzy_highlight (escaped_title, data.query, false);
                    var suggestion = new Ephy.Suggestion (markup, title, pretty_url, false);
                    suggestion.set_secondary_icon ("ephy-starred-symbolic");

                    data.bookmarks.append (suggestion);
                }
            }

            query_collection_done (data);
        }

        private void history_query_completed (QueryData data, GLib.AsyncResult result) {
            try {
                GLib.List<Ephy.HistoryURL> found = history_service.find_urls_finish (result);

                if (data.query.length > 0) {
                    foreach (unowned Ephy.HistoryURL url in found) {
                        unowned string? title = url.title;

                        if (title == null || title.length == 0)
                            title = url.url;

                        string escaped_title = GLib.Markup.escape_text (title);
                        string? markup = Dzl.fuzzy_highlight (escaped_title, data.query, false);

                        data.history.append (new Ephy.Suggestion (markup, title, url.url, false));
                    }
                }
            } catch (GLib.Error e) {
                if (!(e is GLib.IOError.CANCELLED))
                    GLib.warning ("Failed to query history suggestions: %s", e.message);
            }

            query_collection_done (data);
        }

        private async void search_engine_suggestions_load (QueryData data, string url, Ephy.SearchEngine engine,
                                                           GLib.Cancellable? cancellable) {
            try {
                GLib.Sequence<Ephy.Suggestion> suggestions =
                    yield Ephy.SearchEngine.load_suggestions_async (url, engine, cancellable);

                assert (data.search_engine_suggestions.get_length () == 0);
                /* Nicer than looping manually. */
                data.search_engine_suggestions.get_end_iter ().move_range (
                    suggestions.get_begin_iter (), suggestions.get_iter_at_pos (MAX_SEARCH_ENGINES_SUGGESTIONS));
            } catch (GLib.Error e) {
                if (!(e is GLib.IOError.CANCELLED))
                    GLib.warning (_("Could not load search engines suggestions: %s"), e.message);
            }

            query_collection_done (data);
        }

        private void search_engine_suggestions_query (QueryData data, string query, GLib.Cancellable? cancellable) {
            unowned Ephy.SearchEngineManager manager = Ephy.EmbedShell.get_default ().get_search_engine_manager ();
            unowned Ephy.SearchEngine? engine = null;
            string? built_suggestions_url = manager.parse_bang_suggestions (query, out engine);

            /* If it was not a bang search, then use the default search engine. */
            if (built_suggestions_url == null) {
                engine = manager.default_engine;
                if (engine.suggestions_url == null) {
                    query_collection_done (data);
                    return;
                }

                built_suggestions_url = engine.build_suggestions_address (query);
            } else if (engine.suggestions_url == null) {
                /* Finding a matching engine from the bang doesn't mean the engine has
                 * suggestions support, so make sure we stop here if it doesn't.
                 */
                query_collection_done (data);
                return;
            }

            search_engine_suggestions_load.begin (data, built_suggestions_url, engine, cancellable);
        }

        [CCode (cname = "ephy_suggestion_model_query_async")]
        public void query_async (string query, bool include_search_engines, bool include_search_engines_suggestions,
                                 GLib.Cancellable? cancellable,
                                 [CCode (scope = "async")] owned GLib.AsyncReadyCallback? callback) {
            var data = new QueryData (query, include_search_engines);
            data.task = C.task_new (this, cancellable, (owned) callback);

            if (data.scope == QUERY_SCOPE_ALL || data.scope == QUERY_SCOPE_SUGGESTIONS) {
                bool is_possible_url = !query.contains (" ") && query.contains (".");

                if (include_search_engines_suggestions && !is_possible_url && query.length > 1 &&
                    Ephy.settings_get (Prefs.EPHY_PREFS_SCHEMA).get_boolean (Prefs.EPHY_PREFS_USE_SEARCH_SUGGESTIONS))
                    search_engine_suggestions_query (data, query, cancellable);
                else
                    query_collection_done (data);
            }

            if (data.scope == QUERY_SCOPE_ALL || data.scope == QUERY_SCOPE_HISTORY) {
                var qlist = new GLib.List<string> ();

                foreach (unowned string word in data.query.split (" ", -1))
                    qlist.append (word);

                history_service.find_urls (0, 0,
                                           MAX_URL_ENTRIES, 0,
                                           (owned) qlist,
                                           Ephy.HistorySortType.MOST_VISITED,
                                           cancellable,
                                           (object, result) => {
                    history_query_completed (data, result);
                });
            }

            if (data.scope == QUERY_SCOPE_ALL || data.scope == QUERY_SCOPE_TABS)
                tabs_query (data);

            if (data.scope == QUERY_SCOPE_ALL || data.scope == QUERY_SCOPE_BOOKMARKS)
                bookmarks_query (data);
        }

        public bool query_finish (GLib.AsyncResult result) throws GLib.Error {
            return ((GLib.Task) result).propagate_boolean ();
        }

        public unowned Ephy.Suggestion? get_suggestion_with_uri (string uri) {
            string uri_casefold = uri.casefold ();

            for (var iter = items.get_begin_iter (); !iter.is_end (); iter = iter.next ()) {
                unowned Ephy.Suggestion suggestion = iter.get ();

                if (suggestion.get_uri ().casefold () == uri_casefold)
                    return suggestion;
            }

            return null;
        }
    }
}
