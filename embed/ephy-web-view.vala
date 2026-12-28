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

[Flags]
[CCode (cprefix = "EPHY_WEB_VIEW_NAV_")]
public enum WebViewNavigationFlags {
    BACK,
    FORWARD
}

[CCode (cprefix = "EPHY_WEB_VIEW_DOCUMENT_")]
public enum WebViewDocumentType {
    HTML,
    XML,
    IMAGE,
    OTHER
}

[CCode (cprefix = "EPHY_WEB_VIEW_ERROR_")]
public enum WebViewErrorPage {
    PAGE_NONE,
    PAGE_NETWORK_ERROR,
    PAGE_CRASH,
    PROCESS_CRASH,
    UNRESPONSIVE_PROCESS,
    INVALID_TLS_CERTIFICATE,
    NO_SUCH_FILE,
    BLOCKED_SITE
}

[Flags]
[CCode (cprefix = "EPHY_WEB_VIEW_")]
public enum WebViewMessageHandler {
    TLS_ERROR_PAGE_MESSAGE_HANDLER,
    RELOAD_PAGE_MESSAGE_HANDLER,
    ABOUT_APPS_MESSAGE_HANDLER,
    BLOCKED_PAGE_MESSAGE_HANDLER
}

/* The state of a wait for the web process to say whether forms were modified */
private class ModifiedFormsWait {
    public uint timeout_id;
}

private class WebAppIcon : GLib.Object {
    public string? uri;
    public string? color;
}

/* Parental controls of Oculus Desktop. Sites blocked for this account don't resolve, which to the browser looks
 * like any other failed load, so the session's family agent is asked whether that is the reason. Where there is
 * no such service the call fails and the usual error page is shown. */
private const string FAMILY_NAME = "com.oculusdesktop.FamilyAgent";
private const string FAMILY_PATH = "/com/oculusdesktop/FamilyAgent";

private class BlockedCheck : GLib.Object {
    /* Not a reference: the view cancels the call when it is disposed */
    public unowned Ephy.WebView view;
    public string uri;
    public Ephy.WebViewErrorPage page;
    public GLib.Error? error;
    /* Looking again while the blocked page is up: only a change matters */
    public bool poll;
}

public sealed class WebView : WebKit.WebView {
    private const string PAGE_TEMPLATE_ERROR = "/com/oculusdesktop/web/page-templates/error.html";
    private const string PAGE_TEMPLATE_ERROR_CSS = "/com/oculusdesktop/web/page-templates/error.css";

    private static uint64 next_uid = 1;

    private Ephy.SecurityLevel _security_level = Ephy.SecurityLevel.TO_BE_DETERMINED;
    private Ephy.WebViewDocumentType _document_type = Ephy.WebViewDocumentType.HTML;
    private Ephy.WebViewNavigationFlags nav_flags;

    /* Flags */
    private bool _is_blank = true;
    private bool is_setting_zoom;
    private bool load_has_failed;
    private bool history_frozen;
    private bool ever_committed;
    private bool in_auth_dialog;
    private bool placeholder_load;

    private string? _address;
    private string? _display_address;
    private string? _typed_address;
    private string? last_committed_address;
    private string? loading_message;
    private string? _link_message;
    private GLib.Icon? _icon;
    private GLib.ListStore? opensearch_engines;

    /* Reader mode */
    private bool _entering_reader_mode;
    private bool reader_mode_available;
    private uint reader_js_timeout;

    /* Local file watch. */
    private Ephy.FileMonitor? file_monitor;

    private unowned Adw.Banner? password_form_banner;

    private unowned Ephy.HistoryService history_service;

    private GLib.Cancellable? cancellable;

    private uint snapshot_timeout_id;
    private string? pending_snapshot_uri;

    private Ephy.HistoryPageVisitType visit_type;

    /* TLS information. */
    private GLib.TlsCertificate? certificate;
    private GLib.TlsCertificateFlags tls_errors;

    private bool loading_error_page;
    private string? tls_error_failing_uri;

    private Ephy.WebViewErrorPage error_page;

    /* Parental controls: asking why a page failed to load, and the address shown as blocked */
    private GLib.Cancellable? blocked_check;
    private string? blocked_uri;
    /* What can be asked: "none" without a linked parent, else "" or the state of the request */
    private string? blocked_request;
    private string? blocked_reason;
    private uint blocked_poll_id;
    private bool allowing_site;

    /* Activity history: the wait for a page to settle, and the address last recorded */
    private uint activity_id;
    private string? activity_uri;

    private Ephy.WebViewMessageHandler message_handlers_to_register;
    private Ephy.WebViewMessageHandler registered_message_handlers;
    private ulong tls_error_page_handler_id;
    private ulong reload_page_handler_id;
    private ulong about_apps_handler_id;
    private ulong allow_site_handler_id;

    private Granite.MessageDialog? unresponsive_process_dialog;
    private uint unresponsive_process_timeout_id;

    private uint64 uid;
    private int location_entry_position;
    private bool location_entry_has_focus;

    private Ephy.ClientCertificateManager? client_certificate_manager;

    /* Autofill */
    private bool popup_enabled = true;

    /* View's current address. This is a percent-encoded URI. */
    public string? address {
        [CCode (cname = "ephy_web_view_get_address_property")]
        get { return _address; }
    }

    /* User typed address for the current view: the text its window's location entry shows when the view
     * is selected. It is cleared when a load starts, unless the user types again meanwhile. */
    public string? typed_address {
        get { return _typed_address; }
        set {
            _typed_address = value;
            notify_property ("typed-address");
        }
    }

    public Ephy.SecurityLevel security_level {
        [CCode (cname = "ephy_web_view_get_security_level_property")]
        get { return _security_level; }
    }

    public Ephy.WebViewDocumentType document_type {
        get { return _document_type; }
    }

    public Ephy.WebViewNavigationFlags navigation {
        get { return nav_flags; }
    }

    /* The message for the statusbar: the hovered link, or else what is being loaded */
    public string? status_message {
        get {
            if (_link_message != null && _link_message != "")
                return _link_message;

            return loading_message;
        }
    }

    /* The URL of the link the mouse is over */
    public string? link_message {
        get { return _link_message; }
    }

    /* The site's favicon */
    public GLib.Icon? icon {
        get { return _icon; }
    }

    public bool is_blank {
        get { return _is_blank; }
    }

    public bool reader_mode {
        get { return reader_mode_available; }
    }

    public string? display_address {
        [CCode (cname = "ephy_web_view_get_display_address_property")]
        get { return _display_address; }
    }

    public bool entering_reader_mode {
        get { return _entering_reader_mode; }
    }

    /* Emitted after a new window has been opened by the view, for example by a JavaScript popup */
    [Signal (run = "first")]
    public signal void new_window (Gtk.Widget new_view);

    /* Emitted when the view has its main load replaced by a download, and that is the only reason why the
     * view has been created */
    [Signal (run = "first")]
    public signal void download_only_load ();

    [Signal (run = "first")]
    public signal void permission_requested (Ephy.PermissionType permission_type,
                                             WebKit.PermissionRequest request,
                                             string origin);

    /* Emitted once the view has found the OpenSearch engines of the page */
    [Signal (run = "first")]
    public signal void search_engines_loaded ();

    /* Not used: the view is made by ephy_web_view_new() and ephy_web_view_new_with_related_view() */
    [CCode (cname = "ephy_web_view_new_unused")]
    private WebView () {
    }

    [CCode (cname = "ephy_web_view_new")]
    public static unowned Gtk.Widget new_view () {
        unowned Ephy.EmbedShell shell = Ephy.EmbedShell.get_default ();
        var ucm = new WebKit.UserContentManager ();

        return (Gtk.Widget) EmbedC.object_new (typeof (Ephy.WebView),
                                               "web-context", shell.get_web_context (),
                                               "network-session", shell.get_network_session (),
                                               "user-content-manager", ucm,
                                               "settings", Ephy.embed_prefs_get_settings (),
                                               "is-controlled-by-automation", shell.mode == Ephy.EmbedShellMode.AUTOMATION,
                                               null);
    }

    [CCode (cname = "ephy_web_view_new_with_related_view")]
    public static unowned Gtk.Widget new_view_with_related_view (WebKit.WebView related_view) {
        var ucm = new WebKit.UserContentManager ();

        return (Gtk.Widget) EmbedC.object_new (typeof (Ephy.WebView),
                                               "related-view", related_view,
                                               "user-content-manager", ucm,
                                               "settings", Ephy.embed_prefs_get_settings (),
                                               null);
    }

    public override void constructed () {
        base.constructed ();

        unowned Ephy.EmbedShell shell = Ephy.EmbedShell.get_default ();

        /* Set up before anything else can connect to the view's signals */
        uid = next_uid++;

        opensearch_engines = new GLib.ListStore (typeof (Ephy.OpensearchAutodiscoveryLink));

        file_monitor = new Ephy.FileMonitor (this);

        history_service = shell.get_global_history_service ();

        cancellable = new GLib.Cancellable ();

        unowned GLib.Settings reader_settings = Ephy.settings_get (Prefs.EPHY_PREFS_READER_SCHEMA);
        reader_settings.changed[Prefs.EPHY_PREFS_READER_FONT_STYLE].connect (reader_settings_changed_cb);
        reader_settings.changed[Prefs.EPHY_PREFS_READER_COLOR_SCHEME].connect (reader_settings_changed_cb);

        unowned Adw.StyleManager style_manager = Adw.StyleManager.get_default ();
        style_manager.notify["system-supports-color-schemes"].connect (style_changed_cb);
        style_manager.notify["dark"].connect (style_changed_cb);

        decide_policy.connect (decide_policy_cb);
        permission_request.connect (permission_request_cb);
        load_changed.connect (load_changed_cb);
        close.connect (close_web_view_cb);
        load_failed.connect (load_failed_cb);
        load_failed_with_tls_errors.connect (load_failed_with_tls_error_cb);
        notify["zoom-level"].connect (zoom_changed_cb);
        notify["title"].connect (title_changed_cb);
        notify["uri"].connect (uri_changed_cb);
        notify["is-web-process-responsive"].connect (is_web_process_responsive_changed_cb);
        mouse_target_changed.connect (mouse_target_changed_cb);
        notify["favicon"].connect (icon_changed_cb);
        script_dialog.connect (script_dialog_cb);
        authenticate.connect (authenticate_cb);
        user_message_received.connect (user_message_received_cb);
        notify["scale-factor"].connect (scale_factor_changed_cb);
        query_permission_state.connect (query_permission_state_cb);

        shell.password_form_focused.connect (password_form_focused_cb);

        set_overflow (Gtk.Overflow.HIDDEN);

        var gesture = new Gtk.GestureClick ();
        gesture.set_button (0);
        gesture.pressed.connect (button_pressed_cb);
        add_controller (gesture);
        shell.autofill.connect (autofill_cb);

        unowned WebKit.UserContentManager ucm = get_user_content_manager ();
        shell.register_ucm (ucm);
        Ephy.embed_prefs_register_ucm (ucm);

        shell.web_view_created (this);

        web_process_terminated.connect (process_terminated_cb);
        get_back_forward_list ().changed.connect (back_forward_list_changed_cb);

        string[] cors_allowlist = { "ephy-resource://*/*" };
        set_cors_allowlist (cors_allowlist);
    }

    public override void dispose () {
        if (unresponsive_process_dialog != null) {
            unresponsive_process_dialog.destroy ();
            unresponsive_process_dialog = null;
        }

        if (blocked_check != null)
            blocked_check.cancel ();
        blocked_check = null;
        blocked_uri = null;
        blocked_request = null;
        blocked_reason = null;
        remove_source (ref blocked_poll_id);
        opensearch_engines = null;
        certificate = null;
        file_monitor = null;
        _icon = null;

        if (cancellable != null) {
            cancellable.cancel ();
            cancellable = null;
        }

        remove_source (ref snapshot_timeout_id);
        remove_source (ref reader_js_timeout);
        remove_source (ref activity_id);
        activity_uri = null;
        remove_source (ref unresponsive_process_timeout_id);

        client_certificate_manager = null;

        base.dispose ();
    }

    ~WebView () {
        if (password_form_banner != null)
            password_form_banner.remove_weak_pointer ((void**) (&this.password_form_banner));

        unowned WebKit.UserContentManager ucm = get_user_content_manager ();

        Ephy.embed_prefs_unregister_ucm (ucm);
        Ephy.EmbedShell.get_default ().unregister_ucm (ucm);
    }

    private static void remove_source (ref uint id) {
        if (id != 0)
            GLib.Source.remove (id);
        id = 0;
    }

    private unowned Ephy.Embed get_embed () {
        return (Ephy.Embed) get_parent ().get_parent ().get_parent ();
    }

    public override bool run_file_chooser (WebKit.FileChooserRequest request) {
        unowned Gtk.Root? root = get_root ();
        unowned string[]? mime_types = request.get_mime_types ();

        var dialog = new Gtk.FileDialog ();

        var filters = new GLib.ListStore (typeof (Gtk.FileFilter));
        dialog.set_filters (filters);

        var all_filter = new Gtk.FileFilter ();
        all_filter.name = _("All files");
        all_filter.add_pattern ("*");
        filters.append (all_filter);

        if (mime_types != null && mime_types[0] != null) {
            var supported_filter = new Gtk.FileFilter ();
            supported_filter.name = _("All supported types");
            filters.append (supported_filter);
            dialog.set_default_filter (supported_filter);

            for (int i = 0; mime_types[i] != null; i++) {
                string? content_type = GLib.ContentType.from_mime_type (mime_types[i]);
                string description = content_type != null ? GLib.ContentType.get_description (content_type) : mime_types[i];

                var filter = new Gtk.FileFilter ();
                filter.name = description;
                filter.add_mime_type (mime_types[i]);
                supported_filter.add_mime_type (mime_types[i]);

                filters.append (filter);
            }
        }

        var last_directory_path = Ephy.settings_get (Prefs.EPHY_PREFS_WEB_SCHEMA).get_string (Prefs.EPHY_PREFS_WEB_LAST_UPLOAD_DIRECTORY);

        if (last_directory_path != "")
            dialog.set_initial_folder (GLib.File.new_for_path (last_directory_path));

        open_file_dialog (dialog, root as Gtk.Window, cancellable, request);

        return true;
    }

