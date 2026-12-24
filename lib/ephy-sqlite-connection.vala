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
    [CCode (cprefix = "EPHY_SQLITE_CONNECTION_MODE_", lower_case_csuffix = "sqlite_connection_mode")]
    public enum SQLiteConnectionMode {
        MEMORY,
        READWRITE
    }

    [CCode (cprefix = "EPHY_SQLITE_STATEMENT_", lower_case_csuffix = "sqlite_statement_lifetime")]
    public enum SQLiteStatementLifetime {
        SHORT_LIVED,
        LONG_LIVED
    }

    public GLib.Quark sqlite_error_quark () {
        return GLib.Quark.from_string ("ephy-sqlite");
    }

    [CCode (lower_case_csuffix = "sqlite_connection")]
    public sealed class SQLiteConnection : GLib.Object {
        public SQLiteConnectionMode mode { private get; construct; default = SQLiteConnectionMode.READWRITE; }
        public string database_path { private get; construct; }

        private void* database;
        private SQLiteStatement? table_exists_statement;

        public SQLiteConnection (SQLiteConnectionMode mode, string? database_path) {
            GLib.Object (mode: mode, database_path: database_path);
        }

        ~SQLiteConnection () {
            close ();
        }

        // Not `throws`: the PRAGMAs below may set the error while the connection still counts as open
        public bool open (GLib.Error** error = null) {
            if (database != null) {
                HistoryC.set_error_literal (error, sqlite_error_quark (), 0, "Connection already open.");
                return false;
            }

            int flags = Sqlite.OPEN_READWRITE | Sqlite.OPEN_CREATE;
            if (mode == SQLiteConnectionMode.MEMORY)
                flags |= Sqlite.OPEN_MEMORY;

            bool failed = HistoryC.sqlite3_open_v2 (database_path, &database, flags, null) != Sqlite.OK;

            // Create a local copy of current database for in memory usage
            if (!failed && mode == SQLiteConnectionMode.MEMORY) {
                void* init_db = null;
                int rc = HistoryC.sqlite3_open_v2 (database_path, &init_db, Sqlite.OPEN_READONLY, null);
                if (rc == Sqlite.OK) {
                    void* backup = HistoryC.sqlite3_backup_init (database, "main", init_db, "main");
                    if (backup == null) {
                        failed = true;
                    } else {
                        rc = HistoryC.sqlite3_backup_step (backup, -1);
                        if (rc != Sqlite.DONE)
                            C.warning ("Failed to copy history to in-memory database: %s", HistoryC.sqlite3_errstr (rc));

                        HistoryC.sqlite3_backup_finish (backup);
                    }
                }

                if (!failed) {
                    int ret = HistoryC.sqlite3_close (init_db);
                    GLib.assert (ret == Sqlite.OK);
                }
            } else if (!failed) {
                execute_keeping_error ("PRAGMA main.journal_mode=WAL", error);
                execute_keeping_error ("PRAGMA main.synchronous=NORMAL", error);
                execute_keeping_error ("PRAGMA main.cache_size=10000", error);
            }

            if (failed) {
                HistoryC.set_error_literal (error, sqlite_error_quark (),
                                            HistoryC.sqlite3_errcode (database), HistoryC.sqlite3_errmsg (database));
                close ();
                return false;
            }

            return true;
        }

        private void execute_keeping_error (string sql, GLib.Error** error) {
            try {
                execute (sql);
            } catch (GLib.Error e) {
                if (error == null || *error == null)
                    HistoryC.set_error_literal (error, e.domain, e.code, e.message);
            }
        }

        public void close () {
            table_exists_statement = null;

            if (database != null) {
                int ret = HistoryC.sqlite3_close (database);
                // There must be no remaining EphySQLiteStatements still alive!
                GLib.assert (ret == Sqlite.OK);
                database = null;
            }
        }

        public void delete_database () {
            if (GLib.FileUtils.test (database_path, GLib.FileTest.EXISTS) && GLib.FileUtils.unlink (database_path) == -1)
                C.warning ("Failed to delete database at %s: %s", database_path, GLib.strerror (GLib.errno));

            string journal = "%s-wal".printf (database_path);
            if (GLib.FileUtils.test (journal, GLib.FileTest.EXISTS) && GLib.FileUtils.unlink (journal) == -1)
                C.warning ("Failed to delete database journal at %s: %s", journal, GLib.strerror (GLib.errno));

            string shm = "%s-shm".printf (database_path);
            if (GLib.FileUtils.test (shm, GLib.FileTest.EXISTS) && GLib.FileUtils.unlink (shm) == -1)
                C.warning ("Failed to delete database shm at %s: %s", shm, GLib.strerror (GLib.errno));
        }

        // Always throws: the last SQLite error of this connection
        public void get_error () throws GLib.Error {
            GLib.Error e = new GLib.Error.literal (sqlite_error_quark (),
                                                   HistoryC.sqlite3_errcode (database),
                                                   HistoryC.sqlite3_errmsg (database));
            throw e;
        }

        private void check_open () throws GLib.Error {
            if (database == null) {
                GLib.Error e = new GLib.Error.literal (sqlite_error_quark (), 0, "Connection not open.");
                throw e;
            }
        }

        public bool execute (string sql) throws GLib.Error {
            check_open ();

            if (HistoryC.sqlite3_exec (database, sql, null, null, null) != Sqlite.OK)
                get_error ();

            return true;
        }

        public SQLiteStatement? create_statement (string sql, SQLiteStatementLifetime lifetime) throws GLib.Error {
            check_open ();

            void* prepared_statement = null;
            if (HistoryC.sqlite3_prepare_v3 (database, sql, -1,
                                             lifetime == SQLiteStatementLifetime.LONG_LIVED ? HistoryC.SQLITE_PREPARE_PERSISTENT : 0,
                                             &prepared_statement, null) != Sqlite.OK)
                get_error ();

            return (SQLiteStatement) GLib.Object.new (typeof (SQLiteStatement),
                                                      "prepared-statement", prepared_statement,
                                                      "connection", this);
        }

        public int64 get_last_insert_id () {
            return HistoryC.sqlite3_last_insert_rowid (database);
        }

        public void enable_foreign_keys () {
            try {
                execute ("PRAGMA foreign_keys=ON");
            } catch (GLib.Error e) {
                C.warning ("Failed to enable foreign keys pragma: %s", e.message);
            }
        }

        public bool begin_transaction () throws GLib.Error {
            return execute ("BEGIN TRANSACTION");
        }

        public bool commit_transaction () throws GLib.Error {
            return execute ("COMMIT");
        }

        public bool table_exists (string? table_name) {
            try {
                if (table_exists_statement == null)
                    table_exists_statement = create_statement ("SELECT COUNT(type) FROM sqlite_master WHERE type='table' and name=?",
                                                               SQLiteStatementLifetime.LONG_LIVED);
                else
                    table_exists_statement.reset ();

                table_exists_statement.bind_string (0, table_name);
                table_exists_statement.step ();
            } catch (GLib.Error e) {
                C.warning ("Could not detect table existence: %s", e.message);
                return false;
            }

            return table_exists_statement.get_column_as_int (0) != 0;
        }
    }
}
