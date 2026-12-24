/*
 *  Copyright © 2026 Epiphany Developers
 *
 *  This file is part of Epiphany. GPL-3.0-or-later.
 */

private void test_encode_for_html () {
    string result = Ephy.encode_for_html ("<a href=\"/test?x=1&y='2'\">Click & Read</a>");
    assert_cmpstr (result, CompareOperator.EQ, "&lt;a href=&quot;&#x2F;test?x=1&amp;y=&#x27;2&#x27;&quot;&gt;Click &amp; Read&lt;&#x2F;a&gt;");

    result = Ephy.encode_for_html ("");
    assert_cmpstr (result, CompareOperator.EQ, "");
}

private void test_encode_for_html_attribute () {
    string result = Ephy.encode_for_html_attribute ("Hello, World! 😀");
    assert_cmpstr (result, CompareOperator.EQ, "Hello&#x2C;&#x20;World&#x21;&#x20;&#x1F600;");

    result = Ephy.encode_for_html_attribute ("");
    assert_cmpstr (result, CompareOperator.EQ, "");
}

private void test_encode_for_js_quoted_data_value () {
    string result = Ephy.encode_for_js_quoted_data_value ("{\"key\": \"val=😀\"}");
    assert_cmpstr (result, CompareOperator.EQ, "\\u{7B}\\u{22}key\\u{22}\\u{3A}\\u{20}\\u{22}val\\u{3D}\\u{1F600}\\u{22}\\u{7D}");

    result = Ephy.encode_for_js_quoted_data_value ("");
    assert_cmpstr (result, CompareOperator.EQ, "");
}

int main (string[] args) {
    Test.init (ref args);

    Test.add_func ("/lib/ephy-output-encoding/html", test_encode_for_html);
    Test.add_func ("/lib/ephy-output-encoding/html-attribute", test_encode_for_html_attribute);
    Test.add_func ("/lib/ephy-output-encoding/js-quoted-data-value", test_encode_for_js_quoted_data_value);

    return Test.run ();
}