    /* Static, so that an open dialog holds no reference to the view */
    private static void open_file_dialog (Gtk.FileDialog dialog, Gtk.Window? window, GLib.Cancellable? cancellable,
                                          WebKit.FileChooserRequest request) {
        if (request.get_select_multiple ()) {
            dialog.open_multiple.begin (window, cancellable, (obj, result) => {
                GLib.ListModel? files = null;

                try {
                    files = dialog.open_multiple.end (result);
                } catch (GLib.Error e) {
                }

                select_files (request, files);
            });
        } else {
            dialog.open.begin (window, cancellable, (obj, result) => {
                GLib.ListStore? files = null;

                try {
                    var file = dialog.open.end (result);
                    if (file != null) {
                        files = new GLib.ListStore (typeof (GLib.File));
                        files.append (file);
                    }
                } catch (GLib.Error e) {
                }

                select_files (request, files);
            });
        }
    }

    private static void select_files (WebKit.FileChooserRequest request, GLib.ListModel? files) {
        uint num_items = files != null ? files.get_n_items () : 0;

        if (num_items == 0) {
            request.cancel ();
            return;
        }

        string[] paths = {};
        for (uint i = 0; i < num_items; i++)
            paths += ((GLib.File) files.get_item (i)).get_path ();

        request.select_files (paths);

        var current_folder = ((GLib.File) files.get_item (0)).get_parent ();
        if (current_folder != null) {
            Ephy.settings_get (Prefs.EPHY_PREFS_WEB_SCHEMA).set_string (Prefs.EPHY_PREFS_WEB_LAST_UPLOAD_DIRECTORY,
                                                                          current_folder.get_path ());
        }
    }

    private void button_pressed_cb (Gtk.GestureClick gesture, int n_press, double x, double y) {
        uint button = gesture.get_current_button ();

        /* Handle typical back/forward mouse buttons. */
        if (button == 8) {
            go_back ();
            gesture.set_state (Gtk.EventSequenceState.CLAIMED);
            return;
        }

        if (button == 9) {
            go_forward ();
            gesture.set_state (Gtk.EventSequenceState.CLAIMED);
            return;
        }

        gesture.set_state (Gtk.EventSequenceState.DENIED);
    }

    private void autofill_cb (Ephy.EmbedShell shell, uint64 page_id, uint64 frame_id, string? css_selector,
                              bool is_fillable_element, bool has_personal_fields, bool has_card_fields,
                              uint64 element_x, uint64 element_y, uint64 element_width, uint64 element_height) {
        Ephy.embed_autofill_signal_received_cb (shell, page_id, frame_id, css_selector,
                                                is_fillable_element, has_personal_fields, has_card_fields,
                                                (ulong) element_x, (ulong) element_y,
                                                (ulong) element_width, (ulong) element_height, this);
    }

    private void back_forward_list_changed_cb () {
        Ephy.WebViewNavigationFlags flags = 0;

        if (can_go_back ())
            flags |= Ephy.WebViewNavigationFlags.BACK;

        if (can_go_forward ())
            flags |= Ephy.WebViewNavigationFlags.FORWARD;

        if (nav_flags != flags) {
            nav_flags = flags;
            notify_property ("navigation");
        }
    }

    private void freeze_history () {
        history_frozen = true;
    }

    private void thaw_history () {
        history_frozen = false;
    }

    /* Static, so that a pending snapshot holds no reference to the view */
    private static void request_snapshot (Ephy.WebView view, string? uri, GLib.Cancellable? cancellable) {
        string? url = uri;

        Ephy.SnapshotService.get_default ().get_snapshot_path_for_page_async (view, url, cancellable, (source, result) => {
            try {
                string? snapshot = ((Ephy.SnapshotService) source).get_snapshot_path_finish (result);
                if (snapshot != null)
                    Ephy.EmbedShell.get_default ().set_thumbnail_path (url, snapshot);
            } catch (GLib.Error error) {
                /* Bad luck, not something to warn about. */
                if (!(error is GLib.IOError.CANCELLED))
                    GLib.info ("Failed to get snapshot for URL %s: %s", url, error.message);
            }
        });
    }

    private void history_service_query_urls_cb (Ephy.HistoryService service, GLib.AsyncResult result) {
        GLib.List<Ephy.HistoryURL> urls;

        try {
            urls = service.query_urls_finish (result);
        } catch (GLib.Error error) {
            if (error is GLib.IOError.CANCELLED)
                return;

            C.warning ("Failed to query overview URLs: %s", error.message);
            pending_snapshot_uri = null;
            return;
        }

        /* Cleared when a new load starts. The address may differ from get_uri() all the same: a page can change
         * it without loading anything. */
        if (pending_snapshot_uri != null) {
            foreach (unowned Ephy.HistoryURL history_url in urls) {
                /* Take snapshot if this URL is one of the top history results. */
                if (history_url.url == pending_snapshot_uri) {
                    request_snapshot (this, pending_snapshot_uri, cancellable);
                    break;
                }
            }
        }

        pending_snapshot_uri = null;
    }

    private static bool maybe_take_snapshot (void* data) {
        unowned Ephy.WebView view = (Ephy.WebView) data;

        view.snapshot_timeout_id = 0;

        if (view.error_page != Ephy.WebViewErrorPage.PAGE_NONE)
            return GLib.Source.REMOVE;

        /* We want to save snapshots for just a couple more pages than are present
         * in the overview, so new snapshots are immediately available when the user
         * deletes a couple pages from the overview. Let's say five more.
         */
        var query = Ephy.history_query_new_for_overview ();
        query.limit += 5;
        view.query_snapshot_urls (query);

        return GLib.Source.REMOVE;
    }

    private void query_snapshot_urls (Ephy.HistoryQuery query) {
        history_service.query_urls (query, cancellable, (source, result) => {
            history_service_query_urls_cb ((Ephy.HistoryService) source, result);
        });
    }

    private void update_icon () {
        _icon = null;

        if (_address != null) {
            unowned Gdk.Texture? icon_texture = get_favicon ();

            if (icon_texture != null) {
                int scale = get_scale_factor ();
                _icon = Ephy.favicon_get_from_texture_scaled (icon_texture, scale * Defines.FAVICON_SIZE, scale * Defines.FAVICON_SIZE);
            }
        }

        notify_property ("icon");
    }

    private void icon_changed_cb (GLib.Object object, GLib.ParamSpec pspec) {
        update_icon ();
    }

    public void autofill (uint64 frame_id, string selector, Ephy.AutofillFillChoice fill_choice) {
        send_message_to_page.begin (new WebKit.UserMessage ("EphyAutofill.Fill",
                                                            new GLib.Variant ("(tsi)", frame_id, selector, (int32) fill_choice)),
                                    cancellable);
    }

    public void select_password_user (uint64 frame_id, string username) {
        offer_password_sync.begin (get_root () as Gtk.Window);
        send_message_to_page.begin (new WebKit.UserMessage ("PasswordManager.SelectUser",
                                                            new GLib.Variant ("(ts)", frame_id, username)),
                                    cancellable);
    }

    public void fill_generated_password (uint64 frame_id, string password) {
        send_message_to_page.begin (new WebKit.UserMessage ("PasswordManager.FillGeneratedPassword",
                                                            new GLib.Variant ("(ts)", frame_id, password)),
                                    cancellable);
    }

    private void password_form_focused_cb (Ephy.EmbedShell shell, uint64 page_id, bool insecure_form_action) {
        if (password_form_banner != null)
            return;
        if (get_page_id () != page_id)
            return;
        if (!insecure_form_action && Ephy.security_level_is_secure (_security_level))
            return;

        /* Translators: Message appears when insecure password form is focused. */
        var banner = new Adw.Banner (_("This form is not secure ‒ passwords will not be kept private"));
        banner.set_button_label (_("_Dismiss"));
        banner.set_revealed (true);

        banner.button_clicked.connect ((self) => { self.set_revealed (false); });

        password_form_banner = banner;
        /* Cleared when the embed destroys the banner, so that the next form gets one */
        banner.add_weak_pointer ((void**) (&this.password_form_banner));

        get_embed ().add_top_widget (banner, Ephy.EmbedTopWidgetPolicy.DESTROY_ON_TRANSITION);
    }

    private void set_is_blank (bool blank) {
        if (_is_blank != blank) {
            _is_blank = blank;
            notify_property ("is-blank");
        }
    }

    private void readability_js_finish_cb (GLib.AsyncResult result) {
        JSC.Value value;

        try {
            value = evaluate_javascript.end (result);
        } catch (GLib.Error error) {
            if (!(error is GLib.IOError.CANCELLED))
                C.warning ("Error running javascript: %s", error.message);
            return;
        }

        if (!value.is_boolean ())
            return;

        reader_mode_available = value.to_boolean ();

        notify_property ("reader-mode");
    }

    private static void run_readability_js_if_needed (void* data) {
        unowned Ephy.WebView view = (Ephy.WebView) data;

        /* Internal pages should never receive reader mode. */
        if (!Ephy.embed_utils_is_no_show_address (view._address))
            view.run_readability_js ();

        view.reader_js_timeout = 0;
    }

    private void run_readability_js () {
        GLib.Bytes bytes;

        try {
            bytes = GLib.resources_lookup_data ("/com/oculusdesktop/web/readability/Readability-readerable.js",
                                                GLib.ResourceLookupFlags.NONE);
        } catch (GLib.Error error) {
            EmbedC.critical ("Failed to get Readability-readerable.js from resources: %s", error.message);
            return;
        }

        unowned uint8[] script = bytes.get_data ();
        evaluate_javascript.begin ((string) script, script.length,
                                   Defines.EPHY_READER_SCRIPT_WORLD_NAME,
                                   "resource:///com/oculusdesktop/web/readability/Readability-readerable.js",
                                   cancellable,
                                   (source, result) => { readability_js_finish_cb (result); });
    }

    /* The activity history of Oculus Desktop, which holds what was done in every app and is managed in System Settings.
     * A page is recorded once it has settled, with its title, including pages that change their address without
     * loading. Only normal and web app windows record. Where there is no such service the call just fails. */
    private static bool record_activity (void* data) {
        unowned Ephy.WebView view = (Ephy.WebView) data;
        unowned string? uri = view.get_uri ();
        unowned string? title = view.get_title ();

        view.activity_id = 0;

        if (uri == null || view.error_page != Ephy.WebViewErrorPage.PAGE_NONE || view.is_loading ||
            uri == view.activity_uri)
            return GLib.Source.REMOVE;

        GLib.Uri parsed;
        try {
            parsed = GLib.Uri.parse (uri, GLib.UriFlags.HAS_PASSWORD | GLib.UriFlags.ENCODED);
        } catch (GLib.UriError e) {
            return GLib.Source.REMOVE;
        }

        if (parsed.get_scheme () != "http" && parsed.get_scheme () != "https")
            return GLib.Source.REMOVE;

        GLib.DBusConnection bus;
        try {
            bus = GLib.Bus.get_sync (GLib.BusType.SESSION);
        } catch (GLib.IOError e) {
            return GLib.Source.REMOVE;
        }

        view.activity_uri = uri;
        var url = parsed.to_string_partial (GLib.UriHideFlags.PASSWORD | GLib.UriHideFlags.USERINFO);

        send_activity (bus, url, title != null ? title : "");

        return GLib.Source.REMOVE;
    }

    private static void send_activity (GLib.DBusConnection bus, string url, string title) {
        var values = new GLib.VariantBuilder (GLib.VariantType.VARDICT);
        values.add ("{sv}", "verb", new GLib.Variant.string ("visited"));
        values.add ("{sv}", "kind", new GLib.Variant.string ("webpage"));
        values.add ("{sv}", "url", new GLib.Variant.string (url));
        values.add ("{sv}", "title", new GLib.Variant.string (title));

        bus.call.begin ("com.oculusdesktop.Activity1", "/com/oculusdesktop/Activity1",
                        "com.oculusdesktop.Activity1", "Record", new GLib.Variant ("(a{sv})", values),
                        null, GLib.DBusCallFlags.NONE, -1, null, (obj, result) => {
            try {
                bus.call.end (result);
            } catch (GLib.Error error) {
                C.debug ("The page was not recorded: %s", error.message);
            }
        });
    }

    private void queue_activity () {
        Ephy.EmbedShellMode mode = Ephy.EmbedShell.get_default ().mode;

        if (mode != Ephy.EmbedShellMode.BROWSER && mode != Ephy.EmbedShellMode.APPLICATION)
            return;

        remove_source (ref activity_id);
        activity_id = EmbedC.timeout_add_seconds (2, record_activity, this);
    }

    private void title_changed_cb (GLib.Object object, GLib.ParamSpec pspec) {
        unowned string? uri = get_uri ();
        string? title = get_title ();

        if (title == null && uri != null)
            title = Ephy.embed_utils_get_title_from_address (uri);

        /* FIXME: we don't follow the same rules for transforming uri here that we do
         * when adding it to the history db in load_committed. Should probably try to
         * use EphyWebView:address instead?
         */
        if (uri != null && title != null && title != "" && !history_frozen)
            history_service.set_url_title (uri, title, null, null);

        if (!is_loading && !history_frozen)
            queue_activity ();
    }

    /*
     * Sets the view location to be address. Note that this function might
     * also set the typed-address property to NULL.
     */
    private void set_address (string? location) {
        if (_address == location)
            return;

        bool was_empty = _address == null;
        _address = location;

        _display_address = _address != null ? Ephy.uri_decode (_address) : null;

        set_is_blank (Ephy.embed_utils_url_is_empty (location));

        /* If the view was empty there is no need to clean the typed address. */
        if (!was_empty && is_loading && _typed_address != null)
            typed_address = null;

        notify_property ("address");
        notify_property ("display-address");
    }

