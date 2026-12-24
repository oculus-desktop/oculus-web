/*
 *  Copyright © 2000-2003 Marco Pesenti Gritti
 *  Copyright © 2003, 2004, 2005 Christian Persch
 *  Copyright © 2004 Crispin Flowerday
 *  Copyright © 2004 Adam Hooper
 *  Copyright © 2012 Igalia S.L.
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

/* Compiled when first needed, freed by embed_utils_shutdown() */
private class AddressRegexes {
    public static GLib.Regex? non_search;
    public static GLib.Regex? domain;

    public static unowned GLib.Regex get_non_search () {
        if (non_search == null)
            non_search = compile (Defines.EPHY_WEB_VIEW_NON_SEARCH_REGEX);
        return non_search;
    }

    public static unowned GLib.Regex get_domain () {
        if (domain == null)
            domain = compile (Defines.EPHY_WEB_VIEW_DOMAIN_REGEX);
        return domain;
    }

    private static GLib.Regex compile (string pattern) {
        try {
            return new GLib.Regex (pattern, GLib.RegexCompileFlags.OPTIMIZE, GLib.RegexMatchFlags.NOTEMPTY);
        } catch (GLib.RegexError e) {
            GLib.error ("%s", e.message);
        }
    }
}

public string? embed_utils_link_message_parse (string? message) {
    string? status_message = message.dup ();
    Ephy.string_blank_chr ((char*) status_message);

    if (status_message == null || !status_message.has_prefix ("mailto:"))
        return status_message;

    /* We first want to eliminate all the things after "?", like cc,
     * subject and alike.
     */
    char* p = C.strchr ((char*) status_message, '?');
    if (p != null)
        *p = '\0';

    /* Then we also want to check if there is more than an email address
     * in the mailto: list.
     * Splitting is done as defined in the "to" component at
     * https://datatracker.ietf.org/doc/html/rfc6068#section-2 (so with a comma).
     */
    var splitted_message = status_message.split (",");
    unowned string first = (string) ((char*) splitted_message[0] + 7);
    var tmp = new GLib.StringBuilder (_("Send an email message to “%s”").printf (first));

    for (int i = 1; i < splitted_message.length; i++) {
        /* TRANSLATORS: This string is part of the previous translatable string.
         * It is appended for each extraneous mailto: URI email address. For
         * example if you have mailto:foo@example.com,bar@example.com,baz@example.com
         * it will show
         * Send an email to “foo@example.com”, “bar@example.com”, “baz@example.com”
         * when you hover such link, at the same place as regular URLs when you hover
         * a link in a web page.
         */
        tmp.append_printf (_(", “%s”"), splitted_message[i]);
    }

    return tmp.str;
}

public bool embed_utils_address_has_web_scheme (string? address) {
    if (address == null)
        return false;

    int colonpos = address.index_of_char (':');
    if (colonpos < 0)
        return false;

    /* Only the characters before the colon are compared, so a prefix of a scheme matches too */
    const string[] SCHEMES = {
        "http", "https", "file", "javascript", "data", "blob", "about", "ephy-about", "ephy-resource",
        "view-source", "ephy-reader", "gopher", "inspector", "webkit"
    };

    foreach (unowned string scheme in SCHEMES) {
        if (address.ascii_ncasecmp (scheme, colonpos) == 0)
            return true;
    }

    return false;
}

public bool embed_utils_address_is_existing_absolute_filename (string address) {
    int pos = address.index_of_char ('#');
    string real_address = pos < 0 ? address : address.substring (0, pos);

    return GLib.Path.is_absolute (real_address) &&
           GLib.FileUtils.test (real_address, GLib.FileTest.EXISTS);
}

private class AddressChecks {
    public static bool is_public_domain (string address) {
        string? host = Ephy.string_get_host_name (address);
        if (host == null)
            return false;

        bool retval = false;

        if (AddressRegexes.get_domain ().match (host)) {
            if (host == "localhost") {
                retval = true;
            } else {
                int end = host.last_index_of (".");
                if (end >= 0)
                    retval = Soup.tld_domain_is_public_suffix (host.substring (end));
            }
        }

        return retval;
    }

    public static bool is_host_with_port (string address) {
        int64 port = 0;

        if (address.index_of_char (' ') >= 0)
            return false;

        if (address.has_suffix ("/"))
            return true;

        var split = address.split (":");
        if (split.length == 2)
            port = int64.parse (split[1], 10);

        return port != 0;
    }

    public static string ensure_host_name_is_lowercase (string address) {
        string? host = Ephy.string_get_host_name (address);
        if (host == null)
            return address;

        var lowercase_host = host.down ();

        if (host != lowercase_host)
            return Ephy.string_find_and_replace (address, host, lowercase_host);

        return address;
    }
}

