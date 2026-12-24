/*
 *  Copyright © 2019 Abdullah Alansari
 *
 *  This file is part of Epiphany. GPL-3.0-or-later.
 */

/* The autofill values, one keyring item per field */

namespace Ephy {
    /* libsecret's variadic functions, taking an ordinary GAsyncReadyCallback */
    [CCode (cname = "secret_password_clear", cheader_filename = "libsecret/secret.h")]
    private extern void autofill_password_clear (Secret.Schema schema, GLib.Cancellable? cancellable,
                                                 [CCode (delegate_target = false)] GLib.AsyncReadyCallback? callback,
                                                 void* user_data, ...);
    [CCode (cname = "secret_password_lookup", cheader_filename = "libsecret/secret.h")]
    private extern void autofill_password_lookup (Secret.Schema schema, GLib.Cancellable? cancellable,
                                                  [CCode (delegate_target = false)] GLib.AsyncReadyCallback? callback,
                                                  void* user_data, ...);
    [CCode (cname = "secret_password_store", cheader_filename = "libsecret/secret.h")]
    private extern void autofill_password_store (Secret.Schema schema, string? collection, string label, string password,
                                                 GLib.Cancellable? cancellable,
                                                 [CCode (delegate_target = false)] GLib.AsyncReadyCallback? callback,
                                                 void* user_data, ...);
    [CCode (cname = "secret_password_store_finish", cheader_filename = "libsecret/secret.h")]
    private extern bool autofill_password_store_finish (GLib.AsyncResult result) throws GLib.Error;
    [CCode (cname = "secret_password_lookup_finish", cheader_filename = "libsecret/secret.h")]
    private extern string? autofill_password_lookup_finish (GLib.AsyncResult result) throws GLib.Error;

    private enum AutofillOperation {
        LOOKUP,
        STORE,
        CLEAR
    }

    private class AutofillRequest : GLib.Object {
        public AutofillOperation operation;
        public unowned string key;
        public unowned string label;
        public string value;
        public GLib.Cancellable? cancellable;
        public GLib.AsyncReadyCallback? callback;
    }

    private AutofillRequest? autofill_running;

    private Secret.Schema? autofill_schema;

    private unowned Secret.Schema get_autofill_schema () {
        if (autofill_schema == null) {
            autofill_schema = new Secret.Schema ("org.epiphany.autofill", Secret.SchemaFlags.NONE,
                                                 "key", Secret.SchemaAttributeType.STRING);
        }

        return autofill_schema;
    }

    /* The keyring attribute and item label of a field; general fields use their default specific one */
    private unowned string? autofill_key_and_label (AutofillField field, out unowned string? label) {
        switch (field) {
        case AutofillField.FIRSTNAME:
            label = "Oculus Web Autofill - Firstname";
            return "firstname";
        case AutofillField.LASTNAME:
            label = "Oculus Web Autofill - Lastname";
            return "lastname";
        case AutofillField.FULLNAME:
            label = "Oculus Web Autofill - Fullname";
            return "fullname";
        case AutofillField.USERNAME:
            label = "Oculus Web Autofill - Username";
            return "username";
        case AutofillField.EMAIL:
            label = "Oculus Web Autofill - Email";
            return "email";
        case AutofillField.PHONE:
            label = "Oculus Web Autofill - Phone";
            return "phone";
        case AutofillField.CARD_EXPDATE_MONTH_MM:
        case AutofillField.CARD_EXPDATE_MONTH:
            label = "Oculus Web Autofill - Credit Card Month Expiration Date - MM";
            return "credit-card-expdate-month-mm";
        case AutofillField.CARD_EXPDATE_MONTH_M:
            label = "Oculus Web Autofill - Credit Card Month Expiration Date - M";
            return "credit-card-expdate-month-m";
        case AutofillField.CARD_EXPDATE_YEAR_YYYY:
        case AutofillField.CARD_EXPDATE_YEAR:
            label = "Oculus Web Autofill - Credit Card Year Expiration Date - YYYY";
            return "credit-card-expdate-year-yyyy";
        case AutofillField.CARD_EXPDATE_YEAR_YY:
            label = "Oculus Web Autofill - Credit Card Year Expiration Date - YY";
            return "credit-card-expdate-year-yy";
        case AutofillField.CARD_EXPDATE:
            label = "Oculus Web Autofill - Credit Card Expiration Date";
            return "credit-card-expdate";
        case AutofillField.NAME_ON_CARD:
            label = "Oculus Web Autofill - Credit Card Name on Card";
            return "credit-card-name-on-card";
        case AutofillField.CARD_NUMBER:
            label = "Oculus Web Autofill - Credit Card Number";
            return "credit-card-number";
        case AutofillField.CARD_TYPE_NAME:
        case AutofillField.CARD_TYPE:
            label = "Oculus Web Autofill - Credit Card Type Name";
            return "credit-card-type-name";
        case AutofillField.CARD_TYPE_CODE:
            label = "Oculus Web Autofill - Credit Card Type Code";
            return "credit-card-type-code";
        case AutofillField.STREET_ADDRESS:
            label = "Oculus Web Autofill - Street Address";
            return "street-address";
        case AutofillField.COUNTRY_CODE:
            label = "Oculus Web Autofill - Country Code";
            return "country-code";
        case AutofillField.COUNTRY_NAME:
        case AutofillField.COUNTRY:
            label = "Oculus Web Autofill - Country Name";
            return "country-name";
        case AutofillField.ORGANIZATION:
            label = "Oculus Web Autofill - Organization";
            return "organization";
        case AutofillField.POSTAL_CODE:
            label = "Oculus Web Autofill - Postal Code";
            return "postal-code";
        case AutofillField.STATE:
            label = "Oculus Web Autofill - State";
            return "state";
        case AutofillField.CITY:
            label = "Oculus Web Autofill - City";
            return "city";
        default:
            label = null;
            return null;
        }
    }

