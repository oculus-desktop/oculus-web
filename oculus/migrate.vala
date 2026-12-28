/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * SPDX-FileCopyrightText: 2026 Oculus Desktop
 *
 * First start of this version of Oculus Web: bring across the data of an earlier Oculus Web (which kept it under the name
 * of GNOME Web, "epiphany") or, failing that, of GNOME Web itself, and give the web apps the new application ID. Nothing
 * is ever moved or deleted where it came from, except the old page previews, and a failed copy leaves the new profile as
 * it was.
 */

// The names the folders had, and have now
const string OLD_NAME = "epiphany";
const string NEW_NAME = "oculus-web";
// The settings paths the browser had, and has now, as groups of the settings keyfile
const string OLD_SETTINGS = "org/gnome/epiphany";
const string NEW_SETTINGS = "com/oculusdesktop/web";
const string MARKER = ".oculus-migrated";
const string THUMBNAILS_MARKER = ".oculus-thumbnails";

class Opts {
    public static string old_id;
    public static string? new_id = null;
    public static string? old_root = null;
    public static bool verbose = false;
}

void log_message (string text) {
    if (Opts.verbose) {
        printerr ("oculus-web-migrate: %s\n", text);
    }
}

// Copies a file or a folder with everything in it. Symbolic links stay links.
void copy_tree (File from, File to) throws Error {
    var type = from.query_file_type (FileQueryInfoFlags.NOFOLLOW_SYMLINKS);
    if (type == FileType.DIRECTORY) {
        to.make_directory_with_parents ();
        var children = from.enumerate_children ("standard::name", FileQueryInfoFlags.NOFOLLOW_SYMLINKS);
        FileInfo? info;
        while ((info = children.next_file ()) != null) {
            copy_tree (from.get_child (info.get_name ()), to.get_child (info.get_name ()));
        }
    } else {
        DirUtils.create_with_parents (to.get_parent ().get_path (), 0700);
        from.copy (to, FileCopyFlags.NOFOLLOW_SYMLINKS | FileCopyFlags.ALL_METADATA);
    }
}

void remove_tree (File file) {
    try {
        if (file.query_file_type (FileQueryInfoFlags.NOFOLLOW_SYMLINKS) == FileType.DIRECTORY) {
            var children = file.enumerate_children ("standard::name", FileQueryInfoFlags.NOFOLLOW_SYMLINKS);
            FileInfo? info;
            while ((info = children.next_file ()) != null) {
                remove_tree (file.get_child (info.get_name ()));
            }
        }
        file.delete ();
    } catch (Error e) {
        // Nothing to remove, or not ours to remove
    }
}

bool exists (string path) {
    return FileUtils.test (path, FileTest.EXISTS);
}

// A profile that holds the person's own data. An empty folder, or one a start of the browser just created, does not.
bool has_profile (string profile) {
    return exists (Path.build_filename (profile, "ephy-history.db"))
        || exists (Path.build_filename (profile, "cookies.sqlite"))
        || exists (Path.build_filename (profile, "bookmarks.gvdb"))
        || exists (Path.build_filename (profile, "session_state.xml"));
}

// The default search address carried the old name; it is not sent any more
string clean_value (string value) {
    return value.replace ("?t=epiphany&", "?").replace ("?t=epiphany", "").replace ("&t=epiphany", "");
}

// Gives the settings in the keyfile at @source_path their new paths in the one at @dest_path. What is already set under
// the new paths stays as it is, and the old groups are left alone. True when the old settings were there.
bool carry_settings (string source_path, string dest_path) throws Error {
    if (!exists (source_path)) {
        return false;
    }
    var source = new KeyFile ();
    source.load_from_file (source_path, KeyFileFlags.KEEP_COMMENTS);
    var dest = new KeyFile ();
    // A new settings file starts as a copy of the old one, so that what is not the browser's own comes across too
    dest.load_from_file (exists (dest_path) ? dest_path : source_path, KeyFileFlags.KEEP_COMMENTS);

    var found = false;
    foreach (var group in source.get_groups ()) {
        if (group != OLD_SETTINGS && !group.has_prefix (OLD_SETTINGS + "/")) {
            continue;
        }
        found = true;
        var new_group = NEW_SETTINGS + group.substring (OLD_SETTINGS.length).replace (Opts.old_id, Opts.new_id);
        foreach (var key in source.get_keys (group)) {
            if (!dest.has_group (new_group) || !dest.has_key (new_group, key)) {
                dest.set_value (new_group, key, clean_value (source.get_value (group, key)));
            }
        }
    }
    if (found) {
        DirUtils.create_with_parents (Path.get_dirname (dest_path), 0700);
        dest.save_to_file (dest_path);
    }
    return found;
}

