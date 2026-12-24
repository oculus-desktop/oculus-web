/*
 *  Copyright © 2026 Epiphany contributors
 *
 *  This file is part of Epiphany. GPL-3.0-or-later.
 */

private const string ORIGINAL_URL = "https://example.org/";

private const string[] URLS = {
    /* The URL from https://gitlab.gnome.org/GNOME/epiphany/-/issues/1812 */
    "https://archive.org/details/moviesandfilms?and%5B%5D=mediatype:%22collection%22",
    "https://example.org/a?x=%3A&y=100%25",
    "https://example.org/plain?and[]=mediatype:collection",
    "https://example.org/search?q=a&r=b;c=d#frag%5D"
};

/* Returns the last argument of the Exec line, as the browser would receive it
 * after the desktop entry parser has turned each "%%" into "%". */
private string get_launch_url (string desktop_path) {
    var keyfile = new KeyFile ();
    string? exec = null;
    string[]? argv = null;

    try {
        assert_true (keyfile.load_from_file (desktop_path, KeyFileFlags.NONE));
        exec = keyfile.get_value ("Desktop Entry", "Exec");
    } catch (Error e) {
        assert_no_error (e);
    }
    assert_nonnull ((void*) exec);

    /* Every % has to be part of a %% pair, or it is a field code. */
    for (int i = 0; i < exec.length; i++) {
        if (exec[i] == '%') {
            assert_cmpint (exec[i + 1], CompareOperator.EQ, '%');
            i++;
        }
    }

    try {
        assert_true (Shell.parse_argv (exec, out argv));
    } catch (ShellError e) {
        assert_no_error (e);
    }
    assert_cmpint (argv.length, CompareOperator.EQ, 4);
    assert_cmpstr (argv[0], CompareOperator.EQ, "oculus-web");
    assert_cmpstr (argv[1], CompareOperator.EQ, "--application-mode");
    assert_true (argv[2].has_prefix ("--profile="));

    return Ephy.string_find_and_replace (argv[3], "%%", "%");
}

private string read_file (string path) {
    string contents = null;
    bool read = false;

    try {
        read = FileUtils.get_contents (path, out contents);
    } catch (FileError e) {
    }
    assert_true (read);

    return contents;
}

private void test_web_app_save_url () {
    var keyfile = new KeyFile ();
    var app = new Ephy.WebApplication ();
    string? dir = null;

    if (Xdp.Portal.running_under_sandbox ()) {
        Test.skip ("ephy_web_application_save() cannot be used in a sandbox");
        return;
    }

    try {
        dir = DirUtils.make_tmp ("ephy-web-app-utils-test-XXXXXX");
    } catch (FileError e) {
    }
    assert_nonnull ((void*) dir);
    string path = Path.build_filename (dir, "test.desktop");

    /* A desktop file as written by ephy_web_application_create(). */
    keyfile.set_value ("Desktop Entry", "Name", "Test");
    keyfile.set_value ("Desktop Entry", "Icon", "/nonexistent/icon.png");
    keyfile.set_value ("Desktop Entry", "Exec",
                       "oculus-web --application-mode --profile='/tmp/my profile' '" + ORIGINAL_URL + "'");
    bool saved = false;
    try {
        saved = keyfile.save_to_file (path);
    } catch (FileError e) {
    }
    assert_true (saved);

    app.id = "test";
    app.name = "Test";
    app.icon_path = "/nonexistent/icon.png";
    app.desktop_path = path;
    app.url = ORIGINAL_URL;

    /* Saving without changes must not touch the file. */
    string before = read_file (path);
    assert_false (Ephy.web_application_save (app));
    string after = read_file (path);
    assert_cmpstr (before, CompareOperator.EQ, after);

    for (int i = 0; i < URLS.length; i++) {
        app.url = URLS[i];
        assert_true (Ephy.web_application_save (app));

        string launch_url = get_launch_url (path);
        assert_cmpstr (launch_url, CompareOperator.EQ, URLS[i]);

        /* The URL is now up to date, so saving again changes nothing. */
        assert_false (Ephy.web_application_save (app));
    }

    assert_cmpint (FileUtils.unlink (path), CompareOperator.EQ, 0);
    assert_cmpint (DirUtils.remove (dir), CompareOperator.EQ, 0);
}

int main (string[] args) {
    unowned string[] argv = args;
    Gtk.test_init (ref argv);

    Test.add_func ("/lib/ephy-web-app-utils/save_url", test_web_app_save_url);

    return Test.run ();
}
