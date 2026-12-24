/*
 *  Copyright © 2004 Tommi Komulainen
 *  Copyright © 2004, 2005 Christian Persch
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

public sealed class Ephy.FindToolbar : Adw.Bin {
    private enum Direction {
        NEXT,
        PREV
    }

    private GLib.Cancellable? cancellable;
    private unowned WebKit.WebView? view;
    private unowned WebKit.FindController controller;
    private unowned Gtk.SearchBar search_bar;
    private unowned Ephy.SearchEntry entry;
    private unowned Gtk.Editable editable;
    private unowned Gtk.Button next_button;
    private unowned Gtk.Button prev_button;
    private uint num_matches;
    private uint current_match;
    private uint find_source_id;
    private string? find_string;
    private bool case_sensitive;
    private bool word_action;

    /* Set up in construct, once the widgets exist */
    private unowned WebKit.WebView? construct_web_view;

    public WebKit.WebView web_view {
        construct { construct_web_view = value; }
    }

    [Signal (action = true, run = "first")]
    public signal void close ();

    public FindToolbar (WebKit.WebView web_view) {
        GLib.Object (web_view: web_view);
    }

    construct {
        var bar = new Gtk.SearchBar ();
        search_bar = bar;
        set_child (bar);

        var clamp = new Adw.Clamp ();
        clamp.set_hexpand (true);
        clamp.set_maximum_size (400);
        clamp.set_tightening_threshold (300);
        bar.set_child (clamp);

        var box = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 6);
        clamp.set_child (box);

        var search_entry = new Ephy.SearchEntry ();
        entry = search_entry;
        editable = (Gtk.Editable) (Gtk.Widget) search_entry;
        search_entry.set_hexpand (true);
        search_entry.placeholder_text = _("Type to search…");
        box.append (search_entry);

        /* Prev */
        var prev = new Gtk.Button.from_icon_name ("go-up-symbolic");
        prev_button = prev;
        prev.set_tooltip_text (_("Find previous occurrence of the search string"));
        box.append (prev);
        prev.set_sensitive (false);

        /* Next */
        var next = new Gtk.Button.from_icon_name ("go-down-symbolic");
        next_button = next;
        next.set_tooltip_text (_("Find next occurrence of the search string"));
        box.append (next);
        next.set_sensitive (false);

        /* Options */
        var options_button = new Gtk.MenuButton ();
        options_button.set_icon_name ("view-more-symbolic");

        var group = new GLib.SimpleActionGroup ();
        var case_action = new GLib.SimpleAction.stateful ("case-sensitive", null, new GLib.Variant.boolean (false));
        group.add_action (case_action);
        case_action.change_state.connect (on_case_sensitive);

        var whole_word_action = new GLib.SimpleAction.stateful ("match-whole-word", null, new GLib.Variant.boolean (false));
        group.add_action (whole_word_action);
        whole_word_action.change_state.connect (on_word_action);

        insert_action_group ("search-options", group);

        var model = new GLib.Menu ();
        model.append_item (new GLib.MenuItem (_("_Case Sensitive"), "search-options.case-sensitive"));
        model.append_item (new GLib.MenuItem (_("Match Whole _Word Only"), "search-options.match-whole-word"));
        options_button.set_popover (new Gtk.PopoverMenu.from_model (model));
        options_button.set_tooltip_text (_("Search Options"));
        box.append (options_button);

        /* connect signals */
        editable.changed.connect_after (search_entry_changed_cb);
        search_entry.next_match.connect (find_next);
        search_entry.previous_match.connect (find_previous);
        search_entry.stop_search.connect (request_close);

        next.clicked.connect (find_next);
        prev.clicked.connect (find_previous);
        bar.connect_entry (editable);

        /* Event controller for Escape key */
        var key_controller = new Gtk.EventControllerKey ();
        add_controller (key_controller);
        key_controller.key_pressed.connect (key_pressed_cb);

        search_entry_changed_cb ();

        cancellable = new GLib.Cancellable ();

        attach_web_view (construct_web_view);
    }

    public override void dispose () {
        if (find_source_id != 0) {
            GLib.Source.remove (find_source_id);
            find_source_id = 0;
        }

        if (cancellable != null) {
            cancellable.cancel ();
            cancellable = null;
        }

        base.dispose ();
    }

    private void update_entry_matches () {
        entry.show_matches = true;
        entry.n_matches = num_matches;
        entry.current_match = current_match;
    }

    private void set_status (Ephy.FindResult result) {
        update_entry_matches ();

        if (result == Ephy.FindResult.NOTFOUND)
            error_bell ();

        prev_button.set_sensitive (result != Ephy.FindResult.NOTFOUND);
        next_button.set_sensitive (result != Ephy.FindResult.NOTFOUND);

        entry.find_result = result;
    }

    private void clear_status () {
        entry.find_result = Ephy.FindResult.FOUND;
        entry.show_matches = false;

        prev_button.set_sensitive (false);
        next_button.set_sensitive (false);

        if (view == null)
            return;

        controller.search_finish ();
    }

    private void real_find (Direction direction) {
        WebKit.FindOptions options = WebKit.FindOptions.NONE;

        if (GLib.strcmp (find_string, "") == 0)
            return;

        if (direction == Direction.PREV)
            options |= WebKit.FindOptions.BACKWARDS;

        if (!case_sensitive)
            options |= WebKit.FindOptions.CASE_INSENSITIVE;

        if (word_action)
            options |= WebKit.FindOptions.AT_WORD_STARTS;

        controller.count_matches (find_string, options, uint.MAX);
        controller.search (find_string, options, uint.MAX);
    }

    private static void do_search (void* data) {
        unowned FindToolbar self = (FindToolbar) data;

        self.find_source_id = 0;

        self.real_find (Direction.NEXT);
    }

    private void found_text_cb (WebKit.FindController controller, uint n_matches) {
        update_entry_matches ();

        var options = controller.get_options ();
        /* FIXME: it's not possible to remove the wrap flag, so the status is now always wrapped. */
        set_status ((options & WebKit.FindOptions.WRAP_AROUND) != 0 ? Ephy.FindResult.FOUNDWRAPPED : Ephy.FindResult.FOUND);
    }

    private void failed_to_find_text_cb (WebKit.FindController controller) {
        var options = controller.get_options ();
        if ((options & WebKit.FindOptions.WRAP_AROUND) != 0) {
            set_status (Ephy.FindResult.NOTFOUND);
            return;
        }

        options |= WebKit.FindOptions.WRAP_AROUND;
        controller.search (find_string, options, uint.MAX);
    }

    private void update_find_string () {
        find_string = editable.get_text ();

        if (find_source_id != 0) {
            GLib.Source.remove (find_source_id);
            find_source_id = 0;
        }

        if (find_string.length == 0) {
            clear_status ();
            return;
        }

        find_source_id = EmbedC.timeout_add_once (300, do_search, this);
        GLib.Source.set_name_by_id (find_source_id, "[oculus-web] do_search");
    }

    private void search_entry_changed_cb () {
        entry.find_result = Ephy.FindResult.FOUND;
        update_find_string ();
    }

    private bool key_pressed_cb (uint keyval, uint keycode, Gdk.ModifierType state) {
        if (keyval == Gdk.Key.Escape) {
            do_close ();
            return true;
        }

        return false;
    }

    private void load_changed_cb (WebKit.WebView web_view, WebKit.LoadEvent load_event) {
        unowned Ephy.WebView ephy_view = (Ephy.WebView) web_view;
        unowned string address = ephy_view.get_display_address ();
        bool is_blank = ephy_view.is_blank;
        bool is_internal_page = address.has_prefix ("about:") || address.has_prefix ("ephy-about:");

        if (load_event == WebKit.LoadEvent.STARTED && (is_blank || is_internal_page))
            do_close ();
    }

    private void on_case_sensitive (GLib.SimpleAction action, GLib.Variant? value) {
        case_sensitive = value.get_boolean ();
        action.set_state (value);

        update_find_string ();
    }

    private void on_word_action (GLib.SimpleAction action, GLib.Variant? value) {
        word_action = value.get_boolean ();
        action.set_state (value);

        update_find_string ();
    }

    public unowned string get_text () {
        return editable.get_text ();
    }

    private void counted_matches_cb (uint match_count) {
        num_matches = match_count;
        current_match = num_matches != 0 ? 1 : 0;

        update_entry_matches ();
    }

    private void attach_web_view (WebKit.WebView? web_view) {
        if (view == web_view)
            return;

        view = web_view;
        if (web_view != null) {
            controller = web_view.get_find_controller ();
            controller.found_text.connect (found_text_cb);
            controller.failed_to_find_text.connect (failed_to_find_text_cb);
            controller.counted_matches.connect (counted_matches_cb);
            web_view.load_changed.connect (load_changed_cb);

            clear_status ();
        }
    }

    public void find_next () {
        if (num_matches != 0) {
            current_match++;
            if (current_match > num_matches)
                current_match = 1;
        }

        controller.search_next ();
    }

    public void find_previous () {
        if (num_matches != 0) {
            assert (current_match > 0);
            current_match--;
            if (current_match < 1)
                current_match = num_matches;
        }

        controller.search_previous ();
    }

    private async void copy_selection () {
        try {
            var value = yield view.evaluate_javascript ("window.getSelection().toString();", -1, null, null, cancellable);

            if (value.is_string ()) {
                var str_value = value.to_string ();
                unowned JSC.Exception? exception = value.get_context ().get_exception ();
                if (exception != null) {
                    C.warning ("Error running javascript: %s", exception.get_message ());
                } else if (str_value.length > 0) {
                    editable.set_text (str_value);
                    editable.select_region (0, -1);
                }
            }
        } catch (GLib.Error e) {
            C.warning ("Error running javascript: %s", e.message);
        }
    }

    public void open () {
        assert (view != null);

        copy_selection.begin ();

        editable.select_region (0, -1);

        search_bar.set_search_mode (true);
        search_bar.set_show_close_button (true);
        entry.grab_focus ();
    }

    [CCode (cname = "ephy_find_toolbar_close")]
    public void do_close () {
        search_bar.set_search_mode (false);

        if (view == null)
            return;

        controller.search_finish ();
    }

    public void request_close () {
        if (search_bar.get_search_mode ())
            close ();
    }
}
