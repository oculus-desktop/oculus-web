/*
 *  Copyright © 2014 Igalia S.L.
 *
 *  This file is part of Epiphany. GPL-3.0-or-later.
 */

/* Runs inside WebKit's web process, next to untrusted web content. Our scripts live in a private script world
 * that page scripts cannot reach; the functions registered here are only visible there. String arguments from
 * JavaScript are nullable so that a null never trips a (fatal) critical. */

namespace Ephy {
    private const string JS_RESOURCE_DIR = "/com/oculusdesktop/web-process-extension/js/";

    /* What the page's passkey function acts on. Weak, so that a function a page holds on to keeps nothing alive. */
    private sealed class PasskeyFrame : GLib.Object {
        public unowned WebProcessExtension extension;
        public WebKit.WebPage page;
        private GLib.WeakRef held;

        public WebKit.Frame? frame {
            owned get { return (WebKit.Frame?) held.get (); }
        }

        public PasskeyFrame (WebProcessExtension extension, WebKit.WebPage page, WebKit.Frame frame) {
            this.extension = extension;
            this.page = page;
            held = GLib.WeakRef (frame);
        }
    }

    private sealed class WebProcessExtension : GLib.Object {
        private static unowned WebProcessExtension? instance = null;

        private WebKit.WebProcessExtension? extension;
        private bool initialized;

        private GLib.Cancellable? cancellable = new GLib.Cancellable ();

        private WebOverviewModel? overview_model = new WebOverviewModel ();
        private PermissionsManager? permissions_manager;

        private WebKit.ScriptWorld? script_world;

        private bool should_remember_passwords;

        /* What Ephy.Passkeys found the portal to offer: 1 passkeys at all, 2 this computer, 4 phones */
        private uint passkey_features;

        /* Frame ID to WebKitFrame, held weakly */
        private GLib.HashTable<uint64?, void*>? frames_map;

        construct {
            instance = this;
        }

        public override void dispose () {
            if (cancellable != null) {
                cancellable.cancel ();
                cancellable = null;
            }

            overview_model = null;
            permissions_manager = null;

            script_world = null;
            extension = null;

            if (frames_map != null) {
                var iter = GLib.HashTableIter<uint64?, void*> (frames_map);
                void* frame;

                while (iter.next (null, out frame))
                    ((GLib.Object) frame).weak_unref (frame_destroyed_notify);
                frames_map = null;
            }

            base.dispose ();
        }

        /* ================ Private Ephy API ================ */

        private static void web_page_will_submit_form (WebKit.WebPage web_page, JSC.Value js_form,
                                                       WebKit.Frame source_frame, WebKit.Frame target_frame) {
            var js_ephy = js_form.get_context ().get_value ("Ephy");
            EphyJsc.invoke_method (js_ephy, "handleFormSubmission",
                                   typeof (uint64), web_page.get_id (),
                                   typeof (uint64), source_frame.get_id (),
                                   typeof (JSC.Value), js_form);
        }

        private static string password_form_message_serializer (uint64 page_id, bool is_insecure_action) {
            return new GLib.Variant ("(tb)", page_id, is_insecure_action).print (false);
        }

        private static JSC.Value new_password_form_message_serializer (JSC.Context js_context) {
            return EphyJsc.new_function (js_context, "passwordFormMessageSerializer",
                                         (GLib.Callback) password_form_message_serializer, null, null,
                                         typeof (string), 2, typeof (uint64), typeof (bool));
        }

        private void frame_destroyed_notify (GLib.Object where_the_object_was) {
            /* This is awkward. We can't just remove the frame from the table
             * directly since we don't have any way to get its ID except by
             * checking every entry in the map....
             */
            var iter = GLib.HashTableIter<uint64?, void*> (frames_map);
            void* frame;

            while (iter.next (null, out frame)) {
                if (frame == (void*) where_the_object_was)
                    iter.remove ();
            }
        }

        private static void web_page_form_controls_associated (WebKit.WebPage web_page, WebKit.Frame frame,
                                                               GLib.GenericArray<JSC.Value> form_controls) {
            var js_context = frame.get_js_context_for_script_world (instance.script_world);
            var js_ephy = js_context.get_value ("Ephy");
            var js_serializer = new_password_form_message_serializer (js_context);
            EphyJsc.invoke_method (js_ephy, "formControlsAssociated",
                                   typeof (uint64), web_page.get_id (),
                                   typeof (uint64), frame.get_id (),
                                   typeof (GLib.GenericArray), form_controls,
                                   typeof (JSC.Value), js_serializer);
        }

