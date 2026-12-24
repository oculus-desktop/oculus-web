/*
 *  Copyright © 2017 Gabriel Ivascu <gabrielivascu@gnome.org>
 *
 *  This file is part of Epiphany. GPL-3.0-or-later.
 */

namespace Ephy {
    /* The keyring collection to save in: the default one, or a temporary one for a test profile */
    public unowned string? secret_utils_get_collection () {
        if (profile_dir_is_test ()) {
            /* This is a non-persistent collection. */
            return Secret.COLLECTION_SESSION;
        }

        return null;
    }

    /* A new random ID of 12 URL-safe characters, for bookmarks */
    public string secret_utils_get_random_id () {
        const string ALPHABET = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_";
        var id = new GLib.StringBuilder ();

        /* An identifier, not a secret */
        for (int i = 0; i < 12; i++)
            id.append_c (ALPHABET[GLib.Random.int_range (0, ALPHABET.length)]);

        return id.str;
    }
}
