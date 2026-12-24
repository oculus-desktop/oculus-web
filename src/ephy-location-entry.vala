/*
 *  Copyright © 2002  Ricardo Fernández Pascual
 *  Copyright © 2003, 2004  Marco Pesenti Gritti
 *  Copyright © 2003, 2004, 2005  Christian Persch
 *  Copyright © 2008  Xan López
 *  Copyright © 2016  Igalia S.L.
 *  Copyright © 2025-2026  Jan-Michael Brummer
 *
 *  This file is part of Epiphany. GPL-3.0-or-later.
 */

namespace Ephy {
    /* The location bar of the main window */
    public sealed class LocationEntry : Gtk.Box, ToolbarC.Editable, ToolbarC.Accessible, Ephy.TitleWidget {
        private const int PAGE_STEP = 20;
        /* The IDs of GtkEditable's properties, past the ones of this class */
        private const uint FIRST_EDITABLE_PROP = 100;
        /* GTK_EDITABLE_PROP_EDITABLE */
        private const uint EDITABLE_PROP_EDITABLE = 6;

        private static ToolbarC.SetPropertyFunc vala_set_property;
        private static ToolbarC.GetPropertyFunc vala_get_property;

        private unowned Gtk.Stack stack;

        /* Display */
        private unowned Gtk.Button url_button;
        private unowned Gtk.Label url_button_label;
        private unowned Ephy.SiteMenuButton site_menu_button;
        private unowned Gtk.Button combined_stop_reload_button;
        private unowned Gtk.ProgressBar progress_bar;

        /* Edit */
        private unowned Gtk.Entry? text;

        /* Popover */
        private unowned Gtk.Popover? suggestions_popover;
        private unowned Gtk.ScrolledWindow scrolled_window;
        private unowned Gtk.ListView suggestions_view;
        private unowned Gtk.SingleSelection suggestions_model;

        /* States */
        private string? saved_text;
        private string? jump_tab;

        private uint progress_timeout;
        private double progress_fraction;

        private bool insert_completion;

        private uint idle_id;
        private uint dns_prefetch_handle_id;
        private bool can_redo;

        private Ephy.SecurityLevel _security_level;
        private Ephy.AdaptiveMode adaptive_mode = Ephy.AdaptiveMode.NORMAL;

        [CCode (notify = false)]
        public string? address {
            get {
                return text.get_text ();
            }
            set {
                do_set_address (value, false);
            }
        }

        [CCode (notify = false)]
        public Ephy.SecurityLevel security_level {
            get {
                return _security_level;
            }
            set {
                _security_level = value;

                unowned string description = value == Ephy.SecurityLevel.STRONG_SECURITY ?
                                             _("Secure Site") : _("Insecure Site");

                site_menu_button.clear_description ();
                site_menu_button.append_description (description);

                update_url_button_style ();
            }
        }

        [CCode (notify = false)]
        public GLib.ListModel? model {
            get {
                return suggestions_model.get_model ();
            }
            set {
                suggestions_model.set_model (value);
                notify_property ("model");
            }
        }

        class construct {
            set_template_from_resource ("/com/oculusdesktop/web/gtk/location-entry.ui");

            bind_template_child_full ("stack", false, 0);
            bind_template_child_full ("text", false, 0);
            bind_template_child_full ("site_menu_button", false, 0);
            bind_template_child_full ("suggestions_popover", false, 0);
            bind_template_child_full ("scrolled_window", false, 0);
            bind_template_child_full ("suggestions_model", false, 0);
            bind_template_child_full ("suggestions_view", false, 0);
            bind_template_child_full ("url_button_label", false, 0);
            bind_template_child_full ("combined_stop_reload_button", false, 0);
            bind_template_child_full ("url_button", false, 0);
            bind_template_child_full ("progress_bar", false, 0);

            bind_template_callback_full ("on_editable_changed", (GLib.Callback) on_editable_changed);
            bind_template_callback_full ("on_activate", (GLib.Callback) on_activate);
            bind_template_callback_full ("on_suggestions_popover_notify_visible",
                                         (GLib.Callback) on_suggestions_popover_notify_visible);
            bind_template_callback_full ("on_suggestion_activated", (GLib.Callback) on_suggestion_activated);
            bind_template_callback_full ("on_focus_enter", (GLib.Callback) on_focus_enter);
            bind_template_callback_full ("on_focus_leave", (GLib.Callback) on_focus_leave);
            bind_template_callback_full ("on_key_pressed", (GLib.Callback) on_key_pressed);
            bind_template_callback_full ("on_item_pressed", (GLib.Callback) on_item_pressed);
            bind_template_callback_full ("on_item_released", (GLib.Callback) on_item_released);
            bind_template_callback_full ("on_url_button_clicked", (GLib.Callback) on_url_button_clicked);
            bind_template_callback_full ("on_icon_press", (GLib.Callback) on_icon_press);
            bind_template_callback_full ("get_suggestion_icon", (GLib.Callback) get_suggestion_icon);
            bind_template_callback_full ("update_suggestions_popover", (GLib.Callback) update_suggestions_popover);
            bind_template_callback_full ("middle_click_pressed_cb", (GLib.Callback) middle_click_pressed_cb);
            bind_template_callback_full ("middle_click_released_cb", (GLib.Callback) middle_click_released_cb);
            bind_template_callback_full ("suggestion_has_subtitle", (GLib.Callback) suggestion_has_subtitle);

