/*
 *  Copyright © 2004 Christian Persch
 *
 *  This file is part of Epiphany. GPL-3.0-or-later.
 */

/* EphyLink: something that can be asked to open an address. */
namespace Ephy {
    [Flags]
    public enum LinkFlags {
        NEW_WINDOW,
        NEW_TAB,
        JUMP_TO,
        NEW_TAB_APPEND_AFTER,
        HOME_PAGE,
        TYPED,
        BOOKMARK,
        DONT_PROMPT
    }

    public interface Link : GLib.Object {
        /* The address of the link, the EphyEmbed associated with it and its flags. Returns the EphyEmbed (not owned)
         * where the address has been handled. Run first, so that a connected handler's answer is the result for an
         * implementer that leaves handle_open_link alone.
         */
        [Signal (run = "first")]
        public virtual signal unowned Ephy.Embed? open_link (string? address, Ephy.Embed? embed, LinkFlags flags) {
            return handle_open_link (address, embed, flags);
        }

        /* What "open-link" does in an implementer that opens addresses itself */
        public virtual unowned Ephy.Embed? handle_open_link (string? address, Ephy.Embed? embed, LinkFlags flags) {
            return null;
        }

        /* Triggers the open action. Returns the EphyEmbed where it opened, which the caller does not own. */
        public unowned Ephy.Embed? open (string? address, Ephy.Embed? embed, LinkFlags flags) {
            Ephy.EmbedShellMode mode = Ephy.EmbedShell.get_default ().mode;

            if (mode == Ephy.EmbedShellMode.APPLICATION && address != null && !Ephy.web_application_is_uri_allowed (address))
                return null;

            GLib.debug ("ephy_link_open address \"%s\" parent-embed %p flags %u", address ?? "(null)", embed, flags);

            unowned Ephy.Embed? new_embed = open_link (address, embed, flags);

            return new_embed;
        }
    }

    public LinkFlags link_flags_from_modifiers (Gdk.ModifierType modifiers, bool middle_click) {
        if (middle_click) {
            if (modifiers == Gdk.ModifierType.SHIFT_MASK)
                return LinkFlags.NEW_WINDOW;
            else if (modifiers == 0 || modifiers == Gdk.ModifierType.CONTROL_MASK)
                return LinkFlags.NEW_TAB | LinkFlags.NEW_TAB_APPEND_AFTER;
        } else {
            if (modifiers == (Gdk.ModifierType.ALT_MASK | Gdk.ModifierType.SHIFT_MASK) ||
                modifiers == (Gdk.ModifierType.CONTROL_MASK | Gdk.ModifierType.SHIFT_MASK))
                return LinkFlags.NEW_WINDOW;
            else if (modifiers == Gdk.ModifierType.ALT_MASK || modifiers == Gdk.ModifierType.CONTROL_MASK)
                return LinkFlags.NEW_TAB | LinkFlags.NEW_TAB_APPEND_AFTER | LinkFlags.JUMP_TO;
        }

        return (LinkFlags) 0;
    }
}
