// third-party/gvdb
[CCode (lower_case_cprefix = "gvdb_", cprefix = "Gvdb")]
namespace Gvdb {
    [Compact]
    [CCode (cname = "GvdbTable", free_function = "gvdb_table_free", cheader_filename = "gvdb-reader.h")]
    public class Table {
        [CCode (cname = "gvdb_table_new")]
        public Table (string filename, bool trusted) throws GLib.Error;
        public Table? get_table (string key);
        [CCode (array_length_type = "gsize")]
        public string[] get_names ();
        public GLib.Variant? get_value (string key);
    }

    [Compact]
    [CCode (cname = "GvdbItem", free_function = "", cheader_filename = "gvdb-builder.h")]
    public class Item {
        [CCode (cname = "gvdb_item_set_value")]
        public void set_value (GLib.Variant value);
    }

    [Compact]
    [CCode (cname = "GHashTable", ref_function = "g_hash_table_ref", unref_function = "g_hash_table_unref", cheader_filename = "gvdb-builder.h")]
    public class Builder {
        [CCode (cname = "gvdb_hash_table_new")]
        public Builder (Builder? parent, string? key);
        [CCode (cname = "gvdb_hash_table_insert")]
        public unowned Item insert (string key);
    }

    [CCode (cheader_filename = "gvdb-builder.h")]
    public void table_write_contents_async (Builder table, string filename, bool byteswap, GLib.Cancellable? cancellable, [CCode (scope = "async")] GLib.AsyncReadyCallback callback);
    [CCode (cheader_filename = "gvdb-builder.h")]
    public bool table_write_contents_finish (Builder table, GLib.AsyncResult result) throws GLib.Error;
}
