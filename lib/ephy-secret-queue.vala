/*
 *  This file is part of Epiphany. GPL-3.0-or-later.
 */

/* libsecret's file backend, which sandboxed apps get, holds a mutex from the start of a write until the
 * main loop has finished it, and locks it again, on the main thread, in every other operation. So one
 * operation at a time, or the application deadlocks. Every use of the keyring goes through this one queue,
 * from the main thread. */

namespace Ephy {
    /* Starts one asynchronous operation, whose end calls secret_queue_done() */
    public delegate void SecretStart ();

    private class SecretRequest {
        public SecretStart start;
        public bool drop_at_quit;
        public GLib.Object? tag;
    }

    private GLib.Queue<SecretRequest>? secret_requests;
    private SecretRequest? secret_running;
    private uint secret_follow_ups;
    private bool secret_flushing;

    /* A follow-up is the next step of the operation that is running, such as the write after its read: it
     * goes before everything that is waiting. */
    public void secret_queue_push (owned SecretStart start,
                                   bool drop_at_quit,
                                   bool follow_up = false,
                                   GLib.Object? tag = null) {
        if (secret_requests == null)
            secret_requests = new GLib.Queue<SecretRequest> ();

        var request = new SecretRequest ();
        request.start = (owned) start;
        request.drop_at_quit = drop_at_quit;
        request.tag = tag;

        if (follow_up)
            secret_requests.push_nth ((owned) request, (int) secret_follow_ups++);
        else
            secret_requests.push_tail ((owned) request);

        secret_start_next ();
    }

    /* The tag of the last request still waiting to start */
    public unowned GLib.Object? secret_queue_get_last_tag () {
        if (secret_requests == null || secret_requests.is_empty ())
            return null;

        unowned SecretRequest last = secret_requests.peek_tail ();
        return last.tag;
    }

    private void secret_start_next () {
        while (secret_running == null && !secret_requests.is_empty ()) {
            var request = secret_requests.pop_head ();
            if (secret_flushing && request.drop_at_quit)
                continue;

            secret_follow_ups = 0;
            secret_running = (owned) request;
            secret_running.start ();
        }
    }

    public void secret_queue_done () {
        secret_running = null;
        secret_start_next ();
    }

    /* Writes are queued, so whatever is left when the application quits is waited for, or it is lost. Reads
     * nobody will see the answer to are dropped. */
    public void secret_queue_flush () {
        secret_flushing = true;

        /* Not for ever: a keyring may be waiting to be unlocked */
        bool timed_out = false;
        uint timeout_id = GLib.Timeout.add_seconds (10, () => {
            timed_out = true;
            return GLib.Source.CONTINUE;
        });
        while (secret_running != null && !timed_out)
            GLib.MainContext.default ().iteration (true);
        GLib.Source.remove (timeout_id);

        secret_flushing = false;
    }
}
