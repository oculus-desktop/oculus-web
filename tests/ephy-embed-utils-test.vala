/*
 *  Copyright © 2012 Igalia S.L.
 *
 *  This file is part of Epiphany. GPL-3.0-or-later.
 */

private struct SchemeTest {
    unowned string name;
    unowned string test;
}

private struct NormalizeTest {
    unowned string name;
    unowned string test;
    unowned string result;
}

private struct IsEmptyTest {
    unowned string name;
    unowned string? test;
    bool result;
}

private const SchemeTest[] TESTS_HAS_SCHEME = {
    { "http", "http://www.gnome.org/" },
    { "http_with_port", "http://www.gnome.org:8080" },
    { "https", "https://www.gnome.org/" },
    { "http_caps", "HTTP://www.gnome.org/" },
    { "file", "file:///home/epiphany/code" },
    { "javascript", "javascript:var a=b;" },
    { "data", "data:%20%40" },
    { "about", "about:memory" },
    { "ephy-about", "ephy-about:memory" },
    { "gopher", "gopher://gnome.org/" }
};

private const SchemeTest[] TESTS_NO_SCHEME = {
    { "mailto", "mailto:rupert@gnome.org" },
    { "hostname", "localhost" },
    { "hostname_with_port", "localhost:8080" },
    { "ip_address", "192.168.0.1" },
    { "ip_address_with_port", "192.168.0.1:8080" },
    { "http_no_double_colon", "http//www.gnome.org/" },
    /* { "double_colon_first", ":var a=b;" }, */
    { "double_double_colon", "epip:hany-about:memory" },
    { "slashes_first", "//localhost:8080" },
    { "unknown_scheme", "pher://gnome.org/" },
    { "unknown_scheme_with_user", "whatever://rup:ert@gnome.org" },
    { "empty_string", "" }
};

private const NormalizeTest[] TESTS_NORMALIZE = {
    { "append_file_to_path", "/etc/passwd", "file:///etc/passwd" },
    { "append_https_to_domain", "gnome.org", "https://gnome.org" },
    { "append_https_to_www", "www.gnome.org", "https://www.gnome.org" },
    { "append_https_to_hostname", "gnome", "https://gnome" },
    { "append_https_to_hostname_with_port", "localhost:8080", "https://localhost:8080" },
    { "append_https_to_ip_address", "192.168.0.1", "https://192.168.0.1" },
    { "append_https_to_ip_address_with_port", "192.168.0.1:8080", "https://192.168.0.1:8080" },
    { "convert_about_to_ephy_about", "about:memory", "ephy-about:memory" },
    { "untouched_http", "http://gnome.org", "http://gnome.org" }
};

private const IsEmptyTest[] TESTS_IS_EMPTY = {
    { "NULL", null, true },
    { "zero-length", "", true },
    { "about:blank", "about:blank", true },
    { "about:blanco", "about:blanco", false },
    { "non-blank-URI", "http://www.gnome.org", false },
    { "random", "what is this, I don't even", false },
    { "overview", "ephy-about:overview", true },
    { "incognito", "ephy-about:incognito", true }
};

/* A method each, so that every closure captures its own case */
private void add_has_scheme (int i) {
    Test.add_data_func ("/embed/ephy-embed-utils/has_web_scheme_" + TESTS_HAS_SCHEME[i].name, () => {
        assert_true (Ephy.embed_utils_address_has_web_scheme (TESTS_HAS_SCHEME[i].test));
    });
}

private void add_no_scheme (int i) {
    Test.add_data_func ("/embed/ephy-embed-utils/no_web_scheme_" + TESTS_NO_SCHEME[i].name, () => {
        assert_false (Ephy.embed_utils_address_has_web_scheme (TESTS_NO_SCHEME[i].test));
    });
}

private void add_normalize (int i) {
    Test.add_data_func ("/embed/ephy-embed-utils/normalize_" + TESTS_NORMALIZE[i].name, () => {
        string normalized = Ephy.embed_utils_normalize_address (TESTS_NORMALIZE[i].test);
        assert_cmpstr (TESTS_NORMALIZE[i].result, CompareOperator.EQ, normalized);
    });
}

private void add_is_empty (int i) {
    Test.add_data_func ("/embed/ephy-embed-utils/is_empty_" + TESTS_IS_EMPTY[i].name, () => {
        assert_true (Ephy.embed_utils_url_is_empty (TESTS_IS_EMPTY[i].test) == TESTS_IS_EMPTY[i].result);
    });
}

int main (string[] args) {
    unowned string[] argv = args;
    Gtk.test_init (ref argv);

    try {
        Ephy.file_helpers_init (null, Ephy.FileHelpersFlags.TESTING_MODE);
    } catch (Error e) {
    }
    Ephy.Shell._create_instance (Ephy.EmbedShellMode.TEST);

    for (int i = 0; i < TESTS_HAS_SCHEME.length; i++)
        add_has_scheme (i);

    for (int i = 0; i < TESTS_NO_SCHEME.length; i++)
        add_no_scheme (i);

    for (int i = 0; i < TESTS_NORMALIZE.length; i++)
        add_normalize (i);

    for (int i = 0; i < TESTS_IS_EMPTY.length; i++)
        add_is_empty (i);

    int ret = Test.run ();

    Ephy.file_helpers_shutdown ();

    return ret;
}
