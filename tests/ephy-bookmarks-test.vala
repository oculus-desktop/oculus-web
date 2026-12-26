/*
 *  This file is part of Epiphany. GPL-3.0-or-later.
 */

private string bookmarks_file () {
    return Path.build_filename (Ephy.profile_dir (), Defines.EPHY_BOOKMARKS_FILE);
}

/* Lets the asynchronous saves finish */
private void drain () {
    for (int i = 0; i < 50; i++) {
        while (MainContext.default ().iteration (false)) {
        }
        Thread.usleep (2000);
    }
}

private Ephy.BookmarksManager empty_manager () {
    drain ();
    FileUtils.unlink (bookmarks_file ());
    return new Ephy.BookmarksManager ();
}

private void write_file (string path, string contents) {
    try {
        FileUtils.set_contents (path, contents);
    } catch (FileError e) {
        assert_no_error (e);
    }
}

private string read_file (string path) {
    string contents = "";

    try {
        FileUtils.get_contents (path, out contents);
    } catch (FileError e) {
        assert_no_error (e);
    }

    return contents;
}

private string tags_of (Ephy.Bookmark bookmark) {
    string[] tags = {};

    for (var iter = bookmark.tags.get_begin_iter (); !iter.is_end (); iter = iter.next ())
        tags += iter.get ();

    return string.joinv ("|", tags);
}

private void check (Ephy.BookmarksManager manager, string url, string title, string tags) {
    unowned Ephy.Bookmark? bookmark = manager.get_bookmark_by_url (url);

    if (bookmark == null)
        error ("No bookmark for %s", url);
    assert_cmpstr (bookmark.title, CompareOperator.EQ, title);
    assert_cmpstr (tags_of (bookmark), CompareOperator.EQ, tags);
}

private void add (Ephy.BookmarksManager manager, string url, string title, string[] tags) {
    var sequence = new Sequence<string> ();

    foreach (unowned string tag in tags) {
        manager.create_tag (tag);
        sequence.insert_sorted (tag, Ephy.Bookmark.tags_compare);
    }

    manager.add_bookmark (new Ephy.Bookmark (url, title, (owned) sequence, Ephy.Bookmark.generate_random_id ()));
}

private uint64 inode_of (string path) {
    try {
        return File.new_for_path (path).query_info (FileAttribute.UNIX_INODE, FileQueryInfoFlags.NONE)
               .get_attribute_uint64 (FileAttribute.UNIX_INODE);
    } catch (Error e) {
        assert_no_error (e);
        return 0;
    }
}

/* Each test starts and ends with no bookmarks, no copies of them and nothing to import */
private void clean_profile (void* fixture) {
    drain ();
    string[] names = { bookmarks_file (), bookmarks_file () + ".unreadable", bookmarks_file () + ".unreadable-2",
                       Path.build_filename (Ephy.profile_dir (), "import.html"),
                       Path.build_filename (Ephy.profile_dir (), "export.html"),
                       Path.build_filename (Ephy.profile_dir (), "Bookmarks"),
                       Path.build_filename (Environment.get_home_dir (), ".mozilla") };
    foreach (unowned string name in names)
        Fixtures.remove_tree (name);
}

/* The search provider loads the bookmarks while the browser may be saving them */
private void test_loading_does_not_save (void* fixture) {
    var manager = empty_manager ();
    drain ();
    assert_false (FileUtils.test (bookmarks_file (), FileTest.EXISTS));

    add (manager, "https://example.com/", "Example", { "one" });
    drain ();

    /* The save is written in the background, and a busy machine takes longer over it than draining the loop does */
    int64 end = get_monotonic_time () + 10 * TimeSpan.SECOND;
    while (!FileUtils.test (bookmarks_file (), FileTest.EXISTS) && get_monotonic_time () < end)
        drain ();

    /* Saving replaces the file, which changes its inode */
    uint64 saved = inode_of (bookmarks_file ());
    var second = new Ephy.BookmarksManager ();
    drain ();
    check (second, "https://example.com/", "Example", "one");
    TestC.assert_cmpuint64 (inode_of (bookmarks_file ()), CompareOperator.EQ, saved);
}

private void test_unreadable_file_is_kept (void* fixture) {
    drain ();
    string copy = bookmarks_file () + ".unreadable";
    write_file (bookmarks_file (), "not a bookmarks file");

    var manager = new Ephy.BookmarksManager ();
    drain ();
    assert_cmpuint (manager.get_n_items (), CompareOperator.EQ, 0);
    assert_cmpstr (read_file (copy), CompareOperator.EQ, "not a bookmarks file");

    /* Loading it again makes no second copy */
    new Ephy.BookmarksManager ();
    assert_false (FileUtils.test (copy + "-2", FileTest.EXISTS));

    /* A new file works */
    add (manager, "https://example.com/", "Example", {});
    drain ();
    manager = new Ephy.BookmarksManager ();
    assert_cmpuint (manager.get_n_items (), CompareOperator.EQ, 1);

    /* A second failure does not replace the first copy */
    drain ();
    write_file (bookmarks_file (), "broken again");
    manager = new Ephy.BookmarksManager ();
    drain ();
    assert_cmpstr (read_file (copy), CompareOperator.EQ, "not a bookmarks file");
    assert_cmpstr (read_file (copy + "-2"), CompareOperator.EQ, "broken again");
}