        private static bool web_page_context_menu (WebKit.WebPage web_page, WebKit.ContextMenu context_menu,
                                                   WebKit.WebHitTestResult hit_test_result) {
            string? selected = null;
            JSC.Context? js_context = null;
            bool is_password = false;
            uint64 frame_id = 0;

            JSC.Value? js_node = hit_test_result.get_js_node (instance.script_world);
            if (js_node != null && js_node.is_object ()) {
                js_context = js_node.get_context ();
            } else {
                unowned WebKit.Frame? frame = web_page.get_main_frame ();
                if (frame != null)
                    js_context = frame.get_js_context_for_script_world (instance.script_world);
            }

            if (js_context != null) {
                JSC.Value? js_value = js_context.evaluate ("window.getSelection().toString();", -1);
                if (js_value != null && !js_value.is_null () && !js_value.is_undefined ())
                    selected = js_value.to_string ();

                JSC.Value? js_ephy = js_context.get_value ("Ephy");
                if (js_ephy != null && !js_ephy.is_undefined ()) {
                    JSC.Value? js_frame_id = js_ephy.object_get_property ("frameId");
                    if (js_frame_id != null && js_frame_id.is_number ())
                        frame_id = (uint64) js_frame_id.to_double ();
                }
            }

            if (js_node != null && js_node.is_object ()) {
                JSC.Value? type_value = js_node.object_get_property ("type");
                if (type_value != null && type_value.is_string ())
                    is_password = type_value.to_string () == "password";
            }

            var builder = new GLib.VariantBuilder (new GLib.VariantType ("a{sv}"));
            builder.add ("{sv}", "SelectedText", new GLib.Variant.string (selected != null ? selected.strip () : ""));
            builder.add ("{sv}", "IsPassword", new GLib.Variant.boolean (is_password));
            if (is_password)
                builder.add ("{sv}", "FrameID", new GLib.Variant.uint64 (frame_id));
            context_menu.set_user_data (builder.end ());

            return true;
        }

        private void user_message_received (WebKit.WebProcessExtension sender, WebKit.UserMessage message) {
            unowned string name = message.get_name ();

            if (name == "History.Clear") {
                if (overview_model != null)
                    overview_model.clear ();
                return;
            }

            unowned GLib.Variant? parameters = message.get_parameters ();
            if (parameters == null)
                return;

            if (name == "PasswordManager.SetShouldRememberPasswords") {
                should_remember_passwords = parameters.get_boolean ();
                return;
            }

            if (overview_model == null)
                return;

            if (name == "History.SetURLs") {
                var items = new GLib.List<WebOverviewModelItem> ();
                var iter = parameters.iterator ();
                unowned string url;
                unowned string title;
                bool pinned;

                while (iter.next ("(&s&sb)", out url, out title, out pinned))
                    items.prepend (new WebOverviewModelItem (url, title, pinned));

                items.reverse ();
                overview_model.set_urls ((owned) items);
            } else if (name == "History.SetURLThumbnail") {
                unowned string url;
                unowned string path;

                parameters.get ("(&s&s)", out url, out path);
                overview_model.set_url_thumbnail (url, path, true);
            } else if (name == "History.SetURLTitle") {
                unowned string url;
                unowned string title;

                parameters.get ("(&s&s)", out url, out title);
                overview_model.set_url_title (url, title);
            } else if (name == "History.DeleteURL") {
                overview_model.delete_url (parameters.get_string ());
            } else if (name == "History.DeleteHost") {
                overview_model.delete_host (parameters.get_string ());
            }
        }

        /* The password manager of the frame, but only while the frame still holds the document that
         * asked: a frame may have moved to another origin while we waited for the answer, and every
         * document counts its promises from zero. Holding on to the asking context keeps its address
         * from being reused, so comparing the two is enough. */
        private JSC.Value? get_password_manager (uint64 frame_id, JSC.Context requester) {
            unowned WebKit.Frame? frame = (WebKit.Frame?) frames_map.lookup (frame_id);
            if (frame == null)
                return null;

            var js_context = frame.get_js_context_for_script_world (script_world);
            if (js_context != requester)
                return null;

            var js_ephy = js_context.get_value ("Ephy");

            return js_ephy.object_get_property ("passwordManager");
        }

