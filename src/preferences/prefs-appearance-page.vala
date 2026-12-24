/* -*- Mode: C; tab-width: 2; indent-tabs-mode: nil; c-basic-offset: 2 -*- */

/* The appearance page of the preferences, prefs-appearance-page.blp */
public class PrefsAppearancePage : Adw.PreferencesPage {
    /* Fonts */
    private unowned Adw.ExpanderRow use_gnome_fonts_row;
    private unowned Gtk.FontDialogButton sans_fontbutton;
    private unowned Gtk.FontDialogButton serif_fontbutton;
    private unowned Gtk.FontDialogButton mono_fontbutton;

    /* Reader Mode */
    private unowned Adw.PreferencesGroup reader_mode_box;
    private unowned Adw.ComboRow reader_mode_font_style;
    private unowned Adw.ComboRow reader_mode_color_scheme;

    /* Style */
    private unowned Adw.SwitchRow css_row;
    private unowned Gtk.Button css_edit_button;
    private unowned Adw.SwitchRow js_row;
    private unowned Gtk.Button js_edit_button;
    private unowned Adw.ComboRow default_zoom_row;
    private Gtk.FontDialog? font_dialog;

    private GLib.Cancellable? cancellable;

    class construct {
        set_template_from_resource ("/com/oculusdesktop/web/gtk/prefs-appearance-page.ui");

        /* Fonts */
        bind_template_child_full ("use_gnome_fonts_row", false, 0);
        bind_template_child_full ("sans_fontbutton", false, 0);
        bind_template_child_full ("serif_fontbutton", false, 0);
        bind_template_child_full ("mono_fontbutton", false, 0);

        /* Reader Mode */
        bind_template_child_full ("reader_mode_box", false, 0);
        bind_template_child_full ("reader_mode_font_style", false, 0);
        bind_template_child_full ("reader_mode_color_scheme", false, 0);

        /* Style */
        bind_template_child_full ("css_row", false, 0);
        bind_template_child_full ("css_edit_button", false, 0);
        bind_template_child_full ("js_row", false, 0);
        bind_template_child_full ("js_edit_button", false, 0);
        bind_template_child_full ("default_zoom_row", false, 0);

        /* Signals */
        bind_template_callback_full ("reader_font_style_get_name", (GLib.Callback) reader_font_style_get_name);
        bind_template_callback_full ("reader_color_scheme_get_name", (GLib.Callback) reader_color_scheme_get_name);
    }

    construct {
        var mode = Ephy.EmbedShell.get_default ().mode;

        init_template ();

        use_gnome_fonts_row = (Adw.ExpanderRow) get_template_child (typeof (PrefsAppearancePage), "use_gnome_fonts_row");
        sans_fontbutton = (Gtk.FontDialogButton) get_template_child (typeof (PrefsAppearancePage), "sans_fontbutton");
        serif_fontbutton = (Gtk.FontDialogButton) get_template_child (typeof (PrefsAppearancePage), "serif_fontbutton");
        mono_fontbutton = (Gtk.FontDialogButton) get_template_child (typeof (PrefsAppearancePage), "mono_fontbutton");
        reader_mode_box = (Adw.PreferencesGroup) get_template_child (typeof (PrefsAppearancePage), "reader_mode_box");
        reader_mode_font_style = (Adw.ComboRow) get_template_child (typeof (PrefsAppearancePage), "reader_mode_font_style");
        reader_mode_color_scheme = (Adw.ComboRow) get_template_child (typeof (PrefsAppearancePage), "reader_mode_color_scheme");
        css_row = (Adw.SwitchRow) get_template_child (typeof (PrefsAppearancePage), "css_row");
        css_edit_button = (Gtk.Button) get_template_child (typeof (PrefsAppearancePage), "css_edit_button");
        js_row = (Adw.SwitchRow) get_template_child (typeof (PrefsAppearancePage), "js_row");
        js_edit_button = (Gtk.Button) get_template_child (typeof (PrefsAppearancePage), "js_edit_button");
        default_zoom_row = (Adw.ComboRow) get_template_child (typeof (PrefsAppearancePage), "default_zoom_row");

        reader_mode_box.set_visible (mode != Ephy.EmbedShellMode.APPLICATION);

        setup_appearance_page ();

        cancellable = new GLib.Cancellable ();
    }