    private void uri_changed_cb (GLib.Object object, GLib.ParamSpec pspec) {
        set_address (get_uri ());
        popup_enabled = true;

        if (!is_loading && !history_frozen)
            queue_activity ();
    }

    private void mouse_target_changed_cb (WebKit.HitTestResult hit_test_result, uint modifiers) {
        unowned string? message = null;

        if (hit_test_result.context_is_link ())
            message = hit_test_result.get_link_uri ();

        set_link_message (message);
    }

    private void process_terminated_cb (WebKit.WebProcessTerminationReason reason) {
        Ephy.WebViewErrorPage page = Ephy.WebViewErrorPage.PROCESS_CRASH;

        switch (reason) {
            case WebKit.WebProcessTerminationReason.CRASHED:
                C.warning ("%s", _("Web process crashed"));
                break;
            case WebKit.WebProcessTerminationReason.EXCEEDED_MEMORY_LIMIT:
                C.warning ("%s", _("Web process terminated due to exceeding memory limit"));
                break;
            case WebKit.WebProcessTerminationReason.TERMINATED_BY_API:
                C.warning ("%s", _("Web process terminated by API request"));
                page = Ephy.WebViewErrorPage.UNRESPONSIVE_PROCESS;
                break;
        }

        /* We're getting the embed manually here because the web view might already be
         * unparented by this point.
         */
        unowned Gtk.Widget? widget = get_parent ();
        while (widget != null && !(widget is Ephy.Embed))
            widget = widget.get_parent ();

        if (widget != null && !((Ephy.Embed) widget).has_load_pending ())
            load_error_page (get_address (), page, null);
    }

    private void on_unresponsive_dialog_response (Gtk.Dialog dialog, int response) {
        if (response == Response.ACCEPT) {
            terminate_web_process ();
        } else if (!is_web_process_responsive) {
            unresponsive_process_timeout_id = EmbedC.timeout_add_seconds_full (GLib.Priority.HIGH, 5,
                                                                               unresponsive_process_timeout_cb,
                                                                               this, null);
        }
        unresponsive_process_dialog = null;
    }

    private static bool unresponsive_process_timeout_cb (void* data) {
        unowned Ephy.WebView view = (Ephy.WebView) data;

        /* Only show the dialog if the page is still unresponsive. */
        if (!view.is_web_process_responsive) {
            if (!view.get_mapped ())
                return GLib.Source.CONTINUE;

            view.present_unresponsive_dialog ();
        }

        view.unresponsive_process_timeout_id = 0;

        return GLib.Source.REMOVE;
    }

    private void present_unresponsive_dialog () {
        assert (unresponsive_process_dialog == null);

        var dialog = Ephy.message_dialog_new (get_root () as Gtk.Widget, _("Page Unresponsive"),
                                              _("The current page “%s” is not responding").printf (get_address ()),
                                              "dialog-warning");

        Ephy.message_dialog_add_button (dialog, _("_Wait"), Response.CANCEL);
        Ephy.message_dialog_add_button (dialog, _("Force _Stop"), Response.ACCEPT);

        dialog.response.connect (on_unresponsive_dialog_response);
        unresponsive_process_dialog = dialog;

        Ephy.message_dialog_present (dialog, Response.CANCEL, false);
    }

    private void is_web_process_responsive_changed_cb (GLib.Object object, GLib.ParamSpec pspec) {
        remove_source (ref unresponsive_process_timeout_id);

        if (!is_web_process_responsive) {
            unresponsive_process_timeout_id = EmbedC.timeout_add_seconds_full (GLib.Priority.HIGH, 10,
                                                                               unresponsive_process_timeout_cb,
                                                                               this, null);
        } else if (unresponsive_process_dialog != null) {
            unresponsive_process_dialog.destroy ();
            unresponsive_process_dialog = null;
        }
    }

    private void set_document_type (string mime_type) {
        Ephy.WebViewDocumentType type = Ephy.WebViewDocumentType.OTHER;

        if (mime_type == "text/html" || mime_type == "text/plain")
            type = Ephy.WebViewDocumentType.HTML;
        else if (mime_type == "application/xhtml+xml")
            type = Ephy.WebViewDocumentType.XML;
        else if (mime_type.has_prefix ("image/"))
            type = Ephy.WebViewDocumentType.IMAGE;

        /* FIXME: maybe it makes more sense to have an API to query the mime
         * type when the load of a page starts than doing this here.
         */
        if (_document_type != type) {
            _document_type = type;
            notify_property ("document-type");
        }
    }

    private bool decide_policy_cb (WebKit.PolicyDecision decision, WebKit.PolicyDecisionType decision_type) {
        /* Non-response policy decisions are handled in EphyWindow instead. */
        if (decision_type != WebKit.PolicyDecisionType.RESPONSE)
            return false;

        unowned WebKit.ResponsePolicyDecision response_decision = (WebKit.ResponsePolicyDecision) decision;
        unowned WebKit.URIResponse response = response_decision.get_response ();
        unowned string? mime_type = response.get_mime_type ();

        bool is_main_resource = response_decision.is_main_frame_main_resource ();

        /* If WebKit can handle the MIME type, let it... */
        if (response_decision.is_mime_type_supported ()) {
            if (is_main_resource)
                set_document_type (mime_type);
            return false;
        }

        /* ...otherwise, we'll start a download if it's the main resource. */
        if (is_main_resource) {
            unowned string? uri = response.get_uri ();
            uint status_code = response.get_status_code ();

            /* Do not start a download if there is no valid MIME type, or if an HTTP
             * response failed (status 0 / client error / server error).
             */
            if (mime_type == null || mime_type == "")
                return false;

            if (uri != null && (uri.has_prefix ("http://") || uri.has_prefix ("https://")) &&
                (status_code < 200 || status_code >= 400))
                return false;

            decision.download ();
            return true;
        }

        return false;
    }

    private bool permission_request_cb (WebKit.PermissionRequest request) {
        unowned Ephy.EmbedShell shell = Ephy.EmbedShell.get_default ();
        Ephy.PermissionType permission_type;

        if (request is WebKit.GeolocationPermissionRequest) {
            permission_type = Ephy.PermissionType.ACCESS_LOCATION;
        } else if (request is WebKit.NotificationPermissionRequest) {
            permission_type = Ephy.PermissionType.SHOW_NOTIFICATIONS;
        } else if (request.get_type ().name () == "WebKitClipboardPermissionRequest") {
            permission_type = Ephy.PermissionType.CLIPBOARD;
        } else if (request is WebKit.WebsiteDataAccessPermissionRequest) {
            permission_type = Ephy.PermissionType.WEBSITE_DATA_ACCESS;
        } else if (request is WebKit.UserMediaPermissionRequest) {
            unowned WebKit.UserMediaPermissionRequest media = (WebKit.UserMediaPermissionRequest) request;
            bool is_for_audio_device = WebKit.user_media_permission_is_for_audio_device (media);
            bool is_for_video_device = WebKit.user_media_permission_is_for_video_device (media);
            bool is_for_display_device = WebKit.user_media_permission_is_for_display_device (media);

            if (is_for_audio_device) {
                if (is_for_video_device)
                    permission_type = Ephy.PermissionType.ACCESS_WEBCAM_AND_MICROPHONE;
                else
                    permission_type = Ephy.PermissionType.ACCESS_MICROPHONE;
            } else if (is_for_video_device) {
                permission_type = Ephy.PermissionType.ACCESS_WEBCAM;
            } else if (is_for_display_device) {
                permission_type = Ephy.PermissionType.ACCESS_DISPLAY;
            } else {
                return false;
            }
        } else {
            return false;
        }

        string? origin = Ephy.uri_to_security_origin (get_address ());
        if (origin == null)
            return false;

        unowned Ephy.PermissionsManager permissions_manager = shell.get_permissions_manager ();
        Ephy.Permission permission;

        if (Ephy.permission_is_stored_by_permissions_manager (permission_type)) {
            permission = permissions_manager.get_permission (permission_type, origin);
        } else if (permission_type == Ephy.PermissionType.ACCESS_WEBCAM_AND_MICROPHONE) {
            Ephy.Permission video_permission = permissions_manager.get_permission (Ephy.PermissionType.ACCESS_WEBCAM, origin);
            Ephy.Permission mic_permission = permissions_manager.get_permission (Ephy.PermissionType.ACCESS_MICROPHONE, origin);

            if (video_permission == mic_permission)
                permission = video_permission;
            else
                permission = Ephy.Permission.UNDECIDED;
        } else {
            permission = Ephy.Permission.UNDECIDED;
        }

        switch (permission) {
            case Ephy.Permission.PERMIT:
                request.allow ();
                break;
            case Ephy.Permission.DENY:
                request.deny ();
                break;
            case Ephy.Permission.UNDECIDED:
                /* Application mode implies being OK with notifications. */
                if (permission_type == Ephy.PermissionType.SHOW_NOTIFICATIONS &&
                    shell.mode == Ephy.EmbedShellMode.APPLICATION) {
                    permissions_manager.set_permission (permission_type, origin, Ephy.Permission.PERMIT);
                    request.allow ();
                } else {
                    permission_requested (permission_type, request, origin);
                }
                break;
        }

        return true;
    }

    private void get_host_for_url_cb (Ephy.HistoryService service, GLib.AsyncResult result) {
        Ephy.HistoryHost? host;

        try {
            host = service.get_host_for_url_finish (result);
        } catch (GLib.Error error) {
            if (!(error is GLib.IOError.CANCELLED))
                C.warning ("Failed to get host zoom level: %s", error.message);
            return;
        }

        if (host == null)
            return;

        double current_zoom = get_zoom_level ();
        double zoom;

        /* Use default zoom level in case web page is
         *  - not visited before
         *  - uses default zoom level (0)
         */
        if (host.visit_count == 0 || host.zoom_level == 0.0)
            zoom = Ephy.settings_get (Prefs.EPHY_PREFS_WEB_SCHEMA).get_double (Prefs.EPHY_PREFS_WEB_DEFAULT_ZOOM_LEVEL);
        else
            zoom = host.zoom_level;

        if (zoom != current_zoom) {
            is_setting_zoom = true;
            set_zoom_level (zoom);
            is_setting_zoom = false;
        }
    }

    private void restore_zoom_level (string location) {
        if (Ephy.embed_utils_address_has_web_scheme (location)) {
            history_service.get_host_for_url (location, cancellable, (source, result) => {
                get_host_for_url_cb ((Ephy.HistoryService) source, result);
            });
        }
    }

    private void set_loading_message (string? location) {
        loading_message = null;

        if (location != null) {
            var decoded_address = Ephy.uri_decode (location);
            string? title = Ephy.embed_utils_get_title_from_address (decoded_address);

            if (title != null && title != "") {
                /* translators: %s here is the address of the web page */
                loading_message = _("Loading “%s”…").printf (title);
            } else {
                loading_message = _("Loading…");
            }
        } else {
            loading_message = _("Loading…");
        }

        notify_property ("status-message");
    }

    private void unset_loading_message () {
        loading_message = null;
        notify_property ("status-message");
    }

    private void set_committed_location (string? location) {
        freeze_notify ();

        /* Do this up here so we still have the old address around. */
        file_monitor.update_location (location);

        if (location == null || location == "") {
            set_address (null);
        } else if (location.has_prefix (Defines.EPHY_ABOUT_SCHEME + ":applications")) {
            /* Strip the query from the URL for about:applications. */
            string? new_address = null;
            try {
                new_address = GLib.Uri.parse (location, GLib.UriFlags.PARSE_RELAXED).to_string_partial (GLib.UriHideFlags.QUERY);
            } catch (GLib.UriError e) {
            }
            set_address (new_address);
        } else {
            /* We do this to get rid of an eventual password in the URL. */
            set_address (location);
            set_loading_message (location);
        }

        last_committed_address = _address;

        set_link_message (null);

        update_icon ();

        thaw_notify ();
    }

    private void update_security_status_for_committed_load (string uri) {
        Ephy.SecurityLevel level = Ephy.SecurityLevel.NO_SECURITY;
        unowned Ephy.Embed? embed = null;

        if (loading_error_page)
            return;

        if (get_root () is Ephy.EmbedContainer)
            embed = get_embed ();

        unowned WebKit.SecurityManager security_manager = get_context ().get_security_manager ();
        GLib.Uri? guri = null;

        try {
            guri = GLib.Uri.parse (uri, GLib.UriFlags.PARSE_RELAXED);
        } catch (GLib.UriError e) {
        }

        certificate = null;
        tls_error_failing_uri = null;

        string? tld = null;
        if (guri != null && guri.get_host () != null) {
            var parts = guri.get_host ().split (".");
            tld = parts.length >= 1 ? parts[parts.length - 1] : "";
        }

        unowned GLib.TlsCertificate? tls_certificate = null;
        GLib.TlsCertificateFlags errors = 0;

        if (guri == null ||
            guri.get_scheme () == Defines.EPHY_VIEW_SOURCE_SCHEME ||
            guri.get_scheme () == Defines.EPHY_READER_SCHEME ||
            guri.get_scheme () == "data" ||
            tld == "127.0.0.1" ||
            tld == "::1" ||
            (tld == "localhost" && guri.get_scheme () != "https") || /* We trust localhost to be local since glib!616. */
            security_manager.uri_scheme_is_local (guri.get_scheme ()) ||
            security_manager.uri_scheme_is_empty_document (guri.get_scheme ())) {
            level = Ephy.SecurityLevel.LOCAL_PAGE;
        } else if (get_tls_info (out tls_certificate, out errors)) {
            certificate = tls_certificate;
            tls_errors = errors;
            level = tls_errors == 0 ? Ephy.SecurityLevel.STRONG_SECURITY : Ephy.SecurityLevel.UNACCEPTABLE_CERTIFICATE;
        } else {
            tls_errors = errors;
            if (embed == null || placeholder_load)
                level = Ephy.SecurityLevel.TO_BE_DETERMINED;
        }

        set_security_level (level);
    }

