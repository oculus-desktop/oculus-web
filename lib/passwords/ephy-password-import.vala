/*
 *  Copyright © 2020 Jan-Michael Brummer <jan.brummer@tabos.org>
 *
 *  This file is part of Epiphany. GPL-3.0-or-later.
 */

namespace Ephy {
    [CCode (cname = "ChromeType", cprefix = "", has_type_id = false)]
    public enum ChromeType {
        CHROME,
        CHROMIUM,
        CSV
    }

    private const int PASSWORDS_IMPORT_ERROR_PASSWORDS = 1001;

    private GLib.Error passwords_import_error (string message) {
        return new GLib.Error (GLib.Quark.from_string ("EphyPasswordsImportErrorQuark"),
                               PASSWORDS_IMPORT_ERROR_PASSWORDS, "%s", message);
    }

    /* The key Chrome keeps in the keyring */
    private string? get_libsecret_phrase (ChromeType type) {
        unowned string application;

        if (type == ChromeType.CHROME)
            application = "chrome";
        else if (type == ChromeType.CHROMIUM)
            application = "chromium";
        else
            return null;

        var schema = new Secret.Schema ("chrome_libsecret_os_crypt_password_v2", Secret.SchemaFlags.DONT_MATCH_NAME,
                                        "application", Secret.SchemaAttributeType.STRING);

        try {
            char* secret = PasswordsC.password_lookup_sync (schema, null, "application", application);
            if (secret == null)
                return null;

            string phrase = (string) secret;
            phrase = phrase.dup ();
            PasswordsC.password_free (secret);
            return phrase;
        } catch (GLib.Error error) {
            C.warning ("Could not read secret phrase: %s", error.message);
            return null;
        }
    }

    /* Chrome's AES-128-CBC with a key derived by PBKDF2; length is a multiple of the block size. Null when the result
     * is not a password, which is what the wrong key gives. */
    public string? chrome_password_decrypt (uint8* password, int length, string phrase) {
        uint8 iv[16];
        uint8 key[16];
        uint8 salt[9];
        var aes = PasswordsC.Aes128Ctx ();

        if (length < 16)
            return null;

        C.memset (iv, 0x20, 16);
        GLib.Memory.copy (salt, "saltysalt".data, 9);

        PasswordsC.pbkdf2_hmac_sha1 (phrase.length, (uint8*) phrase, 1, 9, salt, 16, key);

        var plain = new uint8[length + 1];
        PasswordsC.aes128_set_decrypt_key (&aes, key);
        PasswordsC.cbc_decrypt (&aes, PasswordsC.AES128_DECRYPT, 16, iv, length, plain, password);

        /* PKCS #7: the last byte says how many padding bytes there are, and each of them holds that number */
        int padding = plain[length - 1];
        if (padding < 1 || padding > 16)
            return null;
        for (int i = length - padding; i < length; i++) {
            if (plain[i] != padding)
                return null;
        }

        int size = length - padding;
        plain[size] = '\0';

        unowned string text = (string) plain;
        if (text.length != size || !text.validate ())
            return null;

        return text.dup ();
    }

    /* The password manager is for the main thread only */
    private void import_login_on_main_thread (PasswordManager manager,
                                              string? origin,
                                              string? target_origin,
                                              string? username,
                                              string password,
                                              string? username_field,
                                              string? password_field) {
        /* The statement's columns do not outlive this row */
        string? held_origin = origin;
        string? held_target_origin = target_origin;
        string? held_username = username;
        string held_password = password;
        string? held_username_field = username_field;
        string? held_password_field = password_field;

        GLib.MainContext.default ().invoke (() => {
            manager.import_login (held_origin, held_target_origin, held_username, held_password,
                                  held_username_field, held_password_field);
            return GLib.Source.REMOVE;
        });
    }

