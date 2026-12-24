/*
 *  Copyright 2008 Red Hat, Inc.
 *  Copyright 2007 William Jon McCann <mccann@jhu.edu>
 *
 *  This file was part of gnome-desktop. GPL-2.0-or-later.
 *
 *  Written by: Ray Strode, William Jon McCann
 */

namespace Gnome {
    [CCode (cname = "ISO_CODES_PREFIX", cheader_filename = "config.h")]
    private extern const string ISO_CODES_PREFIX;
    [CCode (cname = "LOCALEDIR", cheader_filename = "config.h")]
    private extern const string LOCALE_DIR;
    [CCode (cname = "LIBLOCALEDIR", cheader_filename = "config.h")]
    private extern const string LIB_LOCALE_DIR;

    /* locale_t is a pointer */
    [CCode (cname = "newlocale", cheader_filename = "locale.h")]
    private extern void* new_locale (int category_mask, string? name, void* base_locale);
    [CCode (cname = "uselocale", cheader_filename = "locale.h")]
    private extern void* use_locale (void* locale);
    [CCode (cname = "freelocale", cheader_filename = "locale.h")]
    private extern void free_locale (void* locale);
    [CCode (cname = "LC_MESSAGES_MASK", cheader_filename = "locale.h")]
    private extern const int MESSAGES_MASK;
    [CCode (cname = "LC_CTYPE_MASK", cheader_filename = "locale.h")]
    private extern const int CTYPE_MASK;
    [CCode (cname = "nl_langinfo", cheader_filename = "langinfo.h")]
    private extern unowned string nl_info (int item);
    [CCode (cname = "CODESET", cheader_filename = "langinfo.h")]
    private extern const int CODESET_ITEM;
    /* Not g_dgettext(), which looks at whether our own domain is translated */
    [CCode (cname = "dgettext", cheader_filename = "libintl.h")]
    private extern unowned string libintl_dgettext (string domain, string msgid);

    [CCode (cname = "g_steal_pointer", cheader_filename = "glib.h")]
    private extern string? take_string (void** location);

    [Compact]
    private class Locale {
        public string id;
        public string name;
        public string? language_code;
        public string? territory_code;
    }

    private GLib.HashTable<string, string>? languages_map;
    private GLib.HashTable<string, string>? territories_map;
    private GLib.HashTable<string, Locale>? available_locales_map;
    private GLib.HashTable<string, int>? language_count_map;
    private GLib.HashTable<string, int>? territory_count_map;
    private GLib.Regex? locale_regex;

    private string? normalize_codeset (string? codeset) {
        if (codeset == "UTF-8" || codeset == "utf8")
            return "UTF-8";

        return codeset;
    }

    private string construct_language_name (string language, string? territory, string? codeset, string? modifier) {
        var name = new GLib.StringBuilder (language);

        if (territory != null)
            name.append_c ('_').append (territory);
        if (codeset != null)
            name.append_c ('.').append (codeset);
        if (modifier != null)
            name.append_c ('@').append (modifier);

        return name.str;
    }

    private bool language_name_is_valid (string language_name) {
        void* locale = new_locale (MESSAGES_MASK, language_name, null);
        if (locale == null)
            return false;

        free_locale (locale);
        return true;
    }

    private string? match_part (GLib.MatchInfo match_info, string name) {
        string? part = match_info.fetch_named (name);

        return part == "" ? null : part;
    }

