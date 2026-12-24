/*
 *  Copyright © 2019 Purism SPC
 *  Copyright © 2021 Alexander Mikhaylenko <alexm@gnome.org>
 *
 *  This file is part of Epiphany. GPL-3.0-or-later.
 */

namespace Ephy {
    /* A toolbar view whose bars hide themselves in fullscreen */
    public sealed class FullscreenBox : Adw.Bin, Gtk.Buildable {
        private const int FULLSCREEN_HIDE_DELAY = 300;
        private const int SHOW_HEADERBAR_DISTANCE_PX = 5;

        private static void* parent_root;
        private static void* parent_unroot;

        private unowned Adw.ToolbarView toolbar_view;

        private bool _fullscreen;
        private bool _autohide = true;

        private uint timeout_id;

        private unowned Gtk.Widget? last_focus;
        private double last_y;
        private bool is_touch;

        private GLib.List<unowned Gtk.Widget> headers;

        [CCode (notify = false)]
        public bool fullscreen {
            get {
                return _fullscreen;
            }
            set {
                if (value == _fullscreen)
                    return;

                _fullscreen = value;

                if (!_autohide)
                    return;

                toolbar_view.set_extend_content_to_top_edge (value);

                if (value)
                    update (false);
                else
                    show_ui ();

                notify_property ("fullscreen");
            }
        }

        [CCode (notify = false)]
        public bool autohide {
            get {
                return _autohide;
            }
            set {
                if (value == _autohide)
                    return;

                _autohide = value;

                if (!_fullscreen)
                    return;

                if (value)
                    hide_ui ();
                else
                    show_ui ();

                notify_property ("autohide");
            }
        }

        public bool revealed {
            get {
                return toolbar_view.get_reveal_top_bars ();
            }
        }

        class construct {
            set_template_from_resource ("/com/oculusdesktop/web/gtk/fullscreen-box.ui");

            bind_template_child_full ("toolbar_view", false, 0);

            bind_template_callback_full ("notify_reveal_cb", (GLib.Callback) notify_reveal_cb);
            bind_template_callback_full ("enter_cb", (GLib.Callback) enter_cb);
            bind_template_callback_full ("motion_cb", (GLib.Callback) motion_cb);
            bind_template_callback_full ("press_cb", (GLib.Callback) press_cb);

            set_css_name ("fullscreenbox");
            set_layout_manager_type (typeof (Gtk.BinLayout));
        }

        static construct {
            unowned ToolbarC.WidgetClass* widget_class = (ToolbarC.WidgetClass*) ToolbarC.class_being_initialised;

            parent_root = widget_class->root;
            parent_unroot = widget_class->unroot;
            widget_class->root = (void*) root_cb;
            widget_class->unroot = (void*) unroot_cb;
        }

        construct {
            init_template ();

            toolbar_view = (Adw.ToolbarView) get_template_child (typeof (FullscreenBox), "toolbar_view");
        }

        public override void dispose () {
            headers = null;

            base.dispose ();
        }

        private static void root_cb (Gtk.Widget widget) {
            ((GLib.DestroyNotify) parent_root) (widget);
            ((FullscreenBox) widget).rooted ();
        }

        private static void unroot_cb (Gtk.Widget widget) {
            ((FullscreenBox) widget).unrooting ();
            ((GLib.DestroyNotify) parent_unroot) (widget);
        }

        private void rooted () {

            unowned Gtk.Root? root = get_root ();

            if (root != null && root is Gtk.Window) {
                unowned Gtk.Window window = (Gtk.Window) root;

                window.notify["focus-widget"].connect (notify_focus_cb);

                set_focus_widget (window.get_focus ());
            } else {
                set_focus_widget (null);
            }
        }

        private void unrooting () {
            unowned Gtk.Root? root = get_root ();

            if (root != null && root is Gtk.Window)
                ((Gtk.Window) root).notify["focus-widget"].disconnect (notify_focus_cb);

            set_focus_widget (null);
        }

