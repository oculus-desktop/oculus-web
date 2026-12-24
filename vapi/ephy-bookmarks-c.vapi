// C calls the stock bindings cannot express, for the Vala code in src/bookmarks/
[CCode (lower_case_cprefix = "", cprefix = "")]
namespace BookmarksC {

    // gtk4.vapi has this as a constructor, which would take a reference
    [CCode (cname = "gtk_drag_icon_get_for_drag", cheader_filename = "gtk/gtk.h")]
    public unowned Gtk.Widget drag_icon_get_for_drag (Gdk.Drag drag);
    [CCode (cname = "g_set_error_literal", cheader_filename = "glib.h")]
    public void set_error_literal (GLib.Error** error, GLib.Quark domain, int code, string message);
    [CCode (cname = "g_error_free", cheader_filename = "glib.h")]
    public void error_free (GLib.Error* error);
    [CCode (cname = "g_strndup", cheader_filename = "glib.h")]
    public string strndup (char* str, size_t n);
}
