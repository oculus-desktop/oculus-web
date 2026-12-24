/*
 *  Copyright © 2026 Epiphany Developers
 *
 *  This file is part of Epiphany. GPL-3.0-or-later.
 */

private void test_password_record_properties () {
    unowned string id = "{12345678-1234-1234-1234-123456789abc}";
    unowned string origin = "https://example.com";
    unowned string target_origin = "https://example.com/login";
    unowned string username = "testuser";
    unowned string password = "secretpass";
    unowned string username_field = "user_input";
    unowned string password_field = "pass_input";
    uint64 time_created = 1000000000;
    uint64 time_password_changed = 2000000000;

    var record = new Ephy.PasswordRecord (id, origin, target_origin,
                                          username, password,
                                          username_field, password_field,
                                          time_created, time_password_changed);
    assert_nonnull ((void*) record);
    assert_true (((Object) record) is Ephy.PasswordRecord);

    assert_cmpstr (record.id, CompareOperator.EQ, id);
    assert_cmpstr (record.get_origin (), CompareOperator.EQ, origin);
    assert_cmpstr (record.get_target_origin (), CompareOperator.EQ, target_origin);
    assert_cmpstr (record.username, CompareOperator.EQ, username);
    assert_cmpstr (record.password, CompareOperator.EQ, password);
    assert_cmpstr (record.get_username_field (), CompareOperator.EQ, username_field);
    assert_cmpstr (record.get_password_field (), CompareOperator.EQ, password_field);
    TestC.assert_cmpuint64 (record.get_time_password_changed (), CompareOperator.EQ, time_password_changed);

    /* Setters */
    record.username = "newuser";
    assert_cmpstr (record.username, CompareOperator.EQ, "newuser");

    record.password = "newpass";
    assert_cmpstr (record.password, CompareOperator.EQ, "newpass");

    /* Copy */
    Ephy.PasswordRecord copy = record.copy ();
    assert_nonnull ((void*) copy);
    assert_true (copy != record);
    assert_cmpstr (copy.id, CompareOperator.EQ, id);
    assert_cmpstr (copy.get_origin (), CompareOperator.EQ, origin);
    assert_cmpstr (copy.get_target_origin (), CompareOperator.EQ, target_origin);
    assert_cmpstr (copy.username, CompareOperator.EQ, "newuser");
    assert_cmpstr (copy.password, CompareOperator.EQ, "newpass");
}

private void test_password_manager_secret_schema () {
    TestC.Schema* schema = (TestC.Schema*) Ephy.PasswordManager.get_password_schema ();

    assert_nonnull (schema);
    assert_cmpstr (schema->name, CompareOperator.EQ, "org.epiphany.FormPassword");
    assert_cmpint (schema->flags, CompareOperator.EQ, Secret.SchemaFlags.NONE);

    /* Ensure the expected attribute keys are present in schema */
    assert_cmpstr (schema->attributes[0].name, CompareOperator.EQ, Ephy.PasswordManager.ATTRIBUTE_ID);
    assert_cmpstr (schema->attributes[1].name, CompareOperator.EQ, Ephy.PasswordManager.ATTRIBUTE_ORIGIN);
    assert_cmpstr (schema->attributes[2].name, CompareOperator.EQ, Ephy.PasswordManager.ATTRIBUTE_TARGET_ORIGIN);
    assert_cmpstr (schema->attributes[3].name, CompareOperator.EQ, Ephy.PasswordManager.ATTRIBUTE_USERNAME_FIELD);
    assert_cmpstr (schema->attributes[4].name, CompareOperator.EQ, Ephy.PasswordManager.ATTRIBUTE_PASSWORD_FIELD);
    assert_cmpstr (schema->attributes[5].name, CompareOperator.EQ, Ephy.PasswordManager.ATTRIBUTE_USERNAME);
    assert_cmpstr (schema->attributes[6].name, CompareOperator.EQ, Ephy.PasswordManager.ATTRIBUTE_SERVER_TIME_MODIFIED);
}

private void test_password_manager_secret_collection () {
    assert_cmpstr (Ephy.secret_utils_get_collection (), CompareOperator.EQ, Secret.COLLECTION_SESSION);
}

private void test_password_record_server_time_modified () {
    /* Stored with every password in the keyring, so a copy has to keep it */
    var record = new Ephy.PasswordRecord ("{id}", "https://example.com", null, "a", "b", null, null, 1, 1);
    record.set_server_time_modified (1234);
    Ephy.PasswordRecord copy = record.copy ();
    TestC.assert_cmpint64 (copy.get_server_time_modified (), CompareOperator.EQ, 1234);
}

private void test_random_id () {
    string first = Ephy.secret_utils_get_random_id ();
    string second = Ephy.secret_utils_get_random_id ();

    assert_cmpuint (first.length, CompareOperator.EQ, 12);
    assert_cmpstr (first, CompareOperator.NE, second);
}

