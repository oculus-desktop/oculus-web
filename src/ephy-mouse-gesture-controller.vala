/* -*- Mode: C; tab-width: 2; indent-tabs-mode: nil; c-basic-offset: 2 -*- */
/*
 *  Copyright © 2018 Jan-Michael Brummer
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

public sealed class MouseGestureController : GLib.Object {
    private const int NUM_SEQUENCES = 2;

    private enum Direction {
        UNKNOWN,
        RIGHT,
        LEFT,
        DOWN,
        UP
    }

    private unowned Ephy.Window _window;
    public Ephy.Window window {
        get { return _window; }
        construct { _window = value; }
    }

    private unowned Gtk.GestureDrag? gesture;
    private WebKit.WebView? web_view;

    private Direction sequence[2];
    private Direction direction;
    private int sequence_pos;
    private double last_x;
    private double last_y;
    private bool gesture_active;

    public MouseGestureController (Ephy.Window window) {
        GLib.Object (window: window);
    }

    public override void constructed () {
        base.constructed ();

        reset ();

        var drag = new Gtk.GestureDrag ();
        gesture = drag;
        drag.set_propagation_phase (Gtk.PropagationPhase.CAPTURE);
        drag.set_button (Gdk.BUTTON_MIDDLE);
        drag.set_exclusive (true);

        drag.drag_begin.connect (drag_begin_cb);
        drag.drag_update.connect (drag_update_cb);
        drag.drag_end.connect (drag_end_cb);
        drag.cancel.connect (cancel_cb);

        ((Gtk.Widget) _window).add_controller (drag);
    }

    public override void dispose () {
        if (gesture != null) {
            ((Gtk.Widget) _window).remove_controller (gesture);
            gesture = null;
        }

        unset_web_view ();

        base.dispose ();
    }

    private void reset () {
        direction = Direction.UNKNOWN;
        sequence_pos = 0;
        last_x = 0;
        last_y = 0;
        gesture_active = false;
    }

    private void drag_begin_cb (Gtk.GestureDrag drag, double start_x, double start_y) {
        if (!Ephy.settings_get (Prefs.EPHY_PREFS_WEB_SCHEMA).get_boolean (Prefs.EPHY_PREFS_WEB_ENABLE_MOUSE_GESTURES)) {
            drag.set_state (Gtk.EventSequenceState.DENIED);
            return;
        }

        unowned Gtk.Widget? picked_widget = _window.pick (start_x, start_y, Gtk.PickFlags.DEFAULT);

        if (picked_widget != (Gtk.Widget) web_view)
            drag.set_state (Gtk.EventSequenceState.DENIED);
    }

    private void drag_update_cb (double offset_x, double offset_y) {
        Direction new_direction;
        double delta_x = offset_x - last_x;
        double delta_y = offset_y - last_y;

        last_x = offset_x;
        last_y = offset_y;

        if (!gesture_active && Gtk.drag_check_threshold (_window, 0, 0, (int) offset_x, (int) offset_y))
            gesture_active = true;

        if (!gesture_active || sequence_pos == NUM_SEQUENCES)
            return;

        /* Try to guess direction */
        if (delta_x.abs () > delta_y.abs () * 2) {
            new_direction = delta_x > 0 ? Direction.RIGHT : Direction.LEFT;
        } else if (delta_y.abs () > delta_x.abs () * 2) {
            new_direction = delta_y > 0 ? Direction.DOWN : Direction.UP;
        } else {
            return;
        }

        if (direction == new_direction)
            return;

        sequence[sequence_pos++] = new_direction;

        direction = new_direction;
    }

    private static void activate_action (GLib.ActionGroup group, string name) {
        ((GLib.ActionMap) group).lookup_action (name).activate (null);
    }

    private void drag_end_cb (Gtk.GestureDrag drag, double offset_x, double offset_y) {
        unowned GLib.ActionGroup action_group_toolbar = _window.get_action_group ("toolbar");
        unowned GLib.ActionGroup action_group_win = _window.get_action_group ("win");
        unowned GLib.ActionGroup action_group_tab = _window.get_action_group ("tab");

        if (!gesture_active)
            return;

        drag.set_state (Gtk.EventSequenceState.CLAIMED);

        switch (sequence_pos) {
        case 1:
            if (sequence[0] == Direction.LEFT) {
                /* Nav back */
                activate_action (action_group_toolbar, "navigation-back");
            } else if (sequence[0] == Direction.RIGHT) {
                /* Nav forward */
                activate_action (action_group_toolbar, "navigation-forward");
            } else if (sequence[0] == Direction.DOWN) {
                /* New tab */
                activate_action (action_group_win, "new-tab");
            }
            break;
        case 2:
            if (sequence[0] == Direction.DOWN && sequence[1] == Direction.RIGHT) {
                /* Close tab */
                activate_action (action_group_tab, "close");
            } else if (sequence[0] == Direction.UP && sequence[1] == Direction.DOWN) {
                /* Reload tab */
                activate_action (action_group_toolbar, "reload");
            }
            break;
        default:
            break;
        }

        reset ();
    }

    private void cancel_cb () {
        reset ();
    }

    public void set_web_view (WebKit.WebView web_view) {
        unset_web_view ();

        this.web_view = web_view;
    }

    public void unset_web_view () {
        web_view = null;
    }
}

}
