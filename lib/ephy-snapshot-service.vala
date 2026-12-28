/*
 *  Copyright © 2012 Igalia S.L.
 *
 *  This file is part of Epiphany. GPL-3.0-or-later.
 */

/* The async code keeps the C version's explicit GTask: a reference is taken for every signal handler or idle
 * that the task is handed to, and dropped there once the task has returned. */

namespace Ephy {
    public errordomain SnapshotServiceError {
        NOT_FOUND,
        WEB_VIEW,
        INVALID
    }

    private enum SnapshotFreshness {
        STALE,
        FRESH
    }

    private class SnapshotPathCachedData {
        public string path;
        public SnapshotFreshness freshness;
    }

    private class SnapshotAsyncData : GLib.Object {
        public SnapshotService service;
        public Gdk.Pixbuf? snapshot;
        public unowned WebKit.WebView? web_view;  /* a weak pointer */
        public string url;

        public SnapshotAsyncData (SnapshotService service, Gdk.Pixbuf? snapshot, WebKit.WebView? web_view, string url) {
            this.service = service;
            this.snapshot = snapshot;
            this.web_view = web_view;
            this.url = url;

            if (web_view != null)
                web_view.add_weak_pointer ((void**) (&this.web_view));
        }

        ~SnapshotAsyncData () {
            if (web_view != null)
                web_view.remove_weak_pointer ((void**) (&this.web_view));
        }

        public SnapshotAsyncData copy () {
            return new SnapshotAsyncData (service, snapshot, web_view, url);
        }

        /* The task takes its own reference */
        public void attach (GLib.Task task) {
            ref ();
            task.set_task_data (this, (GLib.DestroyNotify) unref);
        }
    }

    public sealed class SnapshotService : GLib.Object {
        private static SnapshotService? default_service = null;

        private GLib.HashTable<string, SnapshotPathCachedData> cache;

        construct {
            cache = new GLib.HashTable<string, SnapshotPathCachedData> (str_hash, str_equal);
        }

        public static unowned SnapshotService get_default () {
            if (default_service == null)
                default_service = (SnapshotService) GLib.Object.new (typeof (SnapshotService));

            return default_service;
        }

        private static string thumbnail_directory () {
            return GLib.Path.build_filename (cache_dir (), "thumbnails");
        }

        private static string thumbnail_path (string uri) {
            string file = GLib.Checksum.compute_for_string (GLib.ChecksumType.MD5, uri) + ".jpg";
            return GLib.Path.build_filename (thumbnail_directory (), file);
        }

        private static bool save_thumbnail (Gdk.Pixbuf? pixbuf, string uri) {
            if (pixbuf == null)
                return false;

            string path = thumbnail_path (uri);
            string dirname = GLib.Path.get_dirname (path);

            if (GLib.DirUtils.create_with_parents (dirname, 0700) != 0)
                return false;

            string tmp_path = path + ".XXXXXX";
            int tmp_fd = GLib.FileUtils.mkstemp (tmp_path);
            bool ret = false;

            if (tmp_fd != -1) {
                GLib.FileUtils.close (tmp_fd);

                try {
                    ret = pixbuf.save (tmp_path, "jpeg");
                } catch (GLib.Error e) {
                    C.warning ("Failed to create thumbnail %s: %s", tmp_path, e.message);
                }

                if (ret) {
                    GLib.FileUtils.chmod (tmp_path, 0600);
                    GLib.FileUtils.rename (tmp_path, path);
                }
            }

            GLib.FileUtils.unlink (tmp_path);
            return ret;
        }

