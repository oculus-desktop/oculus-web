/* -*- Mode: Vala; tab-width: 2; indent-tabs-mode: nil; c-basic-offset: 2 -*- */
/*
 *  Copyright © 2000-2004 Marco Pesenti Gritti
 *  Copyright © 2009 Collabora Ltd.
 *  Copyright © 2016 Iulian-Gabriel Radu
 *  Copyright © 2011, 2017 Igalia S.L.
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

private enum CmdImportType {
    CHOOSE,
    IMPORT
}

/* What can be imported from. The lists are shown last entry first. */
[Compact]
private class CmdImportSources {
    public const string HTML_ID = "html";
    public const string FIREFOX_ID = "firefox";
    public const string CHROME_ID = "chrome";
    public const string CHROMIUM_ID = "chromium";
    public const string CSV_ID = "csv";

    public const string[] BOOKMARK_NAMES = { N_("HTML File"), N_("Firefox"), N_("Chrome"), N_("Chromium") };
    public const string[] BOOKMARK_IDS = { HTML_ID, FIREFOX_ID, CHROME_ID, CHROMIUM_ID };
    public const CmdImportType[] BOOKMARK_TYPES = { CmdImportType.CHOOSE, CmdImportType.IMPORT, CmdImportType.IMPORT, CmdImportType.IMPORT };

    public const string[] PASSWORD_NAMES = { N_("CSV File"), N_("Chrome"), N_("Chromium") };
    public const string[] PASSWORD_IDS = { CSV_ID, CHROME_ID, CHROMIUM_ID };
    public const CmdImportType[] PASSWORD_TYPES = { CmdImportType.CHOOSE, CmdImportType.IMPORT, CmdImportType.IMPORT };

    public static string[] get_firefox_profiles () {
        var keyfile = new GLib.KeyFile ();
        string[] profiles = {};
        var filename = GLib.Path.build_filename (GLib.Environment.get_home_dir (),
                                                 Ephy.FIREFOX_PROFILES_DIR,
                                                 Ephy.FIREFOX_PROFILES_FILE);

        try {
            keyfile.load_from_file (filename, GLib.KeyFileFlags.NONE);
        } catch (GLib.Error e) {
            if (!(e is GLib.FileError.NOENT)) {
                C.warning ("Failed to load %s: %s", filename, e.message);
                return profiles;
            }
        }

        foreach (unowned string group in keyfile.get_groups ()) {
            if (!group.has_prefix ("Profile"))
                continue;

            try {
                profiles += keyfile.get_string (group, "Path");
            } catch (GLib.KeyFileError e) {
                C.warning ("Failed to parse profile %s in %s: %s", group, filename, e.message);
            }
        }

        return profiles;
    }

    private static bool is_regular_file (string filename) {
        return GLib.FileUtils.test (filename, GLib.FileTest.EXISTS | GLib.FileTest.IS_REGULAR);
    }

    private static string browser_file (string browser, string file) {
        return GLib.Path.build_filename (GLib.Environment.get_user_config_dir (), browser, "Default", file);
    }

    public static bool bookmarks_exist (int i) {
        switch (i) {
        case 1:
            return get_firefox_profiles ().length > 0;
        case 2:
            return is_regular_file (browser_file ("google-chrome", "Bookmarks"));
        case 3:
            return is_regular_file (browser_file ("chromium", "Bookmarks"));
        default:
            return true;
        }
    }

    public static bool passwords_exist (int i) {
        switch (i) {
        case 1:
            return is_regular_file (browser_file ("google-chrome", "Login Data"));
        case 2:
            return is_regular_file (browser_file ("chromium", "Login Data"));
        default:
            return true;
        }
    }

    public static string chrome_bookmarks (string browser) {
        return browser_file (browser, "Bookmarks");
    }
}

[Compact]
private class CmdImportExport {
    public static void show_result (Gtk.Window parent, bool success, GLib.Error? error, string message) {
        var info_dialog = Ephy.message_dialog_new (parent, success ? message : error.message, "",
                                                   success ? "dialog-information" : "dialog-error");

        Ephy.message_dialog_add_button (info_dialog, _("_Close"), Response.CLOSE);

        Ephy.message_dialog_present (info_dialog, Response.CLOSE, false);
    }

    /* The bookmark import dialog and the password import dialog: Response.ACCEPT is the button that selects a
     * file or imports. The caller destroys it on response. */
    public static Granite.Dialog create_dialog (Gtk.Window window, string title, GLib.ListModel model,
                                                out unowned Gtk.Button select_button, out unowned Adw.ComboRow combo_row) {
        var dialog = new Granite.Dialog ();
        dialog.title = title;
        dialog.modal = true;
        dialog.destroy_with_parent = true;
        dialog.transient_for = window;
        dialog.default_width = 420;

        var box = new Gtk.Box (Gtk.Orientation.VERTICAL, 12);
        box.margin_start = 12;
        box.margin_end = 12;
        box.margin_bottom = 12;
        box.append (new Granite.HeaderLabel (title));
        dialog.get_content_area ().append (box);

        var prefs_group = new Adw.PreferencesGroup ();
        box.append (prefs_group);

        var row = new Adw.ComboRow ();
        row.title = _("File Type");
        row.model = model;
        prefs_group.add (row);

        unowned Gtk.Widget cancel_button = dialog.add_button (_("_Cancel"), Response.CANCEL);
        unowned Gtk.Button button = (Gtk.Button) dialog.add_button (_("_Select File"), Response.ACCEPT);
        button.add_css_class ("suggested-action");
        dialog.set_default_response (Response.ACCEPT);
        cancel_button.grab_focus ();

        select_button = button;
        combo_row = row;

        return dialog;
    }

    private static unowned string selected_name (Adw.ComboRow combo_row) {
        return ((Gtk.StringObject) combo_row.selected_item).string;
    }

    private static int find_name (string[] names, string name) {
        for (int i = names.length - 1; i >= 0; i--) {
            if (names[i] == name)
                return i;
        }

        assert_not_reached ();
    }

    private static void set_select_button_label (Gtk.Button button, CmdImportType type) {
        if (type == CmdImportType.CHOOSE)
            button.label = _("_Select File");
        else
            button.label = _("I_mport");
    }

    private static void update_bookmarks_select_button_label (Adw.ComboRow combo_row, Gtk.Button button) {
        int i = find_name (CmdImportSources.BOOKMARK_NAMES, selected_name (combo_row));
        set_select_button_label (button, CmdImportSources.BOOKMARK_TYPES[i]);
    }

    private static void bookmarks_row_selected_cb (Adw.ComboRow combo_row, GLib.ParamSpec pspec, Gtk.Button button) {
        update_bookmarks_select_button_label (combo_row, button);
    }

    private static void profile_selected_cb (Gtk.Button button, Gtk.Window parent) {
        unowned Ephy.BookmarksManager manager = Ephy.Shell.get_default ().get_bookmarks_manager ();

        var selector = (Gtk.Window) button.get_root ();
        unowned Gtk.ListBox list_box = (Gtk.ListBox) selector.child;
        unowned Gtk.ListBoxRow row = list_box.get_selected_row ();
        string? selected_profile = row.child.steal_data<string> ("profile_path");

        selector.close ();

        /* If there are multiple profiles, but the user didn't select one in
         * the profile (he pressed Cancel), don't display the import info dialog
         * as no import took place
         */
        if (selected_profile != null) {
            GLib.Error* error = null;
            bool imported = Ephy.bookmarks_import_from_firefox (manager, selected_profile, &error);

            GLib.Error? owned_error = null;
            if (error != null) {
                owned_error = error->copy ();
                BookmarksC.error_free (error);
            }

            show_result (parent, imported, owned_error, _("Bookmarks successfully imported!"));
        }
    }

    private static void show_firefox_profile_selector (Gtk.Window parent, string[] profiles) {
        var selector = new Gtk.Window ();
        selector.modal = true;
        selector.transient_for = parent;
        selector.title = _("Select Profile");

        var shortcut = new Gtk.Shortcut (new Gtk.KeyvalTrigger (Gdk.Key.Escape, 0), new Gtk.NamedAction ("window.close"));
        var controller = new Gtk.ShortcutController ();
        controller.add_shortcut (shortcut);
        ((Gtk.Widget) selector).add_controller (controller);

        var header_bar = new Adw.HeaderBar ();
        header_bar.show_start_title_buttons = false;
        header_bar.show_end_title_buttons = false;
        selector.set_titlebar (header_bar);

        var button = new Gtk.Button.with_mnemonic (_("_Cancel"));
        button.action_name = "window.close";
        header_bar.pack_start (button);

        button = new Gtk.Button.with_mnemonic (_("_Select"));
        button.add_css_class ("suggested-action");
        selector.default_widget = button;
        header_bar.pack_end (button);

        var list_box = new Gtk.ListBox ();
        list_box.margin_top = 5;
        list_box.margin_bottom = 5;
        list_box.margin_start = 5;
        list_box.margin_end = 5;
        selector.child = list_box;

        foreach (unowned string profile in profiles) {
            var label = new Gtk.Label (profile.substring (profile.index_of_char ('.') + 1));
            label.set_data_full ("profile_path", profile.dup (), GLib.g_free);
            label.margin_top = 6;
            label.margin_bottom = 6;
            list_box.insert (label, -1);
        }

        C.signal_connect_object (button, "clicked", (GLib.Callback) profile_selected_cb, parent, 0);

        selector.present ();
    }

    private static void import_bookmarks_from_html (Gtk.Window parent) {
        var dialog = new Gtk.FileDialog ();
        dialog.title = _("Choose File");

        var filter = new Gtk.FileFilter ();
        filter.add_pattern ("*.html");

        var filters = new GLib.ListStore (typeof (Gtk.FileFilter));
        filters.append (filter);
        dialog.filters = filters;

        dialog.open.begin (parent, null, (obj, result) => {
            unowned Ephy.BookmarksManager manager = Ephy.Shell.get_default ().get_bookmarks_manager ();
            GLib.File file;

            try {
                file = ((Gtk.FileDialog) obj).open.end (result);
            } catch (GLib.Error e) {
                if (!(e is Gtk.DialogError.DISMISSED))
                    C.warning ("Failed to open file: %s", e.message);
                return;
            }

            bool imported = false;
            GLib.Error? error = null;
            try {
                imported = Ephy.bookmarks_import_from_html (manager, file.get_path ());
            } catch (GLib.Error e) {
                error = e;
            }

            show_result (parent, imported, error, _("Bookmarks successfully imported!"));
        });
    }

