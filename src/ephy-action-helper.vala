/* -*- Mode: Vala; tab-width: 2; indent-tabs-mode: nil; c-basic-offset: 2 -*- */
/*
 *  Copyright © 2005 Christian Persch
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


private const string SENSITIVITY_KEY = "EphyAction::Sensitivity";

/**
 * Manages the sensitivity of an action with bit flags defined by the user, like the SENS_FLAG_* of
 * ephy-window.vala. The action is not sensitive until it has no flags set, so flags for different events or
 * conditions can be stacked.
 */
public void ephy_action_change_sensitivity_flags (GLib.SimpleAction action, uint flags, bool set) {
    var quark = GLib.Quark.from_string (SENSITIVITY_KEY);
    uint value = (uint) (ulong) action.get_qdata<void*> (quark);

    if (set)
        value |= flags;
    else
        value &= ~flags;

    action.set_qdata<void*> (quark, (void*) (ulong) value);

    action.set_enabled (value == 0);
}
