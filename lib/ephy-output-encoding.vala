/*
 *  Copyright © 2024 Red Hat
 *
 *  This file is part of Epiphany. GPL-3.0-or-later.
 */

/* These functions implement the OWASP XSS prevention output encoding rules:
 * https://web.archive.org/web/20261001173224/https://cheatsheetseries.owasp.org/cheatsheets/Cross_Site_Scripting_Prevention_Cheat_Sheet.html#output-encoding-rules-summary
 * as they existed prior to https://github.com/OWASP/CheatSheetSeries/pull/2504,
 * which replaced the original rules with the rather unhelpful guidance
 * "use a library or framework."
 *
 * You must *carefully* read the older version of that document to safely inject
 * untrusted data into web content. Here be dragons.
 */

namespace Ephy {
    public string encode_for_html (string? input) {
        var str = new GLib.StringBuilder (input ?? "");

        str.replace ("&", "&amp;");
        str.replace ("<", "&lt;");
        str.replace (">", "&gt;");
        str.replace ("\"", "&quot;");
        str.replace ("'", "&#x27;");
        str.replace ("/", "&#x2F;");

        return str.str;
    }

    private string encode_all_except_alnum (string input, string prefix, string number_format, string suffix) {
        if (!input.validate ())
            return "";

        var str = new GLib.StringBuilder ();
        int i = 0;
        unichar u;
        while (input.get_next_char (ref i, out u)) {
            if (u.isalnum ()) {
                str.append_unichar (u);
            } else {
                str.append (prefix);
                str.append (number_format.printf ((uint) u));
                str.append (suffix);
            }
        }

        return str.str;
    }

    public string encode_for_html_attribute (string input) {
        /* &#x - HTML escape, then at least two hex digits */
        return encode_all_except_alnum (input, "&#x", "%02X", ";");
    }

    public string encode_for_js_quoted_data_value (string input) {
        /* \u{ } - JavaScript escape of an entire Unicode codepoint (not a single UTF-16 character,
         * so no need to think about surrogate pairs) */
        return encode_all_except_alnum (input, "\\u{", "%X", "}");
    }
}
