/*
 *  Copyright © 2018 Purism SPC
 *  Copyright © 2018 Adrien Plazas <kekun.plazas@laposte.net>
 *
 *  This file is part of Epiphany. GPL-3.0-or-later.
 */

namespace Ephy {
    /* The toolbar at the bottom of a narrow window */
    public sealed class ActionBar : Adw.Bin {
        private const int NEEDS_ATTENTION_ANIMATION_TIMEOUT = 2000; /* ms */

        private unowned Gtk.Box toolbar;
        private unowned Adw.TabButton tab_button;
        private unowned Gtk.Button navigation_back;
        private unowned Gtk.Button navigation_forward;
        private unowned Ephy.SiteMenuButton site_menu_button;
        private NavigationHistoryMenu history_menu;

        /* Downloads */
        private Gtk.MenuButton downloads_button;   /* kept while it is not in the toolbar */
        private unowned Gtk.Widget? downloads_popover;
        private unowned Gtk.Image downloads_icon;
        private Gdk.Paintable downloads_paintable;
        private uint downloads_button_attention_timeout_id;

        class construct {
            set_template_from_resource ("/com/oculusdesktop/web/gtk/action-bar.ui");

            bind_template_child_full ("toolbar", false, 0);
            bind_template_child_full ("tab_button", false, 0);
            bind_template_child_full ("navigation_back", false, 0);
            bind_template_child_full ("navigation_forward", false, 0);
            bind_template_child_full ("bookmarks_button", false, 0);
            bind_template_child_full ("menu_button", false, 0);
            bind_template_child_full ("site_menu_button", false, 0);
            bind_template_child_full ("downloads_button", false, 0);
            bind_template_child_full ("downloads_icon", false, 0);

            bind_template_callback_full ("right_click_pressed_cb", (GLib.Callback) right_click_pressed_cb);
            bind_template_callback_full ("long_pressed_cb", (GLib.Callback) long_pressed_cb);
            bind_template_callback_full ("middle_click_pressed_cb", (GLib.Callback) middle_click_pressed_cb);
            bind_template_callback_full ("middle_click_released_cb", (GLib.Callback) middle_click_released_cb);
        }

        construct {
            unowned Ephy.EmbedShell embed_shell = Ephy.EmbedShell.get_default ();

            history_menu = new NavigationHistoryMenu (this, false);

            init_template ();

            toolbar = (Gtk.Box) get_template_child (typeof (ActionBar), "toolbar");
            tab_button = (Adw.TabButton) get_template_child (typeof (ActionBar), "tab_button");
            navigation_back = (Gtk.Button) get_template_child (typeof (ActionBar), "navigation_back");
            navigation_forward = (Gtk.Button) get_template_child (typeof (ActionBar), "navigation_forward");
            var bookmarks_button = (Gtk.Widget) get_template_child (typeof (ActionBar), "bookmarks_button");
            site_menu_button = (Ephy.SiteMenuButton) get_template_child (typeof (ActionBar), "site_menu_button");
            downloads_button = (Gtk.MenuButton) get_template_child (typeof (ActionBar), "downloads_button");
            downloads_icon = (Gtk.Image) get_template_child (typeof (ActionBar), "downloads_icon");

            Ephy.EmbedShellMode mode = embed_shell.mode;
            tab_button.set_visible (mode != Ephy.EmbedShellMode.APPLICATION);
            bookmarks_button.set_visible (mode != Ephy.EmbedShellMode.APPLICATION);
            site_menu_button.set_visible (mode == Ephy.EmbedShellMode.APPLICATION);

            /* Downloads */
            unowned Ephy.DownloadsManager downloads_manager = embed_shell.get_downloads_manager ();

            if (downloads_manager.get_downloads () != null)
                add_popover ();
            else
                downloads_button.unparent ();

            downloads_paintable = Ephy.DownloadsPaintable.create (downloads_icon);
            downloads_icon.set_from_paintable (downloads_paintable);

            downloads_manager.download_added.connect (download_added_cb);
            downloads_manager.download_completed.connect (download_completed_cb);
            downloads_manager.download_removed.connect (download_removed_cb);
            downloads_manager.estimated_progress_changed.connect (downloads_estimated_progress_cb);
            downloads_manager.show_downloads.connect (show_downloads_cb);
        }

