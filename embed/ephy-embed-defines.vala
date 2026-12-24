/*
 *  Copyright © the Epiphany developers
 *
 *  This file is part of Epiphany. GPL-3.0-or-later.
 */

[CCode (lower_case_cprefix = "", cprefix = "")]
namespace Defines {
    public const string EPHY_ABOUT_SCHEME = "ephy-about";
    public const int EPHY_ABOUT_SCHEME_LEN = 10;
    public const string EPHY_VIEW_SOURCE_SCHEME = "view-source";
    public const string EPHY_READER_SCHEME = "ephy-reader";
    public const string EPHY_READER_SCRIPT_WORLD_NAME = "ephy-readability-world";
    public const string USER_STYLESHEET_FILENAME = "user-stylesheet.css";
    public const string USER_JAVASCRIPT_FILENAME = "user-javascript.js";
    /* Titles of the blank and new tab pages */
    public const string BLANK_PAGE_TITLE = N_("Blank page");
    public const string NEW_TAB_PAGE_TITLE = N_("New Tab");
    public const int FAVICON_SIZE = 16;
    public const string EPHY_WEB_VIEW_NON_SEARCH_REGEX = "(^[0-9]+\\.[0-9]+\\.[0-9]+\\.[0-9](:[0-9]+)?.*$|^::[0-9a-f:]*$|^[0-9a-f:]+:[0-9a-f:]*$|^https?://[^/\\.[:space:]]+.*$|^about:.*$|^ephy-about:.*$|^data:.*$|^file:.*$|^inspector://.*$|^webkit://.*$|^ephy-resource://.*$|^view-source:.*$|^ephy-reader:.*$)";
    public const string EPHY_WEB_VIEW_DOMAIN_REGEX = "^localhost(\\.[^[:space:]]+)?(:\\d+)?(:[0-9]+)?(/.*)?$|^[^\\.[:space:]]+\\.[^\\.[:space:]]+.*$|";
}
