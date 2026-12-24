/*
 *  Copyright © 2017, 2019 Igalia S.L.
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

private const int ADBLOCK_FILTER_UPDATE_FREQUENCY = 24 * 60 * 60; /* In seconds */
private const int ADBLOCK_FILTER_UPDATE_FREQUENCY_METERED = 28 * 24 * 60 * 60; /* In seconds */
private const string ADBLOCK_FILTER_SIDECAR_FILE_SUFFIX = ".filterinfo";

/* The "saved" fields of FilterInfo are stored as versioned sidecar metadata files, using GVariant for
 * serialization. An integer indicating the version of the on-disk format is prepended to the data, and it must be
 * increased by 1 in the source code whenever the GVariant format below changes. */
private const uint32 FILTER_INFO_VARIANT_VERSION = 2;
private const string FILTER_INFO_VARIANT_FORMAT = "(usmsx)";

/* Every asynchronous operation of this file checks for cancellation before looking at the manager: cancelling the
 * manager's cancellable is what detaches a FilterInfo from it. */
private class FilterInfo : GLib.Object {
    private unowned FiltersManager manager;
    private string? identifier; /* Lazily derived from source_uri. */
    private string source_uri; /* Saved. */
    private string? checksum; /* Saved. */
    private int64 last_update = int64.MIN; /* Saved, seconds since the Epoch. Oldest possible: never updated. */
    public uint index; /* Not saved. Index in the list of filters. */

    private bool found; /* WebKitUserContentFilter found during lookup. */
    private bool local; /* The source_uri is a local file URI. */
    private bool done; /* Filter setup done (successfully or errored). */
    public bool is_hush; /* Used for hush cookie banner blocking. */

    public FilterInfo (string source_uri, FiltersManager manager) {
        this.source_uri = source_uri;
        this.manager = manager;
    }

    public static string identifier_for_source_uri (string source_uri) {
        return GLib.Checksum.compute_for_string (GLib.ChecksumType.SHA256, source_uri);
    }

    public unowned string get_identifier () {
        if (identifier == null)
            identifier = identifier_for_source_uri (source_uri);
        return identifier;
    }

    public void set_identifier (string value) {
        identifier = value;
    }

    private void load_from_bytes (GLib.Bytes data) throws GLib.Error {
        var value = new GLib.Variant.from_bytes (new GLib.VariantType (FILTER_INFO_VARIANT_FORMAT), data, true);

        uint32 saved_version = value.get_child_value (0).get_uint32 ();
        if (saved_version != FILTER_INFO_VARIANT_VERSION) {
            throw new GLib.IOError.INVALID_DATA ("Attempted to decode content filter data GVariant with format version %u (expected %u)",
                                                 saved_version, FILTER_INFO_VARIANT_VERSION);
        }

        unowned string saved_uri = value.get_child_value (1).get_string ();
        var maybe_checksum = value.get_child_value (2).get_maybe ();
        int64 saved_last_update = value.get_child_value (3).get_int64 ();

        if (saved_uri != source_uri) {
            throw new GLib.IOError.INVALID_DATA ("Attempted to decode content filter data GVariant with wrong filter URI <%s> (expected <%s>)",
                                                 saved_uri, source_uri);
        }

        /* All sanity checks passed. The source_uri is known to be the same as in the sidecar metadata file, and
         * the same applies to the identifier. */
        checksum = maybe_checksum != null ? maybe_checksum.get_string () : null;
        last_update = saved_last_update;

        C.debug ("[ ephy-filters-manager.vala ] Loaded metadata: uri=<%s>, identifier=%s, checksum=%s, last_update=%s",
                 source_uri, identifier, checksum, last_update.to_string ());
    }

    private GLib.File get_sidecar_file () {
        return GLib.File.new_build_filename (manager.filters_dir,
                                             get_identifier () + ADBLOCK_FILTER_SIDECAR_FILE_SUFFIX);
    }

