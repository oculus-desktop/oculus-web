/* -*- Mode: C; tab-width: 2; indent-tabs-mode: nil; c-basic-offset: 2 -*- */
/*
 *  Copyright © 2013 Red Hat, Inc.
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

/* A row of the website data list: a kind of data, or one site's data of that kind */
public class ClearDataItem : GLib.Object {
    public bool active { get; set; }
    public string name { get; construct; }
    public int index;  /* of the kind of data */
    public WebKit.WebsiteData? data;
    public unowned ClearDataItem? parent;
    public GLib.ListStore? children;          /* kinds only */
    public Gtk.FilterListModel? matching;     /* the children the search finds */

    public ClearDataItem (string name, int index, bool active) {
        Object (name: name);
        this.index = index;
        this.active = active;
    }

    public void add (ClearDataItem child) {
        child.parent = this;
        children.append (child);
    }

    /* A kind sets all its sites; a site leaves its kind checked only while all of them are */
    public void toggle () {
        active = !active;

        if (children != null) {
            for (uint i = 0; i < children.get_n_items (); i++)
                ((ClearDataItem) children.get_item (i)).active = active;
        } else if (!active) {
            parent.active = false;
        } else {
            for (uint i = 0; i < parent.children.get_n_items (); i++) {
                if (!((ClearDataItem) parent.children.get_item (i)).active)
                    return;
            }
            parent.active = true;
        }
    }
}

/* A list row: the expander, then a checkbox naming the item */
private class ClearDataRow : Adw.Bin {
    public Gtk.TreeExpander expander;
    public Gtk.CheckButton check;
    public ClearDataItem? item;
    private GLib.Binding? binding;

    construct {
        check = new Gtk.CheckButton ();
        expander = new Gtk.TreeExpander ();
        expander.child = check;
        expander.margin_top = 6;
        expander.margin_bottom = 6;
        expander.margin_start = 6;
        expander.margin_end = 12;
        child = expander;
    }

    public void bind (Gtk.TreeListRow row) {
        item = (ClearDataItem) row.item;
        expander.list_row = row;
        check.label = item.name;
        binding = item.bind_property ("active", check, "active", GLib.BindingFlags.SYNC_CREATE);
    }

    public void unbind () {
        if (binding != null)
            binding.unbind ();
        binding = null;
        item = null;
        expander.list_row = null;
    }
}

/* The website data page of the preferences, clear-data-view.blp */
public class ClearDataView : Adw.NavigationPage {
    /* Non-persistent data types are not managed by this dialog: MEMORY_CACHE and SESSION_STORAGE */
    private const WebKit.WebsiteDataTypes PERSISTENT_DATA_TYPES =
        WebKit.WebsiteDataTypes.COOKIES |
        WebKit.WebsiteDataTypes.DISK_CACHE |
        WebKit.WebsiteDataTypes.OFFLINE_APPLICATION_CACHE |
        WebKit.WebsiteDataTypes.LOCAL_STORAGE |
        WebKit.WebsiteDataTypes.INDEXEDDB_DATABASES |
        WebKit.WebsiteDataTypes.HSTS_CACHE |
        WebKit.WebsiteDataTypes.ITP |
        WebKit.WebsiteDataTypes.DEVICE_ID_HASH_SALT |
        WebKit.WebsiteDataTypes.SERVICE_WORKER_REGISTRATIONS |
        WebKit.WebsiteDataTypes.DOM_CACHE;

    private const int N_ENTRIES = 10;

    // The bits of the active-clear-data-items setting, with the data type and name of each
    private const int[] DATA_IDS = {
        0x001, 0x002, 0x004, 0x008, 0x010, 0x020, 0x040, 0x080, 0x100, 0x200
    };

    private const WebKit.WebsiteDataTypes[] DATA_TYPES = {
        WebKit.WebsiteDataTypes.COOKIES,
        WebKit.WebsiteDataTypes.DISK_CACHE,
        WebKit.WebsiteDataTypes.LOCAL_STORAGE,
        WebKit.WebsiteDataTypes.OFFLINE_APPLICATION_CACHE,
        WebKit.WebsiteDataTypes.INDEXEDDB_DATABASES,
        WebKit.WebsiteDataTypes.HSTS_CACHE,
        WebKit.WebsiteDataTypes.ITP,
        WebKit.WebsiteDataTypes.DEVICE_ID_HASH_SALT,
        WebKit.WebsiteDataTypes.SERVICE_WORKER_REGISTRATIONS,
        WebKit.WebsiteDataTypes.DOM_CACHE
    };

