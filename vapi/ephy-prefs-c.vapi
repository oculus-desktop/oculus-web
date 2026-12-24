// What the preferences and passwords views (src/preferences, src/ephy-passwords-view.vala) need from C: GTK calls the stock bindings cannot make without keeping a reference on the widget that owns the callee.

[CCode (cprefix = "", lower_case_cprefix = "")]
namespace PrefsC {
    [CCode (cname = "GtkListBoxFilterFunc", has_target = false, cheader_filename = "gtk/gtk.h")]
    public delegate bool ListBoxFilterFunc (Gtk.ListBoxRow row, void* user_data);
    [CCode (cname = "GtkListBoxSortFunc", has_target = false, cheader_filename = "gtk/gtk.h")]
    public delegate int ListBoxSortFunc (Gtk.ListBoxRow row1, Gtk.ListBoxRow row2, void* user_data);
    [CCode (cname = "GtkListBoxCreateWidgetFunc", has_target = false, cheader_filename = "gtk/gtk.h")]
    public delegate Gtk.Widget ListBoxCreateWidgetFunc (GLib.Object item, void* user_data);
    [CCode (cname = "gtk_list_box_set_filter_func", cheader_filename = "gtk/gtk.h")]
    public void list_box_set_filter_func (Gtk.ListBox box, PrefsC.ListBoxFilterFunc func, void* user_data, GLib.DestroyNotify? destroy);
    [CCode (cname = "gtk_list_box_set_sort_func", cheader_filename = "gtk/gtk.h")]
    public void list_box_set_sort_func (Gtk.ListBox box, PrefsC.ListBoxSortFunc func, void* user_data, GLib.DestroyNotify? destroy);
    [CCode (cname = "gtk_list_box_bind_model", cheader_filename = "gtk/gtk.h")]
    public void list_box_bind_model (Gtk.ListBox box, GLib.ListModel model, PrefsC.ListBoxCreateWidgetFunc func, void* user_data, GLib.DestroyNotify? destroy);
    // WebKit's features, which webkitgtk-6.0.vapi does not have
    [CCode (cname = "WebKitFeature", type_id = "webkit_feature_get_type ()", ref_function = "webkit_feature_ref", unref_function = "webkit_feature_unref", lower_case_cprefix = "webkit_feature_", cheader_filename = "webkit/webkit.h")]
    [Compact]
    public class Feature {
        public unowned string get_name ();
        public unowned string get_category ();
        public unowned string? get_details ();
        public bool get_default_value ();
        public PrefsC.FeatureStatus get_status ();
    }

    [CCode (cname = "WebKitFeatureList", type_id = "webkit_feature_list_get_type ()", ref_function = "webkit_feature_list_ref", unref_function = "webkit_feature_list_unref", lower_case_cprefix = "webkit_feature_list_", cheader_filename = "webkit/webkit.h")]
    [Compact]
    public class FeatureList {
        public size_t get_length ();
        public unowned PrefsC.Feature get (size_t index);
    }

    [CCode (cname = "WebKitFeatureStatus", cprefix = "WEBKIT_FEATURE_STATUS_", type_id = "webkit_feature_status_get_type ()", cheader_filename = "webkit/webkit.h")]
    public enum FeatureStatus {
        EMBEDDER,
        UNSTABLE,
        INTERNAL,
        DEVELOPER,
        TESTABLE,
        PREVIEW,
        STABLE,
        MATURE
    }

    [CCode (cname = "webkit_settings_get_all_features", cheader_filename = "webkit/webkit.h")]
    public PrefsC.FeatureList settings_get_all_features ();
    [CCode (cname = "webkit_settings_get_feature_enabled", cheader_filename = "webkit/webkit.h")]
    public bool settings_get_feature_enabled (WebKit.Settings settings, PrefsC.Feature feature);
    [CCode (cname = "webkit_settings_set_feature_enabled", cheader_filename = "webkit/webkit.h")]
    public void settings_set_feature_enabled (WebKit.Settings settings, PrefsC.Feature feature, bool enabled);

    // the stock binding does not let a set mapping decline by returning NULL
    [CCode (cname = "GSettingsBindSetMapping", has_target = false, cheader_filename = "gio/gio.h")]
    public delegate GLib.Variant? SettingsSetMapping (GLib.Value value, GLib.VariantType expected_type, void* user_data);
    [CCode (cname = "g_settings_bind_with_mapping", cheader_filename = "gio/gio.h")]
    public void settings_bind_with_mapping (GLib.Settings settings, string key, GLib.Object object, string property, GLib.SettingsBindFlags flags, GLib.SettingsBindGetMappingShared get_mapping, PrefsC.SettingsSetMapping? set_mapping, void* user_data, GLib.DestroyNotify? destroy);
}
