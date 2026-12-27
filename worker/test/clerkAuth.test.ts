import { afterEach, beforeAll, beforeEach, describe, expect, it, vi } from "vitest";
import worker from "../src/index";
import type { Env } from "../src/index";
import {
  authorizedParties,
  bearerToken,
  configuredClerkIssuer,
  forgetCachedClerkKeys,
  signedInAccount,
  verifyClerkSessionToken,
} from "../src/clerkAuth";
import { fakeFetch, jsonAnswer, makeEnv } from "./helpers";

const ISSUER = "https://clerk.dottie.test";
const NOW = 1_800_000_000;

let signingKeys: CryptoKeyPair;
let otherKeys: CryptoKeyPair;
let publicJWK: JsonWebKey & { kid: string };

function base64URL(bytes: Uint8Array | string): string {
  const binary = typeof bytes === "string" ? bytes : String.fromCharCode(...bytes);
  return btoa(binary).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
}

async function makeToken(claims: Record<string, unknown>, options: { kid?: string; alg?: string; keys?: CryptoKeyPair } = {}): Promise<string> {
  const header = base64URL(JSON.stringify({ alg: options.alg ?? "RS256", kid: options.kid ?? "key-1", typ: "JWT" }));
  const payload = base64URL(JSON.stringify(claims));
  const signature = await crypto.subtle.sign("RSASSA-PKCS1-v1_5", (options.keys ?? signingKeys).privateKey, new TextEncoder().encode(`${header}.${payload}`));
  return `${header}.${payload}.${base64URL(new Uint8Array(signature))}`;
}

const goodClaims = { iss: ISSUER, sub: "user_123", exp: NOW + 60, nbf: NOW - 5, azp: "dottie-mac" };

// Making RSA keys takes about 100 ms a pair, so the whole file shares them.
beforeAll(async () => {
  const algorithm = { name: "RSASSA-PKCS1-v1_5", modulusLength: 2048, publicExponent: new Uint8Array([1, 0, 1]), hash: "SHA-256" };
  signingKeys = (await crypto.subtle.generateKey(algorithm, true, ["sign", "verify"])) as CryptoKeyPair;
  otherKeys = (await crypto.subtle.generateKey(algorithm, true, ["sign", "verify"])) as CryptoKeyPair;
  publicJWK = { ...((await crypto.subtle.exportKey("jwk", signingKeys.publicKey)) as JsonWebKey), kid: "key-1" };
});

beforeEach(() => {
  vi.spyOn(console, "warn").mockImplementation(() => {});
  vi.spyOn(console, "error").mockImplementation(() => {});
  forgetCachedClerkKeys();
});

afterEach(() => {
  vi.unstubAllGlobals();
  vi.restoreAllMocks();
});

describe("reading the settings and the header", () => {
  it("takes only an https issuer, without its trailing slash", () => {
    expect(configuredClerkIssuer(undefined)).toBeUndefined();
    expect(configuredClerkIssuer("")).toBeUndefined();
    expect(configuredClerkIssuer("http://clerk.dottie.test")).toBeUndefined();
    expect(configuredClerkIssuer(" https://clerk.dottie.test/ ")).toBe(ISSUER);
    expect(configuredClerkIssuer("https://clerk.dottie.test" + "/".repeat(10_000))).toBe(ISSUER);
  });

  it("finds a bearer token and nothing else", () => {
    expect(bearerToken(new Request("https://w.test", { headers: { authorization: "Bearer aa.bb.cc" } }))).toBe("aa.bb.cc");
    expect(bearerToken(new Request("https://w.test", { headers: { authorization: "Basic abc" } }))).toBeUndefined();
    expect(bearerToken(new Request("https://w.test", { headers: { authorization: "Bearer not-a-token" } }))).toBeUndefined();
    expect(bearerToken(new Request("https://w.test"))).toBeUndefined();
  });

  it("splits the authorized parties", () => {
    expect(authorizedParties(" a , b,,")).toEqual(["a", "b"]);
    expect(authorizedParties(undefined)).toEqual([]);
  });
});

