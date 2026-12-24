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

[CCode (cprefix = "LG_", has_type_id = false)]
public enum LanguageGroup {
    NONE = 0,
    ARABIC = 1 << 0,
    BALTIC = 1 << 1,
    CAUCASIAN = 1 << 2,
    C_EUROPEAN = 1 << 3,
    CHINESE_TRAD = 1 << 4,
    CHINESE_SIMP = 1 << 5,
    CYRILLIC = 1 << 6,
    GREEK = 1 << 7,
    HEBREW = 1 << 8,
    INDIAN = 1 << 9,
    JAPANESE = 1 << 10,
    KOREAN = 1 << 12,
    NORDIC = 1 << 13,
    PERSIAN = 1 << 14,
    SE_EUROPEAN = 1 << 15,
    THAI = 1 << 16,
    TURKISH = 1 << 17,
    UKRAINIAN = 1 << 18,
    UNICODE = 1 << 19,
    VIETNAMESE = 1 << 20,
    WESTERN = 1 << 21,
    ALL = 0x3fffff
}

public sealed class Encoding : GLib.Object {
    private string? _title;

    public string? title {
        get { return _title; }
        set {
            _title = value;

            /* Copied from egg-toolbar-editor.c */
            var elided = elide_underscores (value);
            title_elided = elided;
            collation_key = elided.normalize (-1, GLib.NormalizeMode.DEFAULT).collate_key ();
        }
    }

    public string? title_elided { get; set; default = ""; }
    public string? collation_key { get; set; default = ""; }
    public string? encoding { get; set; default = ""; }
    public int language_groups { get; set; }

    public Encoding (string? encoding, string? title, int language_groups) {
        GLib.Object (encoding: encoding, title: title, language_groups: language_groups);
    }

    private static string elide_underscores (string? original) {
        var result = new GLib.StringBuilder ();
        bool last_underscore = false;

        for (char* p = (char*) original; p != null && *p != '\0'; p++) {
            if (!last_underscore && *p == '_') {
                last_underscore = true;
            } else {
                last_underscore = false;
                result.append_c (*p);
            }
        }

        return result.str;
    }
}

}
