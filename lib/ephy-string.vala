/*
 *  Copyright © 2002 Marco Pesenti Gritti
 *
 *  This file is part of Epiphany. GPL-3.0-or-later.
 */

namespace Ephy {
    /* A pointer, not an out argument: *integer must stay untouched on failure */
    public bool string_to_int (string? str, ulong* integer) {
        /* Check for the case of an empty string. */
        if (str == null || str == "")
            return false;

        /* Call the standard library routine to do the conversion. */
        GLib.errno = 0;
        char* parse_end;
        ulong result = (ulong) C.strtol ((char*) str, out parse_end, 0);

        /* Check that the result is in range. */
        if (GLib.errno == C.ERANGE)
            return false;

        /* Check that all the trailing characters are spaces. */
        while (*parse_end != '\0') {
            char c = *parse_end;
            parse_end++;
            if (!c.isspace ())
                return false;
        }

        /* Return the result. */
        *integer = result;
        return true;
    }

    /* Modifies @source in place and returns it */
    public char* string_blank_chr (char* source) {
        if (source == null)
            return null;

        for (char* p = source; *p != '\0'; p++) {
            if ((uint8) *p < 0x20)
                *p = ' ';
        }

        return source;
    }

    public string? string_shorten (string? str, size_t target_length) {
        assert (target_length > 0);

        if (str == null)
            return null;

        /* FIXME: this function is a big mess. While it is utf-8 safe now,
         * it can still split a sequence of combining characters.
         */
        long actual_length = str.char_count ();

        /* if the string is already short enough, or if it's too short for
         * us to shorten it, return a new copy */
        if ((size_t) actual_length <= target_length)
            return str;

        long bytes = str.index_of_nth_char ((long) target_length - 1);

        return str.substring (0, bytes) + "…";
    }

    /* A collation key for a host name, so that hosts sort by domain */
    public string string_collate_key_for_domain (string str, ssize_t len) {
        /* This is a collation key that is very very likely to sort before any
         * collation key that libc strxfrm generates. */
        const string SENTINEL = "\001\001\001";

        if (len < 0)
            len = str.length;

        var result = new GLib.StringBuilder ();
        char* start = (char*) str;
        char* dot;

        while ((dot = C.strrstr_len (start, len, ".")) != null) {
            ssize_t newlen = (ssize_t) (dot - start);

            result.append_len ((string) (dot + 1), len - newlen - 1);
            result.append (SENTINEL);

            len = newlen;
        }

        if (len > 0)
            result.append_len (str, len);

        return result.str;
    }

    /* FIXME: delete this, or move it to ephy-uri-helpers */
    public string? string_get_host_name (string? url) {
        if (url == null ||
            url.has_prefix ("file://") ||
            url.has_prefix ("about:") ||
            url.has_prefix ("ephy-about:"))
            return null;

        GLib.Uri? uri = null;
        try {
            uri = GLib.Uri.parse (url, GLib.UriFlags.PARSE_RELAXED);
        } catch (GLib.UriError e) {
            /* It's very possible that we just got something without a scheme,
             * let's try to prepend 'http://' */
            try {
                uri = GLib.Uri.parse ("http://" + url, GLib.UriFlags.PARSE_RELAXED);
            } catch (GLib.UriError e2) {
                return null;
            }
        }

        return uri.get_host ();
    }

    /* Transform commandline arguments to URIs if they are native, otherwise simply transform them to UTF-8. */
    [CCode (array_length = false, array_null_terminated = true)]
    public string[]? string_commandline_args_to_uris ([CCode (array_length = false, array_null_terminated = true)] string[]? arguments) throws GLib.Error {
        if (arguments == null)
            return null;

        string[] args = {};

        for (char** p = (char**) arguments; *p != null; p++) {
            unowned string argument = (string) (*p);
            var file = GLib.File.new_for_commandline_arg (argument);
            if (file.is_native () && file.query_exists (null)) {
                args += file.get_uri ();
            } else {
                string? utf8 = C.locale_to_utf8 (argument, -1);
                args += (owned) utf8;
            }
        }

        return args;
    }

    public string string_find_and_replace (string haystack, string to_find, string to_repl) {
        var str = new GLib.StringBuilder (haystack);
        str.replace (to_find, to_repl);
        return str.str;
    }

    /* Adapted from GLib's g_strchug(): modifies @str in place and returns it */
    public char* string_remove_leading (char* str, char ch) {
        assert (str != null);

        char* start;
        for (start = str; *start != '\0' && *start == ch; start++) {
        }

        C.memmove (str, start, ((string) start).length + 1);

        return str;
    }

    /* Adapted from GLib's g_strchomp(): modifies @str in place and returns it */
    public char* string_remove_trailing (char* str, char ch) {
        assert (str != null);

        for (ssize_t i = ((string) str).length - 1; i >= 0 && str[i] == ch; i--)
            str[i] = '\0';

        return str;
    }

    [CCode (array_length = false, array_null_terminated = true)]
    public string[] strv_remove ([CCode (array_length = false, array_null_terminated = true, type = "const char * const *")] string[] strv,
                                 string str) {
        string[] result = {};

        for (char** p = (char**) strv; *p != null; p++) {
            unowned string s = (string) (*p);
            if (s != str)
                result += s;
        }

        return result;
    }

    [CCode (array_length = false, array_null_terminated = true)]
    public string[] strv_append ([CCode (array_length = false, array_null_terminated = true, type = "const char * const *")] string[] strv,
                                 string str) {
        string[] result = {};

        for (char** p = (char**) strv; *p != null; p++)
            result += (string) (*p);
        result += str;

        return result;
    }

    [CCode (array_length = false, array_null_terminated = true)]
    public string[] strv_remove_all_duplicates ([CCode (array_length = false, array_null_terminated = true, type = "const char * const *")] string[] strv) {
        string[] result = {};

        for (char** p = (char**) strv; *p != null; p++) {
            unowned string s = (string) (*p);
            bool duplicate = false;
            for (char** q = (char**) strv; q < p; q++) {
                if (s == (string) (*q)) {
                    duplicate = true;
                    break;
                }
            }
            if (!duplicate)
                result += s;
        }

        return result;
    }
}