    private bool import_from_chrome (PasswordManager manager, ChromeType type) throws GLib.Error {
        string filename;

        if (type == ChromeType.CHROME)
            filename = GLib.Path.build_filename (GLib.Environment.get_user_config_dir (), "google-chrome", "Default", "Login Data");
        else if (type == ChromeType.CHROMIUM)
            filename = GLib.Path.build_filename (GLib.Environment.get_user_config_dir (), "chromium", "Default", "Login Data");
        else
            return false;

        var connection = new Ephy.SQLiteConnection (Ephy.SQLiteConnectionMode.MEMORY, filename);

        GLib.Error? open_error = null;
        if (!connection.open (&open_error)) {
            C.warning ("Error during opening connection: %s", open_error.message);
            throw passwords_import_error (_("Browser password database could not be opened. Close browser and try again."));
        }

        Ephy.SQLiteStatement? statement;
        try {
            statement = connection.create_statement ("SELECT origin_url, action_url, username_element, username_value, password_element, password_value FROM logins WHERE blacklisted_by_user = 0",
                                                     Ephy.SQLiteStatementLifetime.SHORT_LIVED);
        } catch (GLib.Error error) {
            C.warning ("Could not build password query statement: %s", error.message);
            connection.close ();
            throw passwords_import_error (_("Browser password database could not be opened. Close browser and try again."));
        }

        string? keyring_phrase = null;
        bool keyring_read = false;

        while (true) {
            try {
                if (!statement.step ())
                    break;
            } catch (GLib.Error error) {
                break;
            }

            unowned string? origin = statement.get_column_as_string (0);
            unowned string? target_origin = statement.get_column_as_string (1);
            unowned string? username_field = statement.get_column_as_string (2);
            unowned string? username = statement.get_column_as_string (3);
            unowned string? password_field = statement.get_column_as_string (4);
            uint8* password = statement.get_column_as_blob (5);
            int password_size = statement.get_column_size (5);

            /* Skip unsupported protocols */
            if (origin == null || !origin.has_prefix ("http"))
                continue;

            /* A version prefix, then whole AES blocks: nettle aborts on anything else */
            if (password == null || password_size < 3 || (password_size - 3) % 16 != 0)
                continue;

            unowned string? phrase = null;
            if (GLib.Memory.cmp (password, "v11", 3) == 0) {
                /* V11: System based password manager, we only support libsecret */
                if (!keyring_read) {
                    keyring_phrase = get_libsecret_phrase (type);
                    keyring_read = true;
                }
                phrase = keyring_phrase;
            } else if (GLib.Memory.cmp (password, "v10", 3) == 0) {
                /* V10: Browser based master key: peanuts */
                phrase = "peanuts";
            }

            if (phrase == null)
                continue;

            string? decrypted_password = chrome_password_decrypt (password + 3, password_size - 3, phrase);
            if (decrypted_password == null) {
                C.warning ("Could not decrypt the password for %s", origin);
                continue;
            }

            string? secure_origin = uri_to_security_origin (origin);
            string? secure_target_origin = uri_to_security_origin (target_origin ?? "");

            if (secure_target_origin == null)
                secure_target_origin = secure_origin;

            import_login_on_main_thread (manager, secure_origin, secure_target_origin,
                                         username, decrypted_password, username_field, password_field);
        }

        statement = null;
        connection.close ();

        return true;
    }

    private class PasswordImportChromeData : GLib.Object {
        public ChromeType type;
        public PasswordManager manager;
    }

    /* source_object is nullable: the task has none, and a lambda here would refuse to run */
    private void import_from_chrome_thread (GLib.Task task,
                                            GLib.Object? source_object,
                                            void* task_data,
                                            GLib.Cancellable? cancellable) {
        unowned PasswordImportChromeData data = (PasswordImportChromeData) task_data;

        try {
            task.return_boolean (import_from_chrome (data.manager, data.type));
        } catch (GLib.Error error) {
            task.return_error ((owned) error);
        }
    }

    public void password_import_from_chrome_async (PasswordManager manager,
                                                   ChromeType type,
                                                   [CCode (scope = "async")] owned GLib.AsyncReadyCallback? callback) {
        var task = C.task_new (null, null, (owned) callback);
        var data = new PasswordImportChromeData ();
        data.type = type;
        data.manager = manager;

        task.set_task_data (data.ref (), GLib.Object.unref);

        task.run_in_thread (import_from_chrome_thread);
    }