private void test_uncopyable_file_is_not_replaced (void* fixture) {
    if (Posix.getuid () == 0) {
        Test.skip ("root reads files whatever their mode says");
        return;
    }

    drain ();
    write_file (bookmarks_file (), "private");
    /* Writable, so that only the manager can keep it from being replaced */
    FileUtils.chmod (bookmarks_file (), 0200);

    var manager = new Ephy.BookmarksManager ();
    add (manager, "https://example.com/", "Example", {});
    drain ();
    assert_cmpuint (manager.get_n_items (), CompareOperator.EQ, 1);

    bool saved = true;
    try {
        manager.save_sync ();
    } catch (Error e) {
        saved = false;
    }
    assert_false (saved);

    FileUtils.chmod (bookmarks_file (), 0600);
    assert_cmpstr (read_file (bookmarks_file ()), CompareOperator.EQ, "private");
}

private Ephy.BookmarksManager import_html (string html) {
    var manager = empty_manager ();
    string path = Path.build_filename (Ephy.profile_dir (), "import.html");
    write_file (path, html);

    try {
        assert_true (Ephy.bookmarks_import_from_html (manager, path));
    } catch (Error e) {
        assert_no_error (e);
    }

    return manager;
}

private void test_import_browser_html (void* fixture) {
    /* As Chrome writes it: entities in names, bare ampersands in addresses */
    var manager = import_html ("""<!DOCTYPE NETSCAPE-Bookmark-file-1>
<!-- This is an automatically generated file. -->
<META HTTP-EQUIV="Content-Type" CONTENT="text/html; charset=UTF-8">
<TITLE>Bookmarks</TITLE>
<H1>Bookmarks</H1>
<DL><p>
    <DT><H3 ADD_DATE="1600000000">Q&amp;A</H3>
    <DL><p>
        <DT><A HREF="https://example.com/s?q=a&lang=en&copy=1" ADD_DATE="1600000001">Fish &amp; &lt;chips&gt; &quot;now&quot; &#39;here&#39;</A>
    </DL><p>
    <DT><A HREF="https://example.org/?a=1&amp;b=2" ADD_DATE="1600000002">A & B</A>
</DL><p>
""");
    check (manager, "https://example.com/s?q=a&lang=en&copy=1", "Fish & <chips> \"now\" 'here'", "Q&A");
    check (manager, "https://example.org/?a=1&b=2", "A & B", "");

    /* As Firefox writes it */
    manager = import_html ("""<!DOCTYPE NETSCAPE-Bookmark-file-1>
<meta http-equiv="Content-Security-Policy"
      content="default-src 'self'; img-src data: *"></meta>
<TITLE>Bookmarks</TITLE>
<H1>Bookmarks Menu</H1>
<DL><p>
    <DT><A HREF="https://example.net/?x=1&y=%22" ADD_DATE="1600000003" TAGS="one,two">&lt;Net&gt;</A>
</DL>
""");
    check (manager, "https://example.net/?x=1&y=%22", "<Net>", "one|two");
    assert_true (manager.tag_exists ("one"));
}

private void test_html_round_trip (void* fixture) {
    var manager = empty_manager ();
    string[] urls = {
        "https://example.com/?a=1&b=2",
        "https://example.com/?q=&amp;&lt=1&#38;",
        "javascript:alert(\"a<b>\")"
    };
    add (manager, urls[0], "Fish & <chips> \"now\" 'here'", { "A&B", "with,comma", "back\\slash" });
    add (manager, urls[1], "&amp; literally</A>", { "<tag>" });
    add (manager, urls[2], "Script", {});

    string path = Path.build_filename (Ephy.profile_dir (), "export.html");
    var loop = new MainLoop ();
    Ephy.bookmarks_export (manager, path, false, false, null, (object, result) => {
        try {
            Ephy.bookmarks_export_finish ((Ephy.BookmarksManager) object, result);
        } catch (Error e) {
            assert_no_error (e);
        }
        loop.quit ();
    });
    loop.run ();

    var imported = import_html (read_file (path));
    assert_cmpuint (imported.get_n_items (), CompareOperator.EQ, 3);
    foreach (unowned string url in urls) {
        unowned Ephy.Bookmark original = manager.get_bookmark_by_url (url);
        check (imported, url, original.title, tags_of (original));
    }
}

private void test_chrome_without_date (void* fixture) {
    var manager = empty_manager ();
    string path = Path.build_filename (Ephy.profile_dir (), "Bookmarks");
    write_file (path, """{"roots":{"bar":{"type":"folder","name":"bar","children":[
        {"type":"url","name":"Undated","url":"https://example.com/undated"}]}}}""");

    try {
        Ephy.bookmarks_import_from_chrome (manager, path);
    } catch (Error e) {
        assert_no_error (e);
    }
    check (manager, "https://example.com/undated", "Undated", "");
}

