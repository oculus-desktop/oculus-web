/*
 *  Copyright © 2000, 2003 Marco Pesenti Gritti
 *  Copyright © 2003, 2004 Christian Persch
 *
 *  This file is part of Epiphany. GPL-3.0-or-later.
 */

/* The arrays are GArrays of char*, owned by the caller. */

namespace Ephy {
    /* sanitise the languages list according to the rules for HTTP accept-language
     * in RFC 2616, Sect. 14.4
     */
    public void langs_sanitise (C.CharArray array) {
        /* if we have 'xy-ab' in list but not 'xy', append 'xy' */
        for (int i = 0; i < (int) array.len; i++) {
            bool found = false;
            unowned string lang1 = (string) ((char**) array.data)[i];

            int dash = lang1.index_of_char ('-');
            if (dash < 0)
                continue;

            for (int j = i + 1; j < (int) array.len; j++) {
                unowned string lang2 = (string) ((char**) array.data)[j];
                if (lang2.index_of_char ('-') < 0 && lang1.has_prefix (lang2))
                    found = true;
            }

            if (!found) {
                string prefix = lang1.substring (0, dash);
                C.array_append_val (array, (owned) prefix);
            }
        }

        /* uniquify */
        for (int i = 0; i < (int) array.len - 1; i++) {
            for (int j = (int) array.len - 1; j > i; j--) {
                unowned string lang1 = (string) ((char**) array.data)[i];
                char* lang2 = ((char**) array.data)[j];

                if (lang1 == (string) lang2) {
                    C.array_remove_index (array, j);
                    C.free (lang2);
                }
            }
        }

        /* move 'xy' code behind all 'xy-ab' codes */
        for (int i = (int) array.len - 2; i >= 0; i--) {
            for (int j = (int) array.len - 1; j > i; j--) {
                char* lang1 = ((char**) array.data)[i];
                unowned string lang2 = (string) ((char**) array.data)[j];

                if (((string) lang1).index_of_char ('-') < 0 &&
                    lang2.index_of_char ('-') >= 0 &&
                    lang2.has_prefix ((string) lang1)) {
                    C.array_insert_val (array, j + 1, lang1);
                    C.array_remove_index (array, i);
                    break;
                }
            }
        }
    }

    public void langs_append_languages (C.CharArray array) {
        unowned string[] languages = GLib.Intl.get_language_names ();

        foreach (unowned string language in languages) {
            if (language.index_of_char ('.') < 0 &&
                language.index_of_char ('@') < 0 &&
                language != "C") {
                /* change '_' to '-' */
                string lang = language.replace ("_", "-");
                C.array_append_val (array, (owned) lang);
            }
        }

        /* Fallback: add "en" if list is empty */
        if (array.len == 0) {
            string lang = "en".dup ();
            C.array_append_val (array, (owned) lang);
        }
    }

    [CCode (array_length = false, array_null_terminated = true)]
    public string[] langs_get_languages () {
        unowned C.CharArray array = C.array_new (true, false, (uint) sizeof (char*));

        langs_append_languages (array);
        langs_sanitise (array);

        return C.array_free_to_strv (array, false);
    }
}