// Step one: the data of an earlier version, copied to where this one keeps it.
void copy_old_data (string data_dir, string config_dir) {
    var profile = Path.build_filename (data_dir, NEW_NAME);
    var marker = Path.build_filename (profile, MARKER);
    if (exists (marker)) {
        return;
    }
    if (has_profile (profile)) {
        // A profile in use: never overwrite it
        log_message ("the profile is already here; not copying");
        write_marker (marker, "existing profile");
        return;
    }

    // An earlier Oculus Web kept its data in this app's own folders; GNOME Web kept it in its own app's
    var in_place = has_profile (Path.build_filename (data_dir, OLD_NAME));
    var old_data = in_place ? data_dir : Path.build_filename (Opts.old_root, "data");
    var old_config = in_place ? config_dir : Path.build_filename (Opts.old_root, "config");
    var old_keyfile = Path.build_filename (old_config, "glib-2.0", "settings", "keyfile");
    var keyfile = Path.build_filename (config_dir, "glib-2.0", "settings", "keyfile");

    // Copy next to the destination first, then put each piece in place: a failure leaves nothing half-done behind
    var staging = File.new_for_path (Path.build_filename (data_dir, ".oculus-migrate-staging"));
    remove_tree (staging);
    try {
        string[] pieces = {};
        if (exists (Path.build_filename (old_data, OLD_NAME))) {
            staging.make_directory_with_parents ();
            copy_tree (File.new_for_path (Path.build_filename (old_data, OLD_NAME)), staging.get_child ("data").get_child (NEW_NAME));
            pieces += ("data/" + NEW_NAME);
            if (exists (Path.build_filename (old_config, OLD_NAME))) {
                copy_tree (File.new_for_path (Path.build_filename (old_config, OLD_NAME)), staging.get_child ("config").get_child (NEW_NAME));
                pieces += ("config/" + NEW_NAME);
            }
            if (!in_place) {
                // Saved passwords, and the web apps: their profiles carry the old ID in their name, which step two changes
                if (exists (Path.build_filename (old_data, "keyrings"))) {
                    copy_tree (File.new_for_path (Path.build_filename (old_data, "keyrings")), staging.get_child ("data").get_child ("keyrings"));
                    pieces += "data/keyrings";
                }
                foreach (var name in names_with_prefix (old_data, Opts.old_id + ".WebApp_")) {
                    copy_tree (File.new_for_path (Path.build_filename (old_data, name)), staging.get_child ("data").get_child (name));
                    pieces += ("data/" + name);
                }
                foreach (var name in names_with_prefix (old_config, Opts.old_id + ".WebApp_")) {
                    copy_tree (File.new_for_path (Path.build_filename (old_config, name)), staging.get_child ("config").get_child (name));
                    pieces += ("config/" + name);
                }
            }
        }

        foreach (var piece in pieces) {
            var base_dir = piece.has_prefix ("data/") ? data_dir : config_dir;
            var relative = piece.substring (piece.index_of_char ('/') + 1);
            var target = File.new_for_path (Path.build_filename (base_dir, relative));
            if (target.query_exists ()) {
                // Whatever is there is not the old profile (a fresh start made it): keep it as a backup
                var backup = File.new_for_path (target.get_path () + ".before-migration");
                remove_tree (backup);
                target.move (backup, FileCopyFlags.NONE);
            }
            DirUtils.create_with_parents (Path.get_dirname (target.get_path ()), 0700);
            staging.get_child (piece.has_prefix ("data/") ? "data" : "config").get_child (relative).move (target, FileCopyFlags.NONE);
        }

        // The settings of the browser. Where a key is unset here, the old value applies: this app's own earlier
        // settings first, then GNOME Web's.
        var had_settings = carry_settings (keyfile, keyfile);
        if (!in_place) {
            had_settings = carry_settings (old_keyfile, keyfile) || had_settings;
        }
        if (pieces.length > 0 || had_settings) {
            write_marker (marker, "copied from " + old_data);
            log_message ("copied %d pieces from %s".printf (pieces.length, old_data));
        } else {
            log_message ("nothing to copy");
        }
    } catch (Error e) {
        warning ("Could not bring the earlier data across: %s", e.message);
    }
    remove_tree (staging);
}

