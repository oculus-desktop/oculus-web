/* -*- Mode: C; tab-width: 2; indent-tabs-mode: nil; c-basic-offset: 2 -*- */

namespace Ephy {

/* The saved passwords, passwords-view.blp */
public sealed class PasswordsView : Adw.Dialog {
    private unowned Ephy.PasswordManager manager;
    private unowned Ephy.DataView data_view;
    private GLib.List<Ephy.PasswordRecord> records;
    private unowned Gtk.Widget current_section;
    private unowned Gtk.ListBox current_listbox;
    private unowned Gtk.Widget other_section;
    private unowned Gtk.Widget other_heading;
    private unowned Gtk.ListBox listbox;
    private unowned Gtk.Dialog? confirmation_dialog;

    private string? current_origin;
    private GLib.Cancellable? cancellable;

    private uint refresh_source_id;
    private string? expanded_record_id;

    class construct {
        set_template_from_resource ("/com/oculusdesktop/web/gtk/passwords-view.ui");

        typeof (Granite.HeaderLabel).ensure ();

        bind_template_child_full ("current_section", false, 0);
        bind_template_child_full ("current_listbox", false, 0);
        bind_template_child_full ("other_section", false, 0);
        bind_template_child_full ("other_heading", false, 0);
        bind_template_child_full ("listbox", false, 0);
        bind_template_child_full ("data_view", false, 0);

        bind_template_callback_full ("on_search_text_changed", (GLib.Callback) on_search_text_changed_cb);
        bind_template_callback_full ("on_clear_button_clicked", (GLib.Callback) on_clear_button_clicked);

        add_binding (Gdk.Key.Delete, Gdk.ModifierType.SHIFT_MASK, clear_shortcut_cb, null);
    }

    construct {
        manager = Ephy.EmbedShell.get_default ().get_password_manager ();

        init_template ();

        current_section = (Gtk.Widget) get_template_child (typeof (PasswordsView), "current_section");
        current_listbox = (Gtk.ListBox) get_template_child (typeof (PasswordsView), "current_listbox");
        other_section = (Gtk.Widget) get_template_child (typeof (PasswordsView), "other_section");
        other_heading = (Gtk.Widget) get_template_child (typeof (PasswordsView), "other_heading");
        listbox = (Gtk.ListBox) get_template_child (typeof (PasswordsView), "listbox");
        data_view = (Ephy.DataView) get_template_child (typeof (PasswordsView), "data_view");

        cancellable = new GLib.Cancellable ();

        PrefsC.list_box_set_filter_func (current_listbox, password_filter, (void*) this, null);
        PrefsC.list_box_set_sort_func (current_listbox, password_sort, (void*) this, null);
        PrefsC.list_box_set_filter_func (listbox, password_filter, (void*) this, null);
        PrefsC.list_box_set_sort_func (listbox, password_sort, (void*) this, null);
        listbox.set_selection_mode (Gtk.SelectionMode.NONE);

        manager.record_modified.connect (password_modified_cb);
        manager.record_deleted.connect (password_deleted_cb);

        populate_model ();
    }

    public override void dispose () {
        if (cancellable != null) {
            cancellable.cancel ();
            cancellable = null;
        }

        if (refresh_source_id != 0) {
            GLib.Source.remove (refresh_source_id);
            refresh_source_id = 0;
        }

        expanded_record_id = null;
        records = null;

        base.dispose ();
    }

    ~PasswordsView () {
        if (confirmation_dialog != null)
            confirmation_dialog.remove_weak_pointer ((void**) (&this.confirmation_dialog));
    }

    /* Presents the passwords over @window, with those of the site in its current tab first */
    internal void present_for_window (Ephy.Window window) {
        unowned Ephy.Embed? embed = ((Ephy.EmbedContainer) window).active_child;

        if (embed != null) {
            unowned string? address = embed.web_view.get_address ();

            if (address != null)
                current_origin = Ephy.uri_to_security_origin (address);
        }

        listbox.invalidate_sort ();
        present (window);
    }

