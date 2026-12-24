/* -*- Mode: Vala; indent-tabs-mode: nil; tab-width: 4 -*- */
/*
 *  Copyright © 2011 Igalia S.L.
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

// The fields and their order are the C structs that embed/, src/ and tests/ read. The classes' own free functions
// are called *_destroy so that ephy_history_*_free below can keep accepting NULL.
namespace Ephy {
    [CCode (cprefix = "EPHY_PAGE_VISIT_")]
    public enum HistoryPageVisitType {
        NONE = 0,
        LINK,
        TYPED,
        // We jump to 8 to avoid changing the visits table format.
        BOOKMARK = 8,
        HOMEPAGE
    }

    [CCode (cname = "EphyHistoryURLProperty", cprefix = "EPHY_HISTORY_URL_", lower_case_csuffix = "history_url_property")]
    public enum HistoryURLProperty {
        TITLE
    }

    [CCode (cprefix = "EPHY_HISTORY_SORT_")]
    public enum HistorySortType {
        NONE = 0,
        MOST_RECENTLY_VISITED,
        LEAST_RECENTLY_VISITED,
        MOST_VISITED,
        LEAST_VISITED,
        TITLE_ASCENDING,
        TITLE_DESCENDING,
        URL_ASCENDING,
        URL_DESCENDING
    }

    [Compact]
    [CCode (free_function = "ephy_history_host_destroy")]
    public class HistoryHost {
        public int id;
        public string? url;
        public string? title;
        public int visit_count;
        public double zoom_level;

        public HistoryHost (string? url, string? title, int visit_count, double zoom_level) {
            this.id = -1;
            this.url = url;
            this.title = title;
            this.visit_count = visit_count;
            this.zoom_level = zoom_level;
        }
    }

    [Compact]
    [CCode (cname = "EphyHistoryURL", free_function = "ephy_history_url_destroy")]
    public class HistoryURL {
        public int id;
        public string? url;
        public string? title;
        public string? sync_id;
        public int visit_count;
        public int typed_count;
        public int64 last_visit_time; // Microseconds
        public bool hidden;
        public bool pinned;
        public HistoryHost? host;
        public bool notify_visit;
        public bool notify_delete;

        public HistoryURL (string? url, string? title, int visit_count, int typed_count, int64 last_visit_time) {
            this.id = -1;
            this.url = url;
            this.title = title;
            this.visit_count = visit_count;
            this.typed_count = typed_count;
            this.last_visit_time = last_visit_time;
            this.notify_visit = true;
            this.notify_delete = true;
        }
    }

    [Compact]
    [CCode (free_function = "ephy_history_page_visit_destroy")]
    public class HistoryPageVisit {
        public HistoryURL? url;
        public int id;
        public int64 visit_time; // Microseconds
        public HistoryPageVisitType visit_type;

        public HistoryPageVisit (string? url, int64 visit_time, HistoryPageVisitType visit_type) {
            this.id = -1;
            this.url = new HistoryURL (url, url, 0, 0, 0);
            this.visit_time = visit_time;
            this.visit_type = visit_type;
        }

        public HistoryPageVisit.with_url (owned HistoryURL? url, int64 visit_time, HistoryPageVisitType visit_type) {
            this.id = -1;
            this.url = (owned) url;
            this.visit_time = visit_time;
            this.visit_type = visit_type;
        }
    }

    [Compact]
    [CCode (free_function = "ephy_history_query_destroy")]
    public class HistoryQuery {
        public int64 from; // Microseconds
        public int64 to;   // Microseconds
        public uint limit;
        public GLib.List<string> substring_list;
        public bool ignore_hidden;
        public bool ignore_local;
        public int host;
        public HistorySortType sort_type;

        public HistoryQuery () {
        }
    }

    public void history_page_visit_free (owned HistoryPageVisit? visit) {
    }

    public void history_host_free (owned HistoryHost? host) {
    }

    public void history_url_free (owned HistoryURL? url) {
    }

    public void history_query_free (owned HistoryQuery? query) {
    }

    public HistoryPageVisit history_page_visit_copy (HistoryPageVisit visit) {
        var copy = new HistoryPageVisit.with_url (history_url_copy (visit.url), visit.visit_time, visit.visit_type);
        copy.id = visit.id;
        return copy;
    }

    public GLib.List<HistoryPageVisit> history_page_visit_list_copy (GLib.List<HistoryPageVisit>? original) {
        var copy = new GLib.List<HistoryPageVisit> ();
        for (unowned GLib.List<HistoryPageVisit>? l = original; l != null; l = l.next)
            copy.prepend (history_page_visit_copy (l.data));
        copy.reverse ();
        return copy;
    }

    public void history_page_visit_list_free (owned GLib.List<HistoryPageVisit>? list) {
    }

    public HistoryHost? history_host_copy (HistoryHost? original) {
        if (original == null)
            return null;

        var host = new HistoryHost (original.url, original.title, original.visit_count, original.zoom_level);
        host.id = original.id;
        return host;
    }

    public void history_host_list_free (owned GLib.List<HistoryHost>? list) {
    }

    public HistoryURL? history_url_copy (HistoryURL? url) {
        if (url == null)
            return null;

        var copy = new HistoryURL (url.url, url.title, url.visit_count, url.typed_count, url.last_visit_time);
        copy.id = url.id;
        copy.sync_id = url.sync_id;
        copy.hidden = url.hidden;
        copy.pinned = url.pinned;
        copy.host = history_host_copy (url.host);
        copy.notify_visit = url.notify_visit;
        copy.notify_delete = url.notify_delete;
        return copy;
    }

    public GLib.List<HistoryURL> history_url_list_copy (GLib.List<HistoryURL>? original) {
        var copy = new GLib.List<HistoryURL> ();
        for (unowned GLib.List<HistoryURL>? l = original; l != null; l = l.next)
            copy.prepend (history_url_copy (l.data));
        copy.reverse ();
        return copy;
    }

    public void history_url_list_free (owned GLib.List<HistoryURL>? list) {
    }

    public HistoryQuery history_query_copy (HistoryQuery query) {
        var copy = new HistoryQuery ();
        copy.from = query.from;
        copy.to = query.to;
        copy.limit = query.limit;
        copy.sort_type = query.sort_type;
        copy.ignore_hidden = query.ignore_hidden;
        copy.ignore_local = query.ignore_local;
        copy.host = query.host;

        for (unowned GLib.List<string>? l = query.substring_list; l != null; l = l.next)
            copy.substring_list.prepend (l.data);
        copy.substring_list.reverse ();

        return copy;
    }
}
