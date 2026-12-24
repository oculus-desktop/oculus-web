/* -*- Mode: Vala; tab-width: 2; indent-tabs-mode: nil; c-basic-offset: 2 -*- */
/*
 *  Copyright © 2000, 2001, 2002, 2003, 2004 Marco Pesenti Gritti
 *  Copyright © 2003, 2004, 2005 Christian Persch
 *  Copyright © 2010, 2012 Igalia S.L.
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

public sealed class Lockdown : GLib.Object {
    private const uint LOCKDOWN_FLAG = 1 << 8;

    private struct BindAction {
        unowned string key;
        unowned string action;
    }

    construct {
        C.debug ("[ %s ] EphyLockdown initializing", "ephy-lockdown.vala");

        Ephy.Shell.get_default ().window_added.connect (window_added_cb);
    }

    private static void arbitrary_url_cb (GLib.Settings settings, string key, Ephy.Window window) {
        /* Restore the real web page address when disabling entry */
        if (settings.get_boolean (key)) {
            unowned Ephy.Embed? embed = window.active_child;

            /* embed is null on startup */
            if (embed == null)
                return;

            unowned string address = embed.web_view.get_display_address ();
            window.set_location (address);
            embed.web_view.typed_address = null;
        }
    }

    private static void fullscreen_cb (GLib.Settings settings, string key, Ephy.Window window) {
        if (settings.get_boolean (key))
            window.fullscreen ();
        else
            window.unfullscreen ();
    }

    private static bool sensitive_get_mapping (GLib.Value value, GLib.Variant variant, void* data) {
        unowned GLib.SimpleAction action = (GLib.SimpleAction) data;
        bool active = variant.get_boolean ();

        bool before = action.enabled;
        ephy_action_change_sensitivity_flags (action, LOCKDOWN_FLAG, active);
        bool after = action.enabled;

        /* Set (GAction::enabled) to the value in GSettings _only if_
         * the LOCKDOWN_FLAG had some real effect in the GAction */
        value.set_boolean (before != after ? after : before);

        return true;
    }

    private static void bind_settings_and_actions (GLib.Settings settings, GLib.ActionGroup action_group, BindAction[] actions) {
        foreach (unowned BindAction? binding in actions) {
            unowned GLib.Action? action = ((GLib.ActionMap) action_group).lookup_action (binding.action);
            assert (action != null);

            /* We need a custom get_mapping for 'enabled' properties, see usage of
             * ephy_action_change_sensitivity_flags in ephy-window.vala. */
            GLib.SettingsBindSetMappingShared? no_set_mapping = null;
            settings.bind_with_mapping (binding.key, action, "enabled", GLib.SettingsBindFlags.GET,
                                        sensitive_get_mapping, no_set_mapping, (void*) action, null);
        }
    }

    private void window_added_cb (Gtk.Window gtk_window) {
        if (!(gtk_window is Ephy.Window))
            return;

        unowned Ephy.Window window = (Ephy.Window) gtk_window;
        unowned GLib.Settings settings = Ephy.settings_get (Prefs.EPHY_PREFS_LOCKDOWN_SCHEMA);

        C.signal_connect_object (settings, "changed::" + Prefs.EPHY_PREFS_LOCKDOWN_FULLSCREEN,
                                 (GLib.Callback) fullscreen_cb, window, 0);
        C.signal_connect_object (settings, "changed::" + Prefs.EPHY_PREFS_LOCKDOWN_ARBITRARY_URL,
                                 (GLib.Callback) arbitrary_url_cb, window, 0);

        /* Trigger an initial state on these elements. */
        fullscreen_cb (settings, Prefs.EPHY_PREFS_LOCKDOWN_FULLSCREEN, window);
        arbitrary_url_cb (settings, Prefs.EPHY_PREFS_LOCKDOWN_ARBITRARY_URL, window);

        unowned Ephy.Shell shell = Ephy.Shell.get_default ();
        var mode = shell.mode;

        if (mode != Ephy.EmbedShellMode.APPLICATION) {
            /* These actions do not exist in application mode. */
            BindAction[] app_actions = {
                { Prefs.EPHY_PREFS_LOCKDOWN_FULLSCREEN, "new-window" },
                { Prefs.EPHY_PREFS_LOCKDOWN_FULLSCREEN, "new-incognito" }
            };
            bind_settings_and_actions (settings, shell, app_actions);
        }

        BindAction[] app_mode_app_actions = {
            { Prefs.EPHY_PREFS_LOCKDOWN_HISTORY, "history" }
        };
        bind_settings_and_actions (settings, shell, app_mode_app_actions);

        BindAction[] window_actions = {
            { Prefs.EPHY_PREFS_LOCKDOWN_ARBITRARY_URL, "location" },
            { Prefs.EPHY_PREFS_LOCKDOWN_BOOKMARK_EDITING, "bookmark-page" },
            { Prefs.EPHY_PREFS_LOCKDOWN_FULLSCREEN, "fullscreen" },
            { Prefs.EPHY_PREFS_LOCKDOWN_PRINTING, "print" },
            { Prefs.EPHY_PREFS_LOCKDOWN_SAVE_TO_DISK, "save-as" },
            { Prefs.EPHY_PREFS_LOCKDOWN_SAVE_TO_DISK, "screenshot" }
        };
        bind_settings_and_actions (settings, window.get_action_group ("win"), window_actions);

        BindAction[] toolbar_actions = {
            { Prefs.EPHY_PREFS_LOCKDOWN_HISTORY, "navigation-back" },
            { Prefs.EPHY_PREFS_LOCKDOWN_HISTORY, "navigation-forward" }
        };
        bind_settings_and_actions (settings, window.get_action_group ("toolbar"), toolbar_actions);

        BindAction[] popup_actions = {
            { Prefs.EPHY_PREFS_LOCKDOWN_SAVE_TO_DISK, "download-link-as" },
            { Prefs.EPHY_PREFS_LOCKDOWN_SAVE_TO_DISK, "save-image-as" },
            { Prefs.EPHY_PREFS_LOCKDOWN_BOOKMARK_EDITING, "context-bookmark-page" },
            { Prefs.EPHY_PREFS_LOCKDOWN_FULLSCREEN, "open-link-in-new-window" }
        };
        unowned GLib.ActionGroup popup = window.get_action_group ("popup");
        bind_settings_and_actions (settings, popup, popup_actions);

        unowned GLib.Action action = ((GLib.ActionMap) popup).lookup_action ("set-image-as-background");
        Ephy.settings_get ("org.gnome.desktop.background").bind_writable ("picture-filename", action, "enabled", false);

        if (mode != Ephy.EmbedShellMode.APPLICATION && mode != Ephy.EmbedShellMode.AUTOMATION) {
            settings.bind (Prefs.EPHY_PREFS_LOCKDOWN_ARBITRARY_URL, window.get_location_controller (), "editable",
                           GLib.SettingsBindFlags.GET | GLib.SettingsBindFlags.INVERT_BOOLEAN);
        }
    }
}

}
