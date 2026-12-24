/*
 *  Copyright © 2000 Eazel, Inc.
 *  Copyright © 2002 Jorn Baayen
 *
 *  This file is part of Epiphany. GPL-3.0-or-later.
 *
 *  Authors: John Sullivan <sullivan@eazel.com>
 *           Jorn Baayen
 */

/* Following code is copied from Rhythmbox rb-cut-and-paste-code.c */

/* Cover for standard date-and-time-formatting routine strftime that returns
 * a newly-allocated string of the correct size.
 *
 * Besides the buffer management, there are two differences between this
 * and the library strftime:
 *
 *   1) The modifiers "-" and "_" between a "%" and a numeric directive
 *      are defined as for the GNU version of strftime. "-" means "do not
 *      pad the field" and "_" means "pad with spaces instead of zeroes".
 *   2) Non-ANSI extensions to strftime are flagged at runtime with a
 *      warning.
 */
[CCode (cname = "eel_strdup_strftime")]
public string? eel_strdup_strftime (string format, C.Tm* time_pieces) {
    /* Legal conversion specifiers, as specified in the C standard. */
    const string STANDARD_CHARACTERS = "aAbBcdHIjmMpSUwWxXyYZ";
    const string STANDARD_NUMERIC_CHARACTERS = "dHIjmMSUwWyY";
    const string SUS_EXTENDED_MODIFIERS = "EO";

    /* Format could be translated, and contain UTF-8 chars,
     * so convert to locale encoding which strftime uses */
    string? converted = C.locale_from_utf8 (format, -1);
    if (converted == null)
        converted = format;

    var str = new GLib.StringBuilder ();
    char* remainder = (char*) converted;

    /* Walk from % character to % character. */
    while (true) {
        char* percent = C.strchr (remainder, '%');
        if (percent == null) {
            str.append ((string) remainder);
            break;
        }
        str.append_len ((string) remainder, (ssize_t) (percent - remainder));

        /* Handle the "%" character. */
        remainder = percent + 1;
        bool strip_leading_zeros = false;
        bool turn_leading_zeros_to_spaces = false;
        if (*remainder == '-') {
            strip_leading_zeros = true;
            remainder++;
        } else if (*remainder == '_') {
            turn_leading_zeros_to_spaces = true;
            remainder++;
        } else if (*remainder == '%') {
            str.append_c ('%');
            remainder++;
            continue;
        } else if (*remainder == '\0') {
            C.warning ("Trailing %% passed to eel_strdup_strftime");
            str.append_c ('%');
            continue;
        }

        if (C.strchr ((char*) SUS_EXTENDED_MODIFIERS, *remainder) != null) {
            char modifier = *remainder;
            remainder++;

            if (*remainder == 0) {
                C.warning ("Unfinished %%%c modifier passed to eel_strdup_strftime", modifier);
                break;
            }
        }

        if (C.strchr ((char*) STANDARD_CHARACTERS, *remainder) == null)
            C.warning ("eel_strdup_strftime does not support non-standard escape code %%%c", *remainder);

        /* Convert code to strftime format. We have a fixed
         * limit here that each code can expand to a maximum
         * of 512 bytes, which is probably OK. There's no
         * limit on the total size of the result string.
         */
        char code[3];
        code[0] = '%';
        code[1] = *remainder;
        code[2] = '\0';

        char buffer[512];
        if (C.strftime ((char*) buffer, 512, (char*) code, time_pieces) == 0) {
            /* We could put a warning here, but there's no
             * way to tell a successful conversion to
             * empty string from a failure.
             */
            buffer[0] = '\0';
        }

        /* Strip leading zeros if requested. */
        char* piece = (char*) buffer;
        if (strip_leading_zeros || turn_leading_zeros_to_spaces) {
            if (C.strchr ((char*) STANDARD_NUMERIC_CHARACTERS, *remainder) == null) {
                C.warning ("eel_strdup_strftime does not support modifier for non-numeric escape code %%%c%c",
                           remainder[-1], *remainder);
            }
            if (*piece == '0') {
                do {
                    piece++;
                } while (*piece == '0');
                if (!(*piece).isdigit ())
                    piece--;
            }
            if (turn_leading_zeros_to_spaces) {
                C.memset ((char*) buffer, ' ', (size_t) (piece - (char*) buffer));
                piece = (char*) buffer;
            }
        }
        remainder++;

        /* Add this piece. */
        str.append ((string) piece);
    }

    /* Convert the string back into utf-8. */
    try {
        return C.locale_to_utf8 (str.str, -1);
    } catch (GLib.Error e) {
        return null;
    }
}

