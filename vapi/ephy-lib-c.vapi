// What the Vala code in lib/ needs from C: config.h and C calls that the stock bindings
// cannot express (NULL arguments, transfer, raw pointers). Later layers may use it too.

[CCode (cheader_filename = "config.h", lower_case_cprefix = "", cprefix = "")]
namespace Config {
    public const string APPLICATION_ID;
    public const string BUILD_ROOT;
    public const string PKGLIBEXECDIR;
    public const string G_LOG_DOMAIN;
    public const int DEVELOPER_MODE;
    public const string GETTEXT_PACKAGE;
    public const string LOCALEDIR;
    public const string VERSION;
    public const int EPHY_MAJOR_VERSION;
    public const int EPHY_MINOR_VERSION;
    public const int EPHY_MICRO_VERSION;
    public const string PROFILE;
    public const string SOURCE_ROOT;
    public const string EPHY_WEB_PROCESS_EXTENSIONS_DIR;
    public const string EPHY_WEB_APP_GAPPLICATION_ID_PREFIX;
    public const int TECH_PREVIEW;
    public const int CANARY;
}

[CCode (lower_case_cprefix = "", cprefix = "")]
namespace C {
    // GIO's vapi wraps this to make a whole GError; we want the code
    [CCode (cname = "g_io_error_from_errno", cheader_filename = "gio/gio.h")]
    public int io_error_from_errno (int err_no);

    // GLib logging without the "file.vala:12: " prefix Vala's warning() and friends add
    [CCode (cname = "g_warning", cheader_filename = "glib.h")]
    [PrintfFormat]
    public void warning (string format, ...);
    [CCode (cname = "g_error", cheader_filename = "glib.h")]
    [PrintfFormat]
    public void error (string format, ...);
    [CCode (cname = "g_debug", cheader_filename = "glib.h")]
    [PrintfFormat]
    public void debug (string format, ...);

    [CCode (sentinel = "", cheader_filename = "stdio.h")]
    public int sscanf (string str, string format, ...);
    [CCode (cheader_filename = "stdlib.h")]
    public long strtol (char* str, out char* end, int base_);
    [CCode (cheader_filename = "stdlib.h")]
    public unowned string? mkdtemp (char* template_);
    [CCode (cheader_filename = "stdlib.h")]
    public char* realpath (string path, char* resolved);
    [CCode (cheader_filename = "stdlib.h")]
    public void free (void* p);
    [CCode (cheader_filename = "unistd.h")]
    public int getpid ();
    [CCode (cheader_filename = "signal.h")]
    public int raise (int signum);
    [CCode (cheader_filename = "signal.h")]
    public const int SIGSTOP;
    [CCode (cheader_filename = "errno.h")]
    public const int ERANGE;
    [CCode (cheader_filename = "errno.h")]
    public const int EEXIST;
    [CCode (cheader_filename = "fcntl.h")]
    public const int O_WRONLY;
    [CCode (cheader_filename = "fcntl.h")]
    public const int O_CREAT;
    [CCode (cheader_filename = "fcntl.h")]
    public const int O_TRUNC;
    [CCode (cname = "g_open", cheader_filename = "glib/gstdio.h")]
    public int open (string filename, int flags, int mode);

    [CCode (cheader_filename = "string.h")]
    public char* strchr (char* s, int c);
    [CCode (cheader_filename = "string.h")]
    public char* strstr (char* haystack, string needle);
    [CCode (cheader_filename = "string.h")]
    public char* strrchr (char* s, int c);
    [CCode (cheader_filename = "string.h")]
    public void* memmove (void* dest, void* src, size_t n);
    [CCode (cheader_filename = "string.h")]
    public void* memset (void* s, int c, size_t n);
    [CCode (cname = "g_strrstr_len", cheader_filename = "glib.h")]
    public char* strrstr_len (char* haystack, ssize_t len, string needle);

    [CCode (cname = "g_locale_from_utf8", cheader_filename = "glib.h")]
    public string? locale_from_utf8 (string s, ssize_t len, size_t* bytes_read = null, size_t* bytes_written = null, GLib.Error** error = null);
    [CCode (cname = "g_locale_to_utf8", cheader_filename = "glib.h")]
    public string? locale_to_utf8 (string s, ssize_t len, size_t* bytes_read = null, size_t* bytes_written = null) throws GLib.Error;