string[] names_with_prefix (string dir, string prefix) {
    string[] names = {};
    try {
        var children = File.new_for_path (dir).enumerate_children ("standard::name", FileQueryInfoFlags.NONE);
        FileInfo? info;
        while ((info = children.next_file ()) != null) {
            if (info.get_name ().has_prefix (prefix)) {
                names += info.get_name ();
            }
        }
    } catch (Error e) {
        // No such folder
    }
    return names;
}

void write_marker (string path, string text) {
    try {
        DirUtils.create_with_parents (Path.get_dirname (path), 0700);
        FileUtils.set_contents (path, "%s\n%s\n".printf (text, new DateTime.now_utc ().format_iso8601 ()));
    } catch (Error e) {
        warning ("Could not write %s: %s", path, e.message);
    }
}

// The new tab page's previews, which the copy of the profile leaves behind with the rest of the cache: without them a site
// has none until it is visited again. Its own marker, as profiles already moved need them too. A preview that is already
// here is newer and stays. Once all are across the old ones are deleted: they are pictures of visited pages, which
// clearing the browsing data here would otherwise not reach.
void copy_old_thumbnails (string data_dir, string cache_dir) {
    var marker = Path.build_filename (data_dir, NEW_NAME, THUMBNAILS_MARKER);
    if (exists (marker)) {
        return;
    }
    // An earlier Oculus Web's own come first: they are the newer ones
    string[] sources = {
        Path.build_filename (cache_dir, OLD_NAME, "thumbnails"),
        Path.build_filename (Opts.old_root, "cache", OLD_NAME, "thumbnails")
    };
    var destination = Path.build_filename (cache_dir, NEW_NAME, "thumbnails");
    var found = false;
    var copied = 0;
    try {
        foreach (var source in sources) {
            if (!FileUtils.test (source, FileTest.IS_DIR)) {
                continue;
            }
            found = true;
            DirUtils.create_with_parents (destination, 0700);
            var children = File.new_for_path (source).enumerate_children ("standard::name,standard::type", FileQueryInfoFlags.NOFOLLOW_SYMLINKS);
            FileInfo? info;
            while ((info = children.next_file ()) != null) {
                var name = info.get_name ();
                var target = Path.build_filename (destination, name);
                if (info.get_file_type () != FileType.REGULAR || !name.has_suffix (".jpg") || exists (target)) {
                    continue;
                }
                // Put in place whole, so that a copy cut short is not taken for a preview
                var part = File.new_for_path (target + ".part");
                File.new_for_path (source).get_child (name).copy (part, FileCopyFlags.OVERWRITE);
                part.move (File.new_for_path (target), FileCopyFlags.NONE);
                copied++;
            }
        }
    } catch (Error e) {
        warning ("Could not bring the earlier previews across: %s", e.message);
        return;
    }
    foreach (var source in sources) {
        remove_previews (source);
    }
    if (found) {
        write_marker (marker, "copied %d previews".printf (copied));
        log_message ("copied %d previews".printf (copied));
    }
}

// Deletes the previews in @dir, and the folder if that leaves it empty
void remove_previews (string dir) {
    try {
        var children = File.new_for_path (dir).enumerate_children ("standard::name,standard::type", FileQueryInfoFlags.NOFOLLOW_SYMLINKS);
        FileInfo? info;
        while ((info = children.next_file ()) != null) {
            if (info.get_file_type () == FileType.REGULAR && info.get_name ().has_suffix (".jpg")) {
                File.new_for_path (dir).get_child (info.get_name ()).delete ();
            }
        }
        DirUtils.remove (dir);
    } catch (IOError.NOT_FOUND e) {
        // No such folder
    } catch (Error e) {
        warning ("Could not delete the earlier previews in %s: %s", dir, e.message);
    }
}