    /* Splits a locale of the form language[_country][.codeset][@modifier]. Parts the caller doesn't want are
     * passed as null; the others are left untouched on failure.
     */
    public bool parse_locale (string locale,
                              [CCode (type = "char**")] void** language_codep,
                              [CCode (type = "char**")] void** country_codep,
                              [CCode (type = "char**")] void** codesetp,
                              [CCode (type = "char**")] void** modifierp) {
        if (locale_regex == null) {
            try {
                locale_regex = new GLib.Regex ("^(?P<language>[^_.@[:space:]]+)" +
                                               "(_(?P<territory>[[:upper:]]+))?" +
                                               "(\\.(?P<codeset>[-_0-9a-zA-Z]+))?" +
                                               "(@(?P<modifier>[[:ascii:]]+))?$");
            } catch (GLib.RegexError e) {
                C.warning ("%s", e.message);
                return false;
            }
        }

        GLib.MatchInfo match_info;
        if (!locale_regex.match (locale, 0, out match_info) || match_info.is_partial_match ()) {
            C.warning ("locale '%s' isn't valid", locale);
            return false;
        }

        if (!match_info.matches ()) {
            C.warning ("Unable to parse locale: %s", locale);
            return false;
        }

        string? language = match_info.fetch_named ("language");
        string? country = match_part (match_info, "territory");
        string? codeset = match_part (match_info, "codeset");
        string? modifier = match_part (match_info, "modifier");

        if (codesetp != null && codeset != null) {
            /* Parts that weren't asked for are left out of the name */
            string normalized_codeset = normalize_codeset (codeset);
            string normalized_name = construct_language_name (language_codep != null ? language : "",
                                                              country_codep != null ? country : null,
                                                              normalized_codeset,
                                                              modifierp != null ? modifier : null);

            if (language_name_is_valid (normalized_name))
                codeset = (owned) normalized_codeset;
        }

        if (language_codep != null)
            *language_codep = (void*) (owned) language;
        if (country_codep != null)
            *country_codep = (void*) (owned) country;
        if (codesetp != null)
            *codesetp = (void*) (owned) codeset;
        if (modifierp != null)
            *modifierp = (void*) (owned) modifier;

        return true;
    }

    /* parse_locale() for our own use, without the modifier */
    private bool split_locale (string locale, out string? language, out string? country, out string? codeset) {
        void* language_p = null;
        void* country_p = null;
        void* codeset_p = null;

        bool parsed = parse_locale (locale, &language_p, &country_p, &codeset_p, null);

        language = take_string (&language_p);
        country = take_string (&country_p);
        codeset = take_string (&codeset_p);

        return parsed;
    }

    /* The locale in the form language[_country][.codeset][@modifier] */
    public string? normalize_locale (string locale) {
        if (locale == "")
            return null;

        void* language_p = null;
        void* country_p = null;
        void* codeset_p = null;
        void* modifier_p = null;

        if (!parse_locale (locale, &language_p, &country_p, &codeset_p, &modifier_p))
            return null;

        string? language = take_string (&language_p);
        string? country = take_string (&country_p);
        string? codeset = take_string (&codeset_p);
        string? modifier = take_string (&modifier_p);

        return construct_language_name ((!) language, country, codeset, modifier);
    }

    /* Leaves is_utf8 as it was if the locale doesn't exist */
    private void get_codeset_details (string? language_name, out string? codeset, ref bool is_utf8) {
        codeset = null;

        void* locale = new_locale (CTYPE_MASK, language_name, null);
        if (locale == null)
            return;

        void* old_locale = use_locale (locale);

        codeset = nl_info (CODESET_ITEM);
        is_utf8 = normalize_codeset (codeset) == "UTF-8";

        use_locale (old_locale);
        free_locale (locale);
    }

    /* Whether there are translations for the ISO 639 language code */
    public bool language_has_translations (string code) {
        try {
            var dir = GLib.Dir.open (GLib.Path.build_filename (LOCALE_DIR, code, "LC_MESSAGES"));
            unowned string? name;

            while ((name = dir.read_name ()) != null) {
                if (name.has_suffix (".mo"))
                    return true;
            }
        } catch (GLib.FileError e) {
        }

        return false;
    }

    private bool add_locale (string language_name) {
        string name = language_name;
        string? unused;
        bool is_utf8 = false;

        get_codeset_details (language_name, out unused, ref is_utf8);
        if (!is_utf8) {
            if (language_name.index_of_char ('.') >= 0)
                return false;

            /* If the locale name has no dot, assume that its encoding part is missing and try again after adding
             * ".UTF-8". This catches locale names like "de_DE".
             */
            name = language_name + ".UTF-8";

            get_codeset_details (name, out unused, ref is_utf8);
            if (!is_utf8)
                return false;
        }

        if (!language_name_is_valid (name)) {
            C.debug ("Ignoring '%s' as a locale, since it's invalid", name);
            return false;
        }

        void* language_p = null;
        void* country_p = null;
        void* codeset_p = null;
        void* modifier_p = null;
        if (!parse_locale (name, &language_p, &country_p, &codeset_p, &modifier_p))
            return false;

        var locale = new Locale ();
        locale.language_code = take_string (&language_p);
        locale.territory_code = take_string (&country_p);
        string? codeset = take_string (&codeset_p);
        string? modifier = take_string (&modifier_p);

        locale.id = construct_language_name (locale.language_code, locale.territory_code, null, modifier);
        locale.name = construct_language_name (locale.language_code, locale.territory_code, codeset, modifier);

        if (!language_has_translations (locale.name) &&
            !language_has_translations (locale.id) &&
            !language_has_translations (locale.language_code)) {
            C.debug ("Ignoring '%s' as a locale, since it lacks translations", locale.name);
            return false;
        }

        unowned Locale? old_locale = available_locales_map.lookup (locale.id);
        if (old_locale != null && old_locale.name.length > locale.name.length)
            return false;

        string id = locale.id;
        available_locales_map.replace ((owned) id, (owned) locale);

        return true;
    }

