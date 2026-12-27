/*
 *  This file is part of Oculus Web. GPL-3.0-or-later.
 */

/* Keeping the saved passwords and Mauborgne the same: the real password manager on a throwaway keyring file, and
 * stand-ins for Mauborgne and the keyring's sync service on a private bus. */

private Ephy.PasswordManager manager;
private FakeMauborgne mauborgne;
private FakeCloudSync service;
private Ephy.CloudSync cloud;
private Ephy.MauborgneSync? engine;
private string directory;
private string state;

private GenericArray<Ephy.PasswordRecord> records () {
    var found = new GenericArray<Ephy.PasswordRecord> ();
    bool done = false;
    manager.query (null, null, null, null, null, null, false, null, (object, result) => {
        try {
            var list = manager.query_finish (result);
            foreach (unowned Ephy.PasswordRecord record in list)
                found.add (record);
        } catch (Error e) {
            assert_no_error (e);
        }
        done = true;
    });
    fake_wait (() => done, "the saved passwords");
    return found;
}

private Ephy.PasswordRecord? record_of (string? username) {
    var all = records ();
    foreach (unowned Ephy.PasswordRecord record in all.data) {
        if (record.username == username)
            return record;
    }
    return null;
}

private string? password_of (string? username) {
    var record = record_of (username);
    return record == null ? null : record.password;
}

private void save (string username, string password, string origin = "https://example.com") {
    manager.save_login (origin, origin, username, password, "user", "pass");
    fake_wait (() => password_of (username) == password, "the password to be saved");
}

private void start (string? path) {
    engine = new Ephy.MauborgneSync (manager, cloud, path);
    engine.retry_ms = 200;
    engine.start.begin ();
}

private void restart () {
    engine.stop ();
    start (state);
}

/* Until nothing more is under way */
private void settle () {
    fake_spin (300);
    fake_wait (() => engine.idle, "syncing to end");
    fake_spin (200);
    fake_wait (() => engine.idle, "syncing to end");
}

/* Sync is on, and Mauborgne has been read once */
private void turn_on () {
    service.on = true;
    service.change (true);
    fake_wait (() => mauborgne.asked ("ListAll") > 0, "the first merge");
    settle ();
}

private void set_up (void* fixture) {
    manager = new Ephy.PasswordManager ();
    manager.forget_all ();
    fake_wait (() => records ().length == 0, "an empty keyring");
    FileUtils.remove (state);

    mauborgne = new FakeMauborgne ();
    mauborgne.up ();
    service = new FakeCloudSync ();
    service.up ();
    cloud = new Ephy.CloudSync ();
    cloud.start.begin ();
    fake_wait (() => cloud.available, "the sync service");
    start (state);
    fake_spin (100);
}

private void tear_down (void* fixture) {
    if (engine != null)
        engine.stop ();
    engine = null;
    cloud.stop ();
    service.down ();
    mauborgne.down ();
    manager.forget_all ();
    fake_wait (() => records ().length == 0, "an empty keyring");
    manager = null;
}

private void test_off (void* fixture) {
    save ("alice", "one");
    settle ();
    assert_cmpuint (mauborgne.calls.length, CompareOperator.EQ, 0);
    assert_false (FileUtils.test (state, FileTest.EXISTS));
}