            install_action ("clipboard.paste-and-go", null, (widget, action_name, parameter) => {
                ((Ephy.LocationEntry) widget).paste_and_go ();
            });
        }

        static construct {
            unowned ToolbarC.ObjectClass* object_class = (ToolbarC.ObjectClass*) ToolbarC.class_being_initialised;

            vala_set_property = object_class->set_property;
            vala_get_property = object_class->get_property;
            object_class->set_property = set_any_property;
            object_class->get_property = get_any_property;
            ToolbarC.editable_install_properties (ToolbarC.class_being_initialised, FIRST_EDITABLE_PROP);

            /* Emitted when the entry is activated, with the modifiers of the event */
            ToolbarC.signal_new ("activate", typeof (LocationEntry),
                                 GLib.SignalFlags.RUN_FIRST | GLib.SignalFlags.RUN_LAST,
                                 0, null, null, null, GLib.Type.NONE, 1, typeof (Gdk.ModifierType));
            /* Emitted when the user changes the contents of the internal GtkEntry */
            ToolbarC.signal_new ("user-changed", typeof (LocationEntry),
                                 GLib.SignalFlags.RUN_FIRST | GLib.SignalFlags.RUN_LAST,
                                 0, null, null, null, GLib.Type.NONE, 1, typeof (string));
            /* The address and the title of the loaded page, for drag and drop purposes */
            ToolbarC.signal_new ("get-location", typeof (LocationEntry),
                                 GLib.SignalFlags.RUN_FIRST | GLib.SignalFlags.RUN_LAST,
                                 0, (void*) Ephy.signal_accumulator_string, null, null, typeof (string), 0);
            ToolbarC.signal_new ("get-title", typeof (LocationEntry),
                                 GLib.SignalFlags.RUN_FIRST | GLib.SignalFlags.RUN_LAST,
                                 0, (void*) Ephy.signal_accumulator_string, null, null, typeof (string), 0);

            register_activate_shortcuts (ToolbarC.class_being_initialised, Gdk.ModifierType.CONTROL_MASK);
            register_activate_shortcuts (ToolbarC.class_being_initialised, Gdk.ModifierType.ALT_MASK);
            register_activate_shortcuts (ToolbarC.class_being_initialised, Gdk.ModifierType.SHIFT_MASK | Gdk.ModifierType.CONTROL_MASK);
            register_activate_shortcuts (ToolbarC.class_being_initialised, Gdk.ModifierType.SHIFT_MASK | Gdk.ModifierType.ALT_MASK);

            ToolbarC.widget_class_add_binding (ToolbarC.class_being_initialised, Gdk.Key.Escape,
                                               Gdk.ModifierType.NO_MODIFIER_MASK, escape_shortcut_cb, null);
        }

        private static void register_activate_shortcuts (void* widget_class, Gdk.ModifierType modifiers) {
            foreach (uint key in new uint[] { Gdk.Key.Return, Gdk.Key.ISO_Enter, Gdk.Key.KP_Enter }) {
                ToolbarC.widget_class_add_binding (widget_class, key, modifiers,
                                                   activate_shortcut_cb, "i", (int) modifiers);
            }
        }

        private static void set_any_property (GLib.Object object, uint prop_id, GLib.Value* value,
                                              GLib.ParamSpec pspec) {
            if (prop_id < FIRST_EDITABLE_PROP) {
                vala_set_property (object, prop_id, value, pspec);
                return;
            }

            if (ToolbarC.editable_delegate_set_property (object, prop_id, value, pspec) &&
                prop_id == FIRST_EDITABLE_PROP + EDITABLE_PROP_EDITABLE) {
                ((Gtk.Accessible) object).update_property (Gtk.AccessibleProperty.READ_ONLY,
                                                           !value->get_boolean ());
            }
        }

        private static void get_any_property (GLib.Object object, uint prop_id, GLib.Value* value,
                                              GLib.ParamSpec pspec) {
            if (prop_id < FIRST_EDITABLE_PROP)
                vala_get_property (object, prop_id, value, pspec);
            else
                ToolbarC.editable_delegate_get_property (object, prop_id, value, pspec);
        }

