/*
 *  Copyright © the Epiphany developers
 *
 *  This file is part of Epiphany. GPL-3.0-or-later.
 */

/* The settings schemas and keys, and the enums they use. data/com.oculusdesktop.web.enums.xml lists the values of the
 * enums for the schema; keep the two the same. */

namespace Ephy {
    public enum PrefsReaderFontStyle {
        SANS,
        SERIF
    }

    [CCode (cprefix = "EPHY_PREFS_READER_COLORS_")]
    public enum PrefsReaderColorScheme {
        LIGHT,
        DARK
    }

    public enum PrefsRestoreSessionPolicy {
        ALWAYS,
        CRASHED
    }

    public enum PrefsUITabsBarVisibilityPolicy {
        ALWAYS,
        MORE_THAN_ONE,
        NEVER
    }

    public enum PrefsWebHardwareAccelerationPolicy {
        ALWAYS,
        NEVER
    }
}

[CCode (lower_case_cprefix = "", cprefix = "")]
namespace Prefs {
    public const string EPHY_PREFS_UI_SCHEMA = "com.oculusdesktop.web.ui";
    public const string EPHY_PREFS_UI_EXPAND_TABS_BAR = "expand-tabs-bar";
    public const string EPHY_PREFS_UI_TABS_BAR_VISIBILITY_POLICY = "tabs-bar-visibility-policy";
    public const string EPHY_PREFS_UI_KEEP_WINDOW_OPEN = "keep-window-open";
    public const string EPHY_PREFS_UI_BOTTOM_URL_BAR = "bottom-url-bar";
    public const string EPHY_PREFS_UI_WEBKIT_FEATURES_PANEL = "webkit-features-page";
    public const string EPHY_PREFS_UI_WEBKIT_INTERNAL_FEATURES = "webkit-features-page-show-internal";
    public const string EPHY_PREFS_READER_SCHEMA = "com.oculusdesktop.web.reader";
    public const string EPHY_PREFS_READER_FONT_STYLE = "font-style";
    public const string EPHY_PREFS_READER_COLOR_SCHEME = "color-scheme";
    public const string EPHY_PREFS_STATE_SCHEMA = "com.oculusdesktop.web.state";
    public const string EPHY_PREFS_STATE_DOWNLOAD_DIR = "download-dir";
    public const string EPHY_PREFS_STATE_RECENT_ENCODINGS = "recent-encodings";
    public const string EPHY_PREFS_STATE_WINDOW_POSITION = "window-position";
    public const string EPHY_PREFS_STATE_WINDOW_SIZE = "window-size";
    public const string EPHY_PREFS_STATE_IS_MAXIMIZED = "is-maximized";
    public const string EPHY_PREFS_WEB_SCHEMA = "com.oculusdesktop.web.web";
    public const string EPHY_PREFS_WEB_FONT_MIN_SIZE = "min-font-size";
    public const string EPHY_PREFS_WEB_LANGUAGE = "language";
    public const string EPHY_PREFS_WEB_USE_GNOME_FONTS = "use-gnome-fonts";
    public const string EPHY_PREFS_WEB_SANS_SERIF_FONT = "sans-serif-font";
    public const string EPHY_PREFS_WEB_SERIF_FONT = "serif-font";
    public const string EPHY_PREFS_WEB_MONOSPACE_FONT = "monospace-font";
    public const string EPHY_PREFS_WEB_ENABLE_USER_CSS = "enable-user-css";
    public const string EPHY_PREFS_WEB_ENABLE_USER_JS = "enable-user-js";
    public const string EPHY_PREFS_WEB_ENABLE_POPUPS = "enable-popups";
    public const string EPHY_PREFS_WEB_ENABLE_SPELL_CHECKING = "enable-spell-checking";
    public const string EPHY_PREFS_WEB_USER_AGENT = "user-agent";
    public const string EPHY_PREFS_WEB_DEFAULT_ENCODING = "default-encoding";
    public const string EPHY_PREFS_WEB_ENABLE_ADBLOCK = "enable-adblock";
    public const string EPHY_PREFS_WEB_REMEMBER_PASSWORDS = "remember-passwords";
    public const string EPHY_PREFS_WEB_ENABLE_SITE_SPECIFIC_QUIRKS = "enable-site-specific-quirks";
    public const string EPHY_PREFS_WEB_ENABLE_ITP = "enable-itp";
    public const string EPHY_PREFS_WEB_ENABLE_WEBSITE_DATA_STORAGE = "enable-website-data-storage";
    public const string EPHY_PREFS_WEB_DEFAULT_ZOOM_LEVEL = "default-zoom-level";
    public const string EPHY_PREFS_WEB_ENABLE_AUTOSEARCH = "enable-autosearch";
    public const string EPHY_PREFS_WEB_ENABLE_MOUSE_GESTURES = "enable-mouse-gestures";
    public const string EPHY_PREFS_WEB_LAST_UPLOAD_DIRECTORY = "last-upload-directory";
    public const string EPHY_PREFS_WEB_LAST_DOWNLOAD_DIRECTORY = "last-download-directory";
    public const string EPHY_PREFS_WEB_HARDWARE_ACCELERATION_POLICY = "hardware-acceleration-policy";
    public const string EPHY_PREFS_WEB_ASK_ON_DOWNLOAD = "ask-on-download";
    public const string EPHY_PREFS_WEB_SWITCH_TO_NEW_TAB = "switch-to-new-tab";
    public const string EPHY_PREFS_WEB_SHOW_DEVELOPER_ACTIONS = "show-developer-actions";
    public const string EPHY_PREFS_WEB_ALWAYS_SHOW_FULL_URL = "always-show-full-url";
    public const string EPHY_PREFS_WEB_ENABLE_NAVIGATION_GESTURES = "enable-navigation-gestures";
    public const string EPHY_PREFS_WEB_AUTOFILL_DATA = "autofill-data";
    public const string EPHY_PREFS_WEB_AUTO_OPEN_SCHEMES = "auto-open-schemes";
    public const string EPHY_PREFS_WEB_READER_MODE_ZOOM_LEVEL = "reader-mode-zoom-level";
    public const string EPHY_PREFS_WEB_ENABLE_COOKIE_BANNER = "enable-cookie-banner";
    public const string EPHY_PREFS_SCHEMA = "com.oculusdesktop.web";
    public const string EPHY_PREFS_HOMEPAGE_URL = "homepage-url";
    public const string EPHY_PREFS_NEW_WINDOWS_IN_TABS = "new-windows-in-tabs";
    public const string EPHY_PREFS_WARN_ON_CLOSE_UNSUBMITTED_DATA = "warn-on-close-unsubmitted-data";
    public const string EPHY_PREFS_ENABLE_CARET_BROWSING = "enable-caret-browsing";
    public const string EPHY_PREFS_RESTORE_SESSION_POLICY = "restore-session-policy";
    public const string EPHY_PREFS_RESTORE_SESSION_DELAYING_LOADS = "restore-session-delaying-loads";
    public const string EPHY_PREFS_CONTENT_FILTERS = "content-filters";
    public const string EPHY_PREFS_SEARCH_ENGINES = "search-engine-providers";
    public const string EPHY_PREFS_DEFAULT_SEARCH_ENGINE = "default-search-engine";
    public const string EPHY_PREFS_ASK_FOR_DEFAULT = "ask-for-default";
    public const string EPHY_PREFS_START_IN_INCOGNITO_MODE = "start-in-incognito-mode";
    public const string EPHY_PREFS_ACTIVE_CLEAR_DATA_ITEMS = "active-clear-data-items";
    public const string EPHY_PREFS_INCOGNITO_SEARCH_ENGINE = "incognito-search-engine";
    public const string EPHY_PREFS_USE_SEARCH_SUGGESTIONS = "use-search-suggestions";
    public const string EPHY_PREFS_LOCKDOWN_SCHEMA = "com.oculusdesktop.web.lockdown";
    public const string EPHY_PREFS_LOCKDOWN_FULLSCREEN = "disable-fullscreen";
    public const string EPHY_PREFS_LOCKDOWN_ARBITRARY_URL = "disable-arbitrary-url";
    public const string EPHY_PREFS_LOCKDOWN_BOOKMARK_EDITING = "disable-bookmark-editing";
    public const string EPHY_PREFS_LOCKDOWN_HISTORY = "disable-history";
    public const string EPHY_PREFS_LOCKDOWN_SAVE_TO_DISK = "disable-save-to-disk";
    public const string EPHY_PREFS_LOCKDOWN_PRINTING = "disable-printing";
    public const string EPHY_PREFS_LOCKDOWN_QUIT = "disable-quit";
    public const string EPHY_PREFS_LOCKDOWN_CONTEXT_MENU = "disable-context-menu";
    public const string EPHY_PREFS_WEB_APP_SCHEMA = "com.oculusdesktop.web.webapp";
    public const string EPHY_PREFS_WEB_APP_ADDITIONAL_URLS = "additional-urls";
    public const string EPHY_PREFS_WEB_APP_SHOW_NAVIGATION_BUTTONS = "show-navigation-buttons";
    public const string EPHY_PREFS_WEB_APP_RUN_IN_BACKGROUND = "run-in-background";
    public const string EPHY_PREFS_WEB_APP_SYSTEM = "system";