    private static void on_search_text_changed_cb (PasswordsView self) {
        self.on_search_text_changed ();
    }

    private void on_search_text_changed () {
        data_view.has_search_results = false;
        current_listbox.invalidate_filter ();
        listbox.invalidate_filter ();
    }

    private static bool on_clear_button_clicked (PasswordsView self) {
        return self.confirm_clear_all ();
    }

    private static bool clear_shortcut_cb (Gtk.Widget widget, GLib.Variant? args) {
        return ((PasswordsView) widget).confirm_clear_all ();
    }

    private bool confirm_clear_all () {
        if (!data_view.has_data)
            return Gdk.EVENT_PROPAGATE;

        if (confirmation_dialog == null) {
            var dialog = confirmation_dialog_construct ();
            confirmation_dialog = dialog;
            confirmation_dialog.add_weak_pointer ((void**) (&this.confirmation_dialog));
            Ephy.message_dialog_present (dialog, Response.CANCEL, false);
        } else {
            confirmation_dialog.present ();
        }

        return Gdk.EVENT_STOP;
    }

    private Granite.MessageDialog confirmation_dialog_construct () {
        var dialog = Ephy.message_dialog_new (this, _("Delete All Passwords?"),
                                              _("This will clear all locally stored passwords, and can not be undone."),
                                              "dialog-warning");

        Ephy.message_dialog_add_button (dialog, _("_Cancel"), Response.CANCEL);
        Ephy.message_dialog_add_button (dialog, _("_Delete"), Response.ACCEPT, "destructive-action");
        dialog.response.connect ((response) => {
            if (response == Response.ACCEPT)
                confirmation_dialog_response_cb ();
        });

        return dialog;
    }

    private void clear_lists () {
        current_listbox.remove_all ();
        listbox.remove_all ();
        current_section.set_visible (false);
        other_heading.set_visible (false);
        other_section.set_visible (true);
    }

    private void confirmation_dialog_response_cb () {
        manager.forget_all ();

        clear_lists ();
        data_view.has_data = false;

        records = null;
    }

    private void forget_operation_finished (GLib.Object? source_object, GLib.AsyncResult result) {
        try {
            ((Ephy.PasswordManager) source_object).forget_finish (result);
        } catch (GLib.Error e) {
            if (!(e is GLib.IOError.CANCELLED)) {
                C.warning ("Failed to forget password: %s", e.message);
                data_view.is_loading = false;
            }
            return;
        }

        /* Repopulate the list */
        data_view.has_data = false;
        populate_model ();
    }

    private void forget (Ephy.PasswordRecord record) {
        manager.forget (record.id, cancellable, forget_operation_finished);

        /* Clear internal state */
        clear_lists ();
        records = null;

        /* Present loading spinner while waiting for the async forget op to finish */
        data_view.is_loading = true;
    }

    // These are static so that the handlers, which are on the view's own rows, do not keep references on it
    private static void connect_forget (Gtk.Button button, Ephy.PasswordRecord record) {
        button.clicked.connect (() => {
            record.get_data<unowned PasswordsView> ("passwords-view").forget (record);
        });
    }

    private static void connect_copy_password (Gtk.Button button, Ephy.PasswordRecord record) {
        button.clicked.connect ((clicked) => {
            unowned string? password = record.password;

            if (password != null) {
                unowned PasswordsView self = (PasswordsView) clicked.get_ancestor (typeof (PasswordsView));
                clicked.get_clipboard ().set_text (password);
                self.data_view.show_toast (_("Password copied"));
            }
        });
    }

    private static void connect_copy_username (Gtk.Button button, Ephy.PasswordRecord record) {
        button.clicked.connect ((clicked) => {
            unowned string? username = record.username;

            if (username != null)
                clicked.get_clipboard ().set_text (username);
        });
    }