/* This function checks whether @address can point to a web page.
 * It accepts as potential sources for web page not only full URI/URLs, but also:
 * - local absolute file path
 * - IP address
 * - host:port
 * - localhost
 */
public bool embed_utils_address_is_valid (string? address) {
    if (address == null)
        return false;

    GLib.AppInfo? info = null;
    var scheme = GLib.Uri.parse_scheme (address);
    if (scheme != null)
        info = GLib.AppInfo.get_default_for_uri_scheme (scheme);

    return info != null ||
           embed_utils_address_is_existing_absolute_filename (address) ||
           AddressRegexes.get_non_search ().match (address) ||
           AddressChecks.is_public_domain (address) ||
           AddressChecks.is_host_with_port (address);
}

/* Does various normalization rules to make sure @input_address ends up
 * with a URI scheme (e.g. absolute filenames or "localhost"), changes
 * the URI scheme to something more appropriate when needed and lowercases
 * the hostname.
 */
public string embed_utils_normalize_address (string input_address) {
    string? effective_address = null;
    var address = AddressChecks.ensure_host_name_is_lowercase (input_address);

    if (embed_utils_address_is_existing_absolute_filename (address))
        return "file://" + address;

    if (address == "about:gpu")
        return "webkit://gpu";

    if (address.has_prefix ("about:") && address != "about:blank")
        return Defines.EPHY_ABOUT_SCHEME + (string) ((char*) address + "about".length);

    if (!embed_utils_address_has_web_scheme (address)) {
        unowned string? scheme = GLib.Uri.peek_scheme (address);

        /* Auto-prepend https:// to anything that is not
         * one according to GLib, because it probably will be
         * something like "google.com". Special case localhost(:port)
         * and IP(:port), because GUri, correctly, thinks it is a
         * URI with scheme being localhost/IP and, optionally, path
         * being the port. Ideally we should check if we have a
         * handler for the scheme, and since we'll fail for localhost
         * and IP, we'd fallback to loading it as a domain. */
        if (scheme == null ||
            scheme == "localhost" ||
            GLib.Hostname.is_ip_address (scheme) ||
            AddressChecks.is_host_with_port (address))
            effective_address = "https://" + address;
    }

    return effective_address != null ? effective_address : address;
}

/* Searches @search_key with the default search engine. */
public string embed_utils_autosearch_address (string search_key) {
    if (!Ephy.settings_get (Prefs.EPHY_PREFS_WEB_SCHEMA).get_boolean (Prefs.EPHY_PREFS_WEB_ENABLE_AUTOSEARCH))
        return search_key;

    unowned Ephy.EmbedShell shell = Ephy.EmbedShell.get_default ();
    unowned Ephy.SearchEngineManager manager = shell.get_search_engine_manager ();
    Ephy.SearchEngine engine;

    if (Ephy.EmbedShell.get_default ().mode == Ephy.EmbedShellMode.INCOGNITO)
        engine = manager.incognito_engine;
    else
        engine = manager.default_engine;
    assert (engine != null);

    return engine.build_search_address (search_key);
}

public string embed_utils_normalize_or_autosearch_address (string address) {
    unowned Ephy.SearchEngineManager manager = Ephy.EmbedShell.get_default ().get_search_engine_manager ();
    string? bang_search = manager.parse_bang_search (address);

    if (bang_search != null)
        return bang_search;
    else if (embed_utils_address_is_valid (address))
        return embed_utils_normalize_address (address);
    else
        return embed_utils_autosearch_address (address);
}

public bool embed_utils_url_is_empty (string? location) {
    return location == null ||
           location == "" ||
           location == "about:blank" ||
           location == "ephy-about:newtab" ||
           location == "ephy-about:overview" ||
           location == "ephy-about:incognito";
}

/* Whether the address should never be shown in the window's location entry. */
public bool embed_utils_is_no_show_address (string? address) {
    return address == "about:blank" ||
           address == "ephy-about:newtab" ||
           address == "ephy-about:incognito" ||
           address == "ephy-about:overview";
}

public string? embed_utils_get_title_from_address (string address) {
    if (address.has_prefix ("file://"))
        return (string) ((char*) address + 7);

    if (address == "ephy-about:overview" ||
        address == "ephy-about:newtab" ||
        address == "about:overview" ||
        address == "about:newtab")
        return _(Defines.NEW_TAB_PAGE_TITLE);

    string? decoded_url = Ephy.uri_decode (address);
    if (decoded_url == null)
        return address;

    return Ephy.uri_get_decoded_host (decoded_url);
}

public void embed_utils_shutdown () {
    AddressRegexes.non_search = null;
    AddressRegexes.domain = null;
}

}