private void test_first_enable (void* fixture) {
    save ("alice", "one");
    save ("same", "both");
    save ("differs", "here");
    mauborgne.add ("example.com", "same", "both");
    mauborgne.add ("example.com", "differs", "there");
    mauborgne.add ("other.example", "remote", "two");
    mauborgne.add ("A title with no address", "nobody", "three");

    turn_on ();

    /* Saved here goes there, and a conflict is Mauborgne's to ask about */
    assert_cmpstr (mauborgne.password_of ("alice"), CompareOperator.EQ, "one");
    assert_cmpstr (mauborgne.password_of ("differs"), CompareOperator.EQ, "here");
    /* What both had is not sent */
    assert_cmpuint (mauborgne.asked ("Save"), CompareOperator.EQ, 2);
    /* New there is stored for https, without field names */
    var added = record_of ("remote");
    assert_cmpstr (added.password, CompareOperator.EQ, "two");
    assert_cmpstr (added.get_origin (), CompareOperator.EQ, "https://other.example");
    assert_null (added.get_username_field ());
    assert_null (added.get_password_field ());
    assert_null (record_of ("nobody"));
    assert_cmpuint (mauborgne.asked ("GetCloudBackupStatus"), CompareOperator.EQ, 1);
    assert_cmpuint (mauborgne.asked ("RequestAccess"), CompareOperator.EQ, 1);

    /* The state file holds no password */
    string contents = "";
    try {
        FileUtils.get_contents (state, out contents);
    } catch (FileError e) {
        assert_no_error (e);
    }
    foreach (unowned string secret in new string[] { "one", "both", "here", "there", "two" })
        assert_false (contents.contains ("\"" + secret + "\""));

    /* Nothing more to do the next time */
    restart ();
    settle ();
    assert_cmpuint (mauborgne.asked ("Save"), CompareOperator.EQ, 2);
    assert_cmpuint (records ().length, CompareOperator.EQ, 4);
}

private void test_local_changes (void* fixture) {
    turn_on ();
    save ("alice", "one");
    fake_wait (() => mauborgne.password_of ("alice") == "one", "the save");
    /* At least a second later than the merge, as any change a person makes */
    save ("alice", "two");
    fake_wait (() => mauborgne.password_of ("alice") == "two", "the change");
    settle ();
    assert_cmpuint (mauborgne.count (), CompareOperator.EQ, 1);
    assert_cmpstr (password_of ("alice"), CompareOperator.EQ, "two");
}

private void test_changed_there (void* fixture) {
    mauborgne.add ("example.com", "alice", "one");
    turn_on ();

    mauborgne.edit ("alice", "alice", "two");
    fake_wait (() => password_of ("alice") == "two", "the new password");
    settle ();

    mauborgne.edit ("alice", "alicia", "two");
    fake_wait (() => password_of ("alicia") == "two", "the new name");
    settle ();
    assert_null (record_of ("alice"));
    assert_cmpuint (mauborgne.asked ("Save"), CompareOperator.EQ, 0);
}

private void test_gone_there (void* fixture) {
    mauborgne.add ("example.com", "alice", "one");
    mauborgne.add ("example.com", "bob", "two");
    turn_on ();

    mauborgne.remove ("alice");
    fake_wait (() => record_of ("alice") == null, "the login to go");
    settle ();
    assert_cmpstr (password_of ("bob"), CompareOperator.EQ, "two");
    assert_cmpuint (mauborgne.asked ("Save"), CompareOperator.EQ, 0);

    /* A Mauborgne that answers with nothing at all may have been reset */
    mauborgne.clear ();
    mauborgne.notify_change ();
    settle ();
    assert_cmpstr (password_of ("bob"), CompareOperator.EQ, "two");
}

private void test_deleted_here (void* fixture) {
    mauborgne.add ("example.com", "alice", "one");
    mauborgne.add ("example.com", "bob", "two");
    turn_on ();

    manager.forget (record_of ("alice").id, null, null);
    fake_wait (() => record_of ("alice") == null, "the login to go");
    mauborgne.notify_change ();
    settle ();
    assert_null (record_of ("alice"));
    assert_cmpstr (mauborgne.password_of ("alice"), CompareOperator.EQ, "one");

    /* Turning sync off and on again does not bring it back */
    service.change (false);
    fake_wait (() => !cloud.enabled, "sync to be off");
    service.change (true);
    fake_wait (() => cloud.enabled, "sync to be on");
    settle ();
    assert_null (record_of ("alice"));

    /* Saving it again does */
    save ("alice", "three");
    fake_wait (() => mauborgne.password_of ("alice") == "three", "the save");
    settle ();
    mauborgne.edit ("alice", "alice", "four");
    fake_wait (() => password_of ("alice") == "four", "the new password");
}

