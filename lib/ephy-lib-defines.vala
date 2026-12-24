/*
 *  Copyright © the Epiphany developers
 *
 *  This file is part of Epiphany. GPL-3.0-or-later.
 */

[CCode (lower_case_cprefix = "", cprefix = "")]
namespace Defines {
    public const float ZOOM_MINIMAL = 0.30f;
    public const float ZOOM_MAXIMAL = 3.00f;
    public const double ZOOM_IN = -1.0;
    public const double ZOOM_OUT = -2.0;

    public const int EPHY_PROFILE_MIGRATION_VERSION = 42;

    public const string EPHY_BOOKMARKS_FILE = "bookmarks.gvdb";
    public const string EPHY_HISTORY_FILE = "ephy-history.db";

    public const string EPHY_WEB_APP_ICON_NAME = "app-icon.png";

    public const int EPHY_THUMBNAIL_WIDTH = 650;
    public const int EPHY_THUMBNAIL_HEIGHT = 540;
}