    public void load_sidecar (GLib.Cancellable cancellable) {
        var sidecar_file = get_sidecar_file ();
        var path = sidecar_file.get_path ();
        var file_type = sidecar_file.query_file_type (GLib.FileQueryInfoFlags.NOFOLLOW_SYMLINKS, null);

        if (file_type != GLib.FileType.REGULAR) {
            GLib.Error error;

            if (file_type == GLib.FileType.UNKNOWN)
                error = new GLib.IOError.NOT_FOUND ("%s: File not found", path);
            else
                error = new GLib.IOError.NOT_REGULAR_FILE ("%s: Not a regular file", path);

            GLib.Idle.add (() => {
                sidecar_loaded (error);
                return GLib.Source.REMOVE;
            });
            return;
        }

        sidecar_file.load_bytes_async.begin (cancellable, (obj, res) => {
            try {
                load_from_bytes (sidecar_file.load_bytes_async.end (res, null));
                sidecar_loaded (null);
            } catch (GLib.Error e) {
                sidecar_loaded (e);
            }
        });
    }

    private void sidecar_loaded (GLib.Error? error) {
        if (error != null) {
            if (error is GLib.IOError.CANCELLED)
                return;

            /* The missing file is reported without looking at the cancellable: the filter may be gone by now */
            if (manager.filter_infos.lookup (get_identifier ()) != this)
                return;

            if (error is GLib.IOError.NOT_FOUND)
                C.debug ("[ ephy-filters-manager.vala ] Sidecar missing for filter %s: %s", get_identifier (), error.message);
            else
                C.warning ("Cannot load sidecar file for filter %s: %s", get_identifier (), error.message);
        }
        setup_start ();
    }

    private void save_sidecar (GLib.Cancellable cancellable) {
        var value = new GLib.Variant (FILTER_INFO_VARIANT_FORMAT, FILTER_INFO_VARIANT_VERSION,
                                      source_uri, checksum, last_update);
        var data = value.get_data_as_bytes ();
        var sidecar_file = get_sidecar_file ();

        C.debug ("[ ephy-filters-manager.vala ] Saving metadata: uri=<%s>, identifier=%s, checksum=%s, last_update=%s",
                 source_uri, identifier, checksum, last_update.to_string ());

        /* G_FILE_CREATE_REPLACE_DESTINATION is needed to ensure that different processes trying to write the same
         * file replace its contents atomically so there is no partially written data. If two processes write the
         * same file, the one which finishes writing later "wins", but that is fine because both would have
         * downloaded the same rule set and their metadata files will only have a slightly different timestamp. */
        sidecar_file.replace_contents_bytes_async.begin (data, null, false,
                                                         GLib.FileCreateFlags.PRIVATE | GLib.FileCreateFlags.REPLACE_DESTINATION,
                                                         cancellable, (obj, res) => {
            try {
                sidecar_file.replace_contents_async.end (res, null);
                C.debug ("[ ephy-filters-manager.vala ] Sidecar successfully saved for filter %s.", get_identifier ());
            } catch (GLib.Error e) {
                if (!(e is GLib.IOError.CANCELLED))
                    C.warning ("Cannot save sidecar for filter %s: %s", get_identifier (), e.message);
            }
        });
    }

    private GLib.File get_source_file () {
        /* It is possible that different processes try to download the same ruleset file simultaneously. Using
         * different file names ensures that they do not step on each other toes when writing the downloaded data
         * to disk. */
        var filename = "%s-%d.json".printf (get_identifier (), C.getpid ());
        return GLib.File.new_build_filename (manager.filters_dir, filename);
    }

    private bool needs_updating_from_source () {
        /* For local files, check whether their modification time is newer than the last update time saved. */
        if (local) {
            var source_file = GLib.File.new_for_uri (source_uri);

            try {
                var info = source_file.query_info (GLib.FileAttribute.TIME_MODIFIED,
                                                   GLib.FileQueryInfoFlags.NOFOLLOW_SYMLINKS);
                return info.get_modification_date_time ().to_unix () > last_update;
            } catch (GLib.Error e) {
                C.warning ("Cannot get file modification time: %s", e.message);
                return true;
            }
        }

        /* For remote filters, check the time elapsed since the last fetch.
         *
         * Note that timestamps are signed; calculating (update time - last update) can overflow. Instead find the
         * point in time after which a filter should have been last updated to be considered "recent enough" (that
         * is, current time minus the update frequency). Then a filter needs an update if its last update was
         * before that moment. Also check that the "recent enough" time point can be calculated without
         * underflowing beforehand. */
        int64 frequency = manager.metered ? ADBLOCK_FILTER_UPDATE_FREQUENCY_METERED : ADBLOCK_FILTER_UPDATE_FREQUENCY;

        return manager.update_time < frequency || last_update <= manager.update_time - frequency;
    }