/* Mauborgne has no delete, so the old name stays there and must not come back here */
private void test_renamed_here (void* fixture) {
    mauborgne.add ("example.com", "alice", "one");
    turn_on ();
    manager.update_record (record_of ("alice"), "alicia", "one");
    fake_wait (() => mauborgne.password_of ("alicia") == "one", "the new name");
    settle ();
    mauborgne.notify_change ();
    settle ();
    assert_null (record_of ("alice"));
    assert_cmpuint (records ().length, CompareOperator.EQ, 1);
    assert_cmpuint (mauborgne.count (), CompareOperator.EQ, 2);
}

/* A vault that was reset, and has since gained something, must not empty the passwords here */
private void test_gone_in_bulk (void* fixture) {
    mauborgne.add ("example.com", "alice", "one");
    mauborgne.add ("example.com", "bob", "two");
    mauborgne.add ("example.com", "carol", "three");
    turn_on ();

    mauborgne.clear ();
    mauborgne.add ("example.com", "new", "four");
    mauborgne.notify_change ();
    fake_wait (() => password_of ("new") == "four", "the new login");
    settle ();
    assert_cmpuint (records ().length, CompareOperator.EQ, 4);
    /* Nor are they sent back unasked */
    assert_cmpuint (mauborgne.count (), CompareOperator.EQ, 1);
    assert_cmpuint (mauborgne.asked ("Save"), CompareOperator.EQ, 0);

    /* Restored: linked again, and a change there arrives */
    mauborgne.add ("example.com", "alice", "one");
    mauborgne.add ("example.com", "bob", "changed");
    mauborgne.notify_change ();
    settle ();
    assert_cmpuint (records ().length, CompareOperator.EQ, 4);
    mauborgne.edit ("alice", "alice", "five");
    fake_wait (() => password_of ("alice") == "five", "the change");
    settle ();
    /* What differed was Mauborgne's to ask about */
    assert_cmpstr (mauborgne.password_of ("bob"), CompareOperator.EQ, "two");
}

private void test_locked (void* fixture) {
    turn_on ();
    mauborgne.fail ("Save", new FakeMauborgneError.LOCKED ("x"));
    save ("alice", "one");
    settle ();
    fake_spin (700);
    save ("bob", "two");
    settle ();
    /* Neither retried nor asked again for the next save */
    assert_cmpuint (mauborgne.asked ("Save"), CompareOperator.EQ, 1);

    mauborgne.notify_change ();
    fake_wait (() => mauborgne.password_of ("alice") == "one" && mauborgne.password_of ("bob") == "two",
               "the queued saves");
}

/* It exits when idle: the next one is asked again before anything is saved to it */
private void test_exited (void* fixture) {
    turn_on ();
    mauborgne.down ();
    fake_spin (300);
    mauborgne.up ();
    settle ();
    save ("alice", "one");
    fake_wait (() => mauborgne.password_of ("alice") == "one", "the save");
    assert_cmpuint (mauborgne.asked ("GetCloudBackupStatus"), CompareOperator.EQ, 2);
    assert_cmpuint (mauborgne.asked ("RequestAccess"), CompareOperator.EQ, 2);
}

private void test_busy (void* fixture) {
    turn_on ();
    mauborgne.fail ("Save", new FakeMauborgneError.BUSY ("x"), 2);
    save ("alice", "one");
    fake_wait (() => mauborgne.password_of ("alice") == "one", "the retried save");
    assert_cmpuint (mauborgne.asked ("Save"), CompareOperator.EQ, 3);
}

private void test_unsent_is_kept (void* fixture) {
    mauborgne.add ("example.com", "alice", "one");
    turn_on ();
    /* Locked, say, until after the next start */
    mauborgne.fail ("Save", new FakeMauborgneError.UNAVAILABLE ("x"), 100);
    save ("alice", "two");
    fake_wait (() => mauborgne.asked ("Save") > 0, "the save to be tried");
    engine.stop ();
    mauborgne.fail ("Save", new FakeMauborgneError.UNAVAILABLE ("x"), 0);
    start (state);
    fake_wait (() => mauborgne.password_of ("alice") == "two", "the save after all");
    assert_cmpstr (password_of ("alice"), CompareOperator.EQ, "two");
}

