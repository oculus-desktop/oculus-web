/*
 *  Copyright 2021 vanadiae <vanadiae35@gmail.com>
 *
 *  This file is part of Epiphany. GPL-3.0-or-later.
 */

namespace Ephy {
    public class SearchEngine : GLib.Object {
        private string _name = "";
        private string _url = "";
        private string _bang = "";
        private string? _suggestions_url = null;
        private string? _opensearch_url = null;

        public string name {
            get { return _name; }
            set {
                return_if_fail (value != null);
                if (value != _name) {
                    _name = value;
                    notify_property ("name");
                }
            }
        }

        public string url {
            get { return _url; }
            set {
                return_if_fail (value != null);
                if (value != _url) {
                    _url = value;
                    notify_property ("url");
                }
            }
        }

        public string bang {
            get { return _bang; }
            set {
                return_if_fail (value != null);
                if (value != _bang) {
                    _bang = value;
                    notify_property ("bang");
                }
            }
        }

        /* The OpenSearch suggestions URL, or null if the engine doesn't support suggestions. See
         * https://github.com/dewitt/opensearch/blob/master/mediawiki/Specifications/OpenSearch/Extensions/Suggestions/1.1/Draft%201.wiki
         */
        public string? suggestions_url {
            get { return _suggestions_url; }
            set {
                if (value != _suggestions_url && value != "") {
                    _suggestions_url = value;
                    notify_property ("suggestions-url");
                }
            }
        }

        /* The OpenSearch description file URL, or null if the engine wasn't added as an OpenSearch engine */
        public string? opensearch_url {
            get { return _opensearch_url; }
            set {
                if (value != _opensearch_url && value != "") {
                    _opensearch_url = value;
                    notify_property ("opensearch-url");
                }
            }
        }

        private static string replace_placeholder (string? url, string search_query) {
            var builder = new GLib.StringBuilder (url ?? "");
            /* libsoup requires a field name to form-encode the query; skip the "q=" it puts in front. */
            string encoded_query = Soup.Form.encode ("q", search_query);

            builder.replace ("%s", encoded_query.substring (2));

            return builder.str;
        }

        /* The search URL with all the %s placeholders replaced with search_query */
        public string build_search_address (string search_query) {
            return replace_placeholder (_url, search_query);
        }

        /* The suggestions URL with all the %s placeholders replaced with search_query */
        public string build_suggestions_address (string search_query) {
            return replace_placeholder (_suggestions_url, search_query);
        }

        /* A bang made of the first character of each word of name and every uppercase character: "DuckDuckGo" and
         * "duck duck go" both give "!ddg", and "Wikipedia (en)" gives "!we".
         */
        public static string build_bang_for_name (string name) {
            string stripped = name.dup ().strip ();
            if (stripped == "")
                return "";

            var acronym = new GLib.StringBuilder ();

            /* We ignore both the space character and opening parenthesis, to get !we from "Wikipedia (en)". */
            foreach (unowned string word in stripped.split_set (" (")) {
                int i = 0;
                unichar c;
                bool first = true;

                while (word.get_next_char (ref i, out c)) {
                    if (first || c.isupper ())
                        acronym.append_unichar (c);
                    first = false;
                }
            }

            /* Bangs are usually lowercase */
            string lowercase = acronym.str.down ();
            if (lowercase == "")
                return "";

            return "!" + lowercase;
        }

        /* Whether autodiscovery_link seems to point to this search engine: the same description file URL, or the
         * same name ignoring case.
         */
        public bool matches_by_autodiscovery_link (OpensearchAutodiscoveryLink autodiscovery_link) {
            if (_opensearch_url == autodiscovery_link.url)
                return true;

            return autodiscovery_link.name.casefold () == _name.casefold ();
        }

