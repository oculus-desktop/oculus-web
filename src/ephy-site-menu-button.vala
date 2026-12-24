/*
 *  Copyright © 2025 Jan-Michael Brummer <jan.brummer@tabos.org>
 *
 *  This file is part of Epiphany. GPL-3.0-or-later.
 */

namespace Ephy {
    public sealed class SiteMenuButton : Gtk.Button {
        private const int ANIMATION_DELAY = 1500;

        private unowned GLib.Menu menu_model;
        private unowned GLib.Menu items_section;
        private unowned Gtk.PopoverMenu popover_menu;
        private unowned Gtk.Label zoom_level;
        private unowned Gtk.Svg svg;

        private string? description;

        private uint timeout_id;
        private bool do_animation;
        private bool animating;
        private int[] queued_states = {};

        class construct {
            set_template_from_resource ("/com/oculusdesktop/web/gtk/site-menu-button.ui");

            bind_template_child_full ("menu_model", false, 0);
            bind_template_child_full ("items_section", false, 0);
            bind_template_child_full ("popover_menu", false, 0);
            bind_template_child_full ("zoom_level", false, 0);
            bind_template_child_full ("svg", false, 0);

            bind_template_callback_full ("on_clicked", (GLib.Callback) on_clicked);
        }

        construct {
            unowned Ephy.EmbedShell embed_shell = Ephy.EmbedShell.get_default ();
            unowned Ephy.Shell? shell = Ephy.Shell.get_default ();

            init_template ();

            menu_model = (GLib.Menu) get_template_child (typeof (SiteMenuButton), "menu_model");
            items_section = (GLib.Menu) get_template_child (typeof (SiteMenuButton), "items_section");
            popover_menu = (Gtk.PopoverMenu) get_template_child (typeof (SiteMenuButton), "popover_menu");
            zoom_level = (Gtk.Label) get_template_child (typeof (SiteMenuButton), "zoom_level");
            svg = (Gtk.Svg) get_template_child (typeof (SiteMenuButton), "svg");

            menu_model.append_section (null, items_section);

            popover_menu.set_parent (this);

            if (shell == null)
                return;

            if (embed_shell.mode == Ephy.EmbedShellMode.APPLICATION) {
                toolbar_remove_menu_item (menu_model, "win.toggle-reader-mode");
                toolbar_remove_menu_item (menu_model, "win.bookmark-page");
                toolbar_remove_menu_item (menu_model, "win.add-search-engine");
            }

            unowned Ephy.BookmarksManager manager = shell.get_bookmarks_manager ();
            manager.bookmark_added.connect (on_bookmark_added);
            manager.bookmark_removed.connect (on_bookmark_removed);
        }

        public override void dispose () {
            if (timeout_id != 0) {
                GLib.Source.remove (timeout_id);
                timeout_id = 0;
            }

            if (popover_menu.get_parent () != null)
                popover_menu.unparent ();

            base.dispose ();
        }

        public override void realize () {
            unowned Gtk.Widget window = get_ancestor (typeof (Ephy.Window));

            svg.set_frame_clock (window.get_frame_clock ());
            svg.play ();

            base.realize ();
        }

        private static void on_clicked (Gtk.Widget button, SiteMenuButton self) {
            self.popover_menu.popup ();
        }

        private bool is_current_page (Ephy.Bookmark bookmark) {
            var window = (Ephy.EmbedContainer) get_ancestor (typeof (Ephy.Window));
            unowned Ephy.WebView web_view = window.active_child.web_view;

            return bookmark.get_url () == web_view.get_address ();
        }

        private void on_bookmark_added (Ephy.Bookmark bookmark) {
            if (is_current_page (bookmark))
                update_bookmark_item (true);
        }

        private void on_bookmark_removed (Ephy.Bookmark bookmark) {
            if (is_current_page (bookmark))
                update_bookmark_item (false);
        }

        public void set_zoom_level (string? zoom_level) {
            this.zoom_level.set_text (zoom_level);
        }

        public void append_description (string section) {
            if (description != null && description.contains (section))
                return;

            description = description != null ? description + ". " + section : section;

            update_property (Gtk.AccessibleProperty.DESCRIPTION, description);
        }

        public void clear_description () {
            update_property (Gtk.AccessibleProperty.DESCRIPTION, null);

            description = null;
        }

