/*
 *  Copyright © 2015 Gustavo Noronha Silva <gns@gnome.org>
 *  Copyright © 2016-2017 Igalia S.L.
 *
 *  This file is part of Epiphany. GPL-3.0-or-later.
 */

namespace Ephy {
    [CCode (has_type_id = false, cprefix = "EPHY_PERMISSION_")]
    public enum Permission {
        UNDECIDED = -1,
        DENY = 0,
        PERMIT = 1
    }

    public enum PermissionType {
        SHOW_NOTIFICATIONS,
        SAVE_PASSWORD,
        ACCESS_LOCATION,
        ACCESS_MICROPHONE,
        ACCESS_WEBCAM,
        SHOW_ADS,
        AUTOPLAY_POLICY,
        ACCESS_WEBCAM_AND_MICROPHONE,
        WEBSITE_DATA_ACCESS,
        CLIPBOARD,
        ACCESS_DISPLAY
    }

    private const string PERMISSIONS_FILENAME = "permissions.ini";

    /* Some permissions do not get remembered by the permissions manager. Generally,
     * Epiphany prompts every time such permission is requested. But
     * ACCESS_WEBCAM_AND_MICROPHONE is special: only separate ACCESS_MICROPHONE and
     * ACCESS_WEBCAM permissions get stored.
     */
    public bool permission_is_stored_by_permissions_manager (PermissionType type) {
        switch (type) {
        case PermissionType.ACCESS_WEBCAM_AND_MICROPHONE:
        case PermissionType.WEBSITE_DATA_ACCESS:
        case PermissionType.CLIPBOARD:
            return false;
        default:
            return true;
        }
    }

    private unowned string permission_type_to_string (PermissionType type) {
        assert (permission_is_stored_by_permissions_manager (type));

        switch (type) {
        case PermissionType.SHOW_NOTIFICATIONS:
            return "notifications-permission";
        case PermissionType.SAVE_PASSWORD:
            return "save-password-permission";
        case PermissionType.ACCESS_LOCATION:
            return "geolocation-permission";
        case PermissionType.ACCESS_MICROPHONE:
            return "audio-device-permission";
        case PermissionType.ACCESS_WEBCAM:
            return "video-device-permission";
        case PermissionType.SHOW_ADS:
            return "advertisement-permission";
        case PermissionType.AUTOPLAY_POLICY:
            return "autoplay-permission";
        case PermissionType.ACCESS_DISPLAY:
            return "display-device-permission";
        default:
            assert_not_reached ();
        }
    }

    /* A cached list of origins; absent from the cache until it has something in it */
    private class OriginList {
        public GLib.List<WebKit.SecurityOrigin> origins;
    }

    public sealed class PermissionsManager : GLib.Object {
        private GLib.HashTable<string, GLib.Settings> origins_mapping;
        private GLib.HashTable<int, OriginList> permitted_origins;
        private GLib.HashTable<int, OriginList> denied_origins;
        private GLib.SettingsBackend backend;
        /* Choices which must not outlive the process, by settings path and key; null when they are saved */
        private GLib.HashTable<string, int>? session_permissions;

        construct {
            origins_mapping = new GLib.HashTable<string, GLib.Settings> (str_hash, str_equal);
            permitted_origins = new GLib.HashTable<int, OriginList> (direct_hash, direct_equal);
            denied_origins = new GLib.HashTable<int, OriginList> (direct_hash, direct_equal);

            string filename = GLib.Path.build_filename (profile_dir (), PERMISSIONS_FILENAME);
            backend = GLib.SettingsBackend.keyfile_settings_backend_new (filename, "/", null);
        }

        public PermissionsManager () {
            GLib.Object ();
        }

        /* For private browsing: the profile's choices still apply, but new ones are not written to it */
        public void keep_changes_in_memory () {
            session_permissions = new GLib.HashTable<string, int> (str_hash, str_equal);
        }

        private unowned GLib.Settings get_settings_for_origin (string origin) {
            unowned GLib.Settings? settings = origins_mapping.lookup (origin);
            if (settings != null)
                return settings;

            /* Cannot contain consecutive slashes in GSettings path... */
            var security_origin = new WebKit.SecurityOrigin.for_uri (origin);
            string trimmed_protocol = security_origin.get_protocol () ?? "";
            int pos = trimmed_protocol.index_of_char ('/');
            if (pos >= 0)
                trimmed_protocol = trimmed_protocol.substring (0, pos);

            string origin_path = "/com/oculusdesktop/web/permissions/%s/%s/%u/".printf (trimmed_protocol,
                                                                                       security_origin.get_host (),
                                                                                       security_origin.get_port ());

            var created = new GLib.Settings.with_backend_and_path ("com.oculusdesktop.web.permissions", backend, origin_path);
            settings = created;
            origins_mapping.insert (origin, created);

            return settings;
        }

