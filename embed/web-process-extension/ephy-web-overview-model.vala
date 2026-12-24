/*
 *  Copyright © 2014 Igalia S.L.
 *
 *  This file is part of Epiphany. GPL-3.0-or-later.
 */

/* The model behind the overview page (ephy-about:overview), as resources/js/overview.js sees it. */

namespace Ephy {
    [Compact]
    private class WebOverviewModelItem {
        public string url;
        public string title;
        public bool pinned;

        public WebOverviewModelItem (string url, string title, bool pinned) {
            this.url = url;
            this.title = title;
            this.pinned = pinned;
        }
    }

    private sealed class WebOverviewModel : GLib.Object {
        private GLib.List<WebOverviewModelItem> items;
        private GLib.HashTable<string, string?> thumbnails =
            new GLib.HashTable<string, string?> (str_hash, str_equal);

        /* Weak references to the page's listener functions, dropped when they are collected */
        private GLib.GenericSet<JSC.WeakValue> urls_listeners =
            new GLib.GenericSet<JSC.WeakValue> (direct_hash, direct_equal);
        private GLib.GenericSet<JSC.WeakValue> thumbnail_listeners =
            new GLib.GenericSet<JSC.WeakValue> (direct_hash, direct_equal);
        private GLib.GenericSet<JSC.WeakValue> title_listeners =
            new GLib.GenericSet<JSC.WeakValue> (direct_hash, direct_equal);

        private GLib.GenericArray<JSC.Value> urls_to_js_value (JSC.Context js_context) {
            var urls = new GLib.GenericArray<JSC.Value> ();
            foreach (unowned WebOverviewModelItem item in items) {
                var js_item = EphyJsc.new_object (js_context, null, null);
                js_item.object_set_property ("url", new JSC.Value.string (js_context, item.url));
                js_item.object_set_property ("title", new JSC.Value.string (js_context, item.title));
                js_item.object_set_property ("pinned", new JSC.Value.boolean (js_context, item.pinned));
                urls.add ((owned) js_item);
            }
            return urls;
        }

        private void notify_urls_changed () {
            GLib.GenericArray<JSC.Value>? urls = null;
            var iter = urls_listeners.iterator ();
            unowned JSC.WeakValue? weak_value;

            while ((weak_value = iter.next_value ()) != null) {
                JSC.Value? value = weak_value.get_value ();
                if (value != null && value.is_function ()) {
                    if (urls == null)
                        urls = urls_to_js_value (value.get_context ());
                    EphyJsc.function_call (value, typeof (GLib.GenericArray), urls);
                }
            }
        }

        private static void notify_string_listeners (GLib.GenericSet<JSC.WeakValue> listeners,
                                                     string url, string argument) {
            var iter = listeners.iterator ();
            unowned JSC.WeakValue? weak_value;

            while ((weak_value = iter.next_value ()) != null) {
                JSC.Value? value = weak_value.get_value ();
                if (value != null && value.is_function ())
                    EphyJsc.function_call (value, typeof (string), url, typeof (string), argument);
            }
        }

        public void set_urls (owned GLib.List<WebOverviewModelItem> urls) {
            items = (owned) urls;
            notify_urls_changed ();
        }

        public void set_url_thumbnail (string url, string path, bool notify) {
            if (thumbnails.lookup (url) == path)
                return;

            thumbnails.insert (url, path);
            if (notify)
                notify_string_listeners (thumbnail_listeners, url, path);
        }

        public void set_url_title (string url, string title) {
            bool changed = false;

            foreach (unowned WebOverviewModelItem item in items) {
                if (item.url != url)
                    continue;

                if (item.title != title) {
                    changed = true;
                    item.title = title;
                }
            }

            if (changed)
                notify_string_listeners (title_listeners, url, title);
        }

        public void delete_url (string url) {
            bool changed = false;

            unowned GLib.List<WebOverviewModelItem> l = items;
            while (l != null) {
                unowned GLib.List<WebOverviewModelItem> next = l.next;

                if (l.data.url == url) {
                    changed = true;
                    /* delete_link() does not free the data */
                    WebOverviewModelItem item = (owned) l.data;
                    items.delete_link (l);
                    assert (item != null);
                }

                l = next;
            }

            if (changed)
                notify_urls_changed ();
        }