        public void update_bookmark_item (bool has_bookmark) {
            items_section.remove (3);

            if (has_bookmark)
                items_section.insert (3, _("Edit _Bookmark…"), "win.bookmark-page");
            else
                items_section.insert (3, _("Add _Bookmark…"), "win.bookmark-page");
        }

        private static GLib.Variant variant_from_autodiscovery_link (Ephy.OpensearchAutodiscoveryLink link) {
            return new GLib.Variant.strv ({ link.name, link.url });
        }

        public void update_search_engine_item (string? item_label, bool has_multiple_engines) {
            var window = (Ephy.Window) get_ancestor (typeof (Ephy.Window));
            unowned GLib.ListModel search_engine_model = window.get_search_engine_model ();
            GLib.MenuItem search_engine_item;

            items_section.remove (4);

            if (has_multiple_engines) {
                /* Create a submenu with a list of the available search engines. */
                var sub_menu = new GLib.Menu ();

                for (uint i = 0; i < search_engine_model.get_n_items (); i++) {
                    var link = (Ephy.OpensearchAutodiscoveryLink) search_engine_model.get_item (i);
                    var sub_menu_item = new GLib.MenuItem (link.name, "win.add-search-engine");

                    sub_menu_item.set_action_and_target_value ("win.add-search-engine",
                                                               variant_from_autodiscovery_link (link));
                    sub_menu.append_item (sub_menu_item);
                }

                search_engine_item = new GLib.MenuItem (item_label, null);
                search_engine_item.set_submenu (sub_menu);
            } else if (search_engine_model.get_n_items () > 0) {
                /* Create a menu item that adds the available search engine. */
                var link = (Ephy.OpensearchAutodiscoveryLink) search_engine_model.get_item (0);

                search_engine_item = new GLib.MenuItem (item_label, "win.add-search-engine");
                search_engine_item.set_action_and_target_value ("win.add-search-engine",
                                                                variant_from_autodiscovery_link (link));
                search_engine_item.set_attribute_value ("hidden-when", new GLib.Variant.string ("action-disabled"));
            } else {
                /* No search engines, so create a placeholder menu item that's invisible.
                 * This is done so this function doesn't remove the wrong menu item when being called. */
                search_engine_item = new GLib.MenuItem (item_label, null);
                search_engine_item.set_attribute_value ("hidden-when", new GLib.Variant.string ("action-disabled"));
            }

            items_section.insert_item (4, search_engine_item);
        }

        public bool is_animating () {
            return animating;
        }

        public void set_do_animation (bool do_animation) {
            this.do_animation = do_animation;
        }

        private void start_timeout () {
            timeout_id = ToolbarC.timeout_add_once (ANIMATION_DELAY, on_animation_timeout, this);
        }

        private static void on_animation_timeout (void* data) {
            unowned SiteMenuButton self = (SiteMenuButton) data;

            if (self.timeout_id != 0) {
                GLib.Source.remove (self.timeout_id);
                self.timeout_id = 0;
            }

            if (self.queued_states.length == 0) {
                GLib.debug ("Changing state to 0 (normal menu)");
                self.svg.set_state (0);

                self.animating = false;
                self.do_animation = false;
            } else {
                int queued_state = self.queued_states[0];

                GLib.debug ("Changing state to queued state %d", queued_state);
                self.svg.set_state (queued_state);
                self.queued_states = self.queued_states[1:self.queued_states.length];

                self.start_timeout ();
            }
        }

        private void animate (int state) {
            if (!do_animation)
                return;

            if (animating) {
                GLib.debug ("Queuing future state %d", state);
                queued_states += state;
                return;
            }

            GLib.debug ("Changing state to %d", state);
            animating = true;
            svg.set_state (state);

            if (timeout_id != 0)
                GLib.Source.remove (timeout_id);
            start_timeout ();
        }

        public void animate_reader_mode () {
            animate (1);
        }

        public void animate_search_engine () {
            animate (2);
        }

        public void cancel_animation () {
            if (timeout_id != 0) {
                GLib.Source.remove (timeout_id);
                timeout_id = 0;
            }

            animating = false;
            do_animation = false;

            GLib.debug ("Changing state to 0 (normal menu)");
            queued_states = {};
            svg.set_state (0);
        }
    }
}