        construct {
            GLib.debug ("EphyLocationEntry initializing %p", this);

            init_template ();

            stack = (Gtk.Stack) get_template_child (typeof (LocationEntry), "stack");
            text = (Gtk.Entry) get_template_child (typeof (LocationEntry), "text");
            site_menu_button = (Ephy.SiteMenuButton) get_template_child (typeof (LocationEntry), "site_menu_button");
            suggestions_popover = (Gtk.Popover) get_template_child (typeof (LocationEntry), "suggestions_popover");
            scrolled_window = (Gtk.ScrolledWindow) get_template_child (typeof (LocationEntry), "scrolled_window");
            suggestions_model = (Gtk.SingleSelection) get_template_child (typeof (LocationEntry), "suggestions_model");
            suggestions_view = (Gtk.ListView) get_template_child (typeof (LocationEntry), "suggestions_view");
            url_button_label = (Gtk.Label) get_template_child (typeof (LocationEntry), "url_button_label");
            combined_stop_reload_button =
                (Gtk.Button) get_template_child (typeof (LocationEntry), "combined_stop_reload_button");
            url_button = (Gtk.Button) get_template_child (typeof (LocationEntry), "url_button");
            progress_bar = (Gtk.ProgressBar) get_template_child (typeof (LocationEntry), "progress_bar");

            unowned Gtk.Editable delegate_ = text.get_delegate ();
            ToolbarC.signal_connect_object (delegate_, "delete-text", (GLib.Callback) on_delete_text, this, 0);
            ToolbarC.signal_connect_object (delegate_, "insert-text", (GLib.Callback) on_insert_text, this, 0);
        }

        /* C gets the floating reference from create(); this keeps Vala's implicit constructor off its name */
        [CCode (cname = "ephy_location_entry_new_unused")]
        private LocationEntry () {
        }

        [CCode (cname = "ephy_location_entry_new")]
        public static unowned Gtk.Widget create () {
            return (Gtk.Widget) ToolbarC.object_new (typeof (LocationEntry), null);
        }

        public unowned Gtk.Editable? get_delegate () {
            return text;
        }

        public bool get_platform_state (Gtk.AccessiblePlatformState state) {
            return editable_self ().delegate_get_accessible_platform_state (state);
        }

        /* This widget as the GtkEditable it is, which forwards to the GtkText of the entry */
        private unowned Gtk.Editable editable_self () {
            return (Gtk.Editable) (void*) this;
        }

        private void set_entry_text (string? new_text) {
            ToolbarC.signal_handlers_block_by_func (text, (GLib.Callback) on_editable_changed, this);
            text.set_text (new_text);
            ToolbarC.signal_handlers_unblock_by_func (text, (GLib.Callback) on_editable_changed, this);
        }

        private void schedule_dns_prefetch (string url) {
            unowned GLib.ProxyResolver? resolver = GLib.ProxyResolver.get_default ();
            GLib.Uri uri;

            if (resolver == null)
                return;

            try {
                uri = GLib.Uri.parse (url, GLib.UriFlags.PARSE_RELAXED);
            } catch (GLib.UriError e) {
                return;
            }
            if (uri.get_host () == null)
                return;

            resolve_proxy.begin (resolver, url, uri);
        }

        /*
         * Note: As we do not have access to WebKitNetworkProxyMode, and because
         * Epiphany does not ever change it, we are just checking system default proxy.
         */
        private async void resolve_proxy (GLib.ProxyResolver resolver, string url, GLib.Uri uri) {
            string[] proxies;

            try {
                proxies = yield resolver.lookup_async (url, null);
            } catch (GLib.Error e) {
                return;
            }

            if (proxies != null && (proxies.length != 1 || proxies[0] != "direct://"))
                return;

            if (dns_prefetch_handle_id != 0)
                GLib.Source.remove (dns_prefetch_handle_id);
            dns_prefetch_handle_id = GLib.Timeout.add (250, () => {
                Ephy.EmbedShell.get_default ().get_network_session ().prefetch_dns (uri.get_host ());
                dns_prefetch_handle_id = 0;
                return GLib.Source.REMOVE;
            });
            GLib.Source.set_name_by_id (dns_prefetch_handle_id, "[oculus-web] do_dns_prefetch");
        }

        /* A closure of the list item template, which is what it is called with */
        private static bool suggestion_has_subtitle (GLib.Object item, string? subtitle) {
            return subtitle != null && subtitle != "";
        }

        private void set_selected_suggestion_as_url () {
            var suggestion = (Ephy.Suggestion?) suggestions_model.get_selected_item ();
            if (suggestion == null)
                return;

            unowned string uri = suggestion.get_uri ();

            jump_tab = null;

            if (uri.has_prefix ("ephy-tab://")) {
                jump_tab = uri;
                set_entry_text (suggestion.get_subtitle ());
            } else {
                unowned string? subtitle = suggestion.get_subtitle ();

                if (suggestion.is_completion)
                    set_entry_text (suggestion.unescaped_title);
                else if (subtitle != null && subtitle != "")
                    set_entry_text (subtitle);
                else
                    set_entry_text (Ephy.uri_decode (uri));
            }
            editable_self ().set_position (-1);

            schedule_dns_prefetch (uri);
        }

