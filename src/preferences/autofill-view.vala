/* -*- Mode: C; tab-width: 2; indent-tabs-mode: nil; c-basic-offset: 2 -*- */
/*
 *  Copyright © 2021-2026 Jan-Michael Brummer <jan.brummer@tabos.org>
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

/* The autofill data page of the preferences, autofill-view.blp */
[CCode (lower_case_csuffix = "autofill_view")]
public sealed class AutoFillView : Adw.NavigationPage {
    private const string[] COUNTRY_CODES = {
        "AF", "AX", "AL", "DZ", "AS", "AD", "AO", "AI", "AQ", "AG", "AR", "AM", "AW", "AU", "AT", "AZ", "BS", "BH",
        "BD", "BB", "BY", "BE", "BZ", "BJ", "BM", "BT", "BO", "BA", "BW", "BV", "BR", "IO", "BN", "BG", "BF", "BI",
        "KH", "CM", "CA", "CV", "KY", "CF", "TD", "CL", "CN", "CX", "CC", "CO", "KM", "CG", "CD", "CK", "CR", "CI",
        "HR", "CU", "CY", "CZ", "DK", "DJ", "DM", "DO", "EC", "EG", "SV", "GQ", "ER", "EE", "ET", "FK", "FO", "FJ",
        "FI", "FR", "GF", "PF", "TF", "GA", "GM", "GE", "DE", "GH", "GI", "GR", "GL", "GD", "GP", "GU", "GT", "GG",
        "GN", "GW", "GY", "HT", "HM", "VA", "HN", "HK", "HU", "IS", "IN", "ID", "IR", "IQ", "IE", "IM", "IL", "IT",
        "JM", "JP", "JE", "JO", "KZ", "KE", "KI", "KP", "KR", "XK", "KW", "KG", "LA", "LV", "LB", "LS", "LR", "LY",
        "LI", "LT", "LU", "MO", "MK", "MG", "MW", "MY", "MV", "ML", "MT", "MH", "MQ", "MR", "MU", "YT", "MX", "FM",
        "MD", "MC", "MN", "MS", "MA", "MZ", "MM", "NA", "NR", "NP", "NL", "AN", "NC", "NZ", "NI", "NE", "NG", "NU",
        "NF", "MP", "NO", "OM", "PK", "PW", "PS", "PA", "PG", "PY", "PE", "PH", "PN", "PL", "PT", "PR", "QA", "RE",
        "RO", "RU", "RW", "SH", "KN", "LC", "PM", "VC", "WS", "SM", "ST", "SA", "SN", "RS", "ME", "SC", "SL", "SG",
        "SK", "SI", "SB", "SO", "ZA", "GS", "ES", "LK", "SD", "SR", "SJ", "SZ", "SE", "CH", "SY", "TW", "TJ", "TZ",
        "TH", "TL", "TG", "TK", "TO", "TT", "TN", "TR", "TM", "TC", "TV", "UG", "UA", "AE", "GB", "US", "UM", "UY",
        "UZ", "VU", "VE", "VN", "VG", "VI", "WF", "EH", "YE", "ZM", "ZW"
    };
    private const string[] COUNTRY_NAMES = {
        "Afghanistan", "Åland Islands", "Albania", "Algeria", "American Samoa", "Andorra", "Angola", "Anguilla",
        "Antarctica", "Antigua and Barbuda", "Argentina", "Armenia", "Aruba", "Australia", "Austria", "Azerbaijan",
        "Bahamas", "Bahrain", "Bangladesh", "Barbados", "Belarus", "Belgium", "Belize", "Benin", "Bermuda", "Bhutan",
        "Bolivia", "Bosnia and Herzegovina", "Botswana", "Bouvet Island", "Brazil", "British Indian Ocean Territory",
        "Brunei Darussalam", "Bulgaria", "Burkina Faso", "Burundi", "Cambodia", "Cameroon", "Canada", "Cape Verde",
        "Cayman Islands", "Central African Republic", "Chad", "Chile", "China", "Christmas Island",
        "Cocos (Keeling) Islands", "Colombia", "Comoros", "Congo", "Congo, Democratic Republic", "Cook Islands",
        "Costa Rica", "Cote D'Ivoire", "Croatia", "Cuba", "Cyprus", "Czech Republic", "Denmark", "Djibouti",
        "Dominica", "Dominican Republic", "Ecuador", "Egypt", "El Salvador", "Equatorial Guinea", "Eritrea",
        "Estonia", "Ethiopia", "Falkland Islands (Malvinas)", "Faroe Islands", "Fiji", "Finland", "France",
        "French Guiana", "French Polynesia", "French Southern Territories", "Gabon", "Gambia", "Georgia", "Germany",
        "Ghana", "Gibraltar", "Greece", "Greenland", "Grenada", "Guadeloupe", "Guam", "Guatemala", "Guernsey",
        "Guinea", "Guinea-Bissau", "Guyana", "Haiti", "Heard Island and Mcdonald Islands",
        "Holy See (Vatican City State)", "Honduras", "Hong Kong", "Hungary", "Iceland", "India", "Indonesia", "Iran",
        "Iraq", "Ireland", "Isle of Man", "Israel", "Italy", "Jamaica", "Japan", "Jersey", "Jordan", "Kazakhstan",
        "Kenya", "Kiribati", "Korea (North)", "Korea (South)", "Kosovo", "Kuwait", "Kyrgyzstan", "Laos", "Latvia",
        "Lebanon", "Lesotho", "Liberia", "Libyan Arab Jamahiriya", "Liechtenstein", "Lithuania", "Luxembourg",
        "Macao", "Macedonia", "Madagascar", "Malawi", "Malaysia", "Maldives", "Mali", "Malta", "Marshall Islands",
        "Martinique", "Mauritania", "Mauritius", "Mayotte", "Mexico", "Micronesia", "Moldova", "Monaco", "Mongolia",
        "Montserrat", "Morocco", "Mozambique", "Myanmar", "Namibia", "Nauru", "Nepal", "Netherlands",
        "Netherlands Antilles", "New Caledonia", "New Zealand", "Nicaragua", "Niger", "Nigeria", "Niue",
        "Norfolk Island", "Northern Mariana Islands", "Norway", "Oman", "Pakistan", "Palau",
        "Palestinian Territory, Occupied", "Panama", "Papua New Guinea", "Paraguay", "Peru", "Philippines",
        "Pitcairn", "Poland", "Portugal", "Puerto Rico", "Qatar", "Reunion", "Romania", "Russian Federation",
        "Rwanda", "Saint Helena", "Saint Kitts and Nevis", "Saint Lucia", "Saint Pierre and Miquelon",
        "Saint Vincent and the Grenadines", "Samoa", "San Marino", "Sao Tome and Principe", "Saudi Arabia", "Senegal",
        "Serbia", "Montenegro", "Seychelles", "Sierra Leone", "Singapore", "Slovakia", "Slovenia", "Solomon Islands",
        "Somalia", "South Africa", "South Georgia and the South Sandwich Islands", "Spain", "Sri Lanka", "Sudan",
        "Suriname", "Svalbard and Jan Mayen", "Swaziland", "Sweden", "Switzerland", "Syrian Arab Republic",
        "Taiwan, Province of China", "Tajikistan", "Tanzania", "Thailand", "Timor-Leste", "Togo", "Tokelau", "Tonga",
        "Trinidad and Tobago", "Tunisia", "Turkey", "Turkmenistan", "Turks and Caicos Islands", "Tuvalu", "Uganda",
        "Ukraine", "United Arab Emirates", "United Kingdom", "United States", "United States Minor Outlying Islands",
        "Uruguay", "Uzbekistan", "Vanuatu", "Venezuela", "Viet Nam", "Virgin Islands, British",
        "Virgin Islands, U.S.", "Wallis and Futuna", "Western Sahara", "Yemen", "Zambia", "Zimbabwe"
    };
    private const string[] CARD_CODES = {
        "A", "M", "D", "V"
    };
    private const string[] CARD_NAMES = {
        "American Express", "Mastercard", "Discover", "Visa"
    };