private void test_chrome_reimport (void* fixture) {
    var manager = empty_manager ();
    string path = Path.build_filename (Ephy.profile_dir (), "Bookmarks");
    write_file (path, """{"roots":{"bar":{"type":"folder","name":"bar","children":[
        {"type":"url","name":"Example","url":"https://example.com/","date_added":"1"},
        {"type":"url","name":"Example too","url":"https://example.com/","date_added":"2"}]}}}""");

    for (int i = 0; i < 2; i++) {
        try {
            Ephy.bookmarks_import_from_chrome (manager, path);
        } catch (Error e) {
            assert_no_error (e);
        }
        assert_cmpuint (manager.get_n_items (), CompareOperator.EQ, 1);
    }
}

private bool import_firefox (Ephy.BookmarksManager manager, string profile) {
    Error* error = null;
    bool imported = Ephy.bookmarks_import_from_firefox (manager, profile, &error);

    assert_true (imported == (error == null));
    if (error != null) {
        /* Takes ownership, to free it */
        Error owned_error = (owned) error;
        debug ("%s", owned_error.message);
    }

    return imported;
}

private string firefox_profile (string name) {
    string dir = Path.build_filename (Environment.get_home_dir (), ".mozilla", "firefox", name);
    DirUtils.create_with_parents (dir, 0700);
    return Path.build_filename (dir, "places.sqlite");
}

private void test_firefox_reimport (void* fixture) {
    var db = new Ephy.SQLiteConnection (Ephy.SQLiteConnectionMode.READWRITE, firefox_profile ("good"));
    try {
        db.open ();
        db.execute ("CREATE TABLE moz_places (id INTEGER PRIMARY KEY, url TEXT)");
        db.execute ("CREATE TABLE moz_bookmarks (id INTEGER PRIMARY KEY, type INTEGER, fk INTEGER, parent INTEGER, " +
                    "title TEXT, dateAdded INTEGER, guid TEXT)");
        db.execute ("INSERT INTO moz_places VALUES (1, 'https://example.com/')");
        db.execute ("INSERT INTO moz_bookmarks VALUES (1, 2, NULL, 0, 'menu', 0, 'folder000000')");
        db.execute ("INSERT INTO moz_bookmarks VALUES (2, 1, 1, 1, 'Example', 1, 'bookmark0000')");
    } catch (Error e) {
        assert_no_error (e);
    }
    db.close ();

    var manager = empty_manager ();
    for (int i = 0; i < 2; i++) {
        assert_true (import_firefox (manager, "good"));
        assert_cmpuint (manager.get_n_items (), CompareOperator.EQ, 1);
    }

    write_file (firefox_profile ("bad"), "not a database, only some text that SQLite cannot read at all");
    assert_false (import_firefox (manager, "bad"));
}

int main (string[] args) {
    string? home = null;
    try {
        home = DirUtils.make_tmp ("ephy-bookmarks-test-XXXXXX");
    } catch (FileError e) {
        assert_no_error (e);
    }
    Environment.set_variable ("HOME", home, true);

    TestBus.up ();
    unowned string[] argv = args;
    Gtk.test_init (ref argv);
    /* The failures under test are reported as warnings */
    Log.set_always_fatal (LogLevelFlags.LEVEL_CRITICAL);

    Ephy.debug_init ();

    try {
        if (!Ephy.file_helpers_init (null, Ephy.FileHelpersFlags.TESTING_MODE | Ephy.FileHelpersFlags.ENSURE_EXISTS))
            return -1;
    } catch (Error e) {
        return -1;
    }

    Ephy.Shell._create_instance (Ephy.EmbedShellMode.TEST);
    try {
        Ephy.Shell.get_default ().register (null);
    } catch (Error e) {
    }

    /* Used for new ids */
    Ephy.Shell.get_default ().get_bookmarks_manager ();


    var suite = new TestSuite ("bookmarks");
    Fixtures.add (suite, "loading_does_not_save", clean_profile, test_loading_does_not_save, clean_profile);
    Fixtures.add (suite, "unreadable_file_is_kept", clean_profile, test_unreadable_file_is_kept, clean_profile);
    Fixtures.add (suite, "uncopyable_file_is_not_replaced", clean_profile, test_uncopyable_file_is_not_replaced, clean_profile);
    Fixtures.add (suite, "import_browser_html", clean_profile, test_import_browser_html, clean_profile);
    Fixtures.add (suite, "html_round_trip", clean_profile, test_html_round_trip, clean_profile);
    Fixtures.add (suite, "chrome_without_date", clean_profile, test_chrome_without_date, clean_profile);
    Fixtures.add (suite, "chrome_reimport", clean_profile, test_chrome_reimport, clean_profile);
    Fixtures.add (suite, "firefox_reimport", clean_profile, test_firefox_reimport, clean_profile);
    TestSuite.get_root ().add_suite ((owned) suite);

    int ret = Test.run ();

    drain ();
    Ephy.file_helpers_shutdown ();
    try {
        Ephy.file_delete_dir_recursively (home);
    } catch (Error e) {
    }

    TestBus.down ();

    return ret;
}
