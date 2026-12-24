/*
 *  Copyright © 2003, 2004 Marco Pesenti Gritti
 *  Copyright © 2003, 2004 Christian Persch
 *
 *  This file is part of Epiphany. GPL-3.0-or-later.
 */

namespace Ephy {
    /* An EphyLink that handles navigation together with an EphyTitleWidget */
    public sealed class LocationController : GLib.Object, Ephy.Link {
        private unowned Ephy.TitleWidget? title_widget_;
        private string? _address = "";
        private bool sync_address_is_blocked;
        private GLib.Cancellable? suggestion_cancellable = new GLib.Cancellable ();

        /* The window owns the controller, so it is not referenced; the same for its title widget */
        public unowned GLib.Object window { private get; construct; }
        public unowned GLib.Object title_widget { private get; construct; }

        [CCode (notify = false)]
        public string? address {
            get {
                return _address;
            }
            set {
                GLib.debug ("set_address %s", value ?? "(null)");

                _address = value;
                notify_property ("address");
            }
        }

        public bool editable { get; set; default = true; }

        private unowned Ephy.Window ephy_window () {
            return (Ephy.Window) window;
        }

        private bool handle_ephy_tab_uri (string content) {
            unowned Ephy.TabView tab_view = ephy_window ().get_tab_view ();
            string[] split = content.substring ("ephy-tab://".length).split ("@", -1);

            if (split.length != 2)
                return false;

            int window_id = int.parse (split[1]);
            int tab_id = int.parse (split[0]);
            unowned Gtk.Widget tab = tab_view.get_selected_page ();
            unowned Ephy.WebView webview = ((Ephy.Embed) tab).web_view;

            if (window_id != 0) {
                var application = (Gtk.Application) Ephy.EmbedShell.get_default ();
                unowned GLib.List<Gtk.Window> windows = application.get_windows ();

                if ((uint) window_id >= windows.length ())
                    return false;

                var other = (Ephy.Window) windows.nth_data (window_id);
                tab_view = other.get_tab_view ();

                other.present ();
            }

            if (tab_id >= tab_view.n_pages)
                return false;

            tab_view.select_nth_page (tab_id);
            webview.grab_focus ();

            if (webview.is_overview ()) {
                if (window_id != 0)
                    tab_view = ephy_window ().get_tab_view ();
                tab_view.close (tab);
            }

            return true;
        }

        private static void entry_activate_cb (Ephy.LocationEntry entry, Gdk.ModifierType modifiers,
                                               LocationController self) {
            if (self.sync_address_is_blocked) {
                self.sync_address_is_blocked = false;
                ToolbarC.signal_handlers_unblock_by_func (self, (GLib.Callback) sync_address, entry);
            }

            unowned string? content = ((Gtk.Editable) (void*) entry).get_text ();
            if (content == null || content == "")
                return;

            if (content.has_prefix ("ephy-tab://") && self.handle_ephy_tab_uri (content))
                return;

            string effective_address = Ephy.embed_utils_normalize_or_autosearch_address (content.strip ());

            self.open (effective_address, null,
                       Ephy.link_flags_from_modifiers (modifiers, false) | Ephy.LinkFlags.TYPED);
        }

        private void query_suggestions (string? address) {
            Ephy.EmbedShellMode mode = Ephy.EmbedShell.get_default ().mode;

            if (address == null)
                return;

            var model = (Ephy.SuggestionModel) ((Ephy.LocationEntry) title_widget_).model;

            if (suggestion_cancellable != null)
                suggestion_cancellable.cancel ();
            suggestion_cancellable = new GLib.Cancellable ();
            model.query_async (address,
                               true,
                               mode != Ephy.EmbedShellMode.PRIVATE && mode != Ephy.EmbedShellMode.INCOGNITO &&
                               mode != Ephy.EmbedShellMode.TEST,
                               suggestion_cancellable,
                               null);
        }

        private static void user_changed_cb (Gtk.Widget widget, string? address, LocationController self) {
            GLib.debug ("user_changed_cb, address %s", address ?? "(null)");

            self.query_suggestions (address);
        }

