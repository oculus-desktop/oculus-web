/*
 *  Copyright (c) 2013 Giovanni Campagna <scampa.giovanni@gmail.com>
 *
 *  This file is part of Epiphany. GPL-3.0-or-later.
 */

namespace Ephy {
    /* GNOME Shell's search provider interface (version 2). */
    [DBus (name = "org.gnome.Shell.SearchProvider2")]
    public class ShellSearchProvider2 : GLib.Object {
        private unowned SearchProvider app;

        internal ShellSearchProvider2 (SearchProvider app) {
            this.app = app;
        }

        /* Called when the user first begins a search. */
        public async void get_initial_result_set (string[] terms, out string[] results)
                                                  throws GLib.DBusError, GLib.IOError {
            unowned SearchProvider app = this.app;

            app.hold ();
            app.cancellable.reset ();
            results = {};

            try {
                results = yield app.gather_results (terms);
            } finally {
                app.release ();
            }
        }

        /* Called for a search which refines the previous one. */
        public async void get_subsearch_result_set (string[] previous_results, string[] terms, out string[] results)
                                                    throws GLib.DBusError, GLib.IOError {
            unowned SearchProvider app = this.app;

            app.hold ();
            app.cancellable.reset ();
            results = {};

            try {
                if (terms.length == 1 && Ephy.embed_utils_address_is_valid (terms[0])) {
                    string[] load = { "special:load:" + terms[0] };
                    results = load;
                } else {
                    results = yield app.gather_results (terms);
                }
            } finally {
                app.release ();
            }
        }

        /* The data used to display each result. */
        public void get_result_metas (string[] identifiers, [DBus (signature = "aa{sv}")] out GLib.Variant metas)
                                      throws GLib.DBusError, GLib.IOError {
            app.hold ();
            app.cancellable.cancel ();

            var builder = new GLib.VariantBuilder (new GLib.VariantType ("aa{sv}"));

            foreach (unowned string result in identifiers) {
                string id, name, gicon;

                if (result.has_prefix ("special:search:")) {
                    id = "special:search";
                    name = _("Search the web for “%s”").printf (result.substring ("special:search:".length));
                    gicon = Config.APPLICATION_ID;
                } else if (result.has_prefix ("special:load:")) {
                    id = "special:load";
                    name = _("Load “%s”").printf (result.substring ("special:load:".length));
                    gicon = Config.APPLICATION_ID;
                } else {
                    unowned Ephy.Suggestion? suggestion = app.model.get_suggestion_with_uri (result);
                    if (suggestion == null)
                        continue;

                    id = Ephy.uri_decode (suggestion.get_uri ());
                    name = suggestion.unescaped_title;
                    gicon = "text-html";
                }

                builder.open (new GLib.VariantType ("a{sv}"));
                builder.add ("{sv}", "id", new GLib.Variant.string (id));
                builder.add ("{sv}", "name", new GLib.Variant.string (name));
                builder.add ("{sv}", "gicon", new GLib.Variant.string (gicon));
                builder.close ();
            }

            metas = builder.end ();

            app.release ();
        }

        /* The user chose a result. */
        public void activate_result (string identifier, string[] terms, uint timestamp)
                                     throws GLib.DBusError, GLib.IOError {
            app.hold ();
            app.cancellable.cancel ();

            if (identifier == "special:search")
                launch_search_for (terms, timestamp);
            else if (identifier == "special:load")
                launch_uri (terms[0], timestamp);
            else
                launch_uri (identifier, timestamp);

            app.release ();
        }

        /* Launch a full search in the application. */
        public void launch_search (string[] terms, uint timestamp) throws GLib.DBusError, GLib.IOError {
            app.hold ();
            app.cancellable.cancel ();

            launch_search_for (terms, timestamp);

            app.release ();
        }

        private static void launch_uri (string uri, uint timestamp) {
            /* TODO: Handle the timestamp */
            string quoted_uri = GLib.Shell.quote (uri);

            try {
                GLib.Process.spawn_command_line_async ("oculus-web -- " + quoted_uri);
            } catch (GLib.SpawnError error) {
                C.warning ("Failed to open link %s: %s", quoted_uri, error.message);
            }
        }

        private static void launch_search_for (string[] terms, uint timestamp) {
            launch_uri (Ephy.embed_utils_autosearch_address (string.joinv (" ", terms)), timestamp);
        }
    }

    public sealed class SearchProvider : Ephy.EmbedShell {
        private const uint INACTIVITY_TIMEOUT = 60 * 1000; /* One minute, in milliseconds */

        private uint registration_id;
        private Ephy.BookmarksManager? bookmarks_manager;
        internal Ephy.SuggestionModel? model;
        internal GLib.Cancellable? cancellable;

        public SearchProvider () {
            GLib.Object (application_id: Config.APPLICATION_ID + ".SearchProvider",
                         mode: Ephy.EmbedShellMode.SEARCH_PROVIDER);
        }

        public override void constructed () {
            base.constructed ();

            flags = GLib.ApplicationFlags.IS_SERVICE;

            bookmarks_manager = new Ephy.BookmarksManager ();
            model = new Ephy.SuggestionModel (get_global_history_service (), bookmarks_manager);

            cancellable = new GLib.Cancellable ();

            set_inactivity_timeout (INACTIVITY_TIMEOUT);
        }

        public override void dispose () {
            cancellable = null;
            model = null;
            bookmarks_manager = null;

            base.dispose ();
        }

        /* The URIs matching @terms, followed by the "search the web" result. */
        internal async string[] gather_results (string[] terms) throws GLib.IOError {
            string search_string = string.joinv (" ", terms);
            GLib.Cancellable query_cancellable = cancellable;
            string[] results = {};

            try {
                GLib.AsyncResult? query_result = null;
                model.query_async (search_string, false, false, query_cancellable, (object, result) => {
                    query_result = result;
                    gather_results.callback ();
                });
                yield;
                model.query_finish (query_result);

                uint n_items = model.get_n_items ();
                for (uint i = 0; i < n_items; i++) {
                    var suggestion = (Ephy.Suggestion) model.get_item (i);
                    results += suggestion.get_uri ();
                }
            } catch (GLib.Error error) {
                C.warning ("Failed to query suggestion model: %s", error.message);
            }

            /* A search overtaken by another request fails instead of answering. */
            if (query_cancellable.is_cancelled ())
                throw new GLib.IOError.CANCELLED ("Operation was cancelled");

            results += "special:search:" + search_string;
            return results;
        }

        public override bool dbus_register (GLib.DBusConnection connection, string object_path) throws GLib.Error {
            if (!base.dbus_register (connection, object_path))
                return false;

            registration_id = connection.register_object (object_path, new ShellSearchProvider2 (this));

            return true;
        }

        public override void dbus_unregister (GLib.DBusConnection connection, string object_path) {
            if (registration_id != 0) {
                connection.unregister_object (registration_id);
                registration_id = 0;
            }

            base.dbus_unregister (connection, object_path);
        }
    }
}
