// C library calls the tests need that the stock bindings do not have, or have with narrower types

[CCode (lower_case_cprefix = "", cprefix = "")]
namespace TestC {
    [CCode (cname = "ephy_test_flush_coverage", cheader_filename = "ephy-test-coverage.h")]
    public void flush_coverage ();
    [CCode (cname = "_exit", cheader_filename = "unistd.h")]
    public void exit_now (int status);
    [CCode (cheader_filename = "stdio.h")]
    public int fflush (void* stream);
    // GLib.assert_cmpint and assert_cmpuint take int and uint
    [CCode (cname = "g_assert_cmpint", cheader_filename = "glib.h")]
    public void assert_cmpint64 (int64 n1, GLib.CompareOperator op, int64 n2);
    [CCode (cname = "g_assert_cmpuint", cheader_filename = "glib.h")]
    public void assert_cmpuint64 (uint64 n1, GLib.CompareOperator op, uint64 n2);
    [CCode (cname = "g_object_ref_sink", cheader_filename = "glib-object.h")]
    public void* object_ref_sink (void* object);
    // The libsecret bindings give the schema's attribute array the wrong element type
    [CCode (cname = "SecretSchemaAttribute", cheader_filename = "libsecret/secret.h", has_type_id = false)]
    public struct SchemaAttribute {
        public unowned string name;
    }
    [CCode (cname = "SecretSchema", cheader_filename = "libsecret/secret.h", has_type_id = false, destroy_function = "")]
    public struct Schema {
        public unowned string name;
        public int flags;
        public SchemaAttribute attributes[32];
    }
    [CCode (cname = "g_object_unref", cheader_filename = "glib-object.h")]
    public void object_unref (void* object);
}
