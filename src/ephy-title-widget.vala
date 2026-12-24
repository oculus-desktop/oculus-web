/*
 *  Copyright © 2016 Igalia S.L.
 *
 *  This file is part of Epiphany. GPL-3.0-or-later.
 */

namespace Ephy {
    /* What shows the address and security state in the header bar: EphyLocationEntry or EphyTitleBox */
    [CCode (type_cname = "EphyTitleWidgetInterface")]
    public interface TitleWidget : Gtk.Widget {
        public abstract string? address { get; set; }
        public abstract Ephy.SecurityLevel security_level { get; set; }
    }
}
