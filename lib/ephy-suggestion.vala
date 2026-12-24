/*
 *  Copyright © 2017 Igalia S.L.
 *  Copyright © 2018 Jan-Michael Brummer
 *
 *  This file is part of Epiphany. GPL-3.0-or-later.
 */

namespace Ephy {
    /* A row of the location entry's suggestions: the ID is the URI */
    public class Suggestion : Dzl.Suggestion {
        public string unescaped_title { get; construct; default = ""; }
        public bool is_completion { [CCode (cname = "ephy_suggestion_is_completion")] get; construct; default = false; }

        private Cairo.Surface? favicon;

        public Suggestion (string? title_markup, string? unescaped_title, string uri, bool is_completion) {
            Object (icon_name: "ephy-webpage-symbolic",
                    id: uri,
                    subtitle: GLib.Markup.escape_text (uri_decode (uri)),
                    title: title_markup,
                    unescaped_title: unescaped_title,
                    is_completion: is_completion);
        }

        public Suggestion.with_custom_subtitle (string? title_markup, string? unescaped_title, string? subtitle, string? uri) {
            Object (icon_name: "ephy-webpage-symbolic",
                    id: uri,
                    subtitle: subtitle,
                    title: title_markup,
                    unescaped_title: unescaped_title);
        }

        public Suggestion.without_subtitle (string? title_markup, string? unescaped_title, string? uri) {
            Object (icon_name: "ephy-webpage-symbolic",
                    id: uri,
                    title: title_markup,
                    unescaped_title: unescaped_title);
        }

        public unowned string? get_uri () {
            return id;
        }

        public unowned string? get_subtitle () {
            return subtitle;
        }

        /* Takes ownership of favicon */
        public void set_favicon (owned Cairo.Surface? favicon) {
            this.favicon = (owned) favicon;
            notify_property ("icon");
        }

        public void set_icon (string? icon_name) {
            this.icon_name = icon_name;
        }

        public void set_secondary_icon (string? icon_name) {
            secondary_icon_name = icon_name;
        }

        public override string? do_replace_typed_text (string typed_text) {
            return id;
        }

        public override unowned Cairo.Surface? get_icon_surface (Gtk.Widget? widget) {
            return favicon;
        }
    }
}
