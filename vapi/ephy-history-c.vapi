// Raw C calls for lib/ephy-sqlite-* and lib/history: sqlite3 handles as void*, and GLib thread, queue, idle and
// task calls with no implicit references or copies, so ownership stays as it was in C.

[CCode (lower_case_cprefix = "", cprefix = "")]
namespace HistoryC {
    [CCode (cheader_filename = "sqlite3.h")]
    public int sqlite3_open_v2 (string filename, void* db_out, int flags, void* vfs);
    [CCode (cheader_filename = "sqlite3.h")]
    public int sqlite3_close (void* db);
    [CCode (cheader_filename = "sqlite3.h")]
    public int sqlite3_exec (void* db, string sql, void* callback, void* data, void* errmsg);
    [CCode (cheader_filename = "sqlite3.h")]
    public int sqlite3_errcode (void* db);
    [CCode (cheader_filename = "sqlite3.h")]
    public unowned string sqlite3_errmsg (void* db);
    [CCode (cheader_filename = "sqlite3.h")]
    public unowned string sqlite3_errstr (int code);
    [CCode (cheader_filename = "sqlite3.h")]
    public int64 sqlite3_last_insert_rowid (void* db);
    [CCode (cheader_filename = "sqlite3.h")]
    public void* sqlite3_backup_init (void* dest, string dest_name, void* source, string source_name);
    [CCode (cheader_filename = "sqlite3.h")]
    public int sqlite3_backup_step (void* backup, int pages);
    [CCode (cheader_filename = "sqlite3.h")]
    public int sqlite3_backup_finish (void* backup);

    [CCode (cheader_filename = "sqlite3.h")]
    public int sqlite3_prepare_v3 (void* db, string sql, int length, uint flags, void* statement_out, void* tail);
    [CCode (cheader_filename = "sqlite3.h")]
    public int sqlite3_finalize (void* statement);
    [CCode (cheader_filename = "sqlite3.h")]
    public int sqlite3_step (void* statement);
    [CCode (cheader_filename = "sqlite3.h")]
    public int sqlite3_reset (void* statement);
    [CCode (cheader_filename = "sqlite3.h")]
    public int sqlite3_bind_null (void* statement, int column);
    [CCode (cheader_filename = "sqlite3.h")]
    public int sqlite3_bind_int (void* statement, int column, int value);
    [CCode (cheader_filename = "sqlite3.h")]
    public int sqlite3_bind_int64 (void* statement, int column, int64 value);
    [CCode (cheader_filename = "sqlite3.h")]
    public int sqlite3_bind_double (void* statement, int column, double value);
    [CCode (cheader_filename = "sqlite3.h")]
    public int sqlite3_bind_text (void* statement, int column, string? value, int length, Destructor destroy);
    [CCode (cheader_filename = "sqlite3.h")]
    public int sqlite3_bind_blob (void* statement, int column, void* value, int length, Destructor destroy);
    [CCode (cheader_filename = "sqlite3.h")]
    public int sqlite3_column_count (void* statement);
    [CCode (cheader_filename = "sqlite3.h")]
    public int sqlite3_column_type (void* statement, int column);
    [CCode (cheader_filename = "sqlite3.h")]
    public int sqlite3_column_bytes (void* statement, int column);
    [CCode (cheader_filename = "sqlite3.h")]
    public int sqlite3_column_int (void* statement, int column);
    [CCode (cheader_filename = "sqlite3.h")]
    public int64 sqlite3_column_int64 (void* statement, int column);
    [CCode (cheader_filename = "sqlite3.h")]
    public double sqlite3_column_double (void* statement, int column);
    [CCode (cheader_filename = "sqlite3.h")]
    public unowned string? sqlite3_column_text (void* statement, int column);
    [CCode (cheader_filename = "sqlite3.h")]
    public void* sqlite3_column_blob (void* statement, int column);
    [SimpleType]
    [CCode (cname = "sqlite3_destructor_type", cheader_filename = "sqlite3.h", has_type_id = false)]
    public struct Destructor {
    }
    [CCode (cheader_filename = "sqlite3.h")]
    public const Destructor SQLITE_TRANSIENT;
    [CCode (cheader_filename = "sqlite3.h")]
    public const uint SQLITE_PREPARE_PERSISTENT;

    // Keeps an error already set, unlike a plain assignment in C
    [CCode (cname = "g_set_error_literal", cheader_filename = "glib.h")]
    public void set_error_literal (GLib.Error** error, GLib.Quark domain, int code, string message);

    // GThread without the reference on the closure target that Vala's Thread takes
    [CCode (cname = "GThreadFunc", cheader_filename = "glib.h", has_target = false)]
    public delegate void* ThreadFunc (void* data);
    [CCode (cname = "g_thread_new", cheader_filename = "glib.h")]
    public void* thread_new (string name, ThreadFunc func, void* data);
    [CCode (cname = "g_thread_self", cheader_filename = "glib.h")]
    public void* thread_self ();
    [CCode (cname = "g_thread_join", cheader_filename = "glib.h")]
    public void* thread_join (void* thread);

    // A GAsyncQueue with no free function: execute_quit unrefs it on the history thread
    [CCode (cname = "GCompareDataFunc", cheader_filename = "glib.h", has_target = false)]
    public delegate int CompareFunc (void* a, void* b, void* data);
    [CCode (cname = "g_async_queue_new", cheader_filename = "glib.h")]
    public void* async_queue_new ();
    [CCode (cname = "g_async_queue_push_sorted", cheader_filename = "glib.h")]
    public void async_queue_push_sorted (void* queue, void* data, CompareFunc func, void* user_data);
    [CCode (cname = "g_async_queue_try_pop", cheader_filename = "glib.h")]
    public void* async_queue_try_pop (void* queue);
    [CCode (cname = "g_async_queue_pop", cheader_filename = "glib.h")]
    public void* async_queue_pop (void* queue);
    [CCode (cname = "g_async_queue_unref", cheader_filename = "glib.h")]
    public void async_queue_unref (void* queue);

    [CCode (cname = "GSourceFunc", cheader_filename = "glib.h", has_target = false)]
    public delegate bool SourceFunc (void* data);
    [CCode (cname = "GSourceOnceFunc", cheader_filename = "glib.h", has_target = false)]
    public delegate void SourceOnceFunc (void* data);
    [CCode (cname = "g_idle_add_once", cheader_filename = "glib.h")]
    public uint idle_add_once (SourceOnceFunc func, void* data);
    [CCode (cname = "g_idle_add_full", cheader_filename = "glib.h")]
    public uint idle_add_full (int priority, SourceFunc func, void* data, GLib.DestroyNotify? notify);

    [CCode (cname = "g_task_set_source_tag", cheader_filename = "gio/gio.h")]
    public void task_set_source_tag (GLib.Task task, void* source_tag);
    [CCode (cname = "g_task_set_static_name", cheader_filename = "gio/gio.h")]
    public void task_set_static_name (GLib.Task task, string name);
    [CCode (cname = "g_task_return_pointer", cheader_filename = "gio/gio.h")]
    public void task_return_pointer (GLib.Task task, void* result, GLib.DestroyNotify? destroy);
    [CCode (cname = "g_task_propagate_pointer", cheader_filename = "gio/gio.h")]
    public void* task_propagate_pointer (GLib.Task task) throws GLib.Error;
}