    private void tls_error_page_message_received_cb (WebKit.UserContentManager manager, JSC.Value message) {
        uint64 page_id = (uint64) message.to_double ();
        if (get_page_id () != page_id)
            return;

        assert (certificate != null);
        assert (tls_error_failing_uri != null);

        string? host = null;
        try {
            host = GLib.Uri.parse (tls_error_failing_uri, GLib.UriFlags.PARSE_RELAXED).get_host ();
        } catch (GLib.UriError e) {
        }

        if (host != null)
            Ephy.EmbedShell.get_default ().get_network_session ().allow_tls_certificate_for_host (certificate, host);
        load_url (get_address ());
    }

    private void reload_page_message_received_cb (WebKit.UserContentManager manager, JSC.Value message) {
        uint64 page_id = (uint64) message.to_double ();
        if (get_page_id () != page_id)
            return;

        reload ();
    }

    private static string? family_host (string uri) {
        GLib.Uri parsed;

        try {
            parsed = GLib.Uri.parse (uri, GLib.UriFlags.PARSE_RELAXED);
        } catch (GLib.UriError e) {
            return null;
        }

        unowned string scheme = parsed.get_scheme ();
        unowned string? host = parsed.get_host ();
        if (host == null || (scheme != "http" && scheme != "https"))
            return null;

        return GLib.Hostname.to_ascii (host);
    }

    /* WebKit's network process remembers where a host was until minutes after its last use, so a site that was blocked
     * keeps failing after it has been allowed, and there is no call to forget it. Starting the process again is what
     * WebKit itself does after a crash. */
    private static void restart_network_process () {
        GLib.Dir processes;

        try {
            processes = GLib.Dir.open ("/proc", 0);
        } catch (GLib.FileError e) {
            return;
        }

        unowned string? name;
        while ((name = processes.read_name ()) != null) {
            int pid = int.parse (name);
            string stat_line;

            if (pid <= 0)
                continue;

            try {
                GLib.FileUtils.get_contents ("/proc/%d/stat".printf (pid), out stat_line);
            } catch (GLib.FileError e) {
                continue;
            }

            if (!stat_line.contains ("(WebKitNetworkPr"))
                continue;

            int end = stat_line.last_index_of_char (')');
            if (end < 0)
                continue;

            /* The state and then the parent follow the name */
            var fields = stat_line.substring (end + 1).strip ().split (" ");
            if (fields.length > 1 && int.parse (fields[1]) == Posix.getpid ())
                Posix.kill (pid, Posix.Signal.TERM);
        }
    }

    private static void retry_load (Ephy.WebView view, string uri) {
        Ephy.WebView retry_view = view;
        string retry_uri = uri;

        GLib.Timeout.add (500, () => {
            retry_view.load_uri (retry_uri);
            return GLib.Source.REMOVE;
        });
    }

    private static bool blocked_poll_cb (void* data) {
        unowned Ephy.WebView view = (Ephy.WebView) data;

        if (view.error_page != Ephy.WebViewErrorPage.BLOCKED_SITE || view.blocked_uri == null ||
            view.blocked_request != "waiting" ||
            view.get_uri () != view.blocked_uri) {
            view.blocked_poll_id = 0;
            return GLib.Source.REMOVE;
        }

        view.check_blocked_site (view.blocked_uri, Ephy.WebViewErrorPage.BLOCKED_SITE, null, true);

        return GLib.Source.CONTINUE;
    }

    private static void website_status (BlockedCheck check, GLib.Variant? reply, GLib.Error? error) {
        /* Cancelled: the view went on to another page, or away */
        if (error != null && error is GLib.IOError.CANCELLED)
            return;

        unowned Ephy.WebView view = check.view;
        bool blocked = false;
        string? reason = null;
        string? request = null;

        if (reply != null) {
            blocked = reply.get_child_value (0).get_boolean ();
            reason = reply.get_child_value (1).get_string ();
            request = reply.get_child_value (2).get_string ();
        }

        if (check.poll && (reply == null || (blocked && request == view.blocked_request))) {
            /* Nothing new: leave the page as it is */
        } else if (!blocked && reply != null && view.blocked_uri == check.uri) {
            /* It was blocked and is not any more: once, drop what is remembered about it and try again */
            view.blocked_uri = null;
            restart_network_process ();
            retry_load (view, check.uri);
        } else if (blocked) {
            view.blocked_uri = check.uri;
            view.blocked_request = request;
            /* The error page takes no user data any more, so the reason waits on the view */
            view.blocked_reason = reason;
            view.load_error_page (check.uri, Ephy.WebViewErrorPage.BLOCKED_SITE, null);
            if (request == "waiting" && view.blocked_poll_id == 0)
                view.blocked_poll_id = EmbedC.timeout_add_seconds (5, blocked_poll_cb, view);
        } else {
            view.load_error_page (check.uri, check.page, check.error);
        }
    }

    private static void ask_blocked_site (GLib.DBusConnection bus, string host, GLib.Cancellable cancellable,
                                          BlockedCheck check) {
        bus.call.begin (FAMILY_NAME, FAMILY_PATH, FAMILY_NAME, "BlockedSite",
                        new GLib.Variant ("(s)", host), new GLib.VariantType ("(bss)"),
                        GLib.DBusCallFlags.NONE, 15000, cancellable, (obj, result) => {
            GLib.Variant? reply = null;
            GLib.Error? error = null;

            try {
                reply = bus.call.end (result);
            } catch (GLib.Error e) {
                error = e;
            }

            website_status (check, reply, error);
        });
    }

    private static GLib.DBusConnection? session_bus () {
        try {
            return GLib.Bus.get_sync (GLib.BusType.SESSION);
        } catch (GLib.IOError e) {
            return null;
        }
    }

    private void check_blocked_site (string uri, Ephy.WebViewErrorPage page, GLib.Error? error, bool poll) {
        string? host = family_host (uri);
        var bus = host != null ? session_bus () : null;

        if (bus == null) {
            load_error_page (uri, page, error);
            return;
        }

        var check = new BlockedCheck ();
        check.view = this;
        check.uri = uri;
        check.page = page;
        check.error = error != null ? error.copy () : null;
        check.poll = poll;

        if (blocked_check != null)
            blocked_check.cancel ();
        blocked_check = new GLib.Cancellable ();

        ask_blocked_site (bus, host, blocked_check, check);
    }

    /* Shows the error page for @uri, or the blocked page if that is why it failed */
    private void load_error_page_unless_blocked (string uri, Ephy.WebViewErrorPage page, GLib.Error? error) {
        check_blocked_site (uri, page, error, false);
    }

    private void ask_website (GLib.DBusConnection bus, string host) {
        bus.call.begin (FAMILY_NAME, FAMILY_PATH, FAMILY_NAME, "AskWebsite",
                        new GLib.Variant ("(s)", host), null,
                        GLib.DBusCallFlags.NONE, 30000, null, (obj, result) => {
            allowing_site = false;

            try {
                bus.call.end (result);
            } catch (GLib.Error error) {
                GLib.message ("The parent could not be asked: %s", error.message);
            }

            /* Shows that the request is waiting, or the site if it has been allowed meanwhile */
            if (error_page == Ephy.WebViewErrorPage.BLOCKED_SITE && blocked_uri != null)
                check_blocked_site (blocked_uri, Ephy.WebViewErrorPage.BLOCKED_SITE, null, false);
        });
    }

    private void allow_website (GLib.DBusConnection bus, string host) {
        /* No time limit: an administrator has to be asked for their password */
        bus.call.begin (FAMILY_NAME, FAMILY_PATH, FAMILY_NAME, "AllowWebsite",
                        new GLib.Variant ("(s)", host), null,
                        GLib.DBusCallFlags.NONE, int.MAX, null, (obj, result) => {
            allowing_site = false;

            try {
                bus.call.end (result);
            } catch (GLib.Error error) {
                GLib.message ("The website was not allowed: %s", error.message);
                return;
            }

            if (error_page == Ephy.WebViewErrorPage.BLOCKED_SITE && blocked_uri != null)
                load_uri (blocked_uri);
        });
    }

    private void allow_site_message_received_cb (WebKit.UserContentManager manager, JSC.Value message) {
        uint64 page_id = (uint64) message.to_double ();

        if (get_page_id () != page_id ||
            error_page != Ephy.WebViewErrorPage.BLOCKED_SITE || allowing_site || blocked_uri == null)
            return;

        string? host = family_host (blocked_uri);
        var bus = session_bus ();
        if (host == null || bus == null)
            return;

        if (blocked_request == "waiting") {
            check_blocked_site (blocked_uri, Ephy.WebViewErrorPage.BLOCKED_SITE, null, false);
            return;
        }

        allowing_site = true;
        if (blocked_request != "none")
            ask_website (bus, host);
        else
            allow_website (bus, host);
    }

    private void confirm_web_app_deletion (string app_id, string app_name) {
        var body = _("“%s” will be removed. You will have to re-install the website as an app from the menu to use it again.").printf (
            app_name);
        var dialog = Ephy.message_dialog_new (get_root () as Gtk.Widget, _("Delete Web App?"), body, "dialog-warning");

        Ephy.message_dialog_add_button (dialog, _("_Cancel"), Response.CANCEL);
        Ephy.message_dialog_add_button (dialog, _("_Delete"), Response.ACCEPT, "destructive-action");

        dialog.response.connect ((d, response) => {
            if (response == Response.ACCEPT && Ephy.web_application_delete (app_id, null))
                reload ();
        });

        Ephy.message_dialog_present (dialog, Response.CANCEL, true);
    }

    private void about_apps_message_received_cb (WebKit.UserContentManager manager, JSC.Value message) {
        var action_object = message.object_get_property ("action");
        if (action_object == null)
            return;

        string action = action_object.to_string ();

        if (action != "launch" && action != "remove") {
            C.warning ("Unknown web app action called: %s", action);
            return;
        }

        var page_id_object = message.object_get_property ("page");
        if (page_id_object == null)
            return;

        uint64 page_id = (uint64) page_id_object.to_double ();
        if (get_page_id () != page_id)
            return;

        var app_id_object = message.object_get_property ("app");
        if (app_id_object == null)
            return;

        string app_id = app_id_object.to_string ();
        string app_name = message.object_get_property ("name").to_string ();

        if (action == "remove")
            confirm_web_app_deletion (app_id, app_name);
        else
            Ephy.web_application_launch (app_id);
    }

    /* Temporarily registers message handlers in the main script world so they are accessible to the
     * browser's internal web content. Use main world message handlers only for internal pages: they
     * should never be accessible to websites. For message handlers that can use a private script world,
     * use ephy_embed_shell_register_ucm() instead.
     *
     * The parameters of the message should generally contain the page ID, which should be checked at the
     * top of the callback, because the same WebKitUserContentManager is shared between many
     * WebKitWebViews and the callback will execute for every view.
     *
     * Registration is always delayed until the next load is committed, to avoid opening a race window
     * where web content can access the message handler. Message handlers registered here are
     * unregistered when starting a new load.
     */
    public void register_message_handler_for_next_load (Ephy.WebViewMessageHandler handler) {
        message_handlers_to_register |= handler;
    }

    private void register_message_handler (Ephy.WebViewMessageHandler handler) {
        unowned WebKit.UserContentManager ucm = get_user_content_manager ();

        if ((registered_message_handlers & handler) != 0)
            return;

        registered_message_handlers |= handler;

        if (handler == Ephy.WebViewMessageHandler.TLS_ERROR_PAGE_MESSAGE_HANDLER) {
            EmbedC.ucm_register_script_message_handler (ucm, "tlsErrorPage", null);
            tls_error_page_handler_id = ucm.script_message_received["tlsErrorPage"].connect (tls_error_page_message_received_cb);
        } else if (handler == Ephy.WebViewMessageHandler.RELOAD_PAGE_MESSAGE_HANDLER) {
            EmbedC.ucm_register_script_message_handler (ucm, "reloadPage", null);
            reload_page_handler_id = ucm.script_message_received["reloadPage"].connect (reload_page_message_received_cb);
        } else if (handler == Ephy.WebViewMessageHandler.ABOUT_APPS_MESSAGE_HANDLER) {
            EmbedC.ucm_register_script_message_handler (ucm, "aboutApps", null);
            about_apps_handler_id = ucm.script_message_received["aboutApps"].connect (about_apps_message_received_cb);
        } else if (handler == Ephy.WebViewMessageHandler.BLOCKED_PAGE_MESSAGE_HANDLER) {
            EmbedC.ucm_register_script_message_handler (ucm, "allowSite", null);
            allow_site_handler_id = ucm.script_message_received["allowSite"].connect (allow_site_message_received_cb);
        }
    }

    private void register_pending_message_handlers () {
        const Ephy.WebViewMessageHandler[] HANDLERS = {
            Ephy.WebViewMessageHandler.TLS_ERROR_PAGE_MESSAGE_HANDLER,
            Ephy.WebViewMessageHandler.RELOAD_PAGE_MESSAGE_HANDLER,
            Ephy.WebViewMessageHandler.ABOUT_APPS_MESSAGE_HANDLER,
            Ephy.WebViewMessageHandler.BLOCKED_PAGE_MESSAGE_HANDLER
        };

        foreach (var handler in HANDLERS) {
            if ((message_handlers_to_register & handler) != 0)
                register_message_handler (handler);
        }

        message_handlers_to_register = 0;
    }

    private void unregister_pending_message_handlers () {
        message_handlers_to_register = 0;
    }

