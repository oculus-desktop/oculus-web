/* -*- Mode: Vala; tab-width: 2; indent-tabs-mode: nil; c-basic-offset: 2 -*- */
/*
 *  Copyright © 2000-2003 Marco Pesenti Gritti
 *  Copyright © 2017 Igalia S.L.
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


private enum CmdLinkDestination {
    NEW_WINDOW,
    NEW_TAB
}

[Compact]
private class CmdContext {
    /* The download waiting for the user to pick a file name */
    private class SaveAs : GLib.Object {
        public Ephy.Window window;
        public Ephy.Download? download;
        public ulong handler;
    }

    public static bool switch_to_new_tab () {
        return Ephy.settings_get (Prefs.EPHY_PREFS_WEB_SCHEMA).get_boolean (Prefs.EPHY_PREFS_WEB_SWITCH_TO_NEW_TAB);
    }

    public static void view_in_destination (Ephy.Window window, string property_name, CmdLinkDestination destination) {
        unowned WebKit.HitTestResult hit_test_result = window.get_context_event ();
        assert (hit_test_result != null);

        unowned Ephy.Embed embed = window.active_child;
        assert (embed != null);

        string? value = null;
        hit_test_result.get (property_name, out value);

        unowned Ephy.Window dest_window = window;
        Ephy.NewTabFlags flags = (Ephy.NewTabFlags) 0;
        /* GTK holds a new window; this only keeps Vala's reference until it is used */
        Ephy.Window? new_window = null;
        if (destination == CmdLinkDestination.NEW_WINDOW) {
            new_window = new Ephy.Window ();
            dest_window = new_window;
        } else {
            flags |= Ephy.NewTabFlags.APPEND_AFTER;
            if (switch_to_new_tab ())
                flags |= Ephy.NewTabFlags.JUMP;
        }

        unowned Ephy.Embed new_embed = Ephy.Shell.get_default ().new_tab (dest_window, embed, flags);

        unowned Ephy.WebView new_view = new_embed.web_view;
        WebKit.WebViewSessionState session_state = embed.web_view.get_session_state ();
        new_view.restore_session_state (session_state);
        new_view.load_url (value);

        if (switch_to_new_tab ())
            new_view.grab_focus ();
    }

    public static void copy_to_clipboard (Ephy.Window window, string text) {
        window.get_clipboard ().set_text (text);
    }

    public static void copy_location (Ephy.Window window, string property_name) {
        unowned WebKit.HitTestResult hit_test_result = window.get_context_event ();
        string? location = null;

        hit_test_result.get (property_name, out location);
        copy_to_clipboard (window, location);
    }

    private static void filename_confirmed (SaveAs data, Gtk.FileDialog dialog, GLib.AsyncResult result) {
        GLib.File? file = null;

        try {
            file = dialog.save.end (result);
        } catch (GLib.Error e) {
        }

        if (file != null) {
            data.download.destination = file.peek_path ();
            data.download.get_webkit_download ().set_allow_overwrite (true);

            Ephy.EmbedShell.get_default ().get_downloads_manager ().add_download (data.download);

            var current_folder = file.get_parent ();
            Ephy.settings_get (Prefs.EPHY_PREFS_WEB_SCHEMA).set_string (Prefs.EPHY_PREFS_WEB_LAST_DOWNLOAD_DIRECTORY,
                                                                         current_folder.peek_path ());
        } else {
            data.download.cancel ();
        }

        /* Break the cycle between the download and its handler */
        var download = (owned) data.download;
        GLib.SignalHandler.disconnect (download, data.handler);
    }

    private static bool filename_suggested_cb (Ephy.Download download, string suggested_filename, void* user_data) {
        unowned SaveAs data = (SaveAs) user_data;
        var dialog = new Gtk.FileDialog ();

        var last_directory_path = Ephy.settings_get (Prefs.EPHY_PREFS_WEB_SCHEMA).get_string (Prefs.EPHY_PREFS_WEB_LAST_DOWNLOAD_DIRECTORY);
        if (last_directory_path != "")
            dialog.set_initial_folder (GLib.File.new_for_path (last_directory_path));

        dialog.set_initial_name (Ephy.sanitize_filename (suggested_filename));

        SaveAs save_as = data;
        dialog.save.begin (save_as.window, null, (obj, result) => {
            filename_confirmed (save_as, (Gtk.FileDialog) obj, result);
        });
        return true;
    }

    private static void release_data (void* data, GLib.Closure closure) {
        ((GLib.Object) data).unref ();
    }

    public static void save_property_url (Ephy.Window window, string property) {
        unowned WebKit.HitTestResult hit_test_result = window.get_context_event ();
        assert (hit_test_result != null);

        string? location = null;
        hit_test_result.get (property, out location);

        var data = new SaveAs ();
        data.window = window;
        data.download = new Ephy.Download.for_uri (location);

        /* The handler owns data, which owns the download */
        data.ref ();
        data.handler = CommandsC.signal_connect_data (data.download, "filename-suggested",
                                                     (CommandsC.Callback) filename_suggested_cb, data,
                                                     release_data);
    }

    private static void wallpaper_changed (Xdp.Portal portal, GLib.AsyncResult result, string uri) {
        var wallpaper_file = GLib.File.new_for_uri (uri);

        try {
            portal.set_wallpaper.end (result);
        } catch (GLib.Error e) {
            C.warning ("Failed to set wallpaper: %s", e.message);
        }

        wallpaper_file.delete_async.begin (GLib.Priority.DEFAULT, null, (obj, res) => {
            try {
                ((GLib.File) obj).delete_async.end (res);
            } catch (GLib.Error e) {
                C.warning ("Failed to delete downloaded wallpaper file: %s", e.message);
            }
        });
    }

    public static void background_download_completed (Ephy.Download download, Gtk.Window window) {
        unowned Xdp.Portal portal = Ephy.get_portal ();
        var parent_window = Xdp.parent_new_gtk (window);
        unowned string path = download.destination;
        string uri;

        try {
            uri = GLib.Filename.to_uri (path);
        } catch (GLib.ConvertError e) {
            C.warning ("Could not convert filename `%s` to uri: %s", path, e.message);
            return;
        }

        portal.set_wallpaper.begin (parent_window, uri,
                                    Xdp.WallpaperFlags.BACKGROUND | Xdp.WallpaperFlags.PREVIEW,
                                    null, (obj, result) => {
            wallpaper_changed ((Xdp.Portal) obj, result, uri);
        });
    }

    public static bool context_is_link (WebKit.HitTestResult hit_test_result) {
        return (hit_test_result.get_context () & WebKit.HitTestResultContext.LINK) != 0;
    }
}

