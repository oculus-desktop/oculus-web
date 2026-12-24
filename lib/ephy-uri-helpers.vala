/*
 *  Copyright © 2013 Bastien Nocera <hadess@hadess.net>
 *  Copyright © 2016 Igalia S.L.
 *
 *  This file is part of Epiphany. GPL-3.0-or-later.
 */

/* Epiphany and WebKit internally store URLs using percent-encoded characters
 * and punycode rather than UTF-8. Encoded URLs should be used almost
 * everywhere, but should not be displayed to the user. Use ephy_uri_decode()
 * immediately before displaying the URL in user interface.
 */

namespace Ephy {
    /* This function is not null-safe since it is mostly used in scenarios where
     * passing or returning null would typically lead to a security issue. */
    public string uri_decode (string uri_string) {
        string? decoded = WebKit.uri_for_display (uri_string);
        return decoded ?? uri_string;
    }

    public string? uri_normalize (string? uri_string) {
        if (uri_string == null || uri_string == "")
            return null;

        try {
            var uri = GLib.Uri.parse (uri_string, GLib.UriFlags.PARSE_RELAXED | GLib.UriFlags.ENCODED);
            return uri.to_string ();
        } catch (GLib.UriError e) {
            return uri_string;
        }
    }

    public string? uri_to_security_origin (string uri_string) {
        /* Convert to URI containing only protocol, host, and port. May be NULL. */
        var origin = new WebKit.SecurityOrigin.for_uri (uri_string);
        return origin.to_string ();
    }

    public string? uri_get_base_domain (string? hostname) {
        if (hostname == null)
            return null;

        string lowercase_hostname = hostname.down ();

        try {
            return Soup.tld_get_base_domain (lowercase_hostname);
        } catch (GLib.Error e) {
            return lowercase_hostname;
        }
    }

    private char* uri_first_colon_after_host (char* authority_start) {
        char* userinfo_end = C.strchr (authority_start, '@');
        char* search_start = userinfo_end != null ? userinfo_end + 1 : authority_start;

        /* Skip colons in IPv6 addresses */
        if (*search_start == '[') {
            char* bracket_close = C.strchr (search_start, ']');
            if (bracket_close != null)
                search_start = bracket_close;
        }

        return C.strchr (search_start, ':');
    }

    /* Get host component without using GUri, such that the original URL is not
     * modified in any way and the return value is guaranteed to be a substring of
     * the input. Notably, this avoids GUri performing punycode encoding.
     *
     * The algorithm is based on WebKit's applyHostNameFunctionToURLString in
     * URLHelpers.cpp (License: BSD-3-Clause).
     */
    public string? uri_get_decoded_host (string decoded_uri) {
        string copy = decoded_uri.dup ();
        char* start = (char*) copy;

        char* protocol_end = C.strstr (start, "://");
        if (protocol_end == null)
            return null;

        for (char* c = start; c != protocol_end; c++) {
            if (!(*c).isalnum () && *c != '+' && *c != '-' && *c != '.')
                return null;
        }

        char* authority_start = protocol_end + 3;

        char* first_colon = uri_first_colon_after_host (authority_start);
        char* first_slash = C.strchr (authority_start, '/');
        char* first_question_mark = C.strchr (authority_start, '?');
        char* first_octothorpe = C.strchr (authority_start, '#');

        char* terminator = first_colon;
        if (terminator == null || (first_slash != null && first_slash < terminator))
            terminator = first_slash;
        if (terminator == null || (first_question_mark != null && first_question_mark < terminator))
            terminator = first_question_mark;
        if (terminator == null || (first_octothorpe != null && first_octothorpe < terminator))
            terminator = first_octothorpe;

        if (terminator != null)
            *terminator = '\0';

        char* last_at_sign = C.strrchr (authority_start, '@');
        if (last_at_sign != null)
            return (string) (last_at_sign + 1);

        return (string) authority_start;
    }
}
