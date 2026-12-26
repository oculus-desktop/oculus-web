/*
 *  This file is part of Epiphany. GPL-3.0-or-later.
 */

/* The autofill script in a plain web view: what the menu asks to fill belongs to the document it was opened on. */

private const string PAGE = "<form><input type='text' name='email' id='email'></form>";

private string evaluate (WebKit.WebView view, string script) {
    var loop = new MainLoop ();
    string result = "";

    view.evaluate_javascript.begin (script, -1, null, null, null, (object, async_result) => {
        try {
            result = view.evaluate_javascript.end (async_result).to_string ();
        } catch (Error e) {
            assert_no_error (e);
        }
        loop.quit ();
    });
    loop.run ();

    return result;
}

private void load_page (WebKit.WebView view) {
    var loop = new MainLoop ();
    ulong id = view.load_changed.connect ((event) => {
        if (event == WebKit.LoadEvent.FINISHED)
            loop.quit ();
    });

    view.load_html (PAGE, "https://example.test/");
    loop.run ();
    view.disconnect (id);

    string script = "";
    try {
        FileUtils.get_contents (Test.build_filename (Test.FileType.DIST, "..", "embed", "web-process-extension",
                                                     "resources", "js", "ephy_autofill.js"), out script);
    } catch (Error e) {
        assert_no_error (e);
    }

    /* The stored value, without the storage */
    evaluate (view, script + "\nEphyAutofill.getFieldValue = (field, page, done) => done('me@example.com');" +
                    "EphyAutofill.changeValue = (element, value) => { element.value = value; }; 0");
}

/* What clicking the empty field asks the UI process to fill */
private string click_field (WebKit.WebView view) {
    string selector = "";
    ulong id = view.get_user_content_manager ().script_message_received["autofillAskUser"].connect ((value) => {
        selector = value.object_get_property ("selector").to_string ();
    });

    evaluate (view, "EphyAutofill.onMousedown({ target: document.getElementById('email') }); 0");
    /* The message can arrive while the script's own result is still awaited */
    while (selector == "")
        MainContext.default ().iteration (true);
    view.get_user_content_manager ().disconnect (id);

    return selector;
}

private string fill (WebKit.WebView view, string selector) {
    evaluate (view, "EphyAutofill.fill('%s', EphyAutofill.FillChoice.Element); 0".printf (selector.escape ()));

    return evaluate (view, "document.getElementById('email').value");
}

private void test_fill_after_navigation () {
    var view = new WebKit.WebView ();
    string? main_world = null;
    view.get_user_content_manager ().register_script_message_handler ("autofillAskUser", main_world);
    var window = new Gtk.Window ();
    window.set_default_size (400, 300);
    window.child = view;
    window.present ();

    load_page (view);
    string selector = click_field (view);

    load_page (view);
    assert_cmpstr (fill (view, selector), CompareOperator.EQ, "");
    assert_cmpstr (fill (view, click_field (view)), CompareOperator.EQ, "me@example.com");

    window.destroy ();
}

int main (string[] args) {
    TestBus.up ();
    Test.init (ref args);
    Gtk.init ();

    Test.add_func ("/embed/autofill/fill-after-navigation", test_fill_after_navigation);

    int result = Test.run ();
    TestBus.down ();

    return result;
}
