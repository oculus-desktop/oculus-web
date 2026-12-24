/*
 *  Copyright 2021, 2022 vanadiae <vanadiae35@gmail.com>
 *
 *  This file is part of Epiphany. GPL-3.0-or-later.
 */

namespace Ephy {
    /* A search engine that a page advertises: its name, and where its OpenSearch description file is */
    public class OpensearchAutodiscoveryLink : GLib.Object {
        public string name { get; construct; default = ""; }
        public string url { get; construct; default = ""; }

        public OpensearchAutodiscoveryLink (string name, string url) {
            Object (name: name, url: url);
        }

        /* ephy_opensearch_engine_load_from_link_async() and _finish(): fetches the description file and creates a
         * search engine from it. It is declared here because the link is the source object of the operation. */
        [CCode (cname = "ephy_opensearch_engine_load_from_link_async",
                finish_name = "ephy_opensearch_engine_load_from_link_finish")]
        public async SearchEngine load_engine (GLib.Cancellable? cancellable) throws GLib.Error {
            var session = new Soup.Session ();
            session.user_agent = user_agent_get ();

            Soup.Message? msg = new Soup.Message ("GET", url);
            if (msg == null)
                throw new GLib.IOError.INVALID_ARGUMENT (_("Invalid OpenSearch URL"));

            GLib.Bytes bytes;
            try {
                bytes = yield session.send_and_read_async (msg, GLib.Priority.DEFAULT, cancellable);
            } catch (GLib.Error e) {
                /* TRANSLATORS: The %s is the name of the search engine. */
                e.message = _("Couldn't download search engine description file for %s: ").printf (name) + e.message;
                throw e;
            }

            unowned uint8[] content = bytes.get_data ();
            if (content == null) {
                /* TRANSLATORS: The %s is the name of the search engine. */
                throw new GLib.IOError.FAILED (_("Couldn't download search engine description file for %s: file is empty"),
                                               name);
            }

            return opensearch_engine_load_from_data (this, (string) content, content.length);
        }
    }
}