private void test_denied (void* fixture) {
    mauborgne.add ("example.com", "alice", "one");
    turn_on ();
    mauborgne.fail ("Save", new FakeMauborgneError.DENIED ("x"));
    save ("alice", "two");
    settle ();
    fake_spin (600);
    assert_cmpuint (mauborgne.asked ("Save"), CompareOperator.EQ, 1);

    /* Nothing more this session */
    save ("bob", "new");
    settle ();
    assert_cmpuint (mauborgne.asked ("Save"), CompareOperator.EQ, 1);

    /* The next one sends the rest, and neither sends nor undoes what was refused */
    restart ();
    fake_wait (() => mauborgne.password_of ("bob") == "new", "the other save");
    settle ();
    assert_cmpuint (mauborgne.asked ("Save"), CompareOperator.EQ, 2);
    assert_cmpstr (password_of ("alice"), CompareOperator.EQ, "two");
    assert_cmpstr (mauborgne.password_of ("alice"), CompareOperator.EQ, "one");

    /* Another change is asked about anew */
    save ("alice", "three");
    fake_wait (() => mauborgne.password_of ("alice") == "three", "the new change");
}

private void test_access_denied (void* fixture) {
    mauborgne.fail ("RequestAccess", new FakeMauborgneError.DENIED ("x"));
    service.change (true);
    fake_wait (() => mauborgne.asked ("RequestAccess") == 1, "the request");
    save ("alice", "one");
    settle ();
    fake_spin (500);
    assert_cmpuint (mauborgne.asked ("RequestAccess"), CompareOperator.EQ, 1);
    assert_cmpuint (mauborgne.asked ("ListAll"), CompareOperator.EQ, 0);
    assert_cmpuint (mauborgne.asked ("Save"), CompareOperator.EQ, 0);
}

private void test_invalid (void* fixture) {
    turn_on ();
    mauborgne.fail ("Save", new FakeMauborgneError.INVALID ("x"));
    save ("alice", "one");
    settle ();
    save ("bob", "two");
    fake_wait (() => mauborgne.password_of ("bob") == "two", "the other save");
    settle ();
    assert_null (mauborgne.password_of ("alice"));
    assert_cmpuint (mauborgne.asked ("Save"), CompareOperator.EQ, 2);
}

private void test_not_supported (void* fixture) {
    mauborgne.fail ("RequestAccess", new FakeMauborgneError.NOT_SUPPORTED ("x"));
    service.change (true);
    fake_wait (() => service.changes == 1 && !cloud.enabled, "sync to be turned off");
}

private void test_restarted (void* fixture) {
    mauborgne.add ("example.com", "alice", "one");
    turn_on ();
    mauborgne.down ();
    mauborgne.up ();
    fake_wait (() => mauborgne.asked ("RequestAccess") == 2, "access to be asked for again");
    settle ();
    assert_cmpuint (records ().length, CompareOperator.EQ, 1);
}

private void test_not_installed_yet (void* fixture) {
    mauborgne.down ();
    service.change (true);
    fake_wait (() => cloud.enabled, "sync to be on");
    save ("alice", "one");
    settle ();
    mauborgne.up ();
    fake_wait (() => mauborgne.password_of ("alice") == "one", "the queued save");
}

private void test_two_records_one_login (void* fixture) {
    save ("alice", "one", "https://example.com");
    fake_spin (1100);
    save ("alice", "two", "https://example.com:8443");
    turn_on ();
    /* The one changed last */
    assert_cmpstr (mauborgne.password_of ("alice"), CompareOperator.EQ, "two");
    assert_cmpuint (mauborgne.asked ("Save"), CompareOperator.EQ, 1);
    assert_cmpuint (records ().length, CompareOperator.EQ, 2);
}

