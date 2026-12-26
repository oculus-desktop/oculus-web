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

/* The most visited pages, as the overview shows them */
public Ephy.HistoryQuery history_query_new_for_overview () {
    var query = new Ephy.HistoryQuery ();

    query.sort_type = Ephy.HistorySortType.MOST_VISITED;
    query.limit = AboutHandler.OVERVIEW_MAX_ITEMS;
    query.ignore_hidden = true;
    query.ignore_local = true;

    return query;
}

/* Carries the list of web apps back from the thread that reads it */
private class AboutApplications : GLib.Object {
    public GLib.List<Ephy.WebApplication> applications;
}

public sealed class AboutHandler : GLib.Object {
    internal const int OVERVIEW_MAX_ITEMS = 9;
    private const string PAGE_TEMPLATE_ABOUT_CSS = "ephy-resource:///com/oculusdesktop/web/page-templates/about.css";

    private Ephy.SMaps? smaps;

    private unowned Ephy.SMaps get_smaps () {
        if (smaps == null)
            smaps = new Ephy.SMaps ();

        return smaps;
    }

    private static void finish_request (WebKit.URISchemeRequest request, string data) {
        var stream = new GLib.MemoryInputStream.from_bytes (new GLib.Bytes (data.data));

        request.finish (stream, data.length, "text/html");
    }

    private static string? icon_path (string icon_name, int size, Gtk.IconLookupFlags flags) {
        var icon_theme = Gtk.IconTheme.get_for_display (Gdk.Display.get_default ());
        var paintable = icon_theme.lookup_icon (icon_name, null, size, 1, Gtk.TextDirection.LTR, flags);
        GLib.File? file = paintable != null ? paintable.get_file () : null;

        return file != null ? file.get_path () : null;
    }

    private static void memory_thread (GLib.Task task, GLib.Object source_object, void* task_data,
                                       GLib.Cancellable? cancellable) {
        unowned AboutHandler handler = (AboutHandler) source_object;

        C.task_return_string (task, handler.get_smaps ().to_html ());
    }

    private bool handle_memory (WebKit.URISchemeRequest request) {
        var task = C.task_new (this, null, (source, result) => {
            var data_str = new GLib.StringBuilder ("<html>");
            string? memory = null;

            try {
                memory = C.task_propagate_string ((GLib.Task) result);
            } catch (GLib.Error e) {
            }

            if (memory != null) {
                data_str.append_printf ("<head><title>%s</title>" +
                                        "<meta http-equiv=\"Content-Type\" content=\"text/html; charset=utf-8\" />" +
                                        "<link href=\"" + PAGE_TEMPLATE_ABOUT_CSS + "\" rel=\"stylesheet\" type=\"text/css\">" +
                                        "</head><body>" +
                                        "<div id='memory'>",
                                        _("Memory usage"));

                data_str.append_printf ("<h1>%s</h1>", _("Memory usage"));
                data_str.append (memory);

                data_str.append ("</div>");
            }

            data_str.append ("</html>");

            finish_request (request, data_str.str);
        });
        task.run_in_thread (memory_thread);

        return true;
    }

    private bool handle_about (WebKit.URISchemeRequest request) {
        var version = _("Version %s").printf (Config.VERSION);
        string? path = icon_path (Config.APPLICATION_ID, 256, Gtk.IconLookupFlags.FORCE_REGULAR);
        unowned string name = Config.TECH_PREVIEW == 0 ? "Oculus Web" : _("Oculus Web Technology Preview");

        var data = ("<html><head><title>%s</title>" +
                    "<meta http-equiv=\"Content-Type\" content=\"text/html; charset=utf-8\" />" +
                    "<link href=\"" + PAGE_TEMPLATE_ABOUT_CSS + "\" rel=\"stylesheet\" type=\"text/css\">" +
                    "</head><body>" +
                    "<div id=\"about-app\">" +
                    "<div class=\"dialog\">" +
                    "<img id=\"about-icon\" src=\"file://%s\"/>" +
                    "<h1 id=\"about-title\">%s</h1>" +
                    "<h2 id=\"about-subtitle\">%s</h2>" +
                    "<p id=\"about-tagline\">%s</p>" +
                    "<table class=\"properties\">" +
                    "<tr><td class=\"prop-label\">%s</td><td class=\"prop-value\">%u.%u.%u</td></tr>" +
                    "</table>" +
                    "</div></div></body></html>").printf (
            _("About Oculus Web"),
            path != null ? path : "",
            name,
            version,
            _("A simple, clean, beautiful view of the web"),
            "WebKitGTK", WebKit.get_major_version (), WebKit.get_minor_version (), WebKit.get_micro_version ());

        finish_request (request, data);

        return true;
    }

