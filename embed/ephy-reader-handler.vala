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

private class ReaderRequest : GLib.Object {
    private Ephy.ReaderHandler source_handler;
    private WebKit.URISchemeRequest scheme_request;
    private WebKit.WebView? web_view; /* created only if required */
    public GLib.Cancellable cancellable = new GLib.Cancellable ();
    private ulong load_changed_id;

    public ReaderRequest (Ephy.ReaderHandler handler, WebKit.URISchemeRequest request) {
        source_handler = handler;
        scheme_request = request;
    }

    private void finish (string? data, GLib.Error? error) {
        assert ((data != null && error == null) || (data == null && error != null));

        if (error != null) {
            scheme_request.finish_error (error);
        } else {
            var stream = new GLib.MemoryInputStream.from_bytes (new GLib.Bytes (data.data));
            scheme_request.finish (stream, data.length, "text/html");
        }

        if (load_changed_id > 0)
            web_view.disconnect (load_changed_id);
        load_changed_id = 0;
        cancellable.cancel ();

        /* The handler's list holds the last reference besides the caller's */
        source_handler.outstanding_requests.remove (this);
    }

    private static string? readability_get_property_string (JSC.Value jsc_value, string property) {
        if (!jsc_value.is_object ())
            return null;

        if (!jsc_value.object_has_property (property))
            return null;

        string? result = jsc_value.object_get_property (property).to_string ();

        return result == "null" ? null : result;
    }

    private static unowned string? enum_nick (GLib.Type enum_type, int value) {
        var enum_class = (GLib.EnumClass) enum_type.class_ref ();
        unowned GLib.EnumValue? enum_value = enum_class.get_value (value);

        return enum_value != null ? enum_value.value_nick : null;
    }

    private void readability_js_finished (WebKit.WebView view, GLib.AsyncResult result) {
        JSC.Value value;

        try {
            value = view.evaluate_javascript.end (result);
        } catch (GLib.Error error) {
            if (!(error is GLib.IOError.CANCELLED))
                C.warning ("Error running javascript: %s", error.message);
            return;
        }

        string? byline = readability_get_property_string (value, "byline");
        string? content = readability_get_property_string (value, "content");
        string? reading_time = readability_get_property_string (value, "reading_time");
        unowned string? title = view.get_title ();

        var encoded_byline = byline != null ? Ephy.encode_for_html (byline) : "";
        var encoded_reading_time = reading_time != null ? Ephy.encode_for_html (reading_time) : "";
        var encoded_title = Ephy.encode_for_html (title);

        var html = new GLib.StringBuilder ();
        GLib.Bytes style_css;

        try {
            style_css = GLib.resources_lookup_data ("/com/oculusdesktop/web/readability/reader.css",
                                                    GLib.ResourceLookupFlags.NONE);
        } catch (GLib.Error e) {
            GLib.error ("%s", e.message);
        }

        unowned GLib.Settings reader_settings = Ephy.settings_get (Prefs.EPHY_PREFS_READER_SCHEMA);
        unowned string? font_style = enum_nick (typeof (Ephy.PrefsReaderFontStyle),
                                                reader_settings.get_enum (Prefs.EPHY_PREFS_READER_FONT_STYLE));
        unowned string? color_scheme;

        unowned Adw.StyleManager style_manager = Adw.StyleManager.get_default ();

        if (style_manager.system_supports_color_schemes)
            color_scheme = style_manager.dark ? "dark" : "light";
        else
            color_scheme = enum_nick (typeof (Ephy.PrefsReaderColorScheme),
                                      reader_settings.get_enum (Prefs.EPHY_PREFS_READER_COLOR_SCHEME));

        html.append_printf ("<style>%s</style>" +
                            "<title>%s</title>" +
                            "<meta http-equiv='Content-Type' content='text/html;' charset='UTF-8'>" +
                            "<meta http-equiv='Content-Security-Policy' content=\"script-src 'none'\">" +
                            "<body class='%s %s'>" +
                            "<article>" +
                            "<h2>" +
                            "%s" +
                            "</h2>" +
                            "<i>" +
                            "%s" +
                            "</i>" +
                            "<br>" +
                            "<br>",
                            (string) style_css.get_data (),
                            encoded_title,
                            font_style,
                            color_scheme,
                            encoded_title,
                            encoded_byline);

        html.append (encoded_reading_time);
        html.append ("<br/><hr/>");

        /* We cannot encode the page content because it contains HTML tags inserted by
         * Readability.js. Upstream recommends that we use an XSS sanitizer like
         * DOMPurify plus Content-Security-Policy, but I'm not keen on adding more
         * bundled JS dependencies, and we have an advantage over Firefox in that we
         * don't need scripts to work at this point. So instead the above CSP
         * completely blocks all scripts, which should hopefully obviate the need for
         * a DOM purifier.
         *
         * Note the encoding for page title and byline is still required, as they're
         * not supposed to contain markup, and Readability.js unescapes them before
         * returning them to us.
         */
        html.append (content != null ? content : "");
        html.append ("</article>");
        html.append ("</body>");

        finish (html.str, null);
    }

