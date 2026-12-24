/*
 *  Copyright © 2019 Abdullah Alansari
 *  Copyright © 2024 Jan-Michael Brummer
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

/* A function of its own, so that the closure captures nothing else: the view must not be referenced by it */
private void autofill_add_menu_item (string label, GLib.SimpleActionGroup action_group, GLib.Menu menu,
                                     Ephy.WebView web_view, uint64 frame_id, string selector,
                                     Ephy.AutofillFillChoice fill_choice) {
    unowned Ephy.WebView view = web_view;
    var action_name = "%d".printf (fill_choice);
    var full_action_name = "autofill." + action_name;

    var menu_item = new GLib.MenuItem (label, full_action_name);
    menu_item.set_action_and_target_value (full_action_name,
                                           new GLib.Variant ("(tus)", frame_id, (uint) fill_choice, selector));
    menu.append_item (menu_item);

    var action = new GLib.SimpleAction (action_name, new GLib.VariantType ("(tus)"));
    action.activate.connect ((parameter) => {
        uint64 id;
        uint choice;
        string css_selector;

        parameter.get ("(tus)", out id, out choice, out css_selector);
        view.autofill (id, css_selector, (int) choice);
    });
    action_group.add_action (action);
}

private void autofill_connect_popover (Ephy.WebView web_view, GLib.SimpleAction do_not_autofill, Gtk.Popover popover) {
    unowned Ephy.WebView view = web_view;
    unowned Gtk.Popover unowned_popover = popover;

    do_not_autofill.activate.connect (() => { view.autofill_disable_popup (); });
    web_view.destroy.connect (() => { unowned_popover.unparent (); });
}

/* The "autofill" signal of the embed shell */
public void embed_autofill_signal_received_cb (GLib.Object shell,
                                               uint64 page_id,
                                               uint64 frame_id,
                                               string css_selector,
                                               bool is_fillable_element,
                                               bool has_personal_fields,
                                               bool has_card_fields,
                                               ulong element_x,
                                               ulong element_y,
                                               ulong element_width,
                                               ulong element_height,
                                               Ephy.WebView view) {
    if (!Ephy.settings_get (Prefs.EPHY_PREFS_WEB_SCHEMA).get_boolean (Prefs.EPHY_PREFS_WEB_AUTOFILL_DATA))
        return;

    if (view.get_page_id () != page_id || !view.autofill_popup_enabled ())
        return;

    var action_group = new GLib.SimpleActionGroup ();
    var menu = new GLib.Menu ();

    var action = new GLib.SimpleAction ("do-not-autofill", null);
    action_group.add_action (action);

    if (has_card_fields) {
        autofill_add_menu_item (_("Autofill All Fields"), action_group, menu, view, frame_id, css_selector,
                                Ephy.AutofillFillChoice.FORM_ALL);
    }

    if (has_personal_fields) {
        autofill_add_menu_item (_("Autofill Personal Fields"), action_group, menu, view, frame_id, css_selector,
                                Ephy.AutofillFillChoice.FORM_PERSONAL);
    }

    if (is_fillable_element) {
        autofill_add_menu_item (_("Fill This Field"), action_group, menu, view, frame_id, css_selector,
                                Ephy.AutofillFillChoice.ELEMENT);
    }

    menu.append_item (new GLib.MenuItem (_("Do Not Autofill"), "autofill.do-not-autofill"));

    var popover = new Gtk.PopoverMenu.from_model (menu);
    autofill_connect_popover (view, action, popover);
    popover.insert_action_group ("autofill", action_group);
    popover.set_parent (view);
    popover.set_pointing_to ({ (int) (element_x + element_width / 2), (int) (element_y + element_height), 1, 1 });

    popover.popup ();
}

}
