/* -*- Mode: C; tab-width: 2; indent-tabs-mode: nil; c-basic-offset: 2 -*- */
/*
 *  Copyright © 2011, 2015 Igalia S.L.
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

public sealed class DownloadWidget : Adw.Bin {
    private Ephy.Download? _download;
    public Ephy.Download download {
        get { return _download; }
        construct { _download = value; }
    }

    private unowned Gtk.Label filename;
    private unowned Gtk.Label status;
    private unowned Gtk.Image icon;
    private unowned Gtk.ProgressBar progress;
    private unowned Gtk.Button action_button;

    private ulong progress_id;
    private ulong destination_id;
    private ulong completed_id;
    private ulong error_id;
    private ulong moved_id;
    private ulong content_type_id;

    class construct {
        set_template_from_resource ("/com/oculusdesktop/web/gtk/download-widget.ui");

        bind_template_child_full ("icon", false, 0);
        bind_template_child_full ("filename", false, 0);
        bind_template_child_full ("progress", false, 0);
        bind_template_child_full ("status", false, 0);
        bind_template_child_full ("action_button", false, 0);

        /* The template connects these swapped: the widget comes first */
        bind_template_callback_full ("widget_action_button_clicked_cb", (GLib.Callback) widget_action_button_clicked_cb);
        bind_template_callback_full ("download_drag_prepare", (GLib.Callback) download_drag_prepare);
    }

    construct {
        init_template ();
        icon = (Gtk.Image) get_template_child (typeof (DownloadWidget), "icon");
        filename = (Gtk.Label) get_template_child (typeof (DownloadWidget), "filename");
        progress = (Gtk.ProgressBar) get_template_child (typeof (DownloadWidget), "progress");
        status = (Gtk.Label) get_template_child (typeof (DownloadWidget), "status");
        action_button = (Gtk.Button) get_template_child (typeof (DownloadWidget), "action_button");

        update_download_icon ();
        update_download_destination ();

        GLib.Error? failure = null;
        if (_download.failed (&failure))
            update_status_label (_("Error downloading: %s").printf (failure.message));
        else if (_download.succeeded ())
            update_status_label (_("Finished"));
        else
            update_status_label (_("Starting…"));

        unowned string action_icon_name;
        if (_download.succeeded ())
            action_icon_name = "folder-open-symbolic";
        else if (_download.failed (null))
            action_icon_name = "list-remove-symbolic";
        else
            action_icon_name = "window-close-symbolic";

        action_button.set_icon_name (action_icon_name);

        unowned WebKit.Download wk = _download.get_webkit_download ();
        progress_id = wk.notify["estimated-progress"].connect (download_progress_cb);
        destination_id = wk.notify["destination"].connect (download_destination_changed_cb);
        completed_id = _download.completed.connect (download_finished_cb);
        error_id = _download.error.connect (download_failed_cb);
        moved_id = _download.moved.connect (download_moved_cb);
        content_type_id = _download.notify["content-type"].connect (download_content_type_changed_cb);
    }

    public DownloadWidget (Ephy.Download download) {
        GLib.Object (download: download);
    }

    public override void dispose () {
        C.debug ("EphyDownloadWidget %p dispose", this);

        if (_download != null) {
            disconnect_download ();
            _download = null;
        }

        base.dispose ();
    }

    private static void disconnect_handler (GLib.Object object, ref ulong id) {
        if (id != 0 && GLib.SignalHandler.is_connected (object, id))
            GLib.SignalHandler.disconnect (object, id);
        id = 0;
    }

    private void disconnect_download () {
        unowned WebKit.Download wk = _download.get_webkit_download ();

        disconnect_handler (wk, ref progress_id);
        disconnect_handler (wk, ref destination_id);
        disconnect_handler (_download, ref completed_id);
        disconnect_handler (_download, ref error_id);
        disconnect_handler (_download, ref moved_id);
        disconnect_handler (_download, ref content_type_id);
    }

    /* modified from telepathy-account-widgets/tpaw-time.c */
    private static string duration_to_string (uint seconds) {
        if (seconds < 60) {
            return ngettext ("%d second left", "%d seconds left", (ulong) seconds).printf ((int) seconds);
        } else if (seconds < (60 * 60)) {
            seconds /= 60;
            return ngettext ("%d minute left", "%d minutes left", (ulong) seconds).printf ((int) seconds);
        } else if (seconds < (60 * 60 * 24)) {
            seconds /= 60 * 60;
            return ngettext ("%d hour left", "%d hours left", (ulong) seconds).printf ((int) seconds);
        } else if (seconds < (60 * 60 * 24 * 7)) {
            seconds /= 60 * 60 * 24;
            return ngettext ("%d day left", "%d days left", (ulong) seconds).printf ((int) seconds);
        } else if (seconds < (60 * 60 * 24 * 30)) {
            seconds /= 60 * 60 * 24 * 7;
            return ngettext ("%d week left", "%d weeks left", (ulong) seconds).printf ((int) seconds);
        } else {
            seconds /= 60 * 60 * 24 * 30;
            return ngettext ("%d month left", "%d months left", (ulong) seconds).printf ((int) seconds);
        }
    }

    private void update_download_icon () {
        GLib.Icon? gicon = null;
        unowned string? content_type = _download.content_type;

        if (content_type != null) {
            gicon = GLib.ContentType.get_symbolic_icon (content_type);
            /* g_content_type_get_symbolic_icon() always creates a GThemedIcon, but we check it
             * here just in case that changes in GLib eventually.
             */
            if (gicon is GLib.ThemedIcon) {
                /* Ensure we always fallback to package-x-generic-symbolic if all other icons are
                 * missing in the theme.
                 */
                ((GLib.ThemedIcon) gicon).append_name ("package-x-generic-symbolic");
            }
        } else {
            try {
                gicon = GLib.Icon.new_for_string ("package-x-generic-symbolic");
            } catch (GLib.Error e) {
            }
        }

        icon.set_from_gicon (gicon);
    }

    private void update_download_destination () {
        unowned string? dest = _download.get_webkit_download ().get_destination ();

        if (dest == null)
            return;

        filename.set_label (GLib.Filename.display_basename (dest));
    }

    private void update_status_label (string download_label) {
        status.set_markup (GLib.Markup.printf_escaped ("<span size='small'>%s</span>", download_label));
    }

    private void download_progress_cb (GLib.Object object, GLib.ParamSpec pspec) {
        unowned WebKit.Download wk = (WebKit.Download) object;
        string? download_label = null;

        if (wk.get_destination () == null)
            return;

        double estimated = wk.get_estimated_progress ();
        unowned WebKit.URIResponse response = wk.get_response ();
        uint64 content_length = response.get_content_length ();
        uint64 received_length = wk.get_received_data_length ();

        if (content_length > 0 && received_length > 0) {
            string received = GLib.format_size (received_length);
            string total = GLib.format_size (content_length);

            double per_byte_time = wk.get_elapsed_time () / received_length;
            double time = per_byte_time * (content_length - received_length);
            download_label = "%s / %s — %s".printf (received, total, duration_to_string ((uint) time));

            progress.set_fraction (estimated);
        } else if (received_length > 0) {
            download_label = GLib.format_size (received_length);
            progress.pulse ();
        }

        if (download_label != null)
            update_status_label (download_label);
    }

    private void download_finished_cb () {
        progress.set_visible (false);
        update_status_label (_("Finished"));
        action_button.set_icon_name ("folder-open-symbolic");
    }

    private void download_moved_cb () {
        update_status_label (_("Moved or deleted"));
        action_button.set_sensitive (false);
    }

    private void download_failed_cb (void* error) {
        GLib.Error* e = (GLib.Error*) error;

        disconnect_handler (_download.get_webkit_download (), ref progress_id);

        progress.set_visible (false);

        update_status_label (_("Error downloading: %s").printf (e->message));
        action_button.set_icon_name ("list-remove-symbolic");
    }

    private void download_content_type_changed_cb () {
        update_download_icon ();
    }

    private static void widget_action_button_clicked_cb (DownloadWidget self) {
        if (self._download.is_active ()) {
            self.disconnect_download ();
            self.update_status_label (_("Cancelling…"));
            self.action_button.set_sensitive (false);

            self._download.cancel ();
        } else if (self._download.failed (null)) {
            unowned Ephy.DownloadsManager manager = Ephy.EmbedShell.get_default ().get_downloads_manager ();
            manager.remove_download (self._download);
        } else {
            self._download.do_download_action (Ephy.DownloadActionType.BROWSE_TO);
        }
    }

    private void download_destination_changed_cb () {
        update_download_destination ();
    }

    private static Gdk.ContentProvider? download_drag_prepare (DownloadWidget self) {
        unowned string? dest = self._download.get_webkit_download ().get_destination ();

        if (dest == null)
            return null;

        var value = GLib.Value (typeof (GLib.File));
        value.set_object (GLib.File.new_for_path (dest));

        return new Gdk.ContentProvider.for_value (value);
    }
}

}
