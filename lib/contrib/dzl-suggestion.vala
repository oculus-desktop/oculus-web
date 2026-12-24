/*
 *  Copyright (C) 2017 Christian Hergert <chergert@redhat.com>
 *
 *  This file was part of libdazzle. LGPL-2.1-or-later.
 */

namespace Dzl {
    [CCode (cname = "g_signal_new_class_handler", cheader_filename = "glib-object.h")]
    private extern uint signal_new_class_handler (string name, GLib.Type itype, GLib.SignalFlags flags,
                                                  GLib.Callback class_handler, EphySignal.Accumulator accumulator,
                                                  void* accu_data, void* marshaller, GLib.Type return_type,
                                                  uint n_params, ...);
    [CCode (cname = "g_signal_accumulator_first_wins", cheader_filename = "glib-object.h")]
    private extern bool signal_first_wins (void* hint, GLib.Value* accumulated, GLib.Value* handler_return, void* data);

    private uint suggest_suffix_signal;
    private uint replace_typed_text_signal;

    private static string? suggest_suffix_handler (Suggestion self, string typed_text) {
        return self.do_suggest_suffix (typed_text);
    }

    private static string? replace_typed_text_handler (Suggestion self, string typed_text) {
        return self.do_replace_typed_text (typed_text);
    }

    public class Suggestion : GLib.Object {
        private string? _id;
        private string? _title;
        private string? _subtitle;
        /* interned strings */
        private unowned string? _icon_name;
        private unowned string? _secondary_icon_name;

        public string? id {
            get { return _id; }
            set {
                if (_id != value) {
                    _id = value;
                    notify_property ("id");
                }
            }
        }

        public GLib.Icon? icon {
            [CCode (cname = "dzl_suggestion_get_icon_property")]
            owned get { return dup_icon (); }
        }

        public string? icon_name {
            get { return _icon_name; }
            set {
                unowned string? name = intern (value);
                if ((void*) _icon_name != (void*) name) {
                    _icon_name = name;
                    notify_property ("icon-name");
                }
            }
        }

        public GLib.Icon? secondary_icon {
            [CCode (cname = "dzl_suggestion_get_secondary_icon_property")]
            owned get { return dup_secondary_icon (); }
        }

        public string? secondary_icon_name {
            get { return _secondary_icon_name; }
            set {
                unowned string? name = intern (value);
                if ((void*) _secondary_icon_name != (void*) name) {
                    _secondary_icon_name = name;
                    notify_property ("secondary-icon-name");
                }
            }
        }

        public string? title {
            get { return _title; }
            set {
                if (_title != value) {
                    _title = value;
                    notify_property ("title");
                }
            }
        }

        public string? subtitle {
            get { return _subtitle; }
            set {
                if (_subtitle != value) {
                    _subtitle = value;
                    notify_property ("subtitle");
                }
            }
        }

        static construct {
            /* Vala signals cannot have an accumulator */
            suggest_suffix_signal =
                signal_new_class_handler ("suggest-suffix", typeof (Suggestion), GLib.SignalFlags.RUN_LAST,
                                          (GLib.Callback) suggest_suffix_handler, signal_first_wins, null, null,
                                          typeof (string), 1, typeof (string));
            replace_typed_text_signal =
                signal_new_class_handler ("replace-typed-text", typeof (Suggestion), GLib.SignalFlags.RUN_LAST,
                                          (GLib.Callback) replace_typed_text_handler, signal_first_wins, null, null,
                                          typeof (string), 1, typeof (string));
        }

        public Suggestion () {
            Object ();
        }

        private static unowned string? intern (string? value) {
            if (value == null)
                return null;
            return GLib.Quark.from_string (value).to_string ();
        }

        /* Text to append to typed_text to make clearer what activating this suggestion does, or null */
        public string? suggest_suffix (string typed_text) {
            string? result = null;
            GLib.Signal.emit (this, suggest_suffix_signal, 0, typed_text, out result);
            return result;
        }

        /* The text that best represents the suggestion, to put in the entry instead of typed_text, or null */
        public string? replace_typed_text (string? typed_text) {
            string? result = null;
            GLib.Signal.emit (this, replace_typed_text_signal, 0, typed_text, out result);
            return result;
        }

        /* The class handlers of the signals */
        public virtual string? do_suggest_suffix (string typed_text) {
            return null;
        }

        public virtual string? do_replace_typed_text (string typed_text) {
            return null;
        }

        [CCode (cname = "dzl_suggestion_get_icon", vfunc_name = "get_icon")]
        public virtual GLib.Icon? dup_icon () {
            return icon_from_name (_icon_name);
        }

        [CCode (cname = "dzl_suggestion_get_secondary_icon", vfunc_name = "get_secondary_icon")]
        public virtual GLib.Icon? dup_secondary_icon () {
            return icon_from_name (_secondary_icon_name);
        }

        private static GLib.Icon? icon_from_name (string? name) {
            if (name == null)
                return null;

            try {
                return GLib.Icon.new_for_string (name);
            } catch (GLib.Error e) {
                return null;
            }
        }

        /* For subclasses that draw their own icon, such as a favicon. The surface is borrowed. */
        public virtual unowned Cairo.Surface? get_icon_surface (Gtk.Widget? widget) {
            return null;
        }

        public virtual unowned Cairo.Surface? get_secondary_icon_surface (Gtk.Widget? widget) {
            return null;
        }
    }
}