private void test_changed_unseen (void* fixture) {
    mauborgne.add ("example.com", "alice", "one");
    turn_on ();
    /* A second merge takes note of when the record was stored */
    mauborgne.notify_change ();
    settle ();
    engine.stop ();
    fake_spin (1100);
    /* As a web app would, with no one here watching */
    save ("alice", "two");
    start (state);
    fake_wait (() => mauborgne.password_of ("alice") == "two", "the change to be noticed");
    assert_cmpstr (password_of ("alice"), CompareOperator.EQ, "two");
}

/* A web app sends what it saves and leaves the merging to the browser */
private void test_web_app (void* fixture) {
    engine.stop ();
    mauborgne.add ("example.com", "remote", "x");
    service.change (true);
    fake_wait (() => cloud.enabled, "sync to be on");
    start (null);
    fake_spin (100);
    mauborgne.fail ("Save", new FakeMauborgneError.BUSY ("x"));
    save ("alice", "one");
    fake_wait (() => mauborgne.password_of ("alice") == "one", "the save");
    settle ();
    assert_cmpuint (mauborgne.asked ("ListAll"), CompareOperator.EQ, 0);
    assert_null (record_of ("remote"));
    assert_false (FileUtils.test (state, FileTest.EXISTS));

    mauborgne.fail ("Save", new FakeMauborgneError.INVALID ("x"));
    save ("bob", "two");
    fake_wait (() => mauborgne.asked ("Save") == 3, "the refused save");
    settle ();
    assert_cmpuint (mauborgne.asked ("Save"), CompareOperator.EQ, 3);
}

private void test_unreadable_state (void* fixture) {
    engine.stop ();
    try {
        FileUtils.set_contents (state, "not json");
        Test.expect_message ("oculus-web", LogLevelFlags.LEVEL_WARNING, "*Could not read*");
        start (state);
        Test.assert_expected_messages ();
        engine.stop ();
        FileUtils.set_contents (state, "[1, {\"remote\": \"gone\"}]");
    } catch (FileError e) {
        assert_no_error (e);
    }
    start (state);
    mauborgne.add ("example.com", "alice", "one");
    turn_on ();
    assert_cmpstr (password_of ("alice"), CompareOperator.EQ, "one");
}

/* Turned off, or saved again, while Mauborgne is still answering */
private void test_changes_during_a_call (void* fixture) {
    turn_on ();
    save ("alice", "one");
    fake_wait (() => mauborgne.asked ("Save") > 0 || mauborgne.password_of ("alice") != null, "the save");
    service.change (false);
    save ("bob", "two");
    service.change (true);
    save ("carol", "three");
    service.change (false);
    settle ();
    service.change (true);
    fake_wait (() => mauborgne.password_of ("carol") == "three" && mauborgne.password_of ("bob") == "two",
               "everything to arrive");
    settle ();
    assert_cmpuint (mauborgne.count (), CompareOperator.EQ, 3);
    assert_cmpuint (records ().length, CompareOperator.EQ, 3);
}

private void test_offer (void* fixture) {
    cloud.offer.begin ("wayland:abc");
    fake_wait (() => service.offers == 1, "the offer");
    assert_cmpstr (service.parent_window, CompareOperator.EQ, "wayland:abc");
    fake_spin (200);

    /* Not once it is on */
    service.change (true);
    fake_wait (() => cloud.enabled, "sync to be on");
    cloud.offer.begin ("");
    fake_spin (300);
    assert_cmpint (service.offers, CompareOperator.EQ, 1);

    bool done = false;
    bool changed = false;
    service.cancel = true;
    cloud.request_change.begin (false, "", (object, result) => {
        changed = cloud.request_change.end (result);
        done = true;
    });
    fake_wait (() => done, "the answer");
    assert_false (changed);
    assert_true (cloud.enabled);
}

/* An older system without the service */
private void test_no_service (void* fixture) {
    service.down ();
    var other = new Ephy.CloudSync ();
    other.start.begin ();
    fake_spin (300);
    assert_false (other.available);
    other.offer.begin ("");
    bool done = false;
    Test.expect_message ("oculus-web", LogLevelFlags.LEVEL_WARNING, "*could not be changed*");
    other.request_change.begin (true, "", (object, result) => {
        assert_false (other.request_change.end (result));
        done = true;
    });
    fake_wait (() => done, "the answer");
    Test.assert_expected_messages ();
    other.stop ();
    assert_cmpint (service.offers, CompareOperator.EQ, 0);
}

