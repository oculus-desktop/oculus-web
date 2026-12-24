/*
 *  Copyright © 2000-2003 Marco Pesenti Gritti
 *  Copyright © 2003, 2004, 2005 Christian Persch
 *  Copyright © 2004 Crispin Flowerday
 *  Copyright © 2004 Adam Hooper
 *  Copyright © 2012 Igalia S.L.
 *
 *  This file is part of Epiphany.
 *
 *  Epiphany is free software: you can redistribute it and/or modify
 *  it under the terms of the GNU General Public License as published by
 *  the Free Software Foundation, either version 3 of the License, or
 *  (at your option) any later version.
 *
 *  Epiphany is distributed in the hope that it will be useful,
 *  but WITHOUT ANY WARRANTY; without even the implied warranty of
 *  MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 *  GNU General Public License for more details.
 *
 *  You should have received a copy of the GNU General Public License
 *  along with Epiphany.  If not, see <http://www.gnu.org/licenses/>.
 */

namespace Ephy {

private class EmbedPrefs {
    private const string DEFAULT_ENCODING_SETTING = "default-charset";

    /* FIXME: Refactor this code to remove the need of those globals */
    public static WebKit.Settings? webkit_settings;
    private static GLib.FileMonitor? user_style_sheet_monitor;
    public static WebKit.UserStyleSheet? style_sheet;
    private static GLib.FileMonitor? user_javascript_monitor;
    public static WebKit.UserScript? javascript;
    public static GLib.List<unowned WebKit.UserContentManager> ucm_list;

    private static void update_user_style_on_all_ucm () {
        foreach (unowned WebKit.UserContentManager ucm in ucm_list) {
            ucm.remove_all_style_sheets ();
            if (style_sheet != null)
                ucm.add_style_sheet (style_sheet);
        }
    }

    /* The contents of a user file, or null if there is nothing in it */
    private delegate void TextCallback (string? text);

    private static void read_user_file (GLib.File file, owned TextCallback callback) {
        file.read_async.begin (GLib.Priority.DEFAULT, null, (obj, res) => {
            GLib.FileInputStream input_stream;

            try {
                input_stream = file.read_async.end (res);
            } catch (GLib.Error e) {
                return;
            }

            var output_stream = new GLib.MemoryOutputStream.resizable ();
            output_stream.splice_async.begin (input_stream,
                                              GLib.OutputStreamSpliceFlags.CLOSE_SOURCE | GLib.OutputStreamSpliceFlags.CLOSE_TARGET,
                                              GLib.Priority.DEFAULT, null, (obj2, res2) => {
                ssize_t bytes = -1;

                try {
                    bytes = output_stream.splice_async.end (res2);
                } catch (GLib.Error e) {
                }

                if (bytes > 0)
                    callback (EmbedC.strndup ((uint8*) output_stream.get_data (), bytes));
                else
                    callback (null);
            });
        });
    }

    private static void read_user_style_sheet (GLib.File file) {
        read_user_file (file, (text) => {
            style_sheet = null;
            if (text != null) {
                style_sheet = new WebKit.UserStyleSheet (text, WebKit.UserContentInjectedFrames.ALL_FRAMES,
                                                         WebKit.UserStyleLevel.USER, null, null);
            }
            update_user_style_on_all_ucm ();
        });
    }

    private static void user_style_sheet_file_changed (GLib.File file, GLib.File? other_file,
                                                       GLib.FileMonitorEvent event_type) {
        if (event_type == GLib.FileMonitorEvent.CHANGES_DONE_HINT)
            read_user_style_sheet (file);
    }

    private static void callback_user_stylesheet (GLib.Settings settings, string key) {
        bool value = settings.get_boolean (key);

        if (user_style_sheet_monitor != null) {
            user_style_sheet_monitor.changed.disconnect (user_style_sheet_file_changed);
            user_style_sheet_monitor = null;
        }

        style_sheet = null;

        if (!value) {
            update_user_style_on_all_ucm ();
            return;
        }

        var file = GLib.File.new_for_path (GLib.Path.build_filename (Ephy.profile_dir (), Defines.USER_STYLESHEET_FILENAME));

        read_user_style_sheet (file);

        try {
            user_style_sheet_monitor = file.monitor_file (GLib.FileMonitorFlags.NONE);
            user_style_sheet_monitor.changed.connect (user_style_sheet_file_changed);
        } catch (GLib.Error e) {
            C.warning ("Could not create a file monitor for %s: %s", file.get_uri (), e.message);
        }
    }

