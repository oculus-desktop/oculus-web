/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * SPDX-FileCopyrightText: 2026 Oculus Desktop
 *
 * Ask in a real browser window: "Ask About Selection" in the page's menu, and nothing of it in a private window. Run
 * with the argument "private" for the latter.
 */

private bool private_mode = false;

private void wait (uint milliseconds) {
    var loop = new MainLoop ();
    Timeout.add (milliseconds, () => {
        loop.quit ();
        return Source.REMOVE;
    });
    loop.run ();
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

/* The "Ask About Selection" item of the menu the window makes for a right click with @selected text */
private WebKit.ContextMenuItem? ask_item (WebKit.WebView view, string? selected, bool password) {
    var menu = new WebKit.ContextMenu ();
    var data = new VariantDict ();
    if (selected != null) {
        data.insert_value ("SelectedText", new Variant.string (selected));
    }
    data.insert_value ("IsPassword", new Variant.boolean (password));
    menu.set_user_data (data.end ());

    var hit = (WebKit.HitTestResult) Object.new (typeof (WebKit.HitTestResult),
                                                 "context", (uint) WebKit.HitTestResultContext.DOCUMENT);
    bool handled = false;
    Signal.emit_by_name (view, "context-menu", menu, hit, out handled);

    foreach (unowned WebKit.ContextMenuItem item in menu.get_items ()) {
        unowned Action? action = item.get_gaction ();
        if (action != null && action.get_name () == "ask-selection") {
            return item;
        }
    }
    return null;
}

private void test_menu () {
    var window = new Ephy.Window ();
    unowned Ephy.Embed embed = Ephy.Shell.get_default ().new_tab (window, null, (Ephy.NewTabFlags) 0);
    window.present ();
    wait (1000);
    unowned WebKit.WebView view = embed.web_view;

    if (private_mode) {
        assert_null (find (window, typeof (Oculus.AskHost)));
        assert_null (ask_item (view, "chosen words", false));
        window.destroy ();
        return;
    }

    var host = (Oculus.AskHost) find (window, typeof (Oculus.AskHost));
    assert_nonnull (host);
    assert_null (ask_item (view, null, false));
    assert_null (ask_item (view, "secret", true));

    var item = ask_item (view, "chosen words", false);
    assert_nonnull (item);
    assert_false (host.shown);
    item.get_gaction ().activate (new Variant.string ("chosen words"));
    assert_true (host.shown);

    /* The window tells the pane when another tab comes to the front */
    unowned Marble.AskPanel panel = host.panel;
    Ephy.Shell.get_default ().new_tab (window, embed, Ephy.NewTabFlags.JUMP);
    wait (500);
    assert_true (host.panel != panel);

    window.destroy ();
}

int main (string[] args) {
    private_mode = args.length > 1 && args[1] == "private";

    string directory;
    try {
        directory = DirUtils.make_tmp ("oculus-ask-window-XXXXXX");
    } catch (FileError e) {
        error ("%s", e.message);
    }
    /* Before GTK looks up its folders */
    Environment.set_variable ("XDG_DATA_HOME", directory, true);
    Environment.set_variable ("XDG_CONFIG_HOME", directory, true);
    Environment.set_variable ("XDG_CACHE_HOME", directory, true);
    var socket = Path.build_filename (directory, "api.sock");
    Environment.set_variable ("OCULUS_MODELS_SOCKET", socket, true);

    TestBus.up ();
    unowned string[] argv = args;
    Gtk.test_init (ref argv);

    Subprocess service;
    try {
        service = new Subprocess (SubprocessFlags.STDIN_PIPE | SubprocessFlags.STDOUT_SILENCE
                                  | SubprocessFlags.STDERR_SILENCE,
                                  "python3", "-I", Test.build_filename (Test.FileType.DIST, "oculus-ask-service.py"), socket);
    } catch (Error e) {
        error ("%s", e.message);
    }
    for (int i = 0; i < 500 && !FileUtils.test (socket, FileTest.EXISTS); i++) {
        wait (20);
    }
    Log.set_always_fatal (LogLevelFlags.LEVEL_CRITICAL | LogLevelFlags.LEVEL_ERROR);
    Ephy.debug_init ();
    try {
        if (!Ephy.file_helpers_init (Path.build_filename (directory, "profile"), Ephy.FileHelpersFlags.ENSURE_EXISTS)) {
            return 1;
        }
    } catch (Error e) {
        return 1;
    }
    Ephy.Shell._create_instance (private_mode ? Ephy.EmbedShellMode.INCOGNITO : Ephy.EmbedShellMode.BROWSER);
    Ephy.Shell.get_default ().set_flags (ApplicationFlags.NON_UNIQUE);
    try {
        Ephy.Shell.get_default ().register (null);
    } catch (Error e) {
        assert_no_error (e);
    }

    Test.add_func ("/oculus/ask/menu", test_menu);
    int result = Test.run ();

    service.force_exit ();
    Ephy.file_helpers_shutdown ();
    TestBus.down ();
    return result;
}