    private void on_username_apply (Adw.EntryRow row) {
        unowned Adw.ExpanderRow expander_row = (Adw.ExpanderRow) row.get_ancestor (typeof (Adw.ExpanderRow));
        unowned Ephy.PasswordRecord record = expander_row.get_data<unowned Ephy.PasswordRecord> ("record");
        unowned string new_username = row.get_text ();

        manager.update_record (record, new_username, record.password);

        record.username = new_username;
        expander_row.set_subtitle (new_username);
    }

    private void on_password_apply (Adw.EntryRow row) {
        unowned Adw.ExpanderRow expander_row = (Adw.ExpanderRow) row.get_ancestor (typeof (Adw.ExpanderRow));
        unowned Ephy.PasswordRecord record = expander_row.get_data<unowned Ephy.PasswordRecord> ("record");
        unowned string new_password = row.get_text ();

        manager.update_record (record, record.username, new_password);

        record.password = new_password;
    }

    private static Gtk.Button copy_button (string tooltip) {
        var button = new Gtk.Button.from_icon_name ("edit-copy-symbolic");

        button.set_valign (Gtk.Align.CENTER);
        button.set_tooltip_text (tooltip);
        button.add_css_class ("flat");

        return button;
    }

    private Adw.ExpanderRow create_row (Ephy.PasswordRecord record) {
        var row = new Adw.ExpanderRow ();
        row.set_data<Ephy.PasswordRecord> ("record", record);
        row.set_use_markup (false);
        row.set_title (record.get_origin ());
        unowned string? username = record.username;
        if (username != null)
            row.set_subtitle (username);
        row.set_show_enable_switch (false);

        var button = copy_button (_("Copy password"));
        row.add_suffix (button);
        connect_copy_password (button, record);

        /* Username */
        var username_row = new Adw.EntryRow ();
        username_row.set_title (_("Username"));
        username_row.set_show_apply_button (true);
        username_row.apply.connect (on_username_apply);
        row.add_row (username_row);

        if (username != null)
            username_row.set_text (username);

        button = copy_button (_("Copy username"));
        connect_copy_username (button, record);
        username_row.add_suffix (button);

        /* Password */
        var password_row = new Adw.PasswordEntryRow ();
        password_row.set_title (_("Password"));
        password_row.set_show_apply_button (true);
        password_row.apply.connect (on_password_apply);
        row.add_row (password_row);

        unowned string? password = record.password;
        if (password != null)
            password_row.set_text (password);

        /* Remove button */
        var remove_row = new Adw.ActionRow ();
        row.add_row (remove_row);

        var remove_button = new Gtk.Button.with_label (_("Remove Password"));
        remove_button.set_valign (Gtk.Align.CENTER);
        remove_button.add_css_class ("destructive-action");
        connect_forget (remove_button, record);
        remove_row.add_suffix (remove_button);

        record.set_data<unowned PasswordsView> ("passwords-view", this);

        return row;
    }

    private void populate_model_cb (GLib.Object? source_object, GLib.AsyncResult result) {
        GLib.List<Ephy.PasswordRecord> new_records;
        bool has_current = false;
        bool has_other = false;

        try {
            new_records = ((Ephy.PasswordManager) source_object).query_finish (result);
        } catch (GLib.Error e) {
            if (!(e is GLib.IOError.CANCELLED)) {
                C.warning ("Failed to query passwords: %s", e.message);
                data_view.is_loading = false;
            }
            return;
        }

        data_view.is_loading = false;

        current_listbox.remove_all ();
        listbox.remove_all ();
        records = null;

        foreach (unowned Ephy.PasswordRecord record in new_records) {
            var row = create_row (record);

            if (current_origin != null && record.get_origin () == current_origin) {
                current_listbox.append (row);
                has_current = true;
            } else {
                listbox.append (row);
                has_other = true;
            }

            if (expanded_record_id != null && expanded_record_id == record.id)
                row.set_expanded (true);
        }

        expanded_record_id = null;

        current_section.set_visible (has_current);
        other_heading.set_visible (has_current && has_other);
        other_section.set_visible (has_other);

        if (new_records != null)
            data_view.has_data = true;

        records = (owned) new_records;

        on_search_text_changed ();
    }

