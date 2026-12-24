/*
 *  Copyright © 2018 Purism SPC
 *  Copyright © 2018 Adrien Plazas <kekun.plazas@laposte.net>
 *
 *  This file is part of Epiphany. GPL-3.0-or-later.
 */

namespace Ephy {
    public sealed class ActionBarStart : Gtk.Box {
        private unowned Gtk.Widget navigation_box;
        private unowned Gtk.Button navigation_back;
        private unowned Gtk.Button navigation_forward;
        private unowned Gtk.Button combined_stop_reload_button;
        private unowned Gtk.Button homepage_button;
        private unowned Gtk.Button new_tab_button;
        private unowned Ephy.SiteMenuButton site_menu_button;
        private unowned Gtk.Widget placeholder;

        private NavigationHistoryMenu history_menu;

        class construct {
            set_template_from_resource ("/com/oculusdesktop/web/gtk/action-bar-start.ui");

            bind_template_child_full ("navigation_box", false, 0);
            bind_template_child_full ("navigation_back", false, 0);
            bind_template_child_full ("navigation_forward", false, 0);
            bind_template_child_full ("combined_stop_reload_button", false, 0);
            bind_template_child_full ("homepage_button", false, 0);
            bind_template_child_full ("new_tab_button", false, 0);
            bind_template_child_full ("site_menu_button", false, 0);
            bind_template_child_full ("placeholder", false, 0);

            bind_template_callback_full ("right_click_pressed_cb", (GLib.Callback) right_click_pressed_cb);
            bind_template_callback_full ("long_pressed_cb", (GLib.Callback) long_pressed_cb);
            bind_template_callback_full ("middle_click_pressed_cb", (GLib.Callback) middle_click_pressed_cb);
            bind_template_callback_full ("middle_click_released_cb", (GLib.Callback) middle_click_released_cb);
        }

        construct {
            history_menu = new NavigationHistoryMenu (this, true);
        }

        public override void constructed () {
            base.constructed ();

            init_template ();

            navigation_box = (Gtk.Widget) get_template_child (typeof (ActionBarStart), "navigation_box");
            navigation_back = (Gtk.Button) get_template_child (typeof (ActionBarStart), "navigation_back");
            navigation_forward = (Gtk.Button) get_template_child (typeof (ActionBarStart), "navigation_forward");
            combined_stop_reload_button = (Gtk.Button) get_template_child (typeof (ActionBarStart), "combined_stop_reload_button");
            homepage_button = (Gtk.Button) get_template_child (typeof (ActionBarStart), "homepage_button");
            new_tab_button = (Gtk.Button) get_template_child (typeof (ActionBarStart), "new_tab_button");
            site_menu_button = (Ephy.SiteMenuButton) get_template_child (typeof (ActionBarStart), "site_menu_button");
            placeholder = (Gtk.Widget) get_template_child (typeof (ActionBarStart), "placeholder");

            /* Combined_stop_reload */
            combined_stop_reload_button.set_tooltip_text (_("Reload"));

            /* Homepage */
            unowned Ephy.EmbedShell embed_shell = Ephy.EmbedShell.get_default ();
            if (embed_shell.mode != Ephy.EmbedShellMode.APPLICATION) {
                unowned GLib.Settings settings = Ephy.settings_get (Prefs.EPHY_PREFS_SCHEMA);

                homepage_url_changed (settings, Prefs.EPHY_PREFS_HOMEPAGE_URL, homepage_button);
                ToolbarC.signal_connect_object (settings, "changed::" + Prefs.EPHY_PREFS_HOMEPAGE_URL,
                                                (GLib.Callback) homepage_url_changed, homepage_button, 0);
            } else {
                homepage_button.set_visible (false);
                site_menu_button.set_visible (true);
            }

            /* New Tab Button */
            new_tab_button.set_visible (embed_shell.mode != Ephy.EmbedShellMode.APPLICATION &&
                                        !is_desktop_pantheon ());

            if (Ephy.profile_dir_is_web_application ()) {
                Ephy.settings_get (Prefs.EPHY_PREFS_WEB_APP_SCHEMA).bind (
                    Prefs.EPHY_PREFS_WEB_APP_SHOW_NAVIGATION_BUTTONS, navigation_box, "visible",
                    GLib.SettingsBindFlags.GET | GLib.SettingsBindFlags.INVERT_BOOLEAN);
            }
        }

        public override void dispose () {
            history_menu.shutdown ();

            base.dispose ();
        }

        private static void homepage_url_changed (GLib.Settings settings, string key, Gtk.Widget button) {
            string setting = settings.get_string (key);
            bool show_button;

            if (setting != "")
                show_button = setting != "about:newtab";
            else
                show_button = is_desktop_pantheon ();

            button.set_visible (show_button);
        }

        private static void long_pressed_cb (Gtk.GestureLongPress gesture, double x, double y, ActionBarStart self) {
            self.history_menu.show (gesture, x, y, gesture.get_widget () == self.navigation_back);
        }

        private static void right_click_pressed_cb (Gtk.GestureClick gesture, int n_click, double x, double y,
                                                    ActionBarStart self) {
            self.history_menu.show (gesture, x, y, gesture.get_widget () == self.navigation_back);
        }

        private static void middle_click_pressed_cb (Gtk.GestureClick gesture) {
            gesture.set_state (Gtk.EventSequenceState.CLAIMED);
        }

        private static void middle_click_released_cb (Gtk.GestureClick gesture, int n_click, double x, double y,
                                                      ActionBarStart self) {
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
            else if (widget == self.combined_stop_reload_button)
                action_name = "duplicate-tab";
            else if (widget == self.homepage_button)
                action_name = "homepage-new-tab";
            else if (widget == self.new_tab_button)
                action_name = "new-tab-from-clipboard";
            else
                GLib.assert_not_reached ();

            var window = (Ephy.Window) widget.get_root ();
            ((GLib.ActionMap) window.get_action_group ("toolbar")).lookup_action (action_name).activate (null);
        }

        public unowned Gtk.Widget get_navigation_box () {
            return navigation_box;
        }

        public void change_combined_stop_reload_state (bool loading) {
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

        public unowned Gtk.Widget get_placeholder () {
            return placeholder;
        }

        public void set_adaptive_mode (Ephy.AdaptiveMode adaptive_mode) {
            Ephy.EmbedShellMode mode = Ephy.EmbedShell.get_default ().mode;

            new_tab_button.set_visible (adaptive_mode == Ephy.AdaptiveMode.NORMAL);
            combined_stop_reload_button.set_visible (mode == Ephy.EmbedShellMode.APPLICATION &&
                                                     adaptive_mode == Ephy.AdaptiveMode.NORMAL);

            int width = adaptive_mode == Ephy.AdaptiveMode.NARROW ? 42 : -1;

            navigation_back.width_request = width;
            navigation_forward.width_request = width;
        }

        public void set_zoom_level (string? zoom_level) {
            site_menu_button.set_zoom_level (zoom_level);
        }
    }
}
