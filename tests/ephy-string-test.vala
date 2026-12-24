/*
 *  Copyright © 2012 Igalia S.L.
 *
 *  This file is part of Epiphany. GPL-3.0-or-later.
 */

private struct HostnameTest {
    unowned string? uri;
    unowned string? hostname;
}

private const HostnameTest[] HOSTNAME_TESTS = {
    { "http://www.google.com", "www.google.com" },
    { "http://www.google.com/this/is/a/path", "www.google.com" },
    { "www.google.com", "www.google.com" },
    { "google.com", "google.com" },
    { "file:///tmp/", null },
    { "about:blank", null },
    { "ephy-about:applications", null },
    { null, null },
    { "garbage garbage", "garbage garbage" } /* FIXME: should this be NULL? */
};

private void test_ephy_string_get_hostname () {
    for (uint i = 0; i < HOSTNAME_TESTS.length; i++) {
        unowned HostnameTest test = HOSTNAME_TESTS[i];

        string? host = Ephy.string_get_host_name (test.uri);
        assert_cmpstr (host, CompareOperator.EQ, test.hostname);
    }
}

int main (string[] args) {
    unowned string[] argv = args;
    Gtk.test_init (ref argv);

    Test.add_func ("/lib/ephy-string/get_hostname", test_ephy_string_get_hostname);

    return Test.run ();
}
