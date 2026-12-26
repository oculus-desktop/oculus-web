/*
 *  Copyright © 2011 Igalia S.L.
 *
 *  This file is part of Epiphany. GPL-3.0-or-later.
 */

/* Each test gets a database of its own, gone afterwards */
private string db_dir;
private string db_filename;

private unowned string test_db_filename () {
    return db_filename;
}

/* What a test hands from callback to callback; dropping a reference here is how a test destroys a service while the
 * main loop runs */
private class Run {
    public MainLoop loop = new MainLoop ();
    public Ephy.HistoryService? service;
    public Ephy.HistoryService? readonly_service;
}

private Run ensure_empty_history () {
    if (FileUtils.test (test_db_filename (), FileTest.IS_REGULAR))
        FileUtils.unlink (test_db_filename ());

    var run = new Run ();
    run.service = new Ephy.HistoryService (test_db_filename (), Ephy.SQLiteConnectionMode.READWRITE);

    return run;
}

private Run fixture_run;

private void set_up (void* fixture) {
    db_dir = Fixtures.make_dir ("oculus-web-history");
    db_filename = Path.build_filename (db_dir, "history.db");
    fixture_run = ensure_empty_history ();
}

private void tear_down (void* fixture) {
    fixture_run.service = null;
    fixture_run.readonly_service = null;
    fixture_run = null;

    if (FileUtils.test (test_db_filename (), FileTest.IS_REGULAR))
        assert_cmpint (FileUtils.unlink (test_db_filename ()), CompareOperator.EQ, 0);
    Fixtures.remove_tree (db_dir);
}

private void finish (Run run) {
    run.service = null;
    run.loop.quit ();
}

private void check_added_visit (Ephy.HistoryService service, AsyncResult result) {
    bool success = false;

    try {
        success = service.add_visit_finish (result);
    } catch (Error e) {
        assert_no_error (e);
    }
    assert_true (success);
}

private void check_added_visits (Ephy.HistoryService service, AsyncResult result) {
    bool success = false;

    try {
        success = service.add_visits_finish (result);
    } catch (Error e) {
        assert_no_error (e);
    }
    assert_true (success);
}

private Ephy.HistoryPageVisit new_visit (string url, int64 time) {
    return new Ephy.HistoryPageVisit (url, time, Ephy.HistoryPageVisitType.TYPED);
}

private void test_create_history_service (void* fixture) {
    var run = fixture_run;

    run.service = null;
}

private void test_create_history_service_and_destroy_later (void* fixture) {
    var run = fixture_run;

    Timeout.add_once (100, () => finish (run));

    run.loop.run ();
}

private void page_visit_created (Run run, AsyncResult result) {
    if (run.readonly_service != null) {
        assert_true (((Object) run.readonly_service) is Ephy.HistoryService);
        run.readonly_service = null;
    }

    check_added_visit (run.service, result);

    finish (run);
}

private void test_create_history_entry (void* fixture) {
    var run = fixture_run;

    run.service.add_visit (new_visit ("http://www.gnome.org", 0), null, (source, result) => page_visit_created (run, result));

    run.loop.run ();
}

private void test_readonly_mode (void* fixture) {
    var run = fixture_run;
    run.readonly_service = new Ephy.HistoryService (test_db_filename (), Ephy.SQLiteConnectionMode.MEMORY);

    /* Having the database open read-only should not break normal connections.
     * https://bugzilla.gnome.org/show_bug.cgi?id=778649 */
    run.service.add_visit (new_visit ("http://www.gnome.org", 0), null, (source, result) => page_visit_created (run, result));

    run.loop.run ();
}

private List<Ephy.HistoryPageVisit> create_test_page_visit_list () {
    var visits = new List<Ephy.HistoryPageVisit> ();

    for (int i = 0; i < 100; i++) {
        visits.append (new_visit ("http://www.gnome.org", 3));
        visits.append (new_visit ("http://www.gnome.org", 5));
        visits.append (new_visit ("http://www.cuteoverload.com", 7));
        visits.append (new_visit ("http://www.cuteoverload.com", 8));
    }

    return visits;
}

private void verify_create_history_entry_cb (Run run, AsyncResult result) {
    var visits = new List<Ephy.HistoryPageVisit> ();
    var baseline_visits = create_test_page_visit_list ();

    try {
        visits = run.service.query_visits_finish (result);
    } catch (Error e) {
        assert_no_error (e);
    }
    assert_nonnull ((void*) visits);
    assert_cmpuint (visits.length (), CompareOperator.EQ, baseline_visits.length ());

    unowned List<Ephy.HistoryPageVisit> current = visits;
    unowned List<Ephy.HistoryPageVisit> current_baseline = baseline_visits;
    while (current_baseline != null) {
        assert_nonnull ((void*) current);
        unowned Ephy.HistoryPageVisit visit = current.data;
        unowned Ephy.HistoryPageVisit baseline_visit = current_baseline.data;

        assert_cmpstr (visit.url.url, CompareOperator.EQ, baseline_visit.url.url);
        assert_cmpstr (visit.url.title, CompareOperator.EQ, baseline_visit.url.title);
        TestC.assert_cmpint64 (visit.visit_time, CompareOperator.EQ, baseline_visit.visit_time);
        assert_cmpint (visit.visit_type, CompareOperator.EQ, baseline_visit.visit_type);

        current = current.next;
        current_baseline = current_baseline.next;
    }

    finish (run);
}

