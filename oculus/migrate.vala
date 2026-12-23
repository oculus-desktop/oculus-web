/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * SPDX-FileCopyrightText: 2026 Oculus Desktop
 *
 * First start of Oculus Web after GNOME Web: bring the data of org.gnome.Epiphany across, and give the web apps the new
 * application ID. Nothing is ever moved or deleted in the old app's folders, so GNOME Web keeps working until it is
 * removed, and a failed copy leaves the new profile as it was.
 */

// The old app's data, where it is found, and what to take from it: everything that is the person's, nothing that can be
// rebuilt (caches).
const string[] DATA_ITEMS = { "epiphany", "keyrings" };
const string[] CONFIG_ITEMS = { "epiphany" };
const string MARKER = ".oculus-migrated";

class Opts {
    public static string old_id;
    public static string? new_id = null;
    public static string? old_root = null;
    public static bool verbose = false;
}

void log (string text) {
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
bool has_profile (string data_dir) {
    var profile = Path.build_filename (data_dir, "epiphany");
    return exists (Path.build_filename (profile, "ephy-history.db"))
        || exists (Path.build_filename (profile, "cookies.sqlite"))
        || exists (Path.build_filename (profile, "bookmarks.gvdb"))
        || exists (Path.build_filename (profile, "session_state.xml"));
}

// Step one: the data of the old app, copied into this app's folders.
void copy_old_data (string data_dir, string config_dir) {
    var marker = Path.build_filename (data_dir, "epiphany", MARKER);
    if (exists (marker)) {
        return;
    }

    var old_data = Path.build_filename (Opts.old_root, "data");
    var old_config = Path.build_filename (Opts.old_root, "config");

    if (has_profile (data_dir)) {
        // The data is already here (Flatpak moved it with the app, or this is a profile in use): never overwrite it
        log ("the profile is already here; not copying");
        write_marker (marker, "existing profile");
        return;
    }
    if (!exists (Path.build_filename (old_data, "epiphany"))) {
        log ("no data of %s to copy".printf (Opts.old_id));
        return;
    }

    // Copy next to the destination first, then put each piece in place: a failure leaves nothing half-done behind
    var staging = File.new_for_path (Path.build_filename (data_dir, ".oculus-migrate-staging"));
    remove_tree (staging);
    try {
        staging.make_directory_with_parents ();
        string[] pieces = {};
        foreach (var item in DATA_ITEMS) {
            var source = Path.build_filename (old_data, item);
            if (exists (source)) {
                copy_tree (File.new_for_path (source), staging.get_child ("data").get_child (item));
                pieces += ("data/" + item);
            }
        }
        foreach (var item in CONFIG_ITEMS) {
            var source = Path.build_filename (old_config, item);
            if (exists (source)) {
                copy_tree (File.new_for_path (source), staging.get_child ("config").get_child (item));
                pieces += ("config/" + item);
            }
        }
        // The settings of the browser. Where a key is unset here, the old value applies.
        var keyfile = Path.build_filename (old_config, "glib-2.0", "settings", "keyfile");
        if (exists (keyfile) && !exists (Path.build_filename (config_dir, "glib-2.0", "settings", "keyfile"))) {
            copy_tree (File.new_for_path (keyfile), staging.get_child ("config").get_child ("glib-2.0").get_child ("settings").get_child ("keyfile"));
            pieces += ("config/glib-2.0/settings/keyfile");
        }
        // The web apps: their profiles carry the old ID in their name, which step two changes
        foreach (var name in names_with_prefix (old_data, Opts.old_id + ".WebApp_")) {
            copy_tree (File.new_for_path (Path.build_filename (old_data, name)), staging.get_child ("data").get_child (name));
            pieces += ("data/" + name);
        }
        foreach (var name in names_with_prefix (old_config, Opts.old_id + ".WebApp_")) {
            copy_tree (File.new_for_path (Path.build_filename (old_config, name)), staging.get_child ("config").get_child (name));
            pieces += ("config/" + name);
        }

        foreach (var piece in pieces) {
            var base_dir = piece.has_prefix ("data/") ? data_dir : config_dir;
            var relative = piece.substring (piece.index_of_char ('/') + 1);
            var target = File.new_for_path (Path.build_filename (base_dir, relative));
            if (target.query_exists ()) {
                // Whatever is there is not the old app's profile (a fresh start made it): keep it as a backup
                var backup = File.new_for_path (target.get_path () + ".before-migration");
                remove_tree (backup);
                target.move (backup, FileCopyFlags.NONE);
            }
            DirUtils.create_with_parents (Path.get_dirname (target.get_path ()), 0700);
            staging.get_child (piece.has_prefix ("data/") ? "data" : "config").get_child (relative).move (target, FileCopyFlags.NONE);
        }
        write_marker (marker, "copied from " + Opts.old_root);
        log ("copied %d pieces from %s".printf (pieces.length, Opts.old_root));
    } catch (Error e) {
        warning ("Could not bring the data of %s across: %s", Opts.old_id, e.message);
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
                log ("%s is already there; leaving %s".printf (to, from));
                continue;
            }
            if (FileUtils.rename (from, to) != 0) {
                warning ("Could not rename %s", from);
                continue;
            }
            log ("renamed %s".printf (name));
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
        FileUtils.set_contents (to, text.replace (Opts.old_id, Opts.new_id));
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
    rename_web_apps (data_dir, config_dir, cache_dir);
    return 0;
}