    public override void dispose () {
        if (cancellable != null) {
            cancellable.cancel ();
            cancellable = null;
        }

        font_dialog = null;

        base.dispose ();
    }

    private static string reader_font_style_get_name (void* user_data, Ephy.PrefsReaderFontStyle style) {
        switch (style) {
        case Ephy.PrefsReaderFontStyle.SANS:
            return _("Sans");
        case Ephy.PrefsReaderFontStyle.SERIF:
            return _("Serif");
        default:
            assert_not_reached ();
        }
    }

    private static bool reader_font_style_get_mapping (GLib.Value value, GLib.Variant variant, void* user_data) {
        unowned string style = variant.get_string ();

        if (style == "sans")
            value.set_uint (Ephy.PrefsReaderFontStyle.SANS);
        else if (style == "serif")
            value.set_uint (Ephy.PrefsReaderFontStyle.SERIF);

        return true;
    }

    private static GLib.Variant reader_font_style_set_mapping (GLib.Value value, GLib.VariantType expected_type, void* user_data) {
        switch (value.get_uint ()) {
        case Ephy.PrefsReaderFontStyle.SANS:
            return new GLib.Variant.string ("sans");
        case Ephy.PrefsReaderFontStyle.SERIF:
            return new GLib.Variant.string ("serif");
        default:
            return new GLib.Variant.string ("crashed");
        }
    }

    private static string reader_color_scheme_get_name (void* user_data, Ephy.PrefsReaderColorScheme scheme) {
        switch (scheme) {
        case Ephy.PrefsReaderColorScheme.LIGHT:
            return _("Light");
        case Ephy.PrefsReaderColorScheme.DARK:
            return _("Dark");
        default:
            assert_not_reached ();
        }
    }

    private static bool reader_color_scheme_get_mapping (GLib.Value value, GLib.Variant variant, void* user_data) {
        unowned string scheme = variant.get_string ();

        if (scheme == "light")
            value.set_uint (Ephy.PrefsReaderColorScheme.LIGHT);
        else if (scheme == "dark")
            value.set_uint (Ephy.PrefsReaderColorScheme.DARK);

        return true;
    }

    private static GLib.Variant reader_color_scheme_set_mapping (GLib.Value value, GLib.VariantType expected_type, void* user_data) {
        switch (value.get_uint ()) {
        case Ephy.PrefsReaderColorScheme.LIGHT:
            return new GLib.Variant.string ("light");
        case Ephy.PrefsReaderColorScheme.DARK:
            return new GLib.Variant.string ("dark");
        default:
            return new GLib.Variant.string ("crashed");
        }
    }

    private static bool font_desc_get_mapping (GLib.Value value, GLib.Variant variant, void* user_data) {
        var desc = Pango.FontDescription.from_string (variant.get_string ());
        value.set_boxed (desc);
        return true;
    }

    private static GLib.Variant font_desc_set_mapping (GLib.Value value, GLib.VariantType expected_type, void* user_data) {
        unowned Pango.FontDescription desc = (Pango.FontDescription) value.get_boxed ();
        return new GLib.Variant.string (desc.to_string ());
    }

    private void edit_user_file (string filename, string content_type) {
        var file = GLib.File.new_for_path (GLib.Path.build_filename (Ephy.profile_dir (), filename));

        file.create_async.begin (GLib.FileCreateFlags.NONE, GLib.Priority.DEFAULT, cancellable, (obj, res) => {
            try {
                file.create_async.end (res);
            } catch (GLib.IOError.CANCELLED e) {
                return;
            } catch (GLib.IOError.EXISTS e) {
            } catch (GLib.Error e) {
                C.warning ("Failed to create %s: %s", file.get_path (), e.message);
                return;
            }

            Ephy.file_launch_uri_handler (file, content_type, get_display (), Ephy.FileLaunchUriHandlerType.FILE);
        });
    }

    private void css_edit_button_clicked_cb () {
        edit_user_file (Defines.USER_STYLESHEET_FILENAME, "text/css");
    }