    /* The keys copied to a new web app's settings */
    public const string[] ephy_prefs_web_schema = {
        EPHY_PREFS_WEB_FONT_MIN_SIZE,
        EPHY_PREFS_WEB_LANGUAGE,
        EPHY_PREFS_WEB_USE_GNOME_FONTS,
        EPHY_PREFS_WEB_SANS_SERIF_FONT,
        EPHY_PREFS_WEB_SERIF_FONT,
        EPHY_PREFS_WEB_MONOSPACE_FONT,
        EPHY_PREFS_WEB_ENABLE_USER_CSS,
        EPHY_PREFS_WEB_ENABLE_USER_JS,
        EPHY_PREFS_WEB_ENABLE_POPUPS,
        EPHY_PREFS_WEB_ENABLE_SPELL_CHECKING,
        EPHY_PREFS_WEB_USER_AGENT,
        EPHY_PREFS_WEB_DEFAULT_ENCODING,
        EPHY_PREFS_WEB_ENABLE_ADBLOCK,
        EPHY_PREFS_WEB_REMEMBER_PASSWORDS,
        EPHY_PREFS_WEB_ENABLE_SITE_SPECIFIC_QUIRKS,
        EPHY_PREFS_WEB_ENABLE_ITP,
        EPHY_PREFS_WEB_ENABLE_WEBSITE_DATA_STORAGE,
        EPHY_PREFS_WEB_DEFAULT_ZOOM_LEVEL,
        EPHY_PREFS_WEB_ENABLE_AUTOSEARCH,
        EPHY_PREFS_WEB_ENABLE_MOUSE_GESTURES,
        EPHY_PREFS_WEB_LAST_UPLOAD_DIRECTORY,
        EPHY_PREFS_WEB_LAST_DOWNLOAD_DIRECTORY,
        EPHY_PREFS_WEB_HARDWARE_ACCELERATION_POLICY,
        EPHY_PREFS_WEB_ASK_ON_DOWNLOAD,
        EPHY_PREFS_WEB_SWITCH_TO_NEW_TAB,
        EPHY_PREFS_WEB_SHOW_DEVELOPER_ACTIONS,
        EPHY_PREFS_WEB_ALWAYS_SHOW_FULL_URL,
        EPHY_PREFS_WEB_AUTOFILL_DATA,
        EPHY_PREFS_WEB_READER_MODE_ZOOM_LEVEL
    };
    public const string[] ephy_prefs_state_schema = {
        EPHY_PREFS_STATE_DOWNLOAD_DIR,
        EPHY_PREFS_STATE_RECENT_ENCODINGS,
        EPHY_PREFS_STATE_WINDOW_POSITION,
        EPHY_PREFS_STATE_WINDOW_SIZE,
        EPHY_PREFS_STATE_IS_MAXIMIZED
    };
}