        /* Passkeys. Only the page's main frame may ask, so a page's origin is the only one that can: what it is, whether
         * it is secure and whether the person just did something is read in our own script world, out of the
         * page's reach. */
        private void passkey_request (WebKit.WebPage web_page, WebKit.Frame frame, string method, string json,
                                      JSC.Value resolve, JSC.Value reject) {
            if (method == "abort") {
                web_page.send_message_to_view.begin (new WebKit.UserMessage ("Passkeys.Abort", null), cancellable);
                return;
            }

            var js_context = frame.get_js_context_for_script_world (script_world);
            string origin = js_context.evaluate ("self.origin", -1).to_string ();
            bool allowed = js_context.evaluate ("self.isSecureContext && navigator.userActivation.isActive", -1)
                                     .to_boolean ();
            if (!allowed || origin == "null" || (method != "create" && method != "get")) {
                EphyJsc.function_call (reject, typeof (string), "NotAllowedError");
                return;
            }

            var message = new WebKit.UserMessage ("Passkeys.Request",
                                                  new GLib.Variant ("(sss)", method, origin, json));
            web_page.send_message_to_view.begin (message, cancellable, (object, result) => {
                bool succeeded = false;
                unowned string? answer = null;
                WebKit.UserMessage? reply = null;
                try {
                    reply = ((WebKit.WebPage) object).send_message_to_view.end (result);
                    unowned GLib.Variant? parameters = reply.get_parameters ();
                    if (parameters != null)
                        parameters.get ("(b&s)", out succeeded, out answer);
                } catch (GLib.Error e) {
                    if (!(e is GLib.IOError.CANCELLED))
                        C.warning ("Error asking for a passkey: %s", e.message);
                }

                if (succeeded)
                    EphyJsc.function_call (resolve, typeof (string), answer);
                else
                    EphyJsc.function_call (reject, typeof (string), answer ?? "UnknownError");
            });
        }

        private static void js_passkeys (string? method, string? json, JSC.Value resolve, JSC.Value reject,
                                         PasskeyFrame target) {
            var frame = target.frame;
            if (method == null || json == null || frame == null)
                return;

            target.extension.passkey_request (target.page, (!) frame, method, json, resolve, reject);
        }

        /* The page's own script world, before its scripts run */
        private void default_window_object_cleared (WebKit.ScriptWorld world, WebKit.WebPage page,
                                                    WebKit.Frame frame) {
            if ((passkey_features & 1) == 0 || !frame.is_main_frame ())
                return;

            unowned string uri = frame.get_uri ();
            if (!uri.has_prefix ("https:") && !uri.has_prefix ("http:"))
                return;

            var js_context = frame.get_js_context_for_script_world (world);
            string path = JS_RESOURCE_DIR + "passkeys.js";
            JSC.Value install;
            try {
                var bytes = GLib.resources_lookup_data (path, GLib.ResourceLookupFlags.NONE);
                install = js_context.evaluate_with_source_uri ((string) bytes.get_data (), (ssize_t) bytes.get_size (),
                                                               "resource://" + path, 1);
            } catch (GLib.Error e) {
                C.error ("%s", e.message);
                return;
            }

            var target = new PasskeyFrame (this, page, frame);
            target.@ref ();
            var native = EphyJsc.new_function (js_context, "passkeys", (GLib.Callback) js_passkeys,
                                               target, C.object_unref,
                                               typeof (void), 4, typeof (string), typeof (string),
                                               typeof (JSC.Value), typeof (JSC.Value));
            var features = new JSC.Value.object (js_context, null, null);
            features.object_set_property ("platform",
                                          new JSC.Value.boolean (js_context, (passkey_features & 2) != 0));
            features.object_set_property ("hybrid",
                                          new JSC.Value.boolean (js_context, (passkey_features & 4) != 0));
            EphyJsc.function_call (install, typeof (JSC.Value), js_context.get_global_object (),
                                   typeof (JSC.Value), native, typeof (JSC.Value), features);
        }

        /* ================ End Private Ephy API ================ */

