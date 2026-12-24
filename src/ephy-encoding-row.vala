/* -*- Mode: C; tab-width: 2; indent-tabs-mode: nil; c-basic-offset: 2 -*- */
/*
 *  Copyright © 2015 Arnaud Bonatti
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

public sealed class EncodingRow : Gtk.Box {
    public Ephy.Encoding encoding { get; construct; }

    private unowned Gtk.Label encoding_label;
    private unowned Gtk.Image selected_image;

    class construct {
        set_template_from_resource ("/com/oculusdesktop/web/gtk/encoding-row.ui");

        bind_template_child_full ("encoding_label", false, 0);
        bind_template_child_full ("selected_image", false, 0);
    }

    construct {
        init_template ();
        encoding_label = (Gtk.Label) get_template_child (typeof (EncodingRow), "encoding_label");
        selected_image = (Gtk.Image) get_template_child (typeof (EncodingRow), "selected_image");

        encoding_label.set_text (encoding.title_elided);
    }

    public EncodingRow (Ephy.Encoding encoding) {
        GLib.Object (encoding: encoding);
    }

    public void set_selected (bool selected) {
        selected_image.set_visible (selected);
    }
}

}
