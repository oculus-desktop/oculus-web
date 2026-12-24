/* -*- Mode: C; tab-width: 2; indent-tabs-mode: nil; c-basic-offset: 2 -*- */
/*
 *  Copyright 2026 Red Hat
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

public sealed class HistoryDialogRow : Adw.ActionRow {
    public string url { get; construct; }
    public string date { get; construct; }

    private unowned Gtk.Image icon;
    private unowned Gtk.CheckButton check_button;
    private unowned Gtk.Button copy_url_button;
    private GLib.Cancellable? cancellable;

    class construct {
        set_template_from_resource ("/com/oculusdesktop/web/gtk/history-dialog-row.ui");

        bind_template_child_full ("icon", false, 0);
        bind_template_child_full ("check_button", false, 0);
        bind_template_child_full ("date_label", false, 0);
        bind_template_child_full ("copy_url_button", false, 0);
    }

    construct {
        init_template ();
        icon = (Gtk.Image) get_template_child (typeof (HistoryDialogRow), "icon");
        check_button = (Gtk.CheckButton) get_template_child (typeof (HistoryDialogRow), "check_button");
        copy_url_button = (Gtk.Button) get_template_child (typeof (HistoryDialogRow), "copy_url_button");
        cancellable = new GLib.Cancellable ();

        string? decoded_url = Ephy.uri_decode (url);
        if (decoded_url == null)
            decoded_url = url;

        set_subtitle (decoded_url);
        set_tooltip_text (decoded_url);

        unowned Ephy.EmbedShell shell = Ephy.EmbedShell.get_default ();
        load_favicon (shell.get_favicon_database (), url, cancellable, icon);

        check_button.set_sensitive (shell.mode != Ephy.EmbedShellMode.INCOGNITO);
    }

    public HistoryDialogRow (Ephy.HistoryURL url) {
        GLib.Object (url: url.url,
                     title: url.title,
                     date: Ephy.time_helpers_utf_friendly_time ((time_t) (url.last_visit_time / 1000000)));
    }

    public override void dispose () {
        if (cancellable != null) {
            cancellable.cancel ();
            cancellable = null;
        }

        base.dispose ();
    }

    /* Static, so that the pending request holds the image and not the row */
    private static void load_favicon (WebKit.FaviconDatabase database, string url, GLib.Cancellable cancellable, Gtk.Image icon) {
        database.get_favicon.begin (url, cancellable, (object, result) => {
            Gdk.Texture icon_texture;

            try {
                icon_texture = ((WebKit.FaviconDatabase) object).get_favicon.end (result);
            } catch (GLib.Error e) {
                return;
            }

            int scale = icon.get_scale_factor ();
            GLib.Icon? favicon = Ephy.favicon_get_from_texture_scaled (icon_texture, Defines.FAVICON_SIZE * scale, Defines.FAVICON_SIZE * scale);
            if (favicon != null)
                icon.set_from_gicon (favicon);
        });
    }

    public unowned Gtk.Widget get_check_button () {
        return check_button;
    }

    public unowned Gtk.Widget get_copy_url_button () {
        return copy_url_button;
    }

    /* Warning: this does not contain the same data as an EphyHistoryURL created by
     * the history service. It should be used for querying.
     */
    public Ephy.HistoryURL create_history_url () {
        return new Ephy.HistoryURL (url, get_title (), 0, 0, 0);
    }
}

}
