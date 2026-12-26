/*
 *  Copyright © 2013 Igalia S.L.
 *
 *  This file is part of Epiphany. GPL-3.0-or-later.
 */

namespace TestUtils {
    private uint web_view_ready_counter = 0;
    private ulong web_view_created_id = 0;

    public uint get_web_view_ready_counter () {
        return web_view_ready_counter;
    }

    public void check_ephy_web_view_address (Ephy.WebView view, string address) {
        assert_cmpstr (view.get_address (), CompareOperator.EQ, address);
    }

    public void check_ephy_embed_address (Ephy.Embed embed, string address) {
        check_ephy_web_view_address (embed.web_view, address);
    }

    private void wait_until_load_is_committed_on (WebKit.WebView web_view, MainLoop loop) {
        ulong id = 0;

        id = web_view.load_changed.connect ((view, status) => {
            if (status == WebKit.LoadEvent.COMMITTED) {
                web_view_ready_counter--;
                /* Copies, as disconnecting frees this closure's data */
                MainLoop main_loop = loop;
                SignalHandler.disconnect (view, id);

                if (web_view_ready_counter == 0)
                    main_loop.quit ();
            }
        });
    }

    public MainLoop setup_ensure_web_views_are_loaded () {
        web_view_ready_counter = 0;

        var loop = new MainLoop ();
        web_view_created_id = Ephy.EmbedShell.get_default ().web_view_created.connect ((view) => {
            web_view_ready_counter++;
            wait_until_load_is_committed_on (view, loop);
        });

        return loop;
    }

    public void ensure_web_views_are_loaded (MainLoop loop) {
        if (web_view_ready_counter != 0)
            loop.run ();

        SignalHandler.disconnect (Ephy.EmbedShell.get_default (), web_view_created_id);
        assert_cmpuint (web_view_ready_counter, CompareOperator.EQ, 0);
    }

    public MainLoop setup_wait_until_load_is_committed (Ephy.WebView view) {
        web_view_ready_counter = 1;

        var loop = new MainLoop ();
        wait_until_load_is_committed_on (view, loop);

        return loop;
    }

    public void wait_until_load_is_committed (MainLoop loop) {
        if (web_view_ready_counter != 0)
            loop.run ();

        assert_cmpuint (web_view_ready_counter, CompareOperator.EQ, 0);
    }

    public bool log_fatal_func (string? log_domain, LogLevelFlags log_levels, string message) {
        if (message.contains ("secret storage") ||
            message.contains ("portal") ||
            /* No notification service on a test bus, when a download finishes */
            message.contains ("unable to send notifications") ||
            message.contains ("Inhibit") ||
            /* Nor a session manager or portal to hold off logging out for a download */
            message.contains ("session inhibitor") ||
            message.contains ("accessibility bus") ||
            message.contains ("a11y bus") ||
            message.contains ("Can't connect") ||
            message.contains ("Fontconfig") ||
            message.contains ("font-dirs.xml") ||
            message.contains ("DRI3") ||
            message.contains ("EGL"))
            return false;

        return true;
    }
}