    private static void import_bookmarks_from_firefox (Gtk.Window parent) {
        unowned Ephy.BookmarksManager manager = Ephy.Shell.get_default ().get_bookmarks_manager ();
        var profiles = CmdImportSources.get_firefox_profiles ();

        /* Import default profile */
        if (profiles.length == 1) {
            GLib.Error* error = null;
            bool imported = Ephy.bookmarks_import_from_firefox (manager, profiles[0], &error);

            GLib.Error? owned_error = null;
            if (error != null) {
                owned_error = error->copy ();
                BookmarksC.error_free (error);
            }

            show_result (parent, imported, owned_error, _("Bookmarks successfully imported!"));
        } else if (profiles.length > 1) {
            show_firefox_profile_selector (parent, profiles);
        } else {
            assert_not_reached ();
        }
    }

    private static void import_bookmarks_from_chrome (Gtk.Window parent, string browser) {
        unowned Ephy.BookmarksManager manager = Ephy.Shell.get_default ().get_bookmarks_manager ();
        bool imported = false;
        GLib.Error? error = null;

        try {
            imported = Ephy.bookmarks_import_from_chrome (manager, CmdImportSources.chrome_bookmarks (browser));
        } catch (GLib.Error e) {
            error = e;
        }

        show_result (parent, imported, error, _("Bookmarks successfully imported!"));
    }

    public static void import_bookmarks_using_option_id (string option_id, Gtk.Window window) {
        if (option_id == CmdImportSources.HTML_ID)
            import_bookmarks_from_html (window);
        else if (option_id == CmdImportSources.FIREFOX_ID)
            import_bookmarks_from_firefox (window);
        else if (option_id == CmdImportSources.CHROME_ID)
            import_bookmarks_from_chrome (window, "google-chrome");
        else if (option_id == CmdImportSources.CHROMIUM_ID)
            import_bookmarks_from_chrome (window, "chromium");
        else
            assert_not_reached ();
    }

    private static void connect_bookmarks_import (Gtk.Dialog dialog, Adw.ComboRow combo_row) {
        dialog.response.connect ((self, response) => {
            var window = self.transient_for;
            string? id = null;

            if (response == Response.ACCEPT)
                id = CmdImportSources.BOOKMARK_IDS[find_name (CmdImportSources.BOOKMARK_NAMES, selected_name (combo_row))];

            /* Gone before a result, or a file chooser, comes up */
            self.destroy ();

            if (id != null)
                import_bookmarks_using_option_id (id, window);
        });
    }

    public static void import_bookmarks_using_option_dialog (Ephy.Window window) {
        var model = new Gtk.StringList (null);
        for (int i = CmdImportSources.BOOKMARK_NAMES.length - 1; i >= 0; i--) {
            if (CmdImportSources.bookmarks_exist (i))
                model.append (CmdImportSources.BOOKMARK_NAMES[i]);
        }

        unowned Gtk.Button select_button;
        unowned Adw.ComboRow combo_row;
        var dialog = create_dialog (window, _("Import Bookmarks"), model, out select_button, out combo_row);

        C.signal_connect_object (combo_row, "notify::selected", (GLib.Callback) bookmarks_row_selected_cb, select_button, 0);
        connect_bookmarks_import (dialog, combo_row);

        dialog.present ();
        update_bookmarks_select_button_label (combo_row, select_button);
    }

    private static void import_passwords_from_chrome (Ephy.PasswordManager manager, Ephy.ChromeType type, Gtk.Window window) {
        Gtk.Window parent = window;

        Ephy.password_import_from_chrome_async (manager, type, (source_object, result) => {
            bool imported = false;
            GLib.Error? error = null;

            try {
                imported = Ephy.password_import_from_chrome_finish (source_object, result);
            } catch (GLib.Error e) {
                error = e;
            }

            show_result (parent, imported, error, _("Passwords successfully imported!"));
        });
    }

    private static void import_passwords_from_csv (Gtk.Window parent) {
        var dialog = new Gtk.FileDialog ();
        dialog.title = _("Choose File");

        var filter = new Gtk.FileFilter ();
        filter.add_pattern ("*.csv");

        var filters = new GLib.ListStore (typeof (Gtk.FileFilter));
        filters.append (filter);
        dialog.filters = filters;

        dialog.open.begin (parent, null, (obj, result) => {
            unowned Ephy.PasswordManager manager = Ephy.EmbedShell.get_default ().get_password_manager ();
            GLib.File file;

            try {
                file = ((Gtk.FileDialog) obj).open.end (result);
            } catch (GLib.Error e) {
                if (!(e is Gtk.DialogError.DISMISSED))
                    C.warning ("Failed to open file: %s", e.message);
                return;
            }

            bool imported = false;
            GLib.Error? error = null;
            try {
                imported = Ephy.password_import_from_csv (manager, file.get_path ());
            } catch (GLib.Error e) {
                error = e;
            }

            show_result (parent, imported, error, _("Passwords successfully imported!"));
        });
    }

    public static void import_passwords_using_option_id (string option_id, Gtk.Window window) {
        unowned Ephy.PasswordManager manager = Ephy.EmbedShell.get_default ().get_password_manager ();

        if (option_id == CmdImportSources.CHROME_ID)
            import_passwords_from_chrome (manager, Ephy.ChromeType.CHROME, window);
        else if (option_id == CmdImportSources.CHROMIUM_ID)
            import_passwords_from_chrome (manager, Ephy.ChromeType.CHROMIUM, window);
        else if (option_id == CmdImportSources.CSV_ID)
            import_passwords_from_csv (window);
        else
            assert_not_reached ();
    }

    private static void connect_passwords_import (Gtk.Dialog dialog, Adw.ComboRow combo_row) {
        dialog.response.connect ((self, response) => {
            var window = self.transient_for;
            string? id = null;

            if (response == Response.ACCEPT)
                id = CmdImportSources.PASSWORD_IDS[find_name (CmdImportSources.PASSWORD_NAMES, selected_name (combo_row))];

            /* Gone before a result, or a file chooser, comes up */
            self.destroy ();

            if (id != null)
                import_passwords_using_option_id (id, window);
        });
    }

    private static void update_passwords_select_button_label (Adw.ComboRow combo_row, Gtk.Button button) {
        int i = find_name (CmdImportSources.PASSWORD_NAMES, selected_name (combo_row));
        set_select_button_label (button, CmdImportSources.PASSWORD_TYPES[i]);
    }

    private static void passwords_row_selected_cb (Adw.ComboRow combo_row, GLib.ParamSpec pspec, Gtk.Button button) {
        update_passwords_select_button_label (combo_row, button);
    }

    public static void import_passwords_using_option_dialog (Ephy.Window window) {
        var model = new Gtk.StringList (null);
        for (int i = CmdImportSources.PASSWORD_NAMES.length - 1; i >= 0; i--) {
            if (CmdImportSources.passwords_exist (i))
                model.append (CmdImportSources.PASSWORD_NAMES[i]);
        }

        unowned Gtk.Button select_button;
        unowned Adw.ComboRow combo_row;
        var dialog = create_dialog (window, _("Import Passwords"), model, out select_button, out combo_row);

        C.signal_connect_object (combo_row, "notify::selected", (GLib.Callback) passwords_row_selected_cb, select_button, 0);
        connect_passwords_import (dialog, combo_row);

        dialog.present ();
        update_passwords_select_button_label (combo_row, select_button);
    }

    public static void export_bookmarks (Gtk.Window window) {
        var dialog = new Gtk.FileDialog ();
        dialog.title = _("Choose File");

        var filter = new Gtk.FileFilter ();
        filter.add_pattern ("*.html");
        filter.add_pattern ("*.gvdb");

        var filters = new GLib.ListStore (typeof (Gtk.FileFilter));
        filters.append (filter);
        dialog.filters = filters;

        /* Translators: Only translate the part before ".html" (e.g. "bookmarks") */
        dialog.initial_name = _("bookmarks.html");

        Gtk.Window parent = window;
        dialog.save.begin (window, null, (obj, result) => {
            unowned Ephy.BookmarksManager manager = Ephy.Shell.get_default ().get_bookmarks_manager ();
            GLib.File file;

            try {
                file = ((Gtk.FileDialog) obj).save.end (result);
            } catch (GLib.Error e) {
                return;
            }

            Ephy.bookmarks_export (manager, file.get_path (), false, false, null, (source_object, res) => {
                bool exported = false;
                GLib.Error? error = null;

                try {
                    exported = Ephy.bookmarks_export_finish ((Ephy.BookmarksManager) source_object, res);
                } catch (GLib.Error e) {
                    error = e;
                }

                show_result (parent, exported, error, _("Bookmarks successfully exported!"));
            });
        });
    }

    public static void export_passwords (Gtk.Window window) {
        var dialog = new Gtk.FileDialog ();
        dialog.title = _("Choose File");

        var filter = new Gtk.FileFilter ();
        filter.add_pattern ("*.csv");

        var filters = new GLib.ListStore (typeof (Gtk.FileFilter));
        filters.append (filter);
        dialog.filters = filters;

        /* Translators: Only translate the part before ".csv" (e.g. "passwords") */
        dialog.initial_name = _("passwords.csv");

        Gtk.Window parent = window;
        dialog.save.begin (window, null, (obj, result) => {
            unowned Ephy.PasswordManager manager = Ephy.EmbedShell.get_default ().get_password_manager ();
            GLib.File file;

            try {
                file = ((Gtk.FileDialog) obj).save.end (result);
            } catch (GLib.Error e) {
                if (!(e is Gtk.DialogError.DISMISSED))
                    C.warning ("Failed to open file: %s", e.message);
                return;
            }

            Ephy.password_export (manager, file.peek_path (), null, (source_object, res) => {
                bool exported = false;
                GLib.Error? error = null;

                try {
                    exported = Ephy.passwords_export_finish ((Ephy.PasswordManager) source_object, res);
                } catch (GLib.Error e) {
                    error = e;
                }

                show_result (parent, exported, error, _("Passwords successfully exported!"));
            });
        });
    }
}