        /* "top" and "bottom" children are bars of the toolbar view, other widgets its content */
        public void add_child (Gtk.Builder builder, GLib.Object child, string? type) {
            unowned Gtk.Widget? widget = child as Gtk.Widget;

            if (widget == null) {
                /* What GtkWidget does for the other children it knows */
                if (child is Gtk.EventController)
                    add_controller ((Gtk.EventController) child);
                else
                    GLib.critical ("Cannot add a %s to EphyFullscreenBox", child.get_type ().name ());
                return;
            }

            if (type == "top") {
                toolbar_view.add_top_bar (widget);
                headers.prepend (widget);
            } else if (type == "bottom") {
                toolbar_view.add_bottom_bar (widget);
            } else {
                toolbar_view.set_content (widget);
            }
        }

        private void clear_timeout () {
            if (timeout_id != 0) {
                GLib.Source.remove (timeout_id);
                timeout_id = 0;
            }
        }

        private void show_ui () {
            clear_timeout ();

            toolbar_view.set_reveal_top_bars (true);
            toolbar_view.set_reveal_bottom_bars (true);
        }

        private void hide_ui () {
            clear_timeout ();

            if (!_fullscreen)
                return;

            toolbar_view.set_reveal_top_bars (false);
            toolbar_view.set_reveal_bottom_bars (false);

            toolbar_view.grab_focus ();
        }

        private static void hide_timeout_cb (void* data) {
            unowned FullscreenBox self = (FullscreenBox) data;

            self.timeout_id = 0;

            self.hide_ui ();
        }

        private void start_hide_timeout () {
            if (!toolbar_view.get_reveal_top_bars ())
                return;

            if (timeout_id != 0)
                return;

            timeout_id = ToolbarC.timeout_add_once (FULLSCREEN_HIDE_DELAY, hide_timeout_cb, this);
        }

        private static bool is_descendant_of (Gtk.Widget? widget, Gtk.Widget target) {
            unowned Gtk.Widget? parent = widget;

            while (parent != null && parent != target)
                parent = parent.get_parent ();

            return parent == target;
        }

        private double get_titlebar_area_height () {
            double height = toolbar_view.get_top_bar_height ();

            return double.max (height, SHOW_HEADERBAR_DISTANCE_PX);
        }

        private bool is_focusing_titlebar () {
            foreach (unowned Gtk.Widget header in headers) {
                if (is_descendant_of (last_focus, header))
                    return true;
            }

            return false;
        }

        private void update (bool hide_immediately) {
            if (!_autohide || !_fullscreen)
                return;

            if (!is_touch && last_y <= get_titlebar_area_height ()) {
                show_ui ();
                return;
            }

            if (last_focus != null && is_focusing_titlebar ())
                show_ui ();
            else if (hide_immediately)
                hide_ui ();
            else
                start_hide_timeout ();
        }

        private void motion (double y) {
            is_touch = false;
            last_y = y;

            update (true);
        }

        private static void motion_cb (FullscreenBox self, double x, double y) {
            self.motion (y);
        }

        private static void enter_cb (FullscreenBox self, double x, double y) {
            self.motion (y);
        }

        private static void press_cb (Gtk.GestureClick gesture, int n_press, double x, double y, FullscreenBox self) {
            gesture.set_state (Gtk.EventSequenceState.DENIED);

            self.is_touch = true;

            if (y > self.get_titlebar_area_height ())
                self.update (true);
        }

        private void set_focus_widget (Gtk.Widget? widget) {
            last_focus = widget;

            update (true);
        }

        private void notify_focus_cb (GLib.Object root, GLib.ParamSpec pspec) {
            set_focus_widget (((Gtk.Root) root).get_focus ());
        }

        private static void notify_reveal_cb (FullscreenBox self) {
            self.notify_property ("revealed");
        }
    }
}
