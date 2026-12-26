/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * SPDX-FileCopyrightText: 2026 Oculus Desktop
 *
 * The Ask pane: what it sends is cut between characters, an answer never outlives its page, and what the model suggests
 * is shown only when the person accepts it.
 */

private const string PAGE = "<title>Tides</title><body>The tide is high at noon.</body>";

private void wait (uint milliseconds) {
    var loop = new MainLoop ();
    Timeout.add (milliseconds, () => {
        loop.quit ();
        return Source.REMOVE;
    });
    loop.run ();
}

private delegate bool Condition ();

private void wait_for (Condition condition) {
    for (int i = 0; i < 500 && !condition (); i++) {
        wait (20);
    }
    assert_true (condition ());
}

private Gtk.Widget? find (Gtk.Widget widget, Type type) {
    if (widget.get_type ().is_a (type)) {
        return widget;
    }
    for (var child = widget.get_first_child (); child != null; child = child.get_next_sibling ()) {
        var found = find (child, type);
        if (found != null) {
            return found;
        }
    }
    return null;
}

private string answer_of (Marble.AskPanel panel) {
    return ((Gtk.TextView) find (panel, typeof (Gtk.TextView))).buffer.text;
}

private bool busy (Marble.AskPanel panel) {
    return ((Gtk.Entry) find (panel, typeof (Gtk.Entry))).secondary_icon_name == "process-stop-symbolic";
}

private void load (WebKit.WebView view, string uri) {
    var done = false;
    var id = view.load_changed.connect ((v, event) => {
        if (event == WebKit.LoadEvent.FINISHED) {
            done = true;
        }
    });
    view.load_html (PAGE, uri);
    wait_for (() => done);
    view.disconnect (id);
}

private void script (WebKit.WebView view, string source) {
    var done = false;
    view.evaluate_javascript.begin (source, -1, null, null, null, (obj, res) => {
        try {
            view.evaluate_javascript.end (res);
        } catch (Error e) {
            error ("%s", e.message);
        }
        done = true;
    });
    wait_for (() => done);
    wait (300);
}

private class Fixture {
    public Gtk.Window window = new Gtk.Window ();
    public WebKit.WebView first = new WebKit.WebView ();
    public WebKit.WebView second = new WebKit.WebView ();
    public WebKit.WebView current;
    public SimpleActionGroup actions = new SimpleActionGroup ();
    public Oculus.AskHost host;

    public Fixture () {
        current = first;
        var content = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
        content.append (first);
        content.append (second);
        host = new Oculus.AskHost (content, actions, () => current);
        window.child = host;
        window.present ();
        wait_for (() => actions.lookup_action ("toggle-ask") != null);
        load (first, "http://page.test/tides");
        load (second, "http://page.test/other");
        host.page_changed ();
    }

    // Asks and waits for the whole answer
    public string ask (string question) {
        unowned Marble.AskPanel panel = host.panel;
        panel.ask (question, false);
        wait_for (() => !busy (panel) && answer_of (panel) != "");
        return answer_of (panel);
    }
}

/* The pane in a window over two pages, for each test of it */
private Fixture? f;

private void set_up (void* fixture) {
    f = new Fixture ();
}

private void tear_down (void* fixture) {
    f.window.destroy ();
    f = null;
}

private void test_limit_text () {
    assert_cmpstr (Oculus.AskHost.limit_text ("short"), CompareOperator.EQ, "short");

    var text = new StringBuilder ("a");
    for (int i = 0; i < 13000; i++) {
        text.append ("é");
    }
    var cut = Oculus.AskHost.limit_text (text.str);
    assert_true (cut.validate ());
    assert_cmpint (cut.char_count (), CompareOperator.EQ, 12000);
    assert_true (text.str.has_prefix (cut));
}

private void test_page_changes (void* fixture) {
    assert_true (f.ask ("When is high tide?").contains ("high at noon"));

    // A jump within the page is the same page
    unowned Marble.AskPanel panel = f.host.panel;
    script (f.first, "location.hash = 'evening'");
    assert_true (f.first.uri.has_suffix ("#evening"));
    assert_true (f.host.panel == panel);
    assert_cmpstr (answer_of (f.host.panel), CompareOperator.NE, "");

    // Another address, without loading anything
    script (f.first, "history.pushState (null, '', '/moon')");
    assert_cmpstr (answer_of (f.host.panel), CompareOperator.EQ, "");

    // Another document
    f.ask ("And now?");
    load (f.first, "http://page.test/stars");
    assert_cmpstr (answer_of (f.host.panel), CompareOperator.EQ, "");

    // Another tab
    f.ask ("And now?");
    f.current = f.second;
    f.host.page_changed ();
    assert_cmpstr (answer_of (f.host.panel), CompareOperator.EQ, "");

    // The tab left behind no longer matters
    f.ask ("And now?");
    load (f.first, "http://page.test/elsewhere");
    assert_cmpstr (answer_of (f.host.panel), CompareOperator.NE, "");
}

