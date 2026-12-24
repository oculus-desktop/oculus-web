/*
 *  Copyright © 2017 Gabriel Ivascu <gabrielivascu@gnome.org>
 *
 *  This file is part of Epiphany. GPL-3.0-or-later.
 */

namespace Ephy {
    /* One saved login. The property names are those of Firefox's login records. */
    public sealed class PasswordRecord : GLib.Object {
        public string? id { get; set construct; }
        /* Despite its name, a security origin (scheme + host + port) */
        public string? hostname { get; set construct; }
        /* Also a security origin, that of the form's target */
        public string? formSubmitURL { get; set construct; }
        public string? username { get; set construct; }
        public string? password { get; set construct; }
        public string? usernameField { get; set construct; }
        public string? passwordField { get; set construct; }
        public uint64 timeCreated { get; set construct; }
        public uint64 timePasswordChanged { get; set construct; }

        private int64 server_time_modified;

        public PasswordRecord (string? id,
                               string? origin,
                               string? target_origin,
                               string? username,
                               string? password,
                               string? username_field,
                               string? password_field,
                               uint64 time_created,
                               uint64 time_password_changed) {
            assert (id != null && id != "");

            GLib.Object (id: id,
                         hostname: origin,
                         formSubmitURL: target_origin,
                         username: username,
                         password: password,
                         usernameField: username_field,
                         passwordField: password_field,
                         timeCreated: time_created,
                         timePasswordChanged: time_password_changed);
        }

        public PasswordRecord copy () {
            var record = new PasswordRecord (id, hostname, formSubmitURL, username, password,
                                             usernameField, passwordField, timeCreated, timePasswordChanged);
            record.server_time_modified = server_time_modified;
            return record;
        }

        public unowned string? get_origin () {
            return hostname;
        }

        public unowned string? get_target_origin () {
            return formSubmitURL;
        }

        public unowned string? get_username_field () {
            return usernameField;
        }

        public unowned string? get_password_field () {
            return passwordField;
        }

        public uint64 get_time_password_changed () {
            return timePasswordChanged;
        }

        public int64 get_server_time_modified () {
            return server_time_modified;
        }

        public void set_server_time_modified (int64 server_time_modified) {
            this.server_time_modified = server_time_modified;
        }
    }
}
