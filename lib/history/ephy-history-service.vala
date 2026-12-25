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
    // Order matters: messages are queued sorted by type, so writes run first, then QUIT, then reads
    [CCode (has_type_id = false)]
    private enum HistoryMessageType {
        // WRITE
        SET_URL_TITLE,
        SET_URL_ZOOM_LEVEL,
        SET_URL_HIDDEN,
        SET_URL_PINNED,
        ADD_VISIT,
        ADD_VISITS,
        DELETE_URLS,
        DELETE_HOST,
        CLEAR,
        // QUIT
        QUIT,
        // READ
        GET_URL,
        GET_HOST_FOR_URL,
        QUERY_URLS,
        HAS_URLS,
        QUERY_VISITS,
        GET_HOSTS,
        QUERY_HOSTS
    }

    [CCode (has_type_id = false)]
    internal enum HistoryStatement {
        // hosts table
        ADD_HOST_ROW,
        UPDATE_HOST_ROW,
        GET_HOST_ROW_FOR_URL,
        GET_ALL_HOSTS,
        DELETE_HOST_ROW_FOR_ID,
        DELETE_HOST_ROW_FOR_URL,

        // urls table
        GET_URL_ROW_FOR_ID,
        GET_URL_ROW_FOR_URL,
        ADD_URL_ROW,
        UPDATE_URL_ROW,
        DELETE_URL_FOR_ID,
        DELETE_URL_FOR_URL,
        HAS_URL_ROWS,

        // visits table
        ADD_VISIT_ROW,

        LEN
    }

    // Heap structs passed to the history thread and to idle callbacks; each is zeroed before it is freed
    [CCode (has_type_id = false, has_copy_function = false, has_destroy_function = false)]
    private struct HistoryMessage {
        unowned HistoryService service;
        HistoryMessageType type;
        void* method_argument;
        GLib.DestroyNotify? method_argument_cleanup;
        GLib.DestroyNotify? result_cleanup;
        bool success;
        void* result;
        GLib.Task? task;
    }

    [CCode (has_type_id = false, has_copy_function = false, has_destroy_function = false)]
    private struct HistorySignalContext {
        HistoryService? service;
        void* user_data;
        GLib.DestroyNotify? destroy_func;
    }

    [CCode (has_type_id = false, has_copy_function = false, has_destroy_function = false)]
    private struct HistoryZoomLevel {
        string? url;
        double zoom_level;
    }

    public sealed class HistoryService : GLib.Object {
        public string history_filename { get; construct; }
        public bool memory { private get; construct; }

        internal SQLiteConnection? history_database;
        private GLib.Mutex history_thread_mutex;
        private bool history_thread_initialized;
        private GLib.Cond history_thread_initialized_condition;
        private void* history_thread;
        private void* queue;
        private bool scheduled_to_quit;
        private int disposing;
        private uint queue_urls_visited_id;
        private SQLiteStatement?[] statements;

        internal bool in_memory {
            get { return memory; }
        }

        public signal void visit_url (HistoryURL url);
        // Emitted after one or more visits, for those who only care that the history changed
        public signal void urls_visited ();
        public signal void cleared ();
        public signal void url_title_changed (string url, string title);
        public signal void url_deleted (HistoryURL url);
        public signal void host_deleted (string host);

        public HistoryService (string? history_filename, SQLiteConnectionMode mode) {
            GLib.Object (history_filename: history_filename, memory: mode == SQLiteConnectionMode.MEMORY);
        }

        public override void constructed () {
            base.constructed ();

            statements = new SQLiteStatement?[HistoryStatement.LEN];
            queue = HistoryC.async_queue_new ();

            /* The thread checks history_thread, so it must be set before it gets that far:
             * that takes the lock. */
            history_thread_mutex.lock ();
            history_thread = HistoryC.thread_new ("EphyHistoryService", run_history_service_thread, (void*) this);

            /* Also make sure the SQLite connection has really been opened before returning, so
             * that a read-only service can be opened next to a read/write one (only tests do). */
            while (!history_thread_initialized)
                history_thread_initialized_condition.wait (history_thread_mutex);

            history_thread_mutex.unlock ();
        }

        public override void dispose () {
            GLib.AtomicInt.set (ref disposing, 1);

            if (queue_urls_visited_id != 0) {
                GLib.Source.remove (queue_urls_visited_id);
                queue_urls_visited_id = 0;
            }

            base.dispose ();
        }

        ~HistoryService () {
            // Pending writes sort before QUIT, so they are flushed before the thread ends
            send_message (message_new (HistoryMessageType.QUIT, null, null, null, null));

            if (history_thread != null)
                HistoryC.thread_join (history_thread);
        }

        private static bool emit_urls_visited (void* data) {
            unowned HistoryService self = (HistoryService) data;

            self.urls_visited ();
            self.queue_urls_visited_id = 0;

            return GLib.Source.REMOVE;
        }

        private void queue_urls_visited () {
            if (queue_urls_visited_id != 0)
                return;

            queue_urls_visited_id = HistoryC.idle_add_full (GLib.Priority.LOW, emit_urls_visited, (void*) this, null);
        }

        private static int sort_messages (void* a, void* b, void* data) {
            HistoryMessageType first = ((HistoryMessage*) a)->type;
            HistoryMessageType second = ((HistoryMessage*) b)->type;

            return first > second ? 1 : first == second ? 0 : -1;
        }

        private HistoryMessage* message_new (HistoryMessageType  type,
                                             void*               method_argument,
                                             GLib.DestroyNotify? method_argument_cleanup,
                                             GLib.DestroyNotify? result_cleanup,
                                             GLib.Task?          task) {
            HistoryMessage* message = GLib.malloc0 (sizeof (HistoryMessage));

            message->service = this;
            message->type = type;
            message->method_argument = method_argument;
            message->method_argument_cleanup = method_argument_cleanup;
            message->result_cleanup = result_cleanup;
            message->task = task;

            return message;
        }

        private static void message_free (HistoryMessage* message) {
            if (message->method_argument_cleanup != null)
                message->method_argument_cleanup (message->method_argument);

            if (message->result_cleanup != null && message->result != null)
                message->result_cleanup (message->result);

            message->task = null;

            GLib.free (message);
        }

        private void send_message (HistoryMessage* message) {
            HistoryC.async_queue_push_sorted (queue, message, sort_messages, null);
        }

        internal void assert_history_thread () {
            GLib.assert (history_thread == HistoryC.thread_self ());
        }

        private void open_transaction () {
            assert_history_thread ();

            if (history_database == null)
                return;

            try {
                history_database.begin_transaction ();
            } catch (GLib.Error e) {
                C.warning ("Could not open history database transaction: %s", e.message);
            }
        }

        private void commit_transaction () {
            assert_history_thread ();

            if (history_database == null)
                return;

            try {
                history_database.commit_transaction ();
            } catch (GLib.Error e) {
                C.warning ("Could not commit history database transaction: %s", e.message);
            }
        }

        private bool open_database_connections () {
            GLib.Error? error = null;

            assert_history_thread ();

            history_database = new SQLiteConnection (in_memory ? SQLiteConnectionMode.MEMORY
                                                               : SQLiteConnectionMode.READWRITE,
                                                     history_filename);
            history_database.open (&error);
            if (error != null) {
                history_database = null;

                if (!error.matches (sqlite_error_quark (), Sqlite.CANTOPEN) ||
                    GLib.FileUtils.test (history_filename, GLib.FileTest.EXISTS))
                    C.warning ("Could not open history database at %s: %s", history_filename, error.message);
                return false;
            }

            history_database.enable_foreign_keys ();

            return history_service_initialize_hosts_table (this) &&
                   history_service_initialize_urls_table (this) &&
                   history_service_initialize_visits_table (this);
        }

        private void close_database_connections () {
            assert_history_thread ();

            for (int i = 0; i < statements.length; i++)
                statements[i] = null;

            history_database.close ();
        }

        private bool execute_quit () {
            assert_history_thread ();

            HistoryC.async_queue_unref (queue);

            scheduled_to_quit = true;

            return false;
        }

        private static void* run_history_service_thread (void* data) {
            unowned HistoryService self = (HistoryService) data;

            /* history_thread is only written once, before the mutex is released, so the later
             * assertions need no lock. */
            self.history_thread_mutex.lock ();
            self.assert_history_thread ();

            bool success = self.open_database_connections ();

            self.history_thread_initialized = true;
            self.history_thread_initialized_condition.signal ();
            self.history_thread_mutex.unlock ();

            if (!success)
                return null;

            do {
                void* message = HistoryC.async_queue_try_pop (self.queue);
                if (message == null) {
                    // Block the thread until there's data in the queue.
                    message = HistoryC.async_queue_pop (self.queue);
                }

                self.process_message ((HistoryMessage*) message);
            } while (!self.scheduled_to_quit);

            self.close_database_connections ();
            self.history_database = null;

            return null;
        }

        private static void emit_cleared (void* data) {
            unowned HistoryService self = (HistoryService) data;

            self.cleared ();
            self.unref ();
        }

        private static void complete_task_in_idle (void* data) {
            HistoryMessage* message = (HistoryMessage*) data;

            if (message->task.return_error_if_cancelled ()) {
                message_free (message);
                return;
            }

            bool is_pointer_method = message->type >= HistoryMessageType.GET_URL;
            HistoryC.task_return_pointer (message->task,
                                          is_pointer_method ? message->result : (void*) (intptr) message->success,
                                          message->result_cleanup);
            message->result = null;

            message_free (message);
        }

        private static void signal_context_free (void* data) {
            HistorySignalContext* context = (HistorySignalContext*) data;

            context->service = null;
            if (context->destroy_func != null && context->user_data != null)
                context->destroy_func (context->user_data);
            GLib.free (context);
        }

        // Runs @func on the main loop with a context that keeps the service alive and owns @user_data
        private void emit_in_idle (HistoryC.SourceFunc func, void* user_data, GLib.DestroyNotify destroy_func) {
            /* Writes still queued when the last reference goes are flushed by the destructor: there is
             * nobody left to tell, and a new reference would revive an object that is being finalized */
            if (GLib.AtomicInt.get (ref disposing) != 0) {
                destroy_func (user_data);
                return;
            }

            HistorySignalContext* context = GLib.malloc0 (sizeof (HistorySignalContext));

            context->service = this;
            context->user_data = user_data;
            context->destroy_func = destroy_func;

            HistoryC.idle_add_full (GLib.Priority.DEFAULT_IDLE, func, context, signal_context_free);
        }

        private static bool visit_url_signal_emit (void* data) {
            HistorySignalContext* context = (HistorySignalContext*) data;

            context->service.visit_url ((HistoryURL) context->user_data);

            return GLib.Source.REMOVE;
        }

        private bool add_visit_helper (HistoryPageVisit visit) {
            if (visit.url.host == null) {
                visit.url.host = history_service_get_host_row_from_url (this, visit.url.url);
            } else if (visit.url.host.id == -1) {
                /* This will happen when we migrate the old history to the new
                 * format. We need to store a zoom level for a not-yet-created
                 * host, so we'll end up here. Ugly, but it works. */
                double zoom_level = visit.url.host.zoom_level;
                visit.url.host = history_service_get_host_row_from_url (this, visit.url.url);
                visit.url.host.zoom_level = zoom_level;
            }

            visit.url.host.visit_count++;
            history_service_update_host_row (this, visit.url.host);

            // False here means that the URL does not yet exist in the database.
            // This overwrites visit.url.
            if (!history_service_fill_url_row (this, visit.url)) {
                visit.url.last_visit_time = visit.visit_time;
                visit.url.visit_count = 1;

                history_service_add_url_row (this, visit.url);

                if (!in_memory && visit.url.id == -1) {
                    C.warning ("Adding visit failed after failed URL addition.");
                    return false;
                }
            } else {
                visit.url.visit_count++;

                if (visit.visit_time > visit.url.last_visit_time)
                    visit.url.last_visit_time = visit.visit_time;

                history_service_update_url_row (this, visit.url);
            }

            if (visit.url.notify_visit) {
                HistoryURL copy = history_url_copy (visit.url);
                void* url = (owned) copy;
                emit_in_idle (visit_url_signal_emit, url, (GLib.DestroyNotify) history_url_free);
            }

            history_service_add_visit_row (this, visit);
            return visit.id != -1;
        }

        private bool execute_add_visit (HistoryPageVisit visit) {
            assert_history_thread ();

            return add_visit_helper (visit);
        }

        private bool execute_add_visits (GLib.List<HistoryPageVisit> visits) {
            bool success = true;
            assert_history_thread ();

            for (unowned GLib.List<HistoryPageVisit>? l = visits; l != null; l = l.next)
                success = success && add_visit_helper (l.data);

            return success;
        }

        private bool execute_find_visits (HistoryQuery query, void** result) {
            var visits = history_service_find_visit_rows (this, query);

            // FIXME: We don't have a good way to tell the difference between failures and empty returns
            for (unowned GLib.List<HistoryPageVisit>? l = visits; l != null; l = l.next) {
                if (!history_service_fill_url_row (this, l.data.url)) {
                    C.warning ("Tried to process an orphaned page visit");
                    return false;
                }
            }

            *result = (owned) visits;
            return true;
        }

        // Statements are prepared once and reset for each use
        internal unowned SQLiteStatement? get_cached_statement (HistoryStatement stmt) throws GLib.Error {
            GLib.assert (stmt < HistoryStatement.LEN);

            if (statements[stmt] != null) {
                statements[stmt].reset ();
                return statements[stmt];
            }

            unowned string? sql = null;
            switch (stmt) {
                case HistoryStatement.ADD_HOST_ROW:
                    sql = "INSERT INTO hosts (url, title, visit_count, zoom_level) " +
                          "VALUES (?, ?, ?, ?)";
                    break;
                case HistoryStatement.UPDATE_HOST_ROW:
                    sql = "UPDATE hosts SET url=?, title=?, visit_count=?, zoom_level=?" +
                          "WHERE id=?";
                    break;
                case HistoryStatement.GET_HOST_ROW_FOR_URL:
                    sql = "SELECT id, url, title, visit_count, zoom_level FROM hosts " +
                          "WHERE url=?";
                    break;
                case HistoryStatement.GET_ALL_HOSTS:
                    sql = "SELECT id, url, title, visit_count, zoom_level FROM hosts";
                    break;
                case HistoryStatement.DELETE_HOST_ROW_FOR_ID:
                    sql = "DELETE FROM hosts WHERE id=?";
                    break;
                case HistoryStatement.DELETE_HOST_ROW_FOR_URL:
                    sql = "DELETE FROM hosts WHERE url=?";
                    break;
                case HistoryStatement.GET_URL_ROW_FOR_ID:
                    sql = "SELECT id, url, title, visit_count, typed_count, last_visit_time, hidden_from_overview, sync_id, pinned FROM urls " +
                          "WHERE id=?";
                    break;
                case HistoryStatement.GET_URL_ROW_FOR_URL:
                    sql = "SELECT id, url, title, visit_count, typed_count, last_visit_time, hidden_from_overview, sync_id, pinned FROM urls " +
                          "WHERE url=?";
                    break;
                case HistoryStatement.ADD_URL_ROW:
                    sql = "INSERT INTO urls (url, title, visit_count, typed_count, last_visit_time, host, sync_id) " +
                          " VALUES (?, ?, ?, ?, ?, ?, ?)";
                    break;
                case HistoryStatement.UPDATE_URL_ROW:
                    sql = "UPDATE urls SET title=?, visit_count=?, typed_count=?, last_visit_time=?, hidden_from_overview=?, sync_id=?, pinned=? " +
                          "WHERE id=?";
                    break;
                case HistoryStatement.DELETE_URL_FOR_ID:
                    sql = "DELETE FROM urls WHERE id=?";
                    break;
                case HistoryStatement.DELETE_URL_FOR_URL:
                    sql = "DELETE FROM urls WHERE url=?";
                    break;
                case HistoryStatement.HAS_URL_ROWS:
                    sql = "SELECT EXISTS (SELECT 1 FROM urls)";
                    break;
                case HistoryStatement.ADD_VISIT_ROW:
                    sql = "INSERT INTO visits (url, visit_time, visit_type) " +
                          " VALUES (?, ?, ?) ";
                    break;
                default:
                    break;
            }

            GLib.assert (sql != null);

            statements[stmt] = history_database.create_statement (sql, SQLiteStatementLifetime.LONG_LIVED);

            return statements[stmt];
        }

        // @callback null means nobody waits for the result, so there is no task
        private GLib.Task? task_new (GLib.Cancellable? cancellable,
                                     [CCode (scope = "async")] owned GLib.AsyncReadyCallback? callback) {
            if (callback == null)
                return null;

            // valac warns that the owned callback is not consumed on the path above, where there is none
            return C.task_new (this, cancellable, (owned) callback);
        }

        private void push (HistoryMessageType  type,
                           void*               method_argument,
                           GLib.DestroyNotify? method_argument_cleanup,
                           GLib.DestroyNotify? result_cleanup,
                           owned GLib.Task?    task,
                           void*               source_tag,
                           string              name) {
            if (task != null) {
                HistoryC.task_set_source_tag (task, source_tag);
                // The macro above named the task after our variable
                HistoryC.task_set_static_name (task, name);
            }

            HistoryMessage* message = message_new (type, method_argument, method_argument_cleanup, result_cleanup, task);
            // Drop our reference before the history thread can see the message
            task = null;
            send_message (message);
        }

        private bool finish_bool (GLib.AsyncResult result) throws GLib.Error {
            return HistoryC.task_propagate_pointer ((GLib.Task) result) != null;
        }

        public void add_visit (HistoryPageVisit visit,
                               GLib.Cancellable? cancellable,
                               [CCode (scope = "async")] owned GLib.AsyncReadyCallback? callback) {
            HistoryPageVisit copy = history_page_visit_copy (visit);
            void* argument = (owned) copy;
            push (HistoryMessageType.ADD_VISIT, argument, (GLib.DestroyNotify) history_page_visit_free, null,
                  task_new (cancellable, (owned) callback), (void*) add_visit, "ephy_history_service_add_visit");
        }

        public bool add_visit_finish (GLib.AsyncResult result) throws GLib.Error {
            return_val_if_fail (GLib.Task.is_valid (result, this), false);

            return finish_bool (result);
        }

        public void add_visits (GLib.List<HistoryPageVisit> visits,
                                GLib.Cancellable? cancellable,
                                [CCode (scope = "async")] owned GLib.AsyncReadyCallback? callback) {
            var copy = history_page_visit_list_copy (visits);
            void* argument = (owned) copy;
            push (HistoryMessageType.ADD_VISITS, argument, (GLib.DestroyNotify) history_page_visit_list_free, null,
                  task_new (cancellable, (owned) callback), (void*) add_visits, "ephy_history_service_add_visits");
        }

        public bool add_visits_finish (GLib.AsyncResult result) throws GLib.Error {
            return_val_if_fail (GLib.Task.is_valid (result, this), false);

            return finish_bool (result);
        }

        public void find_visits_in_time (int64 from,
                                         int64 to,
                                         GLib.Cancellable? cancellable,
                                         [CCode (scope = "async")] owned GLib.AsyncReadyCallback? callback) {
            var query = new HistoryQuery ();
            query.from = from;
            query.to = to;

            query_visits (query, cancellable, (owned) callback);
        }

        public GLib.List<HistoryPageVisit> find_visits_in_time_finish (GLib.AsyncResult result) throws GLib.Error {
            return query_visits_finish (result);
        }

        public void query_visits (HistoryQuery query,
                                  GLib.Cancellable? cancellable,
                                  [CCode (scope = "async")] owned GLib.AsyncReadyCallback? callback) {
            HistoryQuery copy = history_query_copy (query);
            void* argument = (owned) copy;
            push (HistoryMessageType.QUERY_VISITS, argument, (GLib.DestroyNotify) history_query_free,
                  (GLib.DestroyNotify) history_page_visit_list_free,
                  task_new (cancellable, (owned) callback), (void*) query_visits, "ephy_history_service_query_visits");
        }

        public GLib.List<HistoryPageVisit> query_visits_finish (GLib.AsyncResult result) throws GLib.Error {
            return_val_if_fail (GLib.Task.is_valid (result, this), null);

            void* list = HistoryC.task_propagate_pointer ((GLib.Task) result);
            return (GLib.List<HistoryPageVisit>) (owned) list;
        }

        private bool execute_query_urls (HistoryQuery query, void** result) {
            var urls = history_service_find_url_rows (this, query);
            *result = (owned) urls;
            return true;
        }

        public void query_urls (HistoryQuery query,
                                GLib.Cancellable? cancellable,
                                [CCode (scope = "async")] owned GLib.AsyncReadyCallback? callback) {
            HistoryQuery copy = history_query_copy (query);
            void* argument = (owned) copy;
            push (HistoryMessageType.QUERY_URLS, argument, (GLib.DestroyNotify) history_query_free,
                  (GLib.DestroyNotify) history_url_list_free,
                  task_new (cancellable, (owned) callback), (void*) query_urls, "ephy_history_service_query_urls");
        }

        public GLib.List<HistoryURL> query_urls_finish (GLib.AsyncResult result) throws GLib.Error {
            return_val_if_fail (GLib.Task.is_valid (result, this), null);

            void* list = HistoryC.task_propagate_pointer ((GLib.Task) result);
            return (GLib.List<HistoryURL>) (owned) list;
        }

        public void get_hosts (GLib.Cancellable? cancellable,
                               [CCode (scope = "async")] owned GLib.AsyncReadyCallback? callback) {
            push (HistoryMessageType.GET_HOSTS, null, null, (GLib.DestroyNotify) history_host_list_free,
                  task_new (cancellable, (owned) callback), (void*) get_hosts, "ephy_history_service_get_hosts");
        }

        public GLib.List<HistoryHost> get_hosts_finish (GLib.AsyncResult result) throws GLib.Error {
            return_val_if_fail (GLib.Task.is_valid (result, this), null);

            void* list = HistoryC.task_propagate_pointer ((GLib.Task) result);
            return (GLib.List<HistoryHost>) (owned) list;
        }

        public void query_hosts (HistoryQuery query,
                                 GLib.Cancellable? cancellable,
                                 [CCode (scope = "async")] owned GLib.AsyncReadyCallback? callback) {
            HistoryQuery copy = history_query_copy (query);
            void* argument = (owned) copy;
            push (HistoryMessageType.QUERY_HOSTS, argument, (GLib.DestroyNotify) history_query_free,
                  (GLib.DestroyNotify) history_host_list_free,
                  task_new (cancellable, (owned) callback), (void*) query_hosts, "ephy_history_service_query_hosts");
        }

        public GLib.List<HistoryHost> query_hosts_finish (GLib.AsyncResult result) throws GLib.Error {
            return_val_if_fail (GLib.Task.is_valid (result, this), null);

            void* list = HistoryC.task_propagate_pointer ((GLib.Task) result);
            return (GLib.List<HistoryHost>) (owned) list;
        }

        private static bool set_url_title_signal_emit (void* data) {
            HistorySignalContext* context = (HistorySignalContext*) data;
            unowned HistoryURL url = (HistoryURL) context->user_data;

            context->service.url_title_changed (url.url, url.title);

            return GLib.Source.REMOVE;
        }

        private bool execute_set_url_title (HistoryURL url) {
            string? title = url.title;

            if (!history_service_fill_url_row (this, url)) {
                // The URL is not yet in the database, so we can't update it..
                return false;
            }

            url.title = title;
            history_service_update_url_row (this, url);

            HistoryURL copy = history_url_copy (url);
            void* argument = (owned) copy;
            emit_in_idle (set_url_title_signal_emit, argument, (GLib.DestroyNotify) history_url_free);
            return true;
        }

        public void set_url_title (string orig_url,
                                   string title,
                                   GLib.Cancellable? cancellable,
                                   [CCode (scope = "async")] owned GLib.AsyncReadyCallback? callback) {
            GLib.assert (title != "");

            var url = new HistoryURL (orig_url, title, 0, 0, 0);
            void* argument = (owned) url;
            push (HistoryMessageType.SET_URL_TITLE, argument, (GLib.DestroyNotify) history_url_free, null,
                  task_new (cancellable, (owned) callback), (void*) set_url_title, "ephy_history_service_set_url_title");
        }

        public bool set_url_title_finish (GLib.AsyncResult result) throws GLib.Error {
            return_val_if_fail (GLib.Task.is_valid (result, this), false);

            return finish_bool (result);
        }

        private bool execute_set_url_zoom_level (HistoryZoomLevel* zoom) {
            HistoryHost host = history_service_get_host_row_from_url (this, zoom->url);

            host.zoom_level = zoom->zoom_level;
            history_service_update_host_row (this, host);

            return true;
        }

        private static void zoom_level_free (void* data) {
            HistoryZoomLevel* zoom = (HistoryZoomLevel*) data;

            zoom->url = null;
            GLib.free (zoom);
        }

        public void set_url_zoom_level (string url,
                                        double zoom_level,
                                        GLib.Cancellable? cancellable,
                                        [CCode (scope = "async")] owned GLib.AsyncReadyCallback? callback) {
            HistoryZoomLevel* zoom = GLib.malloc0 (sizeof (HistoryZoomLevel));
            zoom->url = url;

            // Ensure that a change value which equals default zoom level is stored as 0.0
            if (zoom_level == settings_get (Prefs.EPHY_PREFS_WEB_SCHEMA).get_double (Prefs.EPHY_PREFS_WEB_DEFAULT_ZOOM_LEVEL))
                zoom->zoom_level = 0.0;
            else
                zoom->zoom_level = zoom_level;

            push (HistoryMessageType.SET_URL_ZOOM_LEVEL, zoom, zoom_level_free, null,
                  task_new (cancellable, (owned) callback), (void*) set_url_zoom_level, "ephy_history_service_set_url_zoom_level");
        }

        public bool set_url_zoom_level_finish (GLib.AsyncResult result) throws GLib.Error {
            return_val_if_fail (GLib.Task.is_valid (result, this), false);

            return finish_bool (result);
        }

        private bool execute_set_url_hidden (HistoryURL url) {
            bool hidden = url.hidden;

            if (!history_service_fill_url_row (this, url)) {
                // The URL is not yet in the database, so we can't update it..
                return false;
            }

            url.hidden = hidden;
            history_service_update_url_row (this, url);
            return true;
        }

        public void set_url_hidden (string orig_url,
                                    bool hidden,
                                    GLib.Cancellable? cancellable,
                                    [CCode (scope = "async")] owned GLib.AsyncReadyCallback? callback) {
            var url = new HistoryURL (orig_url, null, 0, 0, 0);
            url.hidden = hidden;
            void* argument = (owned) url;

            push (HistoryMessageType.SET_URL_HIDDEN, argument, (GLib.DestroyNotify) history_url_free, null,
                  task_new (cancellable, (owned) callback), (void*) set_url_hidden, "ephy_history_service_set_url_hidden");
        }

        public bool set_url_hidden_finish (GLib.AsyncResult result) throws GLib.Error {
            return_val_if_fail (GLib.Task.is_valid (result, this), false);

            return finish_bool (result);
        }

        private bool execute_set_url_pinned (HistoryURL url) {
            bool pinned = url.pinned;

            if (!history_service_fill_url_row (this, url)) {
                // The URL is not yet in the database, so we can't update it..
                return false;
            }

            url.pinned = pinned;
            history_service_update_url_row (this, url);
            return true;
        }

        public void set_url_pinned (string orig_url,
                                    bool pinned,
                                    GLib.Cancellable? cancellable,
                                    [CCode (scope = "async")] owned GLib.AsyncReadyCallback? callback) {
            var url = new HistoryURL (orig_url, null, 0, 0, 0);
            url.pinned = pinned;
            void* argument = (owned) url;

            push (HistoryMessageType.SET_URL_PINNED, argument, (GLib.DestroyNotify) history_url_free, null,
                  task_new (cancellable, (owned) callback), (void*) set_url_pinned, "ephy_history_service_set_url_pinned");
        }

        public bool set_url_pinned_finish (GLib.AsyncResult result) throws GLib.Error {
            return_val_if_fail (GLib.Task.is_valid (result, this), false);

            return finish_bool (result);
        }

        private bool execute_get_url (string orig_url, void** result) {
            var url = new HistoryURL (null, null, 0, 0, 0);
            unowned string address = orig_url;

            // The row is looked up by address and fills in the rest, address included
            url.url = address;
            if (!history_service_fill_url_row (this, url))
                return false;

            *result = (owned) url;
            return true;
        }

        public void get_url (string url,
                             GLib.Cancellable? cancellable,
                             [CCode (scope = "async")] owned GLib.AsyncReadyCallback? callback) {
            string copy = url;
            void* argument = (owned) copy;
            push (HistoryMessageType.GET_URL, argument, GLib.g_free, (GLib.DestroyNotify) history_url_free,
                  task_new (cancellable, (owned) callback), (void*) get_url, "ephy_history_service_get_url");
        }

        public HistoryURL? get_url_finish (GLib.AsyncResult result) throws GLib.Error {
            return_val_if_fail (GLib.Task.is_valid (result, this), null);

            void* url = HistoryC.task_propagate_pointer ((GLib.Task) result);
            return (HistoryURL?) (owned) url;
        }

        private bool execute_get_host_for_url (string url, void** result) {
            HistoryHost host = history_service_get_host_row_from_url (this, url);
            *result = (owned) host;
            return true;
        }

        public void get_host_for_url (string url,
                                      GLib.Cancellable? cancellable,
                                      [CCode (scope = "async")] owned GLib.AsyncReadyCallback? callback) {
            string copy = url;
            void* argument = (owned) copy;
            push (HistoryMessageType.GET_HOST_FOR_URL, argument, GLib.g_free, (GLib.DestroyNotify) history_host_free,
                  task_new (cancellable, (owned) callback), (void*) get_host_for_url, "ephy_history_service_get_host_for_url");
        }

        public HistoryHost? get_host_for_url_finish (GLib.AsyncResult result) throws GLib.Error {
            return_val_if_fail (GLib.Task.is_valid (result, this), null);

            void* host = HistoryC.task_propagate_pointer ((GLib.Task) result);
            return (HistoryHost?) (owned) host;
        }

        private static bool delete_urls_signal_emit (void* data) {
            HistorySignalContext* context = (HistorySignalContext*) data;

            context->service.url_deleted ((HistoryURL) context->user_data);

            return GLib.Source.REMOVE;
        }

        private bool execute_delete_urls (GLib.List<HistoryURL> urls) {
            for (unowned GLib.List<HistoryURL>? l = urls; l != null; l = l.next) {
                unowned HistoryURL url = l.data;
                history_service_delete_url (this, url);

                if (url.notify_delete) {
                    HistoryURL copy = history_url_copy (url);
                    void* argument = (owned) copy;
                    emit_in_idle (delete_urls_signal_emit, argument, (GLib.DestroyNotify) history_url_free);
                }
            }

            history_service_delete_orphan_hosts (this);

            return true;
        }

        private static bool delete_host_signal_emit (void* data) {
            HistorySignalContext* context = (HistorySignalContext*) data;

            context->service.host_deleted ((string) context->user_data);

            return GLib.Source.REMOVE;
        }

        private bool execute_delete_host (HistoryHost host) {
            history_service_delete_host_row (this, host);

            string? url = host.url;
            void* argument = (owned) url;
            emit_in_idle (delete_host_signal_emit, argument, GLib.g_free);

            return true;
        }

        private bool execute_clear () {
            if (history_database == null)
                return false;

            commit_transaction ();
            close_database_connections ();
            history_database.delete_database ();

            open_database_connections ();
            open_transaction ();

            this.ref ();
            HistoryC.idle_add_once (emit_cleared, (void*) this);

            return true;
        }

        public void delete_urls (GLib.List<HistoryURL> urls,
                                 GLib.Cancellable? cancellable,
                                 [CCode (scope = "async")] owned GLib.AsyncReadyCallback? callback) {
            var copy = history_url_list_copy (urls);
            void* argument = (owned) copy;
            push (HistoryMessageType.DELETE_URLS, argument, (GLib.DestroyNotify) history_url_list_free, null,
                  task_new (cancellable, (owned) callback), (void*) delete_urls, "ephy_history_service_delete_urls");
        }

        public bool delete_urls_finish (GLib.AsyncResult result) throws GLib.Error {
            return_val_if_fail (GLib.Task.is_valid (result, this), false);

            return finish_bool (result);
        }

        public void delete_host (HistoryHost host,
                                 GLib.Cancellable? cancellable,
                                 [CCode (scope = "async")] owned GLib.AsyncReadyCallback? callback) {
            HistoryHost copy = history_host_copy (host);
            void* argument = (owned) copy;
            push (HistoryMessageType.DELETE_HOST, argument, (GLib.DestroyNotify) history_host_free, null,
                  task_new (cancellable, (owned) callback), (void*) delete_host, "ephy_history_service_delete_host");
        }

        public bool delete_host_finish (GLib.AsyncResult result) throws GLib.Error {
            return_val_if_fail (GLib.Task.is_valid (result, this), false);

            return finish_bool (result);
        }

        public void clear (GLib.Cancellable? cancellable,
                           [CCode (scope = "async")] owned GLib.AsyncReadyCallback? callback) {
            push (HistoryMessageType.CLEAR, null, null, null, task_new (cancellable, (owned) callback), (void*) clear, "ephy_history_service_clear");
        }

        public bool clear_finish (GLib.AsyncResult result) throws GLib.Error {
            return_val_if_fail (GLib.Task.is_valid (result, this), false);

            return finish_bool (result);
        }

        private bool execute_method (HistoryMessageType type, void* argument, void** result) {
            switch (type) {
                case HistoryMessageType.SET_URL_TITLE:
                    return execute_set_url_title ((HistoryURL) argument);
                case HistoryMessageType.SET_URL_ZOOM_LEVEL:
                    return execute_set_url_zoom_level ((HistoryZoomLevel*) argument);
                case HistoryMessageType.SET_URL_HIDDEN:
                    return execute_set_url_hidden ((HistoryURL) argument);
                case HistoryMessageType.SET_URL_PINNED:
                    return execute_set_url_pinned ((HistoryURL) argument);
                case HistoryMessageType.ADD_VISIT:
                    return execute_add_visit ((HistoryPageVisit) argument);
                case HistoryMessageType.ADD_VISITS:
                    return execute_add_visits ((GLib.List<HistoryPageVisit>) argument);
                case HistoryMessageType.DELETE_URLS:
                    return execute_delete_urls ((GLib.List<HistoryURL>) argument);
                case HistoryMessageType.DELETE_HOST:
                    return execute_delete_host ((HistoryHost) argument);
                case HistoryMessageType.CLEAR:
                    return execute_clear ();
                case HistoryMessageType.QUIT:
                    return execute_quit ();
                case HistoryMessageType.GET_URL:
                    return execute_get_url ((string) argument, result);
                case HistoryMessageType.GET_HOST_FOR_URL:
                    return execute_get_host_for_url ((string) argument, result);
                case HistoryMessageType.QUERY_URLS:
                    return execute_query_urls ((HistoryQuery) argument, result);
                case HistoryMessageType.HAS_URLS:
                    *result = (void*) (intptr) history_service_has_url_rows (this);
                    return true;
                case HistoryMessageType.QUERY_VISITS:
                    return execute_find_visits ((HistoryQuery) argument, result);
                case HistoryMessageType.GET_HOSTS:
                    var hosts = history_service_get_all_hosts (this);
                    *result = (owned) hosts;
                    return true;
                case HistoryMessageType.QUERY_HOSTS:
                    var found = history_service_find_host_rows (this, (HistoryQuery) argument);
                    *result = (owned) found;
                    return true;
                default:
                    GLib.assert_not_reached ();
            }
        }

        private void process_message (HistoryMessage* message) {
            assert_history_thread ();

            // A cancelled read is skipped; writes always happen
            if (message->task != null && message->type != HistoryMessageType.QUIT &&
                message->task.get_cancellable ().is_cancelled () &&
                message->type >= HistoryMessageType.QUIT) {
                HistoryC.idle_add_once (complete_task_in_idle, message);
                return;
            }

            if (message->service.history_database != null) {
                open_transaction ();
                message->success = execute_method (message->type, message->method_argument, &message->result);
                commit_transaction ();
            } else {
                message->success = false;
            }

            if (message->task != null)
                HistoryC.idle_add_once (complete_task_in_idle, message);
            else
                message_free (message);
        }

        public void find_urls (int64 from,
                               int64 to,
                               uint limit,
                               int host,
                               owned GLib.List<string>? substring_list,
                               HistorySortType sort_type,
                               GLib.Cancellable? cancellable,
                               [CCode (scope = "async")] owned GLib.AsyncReadyCallback? callback) {
            var query = new HistoryQuery ();
            query.from = from;
            query.to = to;
            query.substring_list = (owned) substring_list;
            query.sort_type = sort_type;
            query.host = host;

            if (limit != 0)
                query.limit = limit;

            query_urls (query, cancellable, (owned) callback);
        }

        public GLib.List<HistoryURL> find_urls_finish (GLib.AsyncResult result) throws GLib.Error {
            return query_urls_finish (result);
        }

        // The C name is taken by the "visit-url" signal here
        [CCode (cname = "ephy_history_service_visit_url")]
        public void add_url_visit (string url,
                                   string? sync_id,
                                   int64 visit_time,
                                   HistoryPageVisitType visit_type,
                                   bool should_notify) {
            GLib.assert (visit_time > 0);

            var visit = new HistoryPageVisit (url, visit_time, visit_type);
            visit.url.sync_id = sync_id;
            visit.url.notify_visit = should_notify;
            add_visit (visit, null, null);

            queue_urls_visited ();
        }

        public void find_hosts (int64 from,
                                int64 to,
                                GLib.Cancellable? cancellable,
                                [CCode (scope = "async")] owned GLib.AsyncReadyCallback? callback) {
            var query = new HistoryQuery ();

            query.from = from;
            query.to = to;

            query_hosts (query, cancellable, (owned) callback);
        }

        public GLib.List<HistoryHost> find_hosts_finish (GLib.AsyncResult result) throws GLib.Error {
            return query_hosts_finish (result);
        }

        public void has_urls (GLib.Cancellable? cancellable,
                              [CCode (scope = "async")] owned GLib.AsyncReadyCallback? callback) {
            push (HistoryMessageType.HAS_URLS, null, null, null, task_new (cancellable, (owned) callback), (void*) has_urls, "ephy_history_service_has_urls");
        }

        public bool has_urls_finish (GLib.AsyncResult result) throws GLib.Error {
            return_val_if_fail (GLib.Task.is_valid (result, this), false);

            return finish_bool (result);
        }
    }
}
