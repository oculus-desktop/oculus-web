/*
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

/* How Oculus Web asks its questions: a Granite.MessageDialog, modal over the window of the widget it is about.
 *
 * Build one with message_dialog_new (), add the buttons in order (the cancelling one first), connect to response and
 * show it with message_dialog_present (). Escape gives Gtk.ResponseType.DELETE_EVENT, which a handler must take to mean
 * the cancelling answer. The dialog destroys itself after any response, and with its window without one. */
namespace Ephy {

/* The body is plain text: it often holds names and addresses that came from a page. A caller that wants markup sets
 * secondary_label.use_markup and then secondary_text, with what came from a page escaped. */
public Granite.MessageDialog message_dialog_new (Gtk.Widget? parent, string heading, string body, string icon_name) {
    var dialog = new Granite.MessageDialog.with_image_from_icon_name (heading, "", icon_name, Gtk.ButtonsType.NONE);

    dialog.secondary_label.use_markup = false;
    dialog.secondary_text = body;
    /* Addresses have no spaces to wrap at */
    dialog.primary_label.wrap_mode = Pango.WrapMode.WORD_CHAR;
    dialog.secondary_label.wrap_mode = Pango.WrapMode.WORD_CHAR;

    dialog.modal = true;
    dialog.destroy_with_parent = true;
    dialog.transient_for = parent != null ? parent.get_root () as Gtk.Window : null;

    /* After the caller's handlers, whatever order they were connected in */
    dialog.response.connect_after ((self, response) => { self.destroy (); });

    return dialog;
}

/* style_class is Gtk's "suggested-action" or "destructive-action" */
public void message_dialog_add_button (Gtk.Dialog dialog, string label, int response, string? style_class = null) {
    unowned Gtk.Widget button = dialog.add_button (label, response);

    if (style_class != null)
        button.add_css_class (style_class);
}

/* Shows the dialog with focus on focus_widget, or else on the button for focus_response. That button is also what Enter
 * activates from a field, when is_default. */
public void message_dialog_present (Gtk.Dialog dialog, int focus_response, bool is_default,
                                    Gtk.Widget? focus_widget = null) {
    if (is_default)
        dialog.set_default_response (focus_response);

    /* Granite focuses whichever button was added last, and the labels can take focus too */
    if (focus_widget != null)
        focus_widget.grab_focus ();
    else
        dialog.get_widget_for_response (focus_response).grab_focus ();

    dialog.present ();
}

}
