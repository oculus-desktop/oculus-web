/*
 *  Copyright 2022 vanadiae <vanadiae35@gmail.com>
 *
 *  This file is part of Epiphany. GPL-3.0-or-later.
 */

/* This code handles all the parsing of the OpenSearch description file, and creates a new EphySearchEngine
 * from it.
 */

namespace Ephy {
    private enum OpensearchUrlCategory {
        HTML,
        SUGGESTIONS
    }

    [Compact]
    private class OpensearchParser {
        public SearchEngine engine;

        /* When we reach a start element we're interested in, we set next_property to the name of the
         * EphySearchEngine property to fill in, and the text callback fills it. The next end element resets it,
         * so that other text is ignored.
         */
        public unowned string? next_property;

        /* Both are set on a <Url> opening tag and used on the closing tag to process the template URL, to allow
         * child <Param> elements handling.
         */
        public OpensearchUrlCategory url_category;
        public GLib.StringBuilder? url;

        /* Why a callback stopped the parse: the callbacks may only throw GMarkupError */
        public GLib.Error? failure;

        public void start_element (GLib.MarkupParseContext context,
                                   string element_name,
                                   [CCode (array_length = false, array_null_terminated = true)] string[] attribute_names,
                                   [CCode (array_length = false, array_null_terminated = true)] string[] attribute_values) throws GLib.MarkupError {
            /* Skip the namespace prefix if there is one. This isn't a proper way of handling namespace prefixes, but
             * it should be fine for now. */
            unowned string name = element_name;
            int colon = name.index_of_char (':');
            if (colon >= 0)
                name = (string) ((char*) name + colon + 1);

            if (name == "ShortName") {
                next_property = "name";
            } else if (name == "Url") {
                unowned string? template_url = null;
                unowned string? mime_type = null;

                /* g_markup_collect_attributes() doesn't have a flag to ignore unknown attributes. */
                for (int i = 0; ((char**) attribute_names)[i] != null; i++) {
                    if (attribute_names[i] == "template")
                        template_url = attribute_values[i];
                    else if (attribute_names[i] == "type")
                        mime_type = attribute_values[i];
                }

                if (mime_type == "text/html") {
                    url = new GLib.StringBuilder (template_url ?? "");
                    url_category = OpensearchUrlCategory.HTML;
                } else if (mime_type == "application/json" || mime_type == "application/x-suggestions+json") {
                    url = new GLib.StringBuilder (template_url ?? "");
                    url_category = OpensearchUrlCategory.SUGGESTIONS;
                }
            }
            /* <Param> handling as children elements of <Url>, as seen in the wild due to the way the MDN using it
             * despite not being in any of the OpenSearch specifications.
             */
            else if (name == "Param" && url != null) {
                unowned string? param_name = null;
                unowned string? param_value = null;

                for (int i = 0; ((char**) attribute_names)[i] != null; i++) {
                    if (attribute_names[i] == "name")
                        param_name = attribute_values[i];
                    else if (attribute_names[i] == "value")
                        param_value = attribute_values[i];
                }

                if (param_name == null || param_value == null) {
                    failure = new GLib.IOError.FAILED (_("Skipping <Param> tag as it has no name or value attribute"));
                    throw new GLib.MarkupError.INVALID_CONTENT ("%s", failure.message);
                }

                int query = url.str.last_index_of_char ('?');
                if (query >= 0) {
                    url.insert (query + 1, "%s=%s&".printf (param_name, param_value));
                } else {
                    int fragment = url.str.last_index_of_char ('#');
                    if (fragment < 0)
                        fragment = (int) url.len;
                    url.insert (fragment, "?%s=%s".printf (param_name, param_value));
                }
            }
        }

        public void end_element (GLib.MarkupParseContext context, string element_name) throws GLib.MarkupError {
            if (element_name == "Url" && url != null) {
                try {
                    string substituted = opensearch_substitute_params (url.str);
                    if (url_category == OpensearchUrlCategory.HTML)
                        engine.url = substituted;
                    else
                        engine.suggestions_url = substituted;
                } catch (GLib.Error e) {
                    failure = e.copy ();
                    throw new GLib.MarkupError.INVALID_CONTENT ("%s", e.message);
                } finally {
                    url = null;
                }
            }

            next_property = null;
        }

        public void text (GLib.MarkupParseContext context, string content, size_t content_len) throws GLib.MarkupError {
            /* The text is length-based, not zero terminated. */
            string stripped = content.substring (0, (long) content_len).strip ();

            /* The markup parser gives _separate_ text events for newlines whitespace. */
            if (stripped == "")
                return;

            if (next_property != null)
                engine.set (next_property, stripped);
        }
    }

    /* The OpenSearch spec seems to allow substitution anywhere in the URL, but let's only allow path+query+fragment
     * for safety. Returns the byte offset where that part starts.
     */
    private int opensearch_find_path_start (string url) throws GLib.Error {
        int after_scheme = url.index_of ("//");

        if (after_scheme >= 0) {
            after_scheme += 2;

            /* Look for each URL component's prefix character in the right order, to allow URLs like
             * https://example.com?q=%s, https://example.com#foo-%s. Qwant has such an URL.
             */
            int path_start = url.index_of_char ('/', after_scheme);
            if (path_start < 0)
                path_start = url.index_of_char ('?', after_scheme);
            if (path_start < 0)
                path_start = url.index_of_char ('#', after_scheme);
            if (path_start >= 0)
                return path_start;
        }

        /* No path means there isn't a {searchTerms} anywhere, so useless. */
        throw new GLib.IOError.FAILED (_("The %s search engine template URL can't be valid."), url);
    }

