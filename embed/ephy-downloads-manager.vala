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

public sealed class Ephy.DownloadsManager : GLib.Object {
    private GLib.List<Ephy.Download> downloads;

    private uint inhibitors;
    private uint inhibitor_cookie;

    public signal void download_added (Ephy.Download download);
    public signal void download_completed (Ephy.Download download);
    /* Also emitted for a cancelled download, after download_removed */
    public signal void download_failed (Ephy.Download download);
    public signal void download_removed (Ephy.Download download);
    public signal void estimated_progress_changed ();
    public signal void show_downloads ();

    private void acquire_session_inhibitor () {
        inhibitors++;
        if (inhibitors > 1)
            return;

        assert (inhibitor_cookie == 0);
        inhibitor_cookie = Ephy.EmbedShell.get_default ().inhibit (null,
                                                                   Gtk.ApplicationInhibitFlags.LOGOUT | Gtk.ApplicationInhibitFlags.SUSPEND,
                                                                   "Downloading");

        if (inhibitor_cookie == 0)
            C.warning ("Failed to acquire session inhibitor for active download. Is gnome-session running?");
    }

    private void release_session_inhibitor () {
        assert (inhibitors > 0);
        inhibitors--;

        if (inhibitors > 0)
            return;

        if (inhibitor_cookie > 0) {
            Ephy.EmbedShell.get_default ().uninhibit (inhibitor_cookie);
            inhibitor_cookie = 0;
        }
    }

    public override void dispose () {
        downloads = null;

        base.dispose ();
    }

    private void completed_cb (Ephy.Download download) {
        estimated_progress_changed ();
        download_completed (download);
        release_session_inhibitor ();
    }

    private void failed_cb (Ephy.Download download, void* error) {
        unowned GLib.Error e = (GLib.Error) error;

        if (e.matches (WebKit.DownloadError.quark (), WebKit.DownloadError.CANCELLED_BY_USER))
            remove_download (download);
        estimated_progress_changed ();
        release_session_inhibitor ();
        download_failed (download);
    }

    private void progress_changed_cb () {
        estimated_progress_changed ();
    }

    public void add_download (Ephy.Download download) {
        if (downloads.find (download) != null)
            return;

        acquire_session_inhibitor ();

        downloads.prepend (download);
        download.completed.connect (completed_cb);
        download.error.connect (failed_cb);

        download.get_webkit_download ().notify["estimated-progress"].connect (progress_changed_cb);
        download_added (download);
        estimated_progress_changed ();
    }

    public void remove_download (Ephy.Download download) {
        if (downloads.find (download) == null)
            return;

        /* Keep it alive for the handlers */
        Ephy.Download removed = download;
        downloads.remove (removed);
        download_removed (removed);
    }

    public bool has_active_downloads () {
        foreach (unowned Ephy.Download download in downloads) {
            if (download.is_active ())
                return true;
        }

        return false;
    }

    public unowned GLib.List<Ephy.Download> get_downloads () {
        return downloads;
    }

    public double get_estimated_progress () {
        uint n_active = 0;
        double progress = 0;

        foreach (unowned Ephy.Download download in downloads) {
            if (!download.is_active ())
                continue;

            n_active++;
            progress += download.get_webkit_download ().get_estimated_progress ();
        }

        return n_active > 0 ? progress / n_active : 1;
    }

    public unowned Ephy.Download? find_download_by_id (uint64 id) {
        foreach (unowned Ephy.Download download in downloads) {
            if (download.get_uid () == id)
                return download;
        }

        return null;
    }
}
