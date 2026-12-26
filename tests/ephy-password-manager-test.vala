/*
 *  This file is part of Epiphany. GPL-3.0-or-later.
 */

/* Keyring operations that overlap must neither hang the application nor be lost. Runs against a throwaway
 * file keyring, the backend sandboxed applications get; the real keyring is never touched. */

private const string ORIGIN = "https://queue.example";

private void save (Ephy.PasswordManager manager, string username, string password) {
    manager.save (ORIGIN, ORIGIN, username, username, password, "user", "pass", true);
}

private GLib.List<Ephy.PasswordRecord> logins (Ephy.PasswordManager manager, string? origin = ORIGIN) {
    var records = new GLib.List<Ephy.PasswordRecord> ();
    bool done = false;

    manager.query (null, origin, null, null, null, null, false, null, (object, result) => {
        try {
            records = manager.query_finish (result);
        } catch (Error e) {
            assert_no_error (e);
        }
        done = true;
    });
    while (!done)
        MainContext.default ().iteration (true);

    return (owned) records;
}

private void clear (Ephy.PasswordManager manager) {
    manager.forget_all ();
    while (logins (manager).length () != 0)
        MainContext.default ().iteration (false);
}

/* Each test gets a manager and an empty keyring, and leaves none of its logins behind */
private Ephy.PasswordManager manager;
private string csv;

private void set_up (void* fixture) {
    manager = new Ephy.PasswordManager ();
    clear (manager);
}

private void tear_down (void* fixture) {
    clear (manager);
    manager = null;
}

private void test_search_during_write (void* fixture) {
    save (manager, "alice", "one");
    save (manager, "bob", "two");
    save (manager, "carol", "three");
    /* Asked for while the writes are under way, and sees them all */
    assert_cmpuint (logins (manager).length (), CompareOperator.EQ, 3);
}

private void test_parallel_clears (void* fixture) {
    save (manager, "alice", "one");
    save (manager, "alice", "two");
    save (manager, "alice", "three");
    var records = logins (manager);
    assert_cmpuint (records.length (), CompareOperator.EQ, 3);

    manager.deduplicate_records ((owned) records);
    assert_cmpuint (logins (manager).length (), CompareOperator.EQ, 1);
}

private void test_update (void* fixture) {
    save (manager, "alice", "one");
    manager.save_login (ORIGIN, ORIGIN, "alice", "two", "user", "pass");
    var records = logins (manager);
    assert_cmpuint (records.length (), CompareOperator.EQ, 1);
    assert_cmpstr (records.data.password, CompareOperator.EQ, "two");
}

private void test_autofill_write (void* fixture) {
    /* Both use the same keyring file */
    Ephy.autofill_storage_set (Ephy.AutofillField.FIRSTNAME, "Alice", null, null);
    save (manager, "alice", "one");
    Ephy.autofill_storage_set (Ephy.AutofillField.LASTNAME, "Liddell", null, null);
    assert_cmpuint (logins (manager).length (), CompareOperator.EQ, 1);
}

private void test_csv_import (void* fixture) {
    try {
        FileUtils.set_contents (csv, "name,url,username,password\n" +
                                "a," + ORIGIN + ",alice,one\n" +
                                "b," + ORIGIN + ",bob,two\n" +
                                "c," + ORIGIN + ",carol,three\n");
        Ephy.password_import_from_csv (manager, csv);
        assert_cmpuint (logins (manager).length (), CompareOperator.EQ, 3);
        /* Again: the logins are saved already */
        Ephy.password_import_from_csv (manager, csv);
        assert_cmpuint (logins (manager).length (), CompareOperator.EQ, 3);
    } catch (Error e) {
        assert_no_error (e);
    }
}

/* Quitting straight after a change keeps it */
private void test_flush (void* fixture) {
    save (manager, "alice", "one");
    save (manager, "bob", "two");
    manager.save_login (ORIGIN, ORIGIN, "carol", "three", "user", "pass");
    manager.save (ORIGIN, ORIGIN, "bob", "bob", "four", "user", "pass", false);
    Ephy.secret_queue_flush ();

    /* Read by libsecret alone, so that nothing of the queue's finishes the writes */
    var attributes = new HashTable<string, string> (str_hash, str_equal);
    attributes.insert (Ephy.PasswordManager.ATTRIBUTE_ORIGIN, ORIGIN);
    try {
        var items = Secret.password_searchv_sync (Ephy.PasswordManager.get_password_schema (), attributes,
                                                  Secret.SearchFlags.ALL | Secret.SearchFlags.LOAD_SECRETS, null);
        assert_cmpuint (items.length (), CompareOperator.EQ, 3);
    } catch (Error e) {
        assert_no_error (e);
    }
}

int main (string[] args) {
    string? directory = null;
    try {
        directory = DirUtils.make_tmp ("ephy-password-manager-XXXXXX");
    } catch (FileError e) {
        assert_no_error (e);
    }
    csv = Path.build_filename (directory, "import.csv");

    Environment.set_variable ("GSETTINGS_BACKEND", "memory", true);
    /* Before anything can reach libsecret */
    Environment.set_variable ("SECRET_BACKEND", "file", true);
    Environment.set_variable ("SECRET_FILE_TEST_PATH", Path.build_filename (directory, "keyring"), true);
    Environment.set_variable ("SECRET_FILE_TEST_PASSWORD", "test", true);
    Environment.set_variable ("XDG_DATA_HOME", directory, true);

    Test.init (ref args);
    Log.set_always_fatal (LogLevelFlags.LEVEL_CRITICAL | LogLevelFlags.LEVEL_ERROR);
    Ephy.debug_init ();
    /* Not a "testing" profile: those save to the session collection, which the file keyring does not have */
    try {
        if (!Ephy.file_helpers_init (Path.build_filename (directory, "profile"), Ephy.FileHelpersFlags.ENSURE_EXISTS))
            return 1;
    } catch (Error e) {
        return 1;
    }

    /* A deadlock stops the main loop, so the watchdog is a signal */
    Posix.alarm (60);

    var suite = new TestSuite ("password-manager");
    Fixtures.add (suite, "search-during-write", set_up, test_search_during_write, tear_down);
    Fixtures.add (suite, "parallel-clears", set_up, test_parallel_clears, tear_down);
    Fixtures.add (suite, "update", set_up, test_update, tear_down);
    Fixtures.add (suite, "autofill-write", set_up, test_autofill_write, tear_down);
    Fixtures.add (suite, "csv-import", set_up, test_csv_import, tear_down);
    Fixtures.add (suite, "flush", set_up, test_flush, tear_down);
    TestSuite.get_root ().add_suite ((owned) suite);

    int result = Test.run ();

    Ephy.file_helpers_shutdown ();
    try {
        Ephy.file_delete_dir_recursively (directory);
    } catch (Error e) {
    }

    return result;
}