/* Creating a web app from the current page. free() ends it: whatever is still running returns without effect. */
private class CmdWebAppInstall : GLib.Object {
    private const int DEFAULT_ICON_SIZE = 192;

    private Ephy.WebView view;
    private string display_address;
    private string url;
    private string? manifest_url;
    private string? icon_href;
    private string? title;
    private string? chosen_name;
    private string? app_id;
    private string? token;
    private GLib.Variant? icon_v;
    private Gdk.RGBA icon_rgba;
    private Gdk.Pixbuf? framed_pixbuf;
    private GLib.Cancellable cancellable;
    private Ephy.WebApplicationOptions webapp_options;
    private bool webapp_options_set;
    private WebKit.Download? download;
    private ulong download_finished_id;
    private ulong download_failed_id;
    private Ephy.Window? window;
    private Ephy.Download? download_manifest;
    private ulong manifest_completed_id;
    private ulong manifest_error_id;

    public static void start (Ephy.Window window, Ephy.WebView view) {
        var data = new CmdWebAppInstall ();
        data.window = window;
        data.view = view;
        data.display_address = view.get_display_address ();
        data.url = view.get_uri ();
        data.cancellable = new GLib.Cancellable ();

        view.get_web_app_manifest_url (data.cancellable, (source, result) => {
            got_manifest_url (data, (Ephy.WebView) source, result);
        });
    }

    private void free () {
        if (download != null) {
            /* A failed download already dropped the "finished" handler. */
            if (GLib.SignalHandler.is_connected (download, download_finished_id))
                GLib.SignalHandler.disconnect (download, download_finished_id);
            if (GLib.SignalHandler.is_connected (download, download_failed_id))
                GLib.SignalHandler.disconnect (download, download_failed_id);
            download = null;
        }

        if (download_manifest != null) {
            GLib.SignalHandler.disconnect (download_manifest, manifest_completed_id);
            GLib.SignalHandler.disconnect (download_manifest, manifest_error_id);
            download_manifest = null;
        }

        cancellable.cancel ();
        window = null;
    }

    private static void rounded_rectangle (Cairo.Context cr, double aspect, double x, double y, double corner_radius,
                                           double width, double height) {
        double radius = corner_radius / aspect;
        double degrees = GLib.Math.PI / 180.0;

        cr.new_sub_path ();
        cr.arc (x + width - radius, y + radius, radius, -90 * degrees, 0 * degrees);
        cr.arc (x + width - radius, y + height - radius, radius, 0 * degrees, 90 * degrees);
        cr.arc (x + radius, y + height - radius, radius, 90 * degrees, 180 * degrees);
        cr.arc (x + radius, y + radius, radius, 180 * degrees, 270 * degrees);
        cr.close_path ();
    }

    private static Gdk.Pixbuf? scaled_pixbuf_from_icon (GLib.Icon? icon, int width, int height) {
        if (icon == null)
            return null;

        Gdk.Pixbuf pixbuf;
        if (icon is Gdk.Pixbuf)
            pixbuf = (Gdk.Pixbuf) icon;
        else if (icon is Gdk.Texture)
            pixbuf = Ephy.texture_to_pixbuf ((Gdk.Texture) icon, true);
        else
            assert_not_reached ();

        int w = pixbuf.width;
        int h = pixbuf.height;

        if (w < 48 || h < 48) {
            return pixbuf.scale_simple (w * 3, h * 3, Gdk.InterpType.NEAREST);
        } else if (w > width || h > height) {
            double ws = (double) width / w;
            double hs = (double) height / h;
            double s = double.min (ws, hs);

            return pixbuf.scale_simple ((int) (w * s), (int) (h * s), Gdk.InterpType.BILINEAR);
        }

        return pixbuf;
    }

    private static Gdk.Pixbuf frame_pixbuf (GLib.Icon icon, Gdk.RGBA? rgba, int width, int height) {
        var surface = new Cairo.ImageSurface (Cairo.Format.ARGB32, width, height);
        var cr = new Cairo.Context (surface);

        int frame_width = 0;
        int radius = 20;

        rounded_rectangle (cr, 1.0, frame_width + 0.5, frame_width + 0.5, radius,
                           width - frame_width * 2 - 1, height - frame_width * 2 - 1);
        if (rgba != null)
            cr.set_source_rgba (rgba.red, rgba.green, rgba.blue, rgba.alpha);
        else
            cr.set_source_rgba (0.5, 0.5, 0.5, 0.3);
        cr.fill_preserve ();

        var scaled = scaled_pixbuf_from_icon (icon, width, height);
        if (scaled != null) {
            int w = scaled.width;
            int h = scaled.height;

            /* A texture downloads in the premultiplied layout cairo draws from */
            var texture = new Gdk.MemoryTexture (w, h,
                                                 scaled.has_alpha ? Gdk.MemoryFormat.R8G8B8A8
                                                                  : Gdk.MemoryFormat.R8G8B8,
                                                 scaled.read_pixel_bytes (), scaled.rowstride);
            var source = new Cairo.ImageSurface (Cairo.Format.ARGB32, w, h);
            texture.download (source.get_data (), source.get_stride ());
            source.mark_dirty ();

            cr.set_source_surface (source, (width - w) / 2, (height - h) / 2);
            cr.fill ();
        }

        return Ephy.get_pixbuf_from_surface (surface, 0, 0, width, height);
    }

    private static void set_image_from_favicon (CmdWebAppInstall data) {
        unowned Gdk.Texture? icon_texture = data.view.get_favicon ();

        var icon = Ephy.favicon_get_from_texture_scaled (icon_texture, 0, 0);
        if (icon != null) {
            data.framed_pixbuf = frame_pixbuf (icon, null, DEFAULT_ICON_SIZE, DEFAULT_ICON_SIZE);
            assert (data.icon_v == null);
            data.icon_v = data.framed_pixbuf.serialize ();
        } else {
            GLib.Bytes? bytes = null;

            try {
                bytes = GLib.resources_lookup_data ("/com/oculusdesktop/web/page-icons/web-app-icon-missing.svg",
                                                    GLib.ResourceLookupFlags.NONE);
            } catch (GLib.Error e) {
            }
            assert (bytes != null);

            data.icon_v = new GLib.BytesIcon (bytes).serialize ();
        }

        assert (data.icon_v != null);
        create_install_dialog_when_ready (data);
    }

    private static void set_app_icon_from_filename (CmdWebAppInstall data, string filename) {
        Gdk.Pixbuf? pixbuf = null;

        try {
            pixbuf = new Gdk.Pixbuf.from_file_at_size (filename, DEFAULT_ICON_SIZE, DEFAULT_ICON_SIZE);
        } catch (GLib.Error e) {
            C.warning ("Failed to create pixbuf for %s: %s", filename, e.message);
        }

        if (pixbuf != null) {
            data.framed_pixbuf = frame_pixbuf (pixbuf, data.icon_rgba, DEFAULT_ICON_SIZE, DEFAULT_ICON_SIZE);
            assert (data.icon_v == null);
            data.icon_v = data.framed_pixbuf.serialize ();
            create_install_dialog_when_ready (data);
        }
        if (data.icon_v == null) {
            C.warning ("Failed to get icon for web app %s, falling back to favicon", data.display_address);
            set_image_from_favicon (data);
        }
    }

    private static void download_icon_and_set_image (CmdWebAppInstall data) {
        unowned Ephy.EmbedShell shell = Ephy.EmbedShell.get_default ();

        data.download = shell.get_network_session ().download_uri (data.icon_href);
        data.download.set_allow_overwrite (true);

        /* We do not want this download to show up in the UI, so let's
         * set 'ephy-download-set' to make Epiphany think this is
         * already there. */
        /* FIXME: it's probably better to just do this in a clean way
         * instead of using this workaround. */
        data.download.set_data<void*> ("ephy-download-set", (void*) 1);

        var filename = Ephy.file_tmp_filename (".ephy-web-app-icon-XXXXXX", null);
        var destination = GLib.Path.build_filename (Ephy.file_tmp_dir (), filename);
        data.download.set_destination (destination);

        data.download_finished_id = data.download.finished.connect ((download) => {
            set_app_icon_from_filename (data, download.get_destination ());
        });
        data.download_failed_id = data.download.failed.connect ((download, error) => {
            unowned WebKit.URIRequest request = download.get_request ();

            /* favicon.ico is our last resort fallback. It's not expected to necessarily exist. */
            if (!request.get_uri ().has_suffix ("favicon.ico"))
                C.warning ("Failed to download web app icon %s: %s", request.get_uri (), ((GLib.Error) error).message);

            GLib.SignalHandler.disconnect (download, data.download_finished_id);

            /* Something happened, default to a page snapshot. */
            set_image_from_favicon (data);
        });
    }

    private static void got_default_icon (CmdWebAppInstall data, Ephy.WebView view, GLib.AsyncResult result) {
        string? uri = null;
        Gdk.RGBA color = { 0.5f, 0.5f, 0.5f, 0.3f };

        try {
            view.get_best_web_app_icon_finish (result, (char**) (&uri), &color);
        } catch (GLib.Error e) {
            if (e is GLib.IOError.CANCELLED)
                return;
        }

        data.icon_href = (owned) uri;
        data.icon_rgba = color;
        if (data.icon_href != null)
            download_icon_and_set_image (data);
        else
            set_image_from_favicon (data);
    }

    private static void set_default_application_title (CmdWebAppInstall data, owned string? title) {
        if (title == null || title == "") {
            string? host = null;

            try {
                host = GLib.Uri.parse (data.view.get_uri (), GLib.UriFlags.PARSE_RELAXED).get_host ();
            } catch (GLib.UriError e) {
            }

            if (host != null && host != "")
                title = host.has_prefix ("www.") ? host.substring (4) : host;
        }

        if (title == null || title == "")
            title = data.view.get_title ();

        if (title == null || title == "")
            title = _("New Web App");

        data.title = (owned) title;
        create_install_dialog_when_ready (data);
    }

    private static void got_default_title (CmdWebAppInstall data, Ephy.WebView view, GLib.AsyncResult result) {
        string? title = null;

        /* Confusing: this can return NULL for no title, even when there is no error. */
        try {
            title = view.get_web_app_title_finish (result);
        } catch (GLib.Error e) {
            if (e is GLib.IOError.CANCELLED) {
                data.free ();
                return;
            }
        }

        set_default_application_title (data, (owned) title);
    }

