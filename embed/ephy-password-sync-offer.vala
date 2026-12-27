/*
 *  This file is part of Oculus Web. GPL-3.0-or-later.
 */

namespace Ephy {
    /* A password was saved or used in @window: a good moment to offer keeping it in Mauborgne too. The keyring service
     * decides whether anything is shown. Never from a private window. */
    public async void offer_password_sync (Gtk.Window? window) {
        unowned Ephy.EmbedShell shell = Ephy.EmbedShell.get_default ();
        unowned Ephy.CloudSync? cloud = shell.get_cloud_sync ();
        if (cloud == null || window == null || !shell.should_remember_passwords ())
            return;

        var parent_window = yield Ephy.Passkeys.window_handle (window);
        yield cloud.offer (parent_window);
    }
}
