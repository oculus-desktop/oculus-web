/*
 *  Copyright © 2017 Cedric Le Moigne <cedlemo@gmx.com>
 *  Copyright 2021 vanadiae <vanadiae35@gmail.com>
 *
 *  This file is part of Epiphany. GPL-3.0-or-later.
 */

namespace Ephy {

    /* The search engines, sorted by name */
    public class SearchEngineManager : GLib.Object, GLib.ListModel {
        private GLib.GenericArray<SearchEngine> engines = new GLib.GenericArray<SearchEngine> ();

        private unowned SearchEngine? _default_engine;
        private unowned SearchEngine? _incognito_engine;

        /* Only to speed things up: maps each bang to its engine. It follows each engine's notify::bang. */
        private GLib.HashTable<string, unowned SearchEngine> bangs =
            new GLib.HashTable<string, unowned SearchEngine> (str_hash, str_equal);

        /* The engine must already be added. Call save_to_settings() when appropriate: saving on every change would
         * be expensive while the user is typing.
         */
        public SearchEngine default_engine {
            get {
                assert (_default_engine != null);
                return _default_engine;
            }
            set {
                assert (value != null && engines.find (value));
                _default_engine = value;
                notify_property ("default-engine");
            }
        }

        public SearchEngine incognito_engine {
            get {
                assert (_incognito_engine != null);
                return _incognito_engine;
            }
            set {
                assert (value != null && engines.find (value));
                _incognito_engine = value;
                notify_property ("incognito-engine");
            }
        }

        public SearchEngineManager () {
            Object ();
        }

        construct {
            load_from_settings ();
        }

        private void on_bang_changed (GLib.Object object, GLib.ParamSpec pspec) {
            unowned SearchEngine engine = (SearchEngine) object;

            /* We can't know what bang the engine had before, so look for the engine itself. */
            bangs.foreach_remove ((bang, other) => other == engine);

            if (engine.bang != "")
                bangs.replace (engine.bang, engine);
        }

        private static string lookup_string (GLib.VariantDict dict, string key, string fallback) {
            GLib.Variant? value = dict.lookup_value (key, GLib.VariantType.STRING);
            return value != null ? value.get_string () : fallback;
        }

        private void load_from_settings () {
            unowned GLib.Settings settings = settings_get (Prefs.EPHY_PREFS_SCHEMA);
            string default_name = settings.get_string (Prefs.EPHY_PREFS_DEFAULT_SEARCH_ENGINE);
            string incognito_name = settings.get_string (Prefs.EPHY_PREFS_INCOGNITO_SEARCH_ENGINE);
            GLib.Variant list = settings.get_value (Prefs.EPHY_PREFS_SEARCH_ENGINES);

            for (size_t i = 0; i < list.n_children (); i++) {
                var dict = new GLib.VariantDict (list.get_child_value (i));
                var engine = new SearchEngine ();

                engine.name = lookup_string (dict, "name", "");
                engine.url = lookup_string (dict, "url", "");
                string bang = lookup_string (dict, "bang", "");
                engine.bang = bang;

                GLib.Variant? value = dict.lookup_value ("suggestions_url", GLib.VariantType.STRING);
                if (value != null)
                    engine.suggestions_url = value.get_string ();
                value = dict.lookup_value ("opensearch_url", GLib.VariantType.STRING);
                if (value != null)
                    engine.opensearch_url = value.get_string ();

                /* Bangs are assumed to be unique, so this shouldn't happen unless GSettings are wrongly modified or
                 * we messed up input validation in the UI.
                 */
                if (bangs.contains (bang)) {
                    C.warning ("Found bang %s assigned to several search engines in GSettings." +
                               "The bang for %s is hence reset to avoid collision.",
                               bang, engine.name);
                    engine.bang = "";
                }

                add_engine (engine);
                if (engine.name == default_name)
                    default_engine = engine;
                if (engine.name == incognito_name)
                    incognito_engine = engine;
            }

            /* Neither of these should happen, unless someone messed up GSettings or the UI validation has a bug. */
            if (engines.length == 0) {
                C.warning ("Having no search engine is forbidden. Resetting to default ones instead.");
                settings.reset (Prefs.EPHY_PREFS_SEARCH_ENGINES);
                settings.reset (Prefs.EPHY_PREFS_DEFAULT_SEARCH_ENGINE);
                settings.reset (Prefs.EPHY_PREFS_INCOGNITO_SEARCH_ENGINE);
                load_from_settings ();
                return;
            }

            if (_default_engine == null) {
                C.warning ("Could not find default search engine set in the gsettings within all available search engines! Setting the first one as fallback.");
                default_engine = engines[0];
            }

            if (_incognito_engine == null) {
                C.warning ("Could not find incognito search engine set in the gsettings within all available search engines! Setting the first one as fallback.");
                incognito_engine = engines[0];
            }
        }

        public GLib.Type get_item_type () {
            return typeof (SearchEngine);
        }

        public uint get_n_items () {
            return engines.length;
        }