    private bool collect_locales_from_directory () {
        var names = new GLib.List<string> ();
        bool found = false;

        try {
            var dir = GLib.Dir.open (LIB_LOCALE_DIR);
            unowned string? name;

            while ((name = dir.read_name ()) != null) {
                if (GLib.FileUtils.test (GLib.Path.build_filename (LIB_LOCALE_DIR, name), GLib.FileTest.IS_DIR))
                    names.prepend (name);
            }
        } catch (GLib.FileError e) {
            return false;
        }

        names.sort ((a, b) => a.collate (b));
        foreach (unowned string name in names) {
            if (add_locale (name))
                found = true;
        }

        return found;
    }

    private bool collect_locales_from_localebin () {
        string output;
        bool found = false;

        try {
            GLib.Process.spawn_sync (null, { "locale", "-a" }, null,
                                     GLib.SpawnFlags.SEARCH_PATH | GLib.SpawnFlags.STDERR_TO_DEV_NULL,
                                     null, out output);
        } catch (GLib.SpawnError e) {
            return false;
        }

        foreach (unowned string line in output.split ("\n")) {
            if (line != "" && add_locale (line))
                found = true;
        }

        return found;
    }

    private void count_languages_and_territories () {
        language_count_map = new GLib.HashTable<string, int> (str_hash, str_equal);
        territory_count_map = new GLib.HashTable<string, int> (str_hash, str_equal);

        available_locales_map.foreach ((id, locale) => {
            if (locale.language_code != null)
                language_count_map.insert (locale.language_code, language_count_map.lookup (locale.language_code) + 1);
            if (locale.territory_code != null)
                territory_count_map.insert (locale.territory_code, territory_count_map.lookup (locale.territory_code) + 1);
        });
    }

    private void collect_locales () {
        if (available_locales_map == null)
            available_locales_map = new GLib.HashTable<string, Locale> (str_hash, str_equal);

        bool found_localebin = collect_locales_from_localebin ();
        bool found_dir = collect_locales_from_directory ();

        if (!(found_localebin || found_dir)) {
            C.warning ("Could not read list of available locales from libc, " +
                       "guessing possible locales from available translations, " +
                       "but list may be incomplete!");
        }

        count_languages_and_territories ();
    }

    private bool is_unique_language (string language) {
        if (language_count_map == null)
            collect_locales ();

        return language_count_map.lookup (language) == 1;
    }

    private bool is_unique_territory (string territory) {
        if (territory_count_map == null)
            collect_locales ();

        return territory_count_map.lookup (territory) == 1;
    }

    private bool is_fallback_language (string code) {
        return code == "C" || code == "POSIX";
    }

    private unowned string? get_language (string code) {
        if (is_fallback_language (code))
            return "Unspecified";

        if (code.length != 2 && code.length != 3)
            return null;

        return languages_map.lookup (code);
    }

    /* Some entries in iso codes have multiple values, separated by semicolons. Arbitrarily pick the first one. */
    private string first_item_in_semicolon_list (string list) {
        int end = list.index_of ("; ");

        return end < 0 ? list : list.substring (0, end);
    }

    private string capitalize (string str) {
        unichar c = str.get_char (0);
        int next = 0;
        unichar unused;

        str.get_next_char (ref next, out unused);

        return c.totitle ().to_string () + str.substring (next);
    }