    private static void got_mobile_capable (CmdWebAppInstall data, Ephy.WebView view, GLib.AsyncResult result) {
        bool capable = false;

        try {
            capable = view.get_web_app_mobile_capable_finish (result);
        } catch (GLib.Error e) {
            if (e is GLib.IOError.CANCELLED) {
                data.free ();
                return;
            }
        }

        data.webapp_options = capable ? Ephy.WebApplicationOptions.MOBILE_CAPABLE : Ephy.WebApplicationOptions.NONE;
        data.webapp_options_set = true;
        create_install_dialog_when_ready (data);
    }

    private static void send_install_notification (CmdWebAppInstall data, GLib.Error? error) {
        unowned string name = data.chosen_name != null ? data.chosen_name : data.title;
        string message;

        if (error == null) {
            message = _("The app “%s” is ready to be used").printf (name);
        } else {
            message = _("The app “%s” could not be created").printf (name);
            GLib.DBusError.strip_remote_error (error);
            C.warning ("The app “%s” could not be created: %s", name, error.message);
        }

        var notification = new GLib.Notification (message);
        if (error != null)
            notification.set_body (error.message);

        if (data.framed_pixbuf != null)
            notification.set_icon (data.framed_pixbuf);

        if (error == null && data.app_id != null) {
            /* Translators: Desktop notification when a new web app is created. */
            notification.add_button_with_target_value (_("Launch"), "app.launch-app", new GLib.Variant.string (data.app_id));
            notification.set_default_action_and_target_value ("app.launch-app", new GLib.Variant.string (data.app_id));
        }

        notification.set_priority (error != null ? GLib.NotificationPriority.NORMAL : GLib.NotificationPriority.LOW);

        GLib.Application.get_default ().send_notification (name, notification);
    }

    private static void proceed (CmdWebAppInstall data) {
        bool success = false;
        GLib.Error? error = null;

        /* Create Web Application, including a new profile and .desktop file. */
        try {
            success = Ephy.web_application_create (data.app_id, data.url, data.token, data.webapp_options);
        } catch (GLib.Error e) {
            error = e;
        }

        send_install_notification (data, error);

        /* Open it, through the launcher portal */
        if (success)
            Ephy.web_application_launch (data.app_id);

        data.free ();
    }

    private static void prepare_install_done (CmdWebAppInstall data, Xdp.Portal portal, GLib.AsyncResult result) {
        GLib.Variant ret;

        try {
            ret = portal.dynamic_launcher_prepare_install.end (result);
        } catch (GLib.Error e) {
            /* This might just mean the user canceled the operation */
            if (!(e is GLib.IOError.CANCELLED)) {
                send_install_notification (data, e);
                C.warning ("Failed to install web app, PrepareInstall() failed: %s", e.message);
            }
            data.free ();
            return;
        }

        var chosen_name_v = ret.lookup_value ("name", GLib.VariantType.STRING);
        var token_v = ret.lookup_value ("token", GLib.VariantType.STRING);
        if (chosen_name_v == null || token_v == null) {
            send_install_notification (data, null);
            C.warning ("Failed to install web app, PrepareInstall() returned invalid data");
            data.free ();
            return;
        }
        data.chosen_name = chosen_name_v.get_string ();
        data.token = token_v.get_string ();

        data.app_id = Ephy.web_application_get_app_id_from_name (data.chosen_name);

        if (!Ephy.web_application_exists (data.app_id)) {
            proceed (data);
            return;
        }

        var body = _("An application named “%s” already exists, replacing it will overwrite it").printf (data.chosen_name);
        var confirmation_dialog = Ephy.message_dialog_new (data.window, _("Replace Existing Web App?"), body,
                                                           "dialog-warning");

        Ephy.message_dialog_add_button (confirmation_dialog, _("_Cancel"), Response.CANCEL);
        Ephy.message_dialog_add_button (confirmation_dialog, _("_Replace"), Response.ACCEPT);

        confirmation_dialog.response.connect ((response) => {
            if (response == Response.ACCEPT) {
                Ephy.web_application_delete (data.app_id, null);
                proceed (data);
            } else {
                data.free ();
            }
        });
        Ephy.message_dialog_present (confirmation_dialog, Response.CANCEL, false);
    }

    private static void create_install_dialog_when_ready (CmdWebAppInstall data) {
        if (!data.webapp_options_set || data.title == null || data.icon_v == null)
            return;

        /* Create a dialog for the user to confirm */
        unowned Xdp.Portal portal = Ephy.get_portal ();
        var parent = Xdp.parent_new_gtk (data.window);
        portal.dynamic_launcher_prepare_install.begin (parent,
                                                       data.title, data.icon_v,
                                                       Xdp.LauncherType.WEBAPP, data.url,
                                                       true, true, /* editable name, icon */
                                                       data.cancellable,
                                                       (obj, result) => {
            prepare_install_done (data, (Xdp.Portal) obj, result);
        });
    }

    private static void start_fallback (CmdWebAppInstall data) {
        C.debug ("[ %s ] No webmanifest, using old scraping", "window-commands.vala");
        data.view.get_best_web_app_icon (data.cancellable, (source, result) => {
            got_default_icon (data, (Ephy.WebView) source, result);
        });
        data.view.get_web_app_title (data.cancellable, (source, result) => {
            got_default_title (data, (Ephy.WebView) source, result);
        });
        data.view.get_web_app_mobile_capable (data.cancellable, (source, result) => {
            got_mobile_capable (data, (Ephy.WebView) source, result);
        });
    }

    private static string? icon_url_from_relative_url (string relative_url, string manifest_url) {
        try {
            return GLib.Uri.resolve_relative (manifest_url, relative_url, GLib.UriFlags.NONE);
        } catch (GLib.UriError e) {
            C.warning ("Failed to resolve URL %s relative to %s: %s", relative_url, manifest_url, e.message);
            return null;
        }
    }

    private static void manifest_downloaded (CmdWebAppInstall data, Ephy.Download download) {
        var parser = new Json.Parser ();

        try {
            parser.load_from_file (download.destination);
        } catch (GLib.Error e) {
            string? filename = null;
            try {
                filename = GLib.Filename.from_uri (download.destination);
            } catch (GLib.ConvertError convert_error) {
            }
            C.warning ("Unable to parse manifest %s: %s", filename, e.message);
            start_fallback (data);
            return;
        }

        unowned Json.Node root = parser.get_root ();
        unowned Json.Object manifest_object = root.get_object ();

        unowned Json.Array? icons = Ephy.json_object_get_array (manifest_object, "icons");
        if (icons == null) {
            start_fallback (data);
            return;
        }

        uint pos = 0;
        int max_width = 0;
        for (uint i = 0; i < icons.get_length (); i++) {
            unowned Json.Object? candidate = Ephy.json_array_get_object (icons, i);

            if (Ephy.json_object_get_string (candidate, "purpose") != null) {
                C.debug ("[ %s ] Skipping icon as purpose is set..", "window-commands.vala");
                continue;
            }

            unowned string? sizes = Ephy.json_object_get_string (candidate, "sizes");
            if (sizes == null)
                continue;

            var size = sizes.split ("x", 2);
            if (size.length == 0)
                continue;

            int width = (int) long.parse (size[0]);
            if (max_width < width) {
                pos = i;
                max_width = width;
            }
        }

        unowned Json.Object? icon = Ephy.json_array_get_object (icons, pos);
        if (icon == null) {
            start_fallback (data);
            return;
        }

        unowned string? str = Ephy.json_object_get_string (icon, "src");
        if (str == null) {
            start_fallback (data);
            return;
        }

        string? uri;
        if (Ephy.embed_utils_address_has_web_scheme (str))
            uri = str;
        else
            uri = icon_url_from_relative_url (str, data.manifest_url);
        if (uri == null) {
            start_fallback (data);
            return;
        }

        unowned string? display = Ephy.json_object_get_string (manifest_object, "display");
        if (display == "standalone" || display == "fullscreen")
            data.webapp_options = Ephy.WebApplicationOptions.MOBILE_CAPABLE;
        else
            data.webapp_options = Ephy.WebApplicationOptions.NONE;

        data.webapp_options_set = true;

        data.icon_href = (owned) uri;

        download_icon_and_set_image (data);

        unowned string? title = null;
        if (manifest_object.has_member ("short_name"))
            title = manifest_object.get_string_member ("short_name");
        else if (manifest_object.has_member ("name"))
            title = manifest_object.get_string_member ("name");

        if (title != null) {
            set_default_application_title (data, title);
        } else {
            data.view.get_web_app_title (data.cancellable, (source, result) => {
                got_default_title (data, (Ephy.WebView) source, result);
            });
        }
    }

    private static void download_and_use_manifest (CmdWebAppInstall data, string manifest_url) {
        C.debug ("[ %s ] %s: manifest url %s", "window-commands.vala", "download_and_use_manifest", manifest_url);
        data.manifest_url = manifest_url;
        data.download_manifest = new Ephy.Download.for_uri_internal (manifest_url);
        data.download_manifest.get_webkit_download ().set_allow_overwrite (true);
        var tmp_filename = Ephy.file_tmp_filename (".ephy-download-XXXXXX", null);
        var destination = GLib.Path.build_filename (Ephy.file_tmp_dir (), tmp_filename);
        data.download_manifest.destination = destination;

        data.manifest_completed_id = data.download_manifest.completed.connect ((download) => {
            manifest_downloaded (data, download);
        });
        data.manifest_error_id = data.download_manifest.error.connect ((download, error) => {
            unowned WebKit.URIRequest request = download.get_webkit_download ().get_request ();

            C.warning ("Could not download manifest from %s", request.get_uri ());
            start_fallback (data);
        });
    }

    private static void got_manifest_url (CmdWebAppInstall data, Ephy.WebView view, GLib.AsyncResult result) {
        string? manifest_url = null;

        try {
            manifest_url = view.get_web_app_manifest_url_finish (result);
        } catch (GLib.Error e) {
            if (e is GLib.IOError.CANCELLED)
                return;
        }

        if (manifest_url == null) {
            /* No web manifest, fallback to old scraping */
            start_fallback (data);
            return;
        }

        download_and_use_manifest (data, manifest_url);
    }
}

[Compact]
private class CmdWindow {
    public static unowned GLib.Settings main_settings () {
        return Ephy.settings_get (Prefs.EPHY_PREFS_SCHEMA);
    }

