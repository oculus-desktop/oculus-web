/* -*- Mode: C; tab-width: 2; indent-tabs-mode: nil; c-basic-offset: 2 -*- */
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

public sealed class DownloadsPaintable : GLib.Object, Gdk.Paintable, DialogsC.SymbolicPaintable {
    private const int SIZE = 16;

    private Gtk.Widget? _widget;
    public Gtk.Widget widget {
        get { return _widget; }
        construct { _widget = value; }
    }

    private double _progress;
    public double progress {
        get { return _progress; }
        set {
            _progress = value;
            invalidate_contents ();
        }
    }

    private Gtk.IconPaintable? arrow_paintable;
    private Gtk.IconPaintable? check_paintable;

    private double check_progress;
    private Adw.TimedAnimation? done_animation;
    private uint timeout_id;

    [CCode (cname = "ephy_downloads_paintable_new_for_widget")]
    private DownloadsPaintable (Gtk.Widget widget) {
        GLib.Object (widget: widget);
    }

    [CCode (cname = "ephy_downloads_paintable_new")]
    public static Gdk.Paintable? create (Gtk.Widget widget) {
        return new DownloadsPaintable (widget);
    }

    private void cache_icons () {
        var theme = Gtk.IconTheme.get_for_display (_widget.get_display ());
        int scale = _widget.get_scale_factor ();
        Gtk.TextDirection direction = _widget.get_direction ();

        arrow_paintable = theme.lookup_icon ("ephy-download-symbolic", null, SIZE, scale, direction,
                                             Gtk.IconLookupFlags.FORCE_SYMBOLIC);
        check_paintable = theme.lookup_icon ("ephy-download-done-symbolic", null, SIZE, scale, direction,
                                             Gtk.IconLookupFlags.FORCE_SYMBOLIC);
    }

    private void scale_factor_changed_cb () {
        cache_icons ();
        invalidate_size ();
    }

    public override void constructed () {
        _widget.notify["scale-factor"].connect (scale_factor_changed_cb);

        cache_icons ();

        base.constructed ();
    }

    public override void dispose () {
        _widget = null;
        arrow_paintable = null;
        check_paintable = null;
        done_animation = null;
        if (timeout_id != 0) {
            GLib.Source.remove (timeout_id);
            timeout_id = 0;
        }

        base.dispose ();
    }

    public int get_intrinsic_width () {
        return SIZE * _widget.get_scale_factor ();
    }

    public int get_intrinsic_height () {
        return SIZE * _widget.get_scale_factor ();
    }

    /* Drawn only as a symbolic icon; this is GTK's own default for the method */
    public void snapshot (Gdk.Snapshot snapshot, double width, double height) {
        GLib.critical ("Paintable of type '%s' does not implement GdkPaintable::snapshot", get_type ().name ());
    }

    public void snapshot_symbolic (Gdk.Snapshot gdk_snapshot, double width, double height,
                                   [CCode (array_length_type = "gsize")] Gdk.RGBA[] colors) {
        unowned Gtk.Snapshot snapshot = (Gtk.Snapshot) gdk_snapshot;
        float half_width = (float) (width / 2.0f);
        float half_height = (float) (height / 2.0f);

        if (check_progress < 1) {
            snapshot.save ();
            snapshot.translate ({ half_width, half_height });
            snapshot.scale ((float) (1.0f - check_progress), (float) (1.0f - check_progress));
            snapshot.translate ({ -half_width, -half_height });
            arrow_paintable.snapshot_symbolic (gdk_snapshot, width, height, colors);
            snapshot.restore ();
        }

        if (check_progress > 0) {
            snapshot.save ();
            snapshot.translate ({ half_width, half_height });
            snapshot.scale ((float) check_progress, (float) check_progress);
            snapshot.translate ({ -half_width, -half_height });
            check_paintable.snapshot_symbolic (gdk_snapshot, width, height, colors);
            snapshot.restore ();
        }

        var bounds = Graphene.Rect ();
        bounds.init (-2, -2, (float) (width + 4), (float) (width + 4));
        Cairo.Context cr = snapshot.append_cairo (bounds);
        double arc_end = _progress * GLib.Math.PI * 2 - GLib.Math.PI / 2;

        cr.translate (width / 2.0, height / 2.0);

        Gdk.cairo_set_source_rgba (cr, colors[0]);
        cr.arc (0, 0, width / 2.0 + 1, -GLib.Math.PI / 2, arc_end);
        cr.stroke ();

        Gdk.RGBA rgba = colors[0];
        rgba.alpha *= 0.25f;
        Gdk.cairo_set_source_rgba (cr, rgba);
        cr.arc (0, 0, width / 2.0 + 1, arc_end, 3.0 * GLib.Math.PI / 2.0);
        cr.stroke ();
    }

    private static void animate_done_cb (double value, void* data) {
        unowned DownloadsPaintable self = (DownloadsPaintable) data;

        self.check_progress = value;
        self.invalidate_contents ();
    }

    private static void animation_timeout_cb (void* data) {
        unowned DownloadsPaintable self = (DownloadsPaintable) data;

        self.done_animation.play ();
        self.timeout_id = 0;
    }

    private void animation_done_done_cb () {
        if (check_progress > 0.5) {
            uint delay = Adw.get_enable_animations (_widget) ? 500 : 1000;

            done_animation.value_from = 1;
            done_animation.value_to = 0;

            timeout_id = DialogsC.timeout_add_once (delay, animation_timeout_cb, this);
        } else {
            done_animation = null;
        }
    }

    public void animate_done () {
        if (done_animation != null)
            return;

        var target = DialogsC.callback_animation_target_new (animate_done_cb, this, null);
        done_animation = new Adw.TimedAnimation (_widget, 0, 1, 500, target);

        done_animation.done.connect (animation_done_done_cb);

        done_animation.easing = Adw.Easing.EASE_IN_OUT_CUBIC;
        done_animation.play ();
    }
}

}