    private unowned Adw.EntryRow first_name;
    private unowned Adw.EntryRow last_name;
    private unowned Adw.EntryRow full_name;
    private unowned Adw.EntryRow user_name;
    private unowned Adw.EntryRow email;
    private unowned Adw.EntryRow phone;
    private unowned Adw.EntryRow street;
    private unowned Adw.EntryRow organization;
    private unowned Adw.EntryRow postal_code;
    private unowned Adw.EntryRow state;
    private unowned Adw.EntryRow city;
    private unowned Adw.ComboRow country;
    private unowned Adw.ComboRow card_type;
    private unowned Adw.EntryRow card_owner;
    private unowned Adw.EntryRow card_number;

    private GLib.Cancellable? cancellable;

    class construct {
        set_template_from_resource ("/com/oculusdesktop/web/gtk/autofill-view.ui");

        bind_template_callback_full ("on_clear_all", (GLib.Callback) on_clear_all);

        bind_template_child_full ("first_name", false, 0);
        bind_template_child_full ("last_name", false, 0);
        bind_template_child_full ("full_name", false, 0);
        bind_template_child_full ("user_name", false, 0);
        bind_template_child_full ("email", false, 0);
        bind_template_child_full ("phone", false, 0);
        bind_template_child_full ("street", false, 0);
        bind_template_child_full ("organization", false, 0);
        bind_template_child_full ("postal_code", false, 0);
        bind_template_child_full ("state", false, 0);
        bind_template_child_full ("city", false, 0);
        bind_template_child_full ("country", false, 0);
        bind_template_child_full ("card_type", false, 0);
        bind_template_child_full ("card_owner", false, 0);
        bind_template_child_full ("card_number", false, 0);
    }

