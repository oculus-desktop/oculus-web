/*
 *  Copyright © 2012 Igalia S.L.
 *
 *  This file is part of Epiphany. GPL-3.0-or-later.
 */

/* TODO: don't hardcode the number of encodings in ephy-encodings.vala here! */
private const int NUM_ENCODINGS = 78;

private void test_ephy_encodings_create () {
    var encoding = new Ephy.Encoding ("UTF-8", "Unicode (UTF-8)", Ephy.LanguageGroup.UNICODE);

    assert_nonnull ((void*) encoding);
    assert_cmpstr (encoding.encoding, CompareOperator.EQ, "UTF-8");
    assert_cmpstr (encoding.title, CompareOperator.EQ, "Unicode (UTF-8)");
    assert_cmpstr (encoding.title_elided, CompareOperator.EQ, "Unicode (UTF-8)");
    assert_cmpstr (encoding.collation_key, CompareOperator.EQ, "Unicode (UTF-8)");
    assert_cmpint (encoding.language_groups, CompareOperator.EQ, Ephy.LanguageGroup.UNICODE);
}

private void test_ephy_encodings_get () {
    unowned Ephy.EmbedShell embed_shell = Ephy.EmbedShell.get_default ();

    unowned Ephy.Encodings encodings = embed_shell.get_encodings ();
    assert_nonnull ((void*) encodings);

    GLib.List<weak Ephy.Encoding> all = encodings.get_all ();
    assert_nonnull ((void*) all);
    assert_cmpuint (all.length (), CompareOperator.EQ, NUM_ENCODINGS);

    foreach (unowned Ephy.Encoding encoding in all) {
        assert_nonnull ((void*) encoding);
        assert_true (((Object) encoding) is Ephy.Encoding);
    }
}

int main (string[] args) {
    unowned string[] argv = args;
    Gtk.test_init (ref argv);
    Intl.setlocale (LocaleCategory.ALL, "C.UTF-8");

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
    assert_nonnull ((void*) Ephy.Shell.get_default ());

    Test.add_func ("/src/ephy-encodings/create", test_ephy_encodings_create);
    Test.add_func ("/src/ephy-encodings/get", test_ephy_encodings_get);

    int ret = Test.run ();

    TestC.object_unref ((void*) Ephy.Shell.get_default ());
    Ephy.file_helpers_shutdown ();

    return ret;
}
