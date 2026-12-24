/*
 *  Copyright © 2011 Igalia S.L.
 *
 *  This file is part of Epiphany. GPL-3.0-or-later.
 */

namespace Ephy {
    private class Vma {
        public string? perms;
        public string? major;
        public string? minor;
        public string? shared_clean;
        public string? shared_dirty;
        public string? private_clean;
        public string? private_dirty;
    }

    private class PermEntry {
        public uint shared_clean;
        public uint shared_dirty;
        public uint private_clean;
        public uint private_dirty;
    }

    private enum SMapsProcess {
        EPIPHANY,
        WEB,
        PLUGIN,
        OTHER
    }

    [CCode (cname = "EphySMaps", lower_case_csuffix = "smaps")]
    public sealed class SMaps : GLib.Object {
        private GLib.Regex header;
        private GLib.Regex detail;

        construct {
            /* Prepare the regexps for the smaps file. */
            try {
                header = new GLib.Regex ("^([0-9a-f]+)-([0-9a-f]+) (....) ([0-9a-f]+) (..):(..) (\\d+) *(.*)$",
                                         GLib.RegexCompileFlags.OPTIMIZE);
                detail = new GLib.Regex ("^(.*): +(\\d+) kB", GLib.RegexCompileFlags.OPTIMIZE);
            } catch (GLib.RegexError e) {
                assert_not_reached ();
            }
        }

        public SMaps () {
            GLib.Object ();
        }

        private static unowned string process_name (SMapsProcess process) {
            switch (process) {
            case SMapsProcess.EPIPHANY:
                return "Browser";
            case SMapsProcess.WEB:
                return "Web Process";
            case SMapsProcess.PLUGIN:
                return "Plugin Process";
            default:
                assert_not_reached ();
            }
        }

        private static void add_to_perm_entry (GLib.HashTable<string, PermEntry> hash, Vma entry) {
            PermEntry? value = hash.lookup (entry.perms);
            if (value == null) {
                value = new PermEntry ();
                hash.insert (entry.perms, value);
            }

            uint number = 0;
            C.sscanf (entry.shared_clean, "%u", &number);
            value.shared_clean += number;
            C.sscanf (entry.shared_dirty, "%u", &number);
            value.shared_dirty += number;
            C.sscanf (entry.private_clean, "%u", &number);
            value.private_clean += number;
            C.sscanf (entry.private_dirty, "%u", &number);
            value.private_dirty += number;
        }

        private static void print_vma_table (GLib.StringBuilder str, GLib.HashTable<string, PermEntry> hash, string caption) {
            const string[] PERMS = { "r-xp", "rw-p", "r--p", "---p", "r--s" };
            const string[] LABELS = { "Code", "Data", "Read-only Data", "", "" };
            var totals = new PermEntry ();

            str.append_printf ("<table class=\"memory-table\"><caption>%s</caption><colgroup><colgroup span=\"2\" align=\"center\"><colgroup span=\"2\" align=\"center\"><colgroup><thead><tr><th><th colspan=\"2\">Shared</th><th colspan=\"2\">Private</th><th></tr></thead>", caption);
            str.append ("<tbody><tr><td></td><td>Clean</td><td>Dirty</td><td>Clean</td><td>Dirty</td><td></td></tr>");
            for (int i = 0; i < PERMS.length; i++) {
                unowned PermEntry? entry = hash.lookup (PERMS[i]);
                if (entry == null)
                    continue;

                str.append_printf ("<tbody><tr><td>%s</td><td>%u</td><td>%u</td><td>%u</td><td>%u</td><td>%s</td></tr>",
                                   PERMS[i], entry.shared_clean, entry.shared_dirty, entry.private_clean, entry.private_dirty, LABELS[i]);
                totals.shared_clean += entry.shared_clean;
                totals.shared_dirty += entry.shared_dirty;
                /* As it always was: private dirty counted twice, private clean not at all */
                totals.private_dirty += entry.private_dirty;
                totals.private_dirty += entry.private_dirty;
            }
            str.append_printf ("<tbody><tr><td>Total:</td><td>%u kB</td><td>%u kB</td><td>%u kB</td><td>%u kB</td><td></td></tr>",
                               totals.shared_clean, totals.shared_dirty, totals.private_clean, totals.private_dirty);
            str.append ("</table>");
        }

