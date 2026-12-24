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
    internal bool history_service_initialize_visits_table (HistoryService self) {
        if (self.history_database.table_exists ("visits"))
            return true;

        try {
            self.history_database.execute ("CREATE TABLE visits (" +
                                           "id INTEGER PRIMARY KEY," +
                                           "url INTEGER NOT NULL REFERENCES urls(id) ON DELETE CASCADE," +
                                           "visit_time INTEGER NOT NULL," +
                                           "visit_type INTEGER NOT NULL," +
                                           "referring_visit INTEGER)");
        } catch (GLib.Error e) {
            C.warning ("Could not create visits table: %s", e.message);
            return false;
        }

        return true;
    }

    internal void history_service_add_visit_row (HistoryService self, HistoryPageVisit visit) {
        self.assert_history_thread ();
        GLib.assert (self.history_database != null);

        if (self.in_memory)
            return;

        unowned SQLiteStatement statement;
        try {
            statement = self.get_cached_statement (HistoryStatement.ADD_VISIT_ROW);
        } catch (GLib.Error e) {
            C.warning ("Could not build visits table addition statement: %s", e.message);
            return;
        }

        try {
            statement.bind_int (0, visit.url.id);
            statement.bind_int64 (1, visit.visit_time);
            statement.bind_int (2, visit.visit_type);
        } catch (GLib.Error e) {
            C.warning ("Could not build visits table addition statement: %s", e.message);
            return;
        }

        try {
            statement.step ();
        } catch (GLib.Error e) {
            C.warning ("Could not insert URL into visits table: %s", e.message);
            return;
        }
        visit.id = (int) self.history_database.get_last_insert_id ();
    }

    private HistoryPageVisit create_page_visit_from_statement (SQLiteStatement statement) {
        var visit = new HistoryPageVisit (null,
                                          statement.get_column_as_int64 (1),
                                          (HistoryPageVisitType) statement.get_column_as_int (2));
        visit.url.id = statement.get_column_as_int (0);
        return visit;
    }

    internal GLib.List<HistoryPageVisit> history_service_find_visit_rows (HistoryService self, HistoryQuery query) {
        self.assert_history_thread ();
        GLib.assert (self.history_database != null);

        var sql = new GLib.StringBuilder ("SELECT " +
                                          "visits.url, " +
                                          "visits.visit_time, " +
                                          "visits.visit_type ");

        if (query.substring_list != null)
            sql.append ("FROM " +
                        "visits JOIN urls ON visits.url = urls.id ");
        else
            sql.append ("FROM " +
                        "visits ");

        sql.append ("WHERE ");

        if (query.from >= 0)
            sql.append ("visits.visit_time >= ? AND ");
        if (query.to >= 0)
            sql.append ("visits.visit_time <= ? AND ");

        if (query.host > 0)
            sql.append ("urls.host = ? AND ");

        for (unowned GLib.List<string>? l = query.substring_list; l != null; l = l.next)
            sql.append ("(urls.url LIKE ? OR urls.title LIKE ?) AND ");

        sql.append ("1");

        var visits = new GLib.List<HistoryPageVisit> ();
        SQLiteStatement statement;
        try {
            statement = self.history_database.create_statement (sql.str, SQLiteStatementLifetime.SHORT_LIVED);
        } catch (GLib.Error e) {
            C.warning ("Could not build visits table query statement: %s", e.message);
            return visits;
        }

        try {
            int i = 0;
            if (query.from >= 0)
                statement.bind_int64 (i++, query.from);
            if (query.to >= 0)
                statement.bind_int64 (i++, query.to);
            if (query.host > 0)
                statement.bind_int (i++, query.host);
            for (unowned GLib.List<string>? l = query.substring_list; l != null; l = l.next) {
                string pattern = sqlite_create_match_pattern (l.data);
                statement.bind_string (i++, pattern);
                statement.bind_string (i++, pattern.offset (2));
            }
        } catch (GLib.Error e) {
            C.warning ("Could not build urls table query statement: %s", e.message);
            return visits;
        }

        try {
            while (statement.step ())
                visits.prepend (create_page_visit_from_statement (statement));
        } catch (GLib.Error e) {
            C.warning ("Could not execute visits table query statement: %s", e.message);
            return new GLib.List<HistoryPageVisit> ();
        }

        visits.reverse ();
        return visits;
    }
}