public void context_cmd_link_in_new_window (GLib.SimpleAction? action, GLib.Variant? parameter, void* user_data) {
    CmdContext.view_in_destination ((Ephy.Window) user_data, "link-uri", CmdLinkDestination.NEW_WINDOW);
}

public void context_cmd_media_in_new_window (GLib.SimpleAction? action, GLib.Variant? parameter, void* user_data) {
    CmdContext.view_in_destination ((Ephy.Window) user_data, "media-uri", CmdLinkDestination.NEW_WINDOW);
}

public void context_cmd_copy_link_address (GLib.SimpleAction? action, GLib.Variant? parameter, void* user_data) {
    unowned Ephy.Window window = (Ephy.Window) user_data;
    unowned WebKit.HitTestResult hit_test_result = window.get_context_event ();
    assert (hit_test_result != null);

    if (CmdContext.context_is_link (hit_test_result)) {
        unowned string address = hit_test_result.get_link_uri ();

        if (address.has_prefix ("mailto:"))
            address = address.offset (7);

        CmdContext.copy_to_clipboard (window, address);
    }
}

public void context_cmd_send_via_email (GLib.SimpleAction? action, GLib.Variant? parameter, void* user_data) {
    unowned Ephy.Window window = (Ephy.Window) user_data;
    unowned WebKit.HitTestResult hit_test_result = window.get_context_event ();
    assert (hit_test_result != null);

    unowned string? label;
    unowned string address;

    if (CmdContext.context_is_link (hit_test_result)) {
        label = hit_test_result.get_link_label ();
        address = hit_test_result.get_link_uri ();
    } else {
        unowned Ephy.Embed embed = window.active_child;
        assert (embed != null);

        label = embed.title;
        address = embed.web_view.get_address ();
    }

    var subject = label != null ? GLib.Uri.escape_string (label, null, true) : "";
    var body = GLib.Uri.escape_string (address, null, true);
    var command = "mailto:?Subject=" + subject + "&Body=" + body;

    var launcher = new Gtk.UriLauncher (command);
    launcher.launch.begin (window, null, (obj, result) => {
        unowned Gtk.UriLauncher source = (Gtk.UriLauncher) obj;
        try {
            source.launch.end (result);
        } catch (GLib.Error e) {
            C.warning ("Failed to launch %s: %s", source.get_uri (), e.message);
        }
    });
}

public void context_cmd_download_link_as (GLib.SimpleAction? action, GLib.Variant? parameter, void* user_data) {
    CmdContext.save_property_url ((Ephy.Window) user_data, "link-uri");
}

public void context_cmd_save_image_as (GLib.SimpleAction? action, GLib.Variant? parameter, void* user_data) {
    CmdContext.save_property_url ((Ephy.Window) user_data, "image-uri");
}

public void context_cmd_save_media_as (GLib.SimpleAction? action, GLib.Variant? parameter, void* user_data) {
    CmdContext.save_property_url ((Ephy.Window) user_data, "media-uri");
}

public void context_cmd_set_image_as_background (GLib.SimpleAction? action, GLib.Variant? parameter, void* user_data) {
    unowned Ephy.Window window = (Ephy.Window) user_data;
    unowned WebKit.HitTestResult hit_test_result = window.get_context_event ();
    assert (hit_test_result != null);

    unowned string location = hit_test_result.get_image_uri ();

    var download = new Ephy.Download.for_uri_internal (location);

    var basename = GLib.Path.get_basename (location);
    var base_converted = CommandsC.filename_from_utf8 (basename);
    var dest = GLib.Path.build_filename (GLib.Environment.get_user_special_dir (GLib.UserDirectory.DOWNLOAD), base_converted);

    download.destination = dest;
    Ephy.EmbedShell.get_default ().get_downloads_manager ().add_download (download);

    C.signal_connect_object (download, "completed",
                             (GLib.Callback) CmdContext.background_download_completed, window, 0);
}