    private static void remove_file (GLib.File file, GLib.Cancellable cancellable) {
        file.delete_async.begin (GLib.Priority.LOW, cancellable, (obj, res) => {
            try {
                file.delete_async.end (res);
            } catch (GLib.Error e) {
                if (!(e is GLib.FileError.NOENT) && !(e is GLib.IOError.CANCELLED))
                    C.warning ("Cannot delete '%s': %s", file.peek_path (), e.message);
            }
        });
    }

    private void set_filter (owned WebKit.UserContentFilter filter) {
        assert (index < manager.filters.length);

        if (is_hush)
            manager.hush_filter = filter;

        manager.filters[index] = (owned) filter;
    }

    public void save_filter (GLib.Bytes data) {
        unowned WebKit.UserContentFilterStore store = manager.store;

        store.save.begin (get_identifier (), data, manager.cancellable, (obj, res) => {
            try {
                var filter = store.save.end (res);
                C.debug ("[ ephy-filters-manager.vala ] Filter %s compiled successfully.", get_identifier ());
                save_sidecar (manager.cancellable);
                set_filter ((owned) filter);
            } catch (GLib.Error e) {
                if (e is GLib.IOError.CANCELLED)
                    return;
                C.warning ("Filter %s <%s> cannot be compiled: %s.", get_identifier (), source_uri, e.message);
            }

            /* In either case, setting up this filter is done. */
            setup_done ();
        });
    }

    private void setup_load_file (GLib.File json_file) {
        GLib.MappedFile? file_map = null;
        GLib.Error? error = null;

        /* Some filter source JSON files can be big (tens of megabytes), so instead of reading the data for
         * compilation, just map the source file in memory. */
        var json_file_path = json_file.get_path ();
        try {
            file_map = new GLib.MappedFile (json_file_path, false);
        } catch (GLib.FileError e) {
            error = e;
        }

        /* Immediately unlink a fetched file after it has been mapped. */
        if (!local) {
            C.debug ("[ ephy-filters-manager.vala ] Unlinking fetched JSON file: %s", json_file_path);
            remove_file (json_file, manager.cancellable);
        }

        if (file_map == null) {
            C.warning ("Cannot map filter %s source file %s: %s", get_identifier (), json_file_path, error.message);
            setup_done ();
            return;
        }

        var json_data = file_map.get_bytes ();
        var old_checksum = (owned) checksum;
        checksum = GLib.Checksum.compute_for_bytes (GLib.ChecksumType.SHA256, json_data);
        last_update = manager.update_time;

        if (!needs_updating_from_source () && found && old_checksum != null && checksum == old_checksum) {
            /* Even if an update is not needed, the sidecar needs to be updated. */
            save_sidecar (manager.cancellable);
            C.debug ("[ ephy-filters-manager.vala ] Filter %s not stale, source checksum unchanged (%s), recompilation skipped.",
                     get_identifier (), checksum);
            setup_done ();
        } else {
            save_filter (json_data);
        }
    }

    private void downloaded_file_checked (GLib.File json_file, Ephy.Download download,
                                          string? content_type, GLib.Error? error) {
        if (content_type == "application/json") {
            setup_load_file (json_file);
            return;
        }

        C.warning ("Filter source %s has invalid MIME type: %s", download.destination, content_type);

        json_file.delete_async.begin (GLib.Priority.DEFAULT, null, (obj, res) => {
            try {
                json_file.delete_async.end (res);
            } catch (GLib.Error e) {
                C.warning ("Could not delete filter json file %s: %s", json_file.peek_path (), e.message);
            }
        });

        if (!(error is GLib.IOError.CANCELLED))
            setup_done ();
    }

