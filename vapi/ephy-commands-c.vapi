// Constants and C calls the stock bindings cannot express, for the window commands, context menu commands and lockdown

[CCode (lower_case_cprefix = "", cprefix = "")]
namespace CommandsC {

    [CCode (cname = "g_filename_to_utf8", cheader_filename = "glib.h")]
    public string? filename_to_utf8 (string opsysstring, ssize_t len = -1, size_t* bytes_read = null, size_t* bytes_written = null, GLib.Error** error = null);
    [CCode (cname = "g_filename_from_utf8", cheader_filename = "glib.h")]
    public string? filename_from_utf8 (string utf8string, ssize_t len = -1, size_t* bytes_read = null, size_t* bytes_written = null, GLib.Error** error = null);

    // Signals that Vala does not declare, or whose handler must not keep a reference on the object it is given
    [CCode (cname = "GCallback", cheader_filename = "glib-object.h", has_target = false)]
    public delegate void Callback ();
    [CCode (cname = "GClosureNotify", cheader_filename = "glib-object.h", has_target = false)]
    public delegate void ClosureNotify (void* data, GLib.Closure closure);
    [CCode (cname = "g_signal_connect_data", cheader_filename = "glib-object.h")]
    public ulong signal_connect_data (GLib.Object instance, string detailed_signal, Callback handler, void* data, ClosureNotify destroy_data, int connect_flags = 0);
}
