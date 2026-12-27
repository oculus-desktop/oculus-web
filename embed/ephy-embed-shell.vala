/*
 *  Copyright © 2000-2003 Marco Pesenti Gritti
 *  Copyright © 2003, 2004, 2005 Christian Persch
 *  Copyright © 2004 Crispin Flowerday
 *  Copyright © 2004 Adam Hooper
 *  Copyright © 2012 Igalia S.L.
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

public enum EmbedShellMode {
    BROWSER,
    STANDALONE,
    PRIVATE,
    INCOGNITO,
    APPLICATION,
    TEST,
    SEARCH_PROVIDER,
    AUTOMATION,
    KIOSK
}

public class EmbedShell : Adw.Application {
    private const string PAGE_SETUP_FILENAME = "page-setup-gtk.ini";
    private const string PRINT_SETTINGS_FILENAME = "print-settings.ini";

    /* globally accessible singleton */
    private static unowned Ephy.EmbedShell? embed_shell = null;

    private WebKit.WebContext? web_context;
    private WebKit.NetworkSession? network_session;
    private Ephy.HistoryService? global_history_service;
    private Ephy.Encodings? encodings;
    private Gtk.PageSetup? page_setup;
    private Gtk.PrintSettings? print_settings;
    private Ephy.DownloadsManager? downloads_manager;
    private Ephy.PermissionsManager? permissions_manager;
    private Ephy.PasswordManager? password_manager;
    private Ephy.CloudSync? cloud_sync;
    private Ephy.MauborgneSync? mauborgne_sync;
    private Ephy.AboutHandler? about_handler;
    private Ephy.ViewSourceHandler? source_handler;
    private Ephy.ReaderHandler? reader_handler;
    private string? guid;
    private Ephy.FiltersManager? filters_manager;
    private Ephy.SearchEngineManager? search_engine_manager;
    private GLib.Cancellable? cancellable;

    public Ephy.EmbedShellMode mode { get; construct; default = Ephy.EmbedShellMode.BROWSER; }

    /* Emitted when the session finishes restoring a window */
    [Signal (run = "first")]
    public signal void window_restored ();

    /* Emitted every time a new EphyWebView is created */
    public signal void web_view_created (Ephy.WebView view);

    /* Emitted when a form in a web page gains focus */
    [Signal (run = "first")]
    public signal void password_form_focused (uint64 page_id, bool insecure_form_action);

    /* Emitted when a Password Save request has been received, and the UI should
     * provide the user with a prompt of some form. The data is an
     * EphyPasswordRequestData, which the handler frees. */
    [Signal (run = "first")]
    public signal void password_form_submitted (void* data);

    /* Emitted when the user double clicks on:
     * 1. A fillable input element
     * 2. An input element where its form has fillable fields
     */
    [Signal (run = "first")]
    public signal void autofill (uint64 page_id,
                                 uint64 frame_id,
                                 string? css_selector,
                                 bool is_fillable_element,
                                 bool has_personal_fields,
                                 bool has_card_fields,
                                 uint64 element_x,
                                 uint64 element_y,
                                 uint64 element_width,
                                 uint64 element_height);

    public override void constructed () {
        assert (embed_shell == null);
        embed_shell = this;

        base.constructed ();

        guid = GLib.DBus.generate_guid ();

        cancellable = new GLib.Cancellable ();

        create_web_context ();
        create_network_session_if_needed ();

        if (mode != Ephy.EmbedShellMode.SEARCH_PROVIDER) {
            permissions_manager = new Ephy.PermissionsManager ();
            if (mode == Ephy.EmbedShellMode.INCOGNITO)
                permissions_manager.keep_changes_in_memory ();
            filters_manager = new Ephy.FiltersManager (null);
        }
    }

    public override void dispose () {
        if (cancellable != null) {
            cancellable.cancel ();
            cancellable = null;
        }

        encodings = null;
        page_setup = null;
        print_settings = null;
        global_history_service = null;
        about_handler = null;
        reader_handler = null;
        source_handler = null;
        downloads_manager = null;
        if (mauborgne_sync != null) {
            mauborgne_sync.stop ();
            mauborgne_sync = null;
        }
        if (cloud_sync != null) {
            cloud_sync.stop ();
            cloud_sync = null;
        }
        password_manager = null;
        permissions_manager = null;
        web_context = null;
        network_session = null;
        guid = null;
        filters_manager = null;
        search_engine_manager = null;

        base.dispose ();
    }

    private unowned Ephy.WebView? get_view_for_page_id (uint64 page_id, string origin) {
        foreach (unowned Gtk.Window window in get_windows ()) {
            if (!(window is Ephy.EmbedContainer))
                continue;

            foreach (unowned Ephy.Embed embed in ((Ephy.EmbedContainer) window).get_children ()) {
                unowned Ephy.WebView view = embed.web_view;

                if (view.get_page_id () != page_id)
                    continue;

                string? real_origin = Ephy.uri_to_security_origin (view.get_uri ());

                if (real_origin != origin) {
                    C.debug ("Extension's origin '%s' doesn't match real origin '%s'", origin, real_origin);
                    return null;
                }

                return view;
            }
        }

        return null;
    }

    private static string? property_to_string_or_null (JSC.Value value, string name) {
        var prop = value.object_get_property (name);
        if (prop.is_null () || prop.is_undefined ())
            return null;
        return prop.to_string ();
    }

    private static uint64 property_to_uint64 (JSC.Value value, string name) {
        return (uint64) value.object_get_property (name).to_double ();
    }

    private static bool property_to_boolean (JSC.Value value, string name) {
        return value.object_get_property (name).to_boolean ();
    }

    private static int property_to_int (JSC.Value value, string name) {
        return (int) value.object_get_property (name).to_double ();
    }

    private void password_form_focused_message_received_cb (WebKit.UserContentManager manager, JSC.Value message) {
        uint64 page_id;
        bool insecure_form_action;

        try {
            var variant = GLib.Variant.parse (new GLib.VariantType ("(tb)"), message.to_string ());
            variant.get ("(tb)", out page_id, out insecure_form_action);
        } catch (GLib.VariantParseError e) {
            C.warning ("Failed to parse password form message: %s", e.message);
            return;
        }

        password_form_focused (page_id, insecure_form_action);
    }

    private void history_service_query_urls_cb (Ephy.HistoryService service, GLib.AsyncResult result) {
        GLib.List<Ephy.HistoryURL> urls;

        try {
            urls = service.query_urls_finish (result);
        } catch (GLib.Error error) {
            if (!(error is GLib.IOError.CANCELLED))
                C.warning ("Failed to query overview URLs: %s", error.message);
            return;
        }

        var builder = new GLib.VariantBuilder (new GLib.VariantType ("a(ssb)"));
        foreach (unowned Ephy.HistoryURL url in urls) {
            builder.add ("(ssb)", url.url, url.title, url.pinned);
            schedule_thumbnail_update (url);
        }

        web_context.send_message_to_all_extensions (new WebKit.UserMessage ("History.SetURLs", builder.end ()));
    }

    /* The history callbacks are made in static methods so that a pending query does not keep the shell
     * alive: disposing it cancels them instead */
    private static void query_overview_urls (Ephy.EmbedShell shell) {
        unowned Ephy.EmbedShell self = shell;
        var query = Ephy.history_query_new_for_overview ();

        self.global_history_service.query_urls (query, self.cancellable, (source, result) => {
            self.history_service_query_urls_cb ((Ephy.HistoryService) source, result);
        });
    }

    private static void hide_url (Ephy.EmbedShell shell, string url) {
        unowned Ephy.EmbedShell self = shell;

        self.global_history_service.set_url_hidden (url, true, self.cancellable, (source, result) => {
            try {
                ((Ephy.HistoryService) source).set_url_hidden_finish (result);
            } catch (GLib.Error error) {
                if (!(error is GLib.IOError.CANCELLED))
                    C.warning ("Failed to hide URL: %s", error.message);
                return;
            }

            self.update_overview_urls ();
        });
    }

    private static void pin_url (Ephy.EmbedShell shell, string url, bool pinned) {
        unowned Ephy.EmbedShell self = shell;

        self.global_history_service.set_url_pinned (url, pinned, self.cancellable, (source, result) => {
            try {
                ((Ephy.HistoryService) source).set_url_pinned_finish (result);
            } catch (GLib.Error error) {
                if (!(error is GLib.IOError.CANCELLED))
                    C.warning ("Failed to pin/unpin URL: %s", error.message);
                return;
            }

            self.update_overview_urls ();
        });
    }

    public void update_overview_urls () {
        query_overview_urls (this);
    }

    private void history_service_urls_visited_cb (Ephy.HistoryService history) {
        update_overview_urls ();
    }

    private void overview_message_received_cb (WebKit.UserContentManager manager, JSC.Value message) {
        var url_to_remove = message.to_string ();

        hide_url (this, url_to_remove);

        unowned Gtk.Window? window = get_active_window ();
        if (window != null)
            window.activate_action ("win.show-overview-undo-toast", "s", url_to_remove);
    }

    private void autofill_askuser_received_cb (WebKit.UserContentManager manager, JSC.Value value) {
        uint64 page_id = property_to_uint64 (value, "pageId");
        uint64 frame_id = property_to_uint64 (value, "frameId");
        string? selector = property_to_string_or_null (value, "selector");
        bool is_fillable_element = property_to_boolean (value, "isFillableElement");
        bool has_personal_fields = property_to_boolean (value, "hasPersonalFields");
        bool has_card_fields = property_to_boolean (value, "hasCardFields");
        uint64 x = property_to_uint64 (value, "x");
        uint64 y = property_to_uint64 (value, "y");
        uint64 element_width = property_to_uint64 (value, "width");
        uint64 element_height = property_to_uint64 (value, "height");

        autofill (page_id, frame_id, selector, is_fillable_element, has_personal_fields, has_card_fields,
                  x, y, element_width, element_height);
    }

    private void overview_pin_message_received_cb (WebKit.UserContentManager manager, JSC.Value message) {
        string? url = property_to_string_or_null (message, "url");
        bool pinned = property_to_boolean (message, "pinned");

        if (url != null)
            pin_url (this, url, pinned);
    }

    private void password_manager_save_real (JSC.Value value, bool is_request) {
        string? origin = property_to_string_or_null (value, "origin");
        string? target_origin = property_to_string_or_null (value, "targetOrigin");
        string? username = property_to_string_or_null (value, "username");
        string? password = property_to_string_or_null (value, "password");
        string? username_field = property_to_string_or_null (value, "usernameField");
        string? password_field = property_to_string_or_null (value, "passwordField");
        bool is_new = property_to_boolean (value, "isNew");
        uint64 page_id = property_to_uint64 (value, "pageID");

        /* Both origin and target origin are required. */
        if (origin == null || target_origin == null)
            return;

        /* Password is required; password_field may be NULL for inputs without name/id. */
        if (password == null)
            return;

        /* The username is required if username field is present. */
        if (username == null)
            username_field = null;

        /* This also sanity checks that a page isn't saving websites for
         * other origins. Remember the request comes from the untrusted web
         * process and we have to make sure it's not being evil here. This
         * could also happen even without malice if the origin of a subframe
         * doesn't match the origin of the main frame (in which case we'll
         * refuse to save the password).
         */
        unowned Ephy.WebView? view = get_view_for_page_id (page_id, origin);
        if (view == null)
            return;

        /* Since we're automatically storing the password, no user interaction is required,
         * so we don't need to send the data anywhere */
        if (!is_request) {
            password_manager.save (origin, target_origin, username, username, password,
                                   username_field, password_field, is_new);
            Ephy.offer_password_sync.begin (view.get_root () as Gtk.Window);
            return;
        }

        /* User interaction is required, so whatever is handling the EmbedShell should
         * handle the request + saving the password */
        var request_data = new Ephy.PasswordRequestData ();
        request_data.origin = (owned) origin;
        request_data.target_origin = (owned) target_origin;
        request_data.username = (owned) username;
        request_data.password = (owned) password;
        request_data.usernameField = (owned) username_field;
        request_data.passwordField = (owned) password_field;
        request_data.isNew = is_new;
        password_form_submitted ((void*) (owned) request_data);
    }

    private void password_manager_save_received_cb (WebKit.UserContentManager manager, JSC.Value message) {
        password_manager_save_real (message, false);
    }

    private void password_manager_request_save_received_cb (WebKit.UserContentManager manager, JSC.Value message) {
        password_manager_save_real (message, true);
    }

    private void password_manager_show_menu_received_cb (WebKit.UserContentManager manager, JSC.Value message) {
        string? origin = property_to_string_or_null (message, "origin");
        string? selected = property_to_string_or_null (message, "selected");
        uint64 page_id = property_to_uint64 (message, "pageID");
        uint64 frame_id = property_to_uint64 (message, "frameID");
        var users_prop = message.object_get_property ("users");

        if (origin == null || !users_prop.is_array ())
            return;

        unowned Ephy.WebView? view = get_view_for_page_id (page_id, origin);
        if (view == null)
            return;

        string[] users = {};
        int32 len = users_prop.object_get_property ("length").to_int32 ();

        for (int32 i = 0; i < len; i++) {
            var item = users_prop.object_get_property_at_index ((uint) i);
            if (item != null && item.is_string ())
                users += item.to_string ();
        }

        Ephy.PasswordPopover.show_users (view, frame_id, origin, users, selected,
                                         property_to_int (message, "x"), property_to_int (message, "y"),
                                         property_to_int (message, "width"), property_to_int (message, "height"));
    }

    private void password_manager_show_generate_received_cb (WebKit.UserContentManager manager, JSC.Value message) {
        string? origin = property_to_string_or_null (message, "origin");
        uint64 page_id = property_to_uint64 (message, "pageID");
        uint64 frame_id = property_to_uint64 (message, "frameID");

        if (origin == null)
            return;

        unowned Ephy.WebView? view = get_view_for_page_id (page_id, origin);
        if (view == null)
            return;

        Ephy.PasswordPopover.show_generate (view, frame_id,
                                            property_to_int (message, "x"), property_to_int (message, "y"),
                                            property_to_int (message, "width"), property_to_int (message, "height"));
    }

    private void history_service_url_title_changed_cb (Ephy.HistoryService service, string url, string title) {
        web_context.send_message_to_all_extensions (new WebKit.UserMessage ("History.SetURLTitle",
                                                                            new GLib.Variant ("(ss)", url, title)));
    }

    private void history_service_url_deleted_cb (Ephy.HistoryService service, Ephy.HistoryURL url) {
        web_context.send_message_to_all_extensions (new WebKit.UserMessage ("History.DeleteURL",
                                                                            new GLib.Variant.string (url.url)));
    }

    private void history_service_host_deleted_cb (Ephy.HistoryService service, string deleted_url) {
        string? host = null;

        try {
            host = GLib.Uri.parse (deleted_url, GLib.UriFlags.PARSE_RELAXED).get_host ();
        } catch (GLib.UriError e) {
        }

        if (host == null)
            return;

        web_context.send_message_to_all_extensions (new WebKit.UserMessage ("History.DeleteHost",
                                                                            new GLib.Variant.string (host)));
    }

    private void history_service_cleared_cb (Ephy.HistoryService service) {
        web_context.send_message_to_all_extensions (new WebKit.UserMessage ("History.Clear", null));
    }

    public void set_thumbnail_path (string url, string path) {
        web_context.send_message_to_all_extensions (new WebKit.UserMessage ("History.SetURLThumbnail",
                                                                            new GLib.Variant ("(ss)", url, path)));
    }

    /* Static so that a pending snapshot does not keep the shell alive */
    private static void request_snapshot (string url, GLib.Cancellable? cancellable) {
        string url_copy = url;

        Ephy.SnapshotService.get_default ().get_snapshot_path_for_url_async (url, cancellable, (source, result) => {
            try {
                string? snapshot = ((Ephy.SnapshotService) source).get_snapshot_path_for_url_finish (result);
                if (snapshot != null)
                    Ephy.EmbedShell.get_default ().set_thumbnail_path (url_copy, snapshot);
            } catch (GLib.Error error) {
                /* Bad luck, not something to warn about. */
                if (!(error is GLib.IOError.CANCELLED))
                    GLib.info ("Failed to get snapshot for URL %s: %s", url_copy, error.message);
            }
        });
    }

    public void schedule_thumbnail_update (Ephy.HistoryURL url) {
        unowned string? snapshot = Ephy.SnapshotService.get_default ().lookup_cached_snapshot_path (url.url);

        if (snapshot != null)
            set_thumbnail_path (url.url, snapshot);
        else
            request_snapshot (url.url, cancellable);
    }

    public unowned Ephy.HistoryService get_global_history_service () {
        if (global_history_service == null) {
            Ephy.SQLiteConnectionMode connection_mode;

            if (mode == Ephy.EmbedShellMode.INCOGNITO ||
                mode == Ephy.EmbedShellMode.AUTOMATION ||
                mode == Ephy.EmbedShellMode.SEARCH_PROVIDER)
                connection_mode = Ephy.SQLiteConnectionMode.MEMORY;
            else
                connection_mode = Ephy.SQLiteConnectionMode.READWRITE;

            var filename = GLib.Path.build_filename (Ephy.profile_dir (), Defines.EPHY_HISTORY_FILE);
            global_history_service = new Ephy.HistoryService (filename, connection_mode);

            global_history_service.urls_visited.connect (history_service_urls_visited_cb);
            global_history_service.url_title_changed.connect (history_service_url_title_changed_cb);
            global_history_service.url_deleted.connect (history_service_url_deleted_cb);
            global_history_service.host_deleted.connect (history_service_host_deleted_cb);
            global_history_service.cleared.connect (history_service_cleared_cb);
        }

        return global_history_service;
    }

    public unowned Ephy.Encodings get_encodings () {
        if (encodings == null)
            encodings = (Ephy.Encodings) GLib.Object.new (typeof (Ephy.Encodings));

        return encodings;
    }

    public void restored_window () {
        window_restored ();
    }

    private void about_request_cb (WebKit.URISchemeRequest request) {
        about_handler.handle_request (request);
    }

    private void source_request_cb (WebKit.URISchemeRequest request) {
        source_handler.handle_request (request);
    }

    private void reader_request_cb (WebKit.URISchemeRequest request) {
        reader_handler.handle_request (request);
    }

    private static void ephy_resource_request_cb (WebKit.URISchemeRequest request) {
        unowned string path = request.get_path ();
        size_t size;

        try {
            GLib.resources_get_info (path, GLib.ResourceLookupFlags.NONE, out size, null);
        } catch (GLib.Error error) {
            request.finish_error (error);
            return;
        }

        unowned string uri = request.get_web_view ().get_uri ();

        /* ephy-resource:// requests bypass CORS in order to allow custom schemes to
         * access ephy-resource://. Accordingly, we need some custom security to
         * prevent websites from directly accessing ephy-resource://.
         *
         * We'll have to leave open /page-icons and /page-templates since they are
         * needed for our alternate HTML error pages.
         */
        if (uri.has_prefix ("ephy-resource:") ||
            path.has_prefix ("/com/oculusdesktop/web/page-icons/") ||
            path.has_prefix ("/com/oculusdesktop/web/page-templates/") ||
            (uri.has_prefix ("ephy-reader:") && path.has_prefix ("/com/oculusdesktop/web/readability/")) ||
            (uri.has_prefix (Defines.EPHY_VIEW_SOURCE_SCHEME + ":") && path.has_prefix ("/com/oculusdesktop/web/highlightjs/"))) {
            try {
                var stream = GLib.resources_open_stream (path, GLib.ResourceLookupFlags.NONE);
                request.finish (stream, (int64) size, null);
            } catch (GLib.Error error) {
                request.finish_error (error);
            }
            return;
        }

        request.finish_error (new WebKit.NetworkError.FAILED (_("URI %s not authorized to access Oculus Web resource %s").printf (uri, path)));
    }

    private bool is_private_profile_mode () {
        return mode == Ephy.EmbedShellMode.PRIVATE ||
               mode == Ephy.EmbedShellMode.INCOGNITO ||
               mode == Ephy.EmbedShellMode.AUTOMATION;
    }

    public bool should_remember_passwords () {
        return !is_private_profile_mode () &&
               Ephy.settings_get (Prefs.EPHY_PREFS_WEB_SCHEMA).get_boolean (Prefs.EPHY_PREFS_WEB_REMEMBER_PASSWORDS);
    }

    private void on_initialize_web_process_extensions (WebKit.WebContext context) {
        if (Config.DEVELOPER_MODE != 0)
            context.set_web_process_extensions_directory (Config.BUILD_ROOT + "/embed/web-process-extension");
        else
            context.set_web_process_extensions_directory (Config.EPHY_WEB_PROCESS_EXTENSIONS_DIR);

        unowned string? profile = Ephy.profile_dir_is_default () ? null : Ephy.profile_dir ();

        context.set_web_process_extensions_initialization_user_data (new GLib.Variant ("(smsbu)",
                                                                                       guid,
                                                                                       profile,
                                                                                       should_remember_passwords (),
                                                                                       Ephy.Passkeys.features ()));
    }

    private void on_initialize_notification_permissions (WebKit.WebContext context) {
        EmbedC.web_context_initialize_notification_permissions (
            context,
            permissions_manager.get_permitted_origins (Ephy.PermissionType.SHOW_NOTIFICATIONS),
            permissions_manager.get_denied_origins (Ephy.PermissionType.SHOW_NOTIFICATIONS));
    }

    private void create_network_session_if_needed () {
        if (mode == Ephy.EmbedShellMode.AUTOMATION) {
            network_session = web_context.get_network_session_for_automation ();
        } else if (mode == Ephy.EmbedShellMode.INCOGNITO) {
            network_session = new WebKit.NetworkSession.ephemeral ();
        } else {
            network_session = new WebKit.NetworkSession (Ephy.profile_dir (), Ephy.cache_dir ());
            network_session.set_persistent_credential_storage_enabled (false);
        }

        network_session.set_itp_enabled (Ephy.settings_get (Prefs.EPHY_PREFS_WEB_SCHEMA).get_boolean (Prefs.EPHY_PREFS_WEB_ENABLE_ITP));
    }

    private void create_web_context () {
        web_context = (WebKit.WebContext) GLib.Object.new (typeof (WebKit.WebContext));

        if (mode == Ephy.EmbedShellMode.AUTOMATION)
            web_context.set_automation_allowed (true);
    }

    private void download_started_cb (WebKit.NetworkSession session, WebKit.Download download) {
        /* Is download locked down? */
        if (Ephy.settings_get (Prefs.EPHY_PREFS_LOCKDOWN_SCHEMA).get_boolean (Prefs.EPHY_PREFS_LOCKDOWN_SAVE_TO_DISK) ||
            mode == Ephy.EmbedShellMode.KIOSK) {
            download.cancel ();
            return;
        }

        /* Only create an EphyDownload for the WebKitDownload if it doesn't exist yet.
         * This can happen when the download has been started automatically by WebKit,
         * due to a context menu action or policy checker decision. Downloads started
         * explicitly by Oculus Web are marked with ephy-download-set GObject data.
         */
        if (download.get_data<void*> ("ephy-download-set") != null)
            return;

        var ephy_download = new Ephy.Download (download);
        if (downloads_manager != null)
            downloads_manager.add_download (ephy_download);
    }

    private void remember_passwords_setting_changed_cb (GLib.Settings settings, string key) {
        web_context.send_message_to_all_extensions (new WebKit.UserMessage ("PasswordManager.SetShouldRememberPasswords",
                                                                            new GLib.Variant.boolean (should_remember_passwords ())));
    }

    private void enable_itp_setting_changed_cb (GLib.Settings settings, string key) {
        network_session.set_itp_enabled (settings.get_boolean (Prefs.EPHY_PREFS_WEB_ENABLE_ITP));
    }

    private void add_path_to_sandbox_or_die (string path) {
        try {
            Ephy.ensure_dir_exists (path);
        } catch (GLib.Error error) {
            GLib.error ("Failed to create directory %s: %s", path, error.message);
        }

        web_context.add_path_to_sandbox (path, true);
    }

    /* The scheme handlers must not keep a reference to the shell, or it would never be disposed */
    private static void register_scheme_handlers (Ephy.EmbedShell shell) {
        unowned Ephy.EmbedShell self = shell;
        unowned WebKit.WebContext context = self.web_context;
        unowned WebKit.SecurityManager security_manager = context.get_security_manager ();

        /* about: URIs handler */
        self.about_handler = (Ephy.AboutHandler) GLib.Object.new (typeof (Ephy.AboutHandler));
        context.register_uri_scheme (Defines.EPHY_ABOUT_SCHEME, (request) => { self.about_request_cb (request); });
        security_manager.register_uri_scheme_as_display_isolated (Defines.EPHY_ABOUT_SCHEME);
        /* Register about scheme as local so that it can contain file resources */
        security_manager.register_uri_scheme_as_local (Defines.EPHY_ABOUT_SCHEME);

        /* view source handler */
        self.source_handler = (Ephy.ViewSourceHandler) GLib.Object.new (typeof (Ephy.ViewSourceHandler));
        context.register_uri_scheme (Defines.EPHY_VIEW_SOURCE_SCHEME, (request) => { self.source_request_cb (request); });
        security_manager.register_uri_scheme_as_display_isolated (Defines.EPHY_VIEW_SOURCE_SCHEME);

        /* reader mode handler */
        self.reader_handler = (Ephy.ReaderHandler) GLib.Object.new (typeof (Ephy.ReaderHandler));
        context.register_uri_scheme (Defines.EPHY_READER_SCHEME, (request) => { self.reader_request_cb (request); });
        security_manager.register_uri_scheme_as_display_isolated (Defines.EPHY_READER_SCHEME);

        /* ephy-resource handler */
        context.register_uri_scheme ("ephy-resource", ephy_resource_request_cb);
        security_manager.register_uri_scheme_as_secure ("ephy-resource");
    }

    public override void startup () {
        base.startup ();

        add_path_to_sandbox_or_die (Ephy.profile_dir ());
        add_path_to_sandbox_or_die (Ephy.cache_dir ());
        add_path_to_sandbox_or_die (Ephy.config_dir ());

        if (Config.DEVELOPER_MODE != 0)
            add_path_to_sandbox_or_die (Config.BUILD_ROOT);

        web_context.initialize_web_process_extensions.connect (on_initialize_web_process_extensions);
        web_context.initialize_notification_permissions.connect (on_initialize_notification_permissions);

        password_manager = new Ephy.PasswordManager ();
        start_password_sync ();

        unowned WebKit.WebsiteDataManager data_manager = network_session.get_website_data_manager ();
        data_manager.set_favicons_enabled (true);

        register_scheme_handlers (this);

        /* Store cookies in moz-compatible SQLite format */
        if (!network_session.is_ephemeral) {
            unowned WebKit.CookieManager cookie_manager = network_session.get_cookie_manager ();
            var filename = GLib.Path.build_filename (Ephy.profile_dir (), "cookies.sqlite");
            cookie_manager.set_persistent_storage (filename, WebKit.CookiePersistentStorage.SQLITE);
        }

        network_session.download_started.connect (download_started_cb);

        unowned GLib.Settings web = Ephy.settings_get (Prefs.EPHY_PREFS_WEB_SCHEMA);

        web.changed["enable-itp"].connect (enable_itp_setting_changed_cb);

        if (!is_private_profile_mode ())
            web.changed["remember-passwords"].connect (remember_passwords_setting_changed_cb);
    }

    private void start_password_sync () {
        if (mode == Ephy.EmbedShellMode.SEARCH_PROVIDER || mode == Ephy.EmbedShellMode.AUTOMATION)
            return;

        cloud_sync = new Ephy.CloudSync ();
        cloud_sync.start.begin ();

        if (is_private_profile_mode ())
            return;

        /* Web apps share the saved passwords, so only the browser merges them */
        string? state = mode == Ephy.EmbedShellMode.APPLICATION
                        ? null : GLib.Path.build_filename (Ephy.profile_dir (), "mauborgne-sync.json");
        mauborgne_sync = new Ephy.MauborgneSync (password_manager, cloud_sync, state);
        mauborgne_sync.start.begin ();
    }

    /* Whether a password saved now goes to Mauborgne as well. Never from a private window. */
    public bool syncs_passwords () {
        return mauborgne_sync != null && cloud_sync.enabled;
    }

    public unowned Ephy.CloudSync? get_cloud_sync () {
        return cloud_sync;
    }

    public override void shutdown () {
        base.shutdown ();

        Ephy.embed_prefs_get_settings ().unref ();
        Ephy.embed_utils_shutdown ();
    }

    public static new unowned Ephy.EmbedShell get_default () {
        return embed_shell;
    }

    public void set_page_setup (Gtk.PageSetup? setup) {
        page_setup = setup != null ? setup : new Gtk.PageSetup ();

        try {
            page_setup.to_file (GLib.Path.build_filename (Ephy.profile_dir (), PAGE_SETUP_FILENAME));
        } catch (GLib.Error e) {
        }
    }

    public unowned Gtk.PageSetup get_page_setup () {
        if (page_setup == null) {
            try {
                page_setup = new Gtk.PageSetup.from_file (GLib.Path.build_filename (Ephy.profile_dir (), PAGE_SETUP_FILENAME));
            } catch (GLib.Error e) {
                /* If that still didn't work, create a new, empty one */
                page_setup = new Gtk.PageSetup ();
            }
        }

        return page_setup;
    }

    public void set_print_settings (Gtk.PrintSettings? settings) {
        print_settings = settings != null ? settings : new Gtk.PrintSettings ();

        if (settings == null)
            return;

        try {
            settings.to_file (GLib.Path.build_filename (Ephy.profile_dir (), PRINT_SETTINGS_FILENAME));
        } catch (GLib.Error e) {
        }
    }

    public unowned Gtk.PrintSettings get_print_settings () {
        if (print_settings == null) {
            /* Note: the gtk print settings file format is the same as our
             * legacy one, so no need to migrate here.
             */
            try {
                print_settings = new Gtk.PrintSettings.from_file (GLib.Path.build_filename (Ephy.profile_dir (), PRINT_SETTINGS_FILENAME));
            } catch (GLib.Error e) {
                print_settings = new Gtk.PrintSettings ();
            }
        }

        return print_settings;
    }

    public unowned Ephy.FiltersManager? get_filters_manager () {
        return filters_manager;
    }

    public unowned string get_guid () {
        return guid;
    }

    public unowned WebKit.WebContext get_web_context () {
        return web_context;
    }

    public unowned WebKit.NetworkSession get_network_session () {
        return network_session;
    }

    public unowned Ephy.DownloadsManager get_downloads_manager () {
        if (downloads_manager == null)
            downloads_manager = (Ephy.DownloadsManager) GLib.Object.new (typeof (Ephy.DownloadsManager));
        return downloads_manager;
    }

    public unowned Ephy.PermissionsManager? get_permissions_manager () {
        return permissions_manager;
    }

    public unowned Ephy.SearchEngineManager get_search_engine_manager () {
        if (search_engine_manager == null)
            search_engine_manager = new Ephy.SearchEngineManager ();
        return search_engine_manager;
    }

    public unowned Ephy.PasswordManager? get_password_manager () {
        return password_manager;
    }

    public unowned WebKit.FaviconDatabase get_favicon_database () {
        return network_session.get_website_data_manager ().get_favicon_database ();
    }

    public void register_ucm (WebKit.UserContentManager ucm) {
        /* Warning: message handlers connected here should use the private script
         * world guid to make them unavailable to web content. If a message
         * handler needs to be temporarily accessible to web content in order to
         * implement internal pages, register it using
         * ephy_web_view_register_message_handler() to ensure it is unregistered
         * before any subsequent page load.
         */
        ucm.register_script_message_handler ("overview", guid);
        ucm.script_message_received["overview"].connect (overview_message_received_cb);

        ucm.register_script_message_handler ("overviewPin", guid);
        ucm.script_message_received["overviewPin"].connect (overview_pin_message_received_cb);

        ucm.register_script_message_handler ("passwordFormFocused", guid);
        ucm.script_message_received["passwordFormFocused"].connect (password_form_focused_message_received_cb);

        ucm.register_script_message_handler ("passwordManagerSave", guid);
        ucm.script_message_received["passwordManagerSave"].connect (password_manager_save_received_cb);

        ucm.register_script_message_handler ("passwordManagerRequestSave", guid);
        ucm.script_message_received["passwordManagerRequestSave"].connect (password_manager_request_save_received_cb);

        ucm.register_script_message_handler ("passwordManagerShowMenu", guid);
        ucm.script_message_received["passwordManagerShowMenu"].connect (password_manager_show_menu_received_cb);

        ucm.register_script_message_handler ("passwordManagerShowGenerate", guid);
        ucm.script_message_received["passwordManagerShowGenerate"].connect (password_manager_show_generate_received_cb);

        ucm.register_script_message_handler ("autofillAskUser", guid);
        ucm.script_message_received["autofillAskUser"].connect (autofill_askuser_received_cb);

        /* User Scripts */
        Ephy.embed_prefs_apply_user_style (ucm);
        Ephy.embed_prefs_apply_user_javascript (ucm);
    }

    public void unregister_ucm (WebKit.UserContentManager ucm) {
        const string[] HANDLERS = {
            "overview", "overviewPin", "passwordFormFocused", "passwordManagerSave", "passwordManagerRequestSave",
            "passwordManagerShowMenu", "passwordManagerShowGenerate", "autofillAskUser"
        };

        foreach (unowned string name in HANDLERS)
            ucm.unregister_script_message_handler (name, guid);
    }
}

}
