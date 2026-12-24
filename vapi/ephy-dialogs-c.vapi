// What the Vala dialogs, tab view and download widgets in src/ need from C.

[CCode (lower_case_cprefix = "", cprefix = "")]
namespace DialogsC {

    // GtkSymbolicPaintable with only the method we implement: gtk4.vapi makes snapshot_with_weight abstract too,
    // and GTK's default for it must stay
    [CCode (cname = "GtkSymbolicPaintable", type_cname = "GtkSymbolicPaintableInterface", type_id = "gtk_symbolic_paintable_get_type ()", cheader_filename = "gtk/gtk.h")]
    public interface SymbolicPaintable : Gdk.Paintable {
        public abstract void snapshot_symbolic (Gdk.Snapshot snapshot, double width, double height, [CCode (array_length_type = "gsize")] Gdk.RGBA[] colors);
    }

    // Callbacks and sources that must not hold a reference on their object, as a Vala closure would
    [CCode (cname = "AdwAnimationTargetFunc", cheader_filename = "adwaita.h", has_target = false)]
    public delegate void AnimationTargetFunc (double value, void* data);
    [CCode (cname = "adw_callback_animation_target_new", cheader_filename = "adwaita.h")]
    public Adw.AnimationTarget callback_animation_target_new (AnimationTargetFunc callback, void* data, void* destroy);

    [CCode (cname = "GSourceFunc", cheader_filename = "glib.h", has_target = false)]
    public delegate bool SourceFunc (void* data);
    [CCode (cname = "GSourceOnceFunc", cheader_filename = "glib.h", has_target = false)]
    public delegate void SourceOnceFunc (void* data);
    [CCode (cname = "g_idle_add", cheader_filename = "glib.h")]
    public uint idle_add (SourceFunc function, void* data);
    [CCode (cname = "g_timeout_add_once", cheader_filename = "glib.h")]
    public uint timeout_add_once (uint interval, SourceOnceFunc function, void* data);

    [CCode (cname = "GBindingTransformFunc", cheader_filename = "glib-object.h", has_target = false)]
    public delegate bool TransformFunc (GLib.Binding binding, GLib.Value* from_value, GLib.Value* to_value, void* data);
    [CCode (cname = "g_object_bind_property_full", cheader_filename = "glib-object.h")]
    public unowned GLib.Binding bind_property_full (GLib.Object source, string source_property, GLib.Object target, string target_property, GLib.BindingFlags flags, TransformFunc transform_to, void* transform_from, void* data, void* notify);

    // The class pointer in a `class construct` block, which Vala does not name
    [CCode (cname = "klass")]
    public void* class_being_initialised;

    // gtk_widget_class_add_binding with no format string: the callback takes no user data
    [CCode (cname = "GtkShortcutFunc", cheader_filename = "gtk/gtk.h", has_target = false)]
    public delegate bool ShortcutFunc (Gtk.Widget widget, GLib.Variant? args, void* data);
    [CCode (cname = "gtk_widget_class_add_binding", cheader_filename = "gtk/gtk.h")]
    public void widget_class_add_binding (void* widget_class, uint keyval, Gdk.ModifierType mods, ShortcutFunc callback, string? format_string);
    [CCode (cname = "gtk_callback_action_new", cheader_filename = "gtk/gtk.h")]
    public Gtk.ShortcutAction callback_action_new (ShortcutFunc callback, void* data, void* destroy);

    // Returns the floating reference, as the C constructors did
    [CCode (cname = "g_object_new", cheader_filename = "glib-object.h")]
    public void* object_new (GLib.Type type, string? first_property_name, ...);

    [CCode (cname = "WEBKIT_DOWNLOAD_ERROR", cheader_filename = "webkit/webkit.h")]
    public GLib.Quark DOWNLOAD_ERROR;
    [CCode (cname = "WEBKIT_DOWNLOAD_ERROR_CANCELLED_BY_USER", cheader_filename = "webkit/webkit.h")]
    public const int DOWNLOAD_ERROR_CANCELLED_BY_USER;
}