    private void download_completed (Ephy.Download download) {
        C.debug ("[ ephy-filters-manager.vala ] Filter source %s fetched from <%s>", get_identifier (), source_uri);

        var json_file = GLib.File.new_for_path (download.destination);
        json_file.query_info_async.begin (GLib.FileAttribute.STANDARD_CONTENT_TYPE, GLib.FileQueryInfoFlags.NONE,
                                          GLib.Priority.DEFAULT, manager.cancellable, (obj, res) => {
            try {
                var info = json_file.query_info_async.end (res);
                downloaded_file_checked (json_file, download, info.get_content_type (), null);
            } catch (GLib.Error e) {
                if (!(e is GLib.IOError.CANCELLED))
                    C.warning ("Couldn't query filter file %s: %s", download.destination, e.message);
                downloaded_file_checked (json_file, download, null, e);
            }
        });
    }

    private void download_errored (GLib.Error error) {
        if (error.matches (WebKit.DownloadError.quark (), WebKit.DownloadError.CANCELLED_BY_USER)) {
            C.warning ("Failed to download filter %s from <%s>: timeout was reached", get_identifier (), source_uri);
        } else if (!(error is GLib.IOError.CANCELLED)) {
            C.warning ("Failed to download filter %s from <%s>: %s", get_identifier (), source_uri, error.message);
        }

        /* There is not much else we can do if the download failed. Note that it is still possible that if a
         * precompiled version of the filter was found that may get used instead. */
        setup_done ();
    }

    /* Downloads are not cancelled when the set of filters changes or the manager is disposed */
    private bool is_current (FiltersManager owner) {
        return owner.store != null && owner.filter_infos.lookup (get_identifier ()) == this;
    }

    private void fetch () {
        var download = new Ephy.Download.for_uri_internal (source_uri);

        var json_file = get_source_file ();
        download.destination = json_file.peek_path ();
        download.disable_desktop_notification ();
        download.set_timeout (15 /* seconds */);
        download.get_webkit_download ().set_allow_overwrite (true);

        /* The handlers keep this filter, its manager and the download alive; only one of them is called, and it
         * releases all of them */
        FiltersManager owner = manager;
        ulong completed_id = 0;
        ulong error_id = 0;

        completed_id = download.completed.connect (() => {
            Ephy.Download finished = download;
            FilterInfo self = this;

            finished.disconnect (completed_id);
            finished.disconnect (error_id);
            if (self.is_current (owner))
                self.download_completed (finished);
            else
                remove_file (GLib.File.new_for_path (finished.destination), new GLib.Cancellable ());
        });
        error_id = download.error.connect ((object, error) => {
            Ephy.Download failed = download;
            FilterInfo self = this;

            failed.disconnect (completed_id);
            failed.disconnect (error_id);
            if (self.is_current (owner))
                self.download_errored ((GLib.Error) error);
        });
    }

    private void filter_loaded (WebKit.UserContentFilter? filter, GLib.Error? error) {
        found = filter != null;

        if (filter != null) {
            C.debug ("[ ephy-filters-manager.vala ] Found compiled filter %s.", get_identifier ());
            C.debug ("[ ephy-filters-manager.vala ] Update %sneeded for filter %s (last %ss ago, interval %ds)",
                     needs_updating_from_source () ? "" : "not ",
                     get_identifier (),
                     (manager.update_time - last_update).to_string (),
                     manager.metered ? ADBLOCK_FILTER_UPDATE_FREQUENCY_METERED : ADBLOCK_FILTER_UPDATE_FREQUENCY);
            set_filter (filter);
        } else if (error is WebKit.UserContentFilterError.NOT_FOUND) {
            C.debug ("[ ephy-filters-manager.vala ] Compiled filter %s not found, needs fetching.", get_identifier ());
        } else {
            C.warning ("Lookup failed for compiled filter %s: %s.", get_identifier (), error.message);
        }

        if (!needs_updating_from_source ()) {
            setup_done ();
            return;
        }

        /* Even if a compiled filter was found, we may need to compile an updated version if the local file has
         * changed, or the contents of remote URIs have changed. If an updated ruleset is available, it will
         * replace the precompiled version found above (if any) once it has been compiled. */
        C.debug ("[ ephy-filters-manager.vala ] Loading filter %s from <%s>", get_identifier (), source_uri);

        /* Skip fetching local file:// URIs; load them directly. */
        var source_file = GLib.File.new_for_uri (source_uri);
        local = source_file.is_native ();
        if (local) {
            setup_load_file (source_file);
            return;
        }

        /* Download non-local URIs. */
        fetch ();
    }

