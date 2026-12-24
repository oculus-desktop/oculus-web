/* ephy-search-engine-row.vala
 *
 * Copyright 2020 vanadiae <vanadiae35@gmail.com>
 *
 * This program is free software: you can redistribute it and/or modify
 * it under the terms of the GNU General Public License as published by
 * the Free Software Foundation, either version 3 of the License, or
 * (at your option) any later version.
 *
 * This program is distributed in the hope that it will be useful,
 * but WITHOUT ANY WARRANTY; without even the implied warranty of
 * MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 * GNU General Public License for more details.
 *
 * You should have received a copy of the GNU General Public License
 * along with this program.  If not, see <http://www.gnu.org/licenses/>.
 *
 * SPDX-License-Identifier: GPL-3.0-or-later
 */

namespace Ephy {

/* One search engine of the list, with a button to edit it, search-engine-row.blp */
public sealed class SearchEngineRow : Adw.ActionRow {
    public unowned Ephy.SearchEngine search_engine { private get; construct; }

    class construct {
        set_template_from_resource ("/com/oculusdesktop/web/gtk/search-engine-row.ui");

        bind_template_callback_full ("on_edit_button_clicked", (GLib.Callback) on_edit_button_clicked);
    }

    construct {
        init_template ();

        assert (search_engine != null);

        set_use_markup (false);
        set_title (search_engine.name);

        /* We can't directly bind that in the UI file because there's issues with
         * properties bindings that involve the root widget (the <template> root one).
         */
        search_engine.bind_property ("name", this, "title", GLib.BindingFlags.SYNC_CREATE);

        if (search_engine.suggestions_url == null)
            set_subtitle (_("No search suggestions"));
    }

    /* @search_engine must already exist in the search engine manager */
    public SearchEngineRow (Ephy.SearchEngine search_engine) {
        GLib.Object (search_engine: search_engine);
    }

    public unowned Ephy.SearchEngine get_engine () {
        return search_engine;
    }

    private static void on_edit_button_clicked (Gtk.Button button, SearchEngineRow row) {
        unowned Adw.PreferencesDialog prefs_dialog = (Adw.PreferencesDialog) row.get_ancestor (typeof (Adw.PreferencesDialog));
        unowned Ephy.SearchEngineManager manager = Ephy.EmbedShell.get_default ().get_search_engine_manager ();

        prefs_dialog.push_subpage (new PrefsSearchEnginePage (row.search_engine, manager, false));
    }
}

}