        private static void update_suggestions_popover (LocationEntry self) {
            /* Skip item-changed updates when we are no longer in edit mode */
            if (self.stack.get_visible_child_name () != "edit" || !((Gtk.Widget) self.text.get_delegate ()).has_focus)
                return;

            uint n_items = self.suggestions_model.get_n_items ();

            if (n_items > 0) {
                if (self.adaptive_mode == Ephy.AdaptiveMode.NARROW) {
                    /* We are using the text entry width in narrow mode as otherwise the popover would be too wide
                     * and therefore not drawn on mobile devices.
                     */
                    int width = self.text.get_width ();
                    if (width <= 0)
                        width = self.get_width ();
                    self.suggestions_popover.set_size_request (width, -1);
                } else {
                    self.suggestions_popover.set_size_request (self.get_width (), -1);
                }

                self.suggestions_popover.present ();
                self.suggestions_popover.popup ();
            } else {
                self.suggestions_popover.popdown ();
            }
        }

        private string? get_actual_display_address () {
            string? location = null;

            GLib.Signal.emit_by_name (this, "get-location", out location);

            if (location == null)
                return null;

            return Ephy.uri_decode (location);
        }

        /* What the address bar shows while it is not being edited. The base domain is what stands out. */
        public void update_url_button_style () {
            var attrs = new Pango.AttrList ();

            /* Button label is bold by default, reset to normal */
            attrs.insert (Pango.attr_weight_new (Pango.Weight.NORMAL));

            /* Complete text is dimmed */
            attrs.insert (Pango.attr_foreground_alpha_new (32768));

            string? url_text = get_actual_display_address ();
            if (url_text == null || url_text.length == 0 || Ephy.embed_utils_is_no_show_address (url_text)) {
                url_button_label.set_text (_("Search for websites, bookmarks, and open tabs"));
                url_button_label.set_attributes (attrs);
                GLib.debug ("Failed to update URL button style: URL is null, empty, or no-show");
                return;
            }

            style_url (attrs, ref url_text);

            if (Ephy.settings_get (Prefs.EPHY_PREFS_WEB_SCHEMA).get_boolean (Prefs.EPHY_PREFS_WEB_ALWAYS_SHOW_FULL_URL))
                url_button_label.set_xalign (0);
            else
                url_button_label.set_xalign (0.5f);

            url_button_label.set_text (url_text);
            url_button_label.set_attributes (attrs);
        }

        private void style_url (Pango.AttrList attrs, ref string url_text) {
            int port;
            int offset = 0;

            string? host = Ephy.uri_get_decoded_host (url_text);
            if (host == null || host == "") {
                /* It's probably a file:// URL. */
                GLib.debug ("Failed to get host component for URL %s", url_text);
                return;
            }

            try {
                port = GLib.Uri.parse (url_text, GLib.UriFlags.PARSE_RELAXED).get_port ();
            } catch (GLib.UriError e) {
                /* The port could be out of range, which is accepted by WebKit but not by GUri. */
                GLib.debug ("Failed to parse URL %s: %s", url_text, e.message);
                return;
            }

            if (_security_level == Ephy.SecurityLevel.NO_SECURITY
                || _security_level == Ephy.SecurityLevel.UNACCEPTABLE_CERTIFICATE) {
                var color_not_secure = Pango.attr_foreground_alpha_new (65535);
                unowned string prefix = _("Not Secure — ");

                url_text = prefix + url_text;
                offset = prefix.length;

                color_not_secure.start_index = 0;
                color_not_secure.end_index = offset;
                attrs.insert ((owned) color_not_secure);
            }

            string? base_domain = Ephy.uri_get_base_domain (host);
            if (base_domain == null) {
                /* It's probably not in the public suffix list. */
                GLib.debug ("Failed to update URL button style: failed to get base domain for URL %s", url_text);
                return;
            }

            int sub_string = url_text.index_of (base_domain);
            if (sub_string < 0) {
                GLib.debug ("Failed to update URL button style: failed to find base domain %s in URL %s (is there no public suffix?)",
                            base_domain, url_text);
                return;
            }

            /* Base domain with normal style */
            var color_normal = Pango.attr_foreground_alpha_new (65535);
            int base_end = sub_string + base_domain.length;
            color_normal.start_index = sub_string;
            color_normal.end_index = base_end;
            attrs.insert ((owned) color_normal);

            if (Ephy.settings_get (Prefs.EPHY_PREFS_WEB_SCHEMA).get_boolean (Prefs.EPHY_PREFS_WEB_ALWAYS_SHOW_FULL_URL))
                return;

            Pango.Rectangle empty_rect = { 0, 0, 0, 0 };

            /* Scheme is hidden */
            var start_hidden = ToolbarC.attr_shape_new (empty_rect, empty_rect);
            start_hidden.start_index = offset;
            start_hidden.end_index = int.max (url_text.index_of (host), offset);
            attrs.insert ((owned) start_hidden);

            /* Everything after the port is hidden */
            var end_hidden = ToolbarC.attr_shape_new (empty_rect, empty_rect);
            end_hidden.start_index = base_end;
            end_hidden.end_index = url_text.length;
            if (port != -1)
                end_hidden.start_index += ":%i".printf (port).length;
            attrs.insert ((owned) end_hidden);
        }

