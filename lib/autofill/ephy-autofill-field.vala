/*
 *  Copyright © 2019 Abdullah Alansari
 *
 *  This file is part of Epiphany. GPL-3.0-or-later.
 */

namespace Ephy {
    /*
     * # Description
     * An #EphyAutofillField represents the expected value
     * to be filled in an element which is an HTML input or select element.
     * For example: email, credit card number, etc...
     *
     * # Usage
     * - Matching: as in ephy-autofill-matchers.vala.
     * - Storage: as in ephy-autofill-storage.vala.
     *
     * # Variants
     * Some fields have more than one variant.
     * There are two variants:
     *  1. Specific: most fields are specific.
     *  2. General: represents a hint to use a default specific value.
     *     There are only 4 General fields:
     *      1. @EPHY_AUTOFILL_FIELD_CARD_EXPDATE_MONTH
     *      2. @EPHY_AUTOFILL_FIELD_CARD_EXPDATE_YEAR
     *      3. @EPHY_AUTOFILL_FIELD_CARD_TYPE
     *      4. @EPHY_AUTOFILL_FIELD_COUNTRY
     *
     * For example:
     *  - @EPHY_AUTOFILL_FIELD_COUNTRY_NAME: specific value
     *  - @EPHY_AUTOFILL_FIELD_COUNTRY_CODE: specific value
     *  - @EPHY_AUTOFILL_FIELD_COUNTRY: general value
     *
     * In this case @EPHY_AUTOFILL_FIELD_COUNTRY is used for matching - as in
     * ephy-autofill-matchers.vala. And is also used in ephy_autofill_storage_get()
     * where it returns some default value representing some of the two specific
     * values:
     *  1. @EPHY_AUTOFILL_FIELD_COUNTRY_NAME
     *  2. @EPHY_AUTOFILL_FIELD_COUNTRY_CODE
     * However, specific values are required for example in
     * ephy_autofill_storage_set(). The main reason for this is that only specific
     * values are stored and general values are used to simplify some operations:
     * retrieval, matching, etc...
     * 
     * NOTE: @EphyAutofillField here must be synchronized with the Javascript part
     * in `ephy_autofill.js`.
     */
    [Flags]
    [CCode (cprefix = "EPHY_AUTOFILL_FIELD_", has_type_id = false)]
    public enum AutofillField {
        UNKNOWN = 0,

        FIRSTNAME = (1 << 0),
        LASTNAME = (1 << 1),
        FULLNAME = (1 << 2),
        USERNAME = (1 << 3),
        EMAIL = (1 << 4),
        PHONE = (1 << 5),

        STREET_ADDRESS = (1 << 6),
        COUNTRY_CODE = (1 << 7),
        COUNTRY_NAME = (1 << 8),
        ORGANIZATION = (1 << 9),
        POSTAL_CODE = (1 << 10),
        COUNTRY = (1 << 11),
        STATE = (1 << 12),
        CITY = (1 << 13),

        CARD_EXPDATE_MONTH_MM = (1 << 14),
        CARD_EXPDATE_MONTH_M = (1 << 15),
        CARD_EXPDATE_MONTH = (1 << 16),

        CARD_EXPDATE_YEAR_YYYY = (1 << 17),
        CARD_EXPDATE_YEAR_YY = (1 << 18),
        CARD_EXPDATE_YEAR = (1 << 19),

        CARD_EXPDATE = (1 << 20),
        NAME_ON_CARD = (1 << 21),
        CARD_NUMBER = (1 << 22),

        CARD_TYPE_CODE = (1 << 23),
        CARD_TYPE_NAME = (1 << 24),
        CARD_TYPE = (1 << 25),

        PERSONAL = (FIRSTNAME |
                    LASTNAME |
                    FULLNAME |
                    USERNAME |
                    EMAIL |
                    PHONE |
                    STREET_ADDRESS |
                    COUNTRY_CODE |
                    COUNTRY_NAME |
                    ORGANIZATION |
                    POSTAL_CODE |
                    COUNTRY |
                    STATE |
                    CITY),

        CARD = (CARD_EXPDATE_MONTH_MM |
                CARD_EXPDATE_MONTH_M |
                CARD_EXPDATE_MONTH |
                CARD_EXPDATE_YEAR_YYYY |
                CARD_EXPDATE_YEAR_YY |
                CARD_EXPDATE_YEAR |
                CARD_EXPDATE |
                NAME_ON_CARD |
                CARD_NUMBER |
                CARD_TYPE_CODE |
                CARD_TYPE_NAME |
                CARD_TYPE),

        GENERAL = (CARD_EXPDATE_MONTH |
                   CARD_EXPDATE_YEAR |
                   CARD_TYPE |
                   COUNTRY),

        SPECIFIC = ~GENERAL;
    }

    /* NOTE: EphyAutofillFillChoice must be synchronized with the Javascript part in `ephy_autofill.js`. */
    [CCode (cprefix = "EPHY_AUTOFILL_FILL_CHOICE_", has_type_id = false)]
    public enum AutofillFillChoice {
        FORM_PERSONAL = 0,
        FORM_ALL = 1,
        ELEMENT = 2
    }
}