    public bool password_import_from_chrome_finish (GLib.Object? source_object,
                                                    GLib.AsyncResult result) throws GLib.Error {
        assert (GLib.Task.is_valid (result, source_object));

        return ((GLib.Task) result).propagate_boolean ();
    }

    public class PasswordCsvRow {
        private string[] values = {};

        public unowned string[] fields {
            get { return values; }
        }

        public void add (string field) {
            values += field;
        }
    }

    /* RFC 4180: a quoted field may hold commas, line breaks and doubled quotes; everything else is kept as written */
    public GLib.GenericArray<PasswordCsvRow> password_csv_parse (string csv) {
        var rows = new GLib.GenericArray<PasswordCsvRow> ();
        var row = new PasswordCsvRow ();
        var field = new GLib.StringBuilder ();
        bool quoted = false;     /* inside quotes */
        bool was_quoted = false; /* the field started with a quote */
        char* text = (char*) csv;
        int i = csv.has_prefix ("\xef\xbb\xbf") ? 3 : 0;

        while (true) {
            char c = text[i];

            if (quoted && c != '\0') {
                if (c != '"') {
                    field.append_c (c);
                } else if (text[i + 1] == '"') {
                    field.append_c (c);
                    i++;
                } else {
                    quoted = false;
                }
            } else if (c == ',' || c == '\n' || c == '\r' || c == '\0') {
                /* A blank line is not a row */
                bool blank = c != ',' && row.fields.length == 0 && field.len == 0 && !was_quoted;
                if (!blank)
                    row.add (field.str);
                field.truncate (0);
                was_quoted = false;

                if (c != ',' && !blank) {
                    rows.add (row);
                    row = new PasswordCsvRow ();
                }
                if (c == '\0')
                    break;
            } else if (c == '"' && !was_quoted && field.str.strip () == "") {
                field.truncate (0);
                quoted = true;
                was_quoted = true;
            } else if (!(was_quoted && c == ' ')) {
                field.append_c (c);
            }

            i++;
        }

        return rows;
    }

    public bool password_import_from_csv (PasswordManager manager, string filename) throws GLib.Error {
        string file_string;

        try {
            GLib.FileUtils.get_contents (filename, out file_string);
        } catch (GLib.FileError error) {
            throw new GLib.Error (error.domain, error.code, "%s%s", _("Error in reading CSV file"), error.message);
        }

        var rows = password_csv_parse (file_string);

        for (uint i = 1; i < rows.length; i++) {
            unowned PasswordCsvRow header = rows[0];
            unowned PasswordCsvRow row = rows[i];
            unowned string? url = null;
            unowned string? username = null;
            unowned string? password = null;

            for (int j = 0; j < row.fields.length && j < header.fields.length; j++) {
                string field_name = header.fields[j].strip ();

                if (field_name == "url")
                    url = row.fields[j];
                else if (field_name == "username")
                    username = row.fields[j];
                else if (field_name == "password")
                    password = row.fields[j];
            }

            /* username is optional. URL and password are not. */
            if (url == null) {
                C.warning ("ephy-password-input: ignoring password record with username=%s due to missing URL", username);
                continue;
            }
            if (password == null) {
                C.warning ("ephy-password-input: ignoring password record with URL=%s and username=%s due to missing password", url, username);
                continue;
            }

            GLib.Uri uri;
            try {
                uri = GLib.Uri.parse (url, GLib.UriFlags.NONE);
            } catch (GLib.Error error) {
                C.warning ("ephy-password-input: ignoring password record: failed to parse URL %s: %s", url, error.message);
                continue;
            }

            unowned string scheme = uri.get_scheme ();
            unowned string? host = uri.get_host ();
            int port = uri.get_port ();

            if (host == null) {
                C.warning ("ephy-password-input: ignoring password record: URL %s has no host", url);
                continue;
            }

            string secure_origin = port > 0 ? "%s://%s:%d".printf (scheme, host, port)
                                            : "%s://%s".printf (scheme, host);

            manager.import_login (secure_origin, secure_origin, username, password, null, null);
        }

        return true;
    }
}
