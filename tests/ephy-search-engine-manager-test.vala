/*
 * Copyright 2021 vanadiae <vanadiae35@gmail.com>
 *
 * SPDX-License-Identifier: GPL-3.0-or-later
 */

private struct BangForNameTest {
    unowned string name;
    unowned string expected_bang;
}

private void test_search_bang_for_name () {
    BangForNameTest[] test_results = {
        { "", "" },
        { "  (  ( ", "" },
        { "  DuckDuckGo   ", "!ddg" },
        { "DuckDuck go", "!ddg" },
        { "DuckDuck Go", "!ddg" },
        { "duck duck go", "!ddg" },
        { "duckduckgo", "!d" },
        { "Wikipedia (en)", "!we" },
        { "Wikipedia(en)", "!we" }
    };

    for (int i = 0; i < test_results.length; i++) {
        string built_bang = Ephy.SearchEngine.build_bang_for_name (test_results[i].name);

        message ("Testing bang %s for name %s in %s", test_results[i].expected_bang,
                 test_results[i].name, "test_search_bang_for_name");
        assert_cmpstr (test_results[i].expected_bang, CompareOperator.EQ, built_bang);
    }
}

private Ephy.SearchEngine new_engine (string name, string url, string bang) {
    return (Ephy.SearchEngine) Object.new (typeof (Ephy.SearchEngine), "name", name, "url", url, "bang", bang);
}

private uint n_items (Ephy.SearchEngineManager manager) {
    return ((ListModel) manager).get_n_items ();
}

private Ephy.SearchEngine? item (Ephy.SearchEngineManager manager, uint i) {
    return (Ephy.SearchEngine?) ((ListModel) manager).get_item (i);
}

private void reset_settings () {
    unowned Settings settings = Ephy.settings_get (Prefs.EPHY_PREFS_SCHEMA);

    settings.reset (Prefs.EPHY_PREFS_SEARCH_ENGINES);
    settings.reset (Prefs.EPHY_PREFS_DEFAULT_SEARCH_ENGINE);
    settings.reset (Prefs.EPHY_PREFS_INCOGNITO_SEARCH_ENGINE);
}

/* A manager for each test of one, and the engines in the settings put back afterwards */
private Ephy.SearchEngineManager manager;

private void set_up (void* fixture) {
    manager = new Ephy.SearchEngineManager ();
}

private void tear_down (void* fixture) {
    manager = null;
    reset_settings ();
}