        public override void dispose () {
            history_menu.shutdown ();
            clear_attention_timeout ();

            base.dispose ();
        }

        public override void realize () {
            base.realize ();

            var window = (Ephy.Window) get_ancestor (typeof (Ephy.Window));

            tab_button.set_view (window.get_tab_view ().get_tab_view ());
        }

        private static void long_pressed_cb (Gtk.GestureLongPress gesture, double x, double y, ActionBar self) {
            self.history_menu.show (gesture, x, y, gesture.get_widget () == self.navigation_back);
        }

        private static void right_click_pressed_cb (Gtk.GestureClick gesture, int n_click, double x, double y,
                                                    ActionBar self) {
            self.history_menu.show (gesture, x, y, gesture.get_widget () == self.navigation_back);
        }

        private static void middle_click_pressed_cb (Gtk.GestureClick gesture) {
            gesture.set_state (Gtk.EventSequenceState.CLAIMED);
        }

        private static void middle_click_released_cb (Gtk.GestureClick gesture, int n_click, double x, double y,
                                                      ActionBar self) {
            unowned Gtk.Widget widget = gesture.get_widget ();
            unowned string action_name;

            if (!widget.contains (x, y)) {
                gesture.set_state (Gtk.EventSequenceState.DENIED);
                return;
            }

            if (widget == self.navigation_back)
                action_name = "navigation-back-new-tab";
            else if (widget == self.navigation_forward)
                action_name = "navigation-forward-new-tab";
            else
                GLib.assert_not_reached ();

            var window = (Ephy.Window) widget.get_root ();
            ((GLib.ActionMap) window.get_action_group ("toolbar")).lookup_action (action_name).activate (null);
        }

        private void add_popover () {
            unowned Gtk.Widget popover = Ephy.DownloadsPopover.create ();

            downloads_popover = popover;
            downloads_button.set_popover ((Gtk.Popover) popover);
        }

        private void clear_attention_timeout () {
            if (downloads_button_attention_timeout_id != 0) {
                GLib.Source.remove (downloads_button_attention_timeout_id);
                downloads_button_attention_timeout_id = 0;
            }
        }

        private static void add_attention_timeout_cb (void* data) {
            unowned ActionBar self = (ActionBar) data;

            self.downloads_icon.remove_css_class ("accent");
            self.downloads_button_attention_timeout_id = 0;
        }

        private void download_added_cb (Ephy.Download download) {
            if (downloads_popover == null)
                add_popover ();

            clear_attention_timeout ();
            downloads_icon.add_css_class ("accent");
            downloads_button_attention_timeout_id =
                ToolbarC.timeout_add_once (NEEDS_ATTENTION_ANIMATION_TIMEOUT, add_attention_timeout_cb, this);

            if (downloads_button.get_parent () == null)
                toolbar.append (downloads_button);
        }

        private void download_completed_cb (Ephy.Download download) {
            ((Ephy.DownloadsPaintable) downloads_paintable).animate_done ();
        }

        private void download_removed_cb (Ephy.DownloadsManager manager, Ephy.Download download) {
            if (manager.get_downloads () == null)
                downloads_button.unparent ();
        }

        private void downloads_estimated_progress_cb (Ephy.DownloadsManager manager) {
            ((Ephy.DownloadsPaintable) downloads_paintable).progress = manager.get_estimated_progress ();
        }

        private void show_downloads_cb () {
            if (get_mapped ())
                downloads_button.popup ();
        }

        public void set_zoom_level (string? zoom_level) {
            site_menu_button.set_zoom_level (zoom_level);
        }
    }
}