    private void autofill_start (AutofillRequest request) {
        autofill_running = request;

        unowned Secret.Schema schema = get_autofill_schema ();
        switch (request.operation) {
        case AutofillOperation.LOOKUP:
            autofill_password_lookup (schema, request.cancellable, autofill_request_done, null,
                                      "key", request.key, null);
            break;
        case AutofillOperation.STORE:
            autofill_password_store (schema, secret_utils_get_collection (), request.label, request.value,
                                     request.cancellable, autofill_request_done, null, "key", request.key, null);
            break;
        case AutofillOperation.CLEAR:
            autofill_password_clear (schema, request.cancellable, autofill_request_done, null,
                                     "key", request.key, null);
            break;
        }
    }

    private void autofill_request_done (GLib.Object? source_object, GLib.AsyncResult result) {
        var request = (owned) autofill_running;

        if (request.callback != null)
            request.callback (source_object, result);

        secret_queue_done ();
    }

    private void autofill_queue (AutofillOperation operation,
                                 AutofillField field,
                                 string? value,
                                 GLib.Cancellable? cancellable,
                                 owned GLib.AsyncReadyCallback? callback) {
        unowned string? label;
        unowned string? key = autofill_key_and_label (field, out label);
        if (key == null)
            return;

        /* Typing stores on every key: only the last value of a waiting store matters */
        if (operation == AutofillOperation.STORE && callback == null) {
            unowned AutofillRequest? last = secret_queue_get_last_tag () as AutofillRequest;
            if (last != null && last.operation == AutofillOperation.STORE && last.callback == null &&
                last.key == key) {
                last.value = value ?? "";
                return;
            }
        }

        var request = new AutofillRequest ();
        request.operation = operation;
        request.key = key;
        request.label = label;
        request.value = value ?? "";
        request.cancellable = cancellable;
        request.callback = (owned) callback;

        secret_queue_push (() => autofill_start (request), operation == AutofillOperation.LOOKUP, false, request);
    }

    public void autofill_storage_delete (AutofillField field,
                                         GLib.Cancellable? cancellable,
                                         [CCode (scope = "async")] owned GLib.AsyncReadyCallback? callback) {
        if ((field & AutofillField.SPECIFIC) == 0)
            return;

        autofill_queue (AutofillOperation.CLEAR, field, null, cancellable, (owned) callback);
    }

    public bool autofill_storage_delete_finish (GLib.AsyncResult res) throws GLib.Error {
        return autofill_password_store_finish (res);
    }

    public void autofill_storage_get (AutofillField field,
                                      GLib.Cancellable? cancellable,
                                      [CCode (scope = "async")] owned GLib.AsyncReadyCallback? callback) {
        autofill_queue (AutofillOperation.LOOKUP, field, null, cancellable, (owned) callback);
    }

    public string? autofill_storage_get_finish (GLib.AsyncResult res) throws GLib.Error {
        return autofill_password_lookup_finish (res);
    }

    public void autofill_storage_set (AutofillField field,
                                      string? value,
                                      GLib.Cancellable? cancellable,
                                      [CCode (scope = "async")] owned GLib.AsyncReadyCallback? callback) {
        autofill_queue (AutofillOperation.STORE, field, value, cancellable, (owned) callback);
    }

    public bool autofill_storage_set_finish (GLib.AsyncResult res) throws GLib.Error {
        return autofill_password_store_finish (res);
    }
}