    private void unregister_message_handlers () {
        unowned WebKit.UserContentManager ucm = get_user_content_manager ();

        if ((registered_message_handlers & Ephy.WebViewMessageHandler.TLS_ERROR_PAGE_MESSAGE_HANDLER) != 0) {
            ucm.unregister_script_message_handler ("tlsErrorPage", null);
            GLib.SignalHandler.disconnect (ucm, tls_error_page_handler_id);
        }

        if ((registered_message_handlers & Ephy.WebViewMessageHandler.RELOAD_PAGE_MESSAGE_HANDLER) != 0) {
            ucm.unregister_script_message_handler ("reloadPage", null);
            GLib.SignalHandler.disconnect (ucm, reload_page_handler_id);
        }

        if ((registered_message_handlers & Ephy.WebViewMessageHandler.ABOUT_APPS_MESSAGE_HANDLER) != 0) {
            ucm.unregister_script_message_handler ("aboutApps", null);
            GLib.SignalHandler.disconnect (ucm, about_apps_handler_id);
        }

        if ((registered_message_handlers & Ephy.WebViewMessageHandler.BLOCKED_PAGE_MESSAGE_HANDLER) != 0) {
            ucm.unregister_script_message_handler ("allowSite", null);
            GLib.SignalHandler.disconnect (ucm, allow_site_handler_id);
        }

        registered_message_handlers = 0;
    }

    private static string get_js_object_string_property (JSC.Value js_value, string property) {
        var prop_value = js_value.object_get_property (property);

        assert (prop_value.is_string ());

        return prop_value.to_string ();
    }

    private void get_opensearch_links_cb (GLib.AsyncResult result) {
        JSC.Value js_array;

        try {
            js_array = evaluate_javascript.end (result);
        } catch (GLib.Error error) {
            if (!(error is GLib.IOError.CANCELLED))
                C.warning ("Couldn't run javascript to get list of OpenSearch Descriptions links: %s %s", get_uri (), error.message);
            return;
        }

        assert (js_array.is_array ());
        /* JavaScriptCore doesn't have API to get a G(Ptr)Array from a Javascript
         * array, so we need to iterate manually.
         */
        uint len = js_array.object_get_property ("length").to_int32 ();

        GLib.Object[] links = {};
        for (uint i = 0; i < len; i++) {
            var link_object = js_array.object_get_property_at_index (i);

            assert (link_object.is_object ());

            var href = get_js_object_string_property (link_object, "href");
            var name = get_js_object_string_property (link_object, "title");

            /* No point in continuing if we can't find the description file or
             * just can't display any useful name for it, or if the URL isn't well formed.
             */
            if (name == "") {
                C.warning ("Skipping opensearch autodiscovery link with href=%s because title is empty.", href);
                continue;
            }
            if (href == "") {
                C.warning ("Skipping opensearch autodiscovery link with title=%s because href is empty.", name);
                continue;
            }

            string resolved_url;
            try {
                resolved_url = GLib.Uri.resolve_relative (get_uri (), href, GLib.UriFlags.NONE);
            } catch (GLib.UriError error) {
                C.warning ("Couldn't resolve relative href=%s attribute of opensearch autodiscovery link with name=%s: %s",
                           href, name, error.message);
                continue;
            }
            try {
                GLib.Uri.is_valid (resolved_url, GLib.UriFlags.NONE);
            } catch (GLib.UriError error) {
                C.warning ("Resolved opensearch autodiscovery link's href %s isn't a valid URI: %s",
                           resolved_url, error.message);
                continue;
            }
            unowned string? scheme = GLib.Uri.peek_scheme (resolved_url);
            if (scheme != "http" && scheme != "https") {
                C.warning ("Invalid href URI scheme for opensearch autodiscovery link %s.", resolved_url);
                continue;
            }

            links += new Ephy.OpensearchAutodiscoveryLink (name, resolved_url);
        }

        if (opensearch_engines == null)
            return;

        /* When we've reached that point, it means we've loaded a new page, so it
         * doesn't make sense to keep the previous search engines in the list model.
         * Instead, we just replace all of them with the new ones we found, all
         * in one go.
         */
        opensearch_engines.splice (0, opensearch_engines.get_n_items (), links);
        opensearch_engines.sort ((a, b) => {
            return GLib.strcmp (((Ephy.OpensearchAutodiscoveryLink) a).name, ((Ephy.OpensearchAutodiscoveryLink) b).name);
        });
        search_engines_loaded ();
    }

    private void on_document_loaded () {
        /* Only query the list of search engines once we've finished loading the page and hence have a full DOM. */
        if (_document_type == Ephy.WebViewDocumentType.HTML &&
            !_is_blank &&
            !is_newtab () &&
            !is_overview ()) {
            /* Update the list of autodiscovered OpenSearch engines. */
            evaluate_javascript.begin ("Ephy.getOpenSearchLinks();", -1,
                                       Ephy.EmbedShell.get_default ().get_guid (), null, null,
                                       (source, result) => { get_opensearch_links_cb (result); });
        }
    }

    private void load_changed_cb (WebKit.LoadEvent load_event) {
        freeze_notify ();

        in_auth_dialog = false;

        /* Warning: the URI property may remain set to the URI of the
         * previously-loaded page until WEBKIT_LOAD_COMMITTED! During
         * WEBKIT_LOAD_STARTED, it may or may not match the URI being loaded.
         */
        switch (load_event) {
            case WebKit.LoadEvent.STARTED:
                load_has_failed = false;
                /* An answer about the page before this one is of no use now */
                if (blocked_check != null)
                    blocked_check.cancel ();
                _document_type = Ephy.WebViewDocumentType.HTML;

                remove_source (ref snapshot_timeout_id);
                pending_snapshot_uri = null;

                if (_address == null || _address == "") {
                    /* We've probably never loaded any page before. */
                    set_address (get_uri ());
                }

                set_loading_message (null);
                break;

            case WebKit.LoadEvent.REDIRECTED:
                break;

            case WebKit.LoadEvent.COMMITTED:
                ever_committed = true;

                /* Title and location. */
                string uri = get_uri ();
                set_committed_location (uri);
                update_security_status_for_committed_load (uri);

                /* History. */
                if (Ephy.embed_utils_is_no_show_address (uri))
                    freeze_history ();

                if (!history_frozen) {
                    string history_uri = uri;

                    /* TODO: move the normalization down to the history service? */
                    if (uri.has_prefix (Defines.EPHY_ABOUT_SCHEME))
                        history_uri = "about:%s".printf ((string) ((char*) uri + Defines.EPHY_ABOUT_SCHEME.length + 1));

                    history_service.add_url_visit (history_uri, null, GLib.get_real_time (), visit_type, true);
                }

                if (loading_error_page)
                    loading_error_page = false;
                else
                    error_page = Ephy.WebViewErrorPage.PAGE_NONE;

                unregister_message_handlers ();
                register_pending_message_handlers ();

                restore_zoom_level (uri);
                break;

            case WebKit.LoadEvent.FINISHED:
                /* If the load was canceled before WEBKIT_LOAD_COMMITTED, we must avoid
                 * improper message handler registration on next WEBKIT_LOAD_COMMITTED, so
                 * we need to unregister here.
                 *
                 * But if the load has just failed, we may be about to start a subsequent
                 * load to display an error page, in which case we must not unregister.
                 *
                 * Confusing: although loading_error_page is set to FALSE on
                 * WEBKIT_LOAD_COMMITTED, above, it will get set to TRUE later on. Error
                 * pages are loaded in load_failed_cb().
                 */
                if (!loading_error_page)
                    unregister_pending_message_handlers ();

                unset_loading_message ();

                /* Ensure we load the icon for this web view, if available. */
                update_icon ();

                visit_type = Ephy.HistoryPageVisitType.NONE;
                placeholder_load = false;

                if (_entering_reader_mode) {
                    _entering_reader_mode = false;

                    is_setting_zoom = true;
                    set_zoom_level (Ephy.settings_get (Prefs.EPHY_PREFS_WEB_SCHEMA).get_double (Prefs.EPHY_PREFS_WEB_READER_MODE_ZOOM_LEVEL));
                    is_setting_zoom = false;

                    notify_property ("entering-reader-mode");
                }

                Ephy.EmbedShellMode mode = Ephy.EmbedShell.get_default ().mode;
                if (!history_frozen &&
                    mode != Ephy.EmbedShellMode.INCOGNITO &&
                    mode != Ephy.EmbedShellMode.APPLICATION) {
                    /* FIXME: The 1s delay is a workaround to allow time to render the page and get a favicon.
                     * https://bugzilla.gnome.org/show_bug.cgi?id=761065
                     * https://bugs.webkit.org/show_bug.cgi?id=164180
                     */
                    if (snapshot_timeout_id == 0) {
                        snapshot_timeout_id = EmbedC.timeout_add_seconds_full (GLib.Priority.LOW, 1,
                                                                               maybe_take_snapshot, this, null);
                        pending_snapshot_uri = get_uri ();
                    }
                }

                if (!history_frozen) {
                    /* Loading a page again is another visit */
                    activity_uri = null;
                    queue_activity ();
                }

                thaw_history ();

                remove_source (ref reader_js_timeout);

                if (!Ephy.embed_utils_is_no_show_address (_address))
                    reader_js_timeout = EmbedC.idle_add_once (run_readability_js_if_needed, this);

                client_certificate_manager = null;
                break;
        }

        thaw_notify ();
    }

    /* Makes the view pretend a page that will eventually be loaded is already there. */
    public void set_placeholder (string uri, string? title) {
        /* We want only the actual load to be the one recorded in history, but
         * doing a load here is the simplest way to replace the loading
         * spinner with the favicon. */
        freeze_history ();

        placeholder_load = true;

        var effective_uri = Ephy.embed_utils_normalize_address (uri);
        var html = GLib.Markup.printf_escaped ("<head><title>%s</title></head>", title);

        load_alternate_html (html, effective_uri, null);

        set_address (effective_uri);
    }

    private static unowned string resource_text (string path, out GLib.Bytes bytes) {
        try {
            bytes = GLib.resources_lookup_data (path, GLib.ResourceLookupFlags.NONE);
        } catch (GLib.Error e) {
            GLib.error ("%s", e.message);
        }

        /* Resources are stored with a terminating nul */
        return (string) bytes.get_data ();
    }

    private static string detailed_message_from_tls_errors (GLib.TlsCertificateFlags flags) {
        string[] errors = {};

        if ((flags & GLib.TlsCertificateFlags.BAD_IDENTITY) != 0) {
            /* Possible error message when a site presents a bad certificate. */
            errors += _("This website presented identification that belongs to a different website.");
        }

        if ((flags & GLib.TlsCertificateFlags.EXPIRED) != 0) {
            /* Possible error message when a site presents a bad certificate. */
            errors += _("This website’s identification is too old to trust. Check the date on your computer’s calendar.");
        }

        if ((flags & GLib.TlsCertificateFlags.UNKNOWN_CA) != 0) {
            /* Possible error message when a site presents a bad certificate. */
            errors += _("This website’s identification was not issued by a trusted organization.");
        }

        if ((flags & GLib.TlsCertificateFlags.GENERIC_ERROR) != 0) {
            /* Possible error message when a site presents a bad certificate. */
            errors += _("This website’s identification could not be processed. It may be corrupted.");
        }

        if ((flags & GLib.TlsCertificateFlags.REVOKED) != 0) {
            /* Possible error message when a site presents a bad certificate. */
            errors += _("This website’s identification has been revoked by the trusted organization that issued it.");
        }

        if ((flags & GLib.TlsCertificateFlags.INSECURE) != 0) {
            /* Possible error message when a site presents a bad certificate. */
            errors += _("This website’s identification cannot be trusted because it uses very weak encryption.");
        }

        if ((flags & GLib.TlsCertificateFlags.NOT_ACTIVATED) != 0) {
            /* Possible error message when a site presents a bad certificate. */
            errors += _("This website’s identification is only valid for future dates. Check the date on your computer’s calendar.");
        }

        if (errors.length == 1)
            return errors[0];

        assert (errors.length > 1);

        var message = new GLib.StringBuilder ("<ul>");
        foreach (unowned string error in errors)
            message.append_printf ("<li>%s</li>", error);
        message.append ("</ul>");

        return message.str;
    }

    /* The error page currently displayed, if any */
    public Ephy.WebViewErrorPage get_error_page () {
        return error_page;
    }

    /* What an error page's template is filled with. Parts left unset print as "(null)" in hidden elements. */
    private class ErrorPageContent {
        public string? page_title;
        public string? message_title;
        public string? message_body;
        public string? message_details;
        public string? button_label;
        public string? button_action;
        public unowned string? button_accesskey;
        public string? hidden_button_label;
        public string? hidden_button_action;
        public unowned string? hidden_button_accesskey;
        public unowned string? icon_name;
        public unowned string? style = "default";

        /* The "Reload" button of the pages shown when something went wrong */
        public void set_reload_button (uint64 page_id) {
            /* The button on the error page. DO NOT ADD MNEMONICS HERE. */
            button_label = _("Reload");
            button_action = "window.webkit.messageHandlers.reloadPage.postMessage(%" + uint64.FORMAT_MODIFIER + "u);";
            button_action = button_action.printf (page_id);
            /* Mnemonic for the Reload button on browser error pages. */
            button_accesskey = C_("reload-access-key", "R");
        }

        public void set_back_button () {
            /* The button on the error page. DO NOT ADD MNEMONICS HERE. */
            button_label = _("Go Back");
            button_action = "window.history.back();";
            /* Mnemonic for the Go Back button on the error page. */
            button_accesskey = C_("back-access-key", "B");
        }
    }

    /* Note we go to some effort to avoid error-prone markup in translatable
     * strings. Everywhere, but also here on the error pages in particular. */