private void test_late_answer (void* fixture) {
    var old = f.host.panel;

    old.ask ("slow one", false);
    wait (300);
    assert_true (busy (old));
    load (f.first, "http://page.test/stars");
    assert_true (f.host.panel != old);
    wait_for (() => !busy (old));
    wait (2000);
    assert_cmpstr (answer_of (old), CompareOperator.EQ, "");
    assert_cmpstr (answer_of (f.host.panel), CompareOperator.EQ, "");
    assert_false (busy (f.host.panel));
}

private void test_selection (void* fixture) {
    f.actions.activate_action ("ask-selection", new Variant.string ("chosen words"));
    assert_true (f.host.shown);
    assert_true (f.actions.get_action_state ("toggle-ask").get_boolean ());
    // Nothing is sent before the person asks
    wait (300);
    assert_cmpstr (answer_of (f.host.panel), CompareOperator.EQ, "");

    var answer = f.ask ("What is this?");
    assert_true (answer.contains ("chosen words"));
    assert_false (answer.contains ("high at noon"));
    // Only the next question is about the selection
    assert_true (f.ask ("And the page?").contains ("high at noon"));

    // A selection from the page that was left is not sent
    f.actions.activate_action ("ask-selection", new Variant.string ("chosen words"));
    load (f.first, "http://page.test/stars");
    assert_false (f.ask ("What is this?").contains ("chosen words"));
}

private Gtk.Button? button_labelled (Gtk.Widget widget, string label) {
    if (widget is Gtk.Button && ((Gtk.Button) widget).label == label) {
        return (Gtk.Button) widget;
    }
    for (var child = widget.get_first_child (); child != null; child = child.get_next_sibling ()) {
        var found = button_labelled (child, label);
        if (found != null) {
            return found;
        }
    }
    return null;
}

private Granite.MessageDialog? translation_dialog () {
    foreach (unowned Gtk.Window window in Gtk.Window.list_toplevels ()) {
        if (window is Granite.MessageDialog && window.visible) {
            return (Granite.MessageDialog) window;
        }
    }
    return null;
}

private void test_translation (void* fixture) {
    f.host.panel.ask ("translate this", false);
    wait_for (() => button_labelled (f.host.panel, "Show Translation") != null);
    // Nothing is shown until the person accepts the card
    assert_null (translation_dialog ());

    // Accepting takes a person's click, which Marble does not let a program make: show what it would show
    var reader = new Oculus.AskPage (new Oculus.ViewScripts (f.host), f.host);
    reader.show_translation.begin ("<b>bonjour</b>");
    wait_for (() => translation_dialog () != null);
    var dialog = translation_dialog ();
    // Shown as it is, not read as markup
    assert_cmpstr (dialog.secondary_text, CompareOperator.EQ, "<b>bonjour</b>");
    assert_false (dialog.secondary_label.use_markup);
    dialog.destroy ();
}

int main (string[] args) {
    TestBus.up ();
    unowned string[] argv = args;
    Gtk.test_init (ref argv);
    Adw.init ();
    // A warning about a missing settings portal is not a failure
    Log.set_always_fatal (LogLevelFlags.LEVEL_CRITICAL | LogLevelFlags.LEVEL_ERROR);

    Subprocess service;
    string dir;
    try {
        dir = DirUtils.make_tmp ("oculus-ask-XXXXXX");
        var socket = Path.build_filename (dir, "api.sock");
        Environment.set_variable ("OCULUS_MODELS_SOCKET", socket, true);
        // Its own output goes nowhere, so that it cannot keep a test harness waiting if this program is killed
        service = new Subprocess (SubprocessFlags.STDIN_PIPE | SubprocessFlags.STDOUT_SILENCE
                                  | SubprocessFlags.STDERR_SILENCE, "python3", "-I",
                                  Test.build_filename (Test.FileType.DIST, "oculus-ask-service.py"), socket);
        wait_for (() => FileUtils.test (socket, FileTest.EXISTS));
    } catch (Error e) {
        error ("%s", e.message);
    }

    Test.add_func ("/oculus/ask/limit-text", test_limit_text);
    var suite = new TestSuite ("ask-pane");
    Fixtures.add (suite, "page-changes", set_up, test_page_changes, tear_down);
    Fixtures.add (suite, "late-answer", set_up, test_late_answer, tear_down);
    Fixtures.add (suite, "selection", set_up, test_selection, tear_down);
    Fixtures.add (suite, "translation", set_up, test_translation, tear_down);
    TestSuite.get_root ().add_suite ((owned) suite);

    var status = Test.run ();

    service.force_exit ();
    FileUtils.unlink (Path.build_filename (dir, "api.sock"));
    DirUtils.remove (dir);
    TestBus.down ();
    return status;
}
