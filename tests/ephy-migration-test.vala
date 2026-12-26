/*
 *  Copyright © 2012 Igalia S.L.
 *
 *  This file is part of Epiphany. GPL-3.0-or-later.
 */

private string create_test_profile_dir () {
    string? tmpdir = null;

    try {
        tmpdir = DirUtils.make_tmp ("ephy-migration-test-XXXXXX");
    } catch (FileError e) {
        assert_no_error (e);
    }

    return tmpdir;
}

private void delete_test_profile_dir (string tmpdir) {
    bool ret = false;

    try {
        ret = Ephy.file_delete_dir_recursively (tmpdir);
    } catch (Error e) {
        assert_no_error (e);
    }
    assert_true (ret);
}

/* Each test gets an empty profile */
private string tmpdir;

private void set_up (void* fixture) {
    tmpdir = create_test_profile_dir ();
}

private void tear_down (void* fixture) {
    delete_test_profile_dir (tmpdir);
}

private void test_do_migration_simple (void* fixture) {
    assert_true (Ephy.profile_utils_do_migration (tmpdir, -1, true));
}

private void test_do_migration_invalid (void* fixture) {
    assert_false (Ephy.profile_utils_do_migration (tmpdir, Defines.EPHY_PROFILE_MIGRATION_VERSION + 1, true));
}

private void test_do_migration_session_state_backup (void* fixture) {
    string backup_file = Path.build_filename (tmpdir, "session_state.xml~");

    try {
        FileUtils.set_contents (backup_file, "dummy session backup");
    } catch (FileError e) {
    }
    assert_true (FileUtils.test (backup_file, FileTest.EXISTS));

    assert_true (Ephy.profile_utils_set_migration_version_for_profile_dir (40, tmpdir));

    assert_true (Ephy.profile_utils_do_migration (tmpdir, -1, true));
    assert_false (FileUtils.test (backup_file, FileTest.EXISTS));
    assert_cmpint (Ephy.profile_utils_get_migration_version_for_profile_dir (tmpdir), CompareOperator.EQ,
                   Defines.EPHY_PROFILE_MIGRATION_VERSION);
}

int main (string[] args) {
    TestBus.up ();
    unowned string[] argv = args;
    Gtk.test_init (ref argv);

    Ephy.debug_init ();

    try {
        if (!Ephy.file_helpers_init (null, Ephy.FileHelpersFlags.TESTING_MODE | Ephy.FileHelpersFlags.ENSURE_EXISTS)) {
            debug ("Something wrong happened with ephy_file_helpers_init()");
            return -1;
        }
    } catch (Error e) {
        debug ("Something wrong happened with ephy_file_helpers_init()");
        return -1;
    }


    var suite = new TestSuite ("migration");
    Fixtures.add (suite, "do_migration_simple", set_up, test_do_migration_simple, tear_down);
    Fixtures.add (suite, "do_migration_session_state_backup", set_up, test_do_migration_session_state_backup, tear_down);
    Fixtures.add (suite, "do_migration_invalid", set_up, test_do_migration_invalid, tear_down);
    TestSuite.get_root ().add_suite ((owned) suite);

    int ret = Test.run ();

    Ephy.file_helpers_shutdown ();
    TestBus.down ();

    return ret;
}
