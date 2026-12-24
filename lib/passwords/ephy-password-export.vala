/*
 *  Copyright © 2024 Harshavardhan Navalli
 *
 *  This file is part of Epiphany. GPL-3.0-or-later.
 */

namespace Ephy {
    private string escape_csv_field (string field) {
        bool must_escape = field.index_of_char (' ') >= 0 ||
                           field.index_of_char (',') >= 0 ||
                           field.index_of_char ('"') >= 0 ||
                           field.index_of_char ('\n') >= 0 ||
                           field.index_of_char ('\r') >= 0;

        if (!must_escape)
            return field;

        return "\"" + field.replace ("\"", "\"\"") + "\"";
    }

    private void append_csv_field (GLib.StringBuilder csv, string? field) {
        if (field != null)
            csv.append (escape_csv_field (field));
    }

    /* The host of the record's origin, as the entry's name */
    private string? get_export_name (PasswordRecord record) {
        unowned string? origin = record.get_origin ();
        if (origin == null)
            return null;

        try {
            var uri = GLib.Uri.parse (origin, GLib.UriFlags.NONE);
            return uri.get_host ();
        } catch (GLib.Error error) {
            return null;
        }
    }

    public string password_csv_format (GLib.List<PasswordRecord> records) {
        var csv = new GLib.StringBuilder ("name,url,username,password,note\n");

        foreach (unowned PasswordRecord record in records) {
            append_csv_field (csv, get_export_name (record));
            csv.append_c (',');
            append_csv_field (csv, record.get_target_origin ());
            csv.append_c (',');
            append_csv_field (csv, record.username);
            csv.append_c (',');
            append_csv_field (csv, record.password);
            /* There are no notes */
            csv.append (",\n");
        }

        return csv.str;
    }

    public void password_export (PasswordManager manager,
                                 string filename,
                                 GLib.Cancellable? cancellable,
                                 [CCode (scope = "async")] owned GLib.AsyncReadyCallback? callback) {
        var task = C.task_new (manager, cancellable, (owned) callback);
        var file = GLib.File.new_for_path (filename);

        manager.query (null, null, null, null, null, null, false, cancellable, (object, result) => {
            GLib.List<PasswordRecord> records;

            try {
                records = manager.query_finish (result);
            } catch (GLib.Error error) {
                task.return_error ((owned) error);
                return;
            }

            var bytes = new GLib.Bytes (password_csv_format (records).data);

            file.replace_contents_bytes_async.begin (bytes, null, false, GLib.FileCreateFlags.NONE, cancellable,
                                                     (file_object, file_result) => {
                try {
                    file.replace_contents_async.end (file_result, null);
                    task.return_boolean (true);
                } catch (GLib.Error error) {
                    task.return_error (new GLib.Error (error.domain, error.code, "%s%s",
                                                       _("Error in exporting passwords to a CSV file"), error.message));
                }
            });
        });
    }

    public bool passwords_export_finish (PasswordManager manager, GLib.AsyncResult result) throws GLib.Error {
        assert (GLib.Task.is_valid (result, manager));

        return ((GLib.Task) result).propagate_boolean ();
    }
}
