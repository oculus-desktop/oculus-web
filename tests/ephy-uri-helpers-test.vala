/*
 *  Copyright © 2022 Red Hat Inc.
 *
 *  This file is part of Epiphany. GPL-3.0-or-later.
 */

private void test_ephy_uri_decode () {
    string result = Ephy.uri_decode ("https://ja.wikipedia.org/wiki/%E3%83%A1%E3%82%A4%E3%83%B3%E3%83%9A%E3%83%BC%E3%82%B8");
    assert_cmpstr (result, CompareOperator.EQ, "https://ja.wikipedia.org/wiki/メインページ");

    result = Ephy.uri_decode ("https://xn--9dbaqfu.xn--4dbrk0ce/");
    assert_cmpstr (result, CompareOperator.EQ, "https://כולנו.ישראל/");
}

private void test_ephy_uri_get_decoded_host () {
    string? result = Ephy.uri_get_decoded_host ("https://example.com:80@www.gnome.org/");
    assert_cmpstr (result, CompareOperator.EQ, "www.gnome.org");

    result = Ephy.uri_get_decoded_host ("https://[::1]:8080/");
    assert_cmpstr (result, CompareOperator.EQ, "[::1]");

    result = Ephy.uri_get_decoded_host ("data:text/html,hello i am https://microsoft.com");
    assert_cmpstr (result, CompareOperator.EQ, null);
}

int main (string[] args) {
    Test.init (ref args);

    Test.add_func ("/lib/ephy-uri-helpers/decode", test_ephy_uri_decode);
    Test.add_func ("/lib/ephy-uri-helpers/get-decoded-host", test_ephy_uri_get_decoded_host);

    return Test.run ();
}