    private static void update_user_javascript_on_all_ucm () {
        foreach (unowned WebKit.UserContentManager ucm in ucm_list) {
            ucm.remove_all_scripts ();
            if (javascript != null)
                ucm.add_script (javascript);
        }
    }

    private static void read_user_javascript (GLib.File file) {
        read_user_file (file, (text) => {
            javascript = null;
            if (text != null) {
                javascript = new WebKit.UserScript (text, WebKit.UserContentInjectedFrames.ALL_FRAMES,
                                                    WebKit.UserScriptInjectionTime.END, null, null);
            }
            update_user_javascript_on_all_ucm ();
        });
    }

    private static void user_javascript_file_changed (GLib.File file, GLib.File? other_file,
                                                      GLib.FileMonitorEvent event_type) {
        if (event_type == GLib.FileMonitorEvent.CHANGES_DONE_HINT)
            read_user_javascript (file);
    }

    private static void callback_user_javascript (GLib.Settings settings, string key) {
        bool value = settings.get_boolean (key);

        if (user_javascript_monitor != null) {
            user_javascript_monitor.changed.disconnect (user_javascript_file_changed);
            /* FIXME: this drops the style sheet's monitor, as the C code did */
            user_style_sheet_monitor = null;
        }

        if (!value) {
            update_user_javascript_on_all_ucm ();
            return;
        }

        var file = GLib.File.new_for_path (GLib.Path.build_filename (Ephy.profile_dir (), Defines.USER_JAVASCRIPT_FILENAME));

        read_user_javascript (file);

        try {
            user_javascript_monitor = file.monitor_file (GLib.FileMonitorFlags.NONE);
            user_javascript_monitor.changed.connect (user_javascript_file_changed);
        } catch (GLib.Error e) {
            C.warning ("Could not create a file monitor for %s: %s", file.get_uri (), e.message);
        }
    }

    private static void callback_user_agent (GLib.Settings settings, string key) {
        webkit_settings.set_user_agent (Ephy.user_agent_get ());
    }

    private static void apply_font_size (GLib.Settings settings, string key, string webkit_pref) {
        var desc = Pango.FontDescription.from_string (settings.get_string (key));
        int size = desc.get_size ();

        if (!desc.get_size_is_absolute ())
            size /= Pango.SCALE;

        webkit_settings.set (webkit_pref, WebKit.Settings.font_size_to_pixels (size));
    }

    private static void apply_font_family (GLib.Settings settings, string key, string webkit_pref) {
        var desc = Pango.FontDescription.from_string (settings.get_string (key));

        webkit_settings.set (webkit_pref, desc.get_family ());
    }

    /* Applies one of the font settings now and whenever it changes */
    private static void watch_font (GLib.Settings settings, string key, string webkit_pref, bool family) {
        if (family) {
            apply_font_family (settings, key, webkit_pref);
            settings.changed[key].connect ((s, k) => { apply_font_family (s, k, webkit_pref); });
        } else {
            apply_font_size (settings, key, webkit_pref);
            settings.changed[key].connect ((s, k) => { apply_font_size (s, k, webkit_pref); });
        }
    }

    private static string[] normalize_languages (string[] languages) {
        string[] langs = {};

        foreach (unowned string language in languages) {
            if (language == "system") {
                foreach (unowned string sys_lang in Ephy.langs_get_languages ())
                    langs += sys_lang.replace ("-", "_");
            } else {
                langs += language.replace ("-", "_");
            }
        }

        return langs;
    }

    /* Based on Christian Persch's code from gecko backend of epiphany
     *  (old transform_accept_languages_list() function) */
    private static void callback_accept_languages (GLib.Settings settings, string key) {
        unowned WebKit.WebContext web_context = Ephy.EmbedShell.get_default ().get_web_context ();
        var languages = settings.get_strv (key);

        unowned C.CharArray array = C.array_new (true, false, (uint) sizeof (void*));

        foreach (unowned string language in languages) {
            if (language == "system") {
                Ephy.langs_append_languages (array);
            } else if (language != "") {
                string str = language;
                C.array_append_val (array, (owned) str);
            }
        }

        Ephy.langs_sanitise (array);

        var sanitised = C.array_free_to_strv (array, false);
        web_context.set_preferred_languages (sanitised);

        if (Ephy.settings_get (Prefs.EPHY_PREFS_WEB_SCHEMA).get_boolean (Prefs.EPHY_PREFS_WEB_ENABLE_SPELL_CHECKING))
            web_context.set_spell_checking_languages (normalize_languages (sanitised));
    }