    public void setup_start () {
        C.debug ("[ ephy-filters-manager.vala ] Setup started for <%s> id=%s", source_uri, get_identifier ());

        done = false;

        unowned WebKit.UserContentFilterStore store = manager.store;
        store.load.begin (get_identifier (), manager.cancellable, (obj, res) => {
            try {
                var filter = store.load.end (res);
                filter_loaded (filter, null);
            } catch (GLib.Error e) {
                if (!(e is GLib.IOError.CANCELLED))
                    filter_loaded (null, e);
            }
        });
    }

    private void setup_done () {
        bool all_done = done = true;

        manager.filter_infos.foreach ((id, filter) => {
            all_done = all_done && filter.done;
        });

        C.debug ("[ ephy-filters-manager.vala ] Setup for filter %s from <%s> completed.", get_identifier (), source_uri);

        if (all_done) {
            C.debug ("[ ephy-filters-manager.vala ] Setup completed for %u filters.", manager.filter_infos.size ());
            manager.ensure_initialized ();
        }
    }

    /* For a filter which is no longer in the configured set */
    public void remove_unused () {
        remove_file (get_sidecar_file (), manager.cancellable);

        unowned WebKit.UserContentFilterStore store = manager.store;
        store.remove.begin (get_identifier (), manager.cancellable, (obj, res) => {
            try {
                store.remove.end (res);
            } catch (GLib.Error e) {
                if (!(e is WebKit.UserContentFilterError.NOT_FOUND) && !(e is GLib.IOError.CANCELLED))
                    C.warning ("Cannot remove compiled filter: %s", e.message);
            }
        });
        C.debug ("[ ephy-filters-manager.vala ] Filter %s removal scheduled scheduled.", get_identifier ());
    }
}

private class AdblockState {
    public bool forbids_ads;
    public int64 update_time;
}

public sealed class FiltersManager : GLib.Object {
    /* URLs are provided by https://gitlab.com/eyeo/filterlists/contentblockerlists/-/tree/master
     *
     * Note these filters are hardly ideal, because they add all of EasyList again,
     * whereas what we actually want is only the locale-specific filters. Oh well.
     */
    private const string[] ADBLOCKER_LANGS = { "cn", "de", "es", "fr", "it", "nl" };
    private const string[] ADBLOCKER_URLS = {
        "https://easylist-downloads.adblockplus.org/easylist+easylistchina-minified.json",
        "https://easylist-downloads.adblockplus.org/easylist+easylistgermany-minified.json",
        "https://easylist-downloads.adblockplus.org/easylist+easylistspanish-minified.json",
        "https://easylist-downloads.adblockplus.org/easylist+liste_fr-minified.json",
        "https://easylist-downloads.adblockplus.org/easylist+easylistitaly-minified.json",
        "https://easylist-downloads.adblockplus.org/easylist+easylistdutch-minified.json"
    };

    private bool initialized;

    internal GLib.HashTable<string, FilterInfo> filter_infos = new GLib.HashTable<string, FilterInfo> (str_hash, str_equal);
    internal WebKit.UserContentFilter?[] filters;
    private FilterInfo? hush_filter_info; /* only exists here to avoid leaking */
    internal unowned WebKit.UserContentFilter? hush_filter; /* owned by filters list */
    internal int64 update_time;
    private uint update_timeout_id;
    internal GLib.Cancellable? cancellable = new GLib.Cancellable ();
    internal WebKit.UserContentFilterStore? store;
    internal bool metered;

    public string? filters_dir { get; construct; }

    [CCode (notify = false)]
    public bool is_initialized {
        get { return initialized; }
    }

    public FiltersManager (string? filters_dir) {
        GLib.Object (filters_dir: filters_dir);
    }

    construct {
        var mode = Ephy.EmbedShell.get_default ().mode;

        if (mode != Ephy.EmbedShellMode.TEST && mode != Ephy.EmbedShellMode.AUTOMATION)
            start ();
    }

