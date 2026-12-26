/*
 *  Copyright © 2008 Diego Escalante Urrelo
 *
 *  This file is part of Epiphany. GPL-3.0-or-later.
 */

private Gtk.Widget new_location_entry () {
    return Ephy.LocationEntry.create ();
}

private Ephy.TitleWidget new_title_widget () {
    return (Ephy.TitleWidget) new_location_entry ();
}

/* A title widget of its own for each test that starts with one */
private Ephy.TitleWidget? widget;

private void set_up (void* fixture) {
    widget = new_title_widget ();
}

private void tear_down (void* fixture) {
    widget = null;
}

private void test_entry_new () {
    Gtk.Widget entry = new_location_entry ();

    assert_true (((Object) entry) is Gtk.Widget);
    assert_true (((Object) entry) is Ephy.LocationEntry);
}

private void test_entry_set_location (void* fixture) {
    unowned string set = "test";
    widget.address = set;
    assert_cmpstr (set, CompareOperator.EQ, widget.address);
}

private void test_entry_set_location_null (void* fixture) {
    unowned string set = "test";
    widget.address = null;
    assert_cmpstr (set, CompareOperator.NE, widget.address);
}

private void test_entry_get_location (void* fixture) {
    unowned string set = "test";
    widget.address = set;
    assert_cmpstr (set, CompareOperator.EQ, widget.address);
}

private void test_entry_get_location_empty (void* fixture) {
    assert_cmpstr ("", CompareOperator.EQ, widget.address);
}

private void test_entry_can_redo () {
    unowned string test = "test";

    var entry = (Ephy.LocationEntry) new_location_entry ();
    assert_false (entry.get_can_redo ());

    /* Can't redo, in this point we can undo */
    ((Ephy.TitleWidget) entry).address = test;
    assert_false (entry.get_can_redo ());

    /* Reset should set redo to TRUE */
    entry.reset ();
    assert_true (entry.get_can_redo ());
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

    Test.add_func ("/src/ephy-location-entry/new", test_entry_new);
    Test.add_func ("/src/ephy-location-entry/can_redo", test_entry_can_redo);

    var suite = new TestSuite ("location-entry-widget");
    Fixtures.add (suite, "set_location", set_up, test_entry_set_location, tear_down);
    Fixtures.add (suite, "get_location", set_up, test_entry_get_location, tear_down);
    Fixtures.add (suite, "set_location_null", set_up, test_entry_set_location_null, tear_down);
    Fixtures.add (suite, "get_location_empty", set_up, test_entry_get_location_empty, tear_down);
    TestSuite.get_root ().add_suite ((owned) suite);

    int ret = Test.run ();
    TestBus.down ();

    return ret;
}
