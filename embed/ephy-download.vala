/*
 *  Copyright © 2011 Igalia S.L.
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

[CCode (cprefix = "EPHY_DOWNLOAD_ACTION_")]
public enum DownloadActionType {
    NONE,
    BROWSE_TO,
    OPEN
}

private uint64 download_uid;

public sealed class Download : GLib.Object {
    private static uint filename_suggested_id;

    private WebKit.Download? wk;
    private GLib.Cancellable? cancellable;

    private string? _content_type;
    private string? suggested_directory;
    private string? suggested_filename;

    private bool show_notification = true;
    private bool always_ask_destination;
    private bool choose_filename;

    private DownloadActionType _action = DownloadActionType.NONE;
    private bool finished;
    private GLib.Error? download_error;
    private GLib.FileMonitor? file_monitor;

    private uint64 uid;

    private GLib.DateTime? start_time;
    private GLib.DateTime? end_time;
    private bool was_moved;

    private uint timeout_id;

    /* Internal WebKitDownload. */
    [CCode (notify = false)]
    public WebKit.Download download {
        get { return wk; }
    }

    /* The destination URI where to store the download. */
    [CCode (notify = false)]
    public string? destination {
        get { return wk.get_destination (); }
        set {
            assert (value != null);
            wk.set_destination (value);
            notify_property ("destination");
        }
    }

    /* Action to take when the download finishes or when do_download_action () is called. */
    public DownloadActionType action {
        get { return _action; }
    }

    /* If the server didn't provide a content type, the destination file is queried. */
    public string? content_type {
        get { return _content_type; }
    }

    public signal void completed ();

    /* Emitted when a finished download has been moved (or deleted). */
    public signal void moved ();

    public signal void error (void* error);

    static construct {
        /* Emitted when we have received the suggested filename from WebKit. Return true if you will provide a
         * destination or false otherwise. If the destination is not provided before the signal handler returns,
         * the download will not start until provided. */
        filename_suggested_id = EmbedC.signal_new ("filename-suggested", typeof (Download), GLib.SignalFlags.RUN_LAST,
                                                   0, EmbedC.ACCUMULATOR_TRUE_HANDLED, null, null,
                                                   typeof (bool), 1,
                                                   typeof (string) | EmbedC.SIGNAL_TYPE_STATIC_SCOPE);
    }

    construct {
        cancellable = new GLib.Cancellable ();
        uid = ++download_uid;
    }

    public Download.internal (WebKit.Download download) {
        GLib.Object ();

        download.notify["response"].connect (response_changed_cb);
        download.created_destination.connect (created_destination_cb);
        download.finished.connect (finished_cb);
        download.failed.connect (failed_cb);

        wk = download;
        download.set_data<void*> ("ephy-download-set", (void*) 1);
    }

    /* Wraps a WebKitDownload. */
    public Download (WebKit.Download download) {
        this.internal (download);

        download.decide_destination.connect (decide_destination_cb);
    }

    public Download.for_uri (string uri) {
        this (Ephy.EmbedShell.get_default ().get_network_session ().download_uri (uri));
    }

    public Download.for_uri_internal (string uri) {
        this.internal (Ephy.EmbedShell.get_default ().get_network_session ().download_uri (uri));
    }

    public override void dispose () {
        if (wk != null) {
            GLib.SignalHandler.disconnect_matched (wk, GLib.SignalMatchType.DATA, 0, 0, null, null, this);
            wk = null;
        }

        if (cancellable != null) {
            cancellable.cancel ();
            cancellable = null;
        }

        file_monitor = null;
        download_error = null;
        _content_type = null;
        suggested_filename = null;
        suggested_directory = null;
        start_time = null;
        end_time = null;

        if (timeout_id != 0) {
            GLib.Source.remove (timeout_id);
            timeout_id = 0;
        }

        base.dispose ();
    }

    /* From the old embed/mozilla/MozDownload.cpp */
    private static unowned string? file_is_compressed (string filename) {
        const string[] compression = { ".gz", ".bz2", ".Z", ".lz", ".xz" };

        for (int i = 0; i < compression.length; i++) {
            if (filename.has_suffix (compression[i]))
                return compression[i];
        }

        return null;
    }

    /* Returns a pointer into filename, or null */
    private static char* parse_extension (string filename) {
        unowned string? compression = file_is_compressed (filename);

        /* if the file is compressed we might have a double extension */
        if (compression != null) {
            const string[] extensions = { "tar", "ps", "xcf", "dvi", "txt", "text" };

            for (int i = 0; i < extensions.length; i++) {
                var suffix = ".%s%s".printf (extensions[i], compression);

                if (filename.has_suffix (suffix))
                    return C.strrstr_len ((char*) filename, -1, suffix);
            }
        }

        /* no compression, just look for the last dot in the filename */
        char* last_separator = C.strrchr ((char*) filename, '/');
        return C.strrchr (last_separator != null ? last_separator : (char*) filename, '.');
    }

    private bool set_destination_for_suggested_filename (string? directory, string suggested_filename) {
        var dest_dir = directory != null ? directory : Ephy.file_get_downloads_dir ();

        /* Make sure the download directory exists */
        if (GLib.DirUtils.create_with_parents (dest_dir, 0700) == -1) {
            C.warning ("Could not create downloads directory \"%s\": %s", dest_dir, GLib.strerror (GLib.errno));
            return false;
        }

        var dest_name = Ephy.sanitize_filename (suggested_filename);
        var destination_filename = GLib.Path.build_filename (dest_dir, dest_name);

        /* Append (n) as needed. */
        if (!wk.get_allow_overwrite () && GLib.FileUtils.test (destination_filename, GLib.FileTest.EXISTS)) {
            int i = 1;
            char* dot_pos = parse_extension (destination_filename);
            ssize_t position;
            var tmp_filename = new GLib.StringBuilder ();

            if (dot_pos != null)
                position = (ssize_t) (dot_pos - (char*) destination_filename);
            else
                position = destination_filename.length;

            do {
                tmp_filename.assign (destination_filename);
                tmp_filename.insert (position, "(%d)".printf (i++));
            } while (GLib.FileUtils.test (tmp_filename.str, GLib.FileTest.EXISTS));

            destination_filename = tmp_filename.str;
        }

        wk.set_destination (destination_filename);

        return true;
    }

    /* Sets the action to be executed when do_download_action () is called, or on finish when "Automatically
     * download and open files" is set. */
    public void set_action (DownloadActionType action) {
        _action = action;
        notify_property ("action");
    }

    public unowned WebKit.Download get_webkit_download () {
        return wk;
    }

    public void cancel () {
        wk.cancel ();
    }

    public bool is_active () {
        return !finished;
    }

    public bool succeeded () {
        return finished && download_error == null;
    }

    /* The error stays owned by the download */
    public bool failed (GLib.Error** error = null) {
        if (finished && download_error != null) {
            if (error != null)
                *error = download_error;
            return true;
        }

        return false;
    }

    public bool do_download_action (DownloadActionType action) {
        bool ret = false;
        var destination = GLib.File.new_for_path (wk.get_destination ());

        switch (action != DownloadActionType.NONE ? action : _action) {
        case DownloadActionType.BROWSE_TO:
            C.debug ("[ ephy-download.vala ] do_download_action: browse_to");
            ret = Ephy.file_browse_to (destination, null);
            break;
        case DownloadActionType.OPEN:
            C.debug ("[ ephy-download.vala ] do_download_action: open");
            ret = Ephy.file_launch_uri_handler (destination, null, null, Ephy.FileLaunchUriHandlerType.FILE);
            if (!ret)
                ret = Ephy.file_browse_to (destination, null);
            break;
        case DownloadActionType.NONE:
            C.debug ("[ ephy-download.vala ] do_download_action: none");
            ret = true;
            break;
        default:
            assert_not_reached ();
        }

        return ret;
    }

    private void open_download_confirmation_dialog (string suggested_filename) {
        var application = Ephy.EmbedShell.get_default ();
        unowned Gtk.Window? toplevel = application.get_active_window ();

        var dialog = Ephy.message_dialog_new (toplevel, _("Download Requested"), suggested_filename, "browser-download");
        /* The kind of file is what the picture says */
        dialog.image_icon = GLib.ContentType.get_icon (_content_type);
        Ephy.message_dialog_add_button (dialog, _("_Cancel"), Response.CANCEL);
        Ephy.message_dialog_add_button (dialog, _("_Download"), Response.ACCEPT, "suggested-action");

        unowned WebKit.URIResponse response = wk.get_response ();

        var grid = new Gtk.Grid ();
        grid.set_column_spacing (6);
        dialog.custom_bin.append (grid);

        var content_length = GLib.format_size (response.get_content_length ());

        /* Type */
        var type_text = _("Type: %s (%s)").printf (GLib.ContentType.get_description (_content_type), content_length);
        var type_label = new Gtk.Label (type_text);
        type_label.set_xalign (0);
        type_label.set_wrap (true);
        type_label.set_max_width_chars (45);
        grid.attach (type_label, 0, 0, 2, 1);

        /* Source */
        var source_text = _("Source: %s").printf (Ephy.string_get_host_name (response.get_uri ()));
        var source_label = new Gtk.Label (source_text);
        source_label.set_xalign (0);
        source_label.set_ellipsize (Pango.EllipsizeMode.END);
        source_label.set_max_width_chars (45);
        grid.attach (source_label, 0, 1, 2, 1);

        /* Question */
        var question_label = new Gtk.Label (_("Where do you want to save the file?"));
        question_label.set_margin_top (18);
        question_label.set_margin_bottom (6);
        grid.attach (question_label, 0, 2, 2, 1);

        /* File Chooser Button */
        var button = new Gtk.Button ();
        grid.attach (button, 0, 3, 2, 1);

        var button_box = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 6);
        button_box.set_hexpand (false);
        button.set_child (button_box);

        button_box.append (new Gtk.Image.from_icon_name ("folder-symbolic"));

        var button_label = new Gtk.Label (null);
        button_label.set_ellipsize (Pango.EllipsizeMode.END);
        button_label.set_max_width_chars (40);
        button_label.set_xalign (0);
        button_label.set_hexpand (true);
        button_box.append (button_label);

        var directory_path = Ephy.settings_get (Prefs.EPHY_PREFS_WEB_SCHEMA).get_string (Prefs.EPHY_PREFS_WEB_LAST_DOWNLOAD_DIRECTORY);
        GLib.File directory;
        if (suggested_directory != null)
            directory = GLib.File.new_for_path (suggested_directory);
        else if (directory_path == null || directory_path == "" || !GLib.FileUtils.test (directory_path, GLib.FileTest.IS_DIR))
            directory = GLib.File.new_for_path (Ephy.file_get_downloads_dir ());
        else
            directory = GLib.File.new_for_path (directory_path);

        button_label.set_label (Ephy.file_get_display_name (directory));

        var data = new SuggestedFilenameData (this, suggested_filename, dialog, directory, button_label, choose_filename);

        /* The handlers keep data alive as long as the dialog */
        button.clicked.connect (() => { data.choose (); });
        dialog.response.connect ((response_id) => { data.respond (response_id); });

        /* Enter must not start a download unasked */
        Ephy.message_dialog_present (dialog, Response.CANCEL, false);
    }

    private void response_changed_cb () {
        unowned WebKit.URIResponse response = wk.get_response ();
        unowned string? mime_type = response.get_mime_type ();
        if (mime_type == null)
            return;

        _content_type = GLib.ContentType.from_mime_type (mime_type);
        if (_content_type != null)
            notify_property ("content-type");
    }

    private bool decide_destination_cb (WebKit.Download wk_download, string wk_suggestion) {
        unowned string suggestion = wk_suggestion;
        bool will_provide_destination = false;

        if (suggested_filename != null)
            suggestion = suggested_filename;

        if (wk_download.get_destination () != null)
            return true;

        GLib.Signal.emit (this, filename_suggested_id, 0, suggestion, out will_provide_destination);

        if (will_provide_destination)
            return true;

        if (Ephy.settings_get (Prefs.EPHY_PREFS_WEB_SCHEMA).get_boolean (Prefs.EPHY_PREFS_WEB_ASK_ON_DOWNLOAD) ||
            always_ask_destination) {
            open_download_confirmation_dialog (suggestion);
            return true;
        }

        return set_destination_for_suggested_filename (suggested_directory, suggestion);
    }

    private void created_destination_cb (WebKit.Download wk_download, string destination) {
        string filename;

        start_time = new GLib.DateTime.now_local ();

        if (_content_type != null && !GLib.ContentType.is_unknown (_content_type))
            return;

        /* The server didn't provide a valid content type, let's try to guess it from the destination filename. We
         * only use the filename: the destination is empty until the download is completed, and the partial file
         * would always be application/x-partial-download because of the .wkdownload extension. */
        try {
            filename = GLib.Filename.from_uri (destination);
        } catch (GLib.ConvertError e) {
            return;
        }

        var guess = GLib.ContentType.guess (filename, null, null);

        if (GLib.ContentType.is_unknown (guess))
            return;

        if (_content_type == null || !GLib.ContentType.equals (_content_type, guess)) {
            _content_type = guess;
            notify_property ("content-type");
        }
    }

    private static void display_download_finished_notification (WebKit.Download download) {
        var application = Ephy.EmbedShell.get_default ();
        unowned Gtk.Window? toplevel = application.get_active_window ();
        unowned string? dest = download.get_destination ();

        if ((toplevel == null || !toplevel.is_active) && dest != null) {
            var filename = GLib.Filename.display_basename (dest);
            /* Translators: a desktop notification when a download finishes. */
            var message = _("Finished downloading %s").printf (filename);
            /* Translators: the title of the notification. */
            var notification = new GLib.Notification (_("Download finished"));
            notification.set_body (message);
            application.send_notification ("download-finished", notification);
        }
    }

    private void file_monitor_changed (GLib.File file, GLib.File? other_file, GLib.FileMonitorEvent event_type) {
        /* Skip messages for <file>.wkdownload */
        if (GLib.strcmp (file.peek_path (), wk.get_destination ()) != 0)
            return;

        was_moved = true;

        if (event_type == GLib.FileMonitorEvent.DELETED || event_type == GLib.FileMonitorEvent.MOVED)
            moved ();
    }

    private void finished_cb (WebKit.Download wk_download) {
        finished = true;
        end_time = new GLib.DateTime.now_local ();

        do_download_action (_action);

        if (show_notification)
            display_download_finished_notification (wk_download);

        completed ();

        var file = GLib.File.new_for_path (wk_download.get_destination ());
        try {
            file_monitor = file.monitor (GLib.FileMonitorFlags.NONE, null);
            file_monitor.changed.connect (file_monitor_changed);
        } catch (GLib.Error e) {
            file_monitor = null;
            C.warning ("Could not add a file monitor for %s, error: %s", file.get_uri (), e.message);
        }
    }

    private void failed_cb (WebKit.Download wk_download, WebKit.DownloadError failure) {
        unowned GLib.Error error = (GLib.Error) failure;

        wk_download.finished.disconnect (finished_cb);

        C.debug ("[ ephy-download.vala ] error (%d - %d)! %s", error.code, 0, error.message);
        finished = true;
        end_time = new GLib.DateTime.now_local ();
        download_error = error.copy ();
        this.error ((void*) download_error);
    }

    public void disable_desktop_notification () {
        show_notification = false;
    }

    public uint64 get_uid () {
        return uid;
    }

    /* Bypasses the global user preference for prompting for a save location. This does not bypass the destination
     * property being set. */
    public void set_always_ask_destination (bool always_ask) {
        always_ask_destination = always_ask;
    }

    /* Changes the download prompt to select the destination filename rather than only the directory. */
    public void set_choose_filename (bool choose_filename) {
        this.choose_filename = choose_filename;
    }

    /* Recommendations for the directory (created if missing) and filename (sanitized and possibly renamed) of the
     * download. These do not override the destination property. */
    public void set_suggested_destination (string? suggested_directory, string? suggested_filename) {
        this.suggested_directory = suggested_directory;
        this.suggested_filename = suggested_filename;
    }

    /* Allows overwriting files on disk, and disables the automatic renaming. */
    public void set_allow_overwrite (bool allow_overwrite) {
        wk.set_allow_overwrite (allow_overwrite);
    }

    /* Whether the file was detected being moved or deleted */
    public bool get_was_moved () {
        return was_moved;
    }

    public unowned GLib.DateTime? get_start_time () {
        return start_time;
    }

    public unowned GLib.DateTime? get_end_time () {
        return end_time;
    }

    private static void timeout_reached_cb (void* data) {
        unowned Download self = (Download) data;

        self.cancel ();
        self.timeout_id = 0;
    }

    public void set_timeout (uint seconds) {
        if (timeout_id != 0)
            GLib.Source.remove (timeout_id);
        timeout_id = EmbedC.timeout_add_seconds_once (seconds, timeout_reached_cb, this);
    }

    private class SuggestedFilenameData : GLib.Object {
        private Download download;
        private string suggested_filename;
        private unowned Gtk.Dialog dialog;
        private GLib.File directory;
        private Gtk.Label directory_label;
        private bool choose_filename;

        public SuggestedFilenameData (Download download, string suggested_filename, Gtk.Dialog dialog,
                                      GLib.File directory, Gtk.Label directory_label, bool choose_filename) {
            this.download = download;
            this.suggested_filename = suggested_filename;
            this.dialog = dialog;
            this.directory = directory;
            this.directory_label = directory_label;
            this.choose_filename = choose_filename;
        }

        public void respond (int response) {
            if (response == Response.ACCEPT) {
                var path = directory.get_path ();

                if (!download.set_destination_for_suggested_filename (path, suggested_filename)) {
                    download.cancel ();
                    return;
                }

                download.wk.set_allow_overwrite (true);

                Ephy.EmbedShell.get_default ().get_downloads_manager ().add_download (download);

                Ephy.settings_get (Prefs.EPHY_PREFS_WEB_SCHEMA).set_string (Prefs.EPHY_PREFS_WEB_LAST_DOWNLOAD_DIRECTORY, path);
            } else {
                download.cancel ();
            }
        }

        private void file_chosen (owned GLib.File file) {
            if (choose_filename) {
                var parent = file.get_parent ();
                directory = parent != null ? parent : file;
                suggested_filename = file.get_basename ();
            } else {
                directory = file;
            }

            directory_label.set_label (Ephy.file_get_display_name (directory));
        }

        private static void selection_failed (GLib.Error error) {
            if (!(error is Gtk.DialogError.DISMISSED))
                C.warning ("Failed to select download destination: %s", error.message);
        }

        public void choose () {
            var file_dialog = new Gtk.FileDialog ();
            var window = dialog.get_root () as Gtk.Window;

            file_dialog.set_initial_folder (directory);

            if (!choose_filename) {
                file_dialog.set_title (_("Select a Directory"));
                file_dialog.select_folder.begin (window, download.cancellable, (obj, result) => {
                    try {
                        file_chosen (file_dialog.select_folder.end (result));
                    } catch (GLib.Error e) {
                        selection_failed (e);
                    }
                });
            } else {
                file_dialog.set_title (_("Select the Destination"));
                file_dialog.set_initial_name (suggested_filename);
                file_dialog.save.begin (window, download.cancellable, (obj, result) => {
                    try {
                        file_chosen (file_dialog.save.end (result));
                    } catch (GLib.Error e) {
                        selection_failed (e);
                    }
                });
            }
        }
    }
}

}
