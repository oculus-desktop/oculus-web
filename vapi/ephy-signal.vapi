[CCode (cheader_filename = "glib-object.h")]
namespace EphySignal {
    [CCode (cname = "GSignalAccumulator", has_target = false)]
    public delegate bool Accumulator (void* hint, GLib.Value* accumulated, GLib.Value* handler_return, void* data);
    [CCode (cname = "g_signal_new")]
    public static uint create (string name, GLib.Type itype, GLib.SignalFlags flags, uint class_offset, Accumulator? accumulator, void* accu_data, void* marshaller, GLib.Type return_type, uint n_params, ...);
}
