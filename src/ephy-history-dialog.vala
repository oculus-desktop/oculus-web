/* -*- Mode: C; tab-width: 2; indent-tabs-mode: nil; c-basic-offset: 2 -*- */
/*
 *  Copyright © 2003, 2004 Marco Pesenti Gritti <mpeseng@tin.it>
 *  Copyright © 2003, 2004 Christian Persch
 *  Copyright © 2012 Igalia S.L
 *  Copyright © 2018-2022 Jan-Michael Brummer
 *  Copyright © 2019 Purism SPC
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

public sealed class HistoryDialog : Adw.Dialog {
    private const int NUM_FETCH_LIMIT = 15;

    private Ephy.HistoryService? _history_service;
    public Ephy.HistoryService history_service {
        get { return _history_service; }
        construct { _history_service = value; }
    }

    private unowned Ephy.SnapshotService snapshot_service;
    private GLib.Cancellable? cancellable;

    /* UI Elements */
    private unowned Gtk.Stack header_bars_stack;
    private unowned Gtk.Widget window_header_bar;
    private unowned Gtk.ToggleButton search_button;
    private unowned Gtk.Widget selection_button;
    private unowned Gtk.Widget selection_header_bar;
    private unowned Gtk.SearchBar search_bar;
    private unowned Gtk.SearchEntry search_entry;
    private unowned Granite.Toast link_copied_toast;
    private unowned Gtk.Stack history_presentation_stack;
    private unowned Gtk.Widget history_scrolled_window;
    private unowned Gtk.ListBox listbox;
    private unowned Gtk.Widget loading_spinner;
    private unowned Granite.Placeholder empty_history_message;
    private unowned Granite.Placeholder no_search_results_message;
    private unowned Gtk.Widget clear_button;
    private unowned Gtk.Revealer action_bar_revealer;
    private unowned Gtk.Button select_all_button;
    private unowned Gtk.Widget selection_delete_button;
    private unowned Gtk.Widget selection_open_button;

    private GLib.List<Ephy.HistoryURL> urls;
    private uint sorter_source;

    private unowned Ephy.Window? parent_window;
    private int num_fetch;
    private bool shift_modifier_active;
    private bool is_loading;
    private bool selection_active;
    private bool is_selection_empty;
    private bool is_all_selected;
    private bool can_clear;
    private bool has_data;
    private bool has_search_results;

    class construct {
        typeof (Granite.Placeholder).ensure ();
        typeof (Granite.Toast).ensure ();
        set_template_from_resource ("/com/oculusdesktop/web/gtk/history-dialog.ui");

        /* UI Elements */
        bind_template_child_full ("header_bars_stack", false, 0);
        bind_template_child_full ("window_header_bar", false, 0);
        bind_template_child_full ("search_button", false, 0);
        bind_template_child_full ("selection_button", false, 0);
        bind_template_child_full ("selection_header_bar", false, 0);
        bind_template_child_full ("search_bar", false, 0);
        bind_template_child_full ("search_entry", false, 0);
        bind_template_child_full ("link_copied_toast", false, 0);
        bind_template_child_full ("history_presentation_stack", false, 0);
        bind_template_child_full ("history_scrolled_window", false, 0);
        bind_template_child_full ("listbox", false, 0);
        bind_template_child_full ("loading_spinner", false, 0);
        bind_template_child_full ("empty_history_message", false, 0);
        bind_template_child_full ("no_search_results_message", false, 0);
        bind_template_child_full ("clear_button", false, 0);
        bind_template_child_full ("action_bar_revealer", false, 0);
        bind_template_child_full ("select_all_button", false, 0);
        bind_template_child_full ("selection_delete_button", false, 0);
        bind_template_child_full ("selection_open_button", false, 0);

        /* The key callbacks are connected swapped: the dialog comes first */
        bind_template_callback_full ("key_pressed_cb", (GLib.Callback) key_pressed_cb);
        bind_template_callback_full ("key_released_cb", (GLib.Callback) key_released_cb);
        bind_template_callback_full ("on_listbox_row_activated", (GLib.Callback) on_listbox_row_activated);
        bind_template_callback_full ("on_selection_button_clicked", (GLib.Callback) on_selection_button_clicked);
        bind_template_callback_full ("on_selection_cancel_button_clicked", (GLib.Callback) on_selection_cancel_button_clicked);
        bind_template_callback_full ("on_search_entry_changed", (GLib.Callback) on_search_entry_changed);
        bind_template_callback_full ("on_edge_reached", (GLib.Callback) on_edge_reached);
        bind_template_callback_full ("on_clear_button_clicked", (GLib.Callback) on_clear_button_clicked);
        bind_template_callback_full ("on_select_all_button_clicked", (GLib.Callback) on_select_all_button_clicked);
        bind_template_callback_full ("on_selection_delete_button_clicked", (GLib.Callback) on_selection_delete_button_clicked);
        bind_template_callback_full ("on_selection_open_button_clicked", (GLib.Callback) on_selection_open_button_clicked);

        uint[] activate_keys = { Gdk.Key.Return, Gdk.Key.ISO_Enter, Gdk.Key.KP_Enter, Gdk.Key.space };
        foreach (uint key in activate_keys)
            DialogsC.widget_class_add_binding (DialogsC.class_being_initialised, key, Gdk.ModifierType.SHIFT_MASK, shift_activate_cb, null);

        DialogsC.widget_class_add_binding (DialogsC.class_being_initialised, Gdk.Key.Delete, 0, delete_selected_cb, null);
        DialogsC.widget_class_add_binding (DialogsC.class_being_initialised, Gdk.Key.KP_Delete, 0, delete_selected_cb, null);
        DialogsC.widget_class_add_binding (DialogsC.class_being_initialised, Gdk.Key.F, Gdk.ModifierType.CONTROL_MASK, find_shortcut_cb, null);
    }

    construct {
        unowned Ephy.EmbedShell shell = Ephy.EmbedShell.get_default ();
        unowned string tooltip;

        init_template ();
        header_bars_stack = (Gtk.Stack) template_child ("header_bars_stack");
        window_header_bar = (Gtk.Widget) template_child ("window_header_bar");
        search_button = (Gtk.ToggleButton) template_child ("search_button");
        selection_button = (Gtk.Widget) template_child ("selection_button");
        selection_header_bar = (Gtk.Widget) template_child ("selection_header_bar");
        search_bar = (Gtk.SearchBar) template_child ("search_bar");
        search_entry = (Gtk.SearchEntry) template_child ("search_entry");
        link_copied_toast = (Granite.Toast) template_child ("link_copied_toast");
        history_presentation_stack = (Gtk.Stack) template_child ("history_presentation_stack");
        history_scrolled_window = (Gtk.Widget) template_child ("history_scrolled_window");
        listbox = (Gtk.ListBox) template_child ("listbox");
        loading_spinner = (Gtk.Widget) template_child ("loading_spinner");
        empty_history_message = (Granite.Placeholder) template_child ("empty_history_message");
        no_search_results_message = (Granite.Placeholder) template_child ("no_search_results_message");
        no_search_results_message.icon = new GLib.ThemedIcon ("edit-find-symbolic");
        clear_button = (Gtk.Widget) template_child ("clear_button");
        action_bar_revealer = (Gtk.Revealer) template_child ("action_bar_revealer");
        select_all_button = (Gtk.Button) template_child ("select_all_button");
        selection_delete_button = (Gtk.Widget) template_child ("selection_delete_button");
        selection_open_button = (Gtk.Widget) template_child ("selection_open_button");

        snapshot_service = Ephy.SnapshotService.get_default ();
        cancellable = new GLib.Cancellable ();
        is_selection_empty = true;
        is_all_selected = false;

        search_bar.connect_entry (search_entry);

        if (shell.mode == Ephy.EmbedShellMode.INCOGNITO) {
            tooltip = _("Unavailable in Incognito Mode");
            can_clear = false;
        } else {
            tooltip = _("Clear History");
            can_clear = true;
        }

        clear_button.set_tooltip_text (tooltip);
        is_loading = true;
        update_ui_state ();

        empty_history_message.icon = new GLib.ThemedIcon (Config.APPLICATION_ID + "-symbolic");

        var shortcut = new Gtk.Shortcut (new Gtk.AlternativeTrigger (new Gtk.KeyvalTrigger (Gdk.Key.Down, 0),
                                                                     new Gtk.KeyvalTrigger (Gdk.Key.Page_Down, 0)),
                                         DialogsC.callback_action_new (load_more_shortcut_cb, this, null));

        var controller = new Gtk.ShortcutController ();
        controller.add_shortcut (shortcut);
        listbox.add_controller (controller);

        if (_history_service != null)
            filter_now ();
    }

    private unowned GLib.Object template_child (string name) {
        return get_template_child (typeof (HistoryDialog), name);
    }

    /* C gets the floating reference from create(); this keeps Vala's implicit constructor off its name */
    [CCode (cname = "ephy_history_dialog_new_unused")]
    private HistoryDialog () {
    }

    [CCode (cname = "ephy_history_dialog_new")]
    public static unowned Gtk.Widget create (Ephy.HistoryService history_service) {
        return (Gtk.Widget) DialogsC.object_new (typeof (HistoryDialog), "history-service", history_service, null);
    }

    public unowned Ephy.Window? get_parent_window () {
        return parent_window;
    }

    public void set_parent_window (Ephy.Window? window) {
        parent_window = window;
    }

    public override void dispose () {
        if (cancellable != null) {
            cancellable.cancel ();
            cancellable = null;
        }

        _history_service = null;

        remove_pending_sorter_source (true);

        base.dispose ();
    }

    private void update_ui_state () {
        unowned Ephy.EmbedShell shell = Ephy.EmbedShell.get_default ();
        bool incognito_mode = shell.mode == Ephy.EmbedShellMode.INCOGNITO;
        uint n_rows = get_checked_rows ().length ();

        is_selection_empty = n_rows == 0;

        if (!has_data && search_button.get_active ())
            search_button.set_active (false);

        if (is_loading) {
            history_presentation_stack.set_visible_child (loading_spinner);
        } else {
            if (search_button.get_active ()) {
                if (has_data && has_search_results)
                    history_presentation_stack.set_visible_child (history_scrolled_window);
                else
                    history_presentation_stack.set_visible_child (no_search_results_message);
            } else {
                if (has_data)
                    history_presentation_stack.set_visible_child (history_scrolled_window);
                else
                    history_presentation_stack.set_visible_child (empty_history_message);
            }
        }

        if (selection_active) {
            header_bars_stack.set_visible_child (selection_header_bar);
            action_bar_revealer.set_reveal_child (true);
        } else {
            header_bars_stack.set_visible_child (window_header_bar);
            action_bar_revealer.set_reveal_child (false);
        }

        search_button.set_sensitive (has_data);
        selection_button.set_sensitive (has_data && has_search_results);
        clear_button.set_sensitive (has_data && has_search_results && can_clear);
        selection_open_button.set_sensitive (!is_selection_empty);
        selection_delete_button.set_sensitive (!is_selection_empty && !incognito_mode);
    }

    private void set_has_data (bool value) {
        if (has_data == value)
            return;

        has_data = value;

        if (!value)
            has_search_results = false;
    }

    private static unowned Gtk.CheckButton row_check_button (Gtk.ListBoxRow row) {
        return (Gtk.CheckButton) ((Ephy.HistoryDialogRow) row).get_check_button ();
    }

    private void set_selection_active (bool active) {
        unowned Gtk.ListBoxRow? row;
        int i = 0;

        selection_active = active;

        while ((row = listbox.get_row_at_index (i++)) != null) {
            unowned Gtk.CheckButton check_button = row_check_button (row);

            /* Uncheck all rows when toggling selection mode */
            check_button.set_active (false);

            /* Show/Hide row selection widgets (check_button) */
            check_button.set_visible (active);
        }

        update_ui_state ();
    }

    private static void on_selection_button_clicked (Gtk.Button button, HistoryDialog self) {
        self.set_selection_active (true);
    }

    private static void on_selection_cancel_button_clicked (Gtk.Button button, HistoryDialog self) {
        self.set_selection_active (false);
    }

    private void set_is_all_selected (bool value) {
        if (value == is_all_selected)
            return;

        is_all_selected = value;

        if (value)
            select_all_button.set_label (_("Select _None"));
        else
            select_all_button.set_label (_("Select _All"));
    }

    private static void on_select_all_button_clicked (Gtk.Button button, HistoryDialog self) {
        unowned Gtk.ListBoxRow? row;
        int i = 0;

        self.set_is_all_selected (!self.is_all_selected);

        while ((row = self.listbox.get_row_at_index (i++)) != null)
            row_check_button (row).set_active (self.is_all_selected);

        self.update_ui_state ();
    }

    private void on_has_urls_cb (GLib.Object? source, GLib.AsyncResult result) {
        bool prev_has_data = has_data;
        bool has_urls;

        try {
            has_urls = ((Ephy.HistoryService) source).has_urls_finish (result);
        } catch (GLib.Error error) {
            if (!(error is GLib.IOError.CANCELLED))
                C.warning ("Failed to search URLs: %s", error.message);
            return;
        }

        set_has_data (has_urls);
        if (prev_has_data != has_data)
            update_ui_state ();
    }

    private void on_find_urls_cb (GLib.Object? source, GLib.AsyncResult result) {
        GLib.List<Ephy.HistoryURL> found;

        try {
            found = ((Ephy.HistoryService) source).find_urls_finish (result);
        } catch (GLib.Error error) {
            if (!(error is GLib.IOError.CANCELLED))
                C.warning ("Failed to find URLs: %s", error.message);
            return;
        }

        urls = (owned) found;

        listbox.remove_all ();

        _history_service.has_urls (cancellable, on_has_urls_cb);

        num_fetch = NUM_FETCH_LIMIT;
        sorter_source = DialogsC.idle_add (add_urls_source, this);
    }

    private GLib.List<string> substrings_filter () {
        var substrings = new GLib.List<string> ();

        foreach (unowned string token in search_entry.get_text ().split (" "))
            substrings.prepend (token);

        return (owned) substrings;
    }

    private void remove_pending_sorter_source (bool free_urls) {
        if (sorter_source != 0) {
            GLib.Source.remove (sorter_source);
            sorter_source = 0;
        }

        if (free_urls)
            urls = null;
    }

    private void filter_now () {
        var substrings = substrings_filter ();

        remove_pending_sorter_source (true);

        /* from and to of -1: all */
        _history_service.find_urls (-1, -1, uint.MAX, 0,
                                    (owned) substrings,
                                    Ephy.HistorySortType.MOST_RECENTLY_VISITED,
                                    cancellable,
                                    on_find_urls_cb);
    }

    private GLib.List<unowned Gtk.ListBoxRow> get_checked_rows () {
        var checked_rows = new GLib.List<unowned Gtk.ListBoxRow> ();
        unowned Gtk.ListBoxRow? row;
        int i = 0;

        while ((row = listbox.get_row_at_index (i++)) != null) {
            if (row_check_button (row).get_active ())
                checked_rows.prepend (row);
        }

        return (owned) checked_rows;
    }

    private void on_browse_history_deleted_cb (GLib.Object? source, GLib.AsyncResult result) {
        bool success;

        try {
            success = ((Ephy.HistoryService) source).delete_urls_finish (result);
        } catch (GLib.Error error) {
            if (!(error is GLib.IOError.CANCELLED))
                C.warning ("Failed to delete URLs: %s", error.message);
            return;
        }

        if (success) {
            foreach (unowned Gtk.ListBoxRow row in get_checked_rows ())
                listbox.remove (row);

            if (listbox.get_row_at_index (0) == null) {
                search_button.set_active (false);
                has_search_results = false;
                filter_now ();
            }
        }

        set_selection_active (false);
    }

    private void delete_rows (GLib.List<unowned Gtk.ListBoxRow> rows) {
        var deleted_urls = new GLib.List<Ephy.HistoryURL> ();

        foreach (unowned Gtk.ListBoxRow row in rows)
            deleted_urls.prepend (((Ephy.HistoryDialogRow) row).create_history_url ());

        _history_service.delete_urls (deleted_urls, cancellable, on_browse_history_deleted_cb);

        for (unowned GLib.List<Ephy.HistoryURL> l = deleted_urls; l != null; l = l.next)
            snapshot_service.delete_snapshot_for_url (l.data.url);
    }

    private void delete_checked_rows () {
        delete_rows (get_checked_rows ());
    }

    private static unowned Ephy.Window get_target_window () {
        return (Ephy.Window) Ephy.Shell.get_default ().get_active_window ();
    }

    private void row_copy_url_button_clicked (Gtk.Button button) {
        unowned Ephy.HistoryDialogRow row = (Ephy.HistoryDialogRow) button.get_ancestor (typeof (Gtk.ListBoxRow));
        var url = row.create_history_url ();

        button.get_clipboard ().set_text (url.url);
        link_copied_toast.send_notification ();
    }

    private void row_check_button_toggled (Gtk.CheckButton check_button) {
        uint n_checked_rows = get_checked_rows ().length ();
        uint n_rows = 0;

        while (listbox.get_row_at_index ((int) n_rows) != null)
            n_rows++;

        if (!check_button.get_active () && is_all_selected)
            set_is_all_selected (false);
        else if (n_rows == n_checked_rows)
            set_is_all_selected (true);

        is_selection_empty = n_checked_rows == 0;
        update_ui_state ();
    }

    private Ephy.HistoryDialogRow create_row (Ephy.HistoryURL url) {
        var row = new Ephy.HistoryDialogRow (url);

        unowned Gtk.CheckButton check_button = (Gtk.CheckButton) row.get_check_button ();
        check_button.toggled.connect (row_check_button_toggled);

        /* Hide the CheckButton if selection isn't active */
        if (!selection_active)
            check_button.set_visible (false);

        ((Gtk.Button) row.get_copy_url_button ()).clicked.connect (row_copy_url_button_clicked);

        return row;
    }

    private static bool add_urls_source (void* data) {
        return ((HistoryDialog) data).add_next_url ();
    }

    private bool add_next_url () {
        bool prev_is_loading = is_loading;
        bool prev_has_results = has_search_results;
        bool prev_has_data = has_data;

        is_loading = false;

        if (urls == null || num_fetch == 0) {
            sorter_source = 0;
            listbox.queue_draw ();

            if (listbox.get_row_at_index (0) == null)
                has_search_results = false;

            if (prev_is_loading != is_loading ||
                prev_has_results != has_search_results)
                update_ui_state ();

            return GLib.Source.REMOVE;
        }

        set_has_data (true);
        has_search_results = true;
        set_is_all_selected (false);

        listbox.insert (create_row (urls.data), -1);

        Ephy.HistoryURL first = (owned) urls.data;
        urls.delete_link (urls);
        first = null;

        num_fetch--;

        if (prev_is_loading != is_loading ||
            prev_has_data != has_data ||
            prev_has_results != has_search_results)
            update_ui_state ();

        if (num_fetch == 0) {
            sorter_source = 0;
            return GLib.Source.REMOVE;
        }

        return GLib.Source.CONTINUE;
    }

    private void confirmation_dialog_response_cb () {
        if (search_entry.get_text () == "") {
            _history_service.clear (null, null);
            snapshot_service.delete_all_snapshots ();
        } else {
            var visible_rows = new GLib.List<unowned Gtk.ListBoxRow> ();
            unowned Gtk.ListBoxRow? row;
            int i = 0;

            while ((row = listbox.get_row_at_index (i++)) != null)
                visible_rows.prepend (row);

            delete_rows (visible_rows);
        }

        filter_now ();
    }

    private static void on_search_entry_changed (Gtk.SearchEntry entry, HistoryDialog self) {
        self.set_is_all_selected (false);
        self.filter_now ();
    }

    private void load_further_data () {
        remove_pending_sorter_source (false);

        num_fetch += NUM_FETCH_LIMIT;
        sorter_source = DialogsC.idle_add (add_urls_source, this);
    }

    private static bool key_pressed_cb (HistoryDialog self, uint keyval, uint keycode, Gdk.ModifierType state) {
        /* Keep track internally of the Shift modifier needed for the
         * interval selection logic */
        if (keyval == Gdk.Key.Shift_L || keyval == Gdk.Key.Shift_R)
            self.shift_modifier_active = true;

        return Gdk.EVENT_PROPAGATE;
    }

    private static bool key_released_cb (HistoryDialog self, uint keyval, uint keycode, Gdk.ModifierType state) {
        if (keyval == Gdk.Key.Shift_L || keyval == Gdk.Key.Shift_R)
            self.shift_modifier_active = false;

        return Gdk.EVENT_PROPAGATE;
    }

    private void check_rows_interval (int index_a, int index_b) {
        int start = int.min (index_a, index_b);
        int end = int.max (index_a, index_b);

        for (int index = start; index <= end; index++)
            row_check_button (listbox.get_row_at_index (index)).set_active (true);
    }

    private void handle_selection_row_activated_event (Gtk.ListBoxRow activated_row) {
        var checked_rows = get_checked_rows ();
        unowned Gtk.CheckButton check_button = row_check_button (activated_row);
        bool button_checked = check_button.get_active ();

        /* If Shift modifier isn't active, event simply toggles the row's checkbox button */
        if (!shift_modifier_active) {
            check_button.set_active (!button_checked);
            return;
        }

        /* If Shift modifier is active, do the row interval logic */
        if (checked_rows.length () == 1) {
            /* If there's exactly one other row checked we check the interval between
             * that one and the currently clicked row */
            check_rows_interval (activated_row.get_index (), checked_rows.data.get_index ());
        } else {
            /* If there are zero or more than one other rows checked,
             * then we check the clicked row and uncheck all the others */
            unowned Gtk.ListBoxRow? row;
            int i = 0;

            while ((row = listbox.get_row_at_index (i++)) != null)
                row_check_button (row).set_active (false);

            check_button.set_active (true);
        }
    }

    private void open_in_new_tab (Ephy.Window window, Ephy.HistoryURL url) {
        unowned Ephy.Embed embed = Ephy.Shell.get_default ().new_tab (window, null, Ephy.NewTabFlags.JUMP);

        embed.web_view.load_url (url.url);
    }

    private static void on_listbox_row_activated (Gtk.ListBox box, Gtk.ListBoxRow row, HistoryDialog self) {
        /* If a History row is activated outside of selection mode, we open the
         * row's web page in a new tab*/
        if (!self.selection_active) {
            self.open_in_new_tab (get_target_window (), ((Ephy.HistoryDialogRow) row).create_history_url ());
            row.grab_focus ();
        } else {
            /* Selection mode is active, run selection logic */
            self.handle_selection_row_activated_event (row);
        }
    }

    private static void on_edge_reached (Gtk.ScrolledWindow scrolled, Gtk.PositionType pos, HistoryDialog self) {
        if (pos == Gtk.PositionType.BOTTOM)
            self.load_further_data ();
    }

    private static void connect_clear_dialog (Gtk.Dialog dialog, HistoryDialog self) {
        HistoryDialog history = self;

        dialog.response.connect ((response) => {
            if (response == Response.ACCEPT)
                history.confirmation_dialog_response_cb ();
        });
    }

    private static void on_clear_button_clicked (Gtk.Button button, HistoryDialog self) {
        var dialog = Ephy.message_dialog_new (self, _("Clear Browsing History?"),
                                              _("All visible links will be permanently deleted"), "dialog-warning");

        Ephy.message_dialog_add_button (dialog, _("_Cancel"), Response.CANCEL);
        Ephy.message_dialog_add_button (dialog, _("Cl_ear"), Response.ACCEPT, "destructive-action");

        connect_clear_dialog (dialog, self);

        Ephy.message_dialog_present (dialog, Response.CANCEL, false);
    }

    private static void on_selection_delete_button_clicked (Gtk.Button button, HistoryDialog self) {
        self.delete_checked_rows ();
    }

    private static void on_selection_open_button_clicked (Gtk.Widget open_button, HistoryDialog self) {
        /* Open checked rows URLs in new tabs */
        unowned Ephy.Window window = get_target_window ();

        foreach (unowned Gtk.ListBoxRow row in self.get_checked_rows ())
            self.open_in_new_tab (window, ((Ephy.HistoryDialogRow) row).create_history_url ());
    }

    private static bool shift_activate_cb (Gtk.Widget widget, GLib.Variant? args, void* data) {
        unowned HistoryDialog self = (HistoryDialog) widget;

        if (!self.selection_active)
            return Gdk.EVENT_PROPAGATE;

        unowned Gtk.Widget? focused_widget = self.get_focus ();

        if (focused_widget is Gtk.ListBoxRow) {
            self.listbox.row_activated ((Gtk.ListBoxRow) focused_widget);

            return Gdk.EVENT_STOP;
        }

        return Gdk.EVENT_PROPAGATE;
    }

    private static bool delete_selected_cb (Gtk.Widget widget, GLib.Variant? args, void* data) {
        unowned HistoryDialog self = (HistoryDialog) widget;

        if (self.selection_active && !self.is_selection_empty) {
            self.delete_checked_rows ();

            return Gdk.EVENT_STOP;
        }

        /* TODO: Delete the focused row if not in selection mode? */

        return Gdk.EVENT_PROPAGATE;
    }

    private static bool find_shortcut_cb (Gtk.Widget widget, GLib.Variant? args, void* data) {
        unowned HistoryDialog self = (HistoryDialog) widget;
        bool search = self.search_bar.get_search_mode ();

        if (!search && !self.has_data)
            return Gdk.EVENT_PROPAGATE;

        self.search_bar.set_search_mode (!search);

        return Gdk.EVENT_STOP;
    }

    private static bool load_more_shortcut_cb (Gtk.Widget listbox, GLib.Variant? args, void* data) {
        unowned HistoryDialog self = (HistoryDialog) data;

        if (listbox.get_focus_child () == listbox.get_last_child ())
            self.load_further_data ();

        return Gdk.EVENT_PROPAGATE;
    }
}

}
