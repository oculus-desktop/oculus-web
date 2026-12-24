/*
 *  Copyright © 2007 Xan Lopez
 *
 *  This file is part of Epiphany.
 *
 *  Epiphany is free software: you can redistribute it and/or modify
 *  it under the terms of the GNU General Public License as published by
 *  the Free Software Foundation, either version 3 of the License, or
 *  (at your option) any later version.
 *
 *  Epiphany is distributed in the hope that it will be useful,
 *  but WITHOUT ANY WARRANTY; without even the implied warranty of
 *  MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 *  GNU General Public License for more details.
 *
 *  You should have received a copy of the GNU General Public License
 *  along with Epiphany.  If not, see <http://www.gnu.org/licenses/>.
 */

/* The vtable is filled in by C (EphyWindow), by member name. The two properties supply get_is_popup,
 * get_active_child and set_active_child. */
[CCode (type_cname = "EphyEmbedContainerInterface")]
public interface Ephy.EmbedContainer : GLib.Object {
    public abstract bool is_popup { get; construct set; }
    public abstract Ephy.Embed active_child { get; set; }

    /* Inserts child after parent, or at position if parent is null. Returns child's new position. */
    public abstract int add_child (Ephy.Embed child, Ephy.Embed? parent, int position, bool set_active, bool pinned);

    public abstract void remove_child (Ephy.Embed child);

    public abstract GLib.List<weak Ephy.Embed> get_children ();

    public abstract uint get_n_children ();
}