    /* The value of a known OpenSearch URL template parameter, or null */
    private unowned string? opensearch_param_value (string name) {
        switch (name) {
        case "searchTerms":
            return "%s";
        case "language":
            /* Note that this is a RFC 5646/4656/3066 lang tag, not the setlocale() POSIX ones. */
            return Gtk.get_default_language ().to_string ();
        case "inputEncoding":
        case "outputEncoding":
            return "UTF-8";
        /* The OpenSearch Referrer extension, for e.g. a &client=firefox query parameter. We fake ourselves as
         * firefox as that's the best way of making sure we actually get search suggestions: Google requires a
         * client=foo query parameter, and only accepts some values.
         */
        case "referrer:source":
            return "firefox";
        /* Paged results are mostly useful for the Atom/RSS output type, which we don't support. */
        case "count":
            return "20";
        case "startIndex":
        case "startPage":
            return "1";
        default:
            return null;
        }
    }

    /* Replaces every parameter of an OpenSearch URL template with a meaningful value if it is known, or with an
     * empty string if it is optional. The search term is represented by %s in the result.
     * https://github.com/dewitt/opensearch/blob/master/opensearch-1-1-draft-6.md#opensearch-url-template-syntax
     */
    private string opensearch_substitute_params (string url_template) throws GLib.Error {
        var builder = new GLib.StringBuilder (url_template);
        int param_start = opensearch_find_path_start (url_template);
        bool has_search_terms = false;

        while ((param_start = builder.str.index_of_char ('{', param_start)) >= 0) {
            int param_end = builder.str.index_of_char ('}', param_start);
            if (param_end < 0) {
                throw new GLib.IOError.FAILED (_("Found unclosed URL template parameter curly bracket at pos %d of URL %s."),
                                               param_start, url_template);
            }

            /* The second test accounts for the {?} case. */
            if (param_end - 1 == param_start ||
                (builder.str[param_end - 1] == '?' && param_end - 2 == param_start)) {
                throw new GLib.IOError.FAILED (_("Found URL template parameter at %d in URL %s, but without any name."),
                                               param_start, url_template);
            }

            string param_name = builder.str.substring (param_start + 1, param_end - (param_start + 1));

            /* Parameters are of the form "{name?}", with the "?" being there only if the parameter is optional. */
            bool is_optional = param_name.has_suffix ("?");
            if (is_optional)
                param_name = param_name.substring (0, param_name.length - 1);

            builder.erase (param_start, param_end + 1 - param_start);

            unowned string? replacement = opensearch_param_value (param_name);
            if (replacement == null) {
                if (!is_optional) {
                    throw new GLib.IOError.FAILED (_("Found unknown URL template parameter %s in URL %s."),
                                                   param_name, url_template);
                }
                /* https://github.com/dewitt/opensearch/blob/master/opensearch-1-1-draft-6.md#optional-template-parameters */
                replacement = "";
            }
            builder.insert (param_start, replacement);

            if (param_name == "searchTerms")
                has_search_terms = true;
        }

        if (!has_search_terms) {
            throw new GLib.IOError.FAILED (_("Parsing of URL template %s succeeded, but no search terms were found so it's not useful as a search engine."),
                                           url_template);
        }

        return builder.str;
    }

    /* Returns the engine described by the OpenSearch XML description file of autodiscovery_link */
    public SearchEngine opensearch_engine_load_from_data (OpensearchAutodiscoveryLink autodiscovery_link,
                                                          string description_file,
                                                          size_t length) throws GLib.Error {
        var parser = new OpensearchParser ();
        parser.engine = new SearchEngine ();
        parser.engine.opensearch_url = autodiscovery_link.url;

        /* We're not really handling things like XML namespaces to keep things simple. We aren't checking either if
         * there are nested elements, but at the end of the day it does the job it's supposed to.
         */
        GLib.MarkupParser functions = {};
        functions.start_element = parser.start_element;
        functions.end_element = parser.end_element;
        functions.text = parser.text;

        var context = new GLib.MarkupParseContext (functions, GLib.MarkupParseFlags.TREAT_CDATA_AS_TEXT, (void*) parser, null);
        try {
            context.parse (description_file, (ssize_t) length);
        } catch (GLib.MarkupError e) {
            GLib.Error error = parser.failure != null ? parser.failure.copy () : e.copy ();
            /* TRANSLATORS: The %s is the name of the search engine. */
            error.message = _("Couldn't parse search engine description file for %s: ").printf (autodiscovery_link.name) + error.message;
            throw error;
        }

        /* The spec mandates that every engine has a ShortName, so this shouldn't happen. */
        if (parser.engine.name == "" || parser.engine.url == "")
            throw new GLib.IOError.FAILED (_("Couldn't create search engine as it did not provide sufficient information!"));

        return parser.engine;
    }
}