        public GLib.Object? get_item (uint position) {
            if (position >= engines.length)
                return null;

            return engines[(int) position];
        }

        public void add_engine (SearchEngine engine) {
            /* Callers check has_bang() first */
            if (engine.bang != "") {
                assert (!bangs.contains (engine.bang));
                bangs.insert (engine.bang, engine);
            }
            engine.notify["bang"].connect (on_bang_changed);

            engines.add (engine);
            engines.sort_values ((a, b) => GLib.strcmp (a.name, b.name));

            /* The engine likely moved, so report items-changed at its sorted position. */
            uint position;
            bool found = engines.find (engine, out position);
            assert (found);
            items_changed (position, 0, 1);
        }

        public void delete_engine (SearchEngine engine) {
            /* Too much relies on there being a search engine; validation should prevent this. */
            assert (engines.length > 1);

            uint position;
            bool found = engines.find (engine, out position);
            assert (found);

            if (engine.bang != "")
                bangs.remove (engine.bang);

            SearchEngine removed = engine;
            engines.remove_index (position);

            /* The first engine of the sorted list takes over */
            if (removed == _default_engine)
                default_engine = engines[0];
            if (removed == _incognito_engine)
                incognito_engine = engines[0];

            items_changed (position, 1, 0);
        }

        public unowned SearchEngine? find_engine_by_name (string? engine_name) {
            for (int i = 0; i < engines.length; i++) {
                if (engines[i].name == engine_name)
                    return engines[i];
            }

            return null;
        }

        public bool has_bang (string bang) {
            return bangs.contains (bang);
        }

        /* Looks for a bang in the last and then the first word of search, so that a bang typed at the end wins over
         * one at the start. Returns the query without the bangs, or null if this isn't a bang search. Positions are
         * byte offsets.
         */
        private string? parse_bang_query (string search, out unowned SearchEngine? engine) {
            engine = null;
            if (search == "")
                return null;

            int last = search.length - 1;
            while (last != 0 && search[last] == ' ')
                last--;

            int first = 0;
            while (search[first] == ' ')
                first++;

            /* Empty or full of spaces */
            if (last <= first)
                return null;

            int space = last;
            while (space != 0 && search[space] != ' ')
                space--;

            /* Just after the last non-space character */
            last++;

            /* Only one word, so it can't be a bang search */
            if (space <= first)
                return null;

            unowned SearchEngine? final_engine = bangs.lookup (search.substring (space + 1, last - (space + 1)));
            /* Leave the last word out of the query if it is a bang */
            int query_end = final_engine != null ? space : last;

            int first_space = search.index_of_char (' ', first);
            unowned SearchEngine? first_engine = bangs.lookup (search.substring (first, first_space - first));
            int query_start = first;
            if (first_engine != null) {
                query_start = first_space + 1;
                if (final_engine == null)
                    final_engine = first_engine;
            }

            if (final_engine == null)
                return null;

            engine = final_engine;

            /* Two bangs and nothing else leave nothing to search for */
            return search.substring (query_start, int.max (query_end - query_start, 0));
        }

        /* The search URL for a bang search like "!bang query", or null if search has no known bang */
        public string? parse_bang_search (string search) {
            unowned SearchEngine? engine;
            string? query = parse_bang_query (search, out engine);

            return query != null ? engine.build_search_address (query) : null;
        }

        /* Like parse_bang_search(), for the suggestions URL */
        public string? parse_bang_suggestions (string search, out unowned SearchEngine? out_engine) {
            unowned SearchEngine? engine;
            string? query = parse_bang_query (search, out engine);

            out_engine = engine;
            return query != null ? engine.build_suggestions_address (query) : null;
        }

        /* Saves the engines, the default one and the incognito one. Call this once done with changes. */
        public void save_to_settings () {
            var builder = new GLib.VariantBuilder (new GLib.VariantType ("aa{sv}"));

            for (int i = 0; i < engines.length; i++) {
                unowned SearchEngine engine = engines[i];
                var dict = new GLib.VariantDict ();

                dict.insert_value ("name", new GLib.Variant.string (engine.name));
                dict.insert_value ("url", new GLib.Variant.string (engine.url));
                dict.insert_value ("bang", new GLib.Variant.string (engine.bang));

                /* The OpenSearch fields are only inserted when used */
                if (engine.suggestions_url != null)
                    dict.insert_value ("suggestions_url", new GLib.Variant.string (engine.suggestions_url));
                if (engine.opensearch_url != null)
                    dict.insert_value ("opensearch_url", new GLib.Variant.string (engine.opensearch_url));

                builder.add_value (dict.end ());
            }

            unowned GLib.Settings settings = settings_get (Prefs.EPHY_PREFS_SCHEMA);
            settings.set_value (Prefs.EPHY_PREFS_SEARCH_ENGINES, builder.end ());
            settings.set_string (Prefs.EPHY_PREFS_DEFAULT_SEARCH_ENGINE, default_engine.name);
            settings.set_string (Prefs.EPHY_PREFS_INCOGNITO_SEARCH_ENGINE, incognito_engine.name);
        }
    }
}
