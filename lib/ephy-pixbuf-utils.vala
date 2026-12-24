/*
 * Copyright (C) 1999 Michael Zucchi
 *
 * Authors: Michael Zucchi <zucchi@zedzone.mmc.com.au>
 *          Cody Russell <bratsche@dfw.net>
 *          Federico Mena-Quintero <federico@gimp.org>
 *
 * This file is free software; LGPL-2.0-or-later.
 */

/* The surface conversion is copied from gtk/gdk/deprecated/gdk-pixbuf.c.
 *
 * FIXME: We should stop using GdkPixbuf in Epiphany. It should be possible to
 * replace it with cairo_surface_t.
 */

namespace Ephy {
    private Cairo.Format cairo_format_for_content (Cairo.Content content) {
        switch (content) {
        case Cairo.Content.COLOR:
            return Cairo.Format.RGB24;
        case Cairo.Content.ALPHA:
            return Cairo.Format.A8;
        default:
            return Cairo.Format.ARGB32;
        }
    }

    private Cairo.Surface cairo_surface_coerce_to_image (Cairo.Surface surface, Cairo.Content content,
                                                         int src_x, int src_y, int width, int height) {
        var copy = new Cairo.ImageSurface (cairo_format_for_content (content), width, height);

        var cr = new Cairo.Context (copy);
        cr.set_operator (Cairo.Operator.SOURCE);
        cr.set_source_surface (surface, -src_x, -src_y);
        cr.paint ();

        return copy;
    }

    private void convert_alpha (uint8* dest_data, int dest_stride, uint8* src_data, int src_stride,
                                int src_x, int src_y, int width, int height) {
        src_data += src_stride * src_y + src_x * 4;

        for (int y = 0; y < height; y++) {
            uint32* src = (uint32*) src_data;

            for (int x = 0; x < width; x++) {
                uint alpha = src[x] >> 24;

                if (alpha == 0) {
                    dest_data[x * 4 + 0] = 0;
                    dest_data[x * 4 + 1] = 0;
                    dest_data[x * 4 + 2] = 0;
                } else {
                    dest_data[x * 4 + 0] = (uint8) ((((src[x] & 0xff0000) >> 16) * 255 + alpha / 2) / alpha);
                    dest_data[x * 4 + 1] = (uint8) ((((src[x] & 0x00ff00) >> 8) * 255 + alpha / 2) / alpha);
                    dest_data[x * 4 + 2] = (uint8) ((((src[x] & 0x0000ff) >> 0) * 255 + alpha / 2) / alpha);
                }
                dest_data[x * 4 + 3] = (uint8) alpha;
            }

            src_data += src_stride;
            dest_data += dest_stride;
        }
    }

    private void convert_no_alpha (uint8* dest_data, int dest_stride, uint8* src_data, int src_stride,
                                   int src_x, int src_y, int width, int height) {
        src_data += src_stride * src_y + src_x * 4;

        for (int y = 0; y < height; y++) {
            uint32* src = (uint32*) src_data;

            for (int x = 0; x < width; x++) {
                dest_data[x * 3 + 0] = (uint8) (src[x] >> 16);
                dest_data[x * 3 + 1] = (uint8) (src[x] >> 8);
                dest_data[x * 3 + 2] = (uint8) src[x];
            }

            src_data += src_stride;
            dest_data += dest_stride;
        }
    }

    public Gdk.Pixbuf? get_pixbuf_from_surface (Cairo.Surface surface, int src_x, int src_y, int width, int height) {
        /* General sanity checks */
        return_val_if_fail (width > 0 && height > 0, null);

        Cairo.Content content = (Cairo.Content) (C.surface_get_content (surface) | Cairo.Content.COLOR);
        var dest = new Gdk.Pixbuf (Gdk.Colorspace.RGB,
                                   (content & Cairo.Content.ALPHA) != 0,
                                   8, width, height);

        Cairo.Surface image;
        if (surface.get_type () == Cairo.SurfaceType.IMAGE &&
            ((Cairo.ImageSurface) surface).get_format () == cairo_format_for_content (content)) {
            image = surface;
        } else {
            image = cairo_surface_coerce_to_image (surface, content, src_x, src_y, width, height);
            src_x = 0;
            src_y = 0;
        }
        image.flush ();
        if (image.status () != Cairo.Status.SUCCESS || dest == null)
            return null;

        unowned Cairo.ImageSurface image_surface = (Cairo.ImageSurface) image;
        if (dest.get_has_alpha ()) {
            convert_alpha ((uint8*) dest.get_pixels (), dest.get_rowstride (),
                           (uint8*) image_surface.get_data (), image_surface.get_stride (),
                           src_x, src_y, width, height);
        } else {
            convert_no_alpha ((uint8*) dest.get_pixels (), dest.get_rowstride (),
                              (uint8*) image_surface.get_data (), image_surface.get_stride (),
                              src_x, src_y, width, height);
        }

        return dest;
    }

    public Gdk.Texture texture_new_for_pixbuf (Gdk.Pixbuf pixbuf) {
        var bytes = C.bytes_new_with_free_func (pixbuf.get_pixels (),
                                                pixbuf.get_height () * (size_t) pixbuf.get_rowstride (),
                                                C.object_unref,
                                                pixbuf.ref ());
        return new Gdk.MemoryTexture (pixbuf.get_width (),
                                      pixbuf.get_height (),
                                      pixbuf.get_has_alpha () ? Gdk.MemoryFormat.R8G8B8A8 : Gdk.MemoryFormat.R8G8B8,
                                      bytes,
                                      pixbuf.get_rowstride ());
    }

    private void pixbuf_texture_unref (uint8* pixels, void* bytes) {
        C.bytes_unref (bytes);
    }

    public Gdk.Pixbuf texture_to_pixbuf (Gdk.Texture texture, bool has_alpha) {
        var downloader = new Gdk.TextureDownloader (texture);
        downloader.set_format (has_alpha ? Gdk.MemoryFormat.R8G8B8A8 : Gdk.MemoryFormat.R8G8B8);

        size_t stride;
        void* bytes = C.texture_downloader_download_bytes (downloader, out stride);

        return C.pixbuf_new_from_data (C.bytes_get_data (bytes, null),
                                       Gdk.Colorspace.RGB,
                                       has_alpha,
                                       8,
                                       texture.get_width (),
                                       texture.get_height (),
                                       (int) stride,
                                       pixbuf_texture_unref,
                                       bytes); /* transfer ownership of bytes */
    }
}