    private string? get_translated_language (string code, string? locale) {
        unowned string? language = get_language (code);
        if (language == null)
            return null;

        void* loc = null;
        void* old_locale = null;
        if (locale != null) {
            loc = new_locale (MESSAGES_MASK, locale, null);
            if (loc == null)
                return null;
            old_locale = use_locale (loc);
        }

        string name;
        if (is_fallback_language (code))
            name = _("Unspecified");
        else
            name = capitalize (first_item_in_semicolon_list (libintl_dgettext ("iso_639", language)));

        if (locale != null) {
            use_locale (old_locale);
            free_locale (loc);
        }

        return name;
    }

    private string? get_translated_territory (string code, string? locale) {
        if (code.length != 2 && code.length != 3)
            return null;

        unowned string? territory = territories_map.lookup (code);
        if (territory == null)
            return null;

        void* loc = null;
        void* old_locale = null;
        if (locale != null) {
            loc = new_locale (MESSAGES_MASK, locale, null);
            if (loc == null)
                return null;
            old_locale = use_locale (loc);
        }

        string name = capitalize (first_item_in_semicolon_list (libintl_dgettext ("iso_3166", territory)));

        if (locale != null) {
            use_locale (old_locale);
            free_locale (loc);
        }

        return name;
    }

    private void languages_parse_start_tag (GLib.MarkupParseContext context,
                                            string element_name,
                                            [CCode (array_length = false, array_null_terminated = true)] string[] attribute_names,
                                            [CCode (array_length = false, array_null_terminated = true)] string[] attribute_values) throws GLib.MarkupError {
        if (element_name != "iso_639_entry" && element_name != "iso_639_3_entry")
            return;

        unowned string? code = null;
        unowned string? code_long_b = null;
        unowned string? code_long_t = null;
        unowned string? code_id = null;
        unowned string? name = null;

        for (int i = 0; ((char**) attribute_names)[i] != null; i++) {
            unowned string attribute = attribute_names[i];
            unowned string value = attribute_values[i];

            if (attribute == "name") {
                name = value;
                continue;
            }

            /* skip if empty */
            if (value == "")
                continue;

            if (attribute == "iso_639_1_code") {
                if (value.length != 2)
                    return;
                code = value;
            } else if (attribute == "iso_639_2B_code") {
                if (value.length != 3)
                    return;
                code_long_b = value;
            } else if (attribute == "iso_639_2T_code") {
                if (value.length != 3)
                    return;
                code_long_t = value;
            } else if (attribute == "id") {
                if (value.length != 2 && value.length != 3)
                    return;
                code_id = value;
            }
        }

        if (name == null)
            return;

        if (code != null)
            languages_map.replace (code, name);
        if (code_long_b != null)
            languages_map.replace (code_long_b, name);
        if (code_long_t != null)
            languages_map.replace (code_long_t, name);
        if (code_id != null)
            languages_map.replace (code_id, name);
    }

    private void territories_parse_start_tag (GLib.MarkupParseContext context,
                                              string element_name,
                                              [CCode (array_length = false, array_null_terminated = true)] string[] attribute_names,
                                              [CCode (array_length = false, array_null_terminated = true)] string[] attribute_values) throws GLib.MarkupError {
        if (element_name != "iso_3166_entry")
            return;

        unowned string? alpha_2 = null;
        unowned string? alpha_3 = null;
        unowned string? numeric = null;
        unowned string? common_name = null;
        unowned string? name = null;

        for (int i = 0; ((char**) attribute_names)[i] != null; i++) {
            unowned string attribute = attribute_names[i];
            unowned string value = attribute_values[i];

            if (attribute == "name") {
                name = value;
                continue;
            }

            /* skip if empty */
            if (value == "")
                continue;

            if (attribute == "alpha_2_code") {
                if (value.length != 2)
                    return;
                alpha_2 = value;
            } else if (attribute == "alpha_3_code") {
                if (value.length != 3)
                    return;
                alpha_3 = value;
            } else if (attribute == "numeric_code") {
                if (value.length != 3)
                    return;
                numeric = value;
            } else if (attribute == "common_name") {
                common_name = value;
            }
        }

        if (common_name != null)
            name = common_name;

        if (name == null)
            return;

        if (alpha_2 != null)
            territories_map.replace (alpha_2, name);
        if (alpha_3 != null)
            territories_map.replace (alpha_3, name);
        if (numeric != null)
            territories_map.replace (numeric, name);
    }

