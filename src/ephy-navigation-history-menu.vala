/*
 *  Copyright © 2018 Purism SPC
 *  Copyright © 2018 Adrien Plazas <kekun.plazas@laposte.net>
 *
 *  This file is part of Epiphany. GPL-3.0-or-later.
 */

namespace Ephy {
    /* The back/forward history menu of the navigation buttons, for both action bars. The bar owns this object. */
    private class NavigationHistoryMenu : GLib.Object {
        private const int MAX_LABEL_LENGTH = 48;
        private const string HISTORY_ITEM_DATA_KEY = "history-item-data-key";

        private unowned Gtk.Widget bar;
        /* The toolbar at the top follows the "switch to new tab" preference on a middle click, the one at the
         * bottom of a narrow window does not */
        private bool follows_switch_preference;
        private GLib.Cancellable? cancellable = new GLib.Cancellable ();
        private Gtk.Popover? popover;

        public NavigationHistoryMenu (Gtk.Widget bar, bool follows_switch_preference) {
            this.bar = bar;
            this.follows_switch_preference = follows_switch_preference;
        }

        private unowned Ephy.Embed active_embed () {
            var window = (Ephy.EmbedContainer) bar.get_root ();

            return window.active_child;
        }

        private void row_enter_cb (Gtk.EventControllerMotion controller, double x, double y) {
            unowned string? text = controller.get_widget ().get_data<string> ("link-message");

            active_embed ().web_view.set_link_message (text);
        }

        private void row_leave_cb (Gtk.EventControllerMotion controller) {
            active_embed ().web_view.set_link_message (null);
        }

        private static bool switches_to_new_tab () {
            return Ephy.settings_get (Prefs.EPHY_PREFS_WEB_SCHEMA).get_boolean (Prefs.EPHY_PREFS_WEB_SWITCH_TO_NEW_TAB);
        }

        private void open_in_new_tab (Ephy.Embed embed, WebKit.BackForwardListItem item) {
            Ephy.NewTabFlags flags = (Ephy.NewTabFlags) 0;

            if (follows_switch_preference && switches_to_new_tab ())
                flags |= Ephy.NewTabFlags.JUMP;

            unowned Ephy.Embed new_embed = Ephy.Shell.get_default ().new_tab ((Ephy.Window) embed.get_root (),
                                                                                 embed,
                                                                                 flags);

            /* Load the new URL */
            new_embed.web_view.load_url (item.get_original_uri ());
        }

        private void row_released_cb (Gtk.GestureClick gesture, int n_click, double x, double y) {
            unowned Gtk.Widget widget = gesture.get_widget ();

            if (!widget.contains (x, y)) {
                gesture.set_state (Gtk.EventSequenceState.DENIED);
                return;
            }

            uint button = gesture.get_current_button ();

            if (button != Gdk.BUTTON_PRIMARY && button != Gdk.BUTTON_MIDDLE) {
                gesture.set_state (Gtk.EventSequenceState.DENIED);
                return;
            }

            gesture.set_state (Gtk.EventSequenceState.CLAIMED);

            Ephy.Embed embed = active_embed ();
            WebKit.BackForwardListItem item = widget.get_data<WebKit.BackForwardListItem> (HISTORY_ITEM_DATA_KEY);

            if (button == Gdk.BUTTON_MIDDLE) {
                open_in_new_tab (embed, item);

                if (follows_switch_preference && switches_to_new_tab () && popover != null)
                    popover.popdown ();
            } else {
                embed.web_view.go_to_back_forward_list_item (item);

                if (popover != null)
                    popover.popdown ();
            }
        }

