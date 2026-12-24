/*
 *  Copyright © 2004 Christian Persch
 *
 *  This file is part of Epiphany. GPL-3.0-or-later.
 */

namespace Ephy {
    [CCode (has_target = false)]
    private delegate GLib.Type SignalGetTypeFunc ();

    public bool signal_accumulator_object (C.InvocationHint* ihint,
                                           GLib.Value* return_accu,
                                           C.ConstValue* handler_return,
                                           void* accu_data) {
        unowned GLib.Object? object = ((GLib.Value*) handler_return)->get_object ();
        SignalGetTypeFunc get_type = (SignalGetTypeFunc) accu_data;

        if (object != null && object.get_type ().is_a (get_type ())) {
            return_accu->set_object (object);
            return false;
        }

        assert (object == null);
        return true;
    }

    public bool signal_accumulator_string (C.InvocationHint* ihint,
                                           GLib.Value* return_accu,
                                           C.ConstValue* handler_return,
                                           void* accu_data) {
        GLib.Value* value = (GLib.Value*) handler_return;
        C.value_copy ((GLib.Value*) handler_return, return_accu);

        return value->get_string () == null;
    }
}
