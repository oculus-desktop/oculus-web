/*
 *  Copyright © 2012 Igalia S.L.
 *
 *  This file is part of Epiphany. GPL-3.0-or-later.
 */

private void test_ephy_embed_shell_web_view_created () {
    unowned Ephy.EmbedShell embed_shell = Ephy.EmbedShell.get_default ();
    bool web_view_created = false;

    embed_shell.web_view_created.connect ((view) => {
        web_view_created = true;
    });

    Gtk.Widget view = Ephy.WebView.new_view ();
    assert_nonnull (view);
    assert_true (web_view_created);
}

int main (string[] args) {
    TestBus.up ();
    unowned string[] argv = args;
    Gtk.test_init (ref argv);

    Ephy.debug_init ();

    try {
        if (!Ephy.file_helpers_init (null, Ephy.FileHelpersFlags.TESTING_MODE | Ephy.FileHelpersFlags.ENSURE_EXISTS)) {
            debug ("Something wrong happened with ephy_file_helpers_init()");
            return -1;
        }
    } catch (Error e) {
        debug ("Something wrong happened with ephy_file_helpers_init()");
        return -1;
    }

    Ephy.Shell._create_instance (Ephy.EmbedShellMode.TEST);
    try {
        Ephy.EmbedShell.get_default ().register (null);
    } catch (Error e) {
    }

    Test.add_func ("/embed/ephy-embed-shell/web-view-created", test_ephy_embed_shell_web_view_created);

    int ret = Test.run ();

    TestC.object_unref ((void*) Ephy.EmbedShell.get_default ());
    Ephy.file_helpers_shutdown ();
    TestBus.down ();

    return ret;
}