private void test_search_engine_manager (void* fixture) {
    assert_true (((Object) manager) is Ephy.SearchEngineManager);

    /* NULL check for properties, as we expect those to kept to an empty "" string
     * at the bare minimum.
     */
    var wikipedia = (Ephy.SearchEngine) Object.new (typeof (Ephy.SearchEngine));
    assert_true (((Object) wikipedia) is Ephy.SearchEngine);
    assert_nonnull ((void*) wikipedia.name);
    assert_nonnull ((void*) wikipedia.url);
    assert_nonnull ((void*) wikipedia.bang);

    wikipedia.name = "Wikipedia TEST";
    assert_cmpstr (wikipedia.name, CompareOperator.EQ, "Wikipedia TEST");
    wikipedia.url = "https://wikipedia.org/%s";
    assert_cmpstr (wikipedia.url, CompareOperator.EQ, "https://wikipedia.org/%s");
    wikipedia.bang = "!w";
    assert_cmpstr (wikipedia.bang, CompareOperator.EQ, "!w");

    string built_search_address = wikipedia.build_search_address ("EPHY TEST SEARCH QUERY");
    assert_cmpstr (built_search_address, CompareOperator.EQ, "https://wikipedia.org/EPHY+TEST+SEARCH+QUERY");
    assert_false (manager.has_bang ("!w"));
    manager.add_engine (wikipedia);
    assert_true (manager.has_bang ("!w"));
    assert_true (manager.find_engine_by_name (wikipedia.name) == wikipedia);
    assert_true (manager.default_engine != wikipedia);

    /* Ensure we have the default search engines coming from gschema. */
    assert_cmpuint (n_items (manager), CompareOperator.GE, 3 + 1);
    for (uint i = 0;;) {
        Ephy.SearchEngine? engine = item (manager, i);

        if (engine == null)
            break;

        assert_true (((Object) engine) is Ephy.SearchEngine);
        assert_cmpstr (engine.name, CompareOperator.NE, "");
        assert_cmpstr (engine.url, CompareOperator.NE, "");
        assert_cmpstr (engine.bang, CompareOperator.NE, "");

        /* We'll want to start with a fresh start, so delete all engines except
         * our test one. We can't delete all default engines right at the beginning
         * because our logic in the EphySearchEngineManager asserts we always keep
         * a search engine available. So instead, hack around by using an index that
         * only skips our own search engine when we get it, but stays at the same index
         * otherwise (since iterating normally and removing items is not allowed like
         * in any array-like type in any programming language).
         */
        if (strcmp (engine.name, wikipedia.name) != 0)
            manager.delete_engine (engine);
        else
            /* Skip our own search engine so we don't infinite loop. */
            i++;
    }
    assert_cmpuint (n_items (manager), CompareOperator.EQ, 1);
    /* We expect the manager to set the first search engine as default when
     * we've removed the currently default one. Since we've deleted all engines
     * expect ours, just test it here.
     */
    assert_true (manager.default_engine == wikipedia);

    var ddg = new_engine ("Duckduckgo TEST", "https://duckduckgo.com/search?q=%s", "!ddg");
    manager.add_engine (ddg);
    assert_true (manager.find_engine_by_name ("Duckduckgo TEST") != null);
    var google = new_engine ("Google TEST", "https://google.com/search?q=%s", "!g");
    manager.add_engine (google);
    assert_true (manager.find_engine_by_name ("Google TEST") != null);

    /* Make sure that for some reason the default engine didn't change when adding other engines. */
    assert_true (manager.default_engine == wikipedia);

    /* Tests sort order. At that point we should have those in that order since
     * they are sorted alphabetically by name in the EphySearchEngineManager.
     */
    Ephy.SearchEngine[] expected_engines = { ddg, google, wikipedia };

    assert_cmpuint (n_items (manager), CompareOperator.EQ, expected_engines.length);
    for (int i = 0; i < expected_engines.length; i++) {
        Ephy.SearchEngine sort_engine = item (manager, i);

        assert_true (((Object) sort_engine) is Ephy.SearchEngine);
        assert_cmpstr (sort_engine.name, CompareOperator.EQ, expected_engines[i].name);
        assert_true (sort_engine == expected_engines[i]);
    }

    /* Save before removing the default engine, so we can actually check
     * if we didn't introduce automatic saving in the EphySearchEngineManager code.
     */
    manager.save_to_settings ();

    /* Test that keeping the fast-path bangs hash table works fine and picks up
     * changes when an engine changes bang.
     */
    assert_true (manager.has_bang ("!ddg"));
    assert_false (manager.has_bang ("#DDG"));
    ddg.bang = "#DDG";
    assert_false (manager.has_bang ("!ddg"));
    assert_true (manager.has_bang ("#DDG"));
    ddg.bang = "!ddg";
    /* Also check if the hash table is properly updated when deleting or adding an engine. */
    manager.delete_engine (ddg);
    assert_false (manager.has_bang ("!ddg"));
    manager.add_engine (ddg);
    assert_true (manager.has_bang ("!ddg"));

    /* Tests what happens when we remove the default search engine. Our defined
     * behavior is to set the first search engine in the sorted list, so make sure
     * that's working properly here. The order is as tested above.
     */
    manager.default_engine = wikipedia;
    assert_true (manager.default_engine == wikipedia);
    manager.delete_engine (wikipedia);
    assert_true (manager.default_engine == ddg);
    manager.add_engine (wikipedia);
    assert_true (manager.default_engine == ddg);
}

private const string DDG_PREFIX = "https://duckduckgo.com/search?q=";
private const string GOOGLE_PREFIX = "https://google.com/search?q=";
private const string WIKIPEDIA_PREFIX = "https://wikipedia.org/";

private struct EngineData {
    unowned string name;
    string url;
    unowned string bang;
}

private struct BangSearchTest {
    unowned string bang_search;
    string? expected_url;
}