    private const string[] DATA_NAMES = {
        N_("Cookies"),
        N_("HTTP disk cache"),
        N_("Local storage data"),
        N_("Offline web application cache"),
        N_("IndexedDB databases"),
        N_("HSTS policies cache"),
        N_("Intelligent Tracking Prevention data"),
        N_("MediaDevices device IDs"),
        N_("ServiceWorker registrations"),
        N_("CacheStorage data")
    };

    private unowned Ephy.DataView data_view;
    private unowned Gtk.ListView list_view;
    private GLib.ListStore kinds;
    private Gtk.CustomFilter filter;
    private Gtk.TreeListModel tree;

    private GLib.Cancellable? cancellable;

    class construct {
        set_template_from_resource ("/com/oculusdesktop/web/gtk/clear-data-view.ui");

        typeof (Granite.HeaderLabel).ensure ();

        bind_template_child_full ("data_view", false, 0);
        bind_template_child_full ("list_view", false, 0);

        bind_template_callback_full ("on_clear_button_clicked", (GLib.Callback) on_clear_button_clicked);
        bind_template_callback_full ("search_text_changed_cb", (GLib.Callback) search_text_changed_cb);

        add_binding (Gdk.Key.Delete, Gdk.ModifierType.SHIFT_MASK, clear_shortcut_cb, null);
    }

    construct {
        init_template ();

        data_view = (Ephy.DataView) get_template_child (typeof (ClearDataView), "data_view");
        list_view = (Gtk.ListView) get_template_child (typeof (ClearDataView), "list_view");

        kinds = new GLib.ListStore (typeof (ClearDataItem));

        /* The filter holds no reference to the view, which holds the filter through its models */
        unowned Ephy.DataView view = data_view;
        filter = new Gtk.CustomFilter ((object) => {
            unowned string? search_text = view.search_text;
            return search_text == null || search_text == "" || ((ClearDataItem) object).name.contains (search_text);
        });

        tree = new Gtk.TreeListModel (kinds, false, false, (object) => ((ClearDataItem) object).matching);

        var factory = new Gtk.SignalListItemFactory ();
        factory.setup.connect ((object) => {
            var list_item = (Gtk.ListItem) object;
            var row = new ClearDataRow ();

            list_item.activatable = false;
            list_item.child = row;
            connect_row (row);
        });
        factory.bind.connect ((object) => {
            var list_item = (Gtk.ListItem) object;
            ((ClearDataRow) list_item.child).bind ((Gtk.TreeListRow) list_item.item);
        });
        factory.unbind.connect ((object) => ((ClearDataRow) ((Gtk.ListItem) object).child).unbind ());

        list_view.model = new Gtk.NoSelection (tree);
        list_view.factory = factory;

        data_view.is_loading = true;

        cancellable = new GLib.Cancellable ();

        fetch_website_data ();
    }

    private void connect_row (ClearDataRow row) {
        unowned ClearDataRow unowned_row = row;

        /* "toggled" also follows the item; only a difference from it is the user's doing */
        row.check.toggled.connect (() => {
            var item = unowned_row.item;

            if (item != null && unowned_row.check.active != item.active)
                item_toggled (item);
        });
    }

    public override void dispose () {
        if (cancellable != null) {
            cancellable.cancel ();
            cancellable = null;
        }

        base.dispose ();
    }

    private static unowned WebKit.WebsiteDataManager get_website_data_manager () {
        return Ephy.EmbedShell.get_default ().get_network_session ().get_website_data_manager ();
    }

    private void fetch_website_data () {
        unowned WebKit.WebsiteDataManager manager = get_website_data_manager ();

        manager.fetch.begin (PERSISTENT_DATA_TYPES, cancellable, (obj, res) => {
            website_data_fetched (manager, res);
        });
    }