        /* Fetches the suggestions from built_suggestions_url, which was built for engine with
         * build_suggestions_address() or ephy_search_engine_manager_parse_bang_suggestions().
         */
        public static async GLib.Sequence<Suggestion> load_suggestions_async (string built_suggestions_url,
                                                                               SearchEngine engine,
                                                                               GLib.Cancellable? cancellable) throws GLib.Error {
            assert (built_suggestions_url != "");

            var session = new Soup.Session ();
            session.user_agent = user_agent_get ();

            Soup.Message? msg = new Soup.Message ("GET", built_suggestions_url);
            if (msg == null)
                throw new GLib.IOError.INVALID_ARGUMENT (_("Invalid search suggestions URL: %s"), built_suggestions_url);

            GLib.Bytes bytes;
            try {
                bytes = yield session.send_and_read_async (msg, GLib.Priority.DEFAULT, cancellable);
            } catch (GLib.Error e) {
                /* TRANSLATORS: The %s is the URL for the search suggestions. */
                e.message = _("Couldn't load search engine suggestions from %s: ").printf (msg.get_uri ().to_string ()) + e.message;
                throw e;
            }

            string suggestions_url = msg.get_uri ().to_string ();
            unowned uint8[] data = bytes.get_data ();
            if (data == null || data.length == 0)
                throw new GLib.IOError.FAILED (_("No content provided, length %ld"), (long) data.length);

            string content = ((string) data).substring (0, data.length);
            var json = new Json.Parser ();
            unowned Json.Node? root = null;
            string? parse_error = null;

            try {
                json.load_from_data (content, -1);
                root = json.get_root ();

                /* The root node must be an array with at least 2 elements, according to the specification. An empty
                 * document parses fine, but has no root node.
                 */
                if (root == null || root.get_node_type () != Json.NodeType.ARRAY || root.get_array ().get_length () < 2)
                    parse_error = _("Got empty JSON response or non-array root node or smaller than 2 elements array root node");
            } catch (GLib.Error e) {
                parse_error = e.message;
            }

            unowned Json.Array? array = null;
            if (parse_error == null) {
                array = root.get_array ();

                unowned Json.Node first = array.get_element (0);
                if (first.get_node_type () != Json.NodeType.VALUE || first.get_value_type () != typeof (string))
                    parse_error = "not a string as first element";
                else if (array.get_element (1).get_node_type () != Json.NodeType.ARRAY)
                    parse_error = "not an array as second element";
            }

            if (parse_error != null) {
                /* TRANSLATORS: The first %s is the URL for the search suggestions and the second one is raw JSON content. */
                throw new GLib.IOError.FAILED ("%s", _("Could not parse JSON suggestions from %s with JSON %s: ").printf (suggestions_url, content) + parse_error);
            }

            unowned Json.Array terms = array.get_array_element (1);
            var suggestions = new GLib.Sequence<Suggestion> ();

            for (uint i = 0; i < terms.get_length (); i++) {
                unowned Json.Node node = terms.get_element (i);

                /* For now we don't bother if the suggestion term wasn't a string. */
                if (node.get_node_type () != Json.NodeType.VALUE || node.get_value_type () != typeof (string))
                    continue;

                unowned string term = node.get_string ();

                /* TRANSLATORS: This is when you have search engines with suggestions support (e.g. DuckDuckGo when
                 * added from the "search" button in the location entry, as an OpenSearch engine): typing any text in
                 * the location entry will ask the search engine for suggestions, while showing the suggestions more
                 * nicely with this string. The first %s is the suggestion term coming from the search engine, and the
                 * second one is the name of the search engine from which the suggestions are coming.
                 */
                string title = "%s — %s Search Suggestion".printf (term, engine.name);
                var suggestion = new Suggestion.without_subtitle (GLib.Markup.escape_text (title), title,
                                                                  engine.build_search_address (term));
                suggestion.set_icon ("ephy-loupe-plus-symbolic");

                suggestions.append ((owned) suggestion);
            }

            return (owned) suggestions;
        }
    }
}