        /* Connected to notify::address with the title widget as data */
        private static void sync_address (LocationController self, GLib.ParamSpec? pspec, Gtk.Widget widget) {
            GLib.debug ("sync_address %s", self._address ?? "(null)");

            ToolbarC.signal_handlers_block_by_func (widget, (GLib.Callback) user_changed_cb, self);
            self.title_widget_.address = self._address;
            ToolbarC.signal_handlers_unblock_by_func (widget, (GLib.Callback) user_changed_cb, self);
        }

        private unowned Ephy.Embed? active_embed () {
            return ((Ephy.EmbedContainer) window).active_child;
        }

        private static string? get_location_cb (Ephy.LocationEntry entry, LocationController self) {
            unowned Ephy.Embed? embed = self.active_embed ();
            if (embed == null)
                return null;

            unowned string address = embed.web_view.get_address ();

            return Ephy.embed_utils_is_no_show_address (address) ? null : address.dup ();
        }

        private static string? get_title_cb (Ephy.LocationEntry entry, LocationController self) {
            unowned Ephy.Embed? embed = self.active_embed ();

            return embed != null ? embed.title.dup () : null;
        }

        private void unblock_sync_address () {
            if (sync_address_is_blocked) {
                sync_address_is_blocked = false;
                ToolbarC.signal_handlers_unblock_by_func (this, (GLib.Callback) sync_address, title_widget_);
            }
        }

        private void focus_enter_cb () {
            if (title_widget_ == null)
                return;

            /* Never block sync if the location entry is empty, else homepage URL
             * will be missing in homepage mode. */
            unowned string? address = title_widget_.address;
            if (!sync_address_is_blocked && address != null && address != "") {
                sync_address_is_blocked = true;
                ToolbarC.signal_handlers_block_by_func (this, (GLib.Callback) sync_address, title_widget_);
            }

            query_suggestions (address);
        }

        private void focus_leave_cb () {
            unblock_sync_address ();

            if (suggestion_cancellable != null)
                suggestion_cancellable.cancel ();
            suggestion_cancellable = null;
        }

        public override void constructed () {
            base.constructed ();

            unowned Ephy.TabView tab_view = ephy_window ().get_tab_view ();
            title_widget_ = (Ephy.TitleWidget) title_widget;
            unowned Gtk.Widget widget = title_widget_;
            /* The window lets go of its widgets before it lets go of us */
            widget.add_weak_pointer ((void**) (&this.title_widget_));

            tab_view.notify["selected-index"].connect (unblock_sync_address);

            sync_address (this, null, widget);
            ToolbarC.signal_connect_object (this, "notify::address", (GLib.Callback) sync_address, widget, 0);

            unowned Ephy.LocationEntry? entry = widget as Ephy.LocationEntry;
            if (entry == null)
                return;

            ToolbarC.signal_connect (entry, "user-changed", (GLib.Callback) user_changed_cb, this);

            var model = new Ephy.SuggestionModel (Ephy.EmbedShell.get_default ().get_global_history_service (),
                                                  Ephy.Shell.get_default ().get_bookmarks_manager ());
            entry.model = model;

            bind_property ("editable", widget, "editable", GLib.BindingFlags.SYNC_CREATE);

            ToolbarC.signal_connect_object (entry, "activate", (GLib.Callback) entry_activate_cb, this, 0);
            ToolbarC.signal_connect_object (entry, "get-location", (GLib.Callback) get_location_cb, this, 0);
            ToolbarC.signal_connect_object (entry, "get-title", (GLib.Callback) get_title_cb, this, 0);

            var focus_controller = new Gtk.EventControllerFocus ();
            focus_controller.enter.connect (focus_enter_cb);
            focus_controller.leave.connect (focus_leave_cb);
            widget.add_controller (focus_controller);
        }

        public override void dispose () {
            if (title_widget_ != null) {
                if (title_widget_ is Ephy.LocationEntry) {
                    ToolbarC.signal_handlers_disconnect_matched (this, GLib.SignalMatchType.DATA, 0, 0, null, null,
                                                                 title_widget_);
                    ToolbarC.signal_handlers_disconnect_matched (title_widget_, GLib.SignalMatchType.DATA, 0, 0, null,
                                                                 null, this);
                }
                ((GLib.Object) title_widget_).remove_weak_pointer ((void**) (&this.title_widget_));
                title_widget_ = null;
            }

            base.dispose ();
        }

        ~LocationController () {
            if (suggestion_cancellable != null)
                suggestion_cancellable.cancel ();
        }
    }
}