        private static Gdk.Pixbuf? prepare_snapshot (Gdk.Texture texture) {
            int orig_width = texture.get_width ();
            int orig_height = texture.get_height ();

            if (orig_width == 0 || orig_height == 0)
                return null;

            var snapshot = texture_to_pixbuf (texture, false);
            Gdk.Pixbuf scaled;

            if (orig_width < Defines.EPHY_THUMBNAIL_WIDTH || orig_height < Defines.EPHY_THUMBNAIL_HEIGHT) {
                scaled = snapshot.scale_simple (Defines.EPHY_THUMBNAIL_WIDTH, Defines.EPHY_THUMBNAIL_HEIGHT,
                                                Gdk.InterpType.TILES);
            } else {
                float width_ratio = (float) Defines.EPHY_THUMBNAIL_WIDTH / (float) orig_width;
                float new_height = orig_height * width_ratio;

                scaled = snapshot.scale_simple (Defines.EPHY_THUMBNAIL_WIDTH, (int) new_height, Gdk.InterpType.BILINEAR);

                /* Crop image in case it exceeds our thumbnail height limit */
                if (new_height > Defines.EPHY_THUMBNAIL_HEIGHT) {
                    scaled = new Gdk.Pixbuf.subpixbuf (scaled, 0, 0, Defines.EPHY_THUMBNAIL_WIDTH,
                                                       Defines.EPHY_THUMBNAIL_HEIGHT);
                }
            }

            return scaled;
        }

        private void cache_snapshot_data_in_idle (string url, string path, SnapshotFreshness freshness) {
            unowned GLib.HashTable<string, SnapshotPathCachedData> table = cache;
            GLib.HashTable<string, SnapshotPathCachedData> cache_ref = table;
            string key = url;
            var data = new SnapshotPathCachedData ();
            data.path = path;
            data.freshness = freshness;

            GLib.Idle.add (() => {
                cache_ref.insert (key, data);
                return GLib.Source.REMOVE;
            });
        }

        private static void save_snapshot_thread (GLib.Task task, GLib.Object source_object, void* task_data,
                                                  GLib.Cancellable? cancellable) {
            unowned SnapshotAsyncData data = (SnapshotAsyncData) task_data;
            unowned SnapshotService service = (SnapshotService) source_object;

            save_thumbnail (data.snapshot, data.url);
            string path = thumbnail_path (data.url);
            service.cache_snapshot_data_in_idle (data.url, path, SnapshotFreshness.FRESH);

            C.task_return_string (task, (owned) path);
        }

        private void save_snapshot (Gdk.Texture texture, GLib.Task task) {
            unowned SnapshotAsyncData data = (SnapshotAsyncData) task.get_task_data ();

            data.snapshot = prepare_snapshot (texture);
            if (data.snapshot == null) {
                task.return_new_error (GLib.Quark.from_string ("ephy-snapshot-service-error-quark"),
                                       SnapshotServiceError.WEB_VIEW,
                                       "WebView returned invalid snapshot for \"%s\"", data.url);
                return;
            }

            /* The address the snapshot was asked for: the page may have changed its own since */
            unowned string url = data.url;
            var save_task = C.task_new (this, task.get_cancellable (), (source, result) => {
                string? path = null;
                try {
                    path = C.task_propagate_string ((GLib.Task) result);
                } catch (GLib.Error e) {
                }
                C.task_return_string (task, (owned) path);
            });
            save_task.set_priority (GLib.Priority.LOW);
            new SnapshotAsyncData (this, data.snapshot, null, url).attach (save_task);
            save_task.run_in_thread (save_snapshot_thread);
        }

        private static void retrieve_snapshot_from_web_view (GLib.Task task) {
            unowned SnapshotAsyncData data = (SnapshotAsyncData) task.get_task_data ();
            if (data.web_view == null) {
                return_web_view_destroyed (task);
                return;
            }

            data.web_view.get_snapshot.begin (WebKit.SnapshotRegion.FULL_DOCUMENT,
                                              WebKit.SnapshotOptions.NONE,
                                              task.get_cancellable (),
                                              (source, result) => {
                Gdk.Texture texture;
                try {
                    texture = ((WebKit.WebView) source).get_snapshot.end (result);
                } catch (GLib.Error e) {
                    task.return_error ((owned) e);
                    return;
                }

                unowned SnapshotService service = (SnapshotService) task.get_unowned_source_object ();
                service.save_snapshot (texture, task);
            });
        }

        private static void return_web_view_destroyed (GLib.Task task) {
            task.return_new_error (GLib.Quark.from_string ("ephy-snapshot-service-error-quark"),
                                   SnapshotServiceError.WEB_VIEW,
                                   "%s", "Error getting snapshot, web view was destroyed");
        }

