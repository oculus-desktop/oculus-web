// What the Vala code in embed/ needs from C: libraries and macros.

[CCode (lower_case_cprefix = "", cprefix = "")]
namespace EmbedC {
    // Our WebKit's pinch zoom, which its vapi does not have
    [CCode (cname = "webkit_web_view_get_magnification", cheader_filename = "webkit/webkit.h")]
    public double web_view_get_magnification (WebKit.WebView web_view);
    [CCode (cname = "webkit_web_view_set_magnification", cheader_filename = "webkit/webkit.h")]
    public void web_view_set_magnification (WebKit.WebView web_view, double magnification);

    // GtkEditable for a widget that implements it by delegation: gtk4.vapi's version would have Vala fill in
    // accessors that GtkEditableInterface does not have. The properties are only overridden, and every vtable entry
    // but get_delegate keeps GTK's default.
    [CCode (cname = "GtkEditable", type_cname = "GtkEditableInterface", type_id = "gtk_editable_get_type ()", cheader_filename = "gtk/gtk.h")]
    public interface DelegatingEditable : GLib.Object {
        public abstract unowned Gtk.Editable? get_delegate ();

        [NoAccessorMethod]
        public abstract string text { owned get; set; }
        [NoAccessorMethod]
        public abstract int cursor_position { get; }
        [NoAccessorMethod]
        public abstract int selection_bound { get; }
        [NoAccessorMethod]
        public abstract bool editable { get; set; }
        [NoAccessorMethod]
        public abstract bool enable_undo { get; set; }
        [NoAccessorMethod]
        public abstract int width_chars { get; set; }
        [NoAccessorMethod]
        public abstract int max_width_chars { get; set; }
        [NoAccessorMethod]
        public abstract float xalign { get; set; }
        // every GtkEditable property has to be overridden
        [NoAccessorMethod]
        public abstract string complete_text { owned get; }
        [NoAccessorMethod]
        public abstract Gtk.Widget? input_interceptor { owned get; set; }
    }

    // The permissions manager hands out its lists as GList of void*
    [CCode (cname = "webkit_web_context_initialize_notification_permissions", cheader_filename = "webkit/webkit.h")]
    public void web_context_initialize_notification_permissions (WebKit.WebContext context, GLib.List<void*> allowed, GLib.List<void*> disallowed);

    [CCode (cname = "g_idle_add_once", cheader_filename = "glib.h")]
    public uint idle_add_once (SourceOnceFunc function, void* data);
    [CCode (cname = "g_timeout_add_seconds_full", cheader_filename = "glib.h")]
    public uint timeout_add_seconds_full (int priority, uint interval, SourceFunc function, void* data, void* notify);
    [CCode (cname = "g_task_return_pointer", cheader_filename = "gio/gio.h")]
    public void task_return_pointer (GLib.Task task, void* result, GLib.DestroyNotify? destroy);
    [CCode (cname = "g_task_propagate_pointer", cheader_filename = "gio/gio.h")]
    public void* task_propagate_pointer (GLib.Task task) throws GLib.Error;

    // A null world is the page's own, which webkitgtk-6.0.vapi does not allow
    [CCode (cname = "webkit_user_content_manager_register_script_message_handler", cheader_filename = "webkit/webkit.h")]
    public bool ucm_register_script_message_handler (WebKit.UserContentManager ucm, string name, string? world_name);
    // Returns the floating reference, as ephy_web_view_new() does
    [CCode (cname = "g_object_new", cheader_filename = "glib-object.h")]
    public void* object_new (GLib.Type type, string first_property_name, ...);

    [CCode (cname = "g_critical", cheader_filename = "glib.h")]
    [PrintfFormat]
    public void critical (string format, ...);

    // webkitgtk-6.0.vapi gives the length, a gsize, as an int, which C then overruns
    [CCode (cname = "webkit_web_resource_get_data_finish", cheader_filename = "webkit/webkit.h", array_length_type = "gsize")]
    public uint8[] web_resource_get_data_finish (WebKit.WebResource resource, GLib.AsyncResult result) throws GLib.Error;

    // Sources that must not hold a reference on their object: Vala's Timeout.add (method) would
    [CCode (cname = "GSourceFunc", cheader_filename = "glib.h", has_target = false)]
    public delegate bool SourceFunc (void* data);
    [CCode (cname = "GSourceOnceFunc", cheader_filename = "glib.h", has_target = false)]
    public delegate void SourceOnceFunc (void* data);
    [CCode (cname = "g_timeout_add", cheader_filename = "glib.h")]
    public uint timeout_add (uint interval, SourceFunc function, void* data);
    [CCode (cname = "g_timeout_add_seconds", cheader_filename = "glib.h")]
    public uint timeout_add_seconds (uint interval, SourceFunc function, void* data);
    [CCode (cname = "g_timeout_add_once", cheader_filename = "glib.h")]
    public uint timeout_add_once (uint interval, SourceOnceFunc function, void* data);
    [CCode (cname = "g_timeout_add_seconds_once", cheader_filename = "glib.h")]
    public uint timeout_add_seconds_once (uint interval, SourceOnceFunc function, void* data);

    // g_signal_new with g_signal_accumulator_true_handled
    [CCode (cname = "(GSignalAccumulator) g_signal_accumulator_true_handled", cheader_filename = "glib-object.h")]
    public void* ACCUMULATOR_TRUE_HANDLED;
    [CCode (cname = "g_signal_new", cheader_filename = "glib-object.h")]
    public uint signal_new (string name, GLib.Type itype, GLib.SignalFlags flags, uint class_offset, void* accumulator, void* accu_data, void* marshaller, GLib.Type return_type, uint n_params, ...);
    [CCode (cname = "G_SIGNAL_TYPE_STATIC_SCOPE", cheader_filename = "glib-object.h")]
    public const GLib.Type SIGNAL_TYPE_STATIC_SCOPE;

    [CCode (cname = "g_strndup", cheader_filename = "glib.h")]
    public string strndup (uint8* str, size_t n);

    // PKCS #11 constants, through gck.h
    [CCode (cheader_filename = "gck/gck.h")]
    public const ulong CKA_ID;
    [CCode (cheader_filename = "gck/gck.h")]
    public const ulong CKA_LABEL;
    [CCode (cheader_filename = "gck/gck.h")]
    public const ulong CKA_ISSUER;
    [CCode (cheader_filename = "gck/gck.h")]
    public const ulong CKA_VALUE;
    [CCode (cheader_filename = "gck/gck.h")]
    public const ulong CKA_CLASS;
    [CCode (cheader_filename = "gck/gck.h")]
    public const ulong CKO_CERTIFICATE;
    [CCode (cheader_filename = "gck/gck.h")]
    public const ulong CKU_USER;
    [CCode (cheader_filename = "gck/gck.h")]
    public const ulong CKF_TOKEN_INITIALIZED;
    // missing from gck-2.vapi
    [CCode (cheader_filename = "gck/gck.h")]
    public const Gck.UriFlags GCK_URI_FOR_OBJECT_ON_TOKEN;
}