    private static void callback_gnome_fonts (GLib.Settings settings, string key) {
        if (settings.get_boolean (key)) {
            webkit_settings.set ("default-font-family", "serif",
                                 "serif-font-family", "serif",
                                 "sans-serif-font-family", "sans-serif",
                                 "monospace-font-family", "monospace",
                                 "default-font-size", WebKit.Settings.font_size_to_pixels (12),
                                 "default-monospace-font-size", WebKit.Settings.font_size_to_pixels (10));
        } else {
            /* Sync with Epiphany values */
            apply_font_size (settings, Prefs.EPHY_PREFS_WEB_SERIF_FONT, "default-font-size");
            apply_font_size (settings, Prefs.EPHY_PREFS_WEB_MONOSPACE_FONT, "default-monospace-font-size");

            apply_font_family (settings, Prefs.EPHY_PREFS_WEB_SERIF_FONT, "default-font-family");
            apply_font_family (settings, Prefs.EPHY_PREFS_WEB_SANS_SERIF_FONT, "sans-serif-font-family");
            apply_font_family (settings, Prefs.EPHY_PREFS_WEB_MONOSPACE_FONT, "monospace-font-family");
            apply_font_family (settings, Prefs.EPHY_PREFS_WEB_SERIF_FONT, "serif-font-family");
        }
    }

    private static void callback_enable_spell_checking (GLib.Settings settings, string key) {
        unowned WebKit.WebContext web_context = Ephy.EmbedShell.get_default ().get_web_context ();
        bool value = settings.get_boolean (key);

        web_context.set_spell_checking_enabled (value);

        if (value) {
            var languages = settings.get_strv (Prefs.EPHY_PREFS_WEB_LANGUAGE);

            web_context.set_spell_checking_languages (normalize_languages (languages));
        }
    }

    private static void callback_enable_website_data_storage (GLib.Settings settings, string key) {
        bool value = settings.get_boolean (key);

        webkit_settings.set_enable_html5_database (value);
        webkit_settings.set_enable_html5_local_storage (value);

        unowned WebKit.NetworkSession network_session = Ephy.EmbedShell.get_default ().get_network_session ();
        unowned WebKit.CookieManager manager = network_session.get_cookie_manager ();
        manager.set_accept_policy (value ? WebKit.CookieAcceptPolicy.ALWAYS : WebKit.CookieAcceptPolicy.NEVER);
    }

    private static void callback_hardware_acceleration_policy (GLib.Settings settings, string key) {
        if (settings.get_enum (key) == Ephy.PrefsWebHardwareAccelerationPolicy.NEVER)
            webkit_settings.set_hardware_acceleration_policy (WebKit.HardwareAccelerationPolicy.NEVER);
        else
            webkit_settings.set_hardware_acceleration_policy (WebKit.HardwareAccelerationPolicy.ALWAYS);
    }

