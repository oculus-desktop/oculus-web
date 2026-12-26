/*
 *  Copyright © 2012 Igalia S.L.
 *
 *  This file is part of Epiphany. GPL-3.0-or-later.
 */

private void init_private_profile () {
    try {
        Ephy.file_helpers_init (null, Ephy.FileHelpersFlags.PRIVATE_PROFILE);
    } catch (Error e) {
    }
}

/* A private profile for each test that needs one */
private void set_up_profile (void* fixture) {
    init_private_profile ();
}

private void tear_down_profile (void* fixture) {
    Ephy.file_helpers_shutdown ();
}

private void test_ephy_file_helpers_init () {
    assert_null ((void*) Ephy.profile_dir ());
    bool initialized = false;
    try {
        initialized = Ephy.file_helpers_init (null, Ephy.FileHelpersFlags.PRIVATE_PROFILE);
    } catch (Error e) {
    }
    assert_true (initialized);

    string? tmp_dir = Ephy.file_tmp_dir ();
    string? profile_dir = Ephy.profile_dir ();

    assert_nonnull ((void*) tmp_dir);
    assert_nonnull ((void*) profile_dir);

    /* Should always exist after ephy_file_tmp_dir(). */
    assert_true (FileUtils.test (tmp_dir, FileTest.EXISTS));
    assert_false (FileUtils.test (profile_dir, FileTest.EXISTS));

    Ephy.file_helpers_shutdown ();

    /* Private profiles have their profile_dir inside tmp_dir. */
    assert_false (FileUtils.test (tmp_dir, FileTest.EXISTS));
    assert_false (FileUtils.test (profile_dir, FileTest.EXISTS));
}

private struct DownloadsDirTest {
    unowned string key_value;
    unowned string? expected;
    int user_dir;
    bool in_sandbox;
}

private const DownloadsDirTest[] DOWNLOADS_TESTS = {
    { "Desktop", null, UserDirectory.DESKTOP, false },

    { "Downloads", null, UserDirectory.DOWNLOAD, true },
    { "invalid-keyword", null, UserDirectory.DOWNLOAD, true },

    { "/tmp/Downloads", "/tmp/Downloads", -1, true }
};

private void test_ephy_file_get_downloads_dir (void* fixture) {
    bool in_sandbox = Xdp.Portal.running_under_sandbox ();


    for (int i = 0; i < DOWNLOADS_TESTS.length; i++) {
        unowned DownloadsDirTest test = DOWNLOADS_TESTS[i];
        unowned string? expected_dir;

        if (in_sandbox && !test.in_sandbox)
            continue;

        if (test.expected != null)
            expected_dir = test.expected;
        else
            expected_dir = Environment.get_user_special_dir ((UserDirectory) test.user_dir);

        Test.message ("DOWNLOADS: key_value: %s; expected: %s;", test.key_value, expected_dir);

        Ephy.settings_get (Prefs.EPHY_PREFS_STATE_SCHEMA).set_string (Prefs.EPHY_PREFS_STATE_DOWNLOAD_DIR,
                                                                      test.key_value);

        string downloads_dir = Ephy.file_get_downloads_dir ();
        assert_cmpstr (downloads_dir, CompareOperator.EQ, expected_dir);
    }
}

private struct DirTest {
    unowned string dir;
    bool exists;
    bool can_create;
    bool can_delete;
}

private const DirTest[] DIR_TESTS = {
    { "/tmp/ephy-test-dir", false, true, true },
    /* Below a device and below procfs: nobody can create these, not even root, which CI runs as */
    { "/dev/null/ephy-test-dir", false, false, false },
    { "/proc/ephy-test-dir", false, false, false }
};

private void test_ephy_file_create_delete_dir (void* fixture) {
    for (int i = 0; i < DIR_TESTS.length; i++) {
        unowned DirTest test = DIR_TESTS[i];

        Test.message ("DIR: testing for %s", test.dir);

        assert_true (FileUtils.test (test.dir, FileTest.EXISTS) == test.exists);

        bool ensured = false;
        try {
            ensured = Ephy.ensure_dir_exists (test.dir);
        } catch (Error e) {
        }
        assert_true (ensured == (test.exists || test.can_create));
        assert_true (FileUtils.test (test.dir, FileTest.EXISTS) == (test.exists || test.can_create));

        bool deleted = false;
        try {
            deleted = Ephy.file_delete_dir_recursively (test.dir);
        } catch (Error e) {
        }
        assert_true (deleted == test.can_delete);

        if (test.exists)
            assert_true (FileUtils.test (test.dir, FileTest.EXISTS) != test.can_delete);
    }
}

private void test_ephy_file_desktop_dir (void* fixture) {
    string desktop_dir = Ephy.file_desktop_dir ();
    unowned string? xdg_desktop = Environment.get_user_special_dir (UserDirectory.DESKTOP);
    assert_cmpstr (desktop_dir, CompareOperator.EQ, xdg_desktop);
}

private void delete_uri (string? uri) {
    assert_nonnull ((void*) uri);

    File file = File.new_for_uri (uri);
    bool deleted = false;
    try {
        deleted = file.delete ();
    } catch (Error e) {
    }
    assert_true (deleted);
}

private void write_test_file (string path) {
    bool written = false;
    try {
        written = FileUtils.set_contents (path, "test");
    } catch (FileError e) {
    }
    assert_true (written);
}