        private void pid_to_html (GLib.StringBuilder str, int pid, SMapsProcess process) {
            var file = GLib.File.new_for_path ("/proc/%u/smaps".printf (pid));
            GLib.FileInputStream stream;
            try {
                stream = file.read (null);
            } catch (GLib.Error e) {
                /* This is not GNU/Linux, do nothing. */
                return;
            }

            var data_stream = new GLib.DataInputStream (stream);
            var vma_entries = new GLib.GenericArray<Vma> ();
            Vma? vma = null;

            while (true) {
                string? line = null;
                try {
                    line = data_stream.read_line (null, null);
                } catch (GLib.IOError e) {
                }
                if (line == null)
                    break;

                GLib.MatchInfo match_info;
                if (header.match (line, 0, out match_info)) {
                    if (vma != null)
                        vma_entries.add (vma);

                    vma = new Vma ();
                    vma.perms = match_info.fetch (3);
                    vma.major = match_info.fetch (5);
                    vma.minor = match_info.fetch (6);
                    continue;
                }

                if (detail.match (line, 0, out match_info) && vma != null) {
                    string name = match_info.fetch (1);

                    if (name == "Shared_Clean")
                        vma.shared_clean = match_info.fetch (2);
                    else if (name == "Shared_Dirty")
                        vma.shared_dirty = match_info.fetch (2);
                    else if (name == "Private_Clean")
                        vma.private_clean = match_info.fetch (2);
                    else if (name == "Private_Dirty")
                        vma.private_dirty = match_info.fetch (2);
                }
            }

            if (vma != null)
                vma_entries.add (vma);

            var anon_hash = new GLib.HashTable<string, PermEntry> (str_hash, str_equal);
            var mapped_hash = new GLib.HashTable<string, PermEntry> (str_hash, str_equal);

            for (uint i = 0; i < vma_entries.length; i++) {
                unowned Vma entry = vma_entries[i];

                if (entry.major != "00" && entry.minor != "00")
                    add_to_perm_entry (anon_hash, entry);
                else
                    add_to_perm_entry (mapped_hash, entry);
            }

            str.append_printf ("<h2>%s</h2>", process_name (process));

            /* Anon table. */
            print_vma_table (str, anon_hash, "Anonymous memory");

            /* Mapped table. */
            print_vma_table (str, mapped_hash, "Mapped memory");
        }

        private static int pid_from_proc_name (string name) {
            for (int i = 0; name[i] != '\0'; i++) {
                if (!name[i].isdigit ())
                    return 0;
            }

            return (int) int64.parse (name);
        }

        private static int parent_pid (int pid) {
            string data;
            try {
                GLib.FileUtils.get_contents ("/proc/%u/stat".printf (pid), out data);
            } catch (GLib.FileError e) {
                return 0;
            }

            int p = data.index_of_char (')');
            if (p < 0)
                return 0;

            /* Skip whitespace + state + whitespace. */
            return (int) int64.parse (data.offset (p + 3));
        }

        private static SMapsProcess process_of (int pid) {
            string data;
            try {
                GLib.FileUtils.get_contents ("/proc/%u/cmdline".printf (pid), out data);
            } catch (GLib.FileError e) {
                return SMapsProcess.OTHER;
            }

            int p = data.index_of_char (' ');
            if (p >= 0)
                data = data.substring (0, p);

            string name = GLib.Path.get_basename (data);
            if (name == "WebKitWebProcess")
                return SMapsProcess.WEB;
            if (name == "WebKitPluginProcess")
                return SMapsProcess.PLUGIN;

            return SMapsProcess.OTHER;
        }

        private void pid_children_to_html (GLib.StringBuilder str, int parent) {
            GLib.Dir proc;
            try {
                proc = GLib.Dir.open ("/proc/", 0);
            } catch (GLib.FileError e) {
                return;
            }

            unowned string? name;
            while ((name = proc.read_name ()) != null) {
                if (name == "self")
                    continue;

                int pid = pid_from_proc_name (name);
                if (pid == 0 || pid == parent)
                    continue;

                if (parent_pid (pid) != parent)
                    continue;

                var process = process_of (pid);
                if (process != SMapsProcess.OTHER)
                    pid_to_html (str, pid, process);
            }
        }

        public string to_html () {
            var str = new GLib.StringBuilder ("<body>");
            int pid = C.getpid ();

            pid_to_html (str, pid, SMapsProcess.EPIPHANY);
            pid_children_to_html (str, pid);

            str.append ("</body>");

            return str.str;
        }
    }
}