private string? decrypt (uint8[] data, string phrase) {
    return Ephy.chrome_password_decrypt (data, data.length, phrase);
}

private void test_chrome_password_decrypt () {
    /* AES-128-CBC with Chrome's "peanuts" key, made with openssl */
    uint8[] ascii = { 0x5c, 0x86, 0x5d, 0x54, 0xc5, 0x04, 0x16, 0x25, 0x11, 0x49, 0x57, 0xba, 0xcf, 0xe9, 0x6f, 0xaf };
    uint8[] accented = { 0xb3, 0x90, 0xc6, 0xf1, 0x48, 0xb1, 0x1a, 0x45, 0xd0, 0x86, 0x61, 0xed, 0x5b, 0x3c, 0x90, 0xfd };
    uint8[] whole_block = { 0xfd, 0x41, 0x26, 0xa9, 0xe5, 0x80, 0x5c, 0xec, 0x8e, 0x86, 0x13, 0x29, 0x50, 0x03, 0x8a, 0xc2,
                            0x1f, 0xf8, 0x35, 0x20, 0x22, 0x87, 0x01, 0xc8, 0xba, 0x3f, 0xba, 0x3c, 0xfa, 0xf9, 0x38, 0x84 };

    assert_cmpstr (decrypt (ascii, "peanuts"), CompareOperator.EQ, "secret");
    assert_cmpstr (decrypt (accented, "peanuts"), CompareOperator.EQ, "pässwörd €1");
    assert_cmpstr (decrypt (whole_block, "peanuts"), CompareOperator.EQ, "sixteen chars ok");
    assert_null ((void*) decrypt (ascii, "not the key"));
}

private void test_password_csv_round_trip () {
    string[] passwords = { "plain", "with space", "comma,quote\"", "two\nlines", "crlf\r\nand cr\r", " edges " };
    var records = new GLib.List<Ephy.PasswordRecord> ();

    foreach (unowned string password in passwords)
        records.append (new Ephy.PasswordRecord ("{id}", "https://example.com", "https://example.com",
                                                 "user", password, null, null, 1, 1));

    var rows = Ephy.password_csv_parse (Ephy.password_csv_format (records));
    assert_cmpint ((int) rows.length, CompareOperator.EQ, passwords.length + 1);
    for (int i = 0; i < passwords.length; i++) {
        assert_cmpint (rows[i + 1].fields.length, CompareOperator.EQ, 5);
        assert_cmpstr (rows[i + 1].fields[3], CompareOperator.EQ, passwords[i]);
    }
}

private void test_password_csv_foreign () {
    /* As other browsers write it: a BOM, CRLF line ends, unquoted spaces and quotes, blank lines */
    var rows = Ephy.password_csv_parse ("\uFEFFurl,username,password\r\nhttps://a.test,me,my pass\"word\r\n\r\nhttps://b.test,,\"x\"\r\n");

    assert_cmpint ((int) rows.length, CompareOperator.EQ, 3);
    assert_cmpstr (rows[0].fields[0], CompareOperator.EQ, "url");
    assert_cmpstr (rows[1].fields[2], CompareOperator.EQ, "my pass\"word");
    assert_cmpstr (rows[2].fields[1], CompareOperator.EQ, "");
    assert_cmpstr (rows[2].fields[2], CompareOperator.EQ, "x");
}

int main (string[] args) {
    Environment.set_variable ("GSETTINGS_BACKEND", "memory", true);
    Ephy.debug_init ();

    Test.init (ref args);

    try {
        if (!Ephy.file_helpers_init (null, Ephy.FileHelpersFlags.TESTING_MODE | Ephy.FileHelpersFlags.ENSURE_EXISTS)) {
            debug ("Something wrong happened with ephy_file_helpers_init()");
            return -1;
        }
    } catch (Error e) {
        debug ("Something wrong happened with ephy_file_helpers_init()");
        return -1;
    }

    Test.add_func ("/lib/passwords/record/properties", test_password_record_properties);
    Test.add_func ("/lib/passwords/record/server-time-modified", test_password_record_server_time_modified);
    Test.add_func ("/lib/passwords/manager/secret-schema", test_password_manager_secret_schema);
    Test.add_func ("/lib/passwords/manager/secret-collection", test_password_manager_secret_collection);
    Test.add_func ("/lib/passwords/secret-utils/random-id", test_random_id);

    Test.add_func ("/lib/passwords/import/chrome-decrypt", test_chrome_password_decrypt);
    Test.add_func ("/lib/passwords/csv/round-trip", test_password_csv_round_trip);
    Test.add_func ("/lib/passwords/csv/foreign", test_password_csv_foreign);

    int ret = Test.run ();

    Ephy.file_helpers_shutdown ();

    return ret;
}
