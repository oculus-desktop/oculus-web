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

namespace Ephy {
    [CCode (cprefix = "EPHY_SQLITE_COLUMN_TYPE_", has_type_id = false)]
    public enum SQLiteColumnType {
        NULL,
        INT,
        FLOAT,
        STRING,
        BLOB
    }

    [CCode (lower_case_csuffix = "sqlite_statement")]
    public sealed class SQLiteStatement : GLib.Object {
        public void* prepared_statement { private get; construct; }
        public SQLiteConnection connection { private get; construct; }

        ~SQLiteStatement () {
            if (prepared_statement != null)
                HistoryC.sqlite3_finalize (prepared_statement);
        }

        private bool check (int code) throws GLib.Error {
            if (code != Sqlite.OK)
                connection.get_error ();
            return true;
        }

        public bool bind_null (int column) throws GLib.Error {
            // Unlike the others, this one has always taken SQLite's 1-based index
            return check (HistoryC.sqlite3_bind_null (prepared_statement, column));
        }

        public bool bind_boolean (int column, bool value) throws GLib.Error {
            return check (HistoryC.sqlite3_bind_int (prepared_statement, column + 1, value ? 1 : 0));
        }

        public bool bind_int (int column, int value) throws GLib.Error {
            return check (HistoryC.sqlite3_bind_int (prepared_statement, column + 1, value));
        }

        public bool bind_int64 (int column, int64 value) throws GLib.Error {
            return check (HistoryC.sqlite3_bind_int64 (prepared_statement, column + 1, value));
        }

        public bool bind_double (int column, double value) throws GLib.Error {
            return check (HistoryC.sqlite3_bind_double (prepared_statement, column + 1, value));
        }

        public bool bind_string (int column, string? value) throws GLib.Error {
            return check (HistoryC.sqlite3_bind_text (prepared_statement, column + 1, value, -1, HistoryC.SQLITE_TRANSIENT));
        }

        public bool bind_blob (int column, void* value, int length) throws GLib.Error {
            return check (HistoryC.sqlite3_bind_blob (prepared_statement, column + 1, value, length, HistoryC.SQLITE_TRANSIENT));
        }

        // True when there is a row to read
        public bool step () throws GLib.Error {
            int code = HistoryC.sqlite3_step (prepared_statement);
            if (code != Sqlite.OK && code != Sqlite.ROW && code != Sqlite.DONE)
                connection.get_error ();

            return code == Sqlite.ROW;
        }

        public void reset () {
            HistoryC.sqlite3_reset (prepared_statement);
        }

        public int get_column_count () {
            return HistoryC.sqlite3_column_count (prepared_statement);
        }

        public SQLiteColumnType get_column_type (int column) {
            switch (HistoryC.sqlite3_column_type (prepared_statement, column)) {
                case Sqlite.INTEGER:
                    return SQLiteColumnType.INT;
                case Sqlite.FLOAT:
                    return SQLiteColumnType.FLOAT;
                case Sqlite.TEXT:
                    return SQLiteColumnType.STRING;
                case Sqlite.BLOB:
                    return SQLiteColumnType.BLOB;
                default:
                    return SQLiteColumnType.NULL;
            }
        }

        public int get_column_size (int column) {
            return HistoryC.sqlite3_column_bytes (prepared_statement, column);
        }

        public int get_column_as_boolean (int column) {
            return get_column_as_int (column);
        }

        public int get_column_as_int (int column) {
            return HistoryC.sqlite3_column_int (prepared_statement, column);
        }

        public int64 get_column_as_int64 (int column) {
            return HistoryC.sqlite3_column_int64 (prepared_statement, column);
        }

        public double get_column_as_double (int column) {
            return HistoryC.sqlite3_column_double (prepared_statement, column);
        }

        public unowned string? get_column_as_string (int column) {
            return HistoryC.sqlite3_column_text (prepared_statement, column);
        }

        public void* get_column_as_blob (int column) {
            return HistoryC.sqlite3_column_blob (prepared_statement, column);
        }
    }

    public string sqlite_create_match_pattern (string match_string) {
        // EPHY_SQLITE_LIMIT_LIKE_PATTERN_LENGTH - 2
        return "%%:%%%s%%".printf (match_string.length > 50000 - 2 ? match_string.substring (0, 50000 - 2) : match_string);
    }
}