private void test_parse_bang_search (void* fixture) {
    EngineData[] engines = {
        { "Duckduckgo", DDG_PREFIX + "%s", "#ddg" },
        { "Google", GOOGLE_PREFIX + "%s", "/g" },
        { "Wikipedia", WIKIPEDIA_PREFIX + "%s", "!w" }
    };
    BangSearchTest[] test_searches = {
        /* Empty bang searches. */
        { "", null },
        { "      ", null },
        /* Bang searches with only one word (i.e. can't be a bang search). */
        { "   eeee", null },
        { "eeee    ", null },
        { "     eeee    ", null },
        { "eeee", null },
        /* Bang search without any bang */
        { "This is not a bang search", null },
        /* Real bang searches but we check it did respect the order we prefer.
         * Last bang is preferred as it's the one which is more likely to
         * have been chosen or typed last.
         */
        { "     #ddg foobar    ", DDG_PREFIX + "foobar" },
        { "#ddg foobar    ", DDG_PREFIX + "foobar" },
        { "#ddg foobar", DDG_PREFIX + "foobar" },
        { "     #ddg foobar !w    ", WIKIPEDIA_PREFIX + "foobar" },
        { "     #ddg foo   bar baz !w    ", WIKIPEDIA_PREFIX + "foo+++bar+baz" },
        { "foobar !w    ", WIKIPEDIA_PREFIX + "foobar" },
        { "foobar /g", GOOGLE_PREFIX + "foobar" }
    };
    var placeholder_engine = (Ephy.SearchEngine) Object.new (typeof (Ephy.SearchEngine));
    uint index = 0;
    Ephy.SearchEngine? engine;

    /* Workaround assert in EphySearchEngineManager that ensures we always
     * keep at least one search engine around.
     */
    manager.add_engine (placeholder_engine);
    /* Delete all default engines inherited from gschema. */
    while ((engine = item (manager, index)) != null) {
        /* Avoid infinite loop by skipping our workaround placeholder engine. */
        if (engine == placeholder_engine)
            index++;
        else
            manager.delete_engine (engine);

        engine = null;
    }

    for (int i = 0; i < engines.length; i++)
        manager.add_engine (new_engine (engines[i].name, engines[i].url, engines[i].bang));

    for (int i = 0; i < test_searches.length; i++) {
        message ("Testing bang search %s parsing in %s", test_searches[i].bang_search, "test_parse_bang_search");
        string? parsed_search = manager.parse_bang_search (test_searches[i].bang_search);
        assert_cmpstr (parsed_search, CompareOperator.EQ, test_searches[i].expected_url);
    }

    manager.delete_engine (placeholder_engine);
}

private void test_opensearch () {
    var opensearch = (Ephy.SearchEngine) Object.new (typeof (Ephy.SearchEngine));
    assert_true (((Object) opensearch) is Ephy.SearchEngine);

    assert_null ((void*) opensearch.suggestions_url);
    opensearch.suggestions_url = "https://www.opensearch.test/s=%%s";
    assert_cmpstr (opensearch.suggestions_url, CompareOperator.EQ, "https://www.opensearch.test/s=%%s");

    assert_null ((void*) opensearch.opensearch_url);
    opensearch.opensearch_url = "https://www.opensearch.test/url";
    assert_cmpstr (opensearch.opensearch_url, CompareOperator.EQ, "https://www.opensearch.test/url");

    string built_suggestions_address = opensearch.build_suggestions_address ("test search");
    assert_cmpstr ("https://www.opensearch.test/s=%test+search", CompareOperator.EQ, built_suggestions_address);
}

int main (string[] args) {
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

    Test.add_func ("/lib/search-engine-manager/test_search_bang_for_name", test_search_bang_for_name);
    Test.add_func ("/lib/search-engine-manager/test_opensearch", test_opensearch);

    var suite = new TestSuite ("search-engines");
    Fixtures.add (suite, "test_search_engine_manager", set_up, test_search_engine_manager, tear_down);
    Fixtures.add (suite, "test_parse_bang_search", set_up, test_parse_bang_search, tear_down);
    TestSuite.get_root ().add_suite ((owned) suite);

    int ret = Test.run ();

    Ephy.file_helpers_shutdown ();

    return ret;
}