        /* We don't directly have API on the main epiphany side to know when the DOM
         * has finished loading, so just we need to use the API we have on the web process
         * extension's side to make epiphany aware of it
         */
        private void document_loaded (WebKit.WebPage page) {
            page.send_message_to_view.begin (new WebKit.UserMessage ("DocumentLoaded", null), cancellable,
                                             (object, result) => {
                try {
                    ((WebKit.WebPage) object).send_message_to_view.end (result);
                } catch (GLib.Error e) {
                    /* We do not expect the message to be "handled" since it's WebKit's
                     * way of saying there was no reply, which is expected for this use case.
                     */
                    if (!(e is GLib.IOError.CANCELLED) &&
                        !e.matches (WebKit.UserMessage.error_quark (),
                                    (int) WebKit.UserMessageError.USER_MESSAGE_UNHANDLED_MESSAGE))
                        C.warning ("Error sending DocumentLoaded message from web process extension to WebView: %s",
                                   e.message);
                }
            });
        }

        private void invoke_ephy_string_method_in_frame (uint64 frame_id, string method_name, string arg) {
            assert (frames_map != null);

            unowned WebKit.Frame? frame = (WebKit.Frame?) frames_map.lookup (frame_id);
            if (frame == null)
                return;

            JSC.Context? js_context = frame.get_js_context_for_script_world (script_world);
            if (js_context == null)
                return;

            JSC.Value? js_ephy = js_context.get_value ("Ephy");
            if (js_ephy == null || js_ephy.is_undefined ())
                return;

            EphyJsc.invoke_method (js_ephy, method_name, typeof (string), arg);
        }

        private void generate_password_in_frame (uint64 frame_id) {
            assert (frames_map != null);

            unowned WebKit.Frame? frame = (WebKit.Frame?) frames_map.lookup (frame_id);
            assert (frame != null);

            JSC.Context? js_context = frame.get_js_context_for_script_world (script_world);
            assert (js_context != null);

            JSC.Value? js_ephy = js_context.get_value ("Ephy");
            assert (js_ephy != null);
            assert (!js_ephy.is_undefined ());

            EphyJsc.invoke_method (js_ephy, "generateAndFillPassword");
        }

        private void autofill (uint64 frame_id, string selector, int32 fill_choice) {
            assert (frames_map != null);

            unowned WebKit.Frame? frame = (WebKit.Frame?) frames_map.lookup (frame_id);
            /* The frame may have gone while the menu was open */
            if (frame == null)
                return;

            JSC.Context? js_context = frame.get_js_context_for_script_world (script_world);
            assert (js_context != null);

            JSC.Value? js_ephy_autofill = js_context.get_value ("EphyAutofill");
            assert (js_ephy_autofill != null);
            assert (!js_ephy_autofill.is_undefined ());

            EphyJsc.invoke_method (js_ephy_autofill, "fill",
                                   typeof (string), selector,
                                   typeof (int), (int) fill_choice);
        }

        private bool web_page_received_message (WebKit.WebPage web_page, WebKit.UserMessage message) {
            unowned string name = message.get_name ();
            unowned GLib.Variant? parameters = message.get_parameters ();

            if (name == "PasswordManager.GeneratePassword") {
                generate_password_in_frame (parameters != null ? parameters.get_uint64 () : 0);
            } else if (name == "PasswordManager.SelectUser") {
                if (parameters == null)
                    return false;

                uint64 frame_id;
                unowned string username;
                parameters.get ("(t&s)", out frame_id, out username);
                invoke_ephy_string_method_in_frame (frame_id, "onPasswordUserSelected", username);
            } else if (name == "PasswordManager.FillGeneratedPassword") {
                if (parameters == null)
                    return false;

                uint64 frame_id;
                unowned string password;
                parameters.get ("(t&s)", out frame_id, out password);
                invoke_ephy_string_method_in_frame (frame_id, "onGeneratedPasswordAccepted", password);
            } else if (name == "EphyAutofill.Fill") {
                if (parameters == null)
                    return false;

                uint64 frame_id;
                unowned string selector;
                int32 fill_choice;
                parameters.get ("(t&si)", out frame_id, out selector, out fill_choice);
                autofill (frame_id, selector, fill_choice);
            } else {
                C.warning ("Unhandled page message: %s", name);
                return false;
            }

            return true;
        }