    // struct tm and friends
    [CCode (cname = "struct tm", cheader_filename = "time.h", has_type_id = false)]
    public struct Tm {
        public int tm_mday;
        public int tm_mon;
        public int tm_year;
    }
    [CCode (cheader_filename = "time.h")]
    public size_t strftime (char* s, size_t max, char* format, Tm* tm);
    [CCode (cheader_filename = "time.h")]
    public Tm* localtime_r (ref time_t timep, out Tm result);
    [CCode (cheader_filename = "gdesktop-enums.h")]
    public const int G_DESKTOP_CLOCK_FORMAT_24H;

    // GArray of char*, as the C callers hand it over
    [Compact]
    [CCode (cname = "GArray", cheader_filename = "glib.h", free_function = "")]
    public class CharArray {
        public void* data;
        public uint len;
    }
    [CCode (cname = "g_array_new", cheader_filename = "glib.h")]
    public unowned CharArray array_new (bool zero_terminated, bool clear, uint element_size);
    // g_array_free (array, FALSE) of a zero-terminated array of char*. A (string[]) cast of the void* above would
    // lose the length, and Vala would then copy nothing.
    [CCode (cname = "g_array_free", cheader_filename = "glib.h", array_length = false, array_null_terminated = true)]
    public string[] array_free_to_strv (CharArray array, bool free_segment);
    [CCode (cname = "g_array_append_val", cheader_filename = "glib.h")]
    public void array_append_val (CharArray array, char* val);
    [CCode (cname = "g_array_insert_val", cheader_filename = "glib.h")]
    public void array_insert_val (CharArray array, uint index_, char* val);
    [CCode (cname = "g_array_remove_index", cheader_filename = "glib.h")]
    public void array_remove_index (CharArray array, uint index_);

    [CCode (cname = "g_value_copy", cheader_filename = "glib-object.h")]
    public void value_copy (GLib.Value* src, GLib.Value* dest);

    [CCode (cname = "g_object_unref", cheader_filename = "glib-object.h")]
    public void object_unref (void* object);

    // GTask with an ordinary GAsyncReadyCallback, and string results
    [CCode (cname = "g_task_new", cheader_filename = "gio/gio.h")]
    public GLib.Task task_new (GLib.Object? source_object, GLib.Cancellable? cancellable, [CCode (scope = "async")] GLib.AsyncReadyCallback? callback);

    // The function is not deprecated, but the vapi marks the whole of Gtk.StyleContext
    [CCode (cname = "gtk_style_context_add_provider_for_display", cheader_filename = "gtk/gtk.h")]
    public void add_css_provider (Gdk.Display display, Gtk.StyleProvider provider, uint priority);
    [CCode (cname = "g_task_return_pointer", cheader_filename = "gio/gio.h")]
    public void task_return_string (GLib.Task task, owned string? result, GLib.DestroyNotify destroy = GLib.g_free);
    [CCode (cname = "g_task_propagate_pointer", cheader_filename = "gio/gio.h")]
    public string? task_propagate_string (GLib.Task task) throws GLib.Error;

    [CCode (cname = "g_signal_connect_object", cheader_filename = "glib-object.h")]
    public ulong signal_connect_object (GLib.Object instance, string detailed_signal, GLib.Callback handler, GLib.Object gobject, int connect_flags);

