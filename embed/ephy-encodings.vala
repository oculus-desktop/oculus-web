/*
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

public sealed class Encodings : GLib.Object {
    private const int RECENT_MAX = 4;

    private struct Entry {
        public unowned string title;
        public unowned string code;
        public int groups;
    }

    /*
     * Translatable encodings titles.
     * NOTE: if you add/remove/change encodings, please also update the
     * schema in epiphany.schemas.in
     */
    private const Entry[] ENCODING_ENTRIES = {
        { N_("Arabic (_IBM-864)"), "IBM864", Ephy.LanguageGroup.ARABIC },
        { N_("Arabic (ISO-_8859-6)"), "ISO-8859-6", Ephy.LanguageGroup.ARABIC },
        { N_("Arabic (_MacArabic)"), "x-mac-arabic", Ephy.LanguageGroup.ARABIC },
        { N_("Arabic (_Windows-1256)"), "windows-1256", Ephy.LanguageGroup.ARABIC },
        { N_("Baltic (_ISO-8859-13)"), "ISO-8859-13", Ephy.LanguageGroup.BALTIC },
        { N_("Baltic (I_SO-8859-4)"), "ISO-8859-4", Ephy.LanguageGroup.BALTIC },
        { N_("Baltic (_Windows-1257)"), "windows-1257", Ephy.LanguageGroup.BALTIC },
        { N_("_Armenian (ARMSCII-8)"), "armscii-8", Ephy.LanguageGroup.CAUCASIAN },
        { N_("_Georgian (GEOSTD8)"), "geostd8", Ephy.LanguageGroup.CAUCASIAN },
        { N_("Central European (_IBM-852)"), "IBM852", Ephy.LanguageGroup.C_EUROPEAN },
        { N_("Central European (I_SO-8859-2)"), "ISO-8859-2", Ephy.LanguageGroup.C_EUROPEAN },
        { N_("Central European (_MacCE)"), "x-mac-ce", Ephy.LanguageGroup.C_EUROPEAN },
        { N_("Central European (_Windows-1250)"), "windows-1250", Ephy.LanguageGroup.C_EUROPEAN },
        { N_("Chinese Simplified (_GB18030)"), "gb18030", Ephy.LanguageGroup.CHINESE_SIMP },
        { N_("Chinese Simplified (G_B2312)"), "GB2312", Ephy.LanguageGroup.CHINESE_SIMP },
        { N_("Chinese Simplified (GB_K)"), "x-gbk", Ephy.LanguageGroup.CHINESE_SIMP },
        { N_("Chinese Simplified (_HZ)"), "HZ-GB-2312", Ephy.LanguageGroup.CHINESE_SIMP },
        { N_("Chinese Simplified (_ISO-2022-CN)"), "ISO-2022-CN", Ephy.LanguageGroup.CHINESE_SIMP },
        { N_("Chinese Traditional (Big_5)"), "Big5", Ephy.LanguageGroup.CHINESE_TRAD },
        { N_("Chinese Traditional (Big5-HK_SCS)"), "Big5-HKSCS", Ephy.LanguageGroup.CHINESE_TRAD },
        { N_("Chinese Traditional (_EUC-TW)"), "x-euc-tw", Ephy.LanguageGroup.CHINESE_TRAD },
        { N_("Cyrillic (_IBM-855)"), "IBM855", Ephy.LanguageGroup.CYRILLIC },
        { N_("Cyrillic (I_SO-8859-5)"), "ISO-8859-5", Ephy.LanguageGroup.CYRILLIC },
        { N_("Cyrillic (IS_O-IR-111)"), "ISO-IR-111", Ephy.LanguageGroup.CYRILLIC },
        { N_("Cyrillic (_KOI8-R)"), "KOI8-R", Ephy.LanguageGroup.CYRILLIC },
        { N_("Cyrillic (_MacCyrillic)"), "x-mac-cyrillic", Ephy.LanguageGroup.CYRILLIC },
        { N_("Cyrillic (_Windows-1251)"), "windows-1251", Ephy.LanguageGroup.CYRILLIC },
        { N_("Cyrillic/_Russian (IBM-866)"), "IBM866", Ephy.LanguageGroup.CYRILLIC },
        { N_("Greek (_ISO-8859-7)"), "ISO-8859-7", Ephy.LanguageGroup.GREEK },
        { N_("Greek (_MacGreek)"), "x-mac-greek", Ephy.LanguageGroup.GREEK },
        { N_("Greek (_Windows-1253)"), "windows-1253", Ephy.LanguageGroup.GREEK },
        { N_("Gujarati (_MacGujarati)"), "x-mac-gujarati", Ephy.LanguageGroup.INDIAN },
        { N_("Gurmukhi (Mac_Gurmukhi)"), "x-mac-gurmukhi", Ephy.LanguageGroup.INDIAN },
        { N_("Hindi (Mac_Devanagari)"), "x-mac-devanagari", Ephy.LanguageGroup.INDIAN },
        { N_("Hebrew (_IBM-862)"), "IBM862", Ephy.LanguageGroup.HEBREW },
        { N_("Hebrew (IS_O-8859-8-I)"), "ISO-8859-8-I", Ephy.LanguageGroup.HEBREW },
        { N_("Hebrew (_MacHebrew)"), "x-mac-hebrew", Ephy.LanguageGroup.HEBREW },
        { N_("Hebrew (_Windows-1255)"), "windows-1255", Ephy.LanguageGroup.HEBREW },
        { N_("_Visual Hebrew (ISO-8859-8)"), "ISO-8859-8", Ephy.LanguageGroup.HEBREW },
        { N_("Japanese (_EUC-JP)"), "EUC-JP", Ephy.LanguageGroup.JAPANESE },
        { N_("Japanese (_ISO-2022-JP)"), "ISO-2022-JP", Ephy.LanguageGroup.JAPANESE },
        { N_("Japanese (_Shift-JIS)"), "Shift_JIS", Ephy.LanguageGroup.JAPANESE },
        { N_("Korean (_EUC-KR)"), "EUC-KR", Ephy.LanguageGroup.KOREAN },
        { N_("Korean (_ISO-2022-KR)"), "ISO-2022-KR", Ephy.LanguageGroup.KOREAN },
        { N_("Korean (_JOHAB)"), "x-johab", Ephy.LanguageGroup.KOREAN },
        { N_("Korean (_UHC)"), "x-windows-949", Ephy.LanguageGroup.KOREAN },
        { N_("_Celtic (ISO-8859-14)"), "ISO-8859-14", Ephy.LanguageGroup.NORDIC },
        { N_("_Icelandic (MacIcelandic)"), "x-mac-icelandic", Ephy.LanguageGroup.NORDIC },
        { N_("_Nordic (ISO-8859-10)"), "ISO-8859-10", Ephy.LanguageGroup.NORDIC },
        { N_("_Persian (MacFarsi)"), "x-mac-farsi", Ephy.LanguageGroup.PERSIAN },
        { N_("Croatian (Mac_Croatian)"), "x-mac-croatian", Ephy.LanguageGroup.SE_EUROPEAN },
        { N_("_Romanian (MacRomanian)"), "x-mac-romanian", Ephy.LanguageGroup.SE_EUROPEAN },
        { N_("R_omanian (ISO-8859-16)"), "ISO-8859-16", Ephy.LanguageGroup.SE_EUROPEAN },
        { N_("South _European (ISO-8859-3)"), "ISO-8859-3", Ephy.LanguageGroup.SE_EUROPEAN },
        { N_("Thai (TIS-_620)"), "TIS-620", Ephy.LanguageGroup.THAI },
        { N_("Thai (IS_O-8859-11)"), "iso-8859-11", Ephy.LanguageGroup.THAI },
        { N_("_Thai (Windows-874)"), "windows-874", Ephy.LanguageGroup.THAI },
        { N_("Turkish (_IBM-857)"), "IBM857", Ephy.LanguageGroup.TURKISH },
        { N_("Turkish (I_SO-8859-9)"), "ISO-8859-9", Ephy.LanguageGroup.TURKISH },
        { N_("Turkish (_MacTurkish)"), "x-mac-turkish", Ephy.LanguageGroup.TURKISH },
        { N_("Turkish (_Windows-1254)"), "windows-1254", Ephy.LanguageGroup.TURKISH },
        { N_("Unicode (UTF-_8)"), "UTF-8", Ephy.LanguageGroup.UNICODE },
        { N_("Cyrillic/Ukrainian (_KOI8-U)"), "KOI8-U", Ephy.LanguageGroup.UKRAINIAN },
        { N_("Cyrillic/Ukrainian (Mac_Ukrainian)"), "x-mac-ukrainian", Ephy.LanguageGroup.UKRAINIAN },
        { N_("Vietnamese (_TCVN)"), "x-viet-tcvn5712", Ephy.LanguageGroup.VIETNAMESE },
        { N_("Vietnamese (_VISCII)"), "VISCII", Ephy.LanguageGroup.VIETNAMESE },
        { N_("Vietnamese (V_PS)"), "x-viet-vps", Ephy.LanguageGroup.VIETNAMESE },
        { N_("Vietnamese (_Windows-1258)"), "windows-1258", Ephy.LanguageGroup.VIETNAMESE },
        { N_("Western (_IBM-850)"), "IBM850", Ephy.LanguageGroup.WESTERN },
        { N_("Western (_ISO-8859-1)"), "ISO-8859-1", Ephy.LanguageGroup.WESTERN },
        { N_("Western (IS_O-8859-15)"), "ISO-8859-15", Ephy.LanguageGroup.WESTERN },
        { N_("Western (_MacRoman)"), "x-mac-roman", Ephy.LanguageGroup.WESTERN },
        { N_("Western (_Windows-1252)"), "windows-1252", Ephy.LanguageGroup.WESTERN },
        /* The following encodings are so rarely used that we don't want to
         * pollute the "related" part of the encodings menu with them, so we
         * set the language group to 0 here.
         */
        { N_("English (_US-ASCII)"), "us-ascii", 0 },
        { N_("Unicode (UTF-_16 BE)"), "UTF-16BE", 0 },
        { N_("Unicode (UTF-1_6 LE)"), "UTF-16LE", 0 },
        { N_("Unicode (UTF-_32 BE)"), "UTF-32BE", 0 },
        { N_("Unicode (UTF-3_2 LE)"), "UTF-32LE", 0 }
    };

    private GLib.HashTable<string, Ephy.Encoding> hash;
    private GLib.SList<string> recent;

    ~Encodings () {
        C.debug ("[ ephy-encodings.vala ] EphyEncodings finalised");
    }

    /* Emitted when a new encoding is received */
    public signal void encoding_added (GLib.Object encoding);

    construct {
        C.debug ("[ ephy-encodings.vala ] EphyEncodings initializing");

        hash = new GLib.HashTable<string, Ephy.Encoding> (GLib.str_hash, GLib.str_equal);

        /* Fill the db. */
        foreach (unowned var entry in ENCODING_ENTRIES)
            add_encoding (_(entry.title), entry.code, entry.groups);

        /* Get the list of recently used encodings. */
        var list = Ephy.settings_get (Prefs.EPHY_PREFS_STATE_SCHEMA).get_strv (Prefs.EPHY_PREFS_STATE_RECENT_ENCODINGS);

        /* Make sure the list has no duplicates (GtkUIManager goes
         * crazy otherwise), and only valid entries.
         */
        foreach (unowned string item in list) {
            if (recent.find_custom (item, GLib.strcmp) == null &&
                recent.length () < RECENT_MAX &&
                get_encoding (item, false) != null)
                recent.prepend (item);
        }

        recent.reverse ();
    }

    private unowned Ephy.Encoding add_encoding (string title, string code, int groups) {
        var encoding = new Ephy.Encoding (code, title, groups);
        unowned Ephy.Encoding result = encoding;

        hash.insert (code, encoding);
        encoding_added (result);

        return result;
    }

    public unowned Ephy.Encoding? get_encoding (string code, bool add_if_not_found) {
        unowned Ephy.Encoding? encoding = hash.lookup (code);

        /* if it doesn't exist, add a node for it */
        if (encoding == null && add_if_not_found) {
            /* Translators: this is the title that an unknown encoding will
             * be displayed as.
             */
            encoding = add_encoding (_("Unknown (%s)").printf (code), code, 0);
        }

        return encoding;
    }

    public GLib.List<unowned Ephy.Encoding> get_encodings (Ephy.LanguageGroup group_mask) {
        var list = new GLib.List<unowned Ephy.Encoding> ();

        hash.foreach ((key, encoding) => {
            if ((encoding.language_groups & group_mask) != 0)
                list.prepend (encoding);
        });

        return (owned) list;
    }

    public GLib.List<unowned Ephy.Encoding> get_all () {
        var list = new GLib.List<unowned Ephy.Encoding> ();

        hash.foreach ((key, encoding) => { list.prepend (encoding); });

        return (owned) list;
    }

    public void add_recent (string code) {
        if (get_encoding (code, false) == null)
            return;

        /* Keep the list elements unique. */
        unowned GLib.SList<string>? element = recent.find_custom (code, GLib.strcmp);
        if (element != null)
            recent.delete_link (element);

        /* Add the new code upfront. */
        recent.prepend (code);

        /* Truncate the list if necessary; it's at most 1 element too much. */
        if (recent.length () > RECENT_MAX)
            recent.delete_link (recent.last ());

        var builder = new GLib.VariantBuilder (GLib.VariantType.STRING_ARRAY);
        foreach (unowned string item in recent)
            builder.add ("s", item);

        Ephy.settings_get (Prefs.EPHY_PREFS_STATE_SCHEMA).set_value (Prefs.EPHY_PREFS_STATE_RECENT_ENCODINGS, builder.end ());
    }

    public GLib.List<unowned Ephy.Encoding> get_recent () {
        var list = new GLib.List<unowned Ephy.Encoding> ();

        foreach (unowned string code in recent) {
            unowned Ephy.Encoding? encoding = get_encoding (code, false);
            assert (encoding != null);

            list.prepend (encoding);
        }

        return (owned) list;
    }
}

}