    private void populate_model () {
        assert (!data_view.has_data);

        data_view.is_loading = true;

        /* Ask for all password records. */
        manager.query (null, null, null, null, null, null, false, cancellable, populate_model_cb);
    }

    private static unowned Adw.ExpanderRow? find_expanded_row (Gtk.ListBox list_box) {
        for (unowned Gtk.Widget? child = list_box.get_first_child (); child != null; child = child.get_next_sibling ()) {
            unowned Adw.ExpanderRow? row = child as Adw.ExpanderRow;

            if (row != null && row.get_expanded ())
                return row;
        }

        return null;
    }

    private bool refresh_passwords_cb () {
        refresh_source_id = 0;

        /* Rebuilding the list discards text the user is currently typing,
         * so postpone the refresh while an entry in the list has focus.
         */
        unowned Gtk.Root? root = get_root ();
        unowned Gtk.Widget? focus = root != null ? root.get_focus () : null;
        if (focus != null && focus is Gtk.Editable &&
            (focus.is_ancestor (current_listbox) || focus.is_ancestor (listbox))) {
            schedule_passwords_refresh ();
            return GLib.Source.REMOVE;
        }

        expanded_record_id = null;
        unowned Adw.ExpanderRow? expanded = find_expanded_row (current_listbox) ?? find_expanded_row (listbox);
        if (expanded != null)
            expanded_record_id = expanded.get_data<unowned Ephy.PasswordRecord> ("record").id;

        data_view.has_data = false;
        populate_model ();

        return GLib.Source.REMOVE;
    }

    private void schedule_passwords_refresh () {
        /* Importing a CSV file or merging a sync updates one record per signal,
         * so coalesce bursts into a single refresh.
         */
        if (refresh_source_id != 0)
            return;

        refresh_source_id = GLib.Timeout.add (100, refresh_passwords_cb);
        GLib.Source.set_name_by_id (refresh_source_id, "[oculus-web] refresh_passwords_cb");
    }

    private void password_modified_cb (Ephy.PasswordRecord record) {
        schedule_passwords_refresh ();
    }

    private void password_deleted_cb (Ephy.PasswordRecord record) {
        schedule_passwords_refresh ();
    }

    private static bool password_filter (Gtk.ListBoxRow row, void* user_data) {
        unowned PasswordsView self = (PasswordsView) user_data;
        unowned Ephy.PasswordRecord record = row.get_data<unowned Ephy.PasswordRecord> ("record");
        bool visible = false;
        unowned string? search_text = self.data_view.search_text;

        if (search_text == null)
            return true;

        unowned string? origin = record.get_origin ();
        unowned string? username = record.username;

        if (origin != null && origin.last_index_of (search_text) >= 0)
            visible = true;
        else if (username != null && username.last_index_of (search_text) >= 0)
            visible = true;

        if (visible)
            self.data_view.has_search_results = true;

        return visible;
    }

    private static int password_sort (Gtk.ListBoxRow row1, Gtk.ListBoxRow row2, void* user_data) {
        unowned PasswordsView self = (PasswordsView) user_data;
        unowned string? origin1 = row1.get_data<unowned Ephy.PasswordRecord> ("record").get_origin ();
        unowned string? origin2 = row2.get_data<unowned Ephy.PasswordRecord> ("record").get_origin ();

        if (self.current_origin != null) {
            bool match1 = origin1 == self.current_origin;
            bool match2 = origin2 == self.current_origin;

            if (match1 != match2)
                return match1 ? -1 : 1;
        }

        return GLib.strcmp (origin1, origin2);
    }
}

public void passwords_show (Ephy.Window window) {
    var view = new PasswordsView ();

    view.present_for_window (window);
}

}
