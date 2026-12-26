/*
 *  Copyright © 2011 Igalia S.L.
 *
 *  This file is part of Epiphany. GPL-3.0-or-later.
 */

private string database_dir;
/* Open for the tests that start with a database */
private Ephy.SQLiteConnection? fixture_connection;

private string database_path () {
    return Path.build_filename (database_dir, "oculus-web-sqlite-test.db");
}

private Ephy.SQLiteConnection open_connection (string temporary_file) {
    var connection = new Ephy.SQLiteConnection (Ephy.SQLiteConnectionMode.READWRITE, temporary_file);
    Error? error = null;

    assert_true (connection.open (&error));
    assert_no_error (error);

    return connection;
}

private void set_up_folder (void* fixture) {
    database_dir = Fixtures.make_dir ("oculus-web-sqlite");
}

private void set_up_database (void* fixture) {
    set_up_folder (fixture);
    fixture_connection = open_connection (database_path ());
}

private void tear_down (void* fixture) {
    if (fixture_connection != null) {
        fixture_connection.close ();
        fixture_connection.delete_database ();
        fixture_connection = null;
    }
    Fixtures.remove_tree (database_dir);
}

/* Both must succeed */
private Ephy.SQLiteStatement create (Ephy.SQLiteConnection connection, string sql) {
    Ephy.SQLiteStatement? statement = null;

    try {
        statement = connection.create_statement (sql, Ephy.SQLiteStatementLifetime.SHORT_LIVED);
    } catch (Error e) {
        assert_no_error (e);
    }
    assert_nonnull ((void*) statement);

    return statement;
}

private bool step (Ephy.SQLiteStatement statement) {
    bool row = false;

    try {
        row = statement.step ();
    } catch (Error e) {
        assert_no_error (e);
    }

    return row;
}

private void test_create_connection (void* fixture) {
    string temporary_file = database_path ();
    var connection = open_connection (temporary_file);

    assert_true (FileUtils.test (temporary_file, FileTest.IS_REGULAR));

    connection.close ();
    connection.delete_database ();
    assert_false (FileUtils.test (temporary_file, FileTest.IS_REGULAR));

    temporary_file = Path.build_filename (Environment.get_tmp_dir (), "directory-that-does-not-exist", "oculus_web_sqlite_test.db");
    connection = new Ephy.SQLiteConnection (Ephy.SQLiteConnectionMode.READWRITE, temporary_file);
    Error? error = null;
    assert_false (connection.open (&error));
    assert_nonnull ((void*) error);
    assert_false (FileUtils.test (temporary_file, FileTest.IS_REGULAR));
}

private void test_create_statement (void* fixture) {
    unowned Ephy.SQLiteConnection connection = fixture_connection;

    create (connection, "CREATE TABLE TEST (id INTEGER)");

    Ephy.SQLiteStatement? statement = null;
    Error? error = null;
    try {
        statement = connection.create_statement ("BLAHBLAHBLAHBA", Ephy.SQLiteStatementLifetime.SHORT_LIVED);
    } catch (Error e) {
        error = e;
    }
    assert_null ((void*) statement);
    assert_nonnull ((void*) error);
}

private void create_table_and_insert_row (Ephy.SQLiteConnection connection) {
    Ephy.SQLiteStatement statement = create (connection, "CREATE TABLE test (id INTEGER, text LONGVARCHAR)");
    step (statement);

    statement = create (connection, "SELECT * FROM test");
    assert_false (step (statement));

    statement = create (connection, "INSERT INTO test (id, text) VALUES (3, \"test\")");
    step (statement);

    statement = create (connection, "SELECT * FROM test");
    assert_true (step (statement));

    TestC.assert_cmpint64 (connection.get_last_insert_id (), CompareOperator.EQ, 1);
    assert_cmpint (statement.get_column_count (), CompareOperator.EQ, 2);
    assert_cmpint (statement.get_column_type (0), CompareOperator.EQ, Ephy.SQLiteColumnType.INT);
    assert_cmpint (statement.get_column_type (1), CompareOperator.EQ, Ephy.SQLiteColumnType.STRING);

    /* Step will return false here since there is only one row. */
    assert_false (step (statement));
}

private void test_create_table_and_insert_row (void* fixture) {
    unowned Ephy.SQLiteConnection connection = fixture_connection;

    create_table_and_insert_row (connection);
}

private void test_bind_data (void* fixture) {
    unowned Ephy.SQLiteConnection connection = fixture_connection;

    try {
        connection.execute ("CREATE TABLE test (id INTEGER, text LONGVARCHAR)");
    } catch (Error e) {
        assert_no_error (e);
    }

    Ephy.SQLiteStatement statement = create (connection, "INSERT INTO test (id, text) VALUES (?, ?)");

    try {
        assert_true (statement.bind_int (0, 3));
        assert_true (statement.bind_string (1, "foo"));
    } catch (Error e) {
        assert_no_error (e);
    }

    /* Will return false since there are no resulting rows. */
    assert_false (step (statement));

    statement = create (connection, "SELECT * FROM test");
    assert_true (step (statement));
    assert_cmpint (statement.get_column_count (), CompareOperator.EQ, 2);
    assert_cmpint (statement.get_column_as_int (0), CompareOperator.EQ, 3);
    assert_cmpstr (statement.get_column_as_string (1), CompareOperator.EQ, "foo");
}

private void test_table_exists (void* fixture) {
    unowned Ephy.SQLiteConnection connection = fixture_connection;

    assert_false (connection.table_exists ("test"));
    assert_false (connection.table_exists ("something_fakey"));
    create_table_and_insert_row (connection);
    assert_true (connection.table_exists ("test"));
    assert_false (connection.table_exists ("something_fakey"));
}

int main (string[] args) {
    unowned string[] argv = args;
    Gtk.test_init (ref argv);


    var suite = new TestSuite ("sqlite");
    Fixtures.add (suite, "create_connection", set_up_folder, test_create_connection, tear_down);
    Fixtures.add (suite, "create_statement", set_up_database, test_create_statement, tear_down);
    Fixtures.add (suite, "create_table_and_insert_row", set_up_database, test_create_table_and_insert_row, tear_down);
    Fixtures.add (suite, "bind_data", set_up_database, test_bind_data, tear_down);
    Fixtures.add (suite, "table_exists", set_up_database, test_table_exists, tear_down);
    TestSuite.get_root ().add_suite ((owned) suite);

    return Test.run ();
}
