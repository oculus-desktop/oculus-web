/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * SPDX-FileCopyrightText: 2026 Oculus Desktop
 *
 * For looking at the browser's screens off-screen (nothing happens unless OCULUS_SHOT is set). The value is
 * <file.png>[;<action>[;<seconds>[;<question>]]]: after the window shows, run the action (such as app.preferences or
 * win.toggle-ask), wait, save every window of the application as a picture (the other windows as <file>-2.png and so
 * on), and quit. A question is put to the Ask pane first. Used by the screenshot scripts in the build tooling.
 */
namespace Oculus {

public class Shots : Object {
    public static void maybe_start (Gtk.Window window, Marble.AskPanel? panel) {
        var spec = Environment.get_variable ("OCULUS_SHOT");
        if (spec == null) {
            return;
        }
        var parts = spec.split (";");
        var file = parts[0];
        var action = parts.length > 1 ? parts[1] : "";
        var seconds = parts.length > 2 && parts[2] != "" ? int.parse (parts[2]) : 8;
        var question = parts.length > 3 ? parts[3] : "";

        // The page and the window have to settle first
        Timeout.add_seconds (4, () => {
            if (action != "") {
                window.activate_action (action, null);
            }
            if (question != "" && panel != null) {
                Timeout.add_seconds (6, () => {
                    panel.ask (question, true, null, false);
                    return Source.REMOVE;
                });
            }
            return Source.REMOVE;
        });

        Timeout.add_seconds (4 + seconds, () => {
            var n = 0;
            var toplevels = Gtk.Window.list_toplevels ();
            for (unowned var l = toplevels; l != null; l = l.next) {
                var top = (Gtk.Window) l.data;
                if (!top.visible) {
                    continue;
                }
                var path = n == 0 ? file : file.replace (".png", "-%d.png".printf (n + 1));
                save (top, path);
                n++;
            }
            // As Ctrl+Q does: the browser does not shut down while it has windows, so they are closed first
            GLib.Application.get_default ().activate_action ("quit", null);
            return Source.REMOVE;
        });
    }

    private static void save (Gtk.Window window, string path) {
        var paintable = new Gtk.WidgetPaintable (window);
        var snapshot = new Gtk.Snapshot ();
        paintable.snapshot (snapshot, paintable.get_intrinsic_width (), paintable.get_intrinsic_height ());
        var node = snapshot.free_to_node ();
        var renderer = window.get_native ().get_renderer ();
        if (node != null && renderer != null) {
            renderer.render_texture (node, null).save_to_png (path);
            print ("saved %s\n", path);
        }
    }
}

}
