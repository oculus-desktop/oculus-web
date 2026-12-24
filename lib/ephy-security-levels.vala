/*
 *  Copyright © 2014 Igalia S.L.
 *
 *  This file is part of Epiphany. GPL-3.0-or-later.
 */

namespace Ephy {
    /* TODO: EPHY_SECURITY_LEVEL_WEAK_SECURITY should be implemented for e.g. certs
     * that use SHA1 or RSA 1024, connections that use RC4, connections that required
     * protocol version fallback, servers that did not send the safe renegotiation
     * extension, servers that picked weak DH primes, whatever else turns out to be bad
     * next year, etc. etc. */
    public enum SecurityLevel {
        TO_BE_DETERMINED,
        NO_SECURITY,
        UNACCEPTABLE_CERTIFICATE,
        STRONG_SECURITY,
        LOCAL_PAGE
    }

    /* The icon name for this security level, or null if no icon should be shown. */
    public unowned string? security_level_to_icon_name (SecurityLevel level) {
        switch (level) {
        case SecurityLevel.LOCAL_PAGE:
        case SecurityLevel.TO_BE_DETERMINED:
            return null;
        case SecurityLevel.NO_SECURITY:
        case SecurityLevel.UNACCEPTABLE_CERTIFICATE:
            return "channel-insecure-symbolic";
        case SecurityLevel.STRONG_SECURITY:
            return "channel-secure-symbolic";
        default:
            assert_not_reached ();
        }
    }

    public bool security_level_is_secure (SecurityLevel level) {
        return level >= SecurityLevel.STRONG_SECURITY;
    }
}