        private static void webview_destroyed_cb (WebKit.WebView web_view, GLib.Task task) {
            return_web_view_destroyed (task);
            task.unref ();
        }

        private static void webview_load_changed_cb (WebKit.WebView web_view, WebKit.LoadEvent load_event,
                                                     GLib.Task task) {
            if (load_event != WebKit.LoadEvent.FINISHED)
                return;

            /* Load finished doesn't ensure that we actually have visible content yet,
             * so hold a bit before retrieving the snapshot. */
            GLib.Task pending = task;
            GLib.Idle.add (() => {
                retrieve_snapshot_from_web_view (pending);
                return GLib.Source.REMOVE;
            });

            /* Some pages might end up causing this condition to happen twice, so remove
             * the handler in order to avoid calling the above idle function twice. */
            GLib.SignalHandler.disconnect_by_func (web_view, (void*) webview_load_changed_cb, task);
            GLib.SignalHandler.disconnect_by_func (web_view, (void*) webview_destroyed_cb, task);
            task.unref ();
        }

        private static bool webview_load_failed_cb (WebKit.WebView web_view, WebKit.LoadEvent load_event,
                                                    string failing_uri, GLib.Error error, GLib.Task task) {
            GLib.SignalHandler.disconnect_by_func (web_view, (void*) webview_load_changed_cb, task);
            GLib.SignalHandler.disconnect_by_func (web_view, (void*) webview_load_failed_cb, task);
            GLib.SignalHandler.disconnect_by_func (web_view, (void*) webview_destroyed_cb, task);
            task.return_new_error (GLib.Quark.from_string ("ephy-snapshot-service-error-quark"),
                                   SnapshotServiceError.WEB_VIEW,
                                   "Error getting snapshot, web view failed to load: %s",
                                   error.message);
            task.unref ();

            return true;
        }

        private static void take_from_webview (GLib.Task task) {
            unowned SnapshotAsyncData data = (SnapshotAsyncData) task.get_task_data ();
            if (data.web_view == null) {
                return_web_view_destroyed (task);
                return;
            }

            if (data.web_view.get_estimated_load_progress () == 1.0) {
                retrieve_snapshot_from_web_view (task);
            } else {
                /* Held until one of the handlers returns the task */
                task.ref ();
                C.signal_connect_object (data.web_view, "destroy", (GLib.Callback) webview_destroyed_cb, task, 0);
                C.signal_connect_object (data.web_view, "load-changed", (GLib.Callback) webview_load_changed_cb, task, 0);
                C.signal_connect_object (data.web_view, "load-failed", (GLib.Callback) webview_load_failed_cb, task, 0);
            }
        }

        public unowned string? lookup_cached_snapshot_path (string url) {
            unowned SnapshotPathCachedData? data = cache.lookup (url);

            return data == null ? null : data.path;
        }

        private SnapshotFreshness lookup_snapshot_freshness (string url) {
            unowned SnapshotPathCachedData? data = cache.lookup (url);

            return data == null ? SnapshotFreshness.STALE : data.freshness;
        }

        private static void get_snapshot_path_for_url_thread (GLib.Task task, GLib.Object source_object,
                                                              void* task_data, GLib.Cancellable? cancellable) {
            unowned SnapshotAsyncData data = (SnapshotAsyncData) task_data;
            unowned SnapshotService service = (SnapshotService) source_object;
            string path = thumbnail_path (data.url);

            try {
                new Gdk.Pixbuf.from_file (path);
            } catch (GLib.Error e) {
                task.return_new_error (GLib.Quark.from_string ("ephy-snapshot-service-error-quark"),
                                       SnapshotServiceError.NOT_FOUND,
                                       "Snapshot for url \"%s\" not found in disk cache: %s",
                                       data.url, e.message);
                return;
            }

            service.cache_snapshot_data_in_idle (data.url, path, SnapshotFreshness.STALE);

            C.task_return_string (task, (owned) path);
        }

