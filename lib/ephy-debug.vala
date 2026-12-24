/*
 *  Copyright © 2003 Marco Pesenti Gritti
 *
 *  This file is part of Epiphany. GPL-3.0-or-later.
 */

/* Epiphany's debugging and profiling facilities: EPHY_LOG_MODULES, EPHY_PROFILE_MODULES and EPHY_DEBUG_BREAK. */

namespace Ephy {
    private class Profiler {
        public GLib.Timer timer = new GLib.Timer ();
        public string name;
        public string module;

        public Profiler (string name, string module) {
            this.name = name;
            this.module = module;
            timer.start ();
        }
    }

    private unowned string? debug_break = null;
    private GLib.HashTable<string, Profiler>? profilers = null;
    private string[]? profile_modules = null;
    private bool profile_all_modules;
    private string[]? log_modules = null;
    private bool log_all_modules;

    private string[]? debug_build_modules (string name, out bool is_all) {
        is_all = false;

        unowned string? env = GLib.Environment.get_variable (name);
        if (env == null)
            return null;

        if (env == "all") {
            is_all = true;
            return null;
        }

        return env.split (":", -1);
    }

    private void debug_log_module (string? log_domain, GLib.LogLevelFlags log_level, string message) {
        bool should_log = log_all_modules;

        if (!log_all_modules && log_modules == null)
            return;

        if (log_modules != null) {
            foreach (unowned string module in log_modules) {
                if (message.contains (module)) {
                    should_log = true;
                    break;
                }
            }
        }

        if (should_log)
            GLib.print ("%s\n", message);
    }

    private void debug_trap_handler (string? log_domain, GLib.LogLevelFlags log_level, string message) {
        GLib.Log.default_handler (log_domain, log_level, message);

        if (debug_break != null &&
            (log_level & (GLib.LogLevelFlags.LEVEL_WARNING | GLib.LogLevelFlags.LEVEL_ERROR |
                          GLib.LogLevelFlags.LEVEL_CRITICAL | GLib.LogLevelFlags.FLAG_FATAL)) != 0) {
            if (debug_break == "suspend") {
                /* the suspend case is first because we wanna send the signal before
                 * other threads have had a chance to get too far from the state that
                 * caused this assertion (in case they happen to have been involved).
                 */
                GLib.print ("Suspending program; attach with the debugger.\n");
                C.raise (C.SIGSTOP);
            } else if (debug_break == "stack") {
                GLib.on_error_stack_trace (GLib.Environment.get_prgname ());
            } else if (debug_break == "trap") {
                GLib.breakpoint ();
            } else if (debug_break == "warn") {
                /* default behaviour only */
            } else if (debug_break != "") {
                GLib.print ("Unrecognised value of EPHY_DEBUG_BREAK env var: %s!\n", debug_break);
            }
        }
    }

    private bool debug_should_profile (string module) {
        /* Happens on builddir != srcdir builds */
        unowned string basename = module;
        int slash = module.last_index_of_char ('/');
        if (slash >= 0)
            basename = module.offset (slash + 1);

        foreach (unowned string m in profile_modules) {
            if (m == basename)
                return true;
        }

        return false;
    }

    /* Sets criticals to fatal unless otherwise specified by `G_DEBUG`. */
    public void debug_set_fatal_criticals () {
        if (GLib.Environment.get_variable ("G_DEBUG") == null)
            GLib.Log.set_always_fatal (GLib.LogLevelFlags.LEVEL_CRITICAL);
    }

    public void profiler_start (string name, string module) {
        if (profilers == null)
            profilers = new GLib.HashTable<string, Profiler> (str_hash, str_equal);

        if (!profile_all_modules && (profile_modules == null || !debug_should_profile (module)))
            return;

        profilers.insert (name, new Profiler (name, module));
    }

    public void profiler_stop (string name) {
        if (profilers == null)
            return;

        Profiler? profiler = profilers.lookup (name);
        if (profiler == null)
            return;

        profilers.remove (name);

        double seconds = profiler.timer.elapsed (null);
        GLib.print ("[ %s ] %s %f s elapsed\n", profiler.module, profiler.name, seconds);
    }

    public void debug_init () {
        log_modules = debug_build_modules ("EPHY_LOG_MODULES", out log_all_modules);
        GLib.Log.set_handler (Config.G_LOG_DOMAIN, GLib.LogLevelFlags.LEVEL_DEBUG, debug_log_module);

        profile_modules = debug_build_modules ("EPHY_PROFILE_MODULES", out profile_all_modules);

        debug_break = GLib.Environment.get_variable ("EPHY_DEBUG_BREAK");
        GLib.Log.set_default_handler (debug_trap_handler);
    }
}