    construct {
        init_template ();

        first_name = (Adw.EntryRow) get_template_child (typeof (AutoFillView), "first_name");
        last_name = (Adw.EntryRow) get_template_child (typeof (AutoFillView), "last_name");
        full_name = (Adw.EntryRow) get_template_child (typeof (AutoFillView), "full_name");
        user_name = (Adw.EntryRow) get_template_child (typeof (AutoFillView), "user_name");
        email = (Adw.EntryRow) get_template_child (typeof (AutoFillView), "email");
        phone = (Adw.EntryRow) get_template_child (typeof (AutoFillView), "phone");
        street = (Adw.EntryRow) get_template_child (typeof (AutoFillView), "street");
        organization = (Adw.EntryRow) get_template_child (typeof (AutoFillView), "organization");
        postal_code = (Adw.EntryRow) get_template_child (typeof (AutoFillView), "postal_code");
        state = (Adw.EntryRow) get_template_child (typeof (AutoFillView), "state");
        city = (Adw.EntryRow) get_template_child (typeof (AutoFillView), "city");
        country = (Adw.ComboRow) get_template_child (typeof (AutoFillView), "country");
        card_type = (Adw.ComboRow) get_template_child (typeof (AutoFillView), "card_type");
        card_owner = (Adw.EntryRow) get_template_child (typeof (AutoFillView), "card_owner");
        card_number = (Adw.EntryRow) get_template_child (typeof (AutoFillView), "card_number");

        cancellable = new GLib.Cancellable ();

        setup_entry (first_name, Ephy.AutofillField.FIRSTNAME);
        setup_entry (last_name, Ephy.AutofillField.LASTNAME);
        setup_entry (full_name, Ephy.AutofillField.FULLNAME);
        setup_entry (user_name, Ephy.AutofillField.USERNAME);
        setup_entry (email, Ephy.AutofillField.EMAIL);
        setup_entry (phone, Ephy.AutofillField.PHONE);
        setup_entry (street, Ephy.AutofillField.STREET_ADDRESS);
        setup_entry (organization, Ephy.AutofillField.ORGANIZATION);
        setup_entry (postal_code, Ephy.AutofillField.POSTAL_CODE);
        setup_entry (state, Ephy.AutofillField.STATE);
        setup_entry (city, Ephy.AutofillField.CITY);

        var country_model = new Gtk.StringList (null);

        foreach (unowned string name in COUNTRY_NAMES)
            country_model.append (name);

        country.set_model (country_model);
        load_country (this, cancellable);
        country.notify["selected-item"].connect (on_country_selected);

        var card_model = new Gtk.StringList (null);

        foreach (unowned string name in CARD_NAMES)
            card_model.append (name);

        card_type.set_model (card_model);
        load_card_type (this, cancellable);
        card_type.notify["selected-item"].connect (on_card_selected);

        setup_entry (card_owner, Ephy.AutofillField.NAME_ON_CARD);
        setup_entry (card_number, Ephy.AutofillField.CARD_NUMBER);
    }

    public override void dispose () {
        if (cancellable != null) {
            cancellable.cancel ();
            cancellable = null;
        }

        base.dispose ();
    }

    private void setup_entry (Adw.EntryRow row, Ephy.AutofillField field) {
        load_entry (row, field, cancellable);
        connect_changed (row, field);
    }

