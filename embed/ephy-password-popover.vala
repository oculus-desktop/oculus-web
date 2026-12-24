/*
 *  Copyright © 2026 Epiphany Contributors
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

/* The templates are password-popover-row.blp and password-popover.blp, which name these types */
private class PasswordPopoverRow : Gtk.Button {
    public string username;

    class construct {
        set_template_from_resource ("/com/oculusdesktop/web/gtk/password-popover-row.ui");
        bind_template_child_full ("title_label", false, 0);
        bind_template_child_full ("origin_label", false, 0);
    }

    construct {
        init_template ();
    }

    public PasswordPopoverRow (string username, string? hostname) {
        this.username = username;

        unowned Gtk.Label title_label = (Gtk.Label) get_template_child (typeof (PasswordPopoverRow), "title_label");
        unowned Gtk.Label origin_label = (Gtk.Label) get_template_child (typeof (PasswordPopoverRow), "origin_label");

        title_label.set_text (username);
        if (hostname != null && hostname != "")
            origin_label.set_text (hostname);
        else
            origin_label.set_visible (false);
    }
}

public sealed class PasswordPopover : Gtk.Popover {
    private const string POPOVER_DATA_KEY = "ephy-password-popover";

    private static void* quality_settings;

    private unowned Gtk.Stack stack;
    private unowned Gtk.Box users_box;
    private unowned Gtk.Label password_label;

    private unowned Ephy.WebView? view;
    private uint64 frame_id;
    private string? password;

    class construct {
        set_template_from_resource ("/com/oculusdesktop/web/gtk/password-popover.ui");

        bind_template_child_full ("stack", false, 0);
        bind_template_child_full ("users_box", false, 0);
        bind_template_child_full ("password_label", false, 0);

        bind_template_callback_full ("on_popover_closed", (GLib.Callback) on_popover_closed);
        bind_template_callback_full ("on_manage_passwords_clicked", (GLib.Callback) on_manage_passwords_clicked);
        bind_template_callback_full ("on_generate_accept_clicked", (GLib.Callback) on_generate_accept_clicked);
        bind_template_callback_full ("on_generate_refresh_clicked", (GLib.Callback) on_generate_refresh_clicked);
    }

    construct {
        init_template ();

        stack = (Gtk.Stack) get_template_child (typeof (PasswordPopover), "stack");
        users_box = (Gtk.Box) get_template_child (typeof (PasswordPopover), "users_box");
        password_label = (Gtk.Label) get_template_child (typeof (PasswordPopover), "password_label");
    }

    private static string? generate_secure_password () {
        string? result;

        if (quality_settings == null)
            quality_settings = PWQuality.default_settings ();

        /* 128 is bits of entropy. See https://security.stackexchange.com/a/257535 */
        int ret = PWQuality.generate (quality_settings, 128, out result);
        if (ret < 0) {
            C.warning ("Failed to generate secure random password: %s",
                       PWQuality.strerror (null, 0, ret, null));
            return null;
        }

        return result;
    }

    private static void on_popover_closed (PasswordPopover self) {
        if (self.view != null && self.view.get_data<void*> (POPOVER_DATA_KEY) == (void*) self)
            self.view.set_data<void*> (POPOVER_DATA_KEY, null);

        self.view = null;

        if (self.get_parent () != null)
            self.unparent ();
    }

    private void on_view_destroy () {
        view = null;

        if (get_parent () != null)
            unparent ();
    }

    private void on_user_row_clicked (Gtk.Button row) {
        unowned Ephy.WebView? web_view = view;
        uint64 frame = frame_id;
        string username = ((PasswordPopoverRow) row).username;

        popdown ();
        if (web_view != null)
            web_view.select_password_user (frame, username);
    }

    private static void on_manage_passwords_clicked (PasswordPopover self) {
        unowned Ephy.WebView? web_view = self.view;

        if (web_view == null)
            return;

        dismiss (web_view);
        web_view.activate_action_variant ("win.passwords", null);
    }

    private static void on_generate_accept_clicked (PasswordPopover self) {
        unowned Ephy.WebView? web_view = self.view;
        uint64 frame = self.frame_id;
        string? accepted = self.password;

        self.popdown ();
        if (web_view != null && accepted != null)
            web_view.fill_generated_password (frame, accepted);
    }

    private static void on_generate_refresh_clicked (PasswordPopover self) {
        var new_password = generate_secure_password ();

        if (new_password == null)
            return;

        self.password = (owned) new_password;
        self.password_label.set_text (self.password);
    }

    public static void dismiss (Ephy.WebView view) {
        unowned Gtk.Popover? existing = (Gtk.Popover?) view.get_data<void*> (POPOVER_DATA_KEY);
        if (existing == null)
            return;

        Gtk.Popover popover = existing;
        view.set_data<void*> (POPOVER_DATA_KEY, null);
        popover.popdown ();
        if (popover.get_parent () != null)
            popover.unparent ();
    }

    private static PasswordPopover create_for_view (Ephy.WebView view, uint64 frame_id,
                                                    int element_x, int element_y,
                                                    int element_width, int element_height) {
        dismiss (view);

        var popover = (PasswordPopover) GLib.Object.new (typeof (PasswordPopover));
        popover.view = view;
        popover.frame_id = frame_id;

        popover.set_pointing_to ({ int.max (0, element_x), int.max (0, element_y),
                                   int.max (1, element_width), int.max (1, element_height) });

        popover.set_parent (view);
        view.set_data<void*> (POPOVER_DATA_KEY, (void*) popover);

        view.destroy.connect (popover.on_view_destroy);

        return popover;
    }

    public static void show_users (Ephy.WebView view,
                                   uint64 frame_id,
                                   string? origin,
                                   [CCode (array_length = false, array_null_terminated = true, type = "const char * const *")] string[]? usernames,
                                   string? selected_username,
                                   int element_x,
                                   int element_y,
                                   int element_width,
                                   int element_height) {
        GLib.Uri? uri = null;
        unowned string? hostname = null;

        if (!view.get_mapped ())
            return;

        if (usernames == null || usernames[0] == null)
            return;

        if (origin != null) {
            try {
                uri = GLib.Uri.parse (origin, GLib.UriFlags.NONE);
                hostname = uri.get_host ();
            } catch (GLib.UriError e) {
            }
        }
        if (hostname == null || hostname == "")
            hostname = origin;

        var popover = create_for_view (view, frame_id, element_x, element_y, element_width, element_height);
        popover.stack.set_visible_child_name ("users");

        for (int i = 0; usernames[i] != null; i++) {
            var row = new PasswordPopoverRow (usernames[i], hostname);
            row.clicked.connect (popover.on_user_row_clicked);
            popover.users_box.append (row);

            if (selected_username != null && usernames[i] == selected_username)
                popover.set_default_widget (row);
        }

        popover.popup ();
    }

    public static void show_generate (Ephy.WebView view,
                                      uint64 frame_id,
                                      int element_x,
                                      int element_y,
                                      int element_width,
                                      int element_height) {
        if (!view.get_mapped ())
            return;

        var generated = generate_secure_password ();
        if (generated == null)
            return;

        var popover = create_for_view (view, frame_id, element_x, element_y, element_width, element_height);
        popover.password = (owned) generated;

        popover.password_label.set_text (popover.password);
        popover.stack.set_visible_child_name ("generate");

        popover.popup ();
    }
}

}