    private static void applications_thread (GLib.Task task, GLib.Object source_object, void* task_data,
                                             GLib.Cancellable? cancellable) {
        var holder = new AboutApplications ();
        holder.applications = Ephy.web_application_get_application_list ();

        EmbedC.task_return_pointer (task, holder.ref (), GLib.Object.unref);
    }

    private static void applications_finished (WebKit.URISchemeRequest request, GLib.List<Ephy.WebApplication>? applications) {
        unowned Ephy.WebView? view = (Ephy.WebView?) request.get_web_view ();

        /* The tab may have been closed while the list was being read */
        if (view == null) {
            finish_request (request, "<html></html>");
            return;
        }

        /* The load has started, but has not been committed yet, so it's not too late to register. */
        view.register_message_handler_for_next_load (Ephy.WebViewMessageHandler.ABOUT_APPS_MESSAGE_HANDLER);

        var data_str = new GLib.StringBuilder ();

        if (applications.length () > 0) {
            var page_id = view.get_page_id ().to_string ();

            data_str.append_printf ("<html><head><title>%s</title>" +
                                    "<meta http-equiv=\"Content-Type\" content=\"text/html; charset=utf-8\" />" +
                                    "<link href=\"" + PAGE_TEMPLATE_ABOUT_CSS + "\" rel=\"stylesheet\" type=\"text/css\">" +
                                    "<script>" +
                                    "  function launchWebApp(appID, appName) {" +
                                    "    window.webkit.messageHandlers.aboutApps.postMessage({action: 'launch', app: appID, name: appName, page: %s});" +
                                    "  }" +
                                    "  function deleteWebApp(appID, appName) {" +
                                    "    window.webkit.messageHandlers.aboutApps.postMessage({action: 'remove', app: appID, name: appName, page: %s});" +
                                    "  }" +
                                    "</script>" +
                                    "</head><div id=\"applications\"><body class=\"applications-body\"><h1>%s</h1>" +
                                    "<p>%s</p>",
                                    _("Apps"),
                                    page_id,
                                    page_id,
                                    _("Apps"),
                                    _("List of installed web apps"));

            data_str.append ("<table>");

            foreach (unowned Ephy.WebApplication app in applications) {
                if (Ephy.web_application_is_system (app))
                    continue;

                var date = GLib.Date ();
                date.set_time_t ((time_t) app.install_date_uint64);
                char install_date[128];
                date.strftime (install_date, "%x");

                /* In the sandbox we don't have access to the host side icon file */
                unowned string? app_icon_path = Xdp.Portal.running_under_sandbox () ? app.tmp_icon_path : app.icon_path;

                if (app_icon_path == null) {
                    C.warning ("Failed to get icon path for app %s", app.id);
                    continue;
                }

                /* Most of these fields are at least semi-trusted. The app ID was chosen
                 * by ephy so it's safe. The icon URL could be changed by the user to
                 * something else after web app creation, though, so better not fully
                 * trust it. Then the app name and the main URL could contain anything
                 * at all, so those need to be encoded for sure. Install date should be
                 * fine because it's constructed by Epiphany.
                 */
                var encoded_icon_path = Ephy.encode_for_html_attribute (app_icon_path);
                var encoded_name = Ephy.encode_for_html (app.name);
                var encoded_url = Ephy.encode_for_html (app.url);
                data_str.append_printf ("<tbody><tr id =\"%s\">" +
                                        "<td class=\"icon\"><img width=64 height=64 src=\"file://%s\"></img></td>" +
                                        "<td class=\"data\"><div class=\"appname\">%s</div><div class=\"appurl\">%s</div></td>" +
                                        "<td class=\"input\"><input type=\"button\" value=\"%s\" " +
                                        "onclick=\"const appRow = this.closest('tr'); launchWebApp(appRow.id, appRow.querySelector('.appname').innerText);\" " +
                                        "class=\"suggested-action\"></td>  " +
                                        "<td class=\"input\"><input type=\"button\" value=\"%s\" " +
                                        "onclick=\"const appRow = this.closest('tr'); deleteWebApp(appRow.id, appRow.querySelector('.appname').innerText);\" " +
                                        "class=\"destructive-action\"></td>" +
                                        "<td class=\"date\">%s <br /> %s</td></tr></tbody>",
                                        app.id, encoded_icon_path, encoded_name, encoded_url, _("Launch"), _("Delete"),
                                        /* Note for translators: this refers to the installation date. */
                                        _("Installed on:"), (string) install_date);
            }

            data_str.append ("</table></div></body></html>");
        } else {
            data_str.append_printf ("<html><head><title>%s</title>" +
                                    "<meta http-equiv=\"Content-Type\" content=\"text/html; charset=utf-8\" />" +
                                    "<link href=\"" + PAGE_TEMPLATE_ABOUT_CSS + "\" rel=\"stylesheet\" type=\"text/css\">" +
                                    "</head><body class=\"applications-body\">",
                                    _("Apps"));

            string? path = icon_path ("application-x-addon-symbolic", 128, (Gtk.IconLookupFlags) 0);

            data_str.append_printf ("  <div id=\"overview\" class=\"overview-empty\">\n" +
                                    "    <img src=\"file://%s\"/>\n" +
                                    "    <div><h1>%s</h1></div>\n" +
                                    "    <div><p>%s</p></div>\n" +
                                    "  </div>\n" +
                                    "</body></html>\n",
                                    path != null ? path : "",
                                    /* Displayed when opening applications without any installed web apps. */
                                    _("Apps"), _("You can add your favorite website by clicking <b>Install as Web App…</b> within the page menu."));
        }

        finish_request (request, data_str.str);
    }