        private static void load_icon (Gtk.Image image, string uri, GLib.Cancellable? cancellable) {
            unowned WebKit.FaviconDatabase database = Ephy.EmbedShell.get_default ().get_favicon_database ();

            database.get_favicon.begin (uri, cancellable, (object, result) => {
                try {
                    Gdk.Texture? texture = database.get_favicon.end (result);
                    if (texture == null)
                        return;

                    int scale = image.get_scale_factor ();
                    var favicon = Ephy.favicon_get_from_texture_scaled (texture, Defines.FAVICON_SIZE * scale,
                                                                        Defines.FAVICON_SIZE * scale);
                    if (favicon != null)
                        image.set_from_gicon (favicon);
                } catch (GLib.Error e) {
                    if (!(e is GLib.IOError.CANCELLED))
                        GLib.debug ("Could not get icon: %s", e.message);
                }
            });
        }

        private Gtk.Widget build_row (WebKit.BackForwardListItem item) {
            unowned string uri = item.get_uri ();
            unowned string? title = item.get_title ();

            var row = new Gtk.ListBoxRow ();

            var box = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 6);
            row.set_child (box);

            var icon = new Gtk.Image ();
            icon.set_pixel_size (16);
            box.append (icon);

            var label = new Gtk.Label (null);
            label.set_ellipsize (Pango.EllipsizeMode.END);
            label.set_max_width_chars (MAX_LABEL_LENGTH);
            label.set_single_line_mode (true);
            label.set_xalign (0.0f);
            label.set_hexpand (true);
            box.append (label);

            row.set_data<WebKit.BackForwardListItem> (HISTORY_ITEM_DATA_KEY, item);

            if (title != null && title != "")
                label.set_label (title);
            else
                label.set_label (uri);

            load_icon (icon, uri, cancellable);

            row.set_data<string> ("link-message", uri);

            var controller = new Gtk.EventControllerMotion ();
            controller.enter.connect (row_enter_cb);
            controller.leave.connect (row_leave_cb);
            row.add_controller (controller);

            var gesture = new Gtk.GestureClick ();
            gesture.set_button (0);
            gesture.released.connect (row_released_cb);
            row.add_controller (gesture);

            return row;
        }

        private void closed_cb () {
            if (popover == null)
                return;

            unowned Gtk.Widget parent = popover.get_parent ();

            unparent ();
            parent.unset_state_flags (Gtk.StateFlags.CHECKED);

            if (cancellable != null)
                cancellable.cancel ();
            cancellable = new GLib.Cancellable ();
        }

        public void show (Gtk.GestureSingle gesture_single, double x, double y, bool back) {
            unowned Gtk.Widget widget = gesture_single.get_widget ();

            if (!widget.contains (x, y)) {
                gesture_single.set_state (Gtk.EventSequenceState.DENIED);
                return;
            }

            unowned WebKit.BackForwardList back_forward_list = active_embed ().web_view.get_back_forward_list ();
            GLib.List<weak WebKit.BackForwardListItem> list;

            if (back) {
                list = back_forward_list.get_back_list_with_limit (10);
            } else {
                list = back_forward_list.get_forward_list_with_limit (10);
                list.reverse ();
            }

            var new_popover = new Gtk.Popover ();
            new_popover.set_has_arrow (false);
            new_popover.set_halign (Gtk.Align.START);
            new_popover.add_css_class ("menu");
            new_popover.set_parent (widget);

            var listbox = new Gtk.ListBox ();
            new_popover.set_child (listbox);

            foreach (unowned WebKit.BackForwardListItem item in list)
                listbox.append (build_row (item));

            popover = new_popover;

            new_popover.popup ();
            widget.set_state_flags (Gtk.StateFlags.CHECKED, false);

            new_popover.closed.connect (closed_cb);

            gesture_single.set_state (Gtk.EventSequenceState.CLAIMED);
        }

        private void unparent () {
            Gtk.Popover? old = popover;

            popover = null;
            if (old != null)
                old.unparent ();
        }

        /* Call from the bar's dispose */
        public void shutdown () {
            unparent ();

            if (cancellable != null)
                cancellable.cancel ();
            cancellable = null;
        }
    }
}
