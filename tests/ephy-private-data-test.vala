/*
 *  This file is part of Epiphany. GPL-3.0-or-later.
 */

/* What private windows are allowed to keep, and what must be on disk once the browser has quit. Everything is
 * made up and lives in a throwaway profile and file keyring; the real keyring is never touched. */

private void test_private_permissions () {
    unowned Ephy.PermissionsManager manager = Ephy.EmbedShell.get_default ().get_permissions_manager ();
    string filename = Path.build_filename (Ephy.profile_dir (), "permissions.ini");
    string origin = "https://private.example";

    manager.set_permission (Ephy.PermissionType.ACCESS_WEBCAM, origin, Ephy.Permission.PERMIT);
    manager.set_permission (Ephy.PermissionType.ACCESS_LOCATION, origin, Ephy.Permission.DENY);
    manager.set_permission (Ephy.PermissionType.SHOW_NOTIFICATIONS, origin, Ephy.Permission.PERMIT);

    /* The private session remembers its choices, and the profile's still apply to it */
    assert_cmpint ((int) manager.get_permission (Ephy.PermissionType.ACCESS_WEBCAM, origin), CompareOperator.EQ, (int) Ephy.Permission.PERMIT);
    assert_cmpint ((int) manager.get_permission (Ephy.PermissionType.ACCESS_LOCATION, origin), CompareOperator.EQ, (int) Ephy.Permission.DENY);
    assert_cmpint ((int) manager.get_permission (Ephy.PermissionType.SHOW_NOTIFICATIONS, origin), CompareOperator.EQ, (int) Ephy.Permission.PERMIT);
    assert_cmpint ((int) manager.get_permission (Ephy.PermissionType.ACCESS_MICROPHONE, origin), CompareOperator.EQ, (int) Ephy.Permission.UNDECIDED);
    assert_cmpint ((int) manager.get_permission (Ephy.PermissionType.ACCESS_WEBCAM, "https://saved.example"), CompareOperator.EQ, (int) Ephy.Permission.PERMIT);

    string contents = "";
    try {
        FileUtils.get_contents (filename, out contents);
    } catch (FileError e) {
        assert_no_error (e);
    }
    assert_false (contents.contains ("private.example"));
}

private string? lookup (string key) {
    var schema = new Secret.Schema ("org.epiphany.autofill", Secret.SchemaFlags.NONE,
                                    "key", Secret.SchemaAttributeType.STRING);

    try {
        return Secret.password_lookup_sync (schema, null, "key", key);
    } catch (Error e) {
        assert_no_error (e);
        return null;
    }
}

private void test_autofill_flush () {
    Ephy.autofill_storage_set (Ephy.AutofillField.FIRSTNAME, "Ada", null, null);
    Ephy.autofill_storage_set (Ephy.AutofillField.LASTNAME, "Love", null, null);
    Ephy.autofill_storage_set (Ephy.AutofillField.LASTNAME, "Lovelace", null, null);
    Ephy.autofill_storage_set (Ephy.AutofillField.CITY, "London", null, null);

    /* The application quits now */
    Ephy.secret_queue_flush ();

    assert_cmpstr (lookup ("firstname"), CompareOperator.EQ, "Ada");
    assert_cmpstr (lookup ("lastname"), CompareOperator.EQ, "Lovelace");
    assert_cmpstr (lookup ("city"), CompareOperator.EQ, "London");
}

int main (string[] args) {
    string directory = "";
    try {
        directory = DirUtils.make_tmp ("ephy-private-data-XXXXXX");
    } catch (FileError e) {
        assert_no_error (e);
    }
    string profile = Path.build_filename (directory, "profile");

    Environment.set_variable ("GSETTINGS_BACKEND", "memory", true);
    /* Before anything can reach libsecret */
    Environment.set_variable ("SECRET_BACKEND", "file", true);
    Environment.set_variable ("SECRET_FILE_TEST_PATH", Path.build_filename (directory, "keyring"), true);
    Environment.set_variable ("SECRET_FILE_TEST_PASSWORD", "test", true);
    Environment.set_variable ("XDG_DATA_HOME", directory, true);
    Environment.set_variable ("XDG_CONFIG_HOME", directory, true);
    Environment.set_variable ("XDG_CACHE_HOME", directory, true);

    TestBus.up ();
    unowned string[] argv = args;
    Gtk.test_init (ref argv);
    Log.set_always_fatal (LogLevelFlags.LEVEL_CRITICAL | LogLevelFlags.LEVEL_ERROR);
    Ephy.debug_init ();
    try {
        if (!Ephy.file_helpers_init (profile, Ephy.FileHelpersFlags.ENSURE_EXISTS))
            return 1;
        /* A choice made earlier in an ordinary window */
        FileUtils.set_contents (Path.build_filename (profile, "permissions.ini"),
                                "[com/oculusdesktop/web/permissions/https/saved.example/0]\n" +
                                "video-device-permission='allow'\n");
    } catch (Error e) {
        return 1;
    }
    Ephy.Shell._create_instance (Ephy.EmbedShellMode.INCOGNITO);

    Test.add_func ("/private/permissions", test_private_permissions);
    Test.add_func ("/autofill/flush", test_autofill_flush);
    int result = Test.run ();

    Ephy.file_helpers_shutdown ();
    try {
        Ephy.file_delete_dir_recursively (directory);
    } catch (Error e) {
    }

    TestBus.down ();

    TestC.fflush (null);
    TestC.flush_coverage ();
    TestC.exit_now (result);
    return result;
}