    public static unowned GLib.Settings web_settings () {
        return Ephy.settings_get (Prefs.EPHY_PREFS_WEB_SCHEMA);
    }

    public static unowned GLib.Settings lockdown_settings () {
        return Ephy.settings_get (Prefs.EPHY_PREFS_LOCKDOWN_SCHEMA);
    }

    public static void dismiss_page_popover (Ephy.Window window) {
        unowned Ephy.HeaderBar header_bar = (Ephy.HeaderBar) window.get_header_bar ();
        unowned Ephy.PageMenuButton button = (Ephy.PageMenuButton) header_bar.get_page_menu_button ();
        button.popdown ();
    }

    private static void open_prefs_dialog (Ephy.Window window, out unowned Ephy.PrefsDialog dialog) {
        unowned Ephy.Shell shell = Ephy.Shell.get_default ();
        unowned Ephy.Window user_window = (Ephy.Window) (GLib.Object) window;

        dialog = (Ephy.PrefsDialog) shell.get_prefs_dialog ();
        unowned Ephy.Window? parent = dialog.get_parent_window ();
        if (parent != user_window && parent != null) {
            dialog.force_close ();
            dialog = (Ephy.PrefsDialog) shell.get_prefs_dialog ();
        }

        dialog.present (window);
        dialog.set_parent_window (user_window);
    }

    public static void show_preferences (Ephy.Window window) {
        unowned Ephy.PrefsDialog dialog;
        open_prefs_dialog (window, out dialog);
    }

    public static void show_clear_data_view (Ephy.Window window) {
        unowned Ephy.PrefsDialog dialog;
        open_prefs_dialog (window, out dialog);

        dialog.show_clear_data_view ();
    }

    public static void show_history (Ephy.Window window) {
        unowned Ephy.Shell shell = Ephy.Shell.get_default ();
        unowned Ephy.Window user_window = (Ephy.Window) (GLib.Object) window;

        unowned Ephy.HistoryDialog dialog = (Ephy.HistoryDialog) shell.get_history_dialog ();
        unowned Ephy.Window? parent = dialog.get_parent_window ();
        if (parent != user_window && parent != null) {
            dialog.force_close ();
            dialog = (Ephy.HistoryDialog) shell.get_history_dialog ();
        }

        dialog.present (window);
        dialog.set_parent_window (user_window);
    }

    public static void reload_confirmed (Ephy.WebView view, GLib.AsyncResult result, Ephy.Embed embed) {
        unowned Gtk.Root window = view.get_root ();
        bool has_modified_forms = false;

        try {
            has_modified_forms = view.has_modified_forms_finish (result);
        } catch (GLib.Error e) {
        }

        if (has_modified_forms) {
            var dialog = Ephy.message_dialog_new (window, _("Reload Website?"),
                                                  _("A form was modified and has not been submitted"), "dialog-warning");

            Ephy.message_dialog_add_button (dialog, _("_Cancel"), Response.CANCEL);
            Ephy.message_dialog_add_button (dialog, _("_Discard Form"), Response.ACCEPT, "destructive-action");

            Ephy.Embed target = embed;
            dialog.response.connect ((response) => {
                if (response == Response.ACCEPT) {
                    target.grab_focus ();
                    target.web_view.reload ();
                }
            });

            Ephy.message_dialog_present (dialog, Response.CANCEL, false);

            return;
        }

        embed.grab_focus ();
        view.reload ();
    }

    public static string get_suggested_filename (Ephy.Embed embed, string file_extension) {
        unowned Ephy.WebView view = embed.web_view;
        unowned WebKit.WebResource web_resource = view.get_main_resource ();
        unowned WebKit.URIResponse? response = web_resource.get_response ();
        if (response == null)
            return file_extension;

        unowned string mimetype = response.get_mime_type ();
        GLib.Uri? uri = null;
        try {
            uri = GLib.Uri.parse (web_resource.get_uri (), GLib.UriFlags.PARSE_RELAXED | GLib.UriFlags.SCHEME_NORMALIZE);
        } catch (GLib.UriError e) {
        }
        unowned string? page_title = embed.title;
        var filename = page_title != null ? page_title + file_extension : "";

        if (mimetype.ascii_ncasecmp ("text/html", 9) == 0 &&
            (uri == null || uri.get_scheme () != Defines.EPHY_VIEW_SOURCE_SCHEME)) {
            /* Web Title will be used as suggested filename */
            return Ephy.sanitize_filename (filename);
        }

        unowned string? suggested_filename = response.get_suggested_filename ();
        if (suggested_filename == null && uri != null) {
            unowned string path = uri.get_path ();
            int last_slash = path.last_index_of_char ('/');
            if (last_slash >= 0)
                path = path.offset (last_slash + 1);

            if (path != "")
                return Ephy.sanitize_filename (path);
        }

        return Ephy.sanitize_filename (suggested_filename != null ? suggested_filename : filename);
    }

    public static void snapshot_taken (WebKit.WebView view, GLib.AsyncResult result, string? file) {
        unowned Ephy.Shell shell = Ephy.Shell.get_default ();
        unowned Ephy.Window window = (Ephy.Window) shell.get_active_window ();

        if (file == null)
            return;

        Gdk.Texture texture;
        try {
            texture = view.get_snapshot.end (result);
        } catch (GLib.Error e) {
            C.warning ("Failed to take snapshot: %s", e.message);
            return;
        }

        texture.save_to_png (file);

        window.add_toast (new Adw.Toast (_("Screenshot finished")));
    }

    private static void save_dialog_done (Gtk.FileDialog dialog, GLib.AsyncResult result, Ephy.Embed embed,
                                          string suggested_filename, bool screenshot) {
        GLib.File file;

        try {
            file = dialog.save.end (result);
        } catch (GLib.Error e) {
            return;
        }

        var converted = CommandsC.filename_to_utf8 (file.get_uri ());
        if (converted != null) {
            /* Easter egg: allow power users to take a screenshot of anything that's
             * not a PNG by changing the suffix to .png.
             */
            if (screenshot || (converted.has_suffix (".png") && !suggested_filename.has_suffix (".png")))
                take_snapshot (embed, converted);
            else
                embed.web_view.save (converted);
        }

        var current_file = file.get_parent ();
        web_settings ().set_string (Prefs.EPHY_PREFS_WEB_LAST_DOWNLOAD_DIRECTORY, current_file.get_path ());
    }

    public static Gtk.FileDialog new_save_dialog () {
        var dialog = new Gtk.FileDialog ();
        var last_directory_path = web_settings ().get_string (Prefs.EPHY_PREFS_WEB_LAST_DOWNLOAD_DIRECTORY);

        if (last_directory_path != "")
            dialog.set_initial_folder (GLib.File.new_for_path (last_directory_path));

        return dialog;
    }

    public static void run_save_dialog (Ephy.Window window, Gtk.FileDialog dialog, Ephy.Embed embed,
                                        string extension, bool screenshot) {
        var suggested_filename = get_suggested_filename (embed, extension);
        dialog.initial_name = suggested_filename;

        Ephy.Embed target = embed;
        dialog.save.begin (window, null, (obj, result) => {
            save_dialog_done ((Gtk.FileDialog) obj, result, target, suggested_filename, screenshot);
        });
    }

    private static void show_search_engine (Ephy.Window window, Ephy.SearchEngine engine,
                                            Ephy.SearchEngineManager manager) {
        unowned Ephy.Shell shell = Ephy.Shell.get_default ();
        unowned Adw.PreferencesDialog prefs_dialog = (Adw.PreferencesDialog) shell.get_prefs_dialog ();

        /* Don't rely on the general page being the first one opened: make sure it is
         * actually the visible one. */
        prefs_dialog.set_visible_page_name ("general-page");

        window.activate_action_variant ("app.preferences", null);
        var search_engine_page = new PrefsSearchEnginePage (engine, manager, false);
        prefs_dialog.push_subpage (search_engine_page);
    }

    public static void opensearch_engine_loaded (Ephy.Window window, Ephy.OpensearchAutodiscoveryLink link,
                                                 GLib.AsyncResult result) {
        Ephy.SearchEngine engine;

        try {
            engine = link.load_engine.end (result);
        } catch (GLib.Error e) {
            if (!(e is GLib.IOError.CANCELLED))
                window.add_toast (new Adw.Toast (e.message));
            return;
        }

        unowned Ephy.SearchEngineManager manager = Ephy.EmbedShell.get_default ().get_search_engine_manager ();
        var bang = Ephy.SearchEngine.build_bang_for_name (engine.name);
        var escaped_name = GLib.Markup.escape_text (engine.name);
        var toast_title = _("Search engine “%s” added").printf (escaped_name);
        var toast = new Adw.Toast (toast_title);

        /* Pre-fill the bang if it wouldn't conflict with another search engine,
         * giving the hint that it can/should be changed for a more suited one
         * if wanted by focusing the bang entry afterwards.
         */
        if (!manager.has_bang (bang))
            engine.bang = bang;

        manager.add_engine (engine);
        manager.save_to_settings ();

        /* Now all web views will get notified for this newly added engine, and remove
         * their corresponding autodiscovery link in the models. We do not do it
         * manually here for self->model because that would not remove the link for
         * all the other tabs, so that's why we let the EphyWebViews take care of it.
         */

        Ephy.Window target = window;
        Ephy.SearchEngineManager engine_manager = manager;
        toast.button_clicked.connect (() => {
            show_search_engine (target, engine, engine_manager);
        });

        toast.button_label = _("Show");
        window.add_toast ((owned) toast);
    }
}

public void window_cmd_new_window (GLib.SimpleAction? action, GLib.Variant? parameter, void* user_data) {
    unowned Ephy.Shell shell = Ephy.Shell.get_default ();

    if (shell.mode == Ephy.EmbedShellMode.INCOGNITO) {
        Ephy.open_default_instance_window ();
        return;
    }

    var new_window = new Ephy.Window ();
    new_window.open (null, null, Ephy.LinkFlags.HOME_PAGE);
}

public void window_cmd_new_incognito_window (GLib.SimpleAction? action, GLib.Variant? parameter, void* user_data) {
    Ephy.open_incognito_window (null);
}

