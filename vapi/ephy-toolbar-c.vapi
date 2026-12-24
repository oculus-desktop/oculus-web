// What the toolbar and location bar code in src/ (ephy-location-*, ephy-header-bar, ephy-action-bar*, the menu buttons,
// ephy-link) needs from C: GLib/GTK calls the stock bindings cannot make the way the C did.

[CCode (lower_case_cprefix = "", cprefix = "")]
namespace ToolbarC {
    // Signals with custom accumulators
    [CCode (cname = "g_signal_new", cheader_filename = "glib-object.h")]
    public uint signal_new (string name, GLib.Type itype, GLib.SignalFlags flags, uint class_offset, void* accumulator, void* accu_data, void* marshaller, GLib.Type return_type, uint n_params, ...);
    [CCode (cname = "g_signal_emit", cheader_filename = "glib-object.h")]
    public void signal_emit (void* instance, uint signal_id, GLib.Quark detail, ...);

    // Connections by C function and data, so that they can be blocked and disconnected the way the C did
    [CCode (cname = "g_signal_connect_data", cheader_filename = "glib-object.h")]
    public ulong signal_connect (void* instance, string detailed_signal, GLib.Callback handler, void* data, void* destroy = null, int flags = 0);
    [CCode (cname = "g_signal_connect_object", cheader_filename = "glib-object.h")]
    public ulong signal_connect_object (void* instance, string detailed_signal, GLib.Callback handler, void* gobject, int flags);
    [CCode (cname = "g_signal_handlers_block_by_func", cheader_filename = "glib-object.h")]
    public uint signal_handlers_block_by_func (void* instance, GLib.Callback func, void* data);
    [CCode (cname = "g_signal_handlers_unblock_by_func", cheader_filename = "glib-object.h")]
    public uint signal_handlers_unblock_by_func (void* instance, GLib.Callback func, void* data);
    [CCode (cname = "g_signal_handlers_disconnect_matched", cheader_filename = "glib-object.h")]
    public uint signal_handlers_disconnect_matched (void* instance, GLib.SignalMatchType mask, uint signal_id, GLib.Quark detail, void* closure, void* func, void* data);

    // Sources that must not hold a reference on their object, as a Vala closure would
    [CCode (cname = "GSourceOnceFunc", cheader_filename = "glib.h", has_target = false)]
    public delegate void SourceOnceFunc (void* data);
    [CCode (cname = "g_timeout_add_once", cheader_filename = "glib.h")]
    public uint timeout_add_once (uint interval, SourceOnceFunc function, void* data);

    // GtkEditable and GtkAccessible with only the methods we implement: GTK's defaults, which go through the delegate
    // and the parent class, must stay for the rest
    [CCode (cname = "GtkEditable", type_cname = "GtkEditableInterface", type_id = "gtk_editable_get_type ()", cheader_filename = "gtk/gtk.h")]
    public interface Editable : Gtk.Widget {
        public abstract unowned Gtk.Editable? get_delegate ();
    }
    [CCode (cname = "GtkAccessible", type_cname = "GtkAccessibleInterface", type_id = "gtk_accessible_get_type ()", cheader_filename = "gtk/gtk.h")]
    public interface Accessible : GLib.Object {
        public abstract bool get_platform_state (Gtk.AccessiblePlatformState state);
    }

    // The properties of GtkEditable, which Vala's own property functions know nothing about
    [CCode (cname = "klass")]
    public void* class_being_initialised;
    [CCode (cname = "GObjectSetPropertyFunc", cheader_filename = "glib-object.h", has_target = false)]
    public delegate void SetPropertyFunc (GLib.Object object, uint prop_id, GLib.Value* value, GLib.ParamSpec pspec);
    [CCode (cname = "GObjectGetPropertyFunc", cheader_filename = "glib-object.h", has_target = false)]
    public delegate void GetPropertyFunc (GLib.Object object, uint prop_id, GLib.Value* value, GLib.ParamSpec pspec);
    [CCode (cname = "GObjectClass", cheader_filename = "glib-object.h", has_type_id = false, destroy_function = "")]
    public struct ObjectClass {
        public SetPropertyFunc set_property;
        public GetPropertyFunc get_property;
    }
    [CCode (cname = "gtk_editable_install_properties", cheader_filename = "gtk/gtk.h")]
    public uint editable_install_properties (void* object_class, uint first_prop);
    [CCode (cname = "gtk_editable_delegate_set_property", cheader_filename = "gtk/gtk.h")]
    public bool editable_delegate_set_property (GLib.Object object, uint prop_id, GLib.Value* value, GLib.ParamSpec pspec);
    [CCode (cname = "gtk_editable_delegate_get_property", cheader_filename = "gtk/gtk.h")]
    public bool editable_delegate_get_property (GLib.Object object, uint prop_id, GLib.Value* value, GLib.ParamSpec pspec);

    // gtk_widget_class_add_binding: with the "i" format the callback gets the value as args
    [CCode (cname = "GtkShortcutFunc", cheader_filename = "gtk/gtk.h", has_target = false)]
    public delegate bool ShortcutFunc (Gtk.Widget widget, GLib.Variant? args, void* data);
    [CCode (cname = "gtk_widget_class_add_binding", cheader_filename = "gtk/gtk.h")]
    public void widget_class_add_binding (void* widget_class, uint keyval, Gdk.ModifierType mods, ShortcutFunc callback, string? format_string, ...);

    // GtkWidgetClass.root and .unroot: the stock binding has no way to override them, "root" being a property
    [CCode (cname = "GtkWidgetClass", cheader_filename = "gtk/gtk.h", has_type_id = false, destroy_function = "")]
    public struct WidgetClass {
        public void* root;
        public void* unroot;
    }

    [CCode (cname = "pango_attr_shape_new", cheader_filename = "pango/pango.h")]
    public Pango.Attribute attr_shape_new (Pango.Rectangle ink_rect, Pango.Rectangle logical_rect);

    // Returns the floating reference, as the C constructors did
    [CCode (cname = "g_object_new", cheader_filename = "glib-object.h")]
    public void* object_new (GLib.Type type, string? first_property_name, ...);

    [CCode (cname = "g_utf8_find_prev_char", cheader_filename = "glib.h")]
    public char* utf8_find_prev_char (char* str, char* p);
    [CCode (cname = "g_utf8_get_char_validated", cheader_filename = "glib.h")]
    public unichar utf8_get_char_validated (char* p, ssize_t max_len);
    [CCode (cname = "g_utf8_strlen", cheader_filename = "glib.h")]
    public long utf8_strlen (char* p, ssize_t max);
}