    private bool handle_applications (WebKit.URISchemeRequest request) {
        var task = C.task_new (this, null, (source, result) => {
            try {
                var holder = (AboutApplications) EmbedC.task_propagate_pointer ((GLib.Task) result);
                applications_finished (request, holder.applications);
                /* The reference the thread handed over */
                holder.unref ();
            } catch (GLib.Error e) {
            }
        });
        task.run_in_thread (applications_thread);

        return true;
    }

    private static void overview_query_finished (Ephy.HistoryService history, GLib.AsyncResult result,
                                                 WebKit.URISchemeRequest request) {
        GLib.List<Ephy.HistoryURL> urls;

        try {
            urls = history.query_urls_finish (result);
        } catch (GLib.Error error) {
            if (!(error is GLib.IOError.CANCELLED))
                C.warning ("Failed to query overview URLs: %s", error.message);
            return;
        }

        unowned Ephy.SnapshotService snapshot_service = Ephy.SnapshotService.get_default ();
        unowned Ephy.EmbedShell shell = Ephy.EmbedShell.get_default ();

        var data_str = new GLib.StringBuilder ();

        var lang = Gtk.get_default_language ().to_string ();
        for (char* p = (char*) lang; *p != '\0'; p++) {
            if (*p == '_' || *p == '-' || *p == '@') {
                *p = '\0';
                break;
            }
        }

        data_str.append_printf ("<html xml:lang=\"%s\" lang=\"%s\" dir=\"%s\">\n" +
                                "<head>\n" +
                                "  <title>%s</title>\n" +
                                "  <meta http-equiv=\"content-type\" content=\"text/html; charset=utf-8\" />\n" +
                                "  <meta name=\"viewport\" content=\"width=device-width\">" +
                                "  <link href=\"" + PAGE_TEMPLATE_ABOUT_CSS + "\" rel=\"stylesheet\" type=\"text/css\">\n" +
                                "  <script> </script>\n" +
                                "</head>\n" +
                                "<body>\n",
                                lang, lang,
                                Gtk.Widget.get_default_direction () == Gtk.TextDirection.RTL ? "rtl" : "ltr",
                                _(Defines.NEW_TAB_PAGE_TITLE));

        if (urls.length () == 0) {
            string? path = icon_path (Config.APPLICATION_ID + "-symbolic", 128, (Gtk.IconLookupFlags) 0);

            data_str.append_printf ("  <div id=\"overview\" class=\"overview-empty\">\n" +
                                    "    <img src=\"file://%s\"/>\n" +
                                    "    <div><h1>%s</h1></div>\n" +
                                    "    <div><p>%s</p></div>\n" +
                                    "  </div>\n" +
                                    "</body></html>\n",
                                    path != null ? path : "",
                                    /* Displayed when opening the browser for the first time. */
                                    _("Welcome to Oculus Web"), _("Start browsing and your most-visited sites will appear here."));
        } else {
            data_str.append ("<div id=\"overview\">\n");

            data_str.append ("<div id=\"most-visited-grid\">\n");

            foreach (unowned Ephy.HistoryURL url in urls) {
                string thumbnail_style = "";

                unowned string? snapshot = snapshot_service.lookup_cached_snapshot_path (url.url);
                if (snapshot != null)
                    thumbnail_style = " style=\"background: url(file://%s) no-repeat; background-size: 100%%;\"".printf (snapshot);
                else
                    shell.schedule_thumbnail_update (url);

                /* Title and URL are controlled by web content and could be malicious. */
                var entity_encoded_title = Ephy.encode_for_html (url.title);
                var attribute_encoded_title = Ephy.encode_for_html_attribute (url.title);
                var encoded_url = Ephy.encode_for_html_attribute (url.url);
                data_str.append_printf ("<a class=\"%s\" title=\"%s\" href=\"%s\">" +
                                        "  <div class=\"overview-close-button\" title=\"%s\"></div>" +
                                        "  <div class=\"overview-pin-button\" title=\"%s\"></div>" +
                                        "  <span class=\"overview-thumbnail\"%s></span>" +
                                        "  <span class=\"overview-title\">%s</span>" +
                                        "</a>",
                                        url.pinned ? "overview-item overview-item-pinned" : "overview-item",
                                        attribute_encoded_title, encoded_url, _("Remove from overview"),
                                        url.pinned ? _("Unpin from overview") : _("Pin to overview"),
                                        thumbnail_style,
                                        entity_encoded_title);
            }

            data_str.append ("  </div>\n" +
                             "  </div>\n" +
                             "</body></html>\n");
        }

        finish_request (request, data_str.str);
    }