        private void page_created (WebKit.WebProcessExtension sender, WebKit.WebPage web_page) {
            web_page.context_menu.connect (web_page_context_menu);

            unowned WebKit.WebFormManager form_manager = web_page.get_form_manager (script_world);
            /* G_CONNECT_SWAPPED: the handlers get the page first, and are dropped with it */
            C.signal_connect_object (form_manager, "will-send-submit-event",
                                     (GLib.Callback) web_page_will_submit_form, web_page, 2);
            C.signal_connect_object (form_manager, "will-submit-form",
                                     (GLib.Callback) web_page_will_submit_form, web_page, 2);
            C.signal_connect_object (form_manager, "form-controls-associated",
                                     (GLib.Callback) web_page_form_controls_associated, web_page, 2);
            web_page.user_message_received.connect (web_page_received_message);
            web_page.document_loaded.connect (document_loaded);
        }

        /* Functions our scripts call */

        private static void js_log (string? message) {
            C.debug ("[ %s ] %s", "ephy-web-process-extension.vala", message);
        }

        private static string? js_gettext (string? message) {
            return message != null ? _(message) : null;
        }

        private static void js_auto_fill (JSC.Value? js_element, string? value) {
            WebKit.WebFormManager.input_element_auto_fill (js_element, value);
        }

        private void js_query_usernames_in_page (string origin, uint64 promise_id, uint64 page_id,
                                                 uint64 frame_id) {
            unowned WebKit.WebPage? web_page = extension.get_page (page_id);
            if (web_page == null)
                return;

            JSC.Context requester = JSC.Context.get_current ();
            var message = new WebKit.UserMessage ("PasswordManager.QueryUsernames",
                                                  new GLib.Variant.string (origin));
            web_page.send_message_to_view.begin (message, cancellable, (object, result) => {
                WebKit.UserMessage reply;
                try {
                    reply = ((WebKit.WebPage) object).send_message_to_view.end (result);
                } catch (GLib.Error e) {
                    if (!(e is GLib.IOError.CANCELLED))
                        C.warning ("Error getting usernames from WebView: %s", e.message);
                    return;
                }

                unowned GLib.Variant? parameters = reply.get_parameters ();
                if (parameters == null)
                    return;

                (unowned string)[] usernames = parameters.get_strv ();
                var password_manager = get_password_manager (frame_id, requester);
                if (password_manager != null) {
                    EphyJsc.invoke_method (password_manager, "onQueryUsernamesResponse",
                                           typeof (string[]), (void*) usernames,
                                           typeof (uint64), promise_id);
                }
            });
        }

        private static void js_query_usernames (string? origin, uint64 promise_id, uint64 page_id,
                                                uint64 frame_id, WebProcessExtension self) {
            if (origin == null)
                return;

            self.js_query_usernames_in_page (origin, promise_id, page_id, frame_id);
        }

        private void js_query_password_in_page (string origin, string target_origin, string? username,
                                                string? username_field, string? password_field,
                                                uint64 promise_id, uint64 page_id, uint64 frame_id) {
            unowned WebKit.WebPage? web_page = extension.get_page (page_id);
            if (web_page == null)
                return;

            JSC.Context requester = JSC.Context.get_current ();
            var message = new WebKit.UserMessage ("PasswordManager.QueryPassword",
                                                  new GLib.Variant ("(ssmsmsms)", origin, target_origin,
                                                                    username, username_field, password_field));
            web_page.send_message_to_view.begin (message, cancellable, (object, result) => {
                WebKit.UserMessage reply;
                try {
                    reply = ((WebKit.WebPage) object).send_message_to_view.end (result);
                } catch (GLib.Error e) {
                    if (!(e is GLib.IOError.CANCELLED))
                        C.warning ("Error getting password from WebView: %s", e.message);
                    return;
                }

                unowned GLib.Variant? parameters = reply.get_parameters ();
                if (parameters == null)
                    return;

                unowned string? found_username;
                unowned string? found_password;
                parameters.get ("(m&sm&s)", out found_username, out found_password);

                var password_manager = get_password_manager (frame_id, requester);
                if (password_manager != null) {
                    EphyJsc.invoke_method (password_manager, "onQueryResponse",
                                           typeof (string), found_username,
                                           typeof (string), found_password,
                                           typeof (uint64), promise_id);
                }
            });
        }

        private static void js_query_password (string? origin, string? target_origin, string? username,
                                               string? username_field, string? password_field,
                                               uint64 promise_id, uint64 page_id, uint64 frame_id,
                                               WebProcessExtension self) {
            if (origin == null || target_origin == null)
                return;

            self.js_query_password_in_page (origin, target_origin, username, username_field, password_field,
                                            promise_id, page_id, frame_id);
        }