        private static void on_focus_enter (Gtk.EventControllerFocus? controller, LocationEntry self) {
            var window = self.get_root () as Ephy.EmbedContainer;

            if (window != null) {
                unowned Ephy.Embed active_embed = window.active_child;
                unowned string? typed_input = active_embed.get_typed_input ();

                if (typed_input != null) {
                    if (typed_input != self.text.get_text ())
                        self.do_set_address (typed_input, false);
                } else {
                    unowned Ephy.WebView web_view = active_embed.web_view;
                    unowned string address = web_view.get_address ();
                    unowned string display_address = !Ephy.embed_utils_is_no_show_address (address) ?
                                                     web_view.get_display_address () : "";

                    if (display_address != self.text.get_text ())
                        self.set_entry_text (display_address);
                }
            }

            GLib.Signal.emit_by_name (self, "user-changed", self.text.get_text ());
        }

        private static void on_focus_leave (Gtk.EventControllerFocus? controller, LocationEntry self) {
            unowned Gtk.Widget? focus_widget = self.get_root ().get_focus ();

            if (focus_widget != null && self.text.has_focus && focus_widget.is_ancestor (self.text))
                return;

            self.clear_idle ();

            self.suggestions_popover.popdown ();

            /* Only switch to display if the window is still focused. The visible
             * child stays at edit if the user navigated outside the window. */
            if (self.text.has_focus || focus_widget == null) {
                self.update_url_button_style ();
                self.stack.set_visible_child_name ("display");
            }
        }

        /* Moves the selection in the popover to row selected, or back to what was typed if it is negative */
        private void select_suggestion (int selected, int matches) {
            if (selected < 0) {
                /* Unselect and restore text */
                reset ();
                suggestions_model.set_selected (Gtk.INVALID_LIST_POSITION);
            } else if (selected < matches) {
                suggestions_model.set_selected (selected);
                suggestions_view.scroll_to (selected, Gtk.ListScrollFlags.NONE, null);
                set_selected_suggestion_as_url ();
            }
        }

        /*
         * Handles keyboard navigation in suggestions popover
         */
        private static bool on_key_pressed (LocationEntry self, uint keyval, uint keycode, Gdk.ModifierType state,
                                            Gtk.EventControllerKey controller) {
            if ((state & (Gdk.ModifierType.SHIFT_MASK | Gdk.ModifierType.ALT_MASK |
                          Gdk.ModifierType.CONTROL_MASK)) != 0)
                return false;

            if (keyval == Gdk.Key.Escape) {
                self.reset ();
                on_focus_leave (null, self);
                return true;
            }

            bool up = keyval == Gdk.Key.Up || keyval == Gdk.Key.KP_Up;
            bool down = keyval == Gdk.Key.Down || keyval == Gdk.Key.KP_Down;
            bool page_up = keyval == Gdk.Key.Page_Up || keyval == Gdk.Key.KP_Page_Up;
            bool page_down = keyval == Gdk.Key.Page_Down || keyval == Gdk.Key.KP_Page_Down;

            if (!up && !down && !page_up && !page_down)
                return false;

            if (!self.suggestions_popover.get_visible ())
                return false;

            int matches = (int) self.suggestions_model.get_n_items ();
            int selected = (int) self.suggestions_model.get_selected ();

            if (up) {
                if (selected <= 0)
                    selected = matches - 1;
                else
                    selected--;
            } else if (down) {
                if (selected < matches - 1)
                    selected++;
                else if (selected == matches - 1)
                    selected = 0;
                else
                    selected = -1;
            } else if (page_up) {
                if (selected == -1)
                    selected = matches - 1;
                else if (selected == 0)
                    selected = -1;
                else if (selected < PAGE_STEP)
                    selected = 0;
                else
                    selected -= PAGE_STEP;
            } else {
                if (selected == -1)
                    selected = 0;
                else if (selected == matches - 1)
                    selected = -1;
                else if (selected + PAGE_STEP > matches - 1)
                    selected = matches - 1;
                else
                    selected += PAGE_STEP;
            }

            self.select_suggestion (selected, matches);
            return true;
        }

        /* A closure of the list item template: GtkBuilder releases what it returns, so it returns a reference */
        private static GLib.Icon? get_suggestion_icon (Gtk.ListItem item, GLib.Icon? icon) {
            var suggestion = (Ephy.Suggestion) item.get_item ();
            unowned Cairo.Surface? surface = suggestion.get_icon_surface (item.get_child ());

            if (surface != null) {
                if (surface.get_type () != Cairo.SurfaceType.IMAGE)
                    return null;

                unowned Cairo.ImageSurface image = (Cairo.ImageSurface) surface;

                return Ephy.get_pixbuf_from_surface (surface, 0, 0, image.get_width (), image.get_height ());
            }

            return icon;
        }