    /* Reads one of the iso-codes XML files into the map its parser fills */
    private void load_iso_codes (string variant, GLib.MarkupParser parser) {
        GLib.Intl.bindtextdomain (variant, ISO_CODES_PREFIX + "/share/locale");
        GLib.Intl.bind_textdomain_codeset (variant, "UTF-8");

        string filename = ISO_CODES_PREFIX + "/share/xml/iso-codes/" + variant + ".xml";
        string contents;
        size_t length;

        try {
            GLib.FileUtils.get_contents (filename, out contents, out length);
        } catch (GLib.FileError e) {
            C.warning ("Failed to load '%s': %s", filename, e.message);
            return;
        }

        try {
            var context = new GLib.MarkupParseContext (parser, 0, null, null);
            context.parse (contents, (ssize_t) length);
        } catch (GLib.MarkupError e) {
            C.warning ("Failed to parse '%s': %s", filename, e.message);
        }
    }

    private void languages_init () {
        if (languages_map != null)
            return;

        languages_map = new GLib.HashTable<string, string> (str_hash, str_equal);

        GLib.MarkupParser parser = {};
        parser.start_element = languages_parse_start_tag;
        load_iso_codes ("iso_639", parser);
        load_iso_codes ("iso_639_3", parser);
    }

    private void territories_init () {
        if (territories_map != null)
            return;

        territories_map = new GLib.HashTable<string, string> (str_hash, str_equal);

        GLib.MarkupParser parser = {};
        parser.start_element = territories_parse_start_tag;
        load_iso_codes ("iso_3166", parser);
    }

    /* The description of the language of locale, translated for the translation locale if given */
    public string? get_language_from_locale (string locale, string? translation) {
        return_val_if_fail (locale != "", null);

        languages_init ();
        territories_init ();

        string? language_code;
        string? territory_code;
        string? codeset;
        split_locale (locale, out language_code, out territory_code, out codeset);

        if (language_code == null)
            return null;

        string? description = get_translated_language (language_code, translation);
        if (description == null || is_unique_language (language_code))
            return description;

        if (territory_code != null) {
            string? territory = get_translated_territory (territory_code, translation);
            if (territory != null)
                description += " (%s)".printf (territory);
        }

        string? locale_codeset;
        bool is_utf8 = true;
        get_codeset_details (locale, out locale_codeset, ref is_utf8);
        if (codeset == null)
            codeset = locale_codeset;

        if (!is_utf8 && codeset != null)
            description += " [%s]".printf (codeset);

        return description == "" ? null : description;
    }

    /* The description of the country of locale, translated for the translation locale if given */
    public string? get_country_from_locale (string locale, string? translation) {
        return_val_if_fail (locale != "", null);

        languages_init ();
        territories_init ();

        string? language_code;
        string? territory_code;
        string? codeset;
        split_locale (locale, out language_code, out territory_code, out codeset);

        if (territory_code == null)
            return null;

        string description = get_translated_territory (territory_code, translation) ?? "";

        if (!is_unique_territory (territory_code)) {
            string? language = null;
            if (language_code != null)
                language = get_translated_language (language_code, translation);
            if (language != null)
                description += " (%s)".printf (language);

            string? translation_codeset;
            bool is_utf8 = true;
            get_codeset_details (translation, out translation_codeset, ref is_utf8);
            if (codeset == null)
                codeset = translation_codeset;

            if (!is_utf8 && codeset != null)
                description += " [%s]".printf (codeset);
        }

        return description == "" ? null : description;
    }

    /* All the available locales that have translations */
    [CCode (array_length = false, array_null_terminated = true)]
    public string[] get_all_locales () {
        if (available_locales_map == null)
            collect_locales ();

        string[] locales = {};
        available_locales_map.foreach ((id, locale) => {
            locales += locale.name;
        });

        return locales;
    }

    /* The name of the language with ISO 639 code, translated for the translation locale if given */
    public string? get_language_from_code (string code, string? translation) {
        languages_init ();

        return get_translated_language (code, translation);
    }

    /* The name of the country with ISO 3166 code, translated for the translation locale if given */
    public string? get_country_from_code (string code, string? translation) {
        territories_init ();

        return get_translated_territory (code, translation);
    }
}