    private bool handle_newtab (WebKit.URISchemeRequest request) {
        var data = ("<html style=\"color-scheme: light dark;\"><head><title>%s</title>" +
                    "<meta http-equiv=\"Content-Type\" content=\"text/html; charset=utf-8\" />" +
                    "</head><body></body></html>").printf (_(Defines.NEW_TAB_PAGE_TITLE));

        finish_request (request, data);

        return true;
    }

    private bool handle_html_overview (WebKit.URISchemeRequest request) {
        unowned Ephy.HistoryService history = Ephy.EmbedShell.get_default ().get_global_history_service ();
        var query = history_query_new_for_overview ();

        history.query_urls (query, null, (source, result) => {
            overview_query_finished ((Ephy.HistoryService) source, result, request);
        });

        return true;
    }

    private bool handle_incognito (WebKit.URISchemeRequest request) {
        if (Ephy.EmbedShell.get_default ().mode != Ephy.EmbedShellMode.INCOGNITO)
            return false;

        var data = ("<html>\n" +
                    "<div dir=\"%s\">\n" +
                    "<head>\n" +
                    "<title>%s</title>\n" +
                    "<meta http-equiv=\"Content-Type\" content=\"text/html; charset=utf-8\" />" +
                    "<link href=\"" + PAGE_TEMPLATE_ABOUT_CSS + "\" rel=\"stylesheet\" type=\"text/css\">\n" +
                    "</head>\n" +
                    "<body class=\"incognito-body\">\n" +
                    "  <img class=\"incognito-body-image\" src=\"ephy-resource:///com/oculusdesktop/web/page-icons/private-mode.svg\">\n" +
                    "  <br/>\n" +
                    "  <h1>%s</h1>\n" +
                    "  <p>%s</p>\n" +
                    "  <p><strong>%s</strong> %s</p>\n" +
                    "</body>\n" +
                    "</div>\n" +
                    "</html>\n").printf (
            Gtk.Widget.get_default_direction () == Gtk.TextDirection.RTL ? "rtl" : "ltr",
            _("Private Browsing"),
            _("Private Browsing"),
            _("You are currently browsing incognito. Pages viewed in this mode will not show up in your browsing history and all stored information will be cleared when you close the window. Files you download will be kept."),
            _("Incognito mode hides your activity only from people using this computer."),
            _("It will not hide your activity from your employer if you are at work. Your internet service provider, your government, other governments, the websites that you visit, and advertisers on these websites may still be tracking you."));

        finish_request (request, data);

        return true;
    }

    public void handle_request (WebKit.URISchemeRequest request) {
        unowned string? path = request.get_path ();
        bool handled = false;

        if (path == "memory")
            handled = handle_memory (request);
        else if (path == "applications")
            handled = handle_applications (request);
        else if (path == "newtab")
            handled = handle_newtab (request);
        else if (path == "overview")
            handled = handle_html_overview (request);
        else if (path == "incognito")
            handled = handle_incognito (request);
        else if (path == null || path == "" || path == "web")
            handled = handle_about (request);

        if (!handled)
            finish_request (request, "<html></html>");
    }
}

}