        public void get_snapshot_path_for_url_async (string url, GLib.Cancellable? cancellable,
                                                     [CCode (scope = "async")] owned GLib.AsyncReadyCallback? callback) {
            var task = C.task_new (this, cancellable, (owned) callback);

            unowned string? path = lookup_cached_snapshot_path (url);
            if (path != null) {
                C.task_return_string (task, path);
                return;
            }

            task.set_priority (GLib.Priority.LOW);
            new SnapshotAsyncData (this, null, null, url).attach (task);
            task.run_in_thread (get_snapshot_path_for_url_thread);
        }

        private void take_fresh_snapshot_in_background_if_stale (SnapshotAsyncData data) {
            /* We schedule a new snapshot now, which will complete eventually. It won't be
             * used now. This is just to ensure we get a newer snapshot in the future. */
            if (lookup_snapshot_freshness (data.url) == SnapshotFreshness.STALE) {
                var task = C.task_new (this, null, null);
                data.attach (task);
                take_from_webview (task);
            }
        }

        public string? get_snapshot_path_for_url_finish (GLib.AsyncResult result) throws GLib.Error {
            assert (GLib.Task.is_valid (result, this));

            return C.task_propagate_string ((GLib.Task) result);
        }

        /* @any_web_view is a WebKitWebView: no WebKit type may show in lib/'s header, which the web process extension
         * includes */
        public void get_snapshot_path_async (Gtk.Widget any_web_view, GLib.Cancellable? cancellable,
                                             [CCode (scope = "async")] owned GLib.AsyncReadyCallback? callback) {
            unowned WebKit.WebView web_view = (WebKit.WebView) any_web_view;
            assert (web_view.get_uri () != null);

            get_snapshot_path_for_page_async (any_web_view, web_view.get_uri (), cancellable, (owned) callback);
        }

        /* As get_snapshot_path_async(), keeping the snapshot under @uri: a web application may change the address
         * shown right after loading (mail.google.com adds "#inbox"), and history knows the page by the loaded one.
         * Finished with get_snapshot_path_finish(). */
        public void get_snapshot_path_for_page_async (Gtk.Widget any_web_view, string uri, GLib.Cancellable? cancellable,
                                                      [CCode (scope = "async")] owned GLib.AsyncReadyCallback? callback) {
            unowned WebKit.WebView web_view = (WebKit.WebView) any_web_view;
            var task = C.task_new (this, cancellable, (owned) callback);

            unowned string? path = lookup_cached_snapshot_path (uri);

            if (path != null) {
                take_fresh_snapshot_in_background_if_stale (new SnapshotAsyncData (this, null, web_view, uri));
                C.task_return_string (task, path);
            } else {
                new SnapshotAsyncData (this, null, web_view, uri).attach (task);
                get_snapshot_path_for_url_async (uri, cancellable, (source, result) => {
                    unowned SnapshotService service = (SnapshotService) source;
                    unowned SnapshotAsyncData data = (SnapshotAsyncData) task.get_task_data ();

                    string? found = null;
                    try {
                        found = service.get_snapshot_path_for_url_finish (result);
                    } catch (GLib.Error e) {
                    }

                    if (found != null) {
                        service.take_fresh_snapshot_in_background_if_stale (data.copy ());
                        C.task_return_string (task, (owned) found);
                    } else {
                        take_from_webview (task);
                    }
                });
            }
        }

        public string? get_snapshot_path_finish (GLib.AsyncResult result) throws GLib.Error {
            assert (GLib.Task.is_valid (result, this));

            return C.task_propagate_string ((GLib.Task) result);
        }

        public void delete_snapshot_for_url (string url) {
            SnapshotService self_ref = this;
            get_snapshot_path_for_url_async (url, null, (source, result) => {
                try {
                    string? path = self_ref.get_snapshot_path_for_url_finish (result);
                    if (path != null)
                        GLib.FileUtils.unlink (path);
                } catch (GLib.Error e) {
                }
            });
        }

        public void delete_all_snapshots () {
            try {
                file_delete_dir_recursively (thumbnail_directory ());
            } catch (GLib.Error e) {
                C.warning ("Failed to delete thumbnail directory: %s", e.message);
            }
        }
    }
}