        public void delete_host (string host) {
            bool changed = false;

            unowned GLib.List<WebOverviewModelItem> l = items;
            while (l != null) {
                unowned GLib.List<WebOverviewModelItem> next = l.next;
                string? item_host = null;

                try {
                    item_host = GLib.Uri.parse (l.data.url, GLib.UriFlags.PARSE_RELAXED).get_host ();
                } catch (GLib.UriError e) {
                    /* Matches no host */
                }

                if (item_host == host) {
                    changed = true;
                    /* delete_link() does not free the data */
                    WebOverviewModelItem item = (owned) l.data;
                    items.delete_link (l);
                    assert (item != null);
                }

                l = next;
            }

            if (changed)
                notify_urls_changed ();
        }

        public void clear () {
            if (items == null)
                return;

            items = null;
            notify_urls_changed ();
        }

        private static void js_set_thumbnail (WebOverviewModel model, string? url, string? path) {
            if (url == null)
                return;

            model.set_url_thumbnail (url, path, false);
        }

        private static string? js_get_thumbnail (WebOverviewModel model, string? url) {
            return url != null ? model.thumbnails.lookup (url) : null;
        }

        private static GLib.GenericArray<JSC.Value> js_get_urls (WebOverviewModel model) {
            return model.urls_to_js_value (JSC.Context.get_current ());
        }

        private void urls_listener_cleared (JSC.WeakValue weak_value) {
            urls_listeners.remove (weak_value);
        }

        private void thumbnail_listener_cleared (JSC.WeakValue weak_value) {
            thumbnail_listeners.remove (weak_value);
        }

        private void title_listener_cleared (JSC.WeakValue weak_value) {
            title_listeners.remove (weak_value);
        }

        private static void js_add_urls_changed_event_listener (WebOverviewModel model, JSC.Value js_function) {
            if (!js_function.is_function ()) {
                JSC.Context.get_current ().throw ("Invalid type passed to onurlschanged");
                return;
            }

            var weak_value = new JSC.WeakValue (js_function);
            weak_value.cleared.connect (model.urls_listener_cleared);
            model.urls_listeners.add ((owned) weak_value);
        }

        private static void js_add_thumbnail_changed_event_listener (WebOverviewModel model, JSC.Value js_function) {
            if (!js_function.is_function ()) {
                JSC.Context.get_current ().throw ("Invalid type passed to onthumbnailchanged");
                return;
            }

            var weak_value = new JSC.WeakValue (js_function);
            weak_value.cleared.connect (model.thumbnail_listener_cleared);
            model.thumbnail_listeners.add ((owned) weak_value);
        }

        private static void js_add_title_changed_event_listener (WebOverviewModel model, JSC.Value js_function) {
            if (!js_function.is_function ()) {
                JSC.Context.get_current ().throw ("Invalid type passed to ontitlechanged");
                return;
            }

            var weak_value = new JSC.WeakValue (js_function);
            weak_value.cleared.connect (model.title_listener_cleared);
            model.title_listeners.add ((owned) weak_value);
        }

        /* The returned object does not keep the model alive */
        public JSC.Value export_to_js_context (JSC.Context js_context) {
            unowned JSC.Class js_class = js_context.register_class ("OverviewModel", null, null, null);
            EphyJsc.add_method (js_class, "setThumbnail", (GLib.Callback) js_set_thumbnail, null, null,
                                typeof (void), 2, typeof (string), typeof (string));
            EphyJsc.add_method (js_class, "getThumbnail", (GLib.Callback) js_get_thumbnail, null, null,
                                typeof (string), 1, typeof (string));
            EphyJsc.add_property (js_class, "urls", typeof (GLib.GenericArray),
                                  (GLib.Callback) js_get_urls, null, null, null);
            EphyJsc.add_property (js_class, "onurlschanged", typeof (JSC.Value),
                                  null, (GLib.Callback) js_add_urls_changed_event_listener, null, null);
            EphyJsc.add_property (js_class, "onthumbnailchanged", typeof (JSC.Value),
                                  null, (GLib.Callback) js_add_thumbnail_changed_event_listener, null, null);
            EphyJsc.add_property (js_class, "ontitlechanged", typeof (JSC.Value),
                                  null, (GLib.Callback) js_add_title_changed_event_listener, null, null);

            return EphyJsc.new_object (js_context, this, js_class);
        }
    }
}