    private void begin_get_source_from_web_view (WebKit.WebView view) {
        GLib.Bytes bytes;

        try {
            bytes = GLib.resources_lookup_data ("/com/oculusdesktop/web/readability/Readability.js",
                                                GLib.ResourceLookupFlags.NONE);
        } catch (GLib.Error error) {
            EmbedC.critical ("Failed to get Readability.js from resources: %s", error.message);
            return;
        }

        unowned uint8[] script = bytes.get_data ();
        view.evaluate_javascript.begin ((string) script, script.length,
                                        Defines.EPHY_READER_SCRIPT_WORLD_NAME,
                                        "resource:///com/oculusdesktop/web/readability/Readability.js",
                                        cancellable,
                                        (source, result) => {
            readability_js_finished ((WebKit.WebView) source, result);
        });
    }

    private void load_changed_cb (WebKit.WebView view, WebKit.LoadEvent load_event) {
        if (load_event == WebKit.LoadEvent.FINISHED) {
            view.disconnect (load_changed_id);
            load_changed_id = 0;

            begin_get_source_from_web_view (view);
        }
    }

    private void begin_get_source_from_uri (string uri) {
        unowned WebKit.NetworkSession network_session = Ephy.EmbedShell.get_default ().get_network_session ();

        assert (web_view == null);
        web_view = (WebKit.WebView) GLib.Object.new (typeof (WebKit.WebView), "network-session", network_session);

        assert (load_changed_id == 0);
        load_changed_id = web_view.load_changed.connect (load_changed_cb);

        web_view.load_uri (uri);
    }

    public void start () {
        unowned string original_uri = scheme_request.get_uri ();

        try {
            GLib.Uri.parse (original_uri, GLib.UriFlags.PARSE_RELAXED);
        } catch (GLib.UriError e) {
            /* Can't assert because user could theoretically input something weird */
            finish (null, new WebKit.NetworkError.FAILED (_("%s is not a valid URI").printf (original_uri)));
            return;
        }

        unowned WebKit.WebView? view = scheme_request.get_web_view ();
        if (view != null) {
            bool entering_reader_mode = false;

            view.get ("entering-reader-mode", out entering_reader_mode);
            if (!entering_reader_mode)
                view = null;
        }

        if (view != null) {
            begin_get_source_from_web_view (view);
        } else {
            /* Extract URI:
             * ephy-reader:https://example.com/whatever?xyz into https://example.com/whatever?xyz
             */
            assert (original_uri.has_prefix ("ephy-reader:"));
            begin_get_source_from_uri ((string) ((char*) original_uri + "ephy-reader:".length));
        }

        source_handler.outstanding_requests.prepend (this);
    }
}

public sealed class ReaderHandler : GLib.Object {
    internal GLib.List<ReaderRequest> outstanding_requests;

    public override void dispose () {
        foreach (unowned ReaderRequest request in outstanding_requests)
            request.cancellable.cancel ();
        outstanding_requests = null;

        base.dispose ();
    }

    public void handle_request (WebKit.URISchemeRequest request) {
        new ReaderRequest (this, request).start ();
    }
}

}