        private void emit_activate (Gdk.ModifierType modifiers) {
            if (jump_tab != null) {
                set_entry_text (jump_tab);
                jump_tab = null;
                return;
            }

            string url = editable_self ().get_text ().strip ();

            set_entry_text (url);

            if (url.length > 5 && url.has_prefix ("http:") && url[5] != '/')
                set_entry_text ("http://" + url.substring (5));
            else if (url.length > 6 && url.has_prefix ("https:") && url[6] != '/')
                set_entry_text ("https://" + url.substring (6));

            if (modifiers == Gdk.ModifierType.CONTROL_MASK) {
                /* Remove control mask to prevent opening address in a new window */
                modifiers &= ~Gdk.ModifierType.CONTROL_MASK;

                if (url.index_of_char (' ') < 0 && url.index_of_char ('.') < 0)
                    set_entry_text ("www.%s.com".printf (url));
            }

            GLib.Signal.emit_by_name (this, "activate", modifiers);
        }

        private static bool activate_shortcut_cb (Gtk.Widget widget, GLib.Variant? args, void* data) {
            ((LocationEntry) widget).emit_activate ((Gdk.ModifierType) args.get_int32 ());

            return true;
        }

        private static bool escape_shortcut_cb (Gtk.Widget widget, GLib.Variant? args, void* data) {
            return ((LocationEntry) widget).reset ();
        }

        /* The longest common prefix of the addresses (or base domains) of the suggestions that start with key */
        private string? compute_prefix (string key) {
            uint n_items = suggestions_model.get_n_items ();
            string? prefix = null;

            for (uint idx = 0; idx < n_items; idx++) {
                var suggestion = (Ephy.Suggestion) suggestions_model.get_item (idx);
                unowned string? subtitle = suggestion.get_subtitle ();
                string? candidate = null;

                if (subtitle == null)
                    continue;

                if (subtitle.has_prefix (key)) {
                    candidate = subtitle;
                } else {
                    GLib.Uri uri;

                    try {
                        uri = GLib.Uri.parse (subtitle, GLib.UriFlags.PARSE_RELAXED);
                    } catch (GLib.UriError e) {
                        GLib.debug ("Could not parse url: %s", e.message);
                        continue;
                    }

                    if (uri.get_host () == null)
                        continue;

                    string? base_domain = Ephy.uri_get_base_domain (uri.get_host ());
                    if (base_domain == null) {
                        GLib.debug ("Could not get base domain for host %s", uri.get_host ());
                        continue;
                    }

                    if (base_domain.has_prefix (key))
                        candidate = base_domain;
                }

                if (candidate == null)
                    continue;

                if (prefix == null) {
                    prefix = candidate;
                } else {
                    char* start = (char*) prefix;
                    char* p = start;
                    char* q = (char*) candidate;

                    while (*p != '\0' && *p == *q) {
                        p++;
                        q++;
                    }

                    *p = '\0';

                    if (p > start) {
                        q = ToolbarC.utf8_find_prev_char (start, p);

                        unichar c = ToolbarC.utf8_get_char_validated (q, (ssize_t) (p - q));
                        if (c == (unichar) (-2) || c == (unichar) (-1))
                            *q = '\0';
                    }
                }
            }

            return prefix;
        }

        /* Completes what is typed, with the completion selected */
        private bool calc_and_set_prefix () {
            string? prefix = compute_prefix (text.get_text ());

            if (prefix != null) {
                int prefix_len = (int) ToolbarC.utf8_strlen ((char*) prefix, -1);
                unowned string key = editable_self ().get_text ();
                int key_len = (int) ToolbarC.utf8_strlen ((char*) key, -1);

                if (prefix_len > key_len && prefix.length > key.length) {
                    int pos = prefix_len;

                    editable_self ().do_insert_text (prefix.substring (key.length), -1, ref pos);
                    editable_self ().select_region (key_len, prefix_len);
                }
            }

            idle_id = 0;

            return GLib.Source.REMOVE;
        }

        private void clear_idle () {
            if (idle_id != 0) {
                GLib.Source.remove (idle_id);
                idle_id = 0;
            }
        }

        /* Connected swapped by the template to the "changed" signal of the entry */
        private static void on_editable_changed (LocationEntry self, Gtk.Entry entry) {
            string current = self.editable_self ().get_text ();

            if (current.length > 0)
                entry.set_icon_from_icon_name (Gtk.EntryIconPosition.SECONDARY, "edit-clear-symbolic");
            else
                entry.set_icon_from_icon_name (Gtk.EntryIconPosition.SECONDARY, null);

            self.clear_idle ();
            GLib.Signal.emit_by_name (self, "user-changed", current);

            var window = self.get_root () as Ephy.EmbedContainer;
            if (window != null)
                window.active_child.set_typed_input (self.editable_self ().get_text ());

            if (self.editable_self ().get_text () != self.jump_tab)
                self.jump_tab = null;

            if (self.insert_completion)
                self.idle_id = GLib.Idle.add (self.calc_and_set_prefix, GLib.Priority.HIGH);
        }

        private static void on_suggestions_popover_notify_visible (LocationEntry self) {
            if (!self.suggestions_popover.get_visible ()) {
                self.suggestions_model.set_selected (Gtk.INVALID_LIST_POSITION);
                return;
            }

            self.scrolled_window.get_vadjustment ().set_value (0);
        }

