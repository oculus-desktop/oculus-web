/*
 *  Copyright © 2017 Gabriel Ivascu <gabrielivascu@gnome.org>
 *
 *  This file is part of Epiphany. GPL-3.0-or-later.
 */

namespace Ephy {
    private string? cached_user_agent = null;

    public unowned string user_agent_get () {
        if (cached_user_agent != null)
            return cached_user_agent;

        cached_user_agent = settings_get (Prefs.EPHY_PREFS_WEB_SCHEMA).get_string (Prefs.EPHY_PREFS_WEB_USER_AGENT);
        if (cached_user_agent != null && cached_user_agent != "")
            return cached_user_agent;

        var settings = new WebKit.Settings ();
        cached_user_agent = settings.get_user_agent ();

        return cached_user_agent;
    }
}