    private void website_data_fetched (WebKit.WebsiteDataManager manager, GLib.AsyncResult result) {
        GLib.List<WebKit.WebsiteData>? data_list = null;

        try {
            data_list = manager.fetch.end (result);
        } catch (GLib.IOError.CANCELLED e) {
            return;
        } catch (GLib.Error e) {
        }

        data_view.is_loading = false;

        if (data_list == null) {
            data_view.has_data = false;
            return;
        }

        data_view.has_data = true;
        int active_items = Ephy.settings_get (Prefs.EPHY_PREFS_SCHEMA).get_int (Prefs.EPHY_PREFS_ACTIVE_CLEAR_DATA_ITEMS);

        for (int i = 0; i < N_ENTRIES; i++) {
            bool active = (active_items & DATA_IDS[i]) != 0;
            var kind = new ClearDataItem (_(DATA_NAMES[i]), i, active);
            kind.children = new GLib.ListStore (typeof (ClearDataItem));
            kind.matching = new Gtk.FilterListModel (kind.children, filter);

            foreach (unowned WebKit.WebsiteData data in data_list) {
                if ((data.get_types () & DATA_TYPES[i]) == 0)
                    continue;

                var site = new ClearDataItem (data.get_name () ?? "", i, active);
                site.data = data;
                kind.add (site);
            }

            if (kind.children.get_n_items () > 0)
                kinds.append (kind);
        }
    }

    private static bool on_clear_button_clicked (ClearDataView self) {
        return self.clear_selected ();
    }

    private static bool clear_shortcut_cb (Gtk.Widget widget, GLib.Variant? args) {
        return ((ClearDataView) widget).clear_selected ();
    }

    private bool clear_selected () {
        WebKit.WebsiteDataTypes types_to_clear = 0;
        var data_to_remove = new GLib.List<WebKit.WebsiteData> ();
        WebKit.WebsiteDataTypes types_to_remove = 0;

        if (kinds.get_n_items () == 0 || !data_view.has_data)
            return Gdk.EVENT_PROPAGATE;

        for (uint i = 0; i < kinds.get_n_items (); i++) {
            var kind = (ClearDataItem) kinds.get_item (i);

            /* A whole kind goes only if the search hides none of it */
            if (kind.active && kind.matching.get_n_items () == kind.children.get_n_items ()) {
                types_to_clear |= DATA_TYPES[kind.index];
                continue;
            }

            for (uint j = 0; j < kind.matching.get_n_items (); j++) {
                var site = (ClearDataItem) kind.matching.get_item (j);

                if (site.active) {
                    data_to_remove.prepend (site.data);
                    types_to_remove |= DATA_TYPES[kind.index];
                }
            }
        }

        if (types_to_clear != 0)
            get_website_data_manager ().clear.begin (types_to_clear, 0, null);

        if (types_to_remove != 0)
            get_website_data_manager ().remove.begin (types_to_remove, data_to_remove, null);

        if (types_to_clear != 0 || types_to_remove != 0) {
            data_view.show_toast (_("Data cleared"));
        }

        /* Reload tree */
        data_view.is_loading = true;
        kinds.remove_all ();
        fetch_website_data ();

        return Gdk.EVENT_STOP;
    }

    private bool any_item_checked () {
        for (uint i = 0; i < kinds.get_n_items (); i++) {
            var kind = (ClearDataItem) kinds.get_item (i);

            if (kind.active)
                return true;

            for (uint j = 0; j < kind.matching.get_n_items (); j++) {
                if (((ClearDataItem) kind.matching.get_item (j)).active)
                    return true;
            }
        }

        return false;
    }

    private void item_toggled (ClearDataItem item) {
        item.toggle ();

        /* Which kinds are checked is remembered */
        if (item.children != null) {
            unowned GLib.Settings settings = Ephy.settings_get (Prefs.EPHY_PREFS_SCHEMA);
            int active_items = settings.get_int (Prefs.EPHY_PREFS_ACTIVE_CLEAR_DATA_ITEMS);

            if (item.active)
                active_items |= DATA_IDS[item.index];
            else
                active_items &= ~DATA_IDS[item.index];

            settings.set_int (Prefs.EPHY_PREFS_ACTIVE_CLEAR_DATA_ITEMS, active_items);
        }

        data_view.can_clear = any_item_checked ();
    }

    private static void search_text_changed_cb (ClearDataView self) {
        self.filter.changed (Gtk.FilterChange.DIFFERENT);

        /* Show what was found */
        unowned string? search_text = self.data_view.search_text;
        if (search_text == null || search_text == "")
            return;

        /* From the last kind, so that opening one does not move those still to come */
        for (int i = (int) self.kinds.get_n_items () - 1; i >= 0; i--) {
            if (((ClearDataItem) self.kinds.get_item (i)).matching.get_n_items () > 0)
                self.tree.get_child_row (i).expanded = true;
        }
    }
}
