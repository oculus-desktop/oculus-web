/* SPDX-License-Identifier: GPL-3.0-or-later */

// Passkeys for pages: WebKitGTK has no WebAuthn of its own. This runs in the page's own JavaScript world before its
// scripts do, and only turns the page's objects into WebAuthn's JSON and back. Nothing here is trusted: the web
// process extension reads the origin itself and the browser asks the person.
//
// native(method, json, resolve, reject) is the extension's function; features are what this computer can do.
(function (window, native, features) {
    "use strict";

    if (!window.isSecureContext || !window.navigator || "PublicKeyCredential" in window)
        return;

    const DOMException = window.DOMException;
    const TypeError = window.TypeError;
    const Uint8Array = window.Uint8Array;
    const ArrayBuffer = window.ArrayBuffer;
    const stringify = window.JSON.stringify;
    const parse = window.JSON.parse;
    const btoa = window.btoa.bind(window);
    const atob = window.atob.bind(window);
    const internal = Symbol("passkeys");

    function toBytes(source) {
        if (source instanceof ArrayBuffer)
            return new Uint8Array(source);
        if (ArrayBuffer.isView(source))
            return new Uint8Array(source.buffer, source.byteOffset, source.byteLength);
        throw new TypeError("Expected an ArrayBuffer or a view of one");
    }

    function encode(source) {
        let text = "";
        for (const byte of toBytes(source))
            text += String.fromCharCode(byte);
        return btoa(text).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
    }

    function decode(text) {
        const binary = atob(String(text).replace(/-/g, "+").replace(/_/g, "/"));
        const bytes = new Uint8Array(binary.length);
        for (let i = 0; i < binary.length; i++)
            bytes[i] = binary.charCodeAt(i);
        return bytes.buffer;
    }

    function descriptors(list, each) {
        return list === undefined ? undefined : Array.from(list, (item) => ({ ...item, id: each(item.id) }));
    }

    // Only the extensions whose values are plain JSON go on
    function extensions(wanted) {
        if (wanted === undefined || wanted === null)
            return undefined;
        const kept = {};
        if (wanted.credProps !== undefined)
            kept.credProps = !!wanted.credProps;
        return kept;
    }

    function creationToJSON(options) {
        if (!options.user || !options.rp)
            throw new TypeError("rp and user are required");
        return {
            ...options,
            challenge: encode(options.challenge),
            user: { ...options.user, id: encode(options.user.id) },
            excludeCredentials: descriptors(options.excludeCredentials, encode),
            extensions: extensions(options.extensions),
        };
    }

    function requestToJSON(options) {
        return {
            ...options,
            challenge: encode(options.challenge),
            allowCredentials: descriptors(options.allowCredentials, encode),
            extensions: extensions(options.extensions),
        };
    }

    class AuthenticatorResponse {
        constructor(key, json) {
            if (key !== internal)
                throw new TypeError("Illegal constructor");
            this.clientDataJSON = decode(json.clientDataJSON);
        }
    }

    class AuthenticatorAttestationResponse extends AuthenticatorResponse {
        #json;
        constructor(key, json) {
            super(key, json);
            this.#json = json;
            this.attestationObject = decode(json.attestationObject);
        }
        getTransports() {
            return [...(this.#json.transports || [])];
        }
        getAuthenticatorData() {
            return decode(this.#json.authenticatorData);
        }
        getPublicKey() {
            return this.#json.publicKey ? decode(this.#json.publicKey) : null;
        }
        getPublicKeyAlgorithm() {
            return this.#json.publicKeyAlgorithm;
        }
    }

    class AuthenticatorAssertionResponse extends AuthenticatorResponse {
        constructor(key, json) {
            super(key, json);
            this.authenticatorData = decode(json.authenticatorData);
            this.signature = decode(json.signature);
            this.userHandle = json.userHandle ? decode(json.userHandle) : null;
        }
    }

    class PublicKeyCredential {
        constructor() {
            throw new TypeError("Illegal constructor");
        }

        static isUserVerifyingPlatformAuthenticatorAvailable() {
            return Promise.resolve(features.platform);
        }
        static isConditionalMediationAvailable() {
            return Promise.resolve(false);
        }
        static getClientCapabilities() {
            return Promise.resolve({
                conditionalCreate: false,
                conditionalGet: false,
                hybridTransport: features.hybrid,
                passkeyPlatformAuthenticator: features.platform,
                userVerifyingPlatformAuthenticator: features.platform,
            });
        }
        static parseCreationOptionsFromJSON(json) {
            return {
                ...json,
                challenge: decode(json.challenge),
                user: { ...json.user, id: decode(json.user.id) },
                excludeCredentials: descriptors(json.excludeCredentials, decode),
            };
        }
        static parseRequestOptionsFromJSON(json) {
            return {
                ...json,
                challenge: decode(json.challenge),
                allowCredentials: descriptors(json.allowCredentials, decode),
            };
        }
    }

    // What the page is handed: an object with PublicKeyCredential's prototype
    function credential(text) {
        const json = parse(text);
        const Response = json.response.attestationObject ? AuthenticatorAttestationResponse
                                                          : AuthenticatorAssertionResponse;
        const object = Object.create(PublicKeyCredential.prototype);
        const values = {
            id: json.id,
            rawId: decode(json.rawId),
            type: "public-key",
            authenticatorAttachment: json.authenticatorAttachment || null,
            response: new Response(internal, json.response),
            getClientExtensionResults: () => parse(stringify(json.clientExtensionResults || {})),
            toJSON: () => parse(text),
        };
        for (const [name, value] of Object.entries(values))
            Object.defineProperty(object, name, { value, enumerable: typeof value !== "function" });
        return object;
    }

    function call(method, options, signal) {
        return new Promise((resolve, reject) => {
            if (signal && signal.aborted) {
                reject(signal.reason);
                return;
            }
            const json = stringify(method === "create" ? creationToJSON(options) : requestToJSON(options));
            const abort = () => {
                native("abort", "", null, null);
                reject(signal.reason);
            };
            if (signal)
                signal.addEventListener("abort", abort, { once: true });
            const done = () => signal && signal.removeEventListener("abort", abort);
            native(method, json, (response) => {
                done();
                resolve(credential(response));
            }, (name) => {
                done();
                reject(name === "TypeError" ? new TypeError("The options are not valid")
                                            : new DOMException("The passkey request did not succeed", name));
            });
        });
    }

    // Where the engine handles other kinds of credential, those still go to it
    const existing = window.navigator.credentials;
    const original = {};
    for (const name of ["create", "get", "store", "preventSilentAccess"])
        original[name] = existing && existing[name] ? existing[name].bind(existing) : null;

    function handle(method, options) {
        if (!options || !options.publicKey) {
            return original[method] ? original[method](options)
                                    : Promise.reject(new DOMException("Only passkeys are supported", "NotSupportedError"));
        }
        // Suggestions in a sign-in field are not offered, as isConditionalMediationAvailable says
        if (options.mediation === "conditional")
            return Promise.reject(new DOMException("Conditional mediation is not supported", "NotSupportedError"));
        return call(method, options.publicKey, options.signal);
    }

    const container = {
        create: (options) => handle("create", options),
        get: (options) => handle("get", options),
        store: (value) => original.store ? original.store(value) : Promise.resolve(value),
        preventSilentAccess: () => original.preventSilentAccess ? original.preventSilentAccess() : Promise.resolve(),
    };
    Object.defineProperty(window.navigator, "credentials", { value: container, configurable: true });
    if (window.Credential)
        Object.setPrototypeOf(PublicKeyCredential.prototype, window.Credential.prototype);
    for (const value of [PublicKeyCredential, AuthenticatorResponse, AuthenticatorAttestationResponse,
                         AuthenticatorAssertionResponse])
        Object.defineProperty(window, value.name, { value, writable: true, configurable: true });
})
