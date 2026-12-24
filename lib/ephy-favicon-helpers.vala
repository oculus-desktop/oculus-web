/*
 *  Copyright © 2012 Igalia S.L.
 *
 *  This file is part of Epiphany. GPL-3.0-or-later.
 */

namespace Ephy {
    public GLib.Icon? favicon_get_from_texture_scaled (Gdk.Texture? texture, int width, int height) {
        if (texture == null)
            return null;

        /* A size of (0, 0) means the original size of the favicon. */
        if (width == 0 && height == 0)
            return (GLib.Icon) texture;

        if (texture.get_width () == width && texture.get_height () == height)
            return (GLib.Icon) texture;

        var pixbuf = texture_to_pixbuf (texture, true);
        return pixbuf.scale_simple (width, height, Gdk.InterpType.BILINEAR);
    }
}