    private void start () {
        if (_filters_dir == null)
            _filters_dir = GLib.Path.build_filename (Ephy.default_cache_dir (), "adblock");

        var saved_filters_dir = GLib.Path.build_filename (filters_dir, "compiled");
        GLib.DirUtils.create_with_parents (saved_filters_dir, 0700);
        store = new WebKit.UserContentFilterStore (saved_filters_dir);

        /* Note: up here because we must connect *before* reading the settings. */
        Ephy.settings_get (Prefs.EPHY_PREFS_SCHEMA).changed[Prefs.EPHY_PREFS_CONTENT_FILTERS].connect (filter_settings_changed_cb);
        Ephy.settings_get (Prefs.EPHY_PREFS_WEB_SCHEMA).changed[Prefs.EPHY_PREFS_WEB_ENABLE_ADBLOCK].connect (filter_settings_changed_cb);
        Ephy.settings_get (Prefs.EPHY_PREFS_WEB_SCHEMA).changed[Prefs.EPHY_PREFS_WEB_ENABLE_COOKIE_BANNER].connect (filter_settings_changed_cb);

        update_adblock_filter_files ();

        unowned GLib.NetworkMonitor monitor = GLib.NetworkMonitor.get_default ();
        ((GLib.Object) monitor).notify["network-metered"].connect (network_metered_cb);
        metered = monitor.network_metered;

        update_timeout_id = EmbedC.timeout_add_seconds (metered ? ADBLOCK_FILTER_UPDATE_FREQUENCY_METERED : ADBLOCK_FILTER_UPDATE_FREQUENCY,
                                                        update_timeout_cb, this);
    }

    private void filter_settings_changed_cb () {
        update_adblock_filter_files ();
    }

    private static bool update_timeout_cb (void* data) {
        ((FiltersManager) data).update_adblock_filter_files ();
        return GLib.Source.CONTINUE;
    }

    private void network_metered_cb () {
        metered = GLib.NetworkMonitor.get_default ().network_metered;
    }

    internal void ensure_initialized () {
        if (initialized)
            return;

        C.debug ("[ ephy-filters-manager.vala ] Setting EphyFiltersManager as initialized.");
        initialized = true;
        notify_property ("is-initialized");
    }

    private string[] compute_localized_filters () {
        unowned GLib.Settings settings = Ephy.settings_get (Prefs.EPHY_PREFS_SCHEMA);

        /* If the user has touched the value of the setting, respect it exactly.
         * (Except the value must not contain duplicates.)
         */
        if (settings.get_user_value (Prefs.EPHY_PREFS_CONTENT_FILTERS) != null)
            return Ephy.strv_remove_all_duplicates (settings.get_strv (Prefs.EPHY_PREFS_CONTENT_FILTERS));

        string[] result = settings.get_default_value (Prefs.EPHY_PREFS_CONTENT_FILTERS).dup_strv ();

        foreach (unowned string language in Ephy.langs_get_languages ()) {
            var lang = language.split ("_", 2)[0];
            if (lang != null)
                lang = lang.split ("-", 2)[0];
            if (lang == null)
                continue;

            for (int i = 0; i < ADBLOCKER_LANGS.length; i++) {
                if (lang.ascii_casecmp (ADBLOCKER_LANGS[i]) == 0)
                    result += ADBLOCKER_URLS[i];
            }
        }

        /* Need to guard against duplicates because they will be common. E.g. the
         * original languages list may contain "it-IT" and "it". But then the code
         * above sanitizes it to just "it" and "it".
         */
        return Ephy.strv_remove_all_duplicates (result);
    }

    private void clear_filters_list () {
        filters = null;
        hush_filter = null;
    }