public void window_cmd_import_bookmarks (GLib.SimpleAction? action, GLib.Variant? parameter, void* user_data) {
    unowned Ephy.Window window = (Ephy.Window) user_data;
    string[] available = {};

    for (int i = CmdImportSources.BOOKMARK_IDS.length - 1; i >= 0; i--) {
        if (CmdImportSources.bookmarks_exist (i))
            available += CmdImportSources.BOOKMARK_IDS[i];
    }

    if (available.length == 1) {
        CmdImportExport.import_bookmarks_using_option_id (available[0], window);
        return;
    }

    foreach (unowned Gtk.Widget toplevel in Gtk.Window.list_toplevels ()) {
        unowned Granite.Dialog? dialog = toplevel as Granite.Dialog;

        if (dialog != null && dialog.transient_for == window && dialog.title == "Import Bookmarks") {
            dialog.present ();
            return;
        }
    }

    CmdImportExport.import_bookmarks_using_option_dialog (window);
}

public void window_cmd_export_bookmarks (GLib.SimpleAction? action, GLib.Variant? parameter, void* user_data) {
    CmdImportExport.export_bookmarks ((Gtk.Window) user_data);
}

public void window_cmd_import_passwords (GLib.SimpleAction? action, GLib.Variant? parameter, void* user_data) {
    unowned Ephy.Window window = (Ephy.Window) user_data;
    string[] available = {};

    for (int i = CmdImportSources.PASSWORD_IDS.length - 1; i >= 0; i--) {
        if (CmdImportSources.passwords_exist (i))
            available += CmdImportSources.PASSWORD_IDS[i];
    }

    if (available.length == 1)
        CmdImportExport.import_passwords_using_option_id (available[0], window);
    else
        CmdImportExport.import_passwords_using_option_dialog (window);
}

public void window_cmd_export_passwords (GLib.SimpleAction? action, GLib.Variant? parameter, void* user_data) {
    CmdImportExport.export_passwords ((Gtk.Window) user_data);
}

public void window_cmd_show_history (GLib.SimpleAction? action, GLib.Variant? parameter, void* user_data) {
    CmdWindow.show_history ((Ephy.Window) user_data);
}

public void window_cmd_show_clear_data_view (GLib.SimpleAction? action, GLib.Variant? parameter, void* user_data) {
    CmdWindow.show_clear_data_view ((Ephy.Window) user_data);
}

public void window_cmd_show_preferences (GLib.SimpleAction? action, GLib.Variant? parameter, void* user_data) {
    CmdWindow.show_preferences ((Ephy.Window) user_data);
}

public void window_cmd_quit (GLib.SimpleAction? action, GLib.Variant? parameter, void* user_data) {
    Ephy.Shell.get_default ().try_quit ();
}

public void window_cmd_reopen_closed_tab (GLib.SimpleAction? action, GLib.Variant? parameter, void* user_data) {
    unowned Ephy.Shell shell = Ephy.Shell.get_default ();
    unowned Ephy.Session session = shell.get_session ();
    unowned Ephy.Window window = (Ephy.Window) shell.get_active_window ();

    assert (session != null);

    if (!window.get_sidebar_shown ())
        session.undo_close_tab ();
}

public void window_cmd_navigation (GLib.SimpleAction? action, GLib.Variant? parameter, void* user_data) {
    unowned Ephy.Embed embed = ((Ephy.Window) user_data).active_child;
    assert (embed != null);

    unowned Ephy.WebView web_view = embed.web_view;

    if (action.get_name ().contains ("back"))
        web_view.go_back ();
    else
        web_view.go_forward ();

    embed.grab_focus ();
}

public void window_cmd_navigation_new_tab (GLib.SimpleAction? action, GLib.Variant? parameter, void* user_data) {
    unowned Ephy.Embed embed = ((Ephy.Window) user_data).active_child;
    assert (embed != null);

    unowned WebKit.BackForwardList history = embed.web_view.get_back_forward_list ();
    unowned Ephy.Shell shell = Ephy.Shell.get_default ();

    if (action.get_name ().contains ("back")) {
        unowned string back_uri = history.get_back_item ().get_original_uri ();

        embed = shell.new_tab ((Ephy.Window) embed.get_root (), null, (Ephy.NewTabFlags) 0);

        embed.web_view.load_uri (back_uri);
        embed.grab_focus ();
    } else {
        /* Forward history is not copied when opening
         *  a new tab, so get the forward URI manually
         *  and load it */
        unowned string forward_uri = history.get_forward_item ().get_original_uri ();

        embed = shell.new_tab ((Ephy.Window) embed.get_root (), embed, (Ephy.NewTabFlags) 0);

        embed.web_view.load_uri (forward_uri);
    }
}

public void window_cmd_stop (GLib.SimpleAction? action, GLib.Variant? parameter, void* user_data) {
    unowned Ephy.Embed embed = ((Ephy.Window) user_data).active_child;
    assert (embed != null);

    embed.grab_focus ();

    embed.web_view.stop_loading ();
}

public void window_cmd_reload (GLib.SimpleAction? action, GLib.Variant? parameter, void* user_data) {
    Ephy.Embed embed = (Ephy.Embed) ((Ephy.Window) user_data).get_tab_view ().get_current_page ();
    assert (embed != null);

    embed.web_view.has_modified_forms (null, (source, result) => {
        CmdWindow.reload_confirmed ((Ephy.WebView) source, result, embed);
    });
}

public void window_cmd_reload_bypass_cache (GLib.SimpleAction? action, GLib.Variant? parameter, void* user_data) {
    unowned Ephy.Embed embed = ((Ephy.Window) user_data).active_child;
    assert (embed != null);

    embed.grab_focus ();

    embed.web_view.reload_bypass_cache ();
}

public void window_cmd_combined_stop_reload (GLib.SimpleAction? action, GLib.Variant? parameter, void* user_data) {
    unowned GLib.ActionMap action_group = (GLib.ActionMap) ((Ephy.Window) user_data).get_action_group ("toolbar");
    var state = action.get_state ();

    /* If loading */
    unowned GLib.Action gaction = action_group.lookup_action (state.get_boolean () ? "stop" : "reload");

    gaction.activate (null);
}

public void window_cmd_page_menu (GLib.SimpleAction? action, GLib.Variant? parameter, void* user_data) {
    unowned Ephy.HeaderBar header_bar = (Ephy.HeaderBar) ((Ephy.Window) user_data).get_header_bar ();
    unowned Ephy.PageMenuButton button = (Ephy.PageMenuButton) header_bar.get_page_menu_button ();
    button.popup ();
}

public void window_cmd_new_tab (GLib.SimpleAction? action, GLib.Variant? parameter, void* user_data) {
    string? url = CmdWindow.main_settings ().get_string (Prefs.EPHY_PREFS_HOMEPAGE_URL);
    if (url != "about:newtab")
        url = null;

    ((Ephy.Window) user_data).open (url, null,
                         Ephy.LinkFlags.NEW_TAB | Ephy.LinkFlags.JUMP_TO);
}

public void window_cmd_open (GLib.SimpleAction? action, GLib.Variant? parameter, void* user_data) {
    Ephy.Window window = (Ephy.Window) user_data;
    var dialog = new Gtk.FileDialog ();

    Ephy.file_dialog_add_filters (dialog);

    dialog.open.begin (window, null, (obj, result) => {
        GLib.File file;

        try {
            file = ((Gtk.FileDialog) obj).open.end (result);
        } catch (GLib.Error e) {
            if (!(e is Gtk.DialogError.DISMISSED))
                C.warning ("Failed to open file: %s", e.message);
            return;
        }

        var converted = CommandsC.filename_to_utf8 (file.get_uri ());
        if (converted != null)
            window.load_url (converted);
    });
}

public void window_cmd_save_as_application (GLib.SimpleAction? action, GLib.Variant? parameter, void* user_data) {
    unowned Ephy.Window window = (Ephy.Window) user_data;

    if (!Ephy.can_install_web_apps ())
        return;

    unowned Ephy.Embed embed = window.active_child;
    assert (embed != null);

    CmdWebAppInstall.start (window, embed.web_view);
}

/* file is a URI */
public void take_snapshot (Ephy.Embed embed, string file) {
    unowned Ephy.WebView view = embed.web_view;
    string? path = null;

    try {
        path = GLib.Filename.from_uri (file);
    } catch (GLib.ConvertError e) {
    }

    view.get_snapshot.begin (WebKit.SnapshotRegion.FULL_DOCUMENT, WebKit.SnapshotOptions.NONE, null, (obj, result) => {
        CmdWindow.snapshot_taken ((WebKit.WebView) obj, result, path);
    });
}

public void window_cmd_save_as (GLib.SimpleAction? action, GLib.Variant? parameter, void* user_data) {
    unowned Ephy.Window window = (Ephy.Window) user_data;
    unowned Ephy.Embed embed = window.active_child;
    assert (embed != null);

    var dialog = CmdWindow.new_save_dialog ();

    var html_filter = new Gtk.FileFilter ();
    html_filter.name = _("HTML");
    html_filter.add_pattern ("*.html");

    var mthtml_filter = new Gtk.FileFilter ();
    mthtml_filter.name = _("MHTML");
    mthtml_filter.add_pattern ("*.mhtml");

    var filters = new GLib.ListStore (typeof (Gtk.FileFilter));
    filters.append (html_filter);
    filters.append (mthtml_filter);
    dialog.filters = filters;

    CmdWindow.run_save_dialog (window, dialog, embed, ".mhtml", false);
}

public void window_cmd_screenshot (GLib.SimpleAction? action, GLib.Variant? parameter, void* user_data) {
    unowned Ephy.Window window = (Ephy.Window) user_data;
    unowned Ephy.Embed embed = window.active_child;
    assert (embed != null);

    var dialog = CmdWindow.new_save_dialog ();

    var filter = new Gtk.FileFilter ();
    filter.name = _("PNG");
    filter.add_pattern ("*.png");

    var filters = new GLib.ListStore (typeof (Gtk.FileFilter));
    filters.append (filter);
    dialog.filters = filters;

    CmdWindow.run_save_dialog (window, dialog, embed, ".png", true);
}

public void window_cmd_undo (GLib.SimpleAction? action, GLib.Variant? parameter, void* user_data) {
    unowned Gtk.Widget widget = ((Gtk.Window) user_data).get_focus ();
    unowned Ephy.LocationEntry? location_entry = (Ephy.LocationEntry?) widget.get_ancestor (typeof (Ephy.LocationEntry));

    if (location_entry != null) {
        location_entry.reset ();
    } else {
        unowned Ephy.Embed? embed = (Ephy.Embed?) widget.get_ancestor (typeof (Ephy.Embed));

        if (embed != null)
            embed.web_view.execute_editing_command ("Undo");
    }
}

