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

private class ViewSourceRequest : GLib.Object {
    private Ephy.ViewSourceHandler source_handler;
    private WebKit.URISchemeRequest scheme_request;
    private WebKit.WebView? web_view; /* created only if required */
    public GLib.Cancellable cancellable = new GLib.Cancellable ();
    private ulong load_changed_id;

    public ViewSourceRequest (Ephy.ViewSourceHandler handler, WebKit.URISchemeRequest request) {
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

    private void web_resource_data_cb (WebKit.WebResource resource, GLib.AsyncResult result) {
        uint8[] data;

        try {
            data = EmbedC.web_resource_get_data_finish (resource, result);
        } catch (GLib.Error error) {
            finish (null, error);
            return;
        }

        /* Convert data to a string */
        var data_str = EmbedC.strndup ((uint8*) data, data.length);

        var encoded_str = Ephy.encode_for_html (data_str);
        var encoded_uri = Ephy.encode_for_html (resource.get_uri ());

        var html = ("<head>" +
                    "  <link rel='stylesheet' href='ephy-resource:///com/oculusdesktop/web/highlightjs/nnfx-light.css' media='(prefers-color-scheme: no-preference), (prefers-color-scheme: light)'>" +
                    "  <link rel='stylesheet' href='ephy-resource:///com/oculusdesktop/web/highlightjs/nnfx-dark.css' media='(prefers-color-scheme: dark)'>" +
                    "  <link rel='stylesheet' href='ephy-resource:///com/oculusdesktop/web/highlightjs/oculus-web.css'>" +
                    "  <title>%s</title>" +
                    "</head>" +
                    "<body class='hljs'>" +
                    "  <script src='ephy-resource:///com/oculusdesktop/web/highlightjs/highlight.js'></script>" +
                    "  <script src='ephy-resource:///com/oculusdesktop/web/highlightjs/highlightjs-line-numbers.js'></script>" +
                    "  <script>hljs.highlightAll();" +
                    "          hljs.initLineNumbersOnLoad();</script>" +
                    "  <pre><code class='html'>%s</code></pre>" +
                    "</body>").printf (encoded_uri, encoded_str);

        finish (html, null);
    }

    private void begin_get_source_from_web_view (WebKit.WebView view) {
        unowned WebKit.WebResource? resource = view.get_main_resource ();
        assert (resource != null);

        resource.get_data.begin (cancellable, (source, result) => {
            web_resource_data_cb ((WebKit.WebResource) source, result);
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
        unowned Ephy.EmbedShell shell = Ephy.EmbedShell.get_default ();

        web_view = (WebKit.WebView) GLib.Object.new (typeof (WebKit.WebView),
                                                     "web-context", shell.get_web_context (),
                                                     "network-session", shell.get_network_session ());

        assert (load_changed_id == 0);
        load_changed_id = web_view.load_changed.connect (load_changed_cb);

        web_view.load_uri (uri);
    }

    private static unowned WebKit.WebView? get_web_view_matching_uri (string uri) {
        unowned Gtk.Window? window = Ephy.EmbedShell.get_default ().get_active_window ();

        if (window == null || !(window is Ephy.EmbedContainer))
            return null;

        foreach (unowned Ephy.Embed embed in ((Ephy.EmbedContainer) window).get_children ()) {
            if (embed.has_load_pending ())
                continue;

            unowned Ephy.WebView view = embed.web_view;
            if (view.ephy_is_loading ())
                continue;

            if (view.get_address () == uri)
                return view;
        }

        return null;
    }

    public void start () {
        unowned string original_uri = scheme_request.get_uri ();

        /* Convert e.g. view-source:https://gnome.org to https://gnome.org */
        unowned string converted_uri = (string) ((char*) original_uri + Defines.EPHY_VIEW_SOURCE_SCHEME.length + 1);

        bool valid = false;
        try {
            valid = GLib.Uri.parse (converted_uri, GLib.UriFlags.PARSE_RELAXED).get_scheme () != null;
        } catch (GLib.UriError e) {
        }

        if (!valid) {
            finish (null, new WebKit.NetworkError.FAILED (_("%s is not a valid URI").printf (original_uri)));
            return;
        }

        source_handler.outstanding_requests.prepend (this);

        unowned WebKit.WebView? view = get_web_view_matching_uri (converted_uri);
        if (view != null)
            begin_get_source_from_web_view (view);
        else
            begin_get_source_from_uri (converted_uri);
    }
}

public sealed class ViewSourceHandler : GLib.Object {
    internal GLib.List<ViewSourceRequest> outstanding_requests;

    public override void dispose () {
        foreach (unowned ViewSourceRequest request in outstanding_requests)
            request.cancellable.cancel ();
        outstanding_requests = null;

        base.dispose ();
    }

    public void handle_request (WebKit.URISchemeRequest request) {
        new ViewSourceRequest (this, request).start ();
    }
}

}