// Step two: the web apps (installed sites) are named after the browser's ID. Every part of one that carries the old ID in
// its name or its launcher gets the new one. Runs every start, and does nothing once there is nothing left to change.
void rename_web_apps (string data_dir, string config_dir, string cache_dir) {
    var old_prefix = Opts.old_id + ".WebApp_";
    var new_prefix = Opts.new_id + ".WebApp_";

    foreach (var base_dir in new string[] { data_dir, config_dir, cache_dir }) {
        foreach (var name in names_with_prefix (base_dir, old_prefix)) {
            var new_name = new_prefix + name.substring (old_prefix.length);
            var from = Path.build_filename (base_dir, name);
            var to = Path.build_filename (base_dir, new_name);
            if (exists (to)) {
                log_message ("%s is already there; leaving %s".printf (to, from));
                continue;
            }
            if (FileUtils.rename (from, to) != 0) {
                warning ("Could not rename %s", from);
                continue;
            }
            log_message ("renamed %s".printf (name));
            if (base_dir == data_dir) {
                // The launcher inside the profile
                var launcher = Path.build_filename (to, name + ".desktop");
                if (exists (launcher)) {
                    rewrite_launcher (launcher, Path.build_filename (to, new_name + ".desktop"));
                }
            }
        }
    }

    // The launcher and the icon the desktop portal keeps, and the link to it
    var portal = Path.build_filename (data_dir, "xdg-desktop-portal");
    foreach (var name in names_with_prefix (Path.build_filename (portal, "applications"), old_prefix)) {
        var new_name = new_prefix + name.substring (old_prefix.length);
        var launcher = Path.build_filename (portal, "applications", name);
        rewrite_launcher (launcher, Path.build_filename (portal, "applications", new_name));
        var link = Path.build_filename (data_dir, "applications", name);
        if (exists (link) || FileUtils.test (link, FileTest.IS_SYMLINK)) {
            FileUtils.unlink (link);
            DirUtils.create_with_parents (Path.get_dirname (link), 0755);
            FileUtils.symlink (Path.build_filename (portal, "applications", new_name), Path.build_filename (data_dir, "applications", new_name));
        }
    }
    foreach (var name in names_with_prefix (Path.build_filename (portal, "icon"), old_prefix)) {
        var from = Path.build_filename (portal, "icon", name);
        FileUtils.rename (from, Path.build_filename (portal, "icon", new_prefix + name.substring (old_prefix.length)));
    }
}

// The same launcher with the new ID wherever the old one stood (its name, the command that starts it, its window class)
void rewrite_launcher (string from, string to) {
    try {
        string text;
        FileUtils.get_contents (from, out text);
        FileUtils.set_contents (to, text.replace (Opts.old_id, Opts.new_id)
                                        .replace ("--command=" + OLD_NAME + " ", "--command=" + NEW_NAME + " ")
                                        .replace ("Exec=" + OLD_NAME + " ", "Exec=" + NEW_NAME + " "));
        if (from != to) {
            FileUtils.unlink (from);
        }
    } catch (Error e) {
        warning ("Could not update %s: %s", from, e.message);
    }
}

int main (string[] args) {
    string? arg_old_id = null;
    string? arg_new_id = null;
    string? arg_old_root = null;
    bool arg_verbose = false;
    OptionEntry[] options = {
        { "old-app-id", 0, 0, OptionArg.STRING, ref arg_old_id, "The ID of the app to take the data from", "ID" },
        { "new-app-id", 0, 0, OptionArg.STRING, ref arg_new_id, "The ID of this app", "ID" },
        { "old-root", 0, 0, OptionArg.FILENAME, ref arg_old_root, "Where the old app keeps its folders", "DIR" },
        { "verbose", 'v', 0, OptionArg.NONE, ref arg_verbose, "Say what is done", null },
        { null }
    };
    try {
        var context = new OptionContext ("");
        context.add_main_entries (options, null);
        context.parse (ref args);
    } catch (Error e) {
        printerr ("%s\n", e.message);
        return 2;
    }
    // Set here, not in the field's initializer: a static field is not initialized until the class is first used
    Opts.old_id = arg_old_id ?? "org.gnome.Epiphany";
    Opts.new_id = arg_new_id;
    Opts.old_root = arg_old_root;
    Opts.verbose = arg_verbose;
    if (Opts.new_id == null) {
        printerr ("--new-app-id is needed\n");
        return 2;
    }
    if (Opts.old_root == null) {
        Opts.old_root = Path.build_filename (Environment.get_home_dir (), ".var", "app", Opts.old_id);
    }

    var data_dir = Environment.get_user_data_dir ();
    var config_dir = Environment.get_user_config_dir ();
    var cache_dir = Environment.get_user_cache_dir ();

    copy_old_data (data_dir, config_dir);
    copy_old_thumbnails (data_dir, cache_dir);
    rename_web_apps (data_dir, config_dir, cache_dir);
    return 0;
}
