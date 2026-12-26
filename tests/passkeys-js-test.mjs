// The page script of passkeys (embed/web-process-extension/resources/js/passkeys.js), against a window of the test's
// making. ephy-passkeys-test.vala runs it in WebKit; this covers what a page can throw at it.
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { fileURLToPath, pathToFileURL } from "node:url";
import { describe, it } from "node:test";
import vm from "node:vm";

const path = fileURLToPath(new URL("../embed/web-process-extension/resources/js/passkeys.js", import.meta.url));
const install = vm.runInThisContext(readFileSync(path, "utf8"), { filename: pathToFileURL(path).href });

function page({ secure = true, credentials, Credential } = {}) {
    const window = {
        isSecureContext: secure, navigator: credentials ? { credentials } : {}, Credential,
        DOMException, TypeError, Uint8Array, ArrayBuffer, JSON, btoa, atob,
    };
    const asked = [];
    install(window, (method, json, resolve, reject) => asked.push({ method, json, resolve, reject }),
            { platform: true, hybrid: false });
    return { window, asked };
}

const create = () => ({
    publicKey: { rp: { name: "x" }, challenge: new Uint8Array([251, 255]).buffer,
                 user: { id: new Uint8Array([9, 1]).subarray(1), name: "sam" } },
});

const assertion = JSON.stringify({
    id: "aWQ", rawId: "aWQ", response: { clientDataJSON: "e30", authenticatorData: "ZA", signature: "cw" },
});

describe("passkeys.js", () => {
    it("is only for secure pages without it", () => {
        assert.equal(page({ secure: false }).window.PublicKeyCredential, undefined);
        const { window } = page();
        const first = window.PublicKeyCredential;
        install(window, () => {}, {});
        assert.equal(window.PublicKeyCredential, first);
        assert.throws(() => new first(), TypeError);
        assert.throws(() => new window.AuthenticatorResponse(), TypeError);
    });

    it("says what this computer can do", async () => {
        const { window } = page();
        assert.equal(await window.PublicKeyCredential.isUserVerifyingPlatformAuthenticatorAvailable(), true);
        assert.equal(await window.PublicKeyCredential.isConditionalMediationAvailable(), false);
        const can = await window.PublicKeyCredential.getClientCapabilities();
        assert.equal(can.hybridTransport, false);
        assert.equal(can.passkeyPlatformAuthenticator, true);
    });

    it("turns bytes into JSON and back", async () => {
        const { window, asked } = page();
        const wanted = create();
        wanted.publicKey.extensions = { credProps: 1, prf: {} };
        const answer = window.navigator.credentials.create(wanted);
        const sent = JSON.parse(asked[0].json);
        assert.equal(sent.challenge, "-_8");
        assert.equal(sent.user.id, "AQ");
        assert.deepEqual(sent.extensions, { credProps: true });
        assert.equal(sent.excludeCredentials, undefined);
        asked[0].resolve(assertion);
        const credential = await answer;
        assert.equal(credential.response.userHandle, null);
        assert.equal(credential.authenticatorAttachment, null);
        assert.deepEqual(credential.getClientExtensionResults(), {});
        assert.equal(credential.toJSON().id, "aWQ");

        window.navigator.credentials.get({ publicKey: { challenge: new Uint8Array(1), extensions: {},
                                                        allowCredentials: [{ id: new Uint8Array([2]) }] } });
        assert.deepEqual(JSON.parse(asked[1].json).allowCredentials, [{ id: "Ag" }]);

        const parse = window.PublicKeyCredential;
        const made = parse.parseCreationOptionsFromJSON({ challenge: "-_8", user: { id: "AQ" } });
        assert.equal(made.challenge.byteLength, 2);
        assert.equal(made.user.id.byteLength, 1);
        const wantedGet = parse.parseRequestOptionsFromJSON({ challenge: "AQ", allowCredentials: [{ id: "Ag" }] });
        assert.equal(wantedGet.allowCredentials[0].id.byteLength, 1);
    });

    it("gives an attestation its methods", async () => {
        const { window, asked } = page();
        const answer = window.navigator.credentials.create(create());
        asked[0].resolve(JSON.stringify({
            id: "aWQ", rawId: "aWQ", authenticatorAttachment: "platform",
            response: { clientDataJSON: "e30", attestationObject: "b2Jq", authenticatorData: "ZGF0YQ",
                        publicKeyAlgorithm: -7 },
        }));
        const { response } = await answer;
        assert.ok(response instanceof window.AuthenticatorAttestationResponse);
        assert.equal(response.getPublicKey(), null);
        assert.equal(response.getPublicKeyAlgorithm(), -7);
        assert.equal(response.getAuthenticatorData().byteLength, 4);
        assert.deepEqual(response.getTransports(), []);
    });

    it("passes errors on as the page knows them", async () => {
        for (const name of ["NotAllowedError", "TypeError"]) {
            const { window, asked } = page();
            const answer = window.navigator.credentials.create(create());
            asked[0].reject(name);
            await assert.rejects(answer, { name });
        }
        const { window } = page();
        await assert.rejects(window.navigator.credentials.create({ publicKey: { challenge: 1, user: { id: 1 }, rp: {} } }),
                             TypeError);
        await assert.rejects(window.navigator.credentials.create({ publicKey: {} }), TypeError);
        await assert.rejects(window.navigator.credentials.get({ publicKey: {}, mediation: "conditional" }),
                             { name: "NotSupportedError" });
    });

    it("stops when the page says so", async () => {
        const { window, asked } = page();
        const stop = new AbortController();
        const answer = window.navigator.credentials.create({ ...create(), signal: stop.signal });
        stop.abort();
        await assert.rejects(answer, { name: "AbortError" });
        assert.equal(asked[1].method, "abort");
        await assert.rejects(window.navigator.credentials.get({ publicKey: {}, signal: stop.signal }),
                             { name: "AbortError" });
        assert.equal(asked.length, 2);

        const kept = new AbortController();
        const done = window.navigator.credentials.get({ publicKey: { challenge: new Uint8Array(1) },
                                                        signal: kept.signal });
        asked[2].resolve(assertion);
        await done;
        kept.abort();
        assert.equal(asked.length, 3);
    });

    it("leaves other credentials to the engine", async () => {
        const bare = page().window.navigator.credentials;
        await assert.rejects(bare.get({ password: true }), { name: "NotSupportedError" });
        await assert.rejects(bare.create(), { name: "NotSupportedError" });
        assert.equal(await bare.store("it"), "it");
        await bare.preventSilentAccess();

        class Credential {}
        const engine = {
            get: async () => "got", create: async () => "created",
            store: async () => "stored", preventSilentAccess: async () => "prevented",
        };
        const { window } = page({ credentials: engine, Credential });
        assert.equal(await window.navigator.credentials.get({ password: true }), "got");
        assert.equal(await window.navigator.credentials.create({}), "created");
        assert.equal(await window.navigator.credentials.store("x"), "stored");
        assert.equal(await window.navigator.credentials.preventSilentAccess(), "prevented");
        assert.ok(Object.create(window.PublicKeyCredential.prototype) instanceof Credential);
    });
});