    private void format_network_error_page (ErrorPageContent content, string origin, string reason) {
        /* Page title when a site cannot be loaded due to a network error. */
        content.page_title = _("Problem Loading Page");

        /* Message title when a site cannot be loaded due to a network error. */
        content.message_title = _("Unable to display this website");

        var formatted_origin = "<strong>%s</strong>".printf (Ephy.encode_for_html (origin));
        /* Error details when a site cannot be loaded due to a network error. */
        var first_paragraph = _("The site at %s seems to be unavailable.").printf (formatted_origin);
        /* Further error details when a site cannot be loaded due to a network error. */
        unowned string second_paragraph = _("It may be temporarily inaccessible or moved to a new address. You may wish to verify that your internet connection is working correctly.");
        content.message_body = "<p>%s</p><p>%s</p>".printf (first_paragraph, second_paragraph);

        var formatted_reason = "<i>%s</i>".printf (Ephy.encode_for_html (reason));
        /* Technical details when a site cannot be loaded due to a network error. */
        first_paragraph = _("The precise error was: %s").printf (formatted_reason);
        content.message_details = "<p>%s</p>".printf (first_paragraph);

        content.set_reload_button (get_page_id ());

        content.icon_name = "network-error-symbolic.svg";
    }

    private void format_crash_error_page (ErrorPageContent content, string uri) {
        /* Page title when a site cannot be loaded due to a page crash error. */
        content.page_title = _("Problem Loading Page");

        /* Message title when a site cannot be loaded due to a page crash error. */
        content.message_title = _("Oops! There may be a problem");

        var formatted_uri = "<strong>%s</strong>".printf (Ephy.encode_for_html (uri));
        /* Error details when a site cannot be loaded due to a page crash error. */
        var first_paragraph = _("The page %s may have caused Oculus Web to close unexpectedly.").printf (formatted_uri);

        var formatted_distributor = "<strong>%s</strong>".printf ("Oculus Web");
        /* Further error details when a site cannot be loaded due to a page crash error. */
        var second_paragraph = _("If this happens again, please report the problem to the %s developers.").printf (formatted_distributor);

        content.message_body = "<p>%s</p><p>%s</p>".printf (first_paragraph, second_paragraph);

        content.set_reload_button (get_page_id ());

        content.icon_name = "computer-fail-symbolic.svg";
    }

    private void format_process_crash_error_page (ErrorPageContent content) {
        /* Page title when a site cannot be loaded due to a process crash error. */
        content.page_title = _("Problem Displaying Page");

        /* Message title when a site cannot be loaded due to a process crash error. */
        content.message_title = _("Oops!");

        /* Error details when a site cannot be loaded due to a process crash error. */
        unowned string first_paragraph = _("Something went wrong while displaying this page. Please reload or visit a different page to continue.");
        content.message_body = "<p>%s</p>".printf (first_paragraph);

        content.set_reload_button (get_page_id ());

        content.icon_name = "computer-fail-symbolic.svg";
    }

    private void format_unresponsive_process_error_page (ErrorPageContent content) {
        /* Page title when web content has become unresponsive. */
        content.page_title = _("Unresponsive Page");

        /* Message title when web content has become unresponsive. */
        content.message_title = _("Uh-oh!");

        /* Error details when web content has become unresponsive. */
        unowned string first_paragraph = _("This page has been unresponsive for too long. Please reload or visit a different page to continue.");
        content.message_body = "<p>%s</p>".printf (first_paragraph);

        content.set_reload_button (get_page_id ());

        content.icon_name = "computer-fail-symbolic.svg";
    }

    private void format_tls_error_page (ErrorPageContent content, string origin) {
        /* Page title when a site is not loaded due to an invalid TLS certificate. */
        content.page_title = _("Security Violation");

        /* Message title when a site is not loaded due to an invalid TLS certificate. */
        content.message_title = _("This Connection is Not Secure");

        var formatted_origin = "<strong>%s</strong>".printf (Ephy.encode_for_html (origin));
        /* Error details when a site is not loaded due to an invalid TLS certificate. */
        var first_paragraph = _("This does not look like the real %s. Attackers might be trying to steal or alter information going to or from this site.").printf (formatted_origin);

        content.message_body = "<p>%s</p>".printf (first_paragraph);
        content.message_details = detailed_message_from_tls_errors (tls_errors);

        content.set_back_button ();

        /* The hidden button on the invalid TLS certificate error page. Do not add mnemonics here. */
        content.hidden_button_label = _("Accept Risk and Proceed");
        content.hidden_button_action = "window.webkit.messageHandlers.tlsErrorPage.postMessage(%s);".printf (get_page_id ().to_string ());
        /* Mnemonic for the Accept Risk and Proceed button on the invalid TLS certificate error page. */
        content.hidden_button_accesskey = C_("proceed-anyway-access-key", "P");

        content.icon_name = "channel-insecure-symbolic.svg";
        content.style = "danger";
    }

    private void format_no_such_file_error_page (ErrorPageContent content) {
        /* Page title on no such file error page */
        content.page_title = _("File not found");

        /* Message title on the no such file error page. */
        content.message_title = _("File not found");

        var formatted_address = "<strong>%s</strong>".printf (Ephy.encode_for_html (_address));

        var first_paragraph = _("%s could not be found.").printf (formatted_address);
        unowned string second_paragraph = _("Please check the file name for capitalization or other typing errors. Also check if it has been moved, renamed, or deleted.");

        content.message_body = "<p>%s</p><p>%s</p>".printf (first_paragraph, second_paragraph);

        content.set_back_button ();

        content.icon_name = "computer-fail-symbolic.svg";
    }

    private void format_blocked_site_error_page (ErrorPageContent content, string uri, string? reason) {
        string? host = family_host (uri);
        var encoded_host = Ephy.encode_for_html (host != null ? host : uri);
        var encoded_reason = Ephy.encode_for_html (reason != null ? reason : "");

        /* Page title on the page shown for a website blocked by parental controls */
        content.page_title = _("Website blocked");
        content.message_title = _("This site is blocked");

        if (blocked_request == "waiting") {
            content.message_body = "<p><strong>%s</strong></p><p>%s</p><p>%s</p>".printf (encoded_host, encoded_reason,
                                   _("Waiting for your parent. This page opens by itself when they allow it."));
            /* The button on the blocked website page. DO NOT ADD MNEMONICS HERE. */
            content.button_label = _("Check Again");
        } else if (blocked_request == "declined") {
            content.message_body = "<p><strong>%s</strong></p><p>%s</p><p>%s</p>".printf (encoded_host, encoded_reason,
                                   _("Your parent said no."));
            /* The button on the blocked website page. DO NOT ADD MNEMONICS HERE. */
            content.button_label = _("Ask Again");
        } else {
            content.message_body = "<p><strong>%s</strong></p><p>%s</p>".printf (encoded_host, encoded_reason);
            /* The buttons on the blocked website page. DO NOT ADD MNEMONICS HERE. */
            content.button_label = blocked_request == "none" ? _("Allow This Website…") : _("Ask a Parent");
        }

        content.button_action = "window.webkit.messageHandlers.allowSite.postMessage(%s);".printf (get_page_id ().to_string ());
        /* Mnemonic for the button on the blocked website page. */
        content.button_accesskey = C_("allow-access-key", "A");

        content.icon_name = "website-blocked.svg";
        content.style = "blocked";
    }

    /* Loads an error page appropriate for @page, shown for the failure of @uri. */
    public void load_error_page (string uri, Ephy.WebViewErrorPage page, GLib.Error? error) {
        assert (page != Ephy.WebViewErrorPage.PAGE_NONE);

        loading_error_page = true;
        error_page = page;

        if (page == Ephy.WebViewErrorPage.INVALID_TLS_CERTIFICATE)
            set_security_level (Ephy.SecurityLevel.UNACCEPTABLE_CERTIFICATE);
        else
            set_security_level (Ephy.SecurityLevel.LOCAL_PAGE);

        string reason = error != null ? error.message : _("None specified");

        string? origin = Ephy.uri_to_security_origin (uri);
        if (origin == null)
            origin = uri;

        var lang = Gtk.get_default_language ().to_string ();
        for (char* p = (char*) lang; *p != '\0'; p++) {
            if (*p == '_' || *p == '-' || *p == '@') {
                *p = '\0';
                break;
            }
        }

        var content = new ErrorPageContent ();

        switch (page) {
            case Ephy.WebViewErrorPage.PAGE_NETWORK_ERROR:
                format_network_error_page (content, origin, reason);
                break;
            case Ephy.WebViewErrorPage.PAGE_CRASH:
                format_crash_error_page (content, uri);
                break;
            case Ephy.WebViewErrorPage.PROCESS_CRASH:
                format_process_crash_error_page (content);
                break;
            case Ephy.WebViewErrorPage.UNRESPONSIVE_PROCESS:
                format_unresponsive_process_error_page (content);
                break;
            case Ephy.WebViewErrorPage.INVALID_TLS_CERTIFICATE:
                format_tls_error_page (content, origin);
                break;
            case Ephy.WebViewErrorPage.NO_SUCH_FILE:
                format_no_such_file_error_page (content);
                break;
            case Ephy.WebViewErrorPage.BLOCKED_SITE:
                format_blocked_site_error_page (content, uri, blocked_reason);
                break;
            default:
                assert_not_reached ();
        }

        update_icon ();

        GLib.Bytes html_file;
        GLib.Bytes css_file;
        unowned string template = resource_text (PAGE_TEMPLATE_ERROR, out html_file);
        unowned string style_sheet = resource_text (PAGE_TEMPLATE_ERROR_CSS, out css_file);

        /* The HTML file is trusted input. */
        string html = template.printf (
            lang, lang,
            Gtk.Widget.get_default_direction () == Gtk.TextDirection.RTL ? "rtl" : "ltr",
            content.page_title,
            style_sheet,
            content.button_action, content.hidden_button_action,
            content.style,
            content.icon_name,
            content.message_title, content.message_body,
            content.message_details != null ? "visible" : "hidden",
            _("Technical information"),
            content.message_details,
            content.hidden_button_label != null ? "visible" : "hidden",
            content.hidden_button_accesskey, content.hidden_button_label,
            content.button_accesskey, content.button_label);

        register_message_handler_for_next_load (Ephy.WebViewMessageHandler.RELOAD_PAGE_MESSAGE_HANDLER);
        if (page == Ephy.WebViewErrorPage.INVALID_TLS_CERTIFICATE)
            register_message_handler_for_next_load (Ephy.WebViewMessageHandler.TLS_ERROR_PAGE_MESSAGE_HANDLER);
        if (page == Ephy.WebViewErrorPage.BLOCKED_SITE)
            register_message_handler_for_next_load (Ephy.WebViewMessageHandler.BLOCKED_PAGE_MESSAGE_HANDLER);

        /* Make our history backend ignore the next page load, since it will be an error page. */
        freeze_history ();
        load_alternate_html (html, uri, null);
    }

    private bool load_failed_cb (WebKit.LoadEvent load_event, string uri, GLib.Error error) {
        load_has_failed = true;
        set_link_message (null);

        if (!(error is WebKit.MediaError) && !(error is WebKit.NetworkError) && !(error is WebKit.PolicyError)) {
            if (_address != null && _address.has_prefix ("file:"))
                load_error_page (uri, Ephy.WebViewErrorPage.NO_SUCH_FILE, error);
            else
                load_error_page_unless_blocked (uri, Ephy.WebViewErrorPage.PAGE_NETWORK_ERROR, error);
            return true;
        }

        if (error is WebKit.NetworkError.FAILED ||
            error is WebKit.NetworkError.TRANSPORT ||
            error is WebKit.NetworkError.UNKNOWN_PROTOCOL ||
            error is WebKit.NetworkError.FILE_DOES_NOT_EXIST ||
            error is WebKit.PolicyError.FAILED ||
            error is WebKit.PolicyError.CANNOT_SHOW_MIME_TYPE ||
            error is WebKit.PolicyError.CANNOT_SHOW_URI ||
            error is WebKit.PolicyError.CANNOT_USE_RESTRICTED_PORT) {
            load_error_page_unless_blocked (uri, Ephy.WebViewErrorPage.PAGE_NETWORK_ERROR, error);
            return true;
        }

        if (error is WebKit.NetworkError.CANCELLED) {
            if (_typed_address == null)
                set_address (get_uri ());
        } else if (error is WebKit.PolicyError.FRAME_LOAD_INTERRUPTED_BY_POLICY_CHANGE) {
            /* If we are going to download something, and this is the first
             * page to load in this tab, we may want to close it down. */
            if (!ever_committed)
                download_only_load ();
        }

        return false;
    }

    private bool load_failed_with_tls_error_cb (string uri, GLib.TlsCertificate tls_certificate,
                                                GLib.TlsCertificateFlags errors) {
        certificate = tls_certificate;
        tls_errors = errors;
        tls_error_failing_uri = uri;
        load_error_page_unless_blocked (uri, Ephy.WebViewErrorPage.INVALID_TLS_CERTIFICATE, null);

        return true;
    }

    private void close_web_view_cb () {
        unowned Gtk.Root? root = get_root ();

        C.debug ("[ ephy-web-view.vala ] close web view");

        if (root is Ephy.EmbedContainer)
            ((Ephy.EmbedContainer) root).remove_child (get_embed ());
        else
            ((Gtk.Window) root).destroy ();
    }

    private void zoom_changed_cb (GLib.Object object, GLib.ParamSpec pspec) {
        double zoom = get_zoom_level ();

        if (is_setting_zoom)
            return;

        if (get_display_address ().has_prefix ("ephy-reader:")) {
            Ephy.settings_get (Prefs.EPHY_PREFS_WEB_SCHEMA).set_double (Prefs.EPHY_PREFS_WEB_READER_MODE_ZOOM_LEVEL, zoom);
            return;
        }

        unowned string location = get_address ();
        if (Ephy.embed_utils_address_has_web_scheme (location))
            history_service.set_url_zoom_level (location, zoom, null, null);
    }

    private bool script_dialog_cb (WebKit.ScriptDialog dialog) {
        if (dialog.get_dialog_type () != WebKit.ScriptDialogType.BEFORE_UNLOAD_CONFIRM)
            return false;

        /* Ignore beforeunload events for now until we properly support webkit_web_view_try_close()
         * See https://bugzilla.gnome.org/show_bug.cgi?id=722032.
         */
        dialog.confirm_set_confirmed (true);

        return true;
    }