        public Permission get_permission (PermissionType type, string origin) {
            assert (permission_is_stored_by_permissions_manager (type));

            unowned GLib.Settings settings = get_settings_for_origin (origin);
            unowned string key = permission_type_to_string (type);

            if (session_permissions != null) {
                string name = settings.path + key;
                if (session_permissions.contains (name))
                    return (Permission) session_permissions.lookup (name);
            }

            return (Permission) settings.get_enum (key);
        }

        /* 0 means the same origin */
        private static int origin_compare (WebKit.SecurityOrigin a, WebKit.SecurityOrigin b) {
            unowned string? protocol_a = a.get_protocol ();
            unowned string? protocol_b = b.get_protocol ();
            unowned string? host_a = a.get_host ();
            unowned string? host_b = b.get_host ();

            /* Security origins objects with NULL protocol or host do not represent the
             * same origin as others with NULL protocol or host. That is, they're not
             * equal. Therefore, they cannot be ordered, and must not be passed to this
             * compare function.
             */
            assert (protocol_a != null);
            assert (protocol_b != null);
            assert (host_a != null);
            assert (host_b != null);

            return (protocol_a != protocol_b || host_a != host_b || b.get_port () != a.get_port ()) ? 1 : 0;
        }

        private static unowned GLib.List<WebKit.SecurityOrigin>? find_origin (OriginList list, WebKit.SecurityOrigin origin) {
            for (unowned GLib.List<WebKit.SecurityOrigin> l = list.origins; l != null; l = l.next) {
                if (origin_compare (l.data, origin) == 0)
                    return l;
            }
            return null;
        }

        /* Add origin to the appropriate permissions cache if (a) the cache already
         * exists, and (b) it does not already contain origin. */
        private static void maybe_add_origin (GLib.HashTable<int, OriginList> cache, PermissionType type,
                                              WebKit.SecurityOrigin origin) {
            unowned OriginList? list = cache.lookup (type);
            if (list != null && list.origins != null && find_origin (list, origin) == null)
                list.origins.prepend (origin);
        }

        /* Remove origin from the appropriate permissions cache if (a) the cache
         * exists, and (b) it contains origin. */
        private static void maybe_remove_origin (GLib.HashTable<int, OriginList> cache, PermissionType type,
                                                 WebKit.SecurityOrigin origin) {
            unowned OriginList? list = cache.lookup (type);
            if (list == null || list.origins == null)
                return;

            unowned GLib.List<WebKit.SecurityOrigin>? link = find_origin (list, origin);
            if (link != null)
                list.origins.delete_link (link);
        }

        public void set_permission (PermissionType type, string origin, Permission permission) {
            assert (permission_is_stored_by_permissions_manager (type));

            var webkit_origin = new WebKit.SecurityOrigin.for_uri (origin);
            if (webkit_origin == null)
                return;

            unowned GLib.Settings settings = get_settings_for_origin (origin);
            unowned string key = permission_type_to_string (type);

            if (session_permissions != null)
                session_permissions.insert (settings.path + key, permission);
            else
                settings.set_enum (key, permission);

            switch (permission) {
            case Permission.UNDECIDED:
                maybe_remove_origin (permitted_origins, type, webkit_origin);
                maybe_remove_origin (denied_origins, type, webkit_origin);
                break;
            case Permission.DENY:
                maybe_remove_origin (permitted_origins, type, webkit_origin);
                maybe_add_origin (denied_origins, type, webkit_origin);
                break;
            case Permission.PERMIT:
                maybe_add_origin (permitted_origins, type, webkit_origin);
                maybe_remove_origin (denied_origins, type, webkit_origin);
                break;
            default:
                assert_not_reached ();
            }
        }

        private static WebKit.SecurityOrigin? group_name_to_security_origin (string group) {
            /* Should be of form com/oculusdesktop/web/permissions/http/example.com/0 */
            string[] tokens = group.split ("/", -1);
            if (tokens.length != 7)
                return null;

            return new WebKit.SecurityOrigin (tokens[4], tokens[5], (uint16) int.parse (tokens[6]));
        }