        private static bool js_is_web_application () {
            return profile_dir_is_web_application ();
        }

        private static bool js_is_edited (JSC.Value? js_element) {
            return WebKit.WebFormManager.input_element_is_user_edited (js_element);
        }

        private static bool js_should_remember_passwords (WebProcessExtension self) {
            return self.should_remember_passwords;
        }

        private static void js_exception_handler (JSC.Context context, JSC.Exception exception) {
            var js_console = context.get_value ("console");
            EphyJsc.invoke_method (js_console, "error", typeof (JSC.Exception), exception);
            C.warning ("%s", exception.report ());

            context.throw_exception (exception);
        }

        private void get_field_value (int field, uint64 page_id, JSC.Value cb) {
            unowned WebKit.WebPage? web_page = extension.get_page (page_id);
            if (web_page == null)
                return;

            var message = new WebKit.UserMessage ("EphyAutoFill.GetFieldValue", new GLib.Variant ("(i)", field));
            var weak_cb = new JSC.WeakValue (cb);
            web_page.send_message_to_view.begin (message, cancellable, (object, result) => {
                JSC.Value? function = weak_cb.get_value ();
                WebKit.UserMessage reply;
                try {
                    reply = ((WebKit.WebPage) object).send_message_to_view.end (result);
                } catch (GLib.Error e) {
                    if (!(e is GLib.IOError.CANCELLED))
                        C.warning ("Error getting autofill field value from WebView: %s", e.message);
                    return;
                }

                if (function == null)
                    return;

                unowned GLib.Variant? parameters = reply.get_parameters ();
                if (parameters == null)
                    return;

                unowned string value;
                parameters.get ("(&s)", out value);
                EphyJsc.function_call (function, typeof (string), value);
            });
        }

        private static void js_get_field_value (int field, uint64 page_id, JSC.Value cb, WebProcessExtension self) {
            self.get_field_value (field, page_id, cb);
        }

        private static void js_change_value (JSC.Value? js_input_element, string? value) {
            WebKit.WebFormManager.input_element_auto_fill (js_input_element, value);
        }

        private static void evaluate_resource (JSC.Context js_context, string name) {
            string path = JS_RESOURCE_DIR + name;
            try {
                var bytes = GLib.resources_lookup_data (path, GLib.ResourceLookupFlags.NONE);
                js_context.evaluate_with_source_uri ((string) bytes.get_data (), (ssize_t) bytes.get_size (),
                                                     "resource://" + path, 1);
            } catch (GLib.Error e) {
                C.error ("%s", e.message);
            }
        }