    private static unowned string? enum_nick (GLib.Type enum_type, int value) {
        var enum_class = (GLib.EnumClass) enum_type.class_ref ();
        unowned GLib.EnumValue? enum_value = enum_class.get_value (value);

        return enum_value != null ? enum_value.value_nick : null;
    }

    private void reader_settings_changed_cb (GLib.Settings settings, string key) {
        update_reader_style ();
    }

    private void style_changed_cb (GLib.Object object, GLib.ParamSpec pspec) {
        update_reader_style ();
    }

    private void update_reader_style () {
        if (_address == null || !_address.has_prefix (Defines.EPHY_READER_SCHEME))
            return;

        unowned GLib.Settings reader_settings = Ephy.settings_get (Prefs.EPHY_PREFS_READER_SCHEMA);
        unowned string? font_style = enum_nick (typeof (Ephy.PrefsReaderFontStyle),
                                                reader_settings.get_enum (Prefs.EPHY_PREFS_READER_FONT_STYLE));
        unowned string? color_scheme;

        unowned Adw.StyleManager style_manager = Adw.StyleManager.get_default ();

        if (style_manager.system_supports_color_schemes)
            color_scheme = style_manager.dark ? "dark" : "light";
        else
            color_scheme = enum_nick (typeof (Ephy.PrefsReaderColorScheme),
                                      reader_settings.get_enum (Prefs.EPHY_PREFS_READER_COLOR_SCHEME));

        var js_snippet = "document.body.className = '%s %s'".printf (font_style, color_scheme);
        evaluate_javascript.begin (js_snippet, -1, Ephy.EmbedShell.get_default ().get_guid (), null, null);
    }

    public bool autofill_popup_enabled () {
        return popup_enabled;
    }

    public void autofill_disable_popup () {
        popup_enabled = false;
    }

    private void authenticate_succeeded_cb (WebKit.AuthenticationRequest request, WebKit.Credential? credential) {
        unowned Ephy.EmbedShell shell = Ephy.EmbedShell.get_default ();

        if (credential.get_persistence () != WebKit.CredentialPersistence.PERMANENT ||
            !shell.should_remember_passwords ())
            return;

        var origin = request.get_security_origin ().to_string ();
        shell.get_password_manager ().save_login (origin,
                                                  origin,
                                                  credential.get_username (),
                                                  credential.get_password (),
                                                  "org.gnome.Epiphany.HTTPAuthCredentials.Username",
                                                  "org.gnome.Epiphany.HTTPAuthCredentials.Password");
        offer_password_sync.begin (get_root () as Gtk.Window);
    }

    private void prepare_for_authentication_dialog (WebKit.AuthenticationRequest request) {
        request.set_can_save_credentials (Ephy.EmbedShell.get_default ().should_remember_passwords ());
        request.authenticated.connect (authenticate_succeeded_cb);
        in_auth_dialog = true;
    }

    private void auth_password_query_finished (Ephy.PasswordManager password_manager, GLib.AsyncResult result,
                                               WebKit.AuthenticationRequest request) {
        GLib.List<Ephy.PasswordRecord> records;

        try {
            records = password_manager.query_finish (result);
        } catch (GLib.Error error) {
            if (!(error is GLib.IOError.CANCELLED))
                C.warning ("Failed to query passwords for authentication: %s", error.message);
            return;
        }

        /* There can be one per username: the one saved last is the likeliest to still work */
        unowned Ephy.PasswordRecord? record = records != null ? records.data : null;
        foreach (unowned Ephy.PasswordRecord candidate in records) {
            if (candidate.get_time_password_changed () > record.get_time_password_changed ())
                record = candidate;
        }

        if (record != null) {
            var credential = new WebKit.Credential (record.username, record.password,
                                                    WebKit.CredentialPersistence.NONE);
            request.authenticate (credential);
            offer_password_sync.begin (get_root () as Gtk.Window);
        } else {
            prepare_for_authentication_dialog (request);
            /* Hack: display WebKit's default auth dialog by invoking the default handler, which we previously canceled. */
            base.authenticate (request);
        }
    }

    private bool authenticate_cb (WebKit.AuthenticationRequest request) {
        unowned Ephy.EmbedShell shell = Ephy.EmbedShell.get_default ();
        WebKit.AuthenticationScheme scheme = request.get_scheme ();

        if (scheme == WebKit.AuthenticationScheme.CLIENT_CERTIFICATE_REQUESTED) {
            client_certificate_manager = null;
            client_certificate_manager = Ephy.ClientCertificateManager.request_certificate (this, request);
            return true;
        } else if (scheme == WebKit.AuthenticationScheme.CLIENT_CERTIFICATE_PIN_REQUESTED) {
            assert (client_certificate_manager != null);
            client_certificate_manager.request_certificate_pin (this, request);
            client_certificate_manager = null;
            return true;
        }

        /* On a retry the saved password has just been refused: ask, or it is sent for ever */
        if (!shell.should_remember_passwords () || request.is_retry ()) {
            prepare_for_authentication_dialog (request);
            /* Return FALSE to display WebKit's default auth dialog. */
            return false;
        }

        var origin = request.get_security_origin ().to_string ();
        unowned Ephy.PasswordManager password_manager = shell.get_password_manager ();
        password_manager.query (null,
                                origin,
                                origin,
                                null,
                                "org.gnome.Epiphany.HTTPAuthCredentials.Username",
                                "org.gnome.Epiphany.HTTPAuthCredentials.Password",
                                false,
                                cancellable,
                                (source, result) => {
            auth_password_query_finished ((Ephy.PasswordManager) source, result, request);
        });
        return true;
    }

    private static void reply_password (WebKit.UserMessage message, string? username, string? password) {
        message.send_reply (new WebKit.UserMessage ("PasswordManager.QueryPasswordResponse",
                                                    new GLib.Variant ("(msms)", username, password)));
    }

    private void password_manager_query_finished (Ephy.PasswordManager password_manager, GLib.AsyncResult result,
                                                  WebKit.UserMessage message, string origin) {
        GLib.List<Ephy.PasswordRecord> records;

        try {
            records = password_manager.query_finish (result);
        } catch (GLib.Error error) {
            if (!(error is GLib.IOError.CANCELLED))
                C.warning ("Failed to query passwords: %s", error.message);
            reply_password (message, null, null);
            return;
        }

        string? real_origin = Ephy.uri_to_security_origin (get_uri ());
        if (real_origin != origin) {
            C.debug ("Extension's origin '%s' doesn't match real origin '%s'", origin, real_origin);
            reply_password (message, null, null);
            return;
        }

        unowned Ephy.PasswordRecord? record = records != null ? records.data : null;
        if (record != null) {
            reply_password (message, record.username, record.password);
            offer_password_sync.begin (get_root () as Gtk.Window);
        } else {
            reply_password (message, null, null);
        }
    }

    private bool password_manager_handle_query_usernames_message (WebKit.UserMessage message) {
        var builder = new GLib.VariantBuilder (GLib.VariantType.STRING_ARRAY);
        unowned GLib.Variant? parameters = message.get_parameters ();

        if (parameters != null && parameters.is_of_type (GLib.VariantType.STRING)) {
            unowned string origin = parameters.get_string ();
            string? real_origin = Ephy.uri_to_security_origin (get_uri ());

            if (real_origin != origin) {
                C.debug ("Extension's origin '%s' doesn't match real origin '%s'", origin, real_origin);
            } else {
                unowned Ephy.PasswordManager password_manager = Ephy.EmbedShell.get_default ().get_password_manager ();

                foreach (unowned string username in password_manager.get_usernames_for_origin (origin))
                    builder.add ("s", username);
            }
        }

        message.send_reply (new WebKit.UserMessage ("PasswordManager.QueryUsernamesResponse", builder.end ()));
        return true;
    }

    private static string? maybe_string (GLib.Variant parameters, int index) {
        GLib.Variant? value = parameters.get_child_value (index).get_maybe ();

        return value != null ? value.get_string () : null;
    }

    private bool password_manager_handle_query_password_message (WebKit.UserMessage message) {
        unowned GLib.Variant? parameters = message.get_parameters ();

        if (parameters == null || !parameters.is_of_type (new GLib.VariantType ("(ssmsmsms)"))) {
            reply_password (message, null, null);
            return true;
        }

        string origin = parameters.get_child_value (0).get_string ();
        string target_origin = parameters.get_child_value (1).get_string ();
        string? username = maybe_string (parameters, 2);
        string? username_field = maybe_string (parameters, 3);
        string? password_field = maybe_string (parameters, 4);

        /* Don't include username_field in queries unless we actually have a username
         * to go along with it, or the query will fail because we don't save
         * username_field without a corresponding username.
         */
        if (username == null)
            username_field = null;

        unowned Ephy.PasswordManager password_manager = Ephy.EmbedShell.get_default ().get_password_manager ();
        password_manager.query (null,
                                origin,
                                target_origin,
                                username,
                                username_field,
                                password_field,
                                true,
                                cancellable,
                                (source, result) => {
            password_manager_query_finished ((Ephy.PasswordManager) source, result, message, origin);
        });
        return true;
    }

    private static void reply_field_value (WebKit.UserMessage message, string value) {
        message.send_reply (new WebKit.UserMessage ("EphyAutoFill.GetFieldValueResponse",
                                                    new GLib.Variant ("(s)", value)));
    }

    private static void get_field_value (Ephy.AutofillField field, GLib.Cancellable? cancellable,
                                         WebKit.UserMessage message) {
        WebKit.UserMessage held = message;

        Ephy.autofill_storage_get (field, cancellable, (source, result) => {
            string? value = null;

            try {
                value = Ephy.autofill_storage_get_finish (result);
            } catch (GLib.Error error) {
                if (!(error is GLib.IOError.CANCELLED))
                    C.warning ("Could not get autofill storage data: %s", error.message);
            }

            reply_field_value (held, value != null ? value : "");
        });
    }

    private bool autofill_get_field_value (WebKit.UserMessage message) {
        unowned GLib.Variant? parameters = message.get_parameters ();

        if (parameters == null || !parameters.is_of_type (new GLib.VariantType ("(i)"))) {
            reply_field_value (message, "");
            return true;
        }

        int32 field = parameters.get_child_value (0).get_int32 ();

        get_field_value ((Ephy.AutofillField) field, cancellable, message);

        return true;
    }

    private bool user_message_received_cb (WebKit.UserMessage message) {
        unowned string name = message.get_name ();

        if (name == "PasswordManager.QueryUsernames")
            return password_manager_handle_query_usernames_message (message);

        if (name == "PasswordManager.QueryPassword")
            return password_manager_handle_query_password_message (message);

        if (name == "EphyAutoFill.GetFieldValue")
            return autofill_get_field_value (message);

        if (name.has_prefix ("Passkeys."))
            return Ephy.Passkeys.handle_message (this, message);

        /* We don't have appropriate API here to know when the document is done loading,
         * so the web process extension must tell us when that happens instead.
         */
        if (name == "DocumentLoaded") {
            on_document_loaded ();
            return true;
        }

        return false;
    }

    private void scale_factor_changed_cb (GLib.Object object, GLib.ParamSpec pspec) {
        update_icon ();
    }

    private bool query_permission_state_cb (WebKit.PermissionStateQuery query) {
        unowned string name = query.get_name ();
        Ephy.PermissionType permission_type;

        /* See https://w3c.github.io/permissions and https://github.com/w3c/webappsec-permissions-policy/blob/main/features.md */
        if (name == "notifications")
            permission_type = Ephy.PermissionType.SHOW_NOTIFICATIONS;
        else if (name == "geolocation")
            permission_type = Ephy.PermissionType.ACCESS_LOCATION;
        else if (name == "microphone")
            permission_type = Ephy.PermissionType.ACCESS_MICROPHONE;
        else if (name == "camera")
            permission_type = Ephy.PermissionType.ACCESS_WEBCAM;
        else if (name == "display")
            permission_type = Ephy.PermissionType.ACCESS_DISPLAY;
        else if (name == "autoplay")
            permission_type = Ephy.PermissionType.AUTOPLAY_POLICY;
        else
            return false;

        var origin = query.get_security_origin ().to_string ();

        unowned Ephy.PermissionsManager permissions_manager = Ephy.EmbedShell.get_default ().get_permissions_manager ();
        switch (permissions_manager.get_permission (permission_type, origin)) {
            case Ephy.Permission.UNDECIDED:
                query.finish (WebKit.PermissionState.PROMPT);
                break;
            case Ephy.Permission.DENY:
                query.finish (WebKit.PermissionState.DENIED);
                break;
            case Ephy.Permission.PERMIT:
                query.finish (WebKit.PermissionState.GRANTED);
                break;
        }

        return true;
    }

    /* Loads the request, after normalizing its address */
    [CCode (cname = "ephy_web_view_load_request")]
    public void ephy_load_request (WebKit.URIRequest request) {
        request.set_uri (Ephy.embed_utils_normalize_address (request.get_uri ()));
        load_request (request);
    }

    public void load_url (string url) {
        assert (Ephy.embed_utils_address_is_valid (url));

        var effective_url = Ephy.embed_utils_normalize_address (url);
        if (effective_url.has_prefix ("javascript:")) {
            string decoded_url;
            try {
                decoded_url = GLib.Uri.parse (effective_url, GLib.UriFlags.PARSE_RELAXED).to_string ();
            } catch (GLib.UriError e) {
                return;
            }
            evaluate_javascript.begin (decoded_url, -1, null, null, null);
        } else {
            load_uri (effective_url);
        }
    }

    public bool is_overview () {
        return _address == Defines.EPHY_ABOUT_SCHEME + ":overview" || _address == "about:overview";
    }

    public bool is_newtab () {
        return _address == Defines.EPHY_ABOUT_SCHEME + ":newtab" || _address == "about:newtab";
    }