public void context_cmd_copy_image_location (GLib.SimpleAction? action, GLib.Variant? parameter, void* user_data) {
    CmdContext.copy_location ((Ephy.Window) user_data, "image-uri");
}

public void context_cmd_copy_media_location (GLib.SimpleAction? action, GLib.Variant? parameter, void* user_data) {
    CmdContext.copy_location ((Ephy.Window) user_data, "media-uri");
}

public void context_cmd_link_in_new_tab (GLib.SimpleAction? action, GLib.Variant? parameter, void* user_data) {
    CmdContext.view_in_destination ((Ephy.Window) user_data, "link-uri", CmdLinkDestination.NEW_TAB);
}

public void context_cmd_view_image_in_new_tab (GLib.SimpleAction? action, GLib.Variant? parameter, void* user_data) {
    CmdContext.view_in_destination ((Ephy.Window) user_data, "image-uri", CmdLinkDestination.NEW_TAB);
}

public void context_cmd_media_in_new_tab (GLib.SimpleAction? action, GLib.Variant? parameter, void* user_data) {
    CmdContext.view_in_destination ((Ephy.Window) user_data, "media-uri", CmdLinkDestination.NEW_TAB);
}

public void context_cmd_link_in_incognito_window (GLib.SimpleAction? action, GLib.Variant? parameter, void* user_data) {
    unowned WebKit.HitTestResult hit_test_result = ((Ephy.Window) user_data).get_context_event ();
    assert (hit_test_result != null);

    Ephy.open_incognito_window (hit_test_result.get_link_uri ());
}

public void context_cmd_search_selection (GLib.SimpleAction? action, GLib.Variant? parameter, void* user_data) {
    unowned Ephy.Window window = (Ephy.Window) user_data;
    unowned Ephy.Embed embed = window.active_child;
    assert (embed is Ephy.Embed);

    var search_url = Ephy.embed_utils_autosearch_address (parameter.get_string ());
    unowned Ephy.Embed new_embed = Ephy.Shell.get_default ().new_tab (window, embed,
                                                                           Ephy.NewTabFlags.APPEND_AFTER | Ephy.NewTabFlags.JUMP);
    new_embed.web_view.load_url (search_url);

    new_embed.web_view.grab_focus ();
}

public void context_cmd_open_selection (GLib.SimpleAction? action, GLib.Variant? parameter, void* user_data) {
    unowned Ephy.Embed embed = ((Ephy.Window) user_data).active_child;
    assert (embed is Ephy.Embed);

    embed.web_view.load_url (parameter.get_string ());
}

public void context_cmd_open_selection_in_new_tab (GLib.SimpleAction? action, GLib.Variant? parameter, void* user_data) {
    unowned Ephy.Window window = (Ephy.Window) user_data;
    Ephy.NewTabFlags flags = Ephy.NewTabFlags.APPEND_AFTER;

    unowned Ephy.Embed embed = window.active_child;
    assert (embed is Ephy.Embed);

    unowned string open_term = parameter.get_string ();
    if (CmdContext.switch_to_new_tab ())
        flags |= Ephy.NewTabFlags.JUMP;

    unowned Ephy.Embed new_embed = Ephy.Shell.get_default ().new_tab (window, embed, flags);
    unowned Ephy.WebView web_view = new_embed.web_view;
    web_view.load_url (open_term);

    if (CmdContext.switch_to_new_tab ())
        web_view.grab_focus ();
}

public void context_cmd_open_selection_in_new_window (GLib.SimpleAction? action, GLib.Variant? parameter, void* user_data) {
    unowned Ephy.Embed embed = ((Ephy.Window) user_data).active_child;
    assert (embed is Ephy.Embed);

    unowned string open_term = parameter.get_string ();
    unowned Ephy.Embed new_embed = Ephy.Shell.get_default ().new_tab (new Ephy.Window (), embed,
                                                                           (Ephy.NewTabFlags) 0);
    new_embed.web_view.load_url (open_term);
}

public void context_cmd_open_selection_in_incognito_window (GLib.SimpleAction? action, GLib.Variant? parameter, void* user_data) {
    Ephy.open_incognito_window (parameter.get_string ());
}

public void context_cmd_add_link_to_bookmarks (GLib.SimpleAction? action, GLib.Variant? parameter, void* user_data) {
    unowned Ephy.Window window = (Ephy.Window) user_data;
    unowned WebKit.HitTestResult hit_test_result = window.get_context_event ();
    assert (hit_test_result != null);

    if (CmdContext.context_is_link (hit_test_result)) {
        unowned string address = hit_test_result.get_link_uri ();

        var dialog = new Ephy.BookmarkProperties.for_link ((Ephy.Window) (GLib.Object) window, address);
        dialog.present (window);
    }
}