        private unowned GLib.List<WebKit.SecurityOrigin>? get_matching_origins (PermissionType type, bool permit) {
            unowned GLib.HashTable<int, OriginList> cache = permit ? permitted_origins : denied_origins;

            /* Return results from cache, if they exist. */
            unowned OriginList? cached = cache.lookup (type);
            if (cached != null && cached.origins != null)
                return cached.origins;

            /* Not cached. Load results from GSettings keyfile. Do it manually because the
             * GSettings API is not designed to be used for enumerating settings. */
            var file = new GLib.KeyFile ();
            string filename = GLib.Path.build_filename (profile_dir (), PERMISSIONS_FILENAME);

            try {
                file.load_from_file (filename, GLib.KeyFileFlags.NONE);
            } catch (GLib.Error e) {
                if (!(e is GLib.FileError.NOENT))
                    C.warning ("Error processing %s: %s", filename, e.message);
                return null;
            }

            var list = new OriginList ();
            foreach (unowned string group in file.get_groups ()) {
                var group_origins = new GLib.List<WebKit.SecurityOrigin> ();
                try {
                    foreach (unowned string key in file.get_keys (group)) {
                        if (permission_type_to_string (type) != key)
                            continue;

                        string value;
                        try {
                            value = file.get_string (group, key);
                        } catch (GLib.KeyFileError e) {
                            C.warning ("Error processing %s group %s key %s: %s", filename, group, key, e.message);
                            continue;
                        }

                        if ((permit && value == "'allow'") || (!permit && value == "'deny'")) {
                            var origin = group_name_to_security_origin (group);
                            if (origin != null)
                                group_origins.prepend ((owned) origin);
                        }
                    }
                } catch (GLib.KeyFileError e) {
                    C.warning ("Error processing %s group %s: %s", filename, group, e.message);
                }
                list.origins.concat ((owned) group_origins);
            }

            /* Cache the results. */
            if (list.origins == null)
                return null;

            unowned GLib.List<WebKit.SecurityOrigin> result = list.origins;
            cache.insert (type, list);
            return result;
        }

        /* GList of WebKitSecurityOrigin, owned by the cache. Untyped here: the type would pull <webkit/webkit.h>
         * into the generated header. */
        public unowned GLib.List<void*> get_permitted_origins (PermissionType type) {
            void* list = (void*) get_matching_origins (type, true);
            return (GLib.List<void*>) list;
        }

        public unowned GLib.List<void*> get_denied_origins (PermissionType type) {
            void* list = (void*) get_matching_origins (type, false);
            return (GLib.List<void*>) list;
        }

        private static int js_get_permission (PermissionsManager manager, PermissionType type, string origin) {
            return manager.get_permission (type, origin);
        }

        public void export_to_js_context (JSC.Context js_context, JSC.Value js_namespace) {
            unowned JSC.Class js_class = js_context.register_class ("PermissionsManager", null, null, null);
            EphyJsc.add_method (js_class, "permission", (GLib.Callback) js_get_permission, null, null,
                                typeof (int), 2, typeof (int), typeof (string));

            js_namespace.object_set_property ("permissionsManager", EphyJsc.new_object (js_context, this, js_class));

            var js_enum = EphyJsc.new_object (js_context, null, null);
            js_enum.object_set_property ("UNDECIDED", new JSC.Value.number (js_context, (double) Permission.UNDECIDED));
            js_enum.object_set_property ("DENY", new JSC.Value.number (js_context, (double) Permission.DENY));
            js_enum.object_set_property ("PERMIT", new JSC.Value.number (js_context, (double) Permission.PERMIT));
            js_namespace.object_set_property ("Permission", js_enum);

            js_enum = EphyJsc.new_object (js_context, null, null);
            js_enum.object_set_property ("SHOW_NOTIFICATIONS", new JSC.Value.number (js_context, (double) PermissionType.SHOW_NOTIFICATIONS));
            js_enum.object_set_property ("SAVE_PASSWORD", new JSC.Value.number (js_context, (double) PermissionType.SAVE_PASSWORD));
            js_enum.object_set_property ("ACCESS_LOCATION", new JSC.Value.number (js_context, (double) PermissionType.ACCESS_LOCATION));
            js_enum.object_set_property ("ACCESS_MICROPHONE", new JSC.Value.number (js_context, (double) PermissionType.ACCESS_MICROPHONE));
            js_enum.object_set_property ("ACCESS_WEBCAM", new JSC.Value.number (js_context, (double) PermissionType.ACCESS_WEBCAM));
            js_enum.object_set_property ("ACCESS_DISPLAY", new JSC.Value.number (js_context, (double) PermissionType.ACCESS_DISPLAY));
            js_enum.object_set_property ("SHOW_ADS", new JSC.Value.number (js_context, (double) PermissionType.SHOW_ADS));
            js_namespace.object_set_property ("PermissionType", js_enum);
        }
    }
}