    /* The address of the loaded page, percent-encoded, so not to be shown to the user. */
    public unowned string get_address () {
        if (_address != null) {
            if (_address.has_prefix (Defines.EPHY_READER_SCHEME))
                return (string) ((char*) _address + Defines.EPHY_READER_SCHEME.length + 1);

            return _address;
        }

        return "about:blank";
    }

    /* The address of the loaded page, decoded for display */
    public unowned string get_display_address () {
        return _display_address != null ? _display_address : "about:blank";
    }

    /* The OpenSearch engines detected in the current page with link tags */
    public unowned GLib.ListModel get_opensearch_engines () {
        return opensearch_engines;
    }

    [CCode (cname = "ephy_web_view_is_loading")]
    public bool ephy_is_loading () {
        return is_loading;
    }

    [CCode (cname = "ephy_web_view_load_failed")]
    public bool has_load_failed () {
        return load_has_failed;
    }

    public Ephy.WebViewNavigationFlags get_navigation_flags () {
        return nav_flags;
    }

    public void set_link_message (string? message) {
        if (message != null)
            _link_message = Ephy.embed_utils_link_message_parse (Ephy.uri_decode (message));
        else
            _link_message = null;

        notify_property ("status-message");
        notify_property ("link-message");
    }

    public void set_security_level (Ephy.SecurityLevel level) {
        if (_security_level != level) {
            _security_level = level;
            notify_property ("security-level");
        }
    }

    private static void has_modified_forms_evaluate (Ephy.WebView view, GLib.Task task, GLib.Cancellable? cancellable) {
        /* Set timeout to guard against web process hangs. Otherwise, a single
         * unresponsive web process would prevent the window from closing. Note that
         * although webkit_web_view_evaluate_javascript() takes a cancellable,
         * it's not *really* cancellable and attempting to cancel it just causes it to
         * return G_IO_ERROR_CANCELLED after however long it takes to finish, which
         * will be never if the web process is unresponsive, so we always fake
         * completion after a two second delay.
         */
        var wait = new ModifiedFormsWait ();
        wait.timeout_id = GLib.Timeout.add_seconds (2, () => {
            wait.timeout_id = 0;
            task.return_boolean (false);
            return GLib.Source.REMOVE;
        });

        view.evaluate_javascript.begin ("Ephy.hasModifiedForms();", -1,
                                        Ephy.EmbedShell.get_default ().get_guid (), null, cancellable,
                                        (source, result) => {
            JSC.Value? value = null;
            GLib.Error? error = null;

            try {
                value = ((WebKit.WebView) source).evaluate_javascript.end (result);
            } catch (GLib.Error e) {
                error = e;
            }

            /* We hit the timeout. Our task has already returned. */
            if (wait.timeout_id == 0)
                return;
            GLib.Source.remove (wait.timeout_id);

            if (value == null)
                task.return_error (error.copy ());
            else
                task.return_boolean (value.to_boolean ());
        });
    }

    /* Whether the user has modified <input> or <textarea> values in the loaded document. A small heuristic
     * is used: a single modified input without much text (a search field) does not count. */
    public void has_modified_forms (GLib.Cancellable? cancellable, [CCode (scope = "async")] owned GLib.AsyncReadyCallback? callback) {
        has_modified_forms_evaluate (this, C.task_new (this, cancellable, (owned) callback), cancellable);
    }

    public bool has_modified_forms_finish (GLib.AsyncResult result) throws GLib.Error {
        return ((GLib.Task) result).propagate_boolean ();
    }

    /* Runs @script in the browser's own script world */
    private void evaluate_for_task (string script, GLib.Cancellable? cancellable,
                                    owned GLib.AsyncReadyCallback callback) {
        evaluate_javascript.begin (script, -1, Ephy.EmbedShell.get_default ().get_guid (), null, cancellable,
                                   (source, result) => { callback (source, result); });
    }

    private static bool is_null_or_undefined (JSC.Value value) {
        return value.is_null () || value.is_undefined ();
    }

    public void get_best_web_app_icon (GLib.Cancellable? cancellable, [CCode (scope = "async")] owned GLib.AsyncReadyCallback? callback) {
        var task = C.task_new (this, cancellable, (owned) callback);
        var encoded_url = Ephy.encode_for_js_quoted_data_value (get_uri ());
        var script = "Ephy.getWebAppIcon(\"%s\");".printf (encoded_url);

        evaluate_for_task (script, cancellable, (source, result) => {
            try {
                var value = ((WebKit.WebView) source).evaluate_javascript.end (result);

                assert (value.is_object ());

                var js_uri = value.object_get_property ("url");
                var js_color = value.object_get_property ("icon");

                var data = new WebAppIcon ();
                data.uri = js_uri.to_string ();
                data.color = is_null_or_undefined (js_color) ? null : js_color.to_string ();

                EmbedC.task_return_pointer (task, data.ref (), GLib.Object.unref);
            } catch (GLib.Error error) {
                task.return_error (error.copy ());
            }
        });
    }

    /* The results are only stored if the page gave them, so the caller's defaults remain otherwise */
    public bool get_best_web_app_icon_finish (GLib.AsyncResult result, char** icon_uri, Gdk.RGBA* icon_color) throws GLib.Error {
        unowned WebAppIcon? data = (WebAppIcon?) EmbedC.task_propagate_pointer ((GLib.Task) result);
        if (data == null)
            return false;

        if (data.uri != null && data.uri != "")
            *icon_uri = (char*) data.uri.dup ();

        if (data.color != null && data.color != "")
            icon_color->parse (data.color);

        data.unref ();

        return true;
    }

    private void evaluate_string (string script, GLib.Cancellable? cancellable, GLib.Task task) {
        evaluate_for_task (script, cancellable, (source, result) => {
            try {
                var value = ((WebKit.WebView) source).evaluate_javascript.end (result);

                C.task_return_string (task, is_null_or_undefined (value) ? null : value.to_string ());
            } catch (GLib.Error error) {
                task.return_error (error.copy ());
            }
        });
    }

    public void get_web_app_title (GLib.Cancellable? cancellable, [CCode (scope = "async")] owned GLib.AsyncReadyCallback? callback) {
        evaluate_string ("Ephy.getWebAppTitle();", cancellable, C.task_new (this, cancellable, (owned) callback));
    }

    public string? get_web_app_title_finish (GLib.AsyncResult result) throws GLib.Error {
        return C.task_propagate_string ((GLib.Task) result);
    }

    public void get_web_app_mobile_capable (GLib.Cancellable? cancellable, [CCode (scope = "async")] owned GLib.AsyncReadyCallback? callback) {
        var task = C.task_new (this, cancellable, (owned) callback);

        evaluate_for_task ("Ephy.getAppleMobileWebAppCapable();", cancellable, (source, result) => {
            try {
                var value = ((WebKit.WebView) source).evaluate_javascript.end (result);

                task.return_boolean (value.to_boolean ());
            } catch (GLib.Error error) {
                task.return_error (error.copy ());
            }
        });
    }

    public bool get_web_app_mobile_capable_finish (GLib.AsyncResult result) throws GLib.Error {
        return ((GLib.Task) result).propagate_boolean ();
    }

    /* The security level, the address it is about, and the TLS certificate with what is wrong with it */
    public void get_security_level (out Ephy.SecurityLevel level,
                                    out unowned string? location,
                                    out unowned GLib.TlsCertificate? tls_certificate,
                                    out GLib.TlsCertificateFlags errors) {
        level = _security_level;
        location = last_committed_address;
        tls_certificate = certificate;
        errors = tls_errors;
    }

    private void print_failed (GLib.Error error) {
        unowned Ephy.Embed embed = get_embed ();

        var banner = new Adw.Banner (error.message);
        banner.set_button_label (_("_Dismiss"));
        banner.set_revealed (true);

        connect_print_failed_banner (banner, embed);

        embed.add_top_widget (banner, Ephy.EmbedTopWidgetPolicy.RETAIN_ON_TRANSITION);
    }

    private static void connect_print_failed_banner (Adw.Banner banner, Ephy.Embed target) {
        unowned Ephy.Embed embed = target;

        banner.button_clicked.connect ((self) => { embed.remove_top_widget (self); });
    }

    private void print_operation_finished_cb (WebKit.PrintOperation operation) {
        Ephy.EmbedShell.get_default ().set_page_setup (operation.get_page_setup ());
    }

    private void print_operation_failed_cb (WebKit.PrintOperation operation, WebKit.PrintError error) {
        operation.finished.disconnect (print_operation_finished_cb);
        print_failed (error);
    }

    /* Opens a dialog to print the view */
    public new void print () {
        unowned Ephy.EmbedShell shell = Ephy.EmbedShell.get_default ();

        var operation = new WebKit.PrintOperation (this);
        operation.finished.connect (print_operation_finished_cb);
        operation.failed.connect (print_operation_failed_cb);
        operation.set_page_setup (shell.get_page_setup ());
        unowned Gtk.PrintSettings settings = shell.get_print_settings ();
        settings.set (Gtk.PRINT_SETTINGS_OUTPUT_BASENAME, get_title ());
        operation.set_print_settings (settings);
        if (operation.run_dialog (null) == WebKit.PrintOperationResponse.PRINT)
            shell.set_print_settings (operation.get_print_settings ());
    }

    private static void save_resource (WebKit.WebResource resource, GLib.Cancellable? cancellable,
                                       GLib.OutputStream output_stream) {
        GLib.OutputStream output = output_stream;

        resource.get_data.begin (cancellable, (source, result) => {
            uint8[] data;

            try {
                data = EmbedC.web_resource_get_data_finish (resource, result);
            } catch (GLib.Error error) {
                if (!(error is GLib.IOError.CANCELLED))
                    C.warning ("Failed to save page: %s", error.message);
                return;
            }

            var input_stream = new GLib.MemoryInputStream.from_bytes (new GLib.Bytes.take ((owned) data));
            output.splice_async.begin (input_stream, GLib.OutputStreamSpliceFlags.CLOSE_TARGET,
                                       GLib.Priority.DEFAULT, null);
        });
    }

    /* Saves the loaded page to @uri */
    public new void save (string uri) {
        var file = GLib.File.new_for_uri (uri);

        if (uri.has_suffix (".mhtml")) {
            save_to_file.begin (file, WebKit.SaveMode.MHTML, null);
        } else {
            file.replace_async.begin (null, false,
                                      GLib.FileCreateFlags.REPLACE_DESTINATION | GLib.FileCreateFlags.PRIVATE,
                                      GLib.Priority.DEFAULT,
                                      cancellable, (source, result) => {
                try {
                    var output_stream = file.replace_async.end (result);
                    save_resource (get_main_resource (), cancellable, output_stream);
                } catch (GLib.Error error) {
                    if (!(error is GLib.IOError.CANCELLED))
                        C.warning ("Failed to save page: %s", error.message);
                }
            });
        }
    }

    /* Loads the homepage set by the user */
    public void load_homepage () {
        Ephy.EmbedShellMode mode = Ephy.EmbedShell.get_default ().mode;

        if (mode == Ephy.EmbedShellMode.INCOGNITO ||
            mode == Ephy.EmbedShellMode.AUTOMATION) {
            load_new_tab_page ();
            return;
        }

        var home = Ephy.settings_get (Prefs.EPHY_PREFS_SCHEMA).get_string (Prefs.EPHY_PREFS_HOMEPAGE_URL);
        if (home == "") {
            load_new_tab_page ();
        } else {
            freeze_history ();
            visit_type = Ephy.HistoryPageVisitType.HOMEPAGE;
            load_url (home);
        }
    }

    public void load_new_tab_page () {
        Ephy.EmbedShellMode mode = Ephy.EmbedShell.get_default ().mode;

        freeze_history ();
        visit_type = Ephy.HistoryPageVisitType.HOMEPAGE;
        if (mode == Ephy.EmbedShellMode.INCOGNITO)
            load_url ("about:incognito");
        else if (mode == Ephy.EmbedShellMode.AUTOMATION)
            load_url ("about:blank");
        else
            load_url ("about:overview");
    }

    public Ephy.HistoryPageVisitType get_visit_type () {
        return visit_type;
    }

    /* How the next URI is weighted in the history */
    public void set_visit_type (Ephy.HistoryPageVisitType type) {
        visit_type = type;
    }

    public void toggle_reader_mode (bool active) {
        bool view_active = _address != null && _address.has_prefix (Defines.EPHY_READER_SCHEME);

        if (view_active == active)
            return;

        unowned string location = get_address ();

        if (view_active) {
            freeze_history ();
            load_uri (location);
            return;
        }

        if (!reader_mode_available)
            return;

        var reader_uri = Defines.EPHY_READER_SCHEME + ":" + location;

        _entering_reader_mode = true;
        notify_property ("entering-reader-mode");

        load_uri (reader_uri);
    }

    public bool is_reader_mode_available () {
        return reader_mode_available;
    }

    public bool get_reader_mode_state () {
        return _address != null && _address.has_prefix (Defines.EPHY_READER_SCHEME);
    }

    public bool is_in_auth_dialog () {
        return in_auth_dialog;
    }

    public uint64 get_uid () {
        return uid;
    }

    public void get_web_app_manifest_url (GLib.Cancellable? cancellable, [CCode (scope = "async")] owned GLib.AsyncReadyCallback? callback) {
        evaluate_string ("Ephy.getWebAppManifestURL();", cancellable, C.task_new (this, cancellable, (owned) callback));
    }

    public string? get_web_app_manifest_url_finish (GLib.AsyncResult result) throws GLib.Error {
        return C.task_propagate_string ((GLib.Task) result);
    }

    public void set_location_entry_position (int position) {
        location_entry_position = position;
    }

    public int get_location_entry_position () {
        return location_entry_position;
    }

    public void set_location_entry_has_focus (bool focus) {
        location_entry_has_focus = focus;
    }

    public bool get_location_entry_has_focus () {
        return location_entry_has_focus;
    }
}

}
