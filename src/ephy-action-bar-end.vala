/*
 *  Copyright © 2018 Purism SPC
 *  Copyright © 2018 Adrien Plazas <kekun.plazas@laposte.net>
 *
 *  This file is part of Epiphany. GPL-3.0-or-later.
 */

namespace Ephy {
    public sealed class ActionBarEnd : Gtk.Box {
        private const int NEEDS_ATTENTION_ANIMATION_TIMEOUT = 2000; /* ms */

        private unowned Gtk.Button bookmarks_button;
        private unowned Gtk.Widget page_menu_button;
        private unowned Gtk.Revealer downloads_revealer;
        private unowned Gtk.MenuButton downloads_button;
        private unowned Gtk.Widget? downloads_popover;
        private unowned Gtk.Image downloads_icon;
        private unowned Gtk.Button overview_button;

        private Gdk.Paintable downloads_paintable;

        private uint downloads_button_attention_timeout_id;

        class construct {
            set_template_from_resource ("/com/oculusdesktop/web/gtk/action-bar-end.ui");

            bind_template_child_full ("bookmarks_button", false, 0);
            bind_template_child_full ("page_menu_button", false, 0);
            bind_template_child_full ("downloads_revealer", false, 0);
            bind_template_child_full ("downloads_button", false, 0);
            bind_template_child_full ("downloads_icon", false, 0);
            bind_template_child_full ("overview_button", false, 0);

            bind_template_callback_full ("on_bookmarks_button", (GLib.Callback) on_bookmarks_button);
        }

        construct {
            init_template ();

            bookmarks_button = (Gtk.Button) get_template_child (typeof (ActionBarEnd), "bookmarks_button");
            page_menu_button = (Gtk.Widget) get_template_child (typeof (ActionBarEnd), "page_menu_button");
            downloads_revealer = (Gtk.Revealer) get_template_child (typeof (ActionBarEnd), "downloads_revealer");
            downloads_button = (Gtk.MenuButton) get_template_child (typeof (ActionBarEnd), "downloads_button");
            downloads_icon = (Gtk.Image) get_template_child (typeof (ActionBarEnd), "downloads_icon");
            overview_button = (Gtk.Button) get_template_child (typeof (ActionBarEnd), "overview_button");

            /* Downloads */
            unowned Ephy.EmbedShell embed_shell = Ephy.EmbedShell.get_default ();
            unowned Ephy.DownloadsManager downloads_manager = embed_shell.get_downloads_manager ();

            downloads_revealer.set_reveal_child (downloads_manager.get_downloads () != null);

            if (downloads_manager.get_downloads () != null)
                add_popover ();

            downloads_paintable = Ephy.DownloadsPaintable.create (downloads_icon);
            downloads_icon.set_from_paintable (downloads_paintable);

            if (is_desktop_pantheon ()) {
                bookmarks_button.set_icon_name ("user-bookmarks");
                overview_button.set_icon_name ("adw-tab-overview-symbolic");
                overview_button.remove_css_class ("toolbar-button");
            }

            overview_button.set_visible (embed_shell.mode != Ephy.EmbedShellMode.APPLICATION);

            downloads_manager.download_added.connect (download_added_cb);
            downloads_manager.download_completed.connect (download_completed_cb);
            downloads_manager.download_removed.connect (download_removed_cb);
            downloads_manager.estimated_progress_changed.connect (downloads_estimated_progress_cb);
            downloads_manager.show_downloads.connect (show_downloads_cb);
        }

        public override void dispose () {
            clear_attention_timeout ();

            base.dispose ();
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
            unowned ActionBarEnd self = (ActionBarEnd) data;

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

            downloads_revealer.set_reveal_child (true);
        }

        private void download_completed_cb (Ephy.Download download) {
            ((Ephy.DownloadsPaintable) downloads_paintable).animate_done ();
        }

        private void download_removed_cb (Ephy.DownloadsManager manager, Ephy.Download download) {
            if (manager.get_downloads () == null)
                downloads_revealer.set_reveal_child (false);
        }

        private void downloads_estimated_progress_cb (Ephy.DownloadsManager manager) {
            ((Ephy.DownloadsPaintable) downloads_paintable).progress = manager.get_estimated_progress ();
        }

        private void show_downloads_cb () {
            if (get_mapped ())
                downloads_button.popup ();
        }

        private static void on_bookmarks_button (Gtk.Button button, ActionBarEnd self) {
            var window = (Ephy.Window) button.get_root ();

            window.toggle_bookmarks ();
        }

        public void set_show_bookmarks_button (bool show) {
            bookmarks_button.set_visible (show);
        }

        public void show_downloads () {
            if (downloads_button.get_visible ())
                downloads_button.popup ();
        }

        public unowned Gtk.Widget get_downloads_revealer () {
            return downloads_revealer;
        }

        public unowned Gtk.Widget get_page_menu_button () {
            return page_menu_button;
        }
    }
}