        private static void on_suggestion_activated (LocationEntry self, uint position) {
            var suggestion = (Ephy.Suggestion) self.suggestions_model.get_item (position);
            unowned string uri = suggestion.get_uri ();

            self.set_entry_text (self.jump_tab != null ? self.jump_tab : uri);

            self.jump_tab = null;

            /* Now trigger the load.... */
            self.emit_activate (0);
        }

        private static void on_activate (LocationEntry self) {
            if (self.suggestions_popover.get_visible ()) {
                uint position = self.suggestions_model.get_selected ();

                if (position != Gtk.INVALID_LIST_POSITION) {
                    on_suggestion_activated (self, position);
                    return;
                }
            }

            self.emit_activate (0);
        }

        private static unowned LocationEntry entry_of (Gtk.Widget widget) {
            return (LocationEntry) widget.get_ancestor (typeof (LocationEntry));
        }

        private static void on_item_pressed (Gtk.GestureClick gesture, int n_click, double x, double y,
                                             Gtk.ListItem item) {
            unowned LocationEntry self = entry_of (gesture.get_widget ());

            self.suggestions_model.set_selected (item.get_position ());
        }

        private static void on_item_released (Gtk.GestureClick gesture, int n_click, double x, double y,
                                              Gtk.ListItem item) {
            unowned Gtk.Widget widget = gesture.get_widget ();
            unowned LocationEntry self = entry_of (widget);
            uint position = item.get_position ();

            /* We only want to handle clicks with press and release on the same row */
            if (!widget.contains (x, y)) {
                gesture.set_state (Gtk.EventSequenceState.DENIED);
                return;
            }

            gesture.set_state (Gtk.EventSequenceState.CLAIMED);
            on_suggestion_activated (self, position);
        }

        private void paste_and_go () {
            unowned Gdk.Clipboard clipboard = get_clipboard ();

            clipboard.read_text_async.begin (null, (object, result) => {
                string? pasted = null;

                try {
                    pasted = clipboard.read_text_async.end (result);
                } catch (GLib.Error e) {
                }

                if (pasted == null) {
                    error_bell ();
                    return;
                }

                set_entry_text (pasted);
                emit_activate (0);
            });
        }

        public override bool focus (Gtk.DirectionType direction) {
            if (suggestions_popover.get_visible () && (direction == Gtk.DirectionType.TAB_FORWARD ||
                                                       direction == Gtk.DirectionType.TAB_BACKWARD)) {
                int matches = (int) suggestions_model.get_n_items ();
                int selected = (int) suggestions_model.get_selected ();

                if (direction == Gtk.DirectionType.TAB_FORWARD) {
                    if (selected < matches - 1)
                        selected++;
                    else
                        selected = -1;
                } else {
                    if (selected < 0)
                        selected = matches - 1;
                    else
                        selected--;
                }

                select_suggestion (selected, matches);
                return true;
            }

            return base.focus (direction);
        }

        public override void dispose () {
            if (suggestions_popover != null) {
                suggestions_popover.unparent ();
                suggestions_popover = null;
            }

            clear_idle ();

            if (text != null) {
                editable_self ().finish_delegate ();
                text = null;
            }

            if (progress_timeout != 0) {
                GLib.Source.remove (progress_timeout);
                progress_timeout = 0;
            }

            base.dispose ();
        }

        private static void on_url_button_clicked (Gtk.Button button, LocationEntry self) {
            self.focus_entry ();
        }

        private static void on_icon_press (Gtk.Entry entry, Gtk.EntryIconPosition icon_pos, LocationEntry self) {
            if (icon_pos != Gtk.EntryIconPosition.SECONDARY)
                return;

            self.set_entry_text ("");
        }

        private static void on_insert_text (Gtk.Editable delegate_, char* new_text, int length, int* position,
                                            LocationEntry self) {
            self.insert_completion = true;
        }

        private static void on_delete_text (Gtk.Editable delegate_, int start_pos, int end_pos, LocationEntry self) {
            self.insert_completion = false;
        }

        private static void middle_click_pressed_cb (Gtk.GestureClick gesture) {
            gesture.set_state (Gtk.EventSequenceState.CLAIMED);
        }

        private static void middle_click_released_cb (Gtk.GestureClick gesture, int n_click, double x, double y,
                                                      LocationEntry self) {
            unowned Gtk.Widget widget = gesture.get_widget ();

            if (!widget.contains (x, y)) {
                gesture.set_state (Gtk.EventSequenceState.DENIED);
                return;
            }

            var window = (Ephy.Window) widget.get_root ();
            ((GLib.ActionMap) window.get_action_group ("toolbar")).lookup_action ("duplicate-tab").activate (null);
        }