public void window_cmd_show_overview_undo_toast (GLib.SimpleAction? action, GLib.Variant? parameter, void* user_data) {
    unowned Ephy.Window window = (Ephy.Window) user_data;
    unowned string url = parameter.get_string ();
    var toast = new Adw.Toast (_("Item removed from overview"));

    toast.button_label = _("Undo");
    toast.action_name = "win.undo-overview-remove";
    toast.set_action_target_value (new GLib.Variant.string (url));

    window.add_toast ((owned) toast);
}

public void window_cmd_undo_overview_remove (GLib.SimpleAction? action, GLib.Variant? parameter, void* user_data) {
    unowned string url = parameter.get_string ();
    unowned Ephy.EmbedShell shell = Ephy.EmbedShell.get_default ();
    unowned Ephy.HistoryService history = shell.get_global_history_service ();

    history.set_url_hidden (url, false, null, (service, result) => {
        try {
            if (!((Ephy.HistoryService) service).set_url_hidden_finish (result))
                return;
        } catch (GLib.Error e) {
            if (!(e is GLib.IOError.CANCELLED))
                C.warning ("Failed to undo URL removal: %s", e.message);
            return;
        }

        Ephy.EmbedShell.get_default ().update_overview_urls ();
    });
}

public void window_cmd_redo (GLib.SimpleAction? action, GLib.Variant? parameter, void* user_data) {
    unowned Gtk.Widget widget = ((Gtk.Window) user_data).get_focus ();
    unowned Ephy.LocationEntry? location_entry = (Ephy.LocationEntry?) widget.get_ancestor (typeof (Ephy.LocationEntry));

    if (location_entry != null) {
        location_entry.undo_reset ();
    } else {
        unowned Ephy.Embed? embed = (Ephy.Embed?) widget.get_ancestor (typeof (Ephy.Embed));

        if (embed != null)
            embed.web_view.execute_editing_command ("Redo");
    }
}

[Compact]
private class CmdEditing {
    /* Runs clipboard_action on a focused entry, otherwise command on the page */
    public static void run (Ephy.Window window, string clipboard_action, string command) {
        unowned Gtk.Widget widget = ((Gtk.Window) window).get_focus ();

        if (widget is Gtk.Editable) {
            widget.activate_action_variant (clipboard_action, null);
        } else {
            unowned Ephy.Embed? embed = window.active_child;

            if (embed == null)
                return;

            embed.web_view.execute_editing_command (command);
        }
    }
}

public void window_cmd_cut (GLib.SimpleAction? action, GLib.Variant? parameter, void* user_data) {
    CmdEditing.run ((Ephy.Window) user_data, "clipboard.cut", WebKit.EDITING_COMMAND_CUT);
}

public void window_cmd_copy (GLib.SimpleAction? action, GLib.Variant? parameter, void* user_data) {
    CmdEditing.run ((Ephy.Window) user_data, "clipboard.copy", WebKit.EDITING_COMMAND_COPY);
}

public void window_cmd_paste (GLib.SimpleAction? action, GLib.Variant? parameter, void* user_data) {
    CmdEditing.run ((Ephy.Window) user_data, "clipboard.paste", WebKit.EDITING_COMMAND_PASTE);
}

public void window_cmd_paste_as_plain_text (GLib.SimpleAction? action, GLib.Variant? parameter, void* user_data) {
    CmdEditing.run ((Ephy.Window) user_data, "clipboard.paste", WebKit.EDITING_COMMAND_PASTE_AS_PLAIN_TEXT);
}

public void window_cmd_delete (GLib.SimpleAction? action, GLib.Variant? parameter, void* user_data) {
    unowned Gtk.Widget widget = ((Gtk.Window) user_data).get_focus ();

    if (widget is Gtk.Editable)
        ((Gtk.Editable) widget).delete_text (0, -1);
}

public void window_cmd_print (GLib.SimpleAction? action, GLib.Variant? parameter, void* user_data) {
    unowned Ephy.Window window = (Ephy.Window) user_data;

    CmdWindow.dismiss_page_popover (window);

    unowned Ephy.Embed embed = window.active_child;
    assert (embed is Ephy.Embed);

    embed.web_view.print ();
}

public void window_cmd_find (GLib.SimpleAction? action, GLib.Variant? parameter, void* user_data) {
    unowned Ephy.Window window = (Ephy.Window) user_data;

    CmdWindow.dismiss_page_popover (window);

    ((Ephy.FindToolbar) window.get_current_find_toolbar ()).open ();
}

public void window_cmd_find_prev (GLib.SimpleAction? action, GLib.Variant? parameter, void* user_data) {
    ((Ephy.FindToolbar) ((Ephy.Window) user_data).get_current_find_toolbar ()).find_previous ();
}

public void window_cmd_find_next (GLib.SimpleAction? action, GLib.Variant? parameter, void* user_data) {
    ((Ephy.FindToolbar) ((Ephy.Window) user_data).get_current_find_toolbar ()).find_next ();
}

public void window_cmd_bookmark_page (GLib.SimpleAction? action, GLib.Variant? parameter, void* user_data) {
    unowned Ephy.Window window = (Ephy.Window) user_data;

    var dialog = new Ephy.BookmarkProperties.for_window ((Ephy.Window) (GLib.Object) window);
    dialog.present (window);
}

public void window_cmd_bookmarks (GLib.SimpleAction? action, GLib.Variant? parameter, void* user_data) {
    ((Ephy.Window) user_data).toggle_bookmarks ();
}

public void window_cmd_add_search_engine (GLib.SimpleAction? action, GLib.Variant? parameter, void* user_data) {
    Ephy.Window window = (Ephy.Window) user_data;
    var search_engine_info = parameter.get_strv ();

    var autodiscovery_link = new Ephy.OpensearchAutodiscoveryLink (search_engine_info[0], search_engine_info[1]);
    autodiscovery_link.load_engine.begin (null, (obj, result) => {
        CmdWindow.opensearch_engine_loaded (window, (Ephy.OpensearchAutodiscoveryLink) obj, result);
    });
}

public void window_cmd_show_downloads (GLib.SimpleAction? action, GLib.Variant? parameter, void* user_data) {
    unowned Ephy.HeaderBar header_bar = (Ephy.HeaderBar) ((Ephy.Window) user_data).get_header_bar ();
    header_bar.get_action_bar_end ().show_downloads ();
}

public void window_cmd_zoom_in (GLib.SimpleAction? action, GLib.Variant? parameter, void* user_data) {
    ((Ephy.Window) user_data).set_zoom (Defines.ZOOM_IN);
}

public void window_cmd_zoom_out (GLib.SimpleAction? action, GLib.Variant? parameter, void* user_data) {
    ((Ephy.Window) user_data).set_zoom (Defines.ZOOM_OUT);
}

public void window_cmd_zoom_normal (GLib.SimpleAction? action, GLib.Variant? parameter, void* user_data) {
    ((Ephy.Window) user_data).set_zoom (0.0);
}

public void window_cmd_encoding (GLib.SimpleAction? action, GLib.Variant? parameter, void* user_data) {
    unowned Ephy.Window window = (Ephy.Window) user_data;

    unowned Ephy.EncodingDialog dialog = Ephy.EncodingDialog.create ((Ephy.Window) (GLib.Object) window);
    dialog.present (window);
}

public void window_cmd_page_source (GLib.SimpleAction? action, GLib.Variant? parameter, void* user_data) {
    unowned Ephy.Embed embed = ((Ephy.Window) user_data).active_child;
    assert (embed != null);

    unowned string address = embed.web_view.get_address ();

    /* Abort if we're already in view source mode */
    if (address.has_prefix (Defines.EPHY_VIEW_SOURCE_SCHEME))
        return;

    var source_uri = "%s:%s".printf (Defines.EPHY_VIEW_SOURCE_SCHEME, address);

    unowned Ephy.Embed new_embed = Ephy.Shell.get_default ().new_tab (
        (Ephy.Window) embed.get_root (), embed,
        Ephy.NewTabFlags.JUMP | Ephy.NewTabFlags.APPEND_AFTER);

    new_embed.web_view.load_uri (source_uri);
    new_embed.grab_focus ();
}

public void window_cmd_toggle_inspector (GLib.SimpleAction? action, GLib.Variant? parameter, void* user_data) {
    unowned Ephy.Embed embed = ((Ephy.Window) user_data).active_child;
    assert (embed != null);

    embed.grab_focus ();

    unowned WebKit.WebInspector inspector_window = embed.web_view.get_inspector ();

    if (!embed.inspector_is_loaded ())
        inspector_window.show ();
    else
        inspector_window.close ();
}

public void window_cmd_select_all (GLib.SimpleAction? action, GLib.Variant? parameter, void* user_data) {
    unowned Ephy.Window window = (Ephy.Window) user_data;
    unowned Gtk.Widget widget = ((Gtk.Window) window).get_focus ();

    if (widget is Gtk.Editable) {
        ((Gtk.Editable) widget).select_region (0, -1);
    } else {
        unowned Ephy.Embed embed = window.active_child;

        embed.web_view.execute_editing_command ("SelectAll");
    }
}

public void window_cmd_go_location (GLib.SimpleAction? action, GLib.Variant? parameter, void* user_data) {
    ((Ephy.Window) user_data).focus_location_entry ();
}

public void window_cmd_location_search (GLib.SimpleAction? action, GLib.Variant? parameter, void* user_data) {
    ((Ephy.Window) user_data).location_search ();
}

public void window_cmd_copy_location (GLib.SimpleAction? action, GLib.Variant? parameter, void* user_data) {
    ((Ephy.Window) user_data).copy_location ();
}

public void window_cmd_go_home (GLib.SimpleAction? action, GLib.Variant? parameter, void* user_data) {
    ((Ephy.Window) user_data).open (null, null, Ephy.LinkFlags.HOME_PAGE);
}

public void window_cmd_go_tabs_view (GLib.SimpleAction? action, GLib.Variant? parameter, void* user_data) {
    ((Ephy.Window) user_data).toggle_tab_overview ();
}

