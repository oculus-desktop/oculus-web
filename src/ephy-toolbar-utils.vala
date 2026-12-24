/*
 *  Copyright © 2025 Jan-Michael Brummer <jan.brummer@tabos.org>
 *
 *  This file is part of Epiphany. GPL-3.0-or-later.
 */

namespace Ephy {
    /* Removes the first item with this action (or "ephy-submenu-id") from menu or one of its sections */
    private bool toolbar_remove_menu_item (GLib.Menu menu, string action_name) {
        int n = menu.get_n_items ();

        for (int i = 0; i < n; i++) {
            string? item_action = null;
            string? submenu_id = null;

            menu.get_item_attribute (i, GLib.Menu.ATTRIBUTE_ACTION, "s", out item_action);

            if (action_name == item_action) {
                menu.remove (i);
                return true;
            }

            /* FIXME: this isn't particularly great. Maybe we should have custom
             * attributes for everything like show-in-app-mode etc? */
            menu.get_item_attribute (i, "ephy-submenu-id", "s", out submenu_id);

            if (action_name == submenu_id) {
                menu.remove (i);
                return true;
            }

            var section = menu.get_item_link (i, GLib.Menu.LINK_SECTION) as GLib.Menu;
            if (section == null)
                continue;

            if (toolbar_remove_menu_item (section, action_name))
                return true;
        }

        return false;
    }
}