namespace Ephy {
    private bool same_day (C.Tm a, C.Tm b) {
        return a.tm_mday == b.tm_mday && a.tm_mon == b.tm_mon && a.tm_year == b.tm_year;
    }

    /* Based on evolution/mail/message-list.c:filter_date() */
    public string? time_helpers_utf_friendly_time (time_t date) {
        unowned string? format = null;
        bool done = false;

        var settings = settings_get ("org.gnome.desktop.interface");
        bool use_24 = settings.get_enum ("clock-format") == C.G_DESKTOP_CLOCK_FORMAT_24H;

        time_t nowdate = time_t ();

        if (date == 0)
            return null;

        C.Tm then_, now, yesterday;
        C.localtime_r (ref date, out then_);
        C.localtime_r (ref nowdate, out now);

        if (same_day (then_, now)) {
            if (!use_24) {
                /* Translators: "friendly time" string for the current day, strftime format. like "Today 12∶34 am" */
                format = _("Today %I∶%M %p");
            } else {
                /* Translators: "friendly time" string for the current day, strftime format. like "Today 15∶34" */
                format = _("Today %H∶%M");
            }
            done = true;
        }

        if (!done) {
            time_t yesdate = nowdate - 60 * 60 * 24;
            C.localtime_r (ref yesdate, out yesterday);
            if (same_day (then_, yesterday)) {
                if (!use_24) {
                    /* Translators: "friendly time" string for the previous day,
                     * strftime format. e.g. "Yesterday 12∶34 am"
                     */
                    format = _("Yesterday %I∶%M %p");
                } else {
                    /* Translators: "friendly time" string for the previous day,
                     * strftime format. e.g. "Yesterday 15∶34"
                     */
                    format = _("Yesterday %H∶%M");
                }
                done = true;
            }
        }

        if (!done) {
            for (int i = 2; i < 7; i++) {
                time_t yesdate = nowdate - 60 * 60 * 24 * i;
                C.localtime_r (ref yesdate, out yesterday);
                if (same_day (then_, yesterday)) {
                    if (!use_24) {
                        /* Translators: "friendly time" string for a day in the current week,
                         * strftime format. e.g. "Wed 12∶34 am"
                         */
                        format = _("%a %I∶%M %p");
                    } else {
                        /* Translators: "friendly time" string for a day in the current week,
                         * strftime format. e.g. "Wed 15∶34"
                         */
                        format = _("%a %H∶%M");
                    }
                    done = true;
                    break;
                }
            }
        }

        if (!done) {
            if (then_.tm_year == now.tm_year) {
                if (!use_24) {
                    /* Translators: "friendly time" string for a day in the current year,
                     * strftime format. e.g. "Feb 12 12∶34 am"
                     */
                    format = _("%b %d %I∶%M %p");
                } else {
                    /* Translators: "friendly time" string for a day in the current year,
                     * strftime format. e.g. "Feb 12 15∶34"
                     */
                    format = _("%b %d %H∶%M");
                }
            } else {
                /* Translators: "friendly time" string for a day in a different year,
                 * strftime format. e.g. "Feb 12 1997"
                 */
                format = _("%b %d %Y");
            }
        }

        string? str = null;
        if (format != null)
            str = eel_strdup_strftime (format, &then_);

        if (str == null) {
            /* impossible time or broken locale settings */
            str = _("Unknown");
        }

        return str;
    }
}