describe("checking a Clerk session token", () => {
  it("accepts a token signed by Clerk's key and says whose it is", async () => {
    fakeFetch([["clerk.dottie.test", jsonAnswer({ keys: [publicJWK] })]]);
    expect(await verifyClerkSessionToken(await makeToken(goodClaims), ISSUER, NOW, ["dottie-mac"])).toEqual({ userID: "user_123", expiresAt: NOW + 60 });
  });

  it("fetches Clerk's keys once and keeps them", async () => {
    const calls = fakeFetch([["clerk.dottie.test", jsonAnswer({ keys: [publicJWK] })]]);
    const token = await makeToken(goodClaims);
    await verifyClerkSessionToken(token, ISSUER, NOW);
    await verifyClerkSessionToken(token, ISSUER, NOW);
    expect(calls).toHaveLength(1);
    expect(calls[0].url).toBe(`${ISSUER}/.well-known/jwks.json`);
  });

  it("fetches again when a token names a key it hasn't seen (Clerk rotated)", async () => {
    const calls = fakeFetch([["clerk.dottie.test", jsonAnswer({ keys: [publicJWK] })]]);
    expect(await verifyClerkSessionToken(await makeToken(goodClaims, { kid: "key-2" }), ISSUER, NOW)).toBeUndefined();
    expect(calls).toHaveLength(2);
  });

  it.each([
    ["expired", { ...goodClaims, exp: NOW - 10 }],
    ["not valid yet", { ...goodClaims, nbf: NOW + 60 }],
    ["from another issuer", { ...goodClaims, iss: "https://evil.test" }],
    ["without a user", { ...goodClaims, sub: "" }],
    ["without an expiry", { iss: ISSUER, sub: "user_123" }],
  ])("refuses a token that is %s", async (_name, claims) => {
    fakeFetch([["clerk.dottie.test", jsonAnswer({ keys: [publicJWK] })]]);
    expect(await verifyClerkSessionToken(await makeToken(claims), ISSUER, NOW)).toBeUndefined();
  });

  it("refuses a token for another app when the apps are listed", async () => {
    fakeFetch([["clerk.dottie.test", jsonAnswer({ keys: [publicJWK] })]]);
    expect(await verifyClerkSessionToken(await makeToken({ ...goodClaims, azp: "someone-else" }), ISSUER, NOW, ["dottie-mac"])).toBeUndefined();
  });

  it("refuses a token signed by another key under the same name", async () => {
    fakeFetch([["clerk.dottie.test", jsonAnswer({ keys: [publicJWK] })]]);
    expect(await verifyClerkSessionToken(await makeToken(goodClaims, { keys: otherKeys }), ISSUER, NOW)).toBeUndefined();
  });

  it("refuses an unsigned or oddly signed token, and garbage", async () => {
    fakeFetch([["clerk.dottie.test", jsonAnswer({ keys: [publicJWK] })]]);
    expect(await verifyClerkSessionToken(await makeToken(goodClaims, { alg: "none" }), ISSUER, NOW)).toBeUndefined();
    expect(await verifyClerkSessionToken("a.b", ISSUER, NOW)).toBeUndefined();
    expect(await verifyClerkSessionToken("not!json.not!json.sig", ISSUER, NOW)).toBeUndefined();
    const token = await makeToken(goodClaims);
    expect(await verifyClerkSessionToken(token.replace(/\.[^.]+$/, ".AAAA"), ISSUER, NOW)).toBeUndefined();
  });

  it("refuses everything when Clerk's keys can't be fetched", async () => {
    fakeFetch([["clerk.dottie.test", new Response("down", { status: 503 })]]);
    expect(await verifyClerkSessionToken(await makeToken(goodClaims), ISSUER, NOW)).toBeUndefined();
  });

  it("refuses a key Clerk sent that can't be used", async () => {
    fakeFetch([["clerk.dottie.test", jsonAnswer({ keys: [{ kid: "key-1", kty: "RSA", n: "x", e: "AQAB" }] })]]);
    expect(await verifyClerkSessionToken(await makeToken(goodClaims), ISSUER, NOW)).toBeUndefined();
  });
});

describe("sign-in on the routes", () => {
  function call(path: string, headers: Record<string, string>, env: Partial<Env>) {
    return worker.fetch(new Request(`https://worker.test${path}`, { headers }), makeEnv(env));
  }

  it("changes nothing while CLERK_ISSUER isn't set", async () => {
    expect(await signedInAccount(new Request("https://w.test"), {})).toEqual({});
    expect((await call("/config", {}, { REQUIRE_SIGN_IN: "on" })).status).toBe(200);
  });

  it("lets a request without a token through until sign-in is required", async () => {
    fakeFetch([]);
    expect((await call("/config", {}, { CLERK_ISSUER: ISSUER })).status).toBe(200);
  });

  it("asks a request without a valid token to sign in once it's required", async () => {
    fakeFetch([["clerk.dottie.test", jsonAnswer({ keys: [publicJWK] })]]);
    const env = { CLERK_ISSUER: ISSUER, REQUIRE_SIGN_IN: "on" };
    const refused = await call("/config", {}, env);
    expect(refused.status).toBe(401);
    expect(await refused.json()).toMatchObject({ signInRequired: true });
    const expiredToken = await makeToken({ ...goodClaims, exp: 1 });
    expect((await call("/config", { authorization: `Bearer ${expiredToken}` }, env)).status).toBe(401);
  });

  it("answers a signed-in request when sign-in is required", async () => {
    fakeFetch([["clerk.dottie.test", jsonAnswer({ keys: [publicJWK] })]]);
    const token = await makeToken({ ...goodClaims, exp: Math.floor(Date.now() / 1000) + 60, nbf: undefined });
    expect((await call("/config", { authorization: `Bearer ${token}` }, { CLERK_ISSUER: ISSUER, REQUIRE_SIGN_IN: "on" })).status).toBe(200);
  });

  it("keeps /health open to everyone", async () => {
    expect((await call("/health", {}, { CLERK_ISSUER: ISSUER, REQUIRE_SIGN_IN: "on" })).status).toBe(200);
  });
});
