/*
 *  Copyright © 2025 Jan-Michael Brummer <jan.brummer@tabos.org>
 *
 *  This file is part of Epiphany. GPL-3.0-or-later.
 */

namespace Ephy {
    public sealed class PageMenuButton : Adw.Bin {
        private unowned Gtk.MenuButton menu_button;

        class construct {
            set_template_from_resource ("/com/oculusdesktop/web/gtk/page-menu-button.ui");

            bind_template_child_full ("menu_button", false, 0);
            bind_template_child_full ("page_menu", false, 0);
            bind_template_child_full ("page_menu_popover", false, 0);
        }

        construct {
            unowned Ephy.EmbedShell embed_shell = Ephy.EmbedShell.get_default ();

            init_template ();

            menu_button = (Gtk.MenuButton) get_template_child (typeof (PageMenuButton), "menu_button");
            var page_menu = (GLib.Menu) get_template_child (typeof (PageMenuButton), "page_menu");
            var page_menu_popover = (Gtk.Popover) get_template_child (typeof (PageMenuButton), "page_menu_popover");

            if (embed_shell.mode == Ephy.EmbedShellMode.APPLICATION) {
                toolbar_remove_menu_item (page_menu, "app.new-incognito");
                toolbar_remove_menu_item (page_menu, "app.reopen-closed-tab");
                toolbar_remove_menu_item (page_menu, "win.save-as-application");
                toolbar_remove_menu_item (page_menu, "win.open-application-manager");
                toolbar_remove_menu_item (page_menu, "win.encoding");
                toolbar_remove_menu_item (page_menu, "app.shortcuts");
                toolbar_remove_menu_item (page_menu, "import-export");
                toolbar_remove_menu_item (page_menu, "webapps");
            } else {
                toolbar_remove_menu_item (page_menu, "app.run-in-background");
                toolbar_remove_menu_item (page_menu, "app.quit");
            }

            if (!Ephy.can_install_web_apps ()) {
                toolbar_remove_menu_item (page_menu, "win.save-as-application");
                toolbar_remove_menu_item (page_menu, "win.open-application-manager");
            }

            if (is_desktop_pantheon ()) {
                menu_button.set_icon_name ("open-menu");
                menu_button.add_css_class ("toolbar-button");
            }

            menu_button.set_popover (page_menu_popover);
        }

        public void popup () {
            menu_button.popup ();
        }

        public void popdown () {
            menu_button.popdown ();
        }
    }
}
