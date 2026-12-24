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
    internal bool history_service_initialize_urls_table (HistoryService self) {
        // Testing for "visits" here is what C did
        if (self.history_database.table_exists ("visits"))
            return true;

        try {
            self.history_database.execute ("CREATE TABLE urls (" +
                                           "id INTEGER PRIMARY KEY," +
                                           "host INTEGER NOT NULL REFERENCES hosts(id) ON DELETE CASCADE," +
                                           "url LONGVARCAR," +
                                           "title LONGVARCAR," +
                                           "sync_id LONGVARCAR," +
                                           "visit_count INTEGER DEFAULT 0 NOT NULL," +
                                           "typed_count INTEGER DEFAULT 0 NOT NULL," +
                                           "last_visit_time INTEGER," +
                                           "thumbnail_update_time INTEGER DEFAULT 0," + // this column is legacy, unused
                                           "hidden_from_overview INTEGER DEFAULT 0," +
                                           "pinned INTEGER DEFAULT 0 NOT NULL)");
        } catch (GLib.Error e) {
            C.warning ("Could not create urls table: %s", e.message);
            return false;
        }
        return true;
    }

    // Completes @url from its row, found by id or else by address. False, leaving it alone, if there is none.
    internal bool history_service_fill_url_row (HistoryService self, HistoryURL url) {
        self.assert_history_thread ();
        GLib.assert (self.history_database != null);
        GLib.assert (url.url != null || url.id != -1);

        unowned SQLiteStatement statement;
        try {
            statement = self.get_cached_statement (url.id != -1 ? HistoryStatement.GET_URL_ROW_FOR_ID
                                                                : HistoryStatement.GET_URL_ROW_FOR_URL);
        } catch (GLib.Error e) {
            C.warning ("Could not build urls table query statement: %s", e.message);
            return false;
        }

        try {
            if (url.id != -1)
                statement.bind_int (0, url.id);
            else
                statement.bind_string (0, url.url);
        } catch (GLib.Error e) {
            C.warning ("Could not build urls table query statement: %s", e.message);
            return false;
        }

        try {
            if (!statement.step ())
                return false;
        } catch (GLib.Error e) {
            return false;
        }

        url.id = statement.get_column_as_int (0);

        // Only get the URL and page title if we don't know it yet, as the version in the
        // history could be outdated.
        if (url.url == null)
            url.url = statement.get_column_as_string (1);
        if (url.title == null)
            url.title = statement.get_column_as_string (2);

        url.visit_count = statement.get_column_as_int (3);
        url.typed_count = statement.get_column_as_int (4);
        url.last_visit_time = statement.get_column_as_int64 (5);
        url.hidden = statement.get_column_as_int (6) != 0;
        url.sync_id = statement.get_column_as_string (7);
        url.pinned = statement.get_column_as_int (8) != 0;

        return true;
    }

    internal void history_service_add_url_row (HistoryService self, HistoryURL url) {
        self.assert_history_thread ();
        GLib.assert (self.history_database != null);

        if (self.in_memory)
            return;

        unowned SQLiteStatement statement;
        try {
            statement = self.get_cached_statement (HistoryStatement.ADD_URL_ROW);
        } catch (GLib.Error e) {
            C.warning ("Could not build urls table addition statement: %s", e.message);
            return;
        }

        try {
            statement.bind_string (0, url.url);
            statement.bind_string (1, url.title);
            statement.bind_int (2, url.visit_count);
            statement.bind_int (3, url.typed_count);
            statement.bind_int64 (4, url.last_visit_time);
            statement.bind_int (5, url.host.id);
            statement.bind_string (6, url.sync_id);
            statement.step ();
        } catch (GLib.Error e) {
            C.warning ("Could not insert URL into urls table: %s", e.message);
            return;
        }
        url.id = (int) self.history_database.get_last_insert_id ();
    }

    internal void history_service_update_url_row (HistoryService self, HistoryURL url) {
        self.assert_history_thread ();
        GLib.assert (self.history_database != null);

        if (self.in_memory)
            return;

        unowned SQLiteStatement statement;
        try {
            statement = self.get_cached_statement (HistoryStatement.UPDATE_URL_ROW);
        } catch (GLib.Error e) {
            C.warning ("Could not build urls table modification statement: %s", e.message);
            return;
        }

        try {
            statement.bind_string (0, url.title);
            statement.bind_int (1, url.visit_count);
            statement.bind_int (2, url.typed_count);
            statement.bind_int64 (3, url.last_visit_time);
            statement.bind_int (4, (int) url.hidden);
            statement.bind_string (5, url.sync_id);
            statement.bind_int (6, (int) url.pinned);
            statement.bind_int (7, url.id);
            statement.step ();
        } catch (GLib.Error e) {
            C.warning ("Could not modify URL in urls table: %s", e.message);
        }
    }

    private HistoryURL create_url_from_statement (SQLiteStatement statement) {
        var url = new HistoryURL (statement.get_column_as_string (1),
                                  statement.get_column_as_string (2),
                                  statement.get_column_as_int (3),
                                  statement.get_column_as_int (4),
                                  statement.get_column_as_int64 (5));

        url.id = statement.get_column_as_int (0);
        url.host = new HistoryHost (null, null, 0, 0.0);
        url.hidden = statement.get_column_as_int (6) != 0;
        url.host.id = statement.get_column_as_int (7);
        url.sync_id = statement.get_column_as_string (8);
        url.pinned = statement.get_column_as_int (9) != 0;

        return url;
    }

    internal GLib.List<HistoryURL> history_service_find_url_rows (HistoryService self, HistoryQuery query) {
        self.assert_history_thread ();
        GLib.assert (self.history_database != null);

        var sql = new GLib.StringBuilder ("SELECT " +
                                          "DISTINCT urls.id, " +
                                          "urls.url, " +
                                          "urls.title, " +
                                          "urls.visit_count, " +
                                          "urls.typed_count, " +
                                          "urls.last_visit_time, " +
                                          "urls.hidden_from_overview, " +
                                          "urls.host, " +
                                          "urls.sync_id, " +
                                          "urls.pinned " +
                                          "FROM " +
                                          "urls ");

        if (query.from > 0 || query.to > 0) {
            sql.append ("JOIN visits ON visits.url = urls.id WHERE ");
            if (query.from > 0)
                sql.append ("visits.visit_time >= ? AND ");
            if (query.to > 0)
                sql.append ("visits.visit_time <= ? AND ");
        } else {
            sql.append ("WHERE ");
        }

        if (query.ignore_hidden)
            sql.append ("urls.hidden_from_overview = 0 AND ");

        if (query.ignore_local)
            sql.append ("urls.url LIKE 'http%' AND ");

        if (query.host > 0)
            sql.append ("urls.host = ? AND ");

        for (unowned GLib.List<string>? l = query.substring_list; l != null; l = l.next)
            sql.append ("(urls.url LIKE ? OR urls.title LIKE ?) AND ");

        sql.append ("1 ");

        switch (query.sort_type) {
            case HistorySortType.MOST_VISITED:
                sql.append ("ORDER BY urls.pinned DESC, urls.visit_count DESC ");
                break;
            case HistorySortType.LEAST_VISITED:
                sql.append ("ORDER BY urls.visit_count ");
                break;
            case HistorySortType.MOST_RECENTLY_VISITED:
                sql.append ("ORDER BY urls.last_visit_time DESC ");
                break;
            case HistorySortType.LEAST_RECENTLY_VISITED:
                sql.append ("ORDER BY urls.last_visit_time ");
                break;
            case HistorySortType.TITLE_ASCENDING:
                sql.append ("ORDER BY LOWER(urls.title) ");
                break;
            case HistorySortType.TITLE_DESCENDING:
                sql.append ("ORDER BY LOWER(urls.title) DESC ");
                break;
            case HistorySortType.URL_ASCENDING:
                sql.append ("ORDER BY LOWER(urls.url) ");
                break;
            case HistorySortType.URL_DESCENDING:
                sql.append ("ORDER BY LOWER(urls.url) DESC ");
                break;
            case HistorySortType.NONE:
            default:
                C.warning ("We don't support this sorting method yet.");
                break;
        }

        if (query.limit != 0)
            sql.append ("LIMIT ? ");

        var urls = new GLib.List<HistoryURL> ();
        SQLiteStatement statement;
        try {
            statement = self.history_database.create_statement (sql.str, SQLiteStatementLifetime.SHORT_LIVED);
            int i = 0;
            if (query.from > 0)
                statement.bind_int64 (i++, query.from);
            if (query.to > 0)
                statement.bind_int64 (i++, query.to);
            if (query.host > 0)
                statement.bind_int (i++, query.host);
            for (unowned GLib.List<string>? l = query.substring_list; l != null; l = l.next) {
                string pattern = sqlite_create_match_pattern (l.data);
                statement.bind_string (i++, pattern);
                statement.bind_string (i++, pattern.offset (2));
            }
            if (query.limit != 0)
                statement.bind_int (i++, (int) query.limit);
        } catch (GLib.Error e) {
            C.warning ("Could not build urls table query statement: %s", e.message);
            return urls;
        }

        try {
            while (statement.step ())
                urls.prepend (create_url_from_statement (statement));
        } catch (GLib.Error e) {
            C.warning ("Could not execute urls table query statement: %s", e.message);
            return new GLib.List<HistoryURL> ();
        }

        urls.reverse ();
        return urls;
    }

    internal void history_service_delete_url (HistoryService self, HistoryURL url) {
        self.assert_history_thread ();
        GLib.assert (self.history_database != null);
        GLib.assert (url.id != -1 || url.url != null);

        unowned SQLiteStatement statement;
        try {
            statement = self.get_cached_statement (url.id != -1 ? HistoryStatement.DELETE_URL_FOR_ID
                                                                : HistoryStatement.DELETE_URL_FOR_URL);
        } catch (GLib.Error e) {
            C.warning ("Could not build urls table query statement: %s", e.message);
            return;
        }

        try {
            if (url.id != -1)
                statement.bind_int (0, url.id);
            else
                statement.bind_string (0, url.url);
        } catch (GLib.Error e) {
            C.warning ("Could not build urls table query statement: %s", e.message);
            return;
        }

        try {
            statement.step ();
        } catch (GLib.Error e) {
            C.warning ("Could not modify URL in urls table: %s", e.message);
        }
    }

    internal bool history_service_has_url_rows (HistoryService self) {
        self.assert_history_thread ();
        GLib.assert (self.history_database != null);

        unowned SQLiteStatement statement;
        try {
            statement = self.get_cached_statement (HistoryStatement.HAS_URL_ROWS);
        } catch (GLib.Error e) {
            C.warning ("Could not build urls table query statement: %s", e.message);
            return false;
        }

        try {
            statement.step ();
        } catch (GLib.Error e) {
            C.warning ("Could not execute urls table has rows statement: %s", e.message);
            return false;
        }

        return statement.get_column_as_boolean (0) != 0;
    }
}