        private void do_set_address (string? new_address, bool force) {
            string? effective_text = null;
            unowned string new_text = "";

            if (!force && entry_has_focus ())
                return;

            if (new_address != null) {
                if (new_address.has_prefix (Defines.EPHY_ABOUT_SCHEME))
                    effective_text = "about:" + new_address.substring (Defines.EPHY_ABOUT_SCHEME.length + 1);
                else if (new_address.has_prefix (Defines.EPHY_READER_SCHEME))
                    effective_text = new_address.substring (Defines.EPHY_READER_SCHEME.length + 1);

                new_text = new_address;
            }

            unowned string final_text = effective_text != null ? effective_text : new_text;

            set_entry_text (final_text);
            update_url_button_style ();

            if ((void*) final_text != (void*) text.get_text ())
                site_menu_button.set_do_animation (true);

            suggestions_popover.popdown ();
        }

        public bool get_can_redo () {
            return can_redo;
        }

        /* Undoes reset() */
        public void undo_reset () {
            set_entry_text (saved_text);
            can_redo = false;
        }

        /* Restores the text of the current location, without emitting user-changed. Called when Escape is pressed; if
         * there is nothing to restore, the web view is focused.
         */
        public bool reset () {
            string url = get_actual_display_address () ?? "";
            string old_text = editable_self ().get_text () ?? "";

            if (url == old_text) {
                var window = get_root () as Ephy.EmbedContainer;

                if (window != null)
                    window.active_child.web_view.grab_focus ();
            }

            saved_text = old_text;
            can_redo = true;

            int offset = url.length - old_text.length;
            int position = editable_self ().get_position ();
            do_set_address (url, true);
            editable_self ().set_position (position + offset);

            /* Compared with what the entry says now, so this is false unless the address is shown in another form
             * (about:, reader mode), and Escape is then passed on */
            return url != editable_self ().get_text ();
        }

        /* Focuses the entry and selects its text, as for Ctrl+L */
        [CCode (cname = "ephy_location_entry_grab_focus")]
        public void focus_entry () {
            stack.set_visible_child_name ("edit");
            text.grab_focus ();
        }

        private static void progress_hide (void* data) {
            unowned LocationEntry self = (LocationEntry) data;

            self.progress_bar.set_fraction (0);
            self.progress_bar.set_visible (false);

            if (self.progress_timeout != 0) {
                GLib.Source.remove (self.progress_timeout);
                self.progress_timeout = 0;
            }
        }

        private static void set_fraction_internal (void* data) {
            unowned LocationEntry self = (LocationEntry) data;
            uint ms;

            self.progress_timeout = 0;
            double current = self.progress_bar.get_fraction ();

            /* Try to animated progress update, so increase by 0.25 and only if the change is big
             * enough update it immediately.
             */
            if ((self.progress_fraction - current) > 0.5 || self.progress_fraction == 1.0)
                ms = 10;
            else
                ms = 25;

            double progress = current + 0.025;
            if (progress < self.progress_fraction) {
                self.progress_bar.set_fraction (progress);
                self.progress_timeout = ToolbarC.timeout_add_once (ms, set_fraction_internal, self);
            } else {
                self.progress_bar.set_fraction (self.progress_fraction);
                if (self.progress_fraction == 1.0)
                    self.progress_timeout = ToolbarC.timeout_add_once (500, progress_hide, self);
            }

            self.progress_bar.set_visible (true);
        }

        public void set_progress (double fraction, bool loading) {
            if (progress_timeout != 0) {
                GLib.Source.remove (progress_timeout);
                progress_timeout = 0;
            }

            if (!loading) {
                /* Setting progress to 0 when it is already 0 can actually cause the
                 * progress bar to be shown. Yikes....
                 */
                if (progress_bar.get_fraction () != 0.0) {
                    progress_bar.set_fraction (0.0);
                    progress_bar.set_visible (false);
                }
                return;
            }

            progress_fraction = fraction;
            set_fraction_internal (this);
        }

        public void set_adaptive_mode (Ephy.AdaptiveMode adaptive_mode) {
            this.adaptive_mode = adaptive_mode;
            suggestions_popover.set_position (adaptive_mode == Ephy.AdaptiveMode.NARROW ?
                                              Gtk.PositionType.TOP : Gtk.PositionType.BOTTOM);
        }

        public void grab_focus_without_selecting () {
            stack.set_visible_child_name ("edit");
            text.grab_focus_without_selecting ();
        }

        public void start_change_combined_stop_reload_state (bool loading) {
            if (loading) {
                combined_stop_reload_button.set_icon_name ("process-stop-symbolic");
                /* Translators: tooltip for the stop button */
                combined_stop_reload_button.set_tooltip_text (_("Stop"));
            } else {
                combined_stop_reload_button.set_icon_name ("view-refresh-symbolic");
                /* Translators: tooltip for the refresh button */
                combined_stop_reload_button.set_tooltip_text (_("Reload"));
            }
        }

        public unowned Gtk.Widget get_site_menu_button () {
            return site_menu_button;
        }

        [CCode (cname = "ephy_location_entry_has_focus")]
        public bool entry_has_focus () {
            return ((Gtk.Widget) text.get_delegate ()).has_focus;
        }

        [CCode (cname = "ephy_location_entry_set_position")]
        public void set_cursor_position (int position) {
            text.set_position (position);
        }

        public void set_zoom_level (string? zoom_level) {
            site_menu_button.set_zoom_level (zoom_level);
        }
    }
}
