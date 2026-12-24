/* -*- Mode: Vala; indent-tabs-mode: nil; tab-width: 4 -*- */
/*
 *  Copyright © 2011 Igalia S.L.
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

// Everything here runs on the history thread
namespace Ephy {
    internal bool history_service_initialize_hosts_table (HistoryService self) {
        if (self.history_database.table_exists ("hosts"))
            return true;

        try {
            self.history_database.execute ("CREATE TABLE hosts (" +
                                           "id INTEGER PRIMARY KEY," +
                                           "url LONGVARCAR," +
                                           "title LONGVARCAR," +
                                           "visit_count INTEGER DEFAULT 0 NOT NULL," +
                                           "zoom_level REAL DEFAULT 0.0)");
        } catch (GLib.Error e) {
            C.warning ("Could not create hosts table: %s", e.message);
            return false;
        }
        return true;
    }

    internal void history_service_add_host_row (HistoryService self, HistoryHost host) {
        self.assert_history_thread ();
        GLib.assert (self.history_database != null);

        unowned SQLiteStatement statement;
        try {
            statement = self.get_cached_statement (HistoryStatement.ADD_HOST_ROW);
        } catch (GLib.Error e) {
            C.warning ("Could not build hosts table addition statement: %s", e.message);
            return;
        }

        try {
            statement.bind_string (0, host.url);
            statement.bind_string (1, host.title);
            statement.bind_int (2, host.visit_count);
            statement.bind_double (3, host.zoom_level);
            statement.step ();
        } catch (GLib.Error e) {
            C.warning ("Could not insert host into hosts table: %s", e.message);
            return;
        }
        host.id = (int) self.history_database.get_last_insert_id ();
    }

    internal void history_service_update_host_row (HistoryService self, HistoryHost host) {
        self.assert_history_thread ();
        GLib.assert (self.history_database != null);

        unowned SQLiteStatement statement;
        try {
            statement = self.get_cached_statement (HistoryStatement.UPDATE_HOST_ROW);
        } catch (GLib.Error e) {
            C.warning ("Could not build hosts table modification statement: %s", e.message);
            return;
        }

        try {
            statement.bind_string (0, host.url);
            statement.bind_string (1, host.title);
            statement.bind_int (2, host.visit_count);
            statement.bind_double (3, host.zoom_level);
            statement.bind_int (4, host.id);
        } catch (GLib.Error e) {
            C.warning ("Could not modify host in hosts table: %s", e.message);
            return;
        }

        try {
            statement.step ();
        } catch (GLib.Error e) {
            C.warning ("Could not modify URL in urls table: %s", e.message);
        }
    }

    private HistoryHost? history_service_get_host_row (HistoryService self, string host_string) {
        self.assert_history_thread ();
        GLib.assert (self.history_database != null);

        unowned SQLiteStatement statement;
        try {
            statement = self.get_cached_statement (HistoryStatement.GET_HOST_ROW_FOR_URL);
        } catch (GLib.Error e) {
            C.warning ("Could not build hosts query statement: %s", e.message);
            return null;
        }

        try {
            statement.bind_string (0, host_string);
        } catch (GLib.Error e) {
            C.warning ("Could not build hosts table query statement: %s", e.message);
            return null;
        }

        try {
            if (!statement.step ())
                return null;
        } catch (GLib.Error e) {
            return null;
        }

        return create_host_from_statement (statement);
    }

    private HistoryHost create_host_from_statement (SQLiteStatement statement) {
        var host = new HistoryHost (statement.get_column_as_string (1),
                                    statement.get_column_as_string (2),
                                    statement.get_column_as_int (3),
                                    statement.get_column_as_double (4));
        host.id = statement.get_column_as_int (0);
        return host;
    }

    internal GLib.List<HistoryHost> history_service_get_all_hosts (HistoryService self) {
        self.assert_history_thread ();
        GLib.assert (self.history_database != null);

        var hosts = new GLib.List<HistoryHost> ();
        unowned SQLiteStatement statement;
        try {
            statement = self.get_cached_statement (HistoryStatement.GET_ALL_HOSTS);
        } catch (GLib.Error e) {
            C.warning ("Could not build hosts query statement: %s", e.message);
            return hosts;
        }

        try {
            while (statement.step ())
                hosts.prepend (create_host_from_statement (statement));
        } catch (GLib.Error e) {
            C.warning ("Could not execute hosts table query statement: %s", e.message);
        }

        hosts.reverse ();
        return hosts;
    }

    internal GLib.List<HistoryHost> history_service_find_host_rows (HistoryService self, HistoryQuery query) {
        self.assert_history_thread ();
        GLib.assert (self.history_database != null);

        var sql = new GLib.StringBuilder ("SELECT " +
                                          "DISTINCT hosts.id, " +
                                          "hosts.url, " +
                                          "hosts.title, " +
                                          "hosts.visit_count, " +
                                          "hosts.zoom_level " +
                                          "FROM " +
                                          "hosts ");

        // In either of these cases we need to at least join with the urls table.
        if (query.substring_list != null || query.from > 0 || query.to > 0)
            sql.append ("JOIN urls on hosts.id = urls.host ");

        // In these cases, we additionally need to join with the visits table.
        if (query.from > 0 || query.to > 0) {
            sql.append ("JOIN visits on urls.id = visits.url WHERE ");
            if (query.from > 0)
                sql.append ("visits.visit_time >= ? AND ");
            if (query.to > 0)
                sql.append ("visits.visit_time <= ? AND ");
        } else {
            sql.append ("WHERE ");
        }

        for (unowned GLib.List<string>? l = query.substring_list; l != null; l = l.next)
            sql.append ("(hosts.url LIKE ? OR hosts.title LIKE ? OR " +
                        "urls.url LIKE ? OR urls.title LIKE ?) AND ");

        sql.append ("1 ");

        var hosts = new GLib.List<HistoryHost> ();
        SQLiteStatement statement;
        try {
            statement = self.history_database.create_statement (sql.str, SQLiteStatementLifetime.SHORT_LIVED);
            int i = 0;
            if (query.from > 0)
                statement.bind_int64 (i++, query.from);
            if (query.to > 0)
                statement.bind_int64 (i++, query.to);
            for (unowned GLib.List<string>? l = query.substring_list; l != null; l = l.next) {
                string pattern = sqlite_create_match_pattern (l.data);
                int j = 4;
                while (j-- > 0) {
                    // The bitwise operation ensures we only skip two characters for titles.
                    statement.bind_string (i++, pattern.offset (2 * ((j + 1) & 1)));
                }
            }
        } catch (GLib.Error e) {
            C.warning ("Could not build hosts table query statement: %s", e.message);
            return hosts;
        }

        try {
            while (statement.step ())
                hosts.prepend (create_host_from_statement (statement));
        } catch (GLib.Error e) {
            C.warning ("Could not execute hosts table query statement: %s", e.message);
        }

        hosts.reverse ();
        return hosts;
    }

    // Inspired from ephy-history.c
    private GLib.List<string> get_hostname_and_locations (string? url, out string hostname) {
        var locations = new GLib.List<string> ();
        string? scheme = null;
        string? name = null;

        if (url != null) {
            scheme = GLib.Uri.parse_scheme (url);
            name = string_get_host_name (url);
        }

        // Build an host name
        if (scheme != null && scheme == "file") {
            name = "Local files";
            locations.append (url);
        } else if (scheme == null || name == null) {
            name = "Others";
            locations.append ("about:blank");
        } else {
            // If scheme is https, we still fake http.
            if (scheme == "https")
                locations.append ("http://" + name + "/");

            // We append the real address
            locations.append (scheme + "://" + name + "/");

            // and also a fake www-modified address if it's http or https.
            if (scheme.has_prefix ("http")) {
                string other = name.has_prefix ("www.") ? name.substring (4) : "www." + name;
                locations.append ("http://" + other + "/");
            }
        }

        hostname = name;
        return locations;
    }

    internal HistoryHost history_service_get_host_row_from_url (HistoryService self, string? url) {
        string hostname;
        var locations = get_hostname_and_locations (url, out hostname);
        HistoryHost? host = null;

        for (unowned GLib.List<string>? l = locations; l != null; l = l.next) {
            host = history_service_get_host_row (self, l.data);
            if (host != null)
                break;
        }

        if (host == null) {
            host = new HistoryHost (locations.data, hostname, 0, 0.0);
            history_service_add_host_row (self, host);
        }

        return (owned) host;
    }

    internal void history_service_delete_host_row (HistoryService self, HistoryHost host) {
        self.assert_history_thread ();
        GLib.assert (self.history_database != null);
        GLib.assert (host.id != -1 || host.url != null);

        unowned SQLiteStatement statement;
        try {
            statement = self.get_cached_statement (host.id != -1 ? HistoryStatement.DELETE_HOST_ROW_FOR_ID
                                                                 : HistoryStatement.DELETE_HOST_ROW_FOR_URL);
        } catch (GLib.Error e) {
            C.warning ("Could not build urls table query statement: %s", e.message);
            return;
        }

        try {
            if (host.id != -1)
                statement.bind_int (0, host.id);
            else
                statement.bind_string (0, host.url);
        } catch (GLib.Error e) {
            C.warning ("Could not build hosts table query statement: %s", e.message);
            return;
        }

        try {
            statement.step ();
        } catch (GLib.Error e) {
            C.warning ("Could not modify host in hosts table: %s", e.message);
        }
    }

    internal void history_service_delete_orphan_hosts (HistoryService self) {
        self.assert_history_thread ();
        GLib.assert (self.history_database != null);

        /* Where a JOIN would give us all hosts with urls associated, a LEFT
         * JOIN also gives us those hosts for which there are no urls.  By
         * means of urls.host == NULL we filter out anything else and
         * retrieve only the ids of the hosts without associated urls. Then,
         * we delete all these rows from the hosts table. */
        try {
            self.history_database.execute ("DELETE FROM hosts WHERE hosts.id IN " +
                                           "  (SELECT hosts.id FROM hosts LEFT JOIN urls " +
                                           "    ON hosts.id = urls.host WHERE urls.host is NULL);");
        } catch (GLib.Error e) {
            C.warning ("Couldn't remove orphan hosts from database: %s", e.message);
        }
    }
}