    private void js_edit_button_clicked_cb () {
        edit_user_file (Defines.USER_JAVASCRIPT_FILENAME, "text/javascript");
    }

    private void on_zoom_selected () {
        int selected = (int) default_zoom_row.get_selected ();

        Ephy.settings_get (Prefs.EPHY_PREFS_WEB_SCHEMA).set_double (Prefs.EPHY_PREFS_WEB_DEFAULT_ZOOM_LEVEL,
                                                                     Ephy.zoom_get_value (selected));
    }

    private void setup_appearance_page () {
        unowned GLib.Settings web_settings = Ephy.settings_get (Prefs.EPHY_PREFS_WEB_SCHEMA);
        unowned GLib.Settings reader_settings = Ephy.settings_get (Prefs.EPHY_PREFS_READER_SCHEMA);

        /* Fonts */
        web_settings.bind (Prefs.EPHY_PREFS_WEB_USE_GNOME_FONTS, use_gnome_fonts_row, "enable-expansion",
                           GLib.SettingsBindFlags.INVERT_BOOLEAN);

        web_settings.bind_with_mapping (Prefs.EPHY_PREFS_WEB_SANS_SERIF_FONT, sans_fontbutton, "font-desc",
                                        GLib.SettingsBindFlags.DEFAULT,
                                        font_desc_get_mapping, font_desc_set_mapping, null, null);
        web_settings.bind_with_mapping (Prefs.EPHY_PREFS_WEB_SERIF_FONT, serif_fontbutton, "font-desc",
                                        GLib.SettingsBindFlags.DEFAULT,
                                        font_desc_get_mapping, font_desc_set_mapping, null, null);
        web_settings.bind_with_mapping (Prefs.EPHY_PREFS_WEB_MONOSPACE_FONT, mono_fontbutton, "font-desc",
                                        GLib.SettingsBindFlags.DEFAULT,
                                        font_desc_get_mapping, font_desc_set_mapping, null, null);

        font_dialog = new Gtk.FontDialog ();
        sans_fontbutton.set_dialog (font_dialog);
        serif_fontbutton.set_dialog (font_dialog);
        mono_fontbutton.set_dialog (font_dialog);

        /* Reader Mode */
        reader_settings.bind_with_mapping (Prefs.EPHY_PREFS_READER_FONT_STYLE, reader_mode_font_style, "selected",
                                           GLib.SettingsBindFlags.DEFAULT,
                                           reader_font_style_get_mapping, reader_font_style_set_mapping, null, null);

        Adw.StyleManager.get_default ().bind_property ("system-supports-color-schemes",
                                                       reader_mode_color_scheme, "visible",
                                                       GLib.BindingFlags.SYNC_CREATE | GLib.BindingFlags.INVERT_BOOLEAN);

        reader_settings.bind_with_mapping (Prefs.EPHY_PREFS_READER_COLOR_SCHEME, reader_mode_color_scheme, "selected",
                                           GLib.SettingsBindFlags.DEFAULT,
                                           reader_color_scheme_get_mapping, reader_color_scheme_set_mapping, null, null);

        /* Style */
        web_settings.bind (Prefs.EPHY_PREFS_WEB_ENABLE_USER_CSS, css_row, "active", GLib.SettingsBindFlags.DEFAULT);
        web_settings.bind (Prefs.EPHY_PREFS_WEB_ENABLE_USER_CSS, css_edit_button, "sensitive", GLib.SettingsBindFlags.GET);
        css_edit_button.clicked.connect (css_edit_button_clicked_cb);

        web_settings.bind (Prefs.EPHY_PREFS_WEB_ENABLE_USER_JS, js_row, "active", GLib.SettingsBindFlags.DEFAULT);
        web_settings.bind (Prefs.EPHY_PREFS_WEB_ENABLE_USER_JS, js_edit_button, "sensitive", GLib.SettingsBindFlags.GET);
        js_edit_button.clicked.connect (js_edit_button_clicked_cb);

        default_zoom_row.set_selected (Ephy.zoom_get_index (web_settings.get_double (Prefs.EPHY_PREFS_WEB_DEFAULT_ZOOM_LEVEL)));

        default_zoom_row.notify["selected"].connect (on_zoom_selected);
    }
}
