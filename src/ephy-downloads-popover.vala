/* -*- Mode: C; tab-width: 2; indent-tabs-mode: nil; c-basic-offset: 2 -*- */
/*
 *  Copyright © 2015 Igalia S.L.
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

public sealed class DownloadsPopover : Gtk.Popover {
    private unowned Gtk.ListBox downloads_box;
    private unowned Gtk.Button clear_button;
    private ulong download_removed_id;

    class construct {
        set_template_from_resource ("/com/oculusdesktop/web/gtk/downloads-popover.ui");

        bind_template_child_full ("downloads_box", false, 0);
        bind_template_child_full ("clear_button", false, 0);

        /* The template connects these swapped: the popover comes first */
        bind_template_callback_full ("download_box_row_activated_cb", (GLib.Callback) download_box_row_activated_cb);
        bind_template_callback_full ("clear_button_clicked_cb", (GLib.Callback) clear_button_clicked_cb);
    }

    construct {
        unowned Ephy.DownloadsManager manager = Ephy.EmbedShell.get_default ().get_downloads_manager ();

        init_template ();
        downloads_box = (Gtk.ListBox) get_template_child (typeof (DownloadsPopover), "downloads_box");
        clear_button = (Gtk.Button) get_template_child (typeof (DownloadsPopover), "clear_button");

        foreach (unowned Ephy.Download download in manager.get_downloads ()) {
            download.completed.connect (download_completed_cb);
            download.error.connect (download_failed_cb);
            prepend_row (download);
        }

        manager.download_added.connect (download_added_cb);
        download_removed_id = manager.download_removed.connect (download_removed_cb);

        clear_button.set_sensitive (!manager.has_active_downloads ());
    }

    /* C gets the floating reference from create(); this keeps Vala's implicit constructor off its name */
    [CCode (cname = "ephy_downloads_popover_new_unused")]
    private DownloadsPopover () {
    }

    [CCode (cname = "ephy_downloads_popover_new")]
    public static unowned Gtk.Widget create () {
        return (Gtk.Widget) DialogsC.object_new (typeof (DownloadsPopover), null);
    }

    private void prepend_row (Ephy.Download download) {
        var row = new Gtk.ListBoxRow ();

        downloads_box.prepend (row);
        row.set_child (new Ephy.DownloadWidget (download));
    }

    private static void download_box_row_activated_cb (DownloadsPopover self, Gtk.ListBoxRow row) {
        unowned Ephy.Download download = ((Ephy.DownloadWidget) row.get_child ()).download;

        if (!download.succeeded ())
            return;

        download.do_download_action (Ephy.DownloadActionType.OPEN);

        self.popdown ();
    }

    private void download_completed_cb () {
        clear_button.set_sensitive (true);
    }

    private void download_failed_cb (void* error) {
        GLib.Error* e = (GLib.Error*) error;

        if (!e->matches (DialogsC.DOWNLOAD_ERROR, DialogsC.DOWNLOAD_ERROR_CANCELLED_BY_USER))
            clear_button.set_sensitive (true);
    }

    private void download_added_cb (Ephy.Download download) {
        var row = new Gtk.ListBoxRow ();

        downloads_box.prepend (row);

        var widget = new Ephy.DownloadWidget (download);
        download.completed.connect (download_completed_cb);
        download.error.connect (download_failed_cb);
        row.set_child (widget);
    }

    private void download_removed_cb (Ephy.Download download) {
        unowned Gtk.ListBoxRow? row;
        int i = 0;

        /* Hide the popover before removing the last download widget so it "crumples"
         * more smoothly */
        if (downloads_box.get_row_at_index (2) == null)
            set_visible (false);

        while ((row = downloads_box.get_row_at_index (i++)) != null) {
            unowned Gtk.Widget widget = row.get_child ();
            if (!(widget is Ephy.DownloadWidget))
                continue;

            if (((Ephy.DownloadWidget) widget).download == download) {
                downloads_box.remove (row);
                break;
            }
        }

        unowned Ephy.DownloadsManager manager = Ephy.EmbedShell.get_default ().get_downloads_manager ();
        clear_button.set_sensitive (!manager.has_active_downloads ());
    }

    private static void clear_button_clicked_cb (DownloadsPopover self) {
        unowned Gtk.ListBoxRow? row;
        int i = 0;

        self.set_visible (false);

        unowned Ephy.DownloadsManager manager = Ephy.EmbedShell.get_default ().get_downloads_manager ();
        GLib.SignalHandler.block (manager, self.download_removed_id);

        while ((row = self.downloads_box.get_row_at_index (i)) != null) {
            unowned Ephy.Download download = ((Ephy.DownloadWidget) row.get_child ()).download;

            if (download.is_active ()) {
                i++;
            } else {
                manager.remove_download (download);
                self.downloads_box.remove (row);
            }
        }
        self.clear_button.set_sensitive (false);

        GLib.SignalHandler.unblock (manager, self.download_removed_id);
    }
}

}