private void add_visits_with_token (Run run, List<Ephy.HistoryPageVisit> visits, int token) {
    run.service.add_visits (visits, null, (source, result) => {
        assert_cmpint (42, CompareOperator.EQ, token);
        check_added_visits (run.service, result);

        run.service.find_visits_in_time (0, 8, null, (source, result) => verify_create_history_entry_cb (run, result));
    });
}

private void test_create_history_entries (void* fixture) {
    var run = fixture_run;

    /* We use 42 here just to verify that user_data is passed properly to the callback */
    add_visits_with_token (run, create_test_page_visit_list (), 42);

    run.loop.run ();
}

private void get_url (Run run, AsyncResult result) {
    Ephy.HistoryURL? url = null;

    try {
        url = run.service.get_url_finish (result);
    } catch (Error e) {
        assert_no_error (e);
    }
    assert_nonnull ((void*) url);
    assert_cmpstr (url.title, CompareOperator.EQ, "GNOME");

    finish (run);
}

private bool set_title_finish (Ephy.HistoryService service, AsyncResult result) {
    bool success = false;

    try {
        success = service.set_url_title_finish (result);
    } catch (Error e) {
        assert_no_error (e);
    }

    return success;
}

private void set_url_title (Run run, AsyncResult result, bool test_result) {
    assert_true (set_title_finish (run.service, result));

    if (!test_result)
        finish (run);
    else
        run.service.get_url ("http://www.gnome.org", null, (source, res) => get_url (run, res));
}

private void test_set_url_title_helper (bool test_results) {
    var run = fixture_run;

    run.service.add_visit (new_visit ("http://www.gnome.org", 0), null, (source, result) => {
        check_added_visit (run.service, result);

        run.service.set_url_title ("http://www.gnome.org", "GNOME", null,
                                   (source, res) => set_url_title (run, res, test_results));
    });

    run.loop.run ();
}

private void test_set_url_title (void* fixture) {
    test_set_url_title_helper (false);
}

private void test_set_url_title_is_correct (void* fixture) {
    test_set_url_title_helper (true);
}

private void test_set_url_title_url_not_existent (void* fixture) {
    var run = fixture_run;

    run.service.set_url_title ("http://www.gnome.org", "GNOME", null, (source, result) => {
        assert_false (set_title_finish (run.service, result));
        finish (run);
    });

    run.loop.run ();
}

private void test_get_url_done (Run run, AsyncResult result, bool expected_success) {
    Ephy.HistoryURL? url = null;
    Error? error = null;

    try {
        url = run.service.get_url_finish (result);
    } catch (Error e) {
        error = e;
    }

    if (expected_success) {
        assert_no_error (error);
        assert_nonnull ((void*) url);
        assert_cmpstr (url.url, CompareOperator.EQ, "http://www.gnome.org");
        assert_cmpint (url.id, CompareOperator.NE, -1);
    } else {
        assert_null ((void*) url);
    }

    finish (run);
}

private void test_get_url_helper (bool add_entry) {
    var run = fixture_run;

    if (add_entry) {
        run.service.add_visit (new_visit ("http://www.gnome.org", 0), null, (source, result) => {
            check_added_visit (run.service, result);
            run.service.get_url ("http://www.gnome.org", null, (source, res) => test_get_url_done (run, res, add_entry));
        });
    } else {
        run.service.get_url ("http://www.gnome.org", null, (source, res) => test_get_url_done (run, res, add_entry));
    }

    run.loop.run ();
}

private void test_get_url (void* fixture) {
    test_get_url_helper (true);
}

private void test_get_url_not_existent (void* fixture) {
    test_get_url_helper (false);
}

private List<Ephy.HistoryPageVisit> create_visits_for_complex_tests () {
    var visits = new List<Ephy.HistoryPageVisit> ();

    for (int i = 0; i < 10; i++)
        visits.append (new_visit ("http://www.gnome.org", 10 * i));
    for (int i = 0; i < 30; i++)
        visits.append (new_visit ("http://www.wikipedia.org", 10 * i));
    for (int i = 0; i < 20; i++)
        visits.append (new_visit ("http://www.freedesktop.org", 10 * i));
    for (int i = 0; i < 5; i++)
        visits.append (new_visit ("http://www.musicbrainz.org", 10 * i));
    for (int i = 0; i < 2; i++)
        visits.append (new_visit ("http://www.webkitgtk.org", 1000 * i));

    return visits;
}

private List<Ephy.HistoryURL> query_urls_finish (Ephy.HistoryService service, AsyncResult result) {
    var urls = new List<Ephy.HistoryURL> ();

    try {
        urls = service.query_urls_finish (result);
    } catch (Error e) {
        assert_no_error (e);
    }

    return urls;
}