public void window_cmd_change_browse_with_caret_state (GLib.SimpleAction action, GLib.Variant? state, void* user_data) {
    Ephy.Window window = (Ephy.Window) user_data;
    bool active = state.get_boolean ();

    if (active) {
        var dialog = Ephy.message_dialog_new (window, _("Enable Caret Browsing Mode?"),
                                              _("Pressing F7 turns caret browsing on or off. This feature places a moveable cursor in web pages, allowing you to move around with your keyboard. Do you want to enable caret browsing?"),
                                              "preferences-desktop-accessibility");
        Ephy.message_dialog_add_button (dialog, _("_Cancel"), Response.CANCEL);
        Ephy.message_dialog_add_button (dialog, _("_Enable"), Response.ACCEPT);

        dialog.response.connect ((response) => {
            unowned GLib.ActionMap action_group = (GLib.ActionMap) window.get_action_group ("win");
            unowned GLib.SimpleAction caret = (GLib.SimpleAction) action_group.lookup_action ("browse-with-caret");

            if (response != Response.ACCEPT) {
                caret.set_state (new GLib.Variant.boolean (false));
                return;
            }

            caret.set_state (new GLib.Variant.boolean (true));
            CmdWindow.main_settings ().set_boolean (Prefs.EPHY_PREFS_ENABLE_CARET_BROWSING, true);
        });

        Ephy.message_dialog_present (dialog, Response.CANCEL, false);

        return;
    }

    action.set_state (new GLib.Variant.boolean (active));
    CmdWindow.main_settings ().set_boolean (Prefs.EPHY_PREFS_ENABLE_CARET_BROWSING, active);
}

public void window_cmd_change_fullscreen_state (GLib.SimpleAction action, GLib.Variant? state, void* user_data) {
    unowned Ephy.Window window = (Ephy.Window) user_data;

    if (CmdWindow.lockdown_settings ().get_boolean (Prefs.EPHY_PREFS_LOCKDOWN_FULLSCREEN) ||
        Ephy.EmbedShell.get_default ().mode == Ephy.EmbedShellMode.KIOSK)
        return;

    CmdWindow.dismiss_page_popover (window);

    bool active = state.get_boolean ();

    /* This is performed only here because we don't want it occurring when a window
     * enters fullscreen mode for some other reason other than action activation.
     * E.g. we don't want it appearing for fullscreen video.
     */
    window.show_fullscreen_header_bar ();

    if (active)
        window.fullscreen ();
    else
        window.unfullscreen ();

    action.set_state (new GLib.Variant.boolean (active));
}

public void window_cmd_tabs_duplicate (GLib.SimpleAction? action, GLib.Variant? variant, void* user_data) {
    unowned Ephy.Window window = (Ephy.Window) user_data;
    unowned Ephy.Embed embed = (Ephy.Embed) window.get_tab_view ().get_current_page ();

    unowned Ephy.WebView view = embed.web_view;
    WebKit.WebViewSessionState session_state = view.get_session_state ();

    unowned Ephy.Embed new_embed = Ephy.Shell.get_default ().new_tab (
        window, embed, Ephy.NewTabFlags.APPEND_AFTER | Ephy.NewTabFlags.JUMP);

    unowned Ephy.WebView new_view = new_embed.web_view;

    new_view.restore_session_state (session_state);

    unowned WebKit.BackForwardList bf_list = new_view.get_back_forward_list ();
    unowned WebKit.BackForwardListItem? item = bf_list.get_current_item ();
    if (item != null)
        new_view.go_to_back_forward_list_item (item);
    else
        new_view.load_url (view.get_uri ());
}

public void window_cmd_tabs_close (GLib.SimpleAction? action, GLib.Variant? parameter, void* user_data) {
    if (CmdWindow.lockdown_settings ().get_boolean (Prefs.EPHY_PREFS_LOCKDOWN_FULLSCREEN) ||
        Ephy.EmbedShell.get_default ().mode == Ephy.EmbedShellMode.KIOSK)
        return;

    unowned Ephy.TabView tab_view = ((Ephy.Window) user_data).get_tab_view ();

    if (CmdWindow.lockdown_settings ().get_boolean (Prefs.EPHY_PREFS_LOCKDOWN_QUIT) &&
        tab_view.n_pages <= 1)
        return;

    tab_view.close_selected ();
}

public void window_cmd_tabs_close_left (GLib.SimpleAction? action, GLib.Variant? parameter, void* user_data) {
    ((Ephy.Window) user_data).get_tab_view ().close_left ();
}

public void window_cmd_tabs_close_right (GLib.SimpleAction? action, GLib.Variant? parameter, void* user_data) {
    ((Ephy.Window) user_data).get_tab_view ().close_right ();
}

public void window_cmd_tabs_close_others (GLib.SimpleAction? action, GLib.Variant? parameter, void* user_data) {
    ((Ephy.Window) user_data).get_tab_view ().close_other ();
}

public void window_cmd_tabs_reload_all_tabs (GLib.SimpleAction? action, GLib.Variant? parameter, void* user_data) {
    ((Ephy.Window) user_data).get_tab_view ().for_each ((widget) => {
        ((Ephy.Embed) widget).web_view.reload ();
    });
}

public void window_cmd_toggle_reader_mode (GLib.SimpleAction? action, GLib.Variant? parameter, void* user_data) {
    unowned Ephy.Embed embed = ((Ephy.Window) user_data).active_child;
    assert (embed != null);

    unowned Ephy.WebView web_view = embed.web_view;
    bool active = web_view.get_reader_mode_state ();

    if (!web_view.is_reader_mode_available () && !active)
        return;

    web_view.toggle_reader_mode (!active);

    action.set_state (new GLib.Variant.boolean (!active));
}

public void window_cmd_open_application_manager (GLib.SimpleAction? action, GLib.Variant? parameter, void* user_data) {
    unowned Ephy.Embed embed = Ephy.Shell.get_default ().new_tab ((Ephy.Window) user_data, null,
                                                                       Ephy.NewTabFlags.JUMP);

    embed.web_view.load_url ("about:applications");
}

public void window_cmd_homepage_new_tab (GLib.SimpleAction? action, GLib.Variant? parameter, void* user_data) {
    unowned Ephy.Window window = (Ephy.Window) user_data;
    unowned Ephy.Embed embed = window.active_child;
    assert (embed != null);

    embed = Ephy.Shell.get_default ().new_tab ((Ephy.Window) embed.get_root (), null,
                                                    (Ephy.NewTabFlags) 0);

    embed.web_view.load_homepage ();

    window.active_child = embed;

    embed.grab_focus ();
}

public void window_cmd_new_tab_from_clipboard (GLib.SimpleAction? action, GLib.Variant? parameter, void* user_data) {
    Ephy.Window window = (Ephy.Window) user_data;
    unowned Gdk.Clipboard clipboard = window.get_display ().get_primary_clipboard ();

    clipboard.read_text_async.begin (null, (obj, result) => {
        string? text;

        try {
            text = ((Gdk.Clipboard) obj).read_text_async.end (result);
        } catch (GLib.Error e) {
            C.warning ("Failed to the URL from clipboard: %s", e.message);
            return;
        }

        var normalized = Ephy.embed_utils_normalize_or_autosearch_address (text);

        unowned Ephy.Embed embed = window.active_child;
        assert (embed != null);

        embed = Ephy.Shell.get_default ().new_tab ((Ephy.Window) embed.get_root (), null,
                                                        (Ephy.NewTabFlags) 0);

        embed.web_view.load_url (normalized);

        window.active_child = embed;
        embed.grab_focus ();
    });
}

public void window_cmd_tabs_pin (GLib.SimpleAction? action, GLib.Variant? parameter, void* user_data) {
    ((Ephy.Window) user_data).get_tab_view ().pin ();
}

public void window_cmd_tabs_unpin (GLib.SimpleAction? action, GLib.Variant? parameter, void* user_data) {
    ((Ephy.Window) user_data).get_tab_view ().unpin ();
}

public void window_cmd_change_tabs_mute_state (GLib.SimpleAction action, GLib.Variant? state, void* user_data) {
    unowned Ephy.Embed embed = (Ephy.Embed) ((Ephy.Window) user_data).get_tab_view ().get_current_page ();
    assert (embed != null);

    unowned Ephy.WebView view = embed.web_view;
    bool mute = !view.get_is_muted ();

    view.set_is_muted (mute);

    action.set_state (new GLib.Variant.boolean (mute));
}

public void window_cmd_switch_new_tab (GLib.SimpleAction? action, GLib.Variant? parameter, void* user_data) {
    ((Ephy.Window) user_data).switch_to_new_tab ();
}

public void window_cmd_privacy_report (GLib.SimpleAction? action, GLib.Variant? parameter, void* user_data) {
    Ephy.PrivacyReport.show_report ((Ephy.Window) user_data);
}

public void window_cmd_passwords (GLib.SimpleAction? action, GLib.Variant? parameter, void* user_data) {
    Ephy.passwords_show ((Ephy.Window) user_data);
}

public void window_cmd_close_all_tabs (GLib.SimpleAction? action, GLib.Variant? parameter, void* user_data) {
    ((Ephy.Window) user_data).get_tab_view ().close_all ();
}

public void window_cmd_security_and_permissions (GLib.SimpleAction? action, GLib.Variant? parameter, void* user_data) {
    unowned Ephy.Window window = (Ephy.Window) user_data;
    Ephy.SecurityLevel security_level;
    unowned string? address;
    unowned GLib.TlsCertificate? certificate;
    GLib.TlsCertificateFlags tls_errors;

    window.active_child.web_view.get_security_level (out security_level, out address, out certificate, out tls_errors);

    unowned Adw.Dialog security_dialog = (Adw.Dialog) Ephy.SecurityDialog.create (address, certificate, tls_errors, security_level);

    security_dialog.present (window);
}

public void window_cmd_generate_password (GLib.SimpleAction? action, GLib.Variant? parameter, void* user_data) {
    if (parameter == null)
        return;

    uint64 frame_id = parameter.get_uint64 ();

    unowned Ephy.Embed? embed = ((Ephy.Window) user_data).active_child;
    if (embed == null)
        return;

    var message = new WebKit.UserMessage ("PasswordManager.GeneratePassword", new GLib.Variant.uint64 (frame_id));
    embed.web_view.send_message_to_page.begin (message, null);
}
