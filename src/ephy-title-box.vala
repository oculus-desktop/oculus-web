/*
 *  Copyright © 2013, 2014 Yosef Or Boczko <yoseforb@gnome.org>
 *  Copyright © 2016 Igalia S.L.
 *
 *  This file is part of Epiphany. GPL-3.0-or-later.
 */

namespace Ephy {
    /* The title widget of web applications */
    public sealed class TitleBox : Adw.Bin, Ephy.TitleWidget {
        private unowned Gtk.MenuButton security_button;
        private unowned Gtk.Label title_label;
        private unowned Gtk.Label subtitle;
        private Ephy.SecurityLevel _security_level;

        [CCode (notify = false)]
        public string? address {
            get {
                return subtitle.get_text ();
            }
            set {
                if (value != null && value != "")
                    subtitle.set_text (value);
            }
        }

        [CCode (notify = false)]
        public Ephy.SecurityLevel security_level {
            get {
                return _security_level;
            }
            set {
                unowned string? icon_name = Ephy.security_level_to_icon_name (value);

                security_button.set_icon_name (icon_name);
                security_button.set_visible (icon_name != null);

                _security_level = value;
            }
        }

        class construct {
            set_template_from_resource ("/com/oculusdesktop/web/gtk/title-box.ui");

            bind_template_child_full ("title", false, 0);
            bind_template_child_full ("security_button", false, 0);
            bind_template_child_full ("subtitle", false, 0);

            bind_template_callback_full ("get_application_name_cb", (GLib.Callback) get_application_name_cb);
        }

        construct {
            init_template ();

            title_label = (Gtk.Label) get_template_child (typeof (TitleBox), "title");
            security_button = (Gtk.MenuButton) get_template_child (typeof (TitleBox), "security_button");
            subtitle = (Gtk.Label) get_template_child (typeof (TitleBox), "subtitle");
        }

        /* For the template's title: GtkBuilder frees what a closure returns, so it must be a copy */
        private static string? get_application_name_cb (GLib.Object object) {
            return GLib.Environment.get_application_name ();
        }

        public void reset (string? title, string? address) {
            title_label.set_text (title);
            this.address = address;
        }
    }
}