private string? to_uri (string path) {
    try {
        return Filename.to_uri (path);
    } catch (ConvertError e) {
        return null;
    }
}

private void test_ephy_file_create_delete_tmp (void* fixture) {
    /* Fails because filename has no "XXXXXX" keyword. */
    string? tmp_file = Ephy.file_tmp_filename ("test-ephy", null);
    string tmp_path = Path.build_filename (Ephy.file_tmp_dir (), "test-ephy");

    assert_null ((void*) tmp_file);
    assert_false (FileUtils.test (tmp_path, FileTest.EXISTS));

    /* Simple creation. */
    tmp_file = Ephy.file_tmp_filename ("test-ephy-XXXXXX", null);
    tmp_path = Path.build_filename (Ephy.file_tmp_dir (), tmp_file);

    Test.message ("TMP: %s", tmp_path);
    assert_false (FileUtils.test (tmp_path, FileTest.EXISTS));
    write_test_file (tmp_path);
    assert_true (FileUtils.test (tmp_path, FileTest.EXISTS));

    delete_uri (to_uri (tmp_path));

    assert_false (FileUtils.test (tmp_path, FileTest.EXISTS));

    /* Creation with suffix. */
    tmp_file = Ephy.file_tmp_filename ("test-ephy-XXXXXX", "test-ext");
    tmp_path = Path.build_filename (Ephy.file_tmp_dir (), tmp_file);

    assert_false (FileUtils.test (tmp_path, FileTest.EXISTS));
    write_test_file (tmp_path);
    assert_true (FileUtils.test (tmp_path, FileTest.EXISTS));

    string tmp_path_prefix = Path.build_filename (Ephy.file_tmp_dir (), "test-ephy-");

    Test.message ("TMP: %s", tmp_path);
    assert_true (tmp_path.has_suffix ("test-ext"));
    assert_true (tmp_path.has_prefix (tmp_path_prefix));

    delete_uri (to_uri (tmp_path));

    assert_false (FileUtils.test (tmp_file, FileTest.EXISTS));
}

private struct SanitizeFilenameTest {
    unowned string? filename;
    unowned string expected;
}

private const SanitizeFilenameTest[] SANITIZE_FILENAME_TESTS = {
    { "Normal Filename", "Normal Filename" },
    { "filename/with/slashes", "filename_with_slashes" },
    { "../", ".._" },
    { "./", "._" },
    { "./..", "._.." },
    { "../.", ".._." },
    { "/.", "_." },
    { "/..", "_.." },
    { "/", "_" },
    { "//", "__" },
    { "///", "___" },
    { "..", "Unnamed Download" },
    { ".", "Unnamed Download" },
    { "", "Unnamed Download" },
    { null, "Unnamed Download" }
};

private void test_ephy_sanitize_filename (void* fixture) {
    for (int i = 0; i < SANITIZE_FILENAME_TESTS.length; i++) {
        unowned SanitizeFilenameTest test = SANITIZE_FILENAME_TESTS[i];
        Test.message ("SANITIZE FILENAME: testing for %s", test.filename);

        assert_cmpstr (Ephy.sanitize_filename (test.filename), CompareOperator.EQ, test.expected);
    }

    /* A long name is shortened, keeping its extension and whole characters */
    string long_name = Ephy.sanitize_filename (string.nfill (300, 'a') + ".tar.gz");
    assert_cmpstr (long_name, CompareOperator.EQ, string.nfill (232, 'a') + ".tar.gz");

    long_name = Ephy.sanitize_filename (string.nfill (234, 'a') + "ééé.pdf");
    assert_true (long_name.validate ());
    assert_cmpstr (long_name, CompareOperator.EQ, string.nfill (234, 'a') + ".pdf");

    long_name = Ephy.sanitize_filename ("a." + string.nfill (300, 'b'));
    assert_cmpint (long_name.length, CompareOperator.EQ, 239);
}

int main (string[] args) {
    /* This should affect only this test, we use it so we can test for
     * default directory changes. */
    Environment.set_variable ("GSETTINGS_BACKEND", "memory", true);
    /* Set our custom user-dirs.dirs, to control the output of
     * g_get_user_special_dir. The values there are the ones we should
     * check for in the test. */
    Environment.set_variable ("XDG_CONFIG_HOME", Config.SOURCE_ROOT + "/tests/data/", true);

    unowned string[] argv = args;
    Gtk.test_init (ref argv);

    Ephy.debug_init ();

    Test.add_func ("/lib/ephy-file-helpers/init", test_ephy_file_helpers_init);

    var suite = new TestSuite ("file-helpers-profile");
    if (!Xdp.Portal.running_under_sandbox ()) {
        Fixtures.add (suite, "create_delete_dir", set_up_profile, test_ephy_file_create_delete_dir,
                      tear_down_profile);
    }


    Fixtures.add (suite, "get_downloads_dir", set_up_profile, test_ephy_file_get_downloads_dir, tear_down_profile);
    Fixtures.add (suite, "desktop_dir", set_up_profile, test_ephy_file_desktop_dir, tear_down_profile);
    Fixtures.add (suite, "create_delete_tmp", set_up_profile, test_ephy_file_create_delete_tmp, tear_down_profile);
    Fixtures.add (suite, "sanitize_filename", set_up_profile, test_ephy_sanitize_filename, tear_down_profile);
    TestSuite.get_root ().add_suite ((owned) suite);

    return Test.run ();
}
