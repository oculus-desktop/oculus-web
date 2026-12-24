/*
 *  Copyright © 2003 Marco Pesenti Gritti
 *  Copyright © 2003, 2004 Christian Persch
 *  Copyright © 2017 Igalia S.L.
 *
 *  This file is part of Epiphany. GPL-3.0-or-later.
 */

namespace Ephy {
    private const string[] webpage_types = {
        "text/html",
        "application/xhtml+xml",
        "text/xml",
        "message/rfc822",        /* MHTML */
        "multipart/related",     /* MHTML */
        "application/x-mimearchive"  /* MHTML */
    };

    private const string[] image_types = {
        "image/png",
        "image/jpeg",
        "image/gif",
        "image/webp",
        "image/avif"
    };

    public void file_dialog_add_filters (Gtk.FileDialog dialog) {
        var filters = new GLib.ListStore (typeof (Gtk.FileFilter));

        var supported_filter = new Gtk.FileFilter ();
        supported_filter.set_filter_name (_("All supported types"));
        filters.append (supported_filter);

        var webpages_filter = new Gtk.FileFilter ();
        webpages_filter.set_filter_name (_("Web pages"));
        filters.append (webpages_filter);

        var images_filter = new Gtk.FileFilter ();
        images_filter.set_filter_name (_("Images"));
        filters.append (images_filter);

        var all_filter = new Gtk.FileFilter ();
        all_filter.set_filter_name (_("All files"));
        all_filter.add_pattern ("*");
        filters.append (all_filter);

        foreach (unowned string type in webpage_types) {
            supported_filter.add_mime_type (type);
            webpages_filter.add_mime_type (type);
        }

        foreach (unowned string type in image_types) {
            supported_filter.add_mime_type (type);
            images_filter.add_mime_type (type);
        }

        dialog.set_filters (filters);
        dialog.set_default_filter (supported_filter);
    }
}