private void verify_complex_url_query (Run run, AsyncResult result, string baseline_url, int baseline_visit_count) {
    var urls = query_urls_finish (run.service, result);

    /* Only one result expected. */
    assert_cmpuint (urls.length (), CompareOperator.EQ, 1);

    unowned Ephy.HistoryURL url = urls.data;

    assert_cmpstr (url.url, CompareOperator.EQ, baseline_url);
    assert_cmpuint (url.visit_count, CompareOperator.EQ, baseline_visit_count);

    finish (run);
}

/* Gets the most visited site that contains 'k', optionally only among those visited since @from */
private void run_complex_url_query (int64 from, string expected_url, int expected_visit_count) {
    var run = fixture_run;

    run.service.add_visits (create_visits_for_complex_tests (), null, (source, result) => {
        check_added_visits (run.service, result);

        var query = new Ephy.HistoryQuery ();
        query.substring_list.prepend ("k");
        query.limit = 1;
        query.sort_type = Ephy.HistorySortType.MOST_VISITED;
        if (from != 0)
            query.from = from;

        run.service.query_urls (query, null, (source, res) => {
            verify_complex_url_query (run, res, expected_url, expected_visit_count);
        });
    });

    run.loop.run ();
}

private void test_complex_url_query (void* fixture) {
    run_complex_url_query (0, "http://www.wikipedia.org", 30);
}

private void test_complex_url_query_with_time_range (void* fixture) {
    run_complex_url_query (500, "http://www.webkitgtk.org", 2);
}

private void verify_query_after_clear (Run run, AsyncResult result) {
    var urls = query_urls_finish (run.service, result);

    /* No results expected. */
    assert_cmpuint (urls.length (), CompareOperator.EQ, 0);

    finish (run);
}

private void perform_query_after_clear (Run run, AsyncResult result) {
    bool success = false;

    try {
        success = run.service.clear_finish (result);
    } catch (Error e) {
        assert_no_error (e);
    }
    assert_true (success);

    /* Get 10 random sites, the query should fail. */
    var query = new Ephy.HistoryQuery ();
    query.substring_list.prepend ("gnome");
    query.limit = 10;
    query.sort_type = Ephy.HistorySortType.MOST_VISITED;

    run.service.query_urls (query, null, (source, res) => verify_query_after_clear (run, res));
}

private void test_clear (void* fixture) {
    var run = fixture_run;

    run.service.add_visits (create_test_page_visit_list (), null, null);

    run.service.clear (null, (source, result) => perform_query_after_clear (run, result));

    run.loop.run ();
}

private void test_cancellation (void* fixture) {
    var run = fixture_run;
    var cancellable = new Cancellable ();

    run.service.find_urls (0, 0, (uint) (-1), 0, null,
                           Ephy.HistorySortType.MOST_RECENTLY_VISITED,
                           cancellable,
                           (source, result) => {
        var urls = new List<Ephy.HistoryURL> ();
        Error? error = null;

        try {
            urls = run.service.find_urls_finish (result);
        } catch (Error e) {
            error = e;
        }
        assert_error (error, IOError.quark (), IOError.CANCELLED);
        assert_cmpuint (urls.length (), CompareOperator.EQ, 0);

        finish (run);
    });

    cancellable.cancel ();
    run.loop.run ();
}

int main (string[] args) {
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


    var suite = new TestSuite ("history");
    Fixtures.add (suite, "test_create_history_service", set_up, test_create_history_service, tear_down);
    Fixtures.add (suite, "test_create_history_service_and_destroy_later", set_up, test_create_history_service_and_destroy_later, tear_down);
    Fixtures.add (suite, "test_create_history_entry", set_up, test_create_history_entry, tear_down);
    Fixtures.add (suite, "test_readonly_mode", set_up, test_readonly_mode, tear_down);
    Fixtures.add (suite, "test_create_history_entries", set_up, test_create_history_entries, tear_down);
    Fixtures.add (suite, "test_set_url_title", set_up, test_set_url_title, tear_down);
    Fixtures.add (suite, "test_set_url_title_is_correct", set_up, test_set_url_title_is_correct, tear_down);
    Fixtures.add (suite, "test_set_url_title_url_not_existent", set_up, test_set_url_title_url_not_existent, tear_down);
    Fixtures.add (suite, "test_get_url", set_up, test_get_url, tear_down);
    Fixtures.add (suite, "test_get_url_not_existent", set_up, test_get_url_not_existent, tear_down);
    Fixtures.add (suite, "test_complex_url_query", set_up, test_complex_url_query, tear_down);
    Fixtures.add (suite, "test_complex_url_query_with_time_range", set_up, test_complex_url_query_with_time_range, tear_down);
    Fixtures.add (suite, "test_clear", set_up, test_clear, tear_down);
    Fixtures.add (suite, "test_cancellation", set_up, test_cancellation, tear_down);
    TestSuite.get_root ().add_suite ((owned) suite);

    int ret = Test.run ();

    Ephy.file_helpers_shutdown ();

    return ret;
}
