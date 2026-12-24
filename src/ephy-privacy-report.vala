/* -*- Mode: C; tab-width: 2; indent-tabs-mode: nil; c-basic-offset: 2 -*- */
/*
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

public sealed class PrivacyReport : Adw.Dialog {
    private unowned Adw.HeaderBar headerbar;
    private unowned Adw.NavigationView navigation_view;
    private unowned Gtk.Stack stack;
    private unowned Adw.PreferencesPage website_prefs_page;
    private unowned Adw.PreferencesPage tracker_prefs_page;
    private unowned Gtk.ListBox website_listbox;
    private unowned Gtk.ListBox tracker_listbox;
    private unowned Adw.NavigationPage details_page;
    private unowned Adw.PreferencesPage details_prefs_page;
    private unowned Gtk.ListBox details_listbox;

    private GLib.HashTable<string, GenericArray<string>>? website_table;
    private GLib.HashTable<string, GenericArray<string>>? tracker_table;

    class construct {
        typeof (Granite.Placeholder).ensure ();
        set_template_from_resource ("/com/oculusdesktop/web/gtk/privacy-report.ui");

        bind_template_child_full ("website_listbox", false, 0);
        bind_template_child_full ("no_trackers_placeholder", false, 0);
        bind_template_child_full ("tracker_listbox", false, 0);
        bind_template_child_full ("stack", false, 0);
        bind_template_child_full ("website_prefs_page", false, 0);
        bind_template_child_full ("tracker_prefs_page", false, 0);
        bind_template_child_full ("navigation_view", false, 0);
        bind_template_child_full ("headerbar", false, 0);
        bind_template_child_full ("details_page", false, 0);
        bind_template_child_full ("details_listbox", false, 0);
        bind_template_child_full ("details_prefs_page", false, 0);

        bind_template_callback_full ("on_website_listbox_activated", (GLib.Callback) on_website_listbox_activated);
        bind_template_callback_full ("on_tracker_listbox_activated", (GLib.Callback) on_tracker_listbox_activated);
    }

    construct {
        init_template ();
        var no_trackers = (Granite.Placeholder) get_template_child (typeof (PrivacyReport), "no_trackers_placeholder");
        no_trackers.icon = new GLib.ThemedIcon ("ephy-shield-half-symbolic");
        website_listbox = (Gtk.ListBox) get_template_child (typeof (PrivacyReport), "website_listbox");
        tracker_listbox = (Gtk.ListBox) get_template_child (typeof (PrivacyReport), "tracker_listbox");
        stack = (Gtk.Stack) get_template_child (typeof (PrivacyReport), "stack");
        website_prefs_page = (Adw.PreferencesPage) get_template_child (typeof (PrivacyReport), "website_prefs_page");
        tracker_prefs_page = (Adw.PreferencesPage) get_template_child (typeof (PrivacyReport), "tracker_prefs_page");
        navigation_view = (Adw.NavigationView) get_template_child (typeof (PrivacyReport), "navigation_view");
        headerbar = (Adw.HeaderBar) get_template_child (typeof (PrivacyReport), "headerbar");
        details_page = (Adw.NavigationPage) get_template_child (typeof (PrivacyReport), "details_page");
        details_listbox = (Gtk.ListBox) get_template_child (typeof (PrivacyReport), "details_listbox");
        details_prefs_page = (Adw.PreferencesPage) get_template_child (typeof (PrivacyReport), "details_prefs_page");

        website_table = new GLib.HashTable<string, GenericArray<string>> (str_hash, str_equal);
        tracker_table = new GLib.HashTable<string, GenericArray<string>> (str_hash, str_equal);
    }

    public override void dispose () {
        website_table = null;
        tracker_table = null;

        base.dispose ();
    }

    private void add_details_domains (GenericArray<string> domains) {
        details_listbox.remove_all ();

        for (int i = 0; i < domains.length; i++) {
            var row = new Adw.ActionRow ();
            row.set_use_markup (false);
            row.set_title (domains[i]);
            details_listbox.append (row);
        }
    }

    private static void on_website_listbox_activated (Gtk.ListBox box, Gtk.ListBoxRow row, PrivacyReport self) {
        unowned string name = ((Adw.ActionRow) row).get_title ();
        unowned GenericArray<string> domains = self.website_table.lookup (name);

        self.details_prefs_page.set_description (_("Blocked trackers on this site"));

        self.details_page.set_title (name);

        self.add_details_domains (domains);

        self.navigation_view.push_by_tag ("details");
    }

    private static void on_tracker_listbox_activated (Gtk.ListBox box, Gtk.ListBoxRow row, PrivacyReport self) {
        unowned string name = ((Adw.ActionRow) row).get_title ();
        unowned GenericArray<string> domains = self.tracker_table.lookup (name);

        self.details_prefs_page.set_description (_("Sites this tracker was found on"));
        self.details_page.set_title (name);

        self.add_details_domains (domains);

        self.navigation_view.push_by_tag ("details");
    }

    private static void add_domain_rows (GLib.HashTable<string, GenericArray<string>> table, Gtk.ListBox listbox) {
        table.foreach ((key, array) => {
            var row = new Adw.ActionRow ();
            row.set_use_markup (false);
            row.set_title (key);
            row.set_activatable (true);
            var count = new Gtk.Label (array.length.to_string ());
            count.add_css_class ("dim-label");
            row.add_suffix (count);

            row.add_suffix (new Gtk.Image.from_icon_name ("go-next-symbolic"));

            listbox.append (row);
        });

        set_domain_sort (listbox, table);
    }

    /* A function of its own: the list box holds the sort function, which must not hold the list box */
    private static void set_domain_sort (Gtk.ListBox listbox, GLib.HashTable<string, GenericArray<string>> table) {
        listbox.set_sort_func ((row1, row2) => {
            int n1 = table.lookup (((Adw.ActionRow) row1).get_title ()).length;
            int n2 = table.lookup (((Adw.ActionRow) row2).get_title ()).length;

            if (n1 < n2)
                return 1;

            if (n1 > n2)
                return -1;

            return 0;
        });
        listbox.invalidate_sort ();
    }

    private static void add_domain (GLib.HashTable<string, GenericArray<string>> table, string key, string domain) {
        unowned GenericArray<string>? array = table.lookup (key);

        if (array != null) {
            array.add (domain);
        } else {
            var domains = new GenericArray<string> ();
            domains.add (domain);
            table.insert (key, domains);
        }
    }

    private void fill (GLib.List<WebKit.ITPThirdParty> summary) {
        /* Create website and tracker tables */
        foreach (unowned WebKit.ITPThirdParty tp in summary) {
            foreach (unowned WebKit.ITPFirstParty fp in tp.get_first_parties ()) {
                if (!fp.get_website_data_access_allowed ()) {
                    unowned string fp_domain = fp.get_domain ();
                    unowned string tp_domain = tp.get_domain ();

                    /* Websites */
                    add_domain (website_table, fp_domain, tp_domain);
                    /* Tracker */
                    add_domain (tracker_table, tp_domain, fp_domain);
                }
            }
        }

        /* Add tables to widgets */
        add_domain_rows (website_table, website_listbox);
        add_domain_rows (tracker_table, tracker_listbox);

        uint length = summary.length ();
        string description = ngettext ("Oculus Web prevented %u tracker from following you across websites", "Oculus Web prevented %u trackers from following you across websites", length).printf (length);
        website_prefs_page.set_description (description);
        tracker_prefs_page.set_description (description);

        if (length == 0) {
            stack.set_visible_child_name ("no-trackers-page");
            headerbar.set_title_widget (null);
        }
    }

    [CCode (cname = "ephy_privacy_report_show")]
    public static void show_report (Ephy.Window window) {
        unowned WebKit.NetworkSession network_session = Ephy.EmbedShell.get_default ().get_network_session ();
        unowned WebKit.WebsiteDataManager data_manager = network_session.get_website_data_manager ();

        data_manager.get_itp_summary.begin (null, (object, result) => {
            var manager = (WebKit.WebsiteDataManager) object;

            try {
                var summary = manager.get_itp_summary.end (result);
                var self = (PrivacyReport) GLib.Object.new (typeof (PrivacyReport));

                self.fill (summary);
                self.present (window);
            } catch (GLib.Error e) {
                C.warning ("Could not fetch ITP summary: %s", e.message);
            }
        });
    }
}

}
