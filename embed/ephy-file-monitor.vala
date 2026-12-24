/*
 *  Copyright © 2012 Igalia S.L.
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

public sealed class Ephy.FileMonitor : GLib.Object {
    private const uint RELOAD_DELAY = 250; /* ms */
    private const uint RELOAD_DELAY_MAX_TICKS = 40; /* RELOAD_DELAY * RELOAD_DELAY_MAX_TICKS = 10 s */

    private GLib.FileMonitor? monitor;
    private bool monitor_directory;
    private uint reload_scheduled_id;
    private uint reload_delay_ticks;

    /* Unowned: the view owns the monitor */
    public unowned Ephy.WebView view { get; construct; }

    public FileMonitor (Ephy.WebView view) {
        GLib.Object (view: view);
    }

    private void cancel () {
        if (monitor != null) {
            C.debug ("[ ephy-file-monitor.vala ] Cancelling file monitor");

            monitor.cancel ();
            monitor = null;
        }

        if (reload_scheduled_id != 0) {
            C.debug ("[ ephy-file-monitor.vala ] Cancelling scheduled reload");

            GLib.Source.remove (reload_scheduled_id);
            reload_scheduled_id = 0;
        }

        reload_delay_ticks = 0;
    }

    private static bool reload_cb (void* data) {
        unowned FileMonitor self = (FileMonitor) data;

        if (self.reload_delay_ticks > 0) {
            self.reload_delay_ticks--;

            /* Run again. */
            return GLib.Source.CONTINUE;
        }

        if (self.view.ephy_is_loading ()) {
            /* Wait a bit to reload if we're still loading! */
            self.reload_delay_ticks = RELOAD_DELAY_MAX_TICKS / 2;

            /* Run again. */
            return GLib.Source.CONTINUE;
        }

        self.reload_scheduled_id = 0;

        C.debug ("[ ephy-file-monitor.vala ] Reloading file '%s'", self.view.get_address ());
        self.view.reload ();

        /* Don't run again. */
        return GLib.Source.REMOVE;
    }

    private void changed_cb (GLib.File file, GLib.File? other_file, GLib.FileMonitorEvent event_type) {
        bool should_reload;

        switch (event_type) {
        /* These events will always trigger a reload: */
        case GLib.FileMonitorEvent.CHANGED:
        case GLib.FileMonitorEvent.CREATED:
            should_reload = true;
            break;

        /* These events will only trigger a reload for directories: */
        case GLib.FileMonitorEvent.DELETED:
        case GLib.FileMonitorEvent.ATTRIBUTE_CHANGED:
            should_reload = monitor_directory;
            break;

        /* These events will never be sent: */
        case GLib.FileMonitorEvent.MOVED:
        case GLib.FileMonitorEvent.RENAMED:
        case GLib.FileMonitorEvent.MOVED_IN:
        case GLib.FileMonitorEvent.MOVED_OUT:
            assert_not_reached ();

        /* These events don't trigger a reload: */
        default:
            should_reload = false;
            break;
        }

        if (should_reload) {
            /* We make a lot of assumptions here, but basically we know that we just have to reload, by
             * construction. Delay the reload a little bit so we don't endlessly reload while a file is written. */
            if (reload_delay_ticks == 0) {
                reload_delay_ticks = 1;
            } else {
                /* Exponential backoff. */
                reload_delay_ticks = uint.min (reload_delay_ticks * 2, RELOAD_DELAY_MAX_TICKS);
            }

            if (reload_scheduled_id == 0) {
                reload_scheduled_id = EmbedC.timeout_add (RELOAD_DELAY, reload_cb, this);
                GLib.Source.set_name_by_id (reload_scheduled_id, "[oculus-web] file_monitor");
            }
        }
    }

    public void update_location (string address) {
        cancel ();

        if (!address.has_prefix ("file://"))
            return;

        /* strip off anchors */
        int anchor = address.index_of_char ('#');
        string url = anchor >= 0 ? address.substring (0, anchor) : address;

        var file = GLib.File.new_for_uri (url);
        GLib.FileType file_type;
        try {
            file_type = file.query_info (GLib.FileAttribute.STANDARD_TYPE, GLib.FileQueryInfoFlags.NONE).get_file_type ();
        } catch (GLib.Error e) {
            return;
        }

        try {
            if (file_type == GLib.FileType.DIRECTORY) {
                monitor = file.monitor_directory (GLib.FileMonitorFlags.NONE);
                monitor.changed.connect (changed_cb);
                monitor_directory = true;
                C.debug ("[ ephy-file-monitor.vala ] Installed monitor for directory '%s'", url);
            } else if (file_type == GLib.FileType.REGULAR) {
                monitor = file.monitor_file (GLib.FileMonitorFlags.NONE);
                monitor.changed.connect (changed_cb);
                monitor_directory = false;
                C.debug ("[ ephy-file-monitor.vala ] Installed monitor for file '%s'", url);
            }
        } catch (GLib.Error e) {
            monitor = null;
        }
    }

    public override void dispose () {
        cancel ();

        base.dispose ();
    }
}
