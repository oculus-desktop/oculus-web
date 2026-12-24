/*
 *  Copyright © 2011 Igalia S.L.
 *
 *  This file is part of Epiphany. GPL-3.0-or-later.
 */

private string database_path () {
    return Path.build_filename (Environment.get_tmp_dir (), "oculus-web-sqlite-test.db");
}

private Ephy.SQLiteConnection open_connection (string temporary_file) {
    var connection = new Ephy.SQLiteConnection (Ephy.SQLiteConnectionMode.READWRITE, temporary_file);
    Error? error = null;

    assert_true (connection.open (&error));
    assert_no_error (error);

    return connection;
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

private void test_create_connection () {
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

private void test_create_statement () {
    var connection = open_connection (database_path ());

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

    connection.close ();
    connection.delete_database ();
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

private void test_create_table_and_insert_row () {
    var connection = open_connection (database_path ());

    create_table_and_insert_row (connection);

    connection.close ();
    connection.delete_database ();
}

private void test_bind_data () {
    var connection = open_connection (database_path ());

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

    statement = null;
    connection.close ();
    connection.delete_database ();
}

private void test_table_exists () {
    var connection = open_connection (database_path ());

    assert_false (connection.table_exists ("test"));
    assert_false (connection.table_exists ("something_fakey"));
    create_table_and_insert_row (connection);
    assert_true (connection.table_exists ("test"));
    assert_false (connection.table_exists ("something_fakey"));

    connection.close ();
    connection.delete_database ();
}

int main (string[] args) {
    unowned string[] argv = args;
    Gtk.test_init (ref argv);

    Test.add_func ("/lib/sqlite/ephy-sqlite/create_connection", test_create_connection);
    Test.add_func ("/lib/sqlite/ephy-sqlite/create_statement", test_create_statement);
    Test.add_func ("/lib/sqlite/ephy-sqlite/create_table_and_insert_row", test_create_table_and_insert_row);
    Test.add_func ("/lib/sqlite/ephy-sqlite/bind_data", test_bind_data);
    Test.add_func ("/lib/sqlite/ephy-sqlite/table_exists", test_table_exists);

    return Test.run ();
}
