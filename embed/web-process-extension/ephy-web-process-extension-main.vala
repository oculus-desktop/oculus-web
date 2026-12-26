/*
 *  Copyright © 2012 Igalia S.L.
 *
 *  This file is part of Epiphany. GPL-3.0-or-later.
 */

[CCode (has_target = false)]
private delegate void ExitFunc ();

/* In a module, atexit() handlers run when the module is torn down */
[CCode (cname = "atexit", cheader_filename = "stdlib.h")]
private extern int c_atexit (ExitFunc function);

private static Ephy.WebProcessExtension? main_extension = null;

private void web_process_extension_shutdown () {
    main_extension = null;
    Ephy.settings_shutdown ();
    Ephy.file_helpers_shutdown ();
}

/* The entry point WebKit looks up in the module */
[CCode (cname = "webkit_web_process_extension_initialize_with_user_data")]
public void web_process_extension_initialize (WebKit.WebProcessExtension webkit_extension, GLib.Variant user_data) {
    unowned string guid;
    unowned string? profile_dir;
    bool should_remember_passwords;
    uint passkey_features;

    Ephy.debug_set_fatal_criticals ();

    user_data.get ("(&sm&sbu)", out guid, out profile_dir, out should_remember_passwords, out passkey_features);

    try {
        Ephy.file_helpers_init (profile_dir, 0);
    } catch (GLib.Error e) {
        C.warning ("Failed to initialize file helpers: %s", e.message);
    }

    Ephy.debug_init ();

    Ephy.settings_set_is_web_process_extension ();

    if (main_extension == null) {
        main_extension = new Ephy.WebProcessExtension ();
        c_atexit (web_process_extension_shutdown);
    }

    main_extension.initialize (webkit_extension, guid, should_remember_passwords, passkey_features);
}