    private void update_adblock_filter_files () {
        unowned GLib.Settings web_settings = Ephy.settings_get (Prefs.EPHY_PREFS_WEB_SCHEMA);
        bool adblock_enabled = web_settings.get_boolean (Prefs.EPHY_PREFS_WEB_ENABLE_ADBLOCK);
        bool hush_enabled = !web_settings.get_boolean (Prefs.EPHY_PREFS_WEB_ENABLE_COOKIE_BANNER);
        uint i = 0;

        /* This time needs to be always updated if any setting has changed, because
         * refresh_ucm_filters() uses it to indicate that the state of the
         * WebKitUserContentManager needs to be refreshed.
         *
         * And we need to always start with a clear state because the user might have
         * disabled adblocking or removed filters.
         */
        update_time = GLib.get_real_time () / 1000000;

        clear_filters_list ();

        var old_filters = filter_infos;
        filter_infos = new GLib.HashTable<string, FilterInfo> (str_hash, str_equal);

        /* Only once at a time please! Newest set of filters wins. */
        cancellable.cancel ();
        cancellable = new GLib.Cancellable ();

        if (!adblock_enabled && !hush_enabled) {
            C.debug ("[ ephy-filters-manager.vala ] Filters are disabled, skipping update.");
            /* If the ad blocker is disabled, initialization is done. */
            ensure_initialized ();
            return;
        }

        if (adblock_enabled) {
            var uris = compute_localized_filters ();
            for (; i < uris.length; i++) {
                var filter_id = FilterInfo.identifier_for_source_uri (uris[i]);

                /* Reuse the FilterInfo of the old set instead of creating a new one and reloading the sidecar
                 * file from disk. */
                FilterInfo? info = old_filters.lookup (filter_id);
                if (info != null) {
                    old_filters.remove (filter_id);
                    C.debug ("[ ephy-filters-manager.vala ] Filter %s in old set, stolen and starting setup.", filter_id);
                    info.index = i;
                    bool is_new = filter_infos.replace (filter_id, info);
                    assert (is_new);
                    info.setup_start ();
                } else {
                    C.debug ("[ ephy-filters-manager.vala ] Filter %s not in old set, creating anew.", filter_id);
                    info = new FilterInfo (uris[i], this);
                    info.set_identifier (filter_id);
                    info.index = i;
                    bool is_new = filter_infos.replace (filter_id, info);
                    assert (is_new);
                    info.load_sidecar (cancellable);
                }
            }
        }

        /* Remove the filters which are no longer in the configured set. */
        old_filters.foreach ((id, info) => {
            info.remove_unused ();
        });

        if (hush_enabled) {
            try {
                var data = GLib.resources_lookup_data ("/com/oculusdesktop/web/hush.json", GLib.ResourceLookupFlags.NONE);

                var info = new FilterInfo ("/com/oculusdesktop/web/hush.json", this);
                info.set_identifier (FilterInfo.identifier_for_source_uri ("com/oculusdesktop/web/hush.json"));
                info.index = i; /* already incremented by termination of the for loop */
                info.is_hush = true;

                info.save_filter (data);

                /* Even if we already have a previous filter info, we still have to do all
                 * the work again anyway, because we have deleted the filter itself.
                 */
                hush_filter_info = info;
            } catch (GLib.Error e) {
                C.warning ("Cannot load hush filter: %s", e.message);
            }
        }

        filters = new WebKit.UserContentFilter?[i + 1];
    }

    public override void dispose () {
        if (update_timeout_id != 0) {
            GLib.Source.remove (update_timeout_id);
            update_timeout_id = 0;
        }

        if (cancellable != null) {
            cancellable.cancel ();
            cancellable = null;
        }
        store = null;

        base.dispose ();
    }

    public void refresh_ucm_filters (WebKit.UserContentManager ucm, bool forbids_ads) {
        unowned AdblockState? current_state = ucm.get_data<unowned AdblockState> ("ephy-adblock-state");
        if (current_state != null && current_state.forbids_ads == forbids_ads && current_state.update_time == update_time)
            return;

        C.debug ("[ ephy-filters-manager.vala ] Refreshing user content manager %p because state has changed", ucm);

        if (current_state == null) {
            var state = new AdblockState ();
            current_state = state;
            ucm.set_data<AdblockState> ("ephy-adblock-state", (owned) state);
        }

        current_state.forbids_ads = forbids_ads;
        current_state.update_time = update_time;

        ucm.remove_all_filters ();

        if (!forbids_ads) {
            if (hush_filter != null)
                ucm.add_filter (hush_filter);
            return;
        }

        for (int i = 0; i < filters.length; i++) {
            /* It's possible for not all filters to be initialized if (a) a download timed
             * out, or (b) if the user has just modified the setting and not all filters
             * have been loaded yet. If so, no choice but to skip it.
             */
            if (filters[i] != null) {
                C.debug ("[ ephy-filters-manager.vala ] Added filters object at position %d to user content manager %p", i, ucm);
                ucm.add_filter (filters[i]);
            } else {
                C.debug ("[ ephy-filters-manager.vala ] Filters object at position %d is missing from the filters list. This is normal only if you just started Oculus Web or modified your filters setting, or if the download timed out.", i);
            }
        }
    }
}

}
