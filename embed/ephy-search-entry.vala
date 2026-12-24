/*
 *  Copyright © 2022 Purism SPC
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

public enum FindResult {
    FOUND,
    NOTFOUND,
    FOUNDWRAPPED
}

public sealed class SearchEntry : Gtk.Widget, Gtk.Accessible, EmbedC.DelegatingEditable {
    private Gtk.Text? text_widget;
    private Gtk.Image? search_icon;
    private Gtk.Image? clear_icon;
    private Gtk.Label? matches_label;

    private bool _show_matches;
    private uint _n_matches;
    private uint _current_match;
    private FindResult _find_result = FindResult.FOUND;

    [CCode (notify = false)]
    public string? placeholder_text {
        get { return text_widget.get_placeholder_text (); }
        set {
            if (GLib.strcmp (value, text_widget.get_placeholder_text ()) == 0)
                return;

            text_widget.set_placeholder_text (value);
            notify_property ("placeholder-text");
        }
    }

    [CCode (notify = false)]
    public bool show_matches {
        get { return _show_matches; }
        set {
            if (_show_matches == value)
                return;

            _show_matches = value;
            matches_label.set_visible (value);
            notify_property ("show-matches");
        }
    }

    [CCode (notify = false)]
    public uint n_matches {
        get { return _n_matches; }
        set {
            if (_n_matches == value)
                return;

            _n_matches = value;
            update_matches ();
            notify_property ("n-matches");
        }
    }

    [CCode (notify = false)]
    public uint current_match {
        get { return _current_match; }
        set {
            if (_current_match == value)
                return;

            _current_match = value;
            update_matches ();
            notify_property ("current-match");
        }
    }

    [CCode (notify = false)]
    public FindResult find_result {
        get { return _find_result; }
        set {
            unowned string icon_name;
            unowned string? tooltip;

            if (_find_result == value)
                return;

            _find_result = value;

            switch (value) {
            case FindResult.FOUND:
                icon_name = "edit-find-symbolic";
                tooltip = null;
                break;
            case FindResult.NOTFOUND:
                icon_name = "face-uncertain-symbolic";
                tooltip = _("Text not found");
                break;
            case FindResult.FOUNDWRAPPED:
                icon_name = "view-wrapped-symbolic";
                tooltip = _("Search wrapped back to the top");
                break;
            default:
                assert_not_reached ();
            }

            search_icon.set_from_icon_name (icon_name);
            search_icon.set_tooltip_text (tooltip);

            notify_property ("find-result");
        }
    }

    /* The GtkEditable properties, forwarded to the delegate, which also notifies them. Cast to Gtk.Editable for its
     * methods. */
    [CCode (notify = false)]
    public string text {
        owned get { return editable_delegate ().get_text (); }
        set { editable_delegate ().set_text (value); }
    }

    public int cursor_position {
        get { return editable_delegate ().get_position (); }
    }

    public int selection_bound {
        get {
            int bound;
            editable_delegate ().get ("selection-bound", out bound);
            return bound;
        }
    }

    [CCode (notify = false)]
    public bool editable {
        get { return editable_delegate ().get_editable (); }
        set {
            editable_delegate ().set_editable (value);
            update_property (Gtk.AccessibleProperty.READ_ONLY, !value, -1);
        }
    }

    [CCode (notify = false)]
    public bool enable_undo {
        get { return editable_delegate ().get_enable_undo (); }
        set { editable_delegate ().set_enable_undo (value); }
    }

    [CCode (notify = false)]
    public int width_chars {
        get { return editable_delegate ().get_width_chars (); }
        set { editable_delegate ().set_width_chars (value); }
    }

    [CCode (notify = false)]
    public int max_width_chars {
        get { return editable_delegate ().get_max_width_chars (); }
        set { editable_delegate ().set_max_width_chars (value); }
    }

    [CCode (notify = false)]
    public float xalign {
        get { return editable_delegate ().get_alignment (); }
        set { editable_delegate ().set_alignment (value); }
    }

    public string complete_text {
        owned get {
            string value;
            text_widget.get ("complete-text", out value);
            return value;
        }
    }

    public Gtk.Widget? input_interceptor {
        owned get {
            Gtk.Widget? value;
            text_widget.get ("input-interceptor", out value);
            return value;
        }
        set { text_widget.set ("input-interceptor", value); }
    }

    [Signal (action = true)]
    public signal void next_match ();
    [Signal (action = true)]
    public signal void previous_match ();
    [Signal (action = true)]
    public signal void stop_search ();

    class construct {
        set_css_name ("entry");
        set_layout_manager_type (typeof (Gtk.BoxLayout));
        set_accessible_role (Gtk.AccessibleRole.TEXT_BOX);

        /* The signals do not exist yet when this runs, so they cannot be bound by name */
        add_binding (Gdk.Key.g, Gdk.ModifierType.CONTROL_MASK, next_match_binding, null);
        add_binding (Gdk.Key.g, Gdk.ModifierType.SHIFT_MASK | Gdk.ModifierType.CONTROL_MASK, previous_match_binding, null);
        add_binding (Gdk.Key.Escape, Gdk.ModifierType.NO_MODIFIER_MASK, stop_search_binding, null);

        add_binding (Gdk.Key.Return, Gdk.ModifierType.SHIFT_MASK, previous_match_binding, null);
        add_binding (Gdk.Key.ISO_Enter, Gdk.ModifierType.SHIFT_MASK, previous_match_binding, null);
        add_binding (Gdk.Key.KP_Enter, Gdk.ModifierType.SHIFT_MASK, previous_match_binding, null);
    }

    private static bool next_match_binding (Gtk.Widget widget, GLib.Variant? args) {
        ((SearchEntry) widget).next_match ();
        return true;
    }

    private static bool previous_match_binding (Gtk.Widget widget, GLib.Variant? args) {
        ((SearchEntry) widget).previous_match ();
        return true;
    }

    private static bool stop_search_binding (Gtk.Widget widget, GLib.Variant? args) {
        ((SearchEntry) widget).stop_search ();
        return true;
    }

    public SearchEntry () {
        GLib.Object ();
    }

    construct {
        /* Icon */
        search_icon = (Gtk.Image) GLib.Object.new (typeof (Gtk.Image),
                                                   "accessible-role", Gtk.AccessibleRole.PRESENTATION,
                                                   "icon-name", "edit-find-symbolic");
        search_icon.set_parent (this);

        /* Text */
        text_widget = new Gtk.Text ();
        text_widget.set_hexpand (true);
        text_widget.set_parent (this);
        ((Gtk.Editable) text_widget).changed.connect_after (text_changed_cb);
        text_widget.activate.connect (activate_cb);

        /* Clear */
        clear_icon = (Gtk.Image) GLib.Object.new (typeof (Gtk.Image),
                                                  "accessible-role", Gtk.AccessibleRole.PRESENTATION,
                                                  "icon-name", "edit-clear-symbolic");
        clear_icon.set_visible (false);
        clear_icon.set_parent (this);

        var gesture = new Gtk.GestureClick ();
        /* Capturing nothing: the gesture must not hold itself, or the entry */
        gesture.pressed.connect ((pressed, n_press, x, y) => { pressed.set_state (Gtk.EventSequenceState.CLAIMED); });
        gesture.released.connect (clear_icon_released_cb);
        clear_icon.add_controller (gesture);

        /* Matches */
        matches_label = new Gtk.Label (null);
        matches_label.add_css_class ("dim-label");
        matches_label.add_css_class ("numeric");
        matches_label.set_visible (false);
        matches_label.set_parent (this);

        ((Gtk.Editable) (Gtk.Widget) this).init_delegate ();
        set_hexpand (false);

        update_matches ();
    }

    private unowned Gtk.Editable editable_delegate () {
        return (Gtk.Editable) text_widget;
    }

    public unowned Gtk.Editable? get_delegate () {
        return (Gtk.Editable?) text_widget;
    }

    public bool get_platform_state (Gtk.AccessiblePlatformState state) {
        return ((Gtk.Editable) (Gtk.Widget) this).delegate_get_accessible_platform_state (state);
    }

    private void update_matches () {
        matches_label.set_label ("%u/%u".printf (_current_match, _n_matches));
    }

    private void text_changed_cb (Gtk.Editable editable) {
        unowned string value = editable.get_text ();

        clear_icon.set_visible (value != null && value != "");
    }

    private void clear_icon_released_cb () {
        ((Gtk.Editable) (Gtk.Widget) this).set_text ("");
    }

    private void activate_cb () {
        next_match ();
    }

    public override bool grab_focus () {
        return text_widget.grab_focus ();
    }

    public override void dispose () {
        if (text_widget != null)
            ((Gtk.Editable) (Gtk.Widget) this).finish_delegate ();

        if (search_icon != null) {
            search_icon.unparent ();
            search_icon = null;
        }
        if (text_widget != null) {
            text_widget.unparent ();
            text_widget = null;
        }
        if (clear_icon != null) {
            clear_icon.unparent ();
            clear_icon = null;
        }
        if (matches_label != null) {
            matches_label.unparent ();
            matches_label = null;
        }

        base.dispose ();
    }
}

}