int main (string[] args) {
    try {
        directory = DirUtils.make_tmp ("ephy-mauborgne-sync-XXXXXX");
    } catch (FileError e) {
        assert_no_error (e);
    }
    state = Path.build_filename (directory, "mauborgne-sync.json");

    Environment.set_variable ("GSETTINGS_BACKEND", "memory", true);
    Environment.set_variable ("SECRET_BACKEND", "file", true);
    Environment.set_variable ("SECRET_FILE_TEST_PATH", Path.build_filename (directory, "keyring"), true);
    Environment.set_variable ("SECRET_FILE_TEST_PASSWORD", "test", true);
    Environment.set_variable ("XDG_DATA_HOME", directory, true);

    TestBus.up ();
    Test.init (ref args);
    Log.set_always_fatal (LogLevelFlags.LEVEL_CRITICAL | LogLevelFlags.LEVEL_ERROR);
    Ephy.debug_init ();
    try {
        if (!Ephy.file_helpers_init (Path.build_filename (directory, "profile"), Ephy.FileHelpersFlags.ENSURE_EXISTS))
            return 1;
    } catch (Error e) {
        return 1;
    }

    var suite = new TestSuite ("mauborgne-sync");
    Fixtures.add (suite, "off", set_up, test_off, tear_down);
    Fixtures.add (suite, "first-enable", set_up, test_first_enable, tear_down);
    Fixtures.add (suite, "local-changes", set_up, test_local_changes, tear_down);
    Fixtures.add (suite, "changed-there", set_up, test_changed_there, tear_down);
    Fixtures.add (suite, "gone-there", set_up, test_gone_there, tear_down);
    Fixtures.add (suite, "deleted-here", set_up, test_deleted_here, tear_down);
    Fixtures.add (suite, "renamed-here", set_up, test_renamed_here, tear_down);
    Fixtures.add (suite, "gone-in-bulk", set_up, test_gone_in_bulk, tear_down);
    Fixtures.add (suite, "locked", set_up, test_locked, tear_down);
    Fixtures.add (suite, "exited", set_up, test_exited, tear_down);
    Fixtures.add (suite, "busy", set_up, test_busy, tear_down);
    Fixtures.add (suite, "unsent-is-kept", set_up, test_unsent_is_kept, tear_down);
    Fixtures.add (suite, "denied", set_up, test_denied, tear_down);
    Fixtures.add (suite, "access-denied", set_up, test_access_denied, tear_down);
    Fixtures.add (suite, "invalid", set_up, test_invalid, tear_down);
    Fixtures.add (suite, "not-supported", set_up, test_not_supported, tear_down);
    Fixtures.add (suite, "restarted", set_up, test_restarted, tear_down);
    Fixtures.add (suite, "not-installed-yet", set_up, test_not_installed_yet, tear_down);
    Fixtures.add (suite, "two-records-one-login", set_up, test_two_records_one_login, tear_down);
    Fixtures.add (suite, "changed-unseen", set_up, test_changed_unseen, tear_down);
    Fixtures.add (suite, "web-app", set_up, test_web_app, tear_down);
    Fixtures.add (suite, "unreadable-state", set_up, test_unreadable_state, tear_down);
    Fixtures.add (suite, "changes-during-a-call", set_up, test_changes_during_a_call, tear_down);
    Fixtures.add (suite, "offer", set_up, test_offer, tear_down);
    Fixtures.add (suite, "no-service", set_up, test_no_service, tear_down);
    TestSuite.get_root ().add_suite ((owned) suite);

    int result = Test.run ();

    Ephy.file_helpers_shutdown ();
    try {
        Ephy.file_delete_dir_recursively (directory);
    } catch (Error e) {
    }
    TestBus.down ();

    return result;
}
