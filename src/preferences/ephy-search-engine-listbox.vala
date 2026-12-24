/* -*- Mode: C; tab-width: 2; indent-tabs-mode: nil; c-basic-offset: 2 -*- */

namespace Ephy {

/* The list of search engines of the general page, search-engine-listbox.blp */
public sealed class SearchEngineListBox : Adw.Bin {
    private unowned Gtk.ListBox list;

    private unowned Ephy.SearchEngineManager manager;

    public signal void add_search_engine_row_activated ();

    class construct {
        set_template_from_resource ("/com/oculusdesktop/web/gtk/search-engine-listbox.ui");

        bind_template_child_full ("list", false, 0);
    }

    construct {
        manager = Ephy.EmbedShell.get_default ().get_search_engine_manager ();

        init_template ();

        list = (Gtk.ListBox) get_template_child (typeof (SearchEngineListBox), "list");

        var store = new GLib.ListStore (typeof (GLib.ListModel));
        store.append (manager);

        // one more item, which becomes the "add" row
        var store_b = new GLib.ListStore (typeof (Adw.ActionRow));
        store_b.append (new Adw.ActionRow ());
        store.append (store_b);

        var flatten_list = new Gtk.FlattenListModel (store);

        PrefsC.list_box_bind_model (list, flatten_list, list_box_create_row_func, (void*) this, null);

        /* When the row's radio button gets parented all the way up to the window,
         * it seems like GTK sets one of the radio button in the group as clicked,
         * but messes things up somewhere. Whatever we do to click or not click this
         * particular radio button when creating our row widget depending on whether
         * it is the default engine, all the rows end up not "ticked". To circumvent
         * this, just trick the manager into sending a dummy notify:: signal so that
         * the row which matches the default engine updates its own radio button state.
         * This is the cleanest way I found to workaround the issue.
         */
        manager.default_engine = manager.default_engine;
    }

    private static Gtk.Widget list_box_create_row_func (GLib.Object item, void* user_data) {
        if (item is Ephy.SearchEngine)
            return new SearchEngineRow ((Ephy.SearchEngine) item);

        var action_row = new Adw.ButtonRow ();
        connect_add_row (action_row, (SearchEngineListBox) user_data);
        action_row.set_start_icon_name ("list-add-symbolic");
        action_row.set_use_underline (true);
        action_row.set_title (_("A_dd Search Engine"));

        return action_row;
    }

    private static void connect_add_row (Adw.ButtonRow row, SearchEngineListBox self) {
        row.activated.connect (self.on_add_button_activated);
    }

    private void on_add_button_activated () {
        add_search_engine_row_activated ();
    }

    public unowned SearchEngineRow? find_row_for_engine (Ephy.SearchEngine engine) {
        unowned Gtk.ListBoxRow? row;
        int i = 0;

        while ((row = list.get_row_at_index (i++)) != null) {
            unowned SearchEngineRow? engine_row = row as SearchEngineRow;

            if (engine_row != null && engine_row.get_engine () == engine)
                return engine_row;
        }

        return null;
    }
}

}
