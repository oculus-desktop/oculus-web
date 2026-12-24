/*
 *  Copyright (C) 2014-2017 Christian Hergert <christian@hergert.me>
 *
 *  This file was part of libdazzle. GPL-3.0-or-later.
 */

/* Only the highlighting of libdazzle's fuzzy index is used; the index itself had no callers. */

namespace Dzl {
    private void fuzzy_append (GLib.StringBuilder builder, unichar c) {
        if (c == '<')
            builder.append ("&lt;");
        else if (c == '>')
            builder.append ("&gt;");
        else
            builder.append_unichar (c);
    }

    /* Wraps the characters of str that fuzzy match query in <b>. str is markup: entities are copied as they are. */
    public string? fuzzy_highlight (string? str, string? query, bool case_sensitive) {
        if (str == null || query == null)
            return str;

        var result = new GLib.StringBuilder ();
        bool element_open = false;
        int position = 0;
        int query_position = 0;
        unichar c;

        while (str.get_next_char (ref position, out c)) {
            unichar match = query.get_char (query_position);

            if (c == '&') {
                int entity_end = str.index_of_char (';', position);

                if (entity_end >= 0) {
                    if (element_open) {
                        result.append ("</b>");
                        element_open = false;
                    }

                    result.append (str.substring (position - 1, entity_end + 2 - position));
                    position = entity_end + 1;
                    continue;
                }
            }

            if (c == match || (!case_sensitive && c.tolower () == match.tolower ())) {
                if (!element_open) {
                    result.append ("<b>");
                    element_open = true;
                }

                fuzzy_append (result, c);
                query.get_next_char (ref query_position, out match);
            } else {
                if (element_open) {
                    result.append ("</b>");
                    element_open = false;
                }

                fuzzy_append (result, c);
            }
        }

        if (element_open)
            result.append ("</b>");

        return result.str;
    }
}
