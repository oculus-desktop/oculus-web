// Bindings for the JavaScriptCore calls whose stock bindings cannot express a plain C callback with a fixed signature
[CCode (cheader_filename = "jsc/jsc.h")]
namespace EphyJsc {
    [CCode (cname = "jsc_value_new_function")]
    public static JSC.Value new_function (JSC.Context context, string? name, GLib.Callback callback, void* user_data, GLib.DestroyNotify? notify, GLib.Type return_type, uint n_params, ...);
    [CCode (cname = "jsc_class_add_method")]
    public static void add_method (JSC.Class klass, string name, GLib.Callback callback, void* user_data, GLib.DestroyNotify? notify, GLib.Type return_type, uint n_params, ...);
    [CCode (cname = "jsc_class_add_property")]
    public static void add_property (JSC.Class klass, string name, GLib.Type type, GLib.Callback? getter, GLib.Callback? setter, void* user_data, GLib.DestroyNotify? notify);
    [CCode (cname = "jsc_value_new_object")]
    public static JSC.Value new_object (JSC.Context context, void* instance, JSC.Class? klass);
    // Variadic calls taking GType/value pairs; NULL strings arrive in JavaScript as null
    [CCode (cname = "jsc_value_object_invoke_method", sentinel = "G_TYPE_NONE")]
    public static JSC.Value invoke_method (JSC.Value object, string name, ...);
    [CCode (cname = "jsc_value_function_call", sentinel = "G_TYPE_NONE")]
    public static JSC.Value function_call (JSC.Value function, ...);
    [CCode (cname = "jsc_value_constructor_call", sentinel = "G_TYPE_NONE")]
    public static JSC.Value constructor_call (JSC.Value constructor, ...);
}