    [CCode (cname = "g_bytes_new_with_free_func", cheader_filename = "glib.h")]
    public GLib.Bytes bytes_new_with_free_func (void* data, size_t size, GLib.DestroyNotify free_func, void* user_data);
    [CCode (cname = "g_bytes_get_data", cheader_filename = "glib.h")]
    public void* bytes_get_data (void* bytes, size_t* size);
    [CCode (cname = "g_bytes_unref", cheader_filename = "glib.h")]
    public void bytes_unref (void* bytes);
    [CCode (cname = "gdk_texture_downloader_download_bytes", cheader_filename = "gdk/gdk.h")]
    public void* texture_downloader_download_bytes (Gdk.TextureDownloader downloader, out size_t stride);
    [CCode (cname = "GdkPixbufDestroyNotify", cheader_filename = "gdk-pixbuf/gdk-pixbuf.h", has_target = false)]
    public delegate void PixbufDestroyNotify (uint8* pixels, void* data);
    [CCode (cname = "gdk_pixbuf_new_from_data", cheader_filename = "gdk-pixbuf/gdk-pixbuf.h")]
    public Gdk.Pixbuf pixbuf_new_from_data (void* data, Gdk.Colorspace colorspace, bool has_alpha, int bits_per_sample, int width, int height, int rowstride, PixbufDestroyNotify destroy, void* destroy_data);
    [CCode (cname = "cairo_surface_get_content", cheader_filename = "cairo.h")]
    public Cairo.Content surface_get_content (Cairo.Surface surface);

    // libportal calls whose bindings do not allow the NULL arguments we pass
    [CCode (cname = "xdp_portal_dynamic_launcher_get_icon", cheader_filename = "libportal/portal.h")]
    public GLib.Variant? dynamic_launcher_get_icon (Xdp.Portal portal, string desktop_file_id, out string? icon_format, uint* icon_size) throws GLib.Error;
    [CCode (cname = "xdp_portal_dynamic_launcher_launch", cheader_filename = "libportal/portal.h")]
    public bool dynamic_launcher_launch (Xdp.Portal portal, string desktop_file_id, string? activation_token) throws GLib.Error;

    // For signal accumulators, whose C type is exact
    [CCode (cname = "GSignalInvocationHint", cheader_filename = "glib-object.h", has_type_id = false)]
    public struct InvocationHint {
    }
    [CCode (cname = "const GValue", cheader_filename = "glib-object.h", has_type_id = false)]
    public struct ConstValue {
    }
}

// What ephy-main.vala needs
[CCode (lower_case_cprefix = "", cprefix = "")]
namespace ProgramC {
    [CCode (cname = "struct rlimit", cheader_filename = "sys/resource.h", has_type_id = false, destroy_function = "")]
    public struct ResourceLimit {
        public uint64 rlim_cur;
        public uint64 rlim_max;
    }
    [CCode (cheader_filename = "sys/resource.h")]
    public const int RLIMIT_NOFILE;
    [CCode (cname = "getrlimit", cheader_filename = "sys/resource.h")]
    public int get_resource_limit (int resource, out ResourceLimit limit);
    [CCode (cname = "setrlimit", cheader_filename = "sys/resource.h")]
    public int set_resource_limit (int resource, ResourceLimit limit);
    [CCode (cheader_filename = "libxml/xmlversion.h")]
    public const int LIBXML_VERSION;
    [CCode (cname = "xmlCheckVersion", cheader_filename = "libxml/xmlversion.h")]
    public void xml_check_version (int version);
}

// GtkResponseType, which the vapi marks deprecated along with GtkDialog. Granite's dialogs still answer with it.
namespace Response {
    [CCode (cname = "GTK_RESPONSE_ACCEPT", cheader_filename = "gtk/gtk.h")]
    public const int ACCEPT;
    [CCode (cname = "GTK_RESPONSE_CANCEL", cheader_filename = "gtk/gtk.h")]
    public const int CANCEL;
    [CCode (cname = "GTK_RESPONSE_CLOSE", cheader_filename = "gtk/gtk.h")]
    public const int CLOSE;
    [CCode (cname = "GTK_RESPONSE_DELETE_EVENT", cheader_filename = "gtk/gtk.h")]
    public const int DELETE_EVENT;
    [CCode (cname = "GTK_RESPONSE_HELP", cheader_filename = "gtk/gtk.h")]
    public const int HELP;
    [CCode (cname = "GTK_RESPONSE_NO", cheader_filename = "gtk/gtk.h")]
    public const int NO;
    [CCode (cname = "GTK_RESPONSE_OK", cheader_filename = "gtk/gtk.h")]
    public const int OK;
    [CCode (cname = "GTK_RESPONSE_REJECT", cheader_filename = "gtk/gtk.h")]
    public const int REJECT;
    [CCode (cname = "GTK_RESPONSE_YES", cheader_filename = "gtk/gtk.h")]
    public const int YES;
}
