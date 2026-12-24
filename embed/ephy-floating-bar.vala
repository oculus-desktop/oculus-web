/* Copied from Nautilus for use in Epiphany - Floating status bar.
 *
 * Copyright (C) 2011 Red Hat Inc.
 * Copyright (C) 2018 Igalia S.L.
 *
 * This library is free software; you can redistribute it and/or
 * modify it under the terms of the GNU Library General Public
 * License as published by the Free Software Foundation; either
 * version 2 of the License, or (at your option) any later version.
 *
 * This library is distributed in the hope that it will be useful,
 * but WITHOUT ANY WARRANTY; without even the implied warranty of
 * MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the GNU
 * Library General Public License for more details.
 *
 * You should have received a copy of the GNU Library General Public
 * License along with this library; if not, see <http://www.gnu.org/licenses/>.
 *
 * Authors: Cosimo Cecchi <cosimoc@redhat.com>
 *
 */

public sealed class Ephy.FloatingBar : Gtk.Box {
    private string? label_text;
    private unowned Gtk.Label primary_label_widget;

    [CCode (notify = false)]
    public string? primary_label {
        set {
            if (GLib.strcmp (label_text, value) != 0) {
                label_text = value;

                primary_label_widget.set_label (value);

                notify_property ("primary-label");
            }
        }
    }

    public FloatingBar () {
        GLib.Object ();
    }

    construct {
        var label = new Gtk.Label (null);
        label.set_ellipsize (Pango.EllipsizeMode.MIDDLE);
        label.set_single_line_mode (true);
        append (label);
        primary_label_widget = label;

        set_can_target (false);
        add_css_class ("floating-bar");
        add_css_class ("card");
    }
}