        private void window_object_cleared (WebKit.ScriptWorld world, WebKit.WebPage page, WebKit.Frame frame) {
            var js_context = frame.get_js_context_for_script_world (world);
            js_context.push_exception_handler (js_exception_handler);

            uint64 frame_id = frame.get_id ();
            if (frames_map != null && !frames_map.contains (frame_id)) {
                frames_map.insert (frame_id, (void*) frame);
                frame.weak_ref (frame_destroyed_notify);
            }

            assert (js_context.get_value ("Ephy").is_undefined ());

            evaluate_resource (js_context, "ephy_autofill.js");
            var js_ephy_autofill = js_context.get_value ("EphyAutofill");

            evaluate_resource (js_context, "ephy.js");
            var js_ephy = js_context.get_value ("Ephy");

            var js_value = new JSC.Value.number (js_context, (double) page.get_id ());
            js_ephy.object_set_property ("pageId", js_value);
            js_ephy_autofill.object_set_property ("pageId", js_value);

            js_value = new JSC.Value.number (js_context, (double) frame_id);
            js_ephy.object_set_property ("frameId", js_value);
            js_ephy_autofill.object_set_property ("frameId", js_value);

            var js_function = EphyJsc.new_function (js_context, "log", (GLib.Callback) js_log, null, null,
                                                    typeof (void), 1, typeof (string));
            js_ephy.object_set_property ("log", js_function);
            js_ephy_autofill.object_set_property ("log", js_function);

            js_function = EphyJsc.new_function (js_context, "gettext", (GLib.Callback) js_gettext, null, null,
                                                typeof (string), 1, typeof (string));
            js_ephy.object_set_property ("_", js_function);

            if (page.get_uri () == "ephy-about:overview") {
                evaluate_resource (js_context, "overview.js");

                var js_overview_model = overview_model.export_to_js_context (js_context);

                var js_overview_ctor = js_ephy.object_get_property ("Overview");
                var js_overview = EphyJsc.constructor_call (js_overview_ctor,
                                                            typeof (JSC.Value), js_overview_model);
                js_ephy.object_set_property ("overview", js_overview);
            }

            permissions_manager.export_to_js_context (js_context, js_ephy);

            if (should_remember_passwords) {
                var js_password_manager_ctor = js_ephy.object_get_property ("PasswordManager");
                var js_password_manager = EphyJsc.constructor_call (js_password_manager_ctor,
                                                                    typeof (uint64), page.get_id (),
                                                                    typeof (uint64), frame.get_id ());
                js_ephy.object_set_property ("passwordManager", js_password_manager);

                js_function = EphyJsc.new_function (js_context, "autoFill", (GLib.Callback) js_auto_fill, null, null,
                                                    typeof (void), 2, typeof (JSC.Value), typeof (string));
                js_ephy.object_set_property ("autoFill", js_function);

                js_function = EphyJsc.new_function (js_context, "queryUsernames",
                                                    (GLib.Callback) js_query_usernames, this, null,
                                                    typeof (void), 4,
                                                    typeof (string), typeof (uint64),
                                                    typeof (uint64), typeof (uint64));
                js_ephy.object_set_property ("queryUsernames", js_function);

                js_function = EphyJsc.new_function (js_context, "queryPassword",
                                                    (GLib.Callback) js_query_password, this, null,
                                                    typeof (void), 8,
                                                    typeof (string), typeof (string),
                                                    typeof (string), typeof (string),
                                                    typeof (string), typeof (uint64),
                                                    typeof (uint64), typeof (uint64));
                js_ephy.object_set_property ("queryPassword", js_function);

                var js_serializer = new_password_form_message_serializer (js_context);
                EphyJsc.invoke_method (js_ephy, "observePasswordFields",
                                       typeof (uint64), page.get_id (),
                                       typeof (uint64), frame.get_id (),
                                       typeof (JSC.Value), js_serializer);
            }

            js_function = EphyJsc.new_function (js_context, "isWebApplication",
                                                (GLib.Callback) js_is_web_application, null, null,
                                                typeof (bool), 0);
            js_ephy.object_set_property ("isWebApplication", js_function);

            js_function = EphyJsc.new_function (js_context, "isEdited", (GLib.Callback) js_is_edited, null, null,
                                                typeof (bool), 1, typeof (JSC.Value));
            js_ephy.object_set_property ("isEdited", js_function);

            this.@ref ();
            js_function = EphyJsc.new_function (js_context, "shouldRememberPasswords",
                                                (GLib.Callback) js_should_remember_passwords,
                                                this, C.object_unref,
                                                typeof (bool), 0);
            js_ephy.object_set_property ("shouldRememberPasswords", js_function);

            js_function = EphyJsc.new_function (js_context, "getFieldValue", (GLib.Callback) js_get_field_value,
                                                this, null,
                                                typeof (void), 3,
                                                typeof (int), typeof (uint64), typeof (JSC.Value));
            js_ephy_autofill.object_set_property ("getFieldValue", js_function);

            js_function = EphyJsc.new_function (js_context, "changeValue", (GLib.Callback) js_change_value,
                                                null, null,
                                                typeof (void), 2, typeof (JSC.Value), typeof (string));
            js_ephy_autofill.object_set_property ("changeValue", js_function);
        }

        public void initialize (WebKit.WebProcessExtension wk_extension, string guid,
                                bool remember_passwords, uint passkeys) {
            if (initialized)
                return;

            initialized = true;

            assert (guid != "");

            frames_map = new GLib.HashTable<uint64?, void*> (int64_hash, int64_equal);

            /* Private script world, used by Epiphany on normal web pages. */
            script_world = new WebKit.ScriptWorld.with_name (guid);
            script_world.window_object_cleared.connect (window_object_cleared);

            extension = wk_extension;

            should_remember_passwords = remember_passwords;

            passkey_features = passkeys;
            WebKit.ScriptWorld.get_default ().window_object_cleared.connect (default_window_object_cleared);

            permissions_manager = new PermissionsManager ();

            extension.user_message_received.connect (user_message_received);
            extension.page_created.connect (page_created);
        }
    }
}
