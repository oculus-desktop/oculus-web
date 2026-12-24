/*
 *  Copyright © 2012 Igalia S.L
 *  Copyright © 2013 Yosef Or Boczko <yoseforb@gmail.com>
 *  Copyright © 2016 Iulian-Gabriel Radu <iulian.radu67@gmail.com>
 *
 *  This file is part of Epiphany. GPL-3.0-or-later.
 */

namespace Ephy {
    public sealed class HeaderBar : Adw.Bin {
        private const int POPOVER_HIDE_DELAY = 300;

        private unowned Adw.HeaderBar header_bar;
        private unowned Ephy.Window window;
        private unowned Ephy.TitleWidget title_widget;
        private unowned Ephy.ActionBarStart action_bar_start;
        private unowned Ephy.ActionBarEnd action_bar_end;
        private unowned Adw.Bin event_box;
        private unowned Gtk.Widget? page_menu_button;
        private unowned Gtk.Button restore_button;

        private uint popover_hide_timeout_id;

        class construct {
            set_template_from_resource ("/com/oculusdesktop/web/gtk/header-bar.ui");

            bind_template_child_full ("header_bar", false, 0);
            bind_template_child_full ("action_bar_start", false, 0);
            bind_template_child_full ("event_box", false, 0);
            bind_template_child_full ("restore_button", false, 0);
            bind_template_child_full ("action_bar_end", false, 0);
        }

        construct {
            init_template ();

            header_bar = (Adw.HeaderBar) get_template_child (typeof (HeaderBar), "header_bar");
            action_bar_start = (Ephy.ActionBarStart) get_template_child (typeof (HeaderBar), "action_bar_start");
            event_box = (Adw.Bin) get_template_child (typeof (HeaderBar), "event_box");
            restore_button = (Gtk.Button) get_template_child (typeof (HeaderBar), "restore_button");
            action_bar_end = (Ephy.ActionBarEnd) get_template_child (typeof (HeaderBar), "action_bar_end");
        }

        public override void constructed () {
            unowned Ephy.EmbedShell embed_shell = Ephy.EmbedShell.get_default ();

            base.constructed ();

            /* Title widget (location entry or title box) */
            Ephy.TitleWidget new_title_widget;
            if (embed_shell.mode == Ephy.EmbedShellMode.APPLICATION)
                new_title_widget = new Ephy.TitleBox ();
            else
                new_title_widget = (Ephy.TitleWidget) Ephy.LocationEntry.create ();
            title_widget = new_title_widget;

            if (is_desktop_pantheon ()) {
                /* Use a full-width entry on Pantheon */
                new_title_widget.set_hexpand (true);
                new_title_widget.set_margin_start (6);
                new_title_widget.set_margin_end (6);

                event_box.set_child (new_title_widget);
            } else {
                var clamp = new Adw.Clamp ();

                clamp.set_hexpand (true);
                clamp.set_maximum_size (860);
                clamp.set_tightening_threshold (560);
                clamp.set_child (new_title_widget);

                event_box.set_child (clamp);
            }

            /* Sync the size of placeholder in EphyActionBarStart with downloads button */
            var downloads_size_group = new Gtk.SizeGroup (Gtk.SizeGroupMode.HORIZONTAL);
            downloads_size_group.add_widget (action_bar_start.get_placeholder ());
            downloads_size_group.add_widget (action_bar_end.get_downloads_revealer ());

            if (Ephy.profile_dir_is_web_application ()) {
                unowned Gtk.Widget navigation_box = action_bar_start.get_navigation_box ();

                Ephy.settings_get (Prefs.EPHY_PREFS_WEB_APP_SCHEMA).bind (
                    Prefs.EPHY_PREFS_WEB_APP_SHOW_NAVIGATION_BUTTONS, navigation_box, "visible",
                    GLib.SettingsBindFlags.GET | GLib.SettingsBindFlags.INVERT_BOOLEAN);
            }
        }

        public override void dispose () {
            clear_popover_hide_timeout ();

            base.dispose ();
        }

        public override void realize () {
            base.realize ();

            page_menu_button = action_bar_end.get_page_menu_button ();
            window = (Ephy.Window) get_ancestor (typeof (Ephy.Window));

            window.notify["chrome"].connect (sync_chromes_visibility);
            window.notify["fullscreened"].connect (fullscreen_changed_cb);

            sync_chromes_visibility ();
        }

        private void sync_chromes_visibility () {
            Ephy.WindowChrome chrome = window.chrome;

            action_bar_start.get_navigation_box ().set_visible (Ephy.WindowChrome.HEADER_BAR in chrome);
            action_bar_end.set_show_bookmarks_button (Ephy.WindowChrome.BOOKMARKS in chrome);
            page_menu_button.set_visible (Ephy.WindowChrome.MENU in chrome);
        }

        private void clear_popover_hide_timeout () {
            if (popover_hide_timeout_id != 0) {
                GLib.Source.remove (popover_hide_timeout_id);
                popover_hide_timeout_id = 0;
            }
        }

        private static void hide_timeout_cb (void* data) {
            unowned HeaderBar self = (HeaderBar) data;

            ((Ephy.PageMenuButton) self.page_menu_button).popdown ();

            self.popover_hide_timeout_id = 0;
        }

        private void fullscreen_changed_cb () {
            bool fullscreen = window.fullscreened;

            header_bar.set_show_start_title_buttons (!fullscreen);
            header_bar.set_show_end_title_buttons (!fullscreen);
            restore_button.set_visible (fullscreen);

            if (fullscreen) {
                clear_popover_hide_timeout ();

                popover_hide_timeout_id = ToolbarC.timeout_add_once (POPOVER_HIDE_DELAY, hide_timeout_cb, this);
            }
        }

        public unowned Ephy.TitleWidget get_title_widget () {
            return title_widget;
        }

        public unowned Gtk.Widget? get_page_menu_button () {
            return page_menu_button;
        }

        public unowned Ephy.ActionBarStart get_action_bar_start () {
            return action_bar_start;
        }

        public unowned Ephy.ActionBarEnd get_action_bar_end () {
            return action_bar_end;
        }

        public void set_adaptive_mode (Ephy.AdaptiveMode adaptive_mode) {
            switch (adaptive_mode) {
                case Ephy.AdaptiveMode.NORMAL:
                    action_bar_start.set_visible (true);
                    action_bar_end.set_visible (true);
                    header_bar.set_show_end_title_buttons (true);
                    break;
                case Ephy.AdaptiveMode.NARROW:
                    action_bar_start.set_visible (false);
                    action_bar_end.set_visible (false);
                    header_bar.set_show_end_title_buttons (false);
                    break;
            }

            if (Ephy.EmbedShell.get_default ().mode != Ephy.EmbedShellMode.APPLICATION)
                ((Ephy.LocationEntry) title_widget).set_adaptive_mode (adaptive_mode);
        }
    }
}
