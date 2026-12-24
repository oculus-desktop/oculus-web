/* -*- Mode: Vala; tab-width: 2; indent-tabs-mode: nil; c-basic-offset: 2 -*- */
/*
 *  Copyright © 2019 Jan-Michael Brummer <jan.brummer@tabos.org>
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


namespace Ephy {
    public enum FaviconType {
        SHOW_MISSING_PLACEHOLDER,
        NO_MISSING_PLACEHOLDER
    }
}

public bool is_desktop_pantheon () {
    unowned string? desktop = GLib.Environment.get_variable ("XDG_CURRENT_DESKTOP");

    return desktop != null && desktop.contains ("Pantheon");
}

public bool is_desktop_gnome () {
    unowned string? desktop = GLib.Environment.get_variable ("XDG_CURRENT_DESKTOP");

    return desktop != null && desktop.contains ("GNOME");
}

public unowned string? ephy_get_fallback_favicon_name (string? uri, Ephy.FaviconType type) {
    if (uri != null) {
        if (uri.has_prefix ("ephy-about:overview") || uri.has_prefix ("about:overview")) {
            if (type == Ephy.FaviconType.NO_MISSING_PLACEHOLDER)
                return null;
            return "view-grid-symbolic";
        } else if (uri.has_prefix ("ephy-about:newtab") || uri.has_prefix ("about:newtab")) {
            return null;
        } else if (uri.has_prefix ("ephy-about:") || uri.has_prefix ("about:")) {
            return "ephy-webpage-symbolic";
        }
    }

    return null;
}