    // Static, so that the handler does not keep a reference on the view
    private static void connect_changed (Adw.EntryRow row, Ephy.AutofillField field) {
        row.changed.connect ((editable) => {
            Ephy.autofill_storage_set (field, editable.get_text (), null, null);
        });
    }

    private static string? get_value (GLib.AsyncResult res) {
        try {
            return Ephy.autofill_storage_get_finish (res);
        } catch (GLib.Error e) {
            if (!(e is GLib.IOError.CANCELLED))
                C.warning ("Could not get autofill storage data: %s", e.message);
            return null;
        }
    }

    // Static, and with unowned captures, so that a lookup in flight keeps neither the view nor a row alive. After
    // dispose() cancels it, get_value() returns null and neither is touched.
    private static void load_entry (Adw.EntryRow row, Ephy.AutofillField field, GLib.Cancellable? cancellable) {
        unowned Adw.EntryRow target = row;

        Ephy.autofill_storage_get (field, cancellable, (source, res) => get_entry_cb (res, target));
    }

    private static void load_country (AutoFillView view, GLib.Cancellable? cancellable) {
        unowned AutoFillView target = view;

        Ephy.autofill_storage_get (Ephy.AutofillField.COUNTRY, cancellable,
                                   (source, res) => get_country_cb (res, target));
    }

    private static void load_card_type (AutoFillView view, GLib.Cancellable? cancellable) {
        unowned AutoFillView target = view;

        Ephy.autofill_storage_get (Ephy.AutofillField.CARD_TYPE, cancellable,
                                   (source, res) => get_card_cb (res, target));
    }

    private static void get_entry_cb (GLib.AsyncResult res, Adw.EntryRow row) {
        string? value = get_value (res);

        if (value != null)
            row.set_text (value);
    }

    private static void get_country_cb (GLib.AsyncResult res, AutoFillView self) {
        string? value = get_value (res);

        if (value == null)
            return;

        for (int i = 0; i < COUNTRY_NAMES.length; i++) {
            if (COUNTRY_NAMES[i] == value) {
                self.country.set_selected (i);
                break;
            }
        }
    }

    private static void get_card_cb (GLib.AsyncResult res, AutoFillView self) {
        string? value = get_value (res);

        if (value == null)
            return;

        for (int i = 0; i < CARD_NAMES.length; i++) {
            if (CARD_NAMES[i] == value) {
                self.card_type.set_selected (i);
                break;
            }
        }
    }

    private void confirmation_dialog_response_cb () {
        first_name.set_text ("");
        last_name.set_text ("");
        full_name.set_text ("");
        user_name.set_text ("");
        email.set_text ("");
        phone.set_text ("");
        street.set_text ("");
        organization.set_text ("");
        postal_code.set_text ("");
        state.set_text ("");
        city.set_text ("");
        card_owner.set_text ("");
        card_number.set_text ("");

        country.set_selected (0);
        card_type.set_selected (0);
    }

    private static void connect_clear_dialog (Gtk.Dialog dialog, AutoFillView self) {
        AutoFillView view = self;

        dialog.response.connect ((response) => {
            if (response == Response.ACCEPT)
                view.confirmation_dialog_response_cb ();
        });
    }

    private static void on_clear_all (Gtk.Widget widget, AutoFillView self) {
        var dialog = Ephy.message_dialog_new (self, _("Delete All Entries?"),
                                              _("This will clear all locally stored entries, and can not be undone."),
                                              "dialog-warning");

        Ephy.message_dialog_add_button (dialog, _("_Cancel"), Response.CANCEL);
        Ephy.message_dialog_add_button (dialog, _("_Delete"), Response.ACCEPT, "destructive-action");
        connect_clear_dialog (dialog, self);

        Ephy.message_dialog_present (dialog, Response.CANCEL, false);
    }

    private void on_country_selected () {
        uint pos = country.get_selected ();
        Ephy.autofill_storage_set (Ephy.AutofillField.COUNTRY, COUNTRY_NAMES[pos], null, null);
        Ephy.autofill_storage_set (Ephy.AutofillField.COUNTRY_CODE, COUNTRY_CODES[pos], null, null);
    }

    private void on_card_selected () {
        uint pos = card_type.get_selected ();
        Ephy.autofill_storage_set (Ephy.AutofillField.CARD_TYPE_NAME, CARD_NAMES[pos], null, null);
        Ephy.autofill_storage_set (Ephy.AutofillField.CARD_TYPE_CODE, CARD_CODES[pos], null, null);
    }
}

}