    public static void initialize () {
        webkit_settings = (WebKit.Settings) GLib.Object.new (typeof (WebKit.Settings),
                                                             "enable-developer-extras", true,
                                                             "enable-media-stream", true,
                                                             "enable-smooth-scrolling", true);

        unowned GLib.Settings web = Ephy.settings_get (Prefs.EPHY_PREFS_WEB_SCHEMA);

        /* Epiphany font settings */
        watch_font (web, Prefs.EPHY_PREFS_WEB_SERIF_FONT, "default-font-size", false);
        watch_font (web, Prefs.EPHY_PREFS_WEB_MONOSPACE_FONT, "default-monospace-font-size", false);
        watch_font (web, Prefs.EPHY_PREFS_WEB_SERIF_FONT, "default-font-family", true);
        watch_font (web, Prefs.EPHY_PREFS_WEB_SANS_SERIF_FONT, "sans-serif-font-family", true);
        watch_font (web, Prefs.EPHY_PREFS_WEB_MONOSPACE_FONT, "monospace-font-family", true);
        watch_font (web, Prefs.EPHY_PREFS_WEB_SERIF_FONT, "serif-font-family", true);

        callback_gnome_fonts (web, Prefs.EPHY_PREFS_WEB_USE_GNOME_FONTS);
        web.changed[Prefs.EPHY_PREFS_WEB_USE_GNOME_FONTS].connect (callback_gnome_fonts);
        callback_enable_spell_checking (web, Prefs.EPHY_PREFS_WEB_ENABLE_SPELL_CHECKING);
        web.changed[Prefs.EPHY_PREFS_WEB_ENABLE_SPELL_CHECKING].connect (callback_enable_spell_checking);
        callback_user_stylesheet (web, Prefs.EPHY_PREFS_WEB_ENABLE_USER_CSS);
        web.changed[Prefs.EPHY_PREFS_WEB_ENABLE_USER_CSS].connect (callback_user_stylesheet);
        callback_user_javascript (web, Prefs.EPHY_PREFS_WEB_ENABLE_USER_JS);
        web.changed[Prefs.EPHY_PREFS_WEB_ENABLE_USER_JS].connect (callback_user_javascript);
        callback_accept_languages (web, Prefs.EPHY_PREFS_WEB_LANGUAGE);
        web.changed[Prefs.EPHY_PREFS_WEB_LANGUAGE].connect (callback_accept_languages);
        callback_user_agent (web, Prefs.EPHY_PREFS_WEB_USER_AGENT);
        web.changed[Prefs.EPHY_PREFS_WEB_USER_AGENT].connect (callback_user_agent);
        callback_enable_website_data_storage (web, Prefs.EPHY_PREFS_WEB_ENABLE_WEBSITE_DATA_STORAGE);
        web.changed[Prefs.EPHY_PREFS_WEB_ENABLE_WEBSITE_DATA_STORAGE].connect (callback_enable_website_data_storage);
        callback_hardware_acceleration_policy (web, Prefs.EPHY_PREFS_WEB_HARDWARE_ACCELERATION_POLICY);
        web.changed[Prefs.EPHY_PREFS_WEB_HARDWARE_ACCELERATION_POLICY].connect (callback_hardware_acceleration_policy);

        Ephy.settings_get (Prefs.EPHY_PREFS_SCHEMA).bind (Prefs.EPHY_PREFS_ENABLE_CARET_BROWSING,
                                                            webkit_settings, "enable-caret-browsing",
                                                            GLib.SettingsBindFlags.GET);
        /* WebKit blocks window.open () without a user gesture itself: no policy decision is asked for it */
        web.bind (Prefs.EPHY_PREFS_WEB_ENABLE_POPUPS, webkit_settings, "javascript-can-open-windows-automatically",
                  GLib.SettingsBindFlags.GET);
        web.bind (Prefs.EPHY_PREFS_WEB_FONT_MIN_SIZE, webkit_settings, "minimum-font-size",
                  GLib.SettingsBindFlags.GET);
        web.bind (Prefs.EPHY_PREFS_WEB_DEFAULT_ENCODING, webkit_settings, DEFAULT_ENCODING_SETTING,
                  GLib.SettingsBindFlags.GET);
        web.bind (Prefs.EPHY_PREFS_WEB_ENABLE_SITE_SPECIFIC_QUIRKS, webkit_settings, "enable-site-specific-quirks",
                  GLib.SettingsBindFlags.GET);
        web.bind (Prefs.EPHY_PREFS_WEB_ENABLE_NAVIGATION_GESTURES, webkit_settings,
                  "enable-back-forward-navigation-gestures", GLib.SettingsBindFlags.GET);
    }
}

public unowned WebKit.Settings embed_prefs_get_settings () {
    if (EmbedPrefs.webkit_settings == null)
        EmbedPrefs.initialize ();

    return EmbedPrefs.webkit_settings;
}

public void embed_prefs_apply_user_style (WebKit.UserContentManager ucm) {
    if (EmbedPrefs.style_sheet != null)
        ucm.add_style_sheet (EmbedPrefs.style_sheet);
}

public void embed_prefs_apply_user_javascript (WebKit.UserContentManager ucm) {
    if (EmbedPrefs.javascript != null)
        ucm.add_script (EmbedPrefs.javascript);
}

public void embed_prefs_register_ucm (WebKit.UserContentManager ucm) {
    EmbedPrefs.ucm_list.append (ucm);
}

public void embed_prefs_unregister_ucm (WebKit.UserContentManager ucm) {
    EmbedPrefs.ucm_list.remove (ucm);
}

}
