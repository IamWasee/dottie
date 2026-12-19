import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import worker from "../src/index";
import type { Env } from "../src/index";
import {
  compareVersions,
  configuredMinimumVersion,
  mustUpdate,
  passthroughKeyWithoutVersion,
  sentAppVersion,
  updateRequiredRefusal,
  versionInPassthroughKey,
} from "../src/appVersion";
import { splitPassthroughKey } from "../src/usageLimits";
import { chatAnswer, fakeFetch, makeEnv } from "./helpers";

beforeEach(() => {
  vi.spyOn(console, "warn").mockImplementation(() => {});
  vi.spyOn(console, "error").mockImplementation(() => {});
});

afterEach(() => {
  vi.unstubAllGlobals();
  vi.restoreAllMocks();
});

const installID = "0f8fad5b-d9cb-469f-a165-70867728950e";

function call(path: string, options: { body?: unknown; headers?: Record<string, string>; env?: Partial<Env> } = {}) {
  const hasBody = options.body !== undefined;
  return worker.fetch(
    new Request(`https://worker.test${path}`, {
      method: hasBody ? "POST" : "GET",
      headers: options.headers,
      body: hasBody ? JSON.stringify(options.body) : undefined,
    }),
    makeEnv(options.env),
  );
}

describe("comparing versions", () => {
  it.each([
    ["1.0.92", "1.0.92", 0],
    ["1.0.92", "1.0.91", 1],
    ["1.0.91", "1.0.92", -1],
    ["1.0.100", "1.0.92", 1],
    ["1.1", "1.0.99", 1],
    ["1.0", "1.0.0", 0],
    ["2", "1.9.9", 1],
  ])("%s against %s is %i", (first, second, expected) => {
    expect(compareVersions(first, second)).toBe(expected);
  });
});

describe("the configured minimum", () => {
  it("is off when empty, missing or not a version", () => {
    expect(configuredMinimumVersion(undefined)).toBeUndefined();
    expect(configuredMinimumVersion("")).toBeUndefined();
    expect(configuredMinimumVersion("  ")).toBeUndefined();
    expect(configuredMinimumVersion("latest")).toBeUndefined();
    expect(configuredMinimumVersion("1.0.x")).toBeUndefined();
  });

  it("is read with spaces trimmed", () => {
    expect(configuredMinimumVersion(" 1.0.92 ")).toBe("1.0.92");
  });
});

describe("who must update", () => {
  it("nobody while the gate is off", () => {
    expect(mustUpdate(undefined, undefined)).toBe(false);
    expect(mustUpdate("0.1", undefined)).toBe(false);
  });

  it("a copy older than the minimum, or one that sends no version or a made-up one", () => {
    expect(mustUpdate("1.0.91", "1.0.92")).toBe(true);
    expect(mustUpdate(undefined, "1.0.92")).toBe(true);
    expect(mustUpdate("", "1.0.92")).toBe(true);
    expect(mustUpdate("new", "1.0.92")).toBe(true);
  });

  it("not the minimum itself, a newer copy, or a copy built in Xcode", () => {
    expect(mustUpdate("1.0.92", "1.0.92")).toBe(false);
    expect(mustUpdate("1.0.100", "1.0.92")).toBe(false);
    expect(mustUpdate(" 1.0.93 ", "1.0.92")).toBe(false);
    expect(mustUpdate("development", "1.0.92")).toBe(false);
  });
});

describe("Gemini CLI's key", () => {
  it("carries the version after the install id", () => {
    expect(versionInPassthroughKey(`secret:${installID}:v1.0.92`)).toBe("1.0.92");
    expect(versionInPassthroughKey(`secret:${installID}`)).toBeUndefined();
    expect(versionInPassthroughKey(`secret:${installID}:vdevelopment`)).toBe("development");
    expect(passthroughKeyWithoutVersion(`secret:${installID}:v1.0.92`)).toBe(`secret:${installID}`);
    expect(passthroughKeyWithoutVersion("plain")).toBe("plain");
  });

  it("still splits into the secret and the install id with a version on the end", () => {
    expect(splitPassthroughKey(`the:secret:${installID}:v1.0.92`)).toEqual({ secret: "the:secret", installID });
    expect(splitPassthroughKey("just-a-secret:v1.0.92")).toEqual({ secret: "just-a-secret" });
  });

  it("is read when no header says the version", () => {
    const url = new URL(`https://worker.test/gemini/v1beta/models?key=s:${installID}:v1.0.95`);
    expect(sentAppVersion(new Request(url), url)).toBe("1.0.95");
    const headerRequest = new Request(url, { headers: { "x-dottie-app-version": "1.0.99", "x-goog-api-key": `s:${installID}:v1.0.1` } });
    expect(sentAppVersion(headerRequest, url)).toBe("1.0.99");
  });
});

describe("the refusal", () => {
  it("is 426 with the version needed and words for the user", async () => {
    const url = new URL("https://worker.test/chat");
    const refusal = updateRequiredRefusal(new Request(url, { headers: { "x-dottie-app-version": "1.0.50" } }), url, "1.0.92");
    expect(refusal?.status).toBe(426);
    const body = (await refusal!.json()) as Record<string, unknown>;
    expect(body).toMatchObject({ updateRequired: true, minimumAppVersion: "1.0.92" });
    expect(body.error).toContain("1.0.92");
  });

  it("is nothing for a copy that is new enough", () => {
    const url = new URL("https://worker.test/chat");
    expect(updateRequiredRefusal(new Request(url, { headers: { "x-dottie-app-version": "1.0.92" } }), url, "1.0.92")).toBeUndefined();
  });
});

describe("the gate on the routes", () => {
  const gateEnv = { MINIMUM_APP_VERSION: "1.0.92", ANTHROPIC_API_KEY: "k" };

  it("tells everyone the minimum on /health, which stays open to old copies", async () => {
    const response = await call("/health", { env: gateEnv });
    expect(response.status).toBe(200);
    expect(((await response.json()) as { minimumAppVersion: string }).minimumAppVersion).toBe("1.0.92");
    expect(((await (await call("/health")).json()) as { minimumAppVersion: unknown }).minimumAppVersion).toBeNull();
  });

  it("refuses an old copy before any model is called", async () => {
    const calls = fakeFetch([["api.anthropic.com", chatAnswer({ content: "hi" })]]);
    const response = await call("/chat", { env: gateEnv, body: { contents: [{ role: "user", parts: [{ text: "hi" }] }] }, headers: { "x-dottie-app-version": "1.0.91" } });
    expect(response.status).toBe(426);
    expect(calls).toHaveLength(0);
  });

  it("answers a new enough copy", async () => {
    fakeFetch([["api.anthropic.com", chatAnswer({ content: "hi" })]]);
    expect((await call("/config", { env: gateEnv, headers: { "x-dottie-app-version": "1.0.92" } })).status).toBe(200);
    expect((await call("/config", { env: gateEnv, headers: { "x-dottie-app-version": "development" } })).status).toBe(200);
  });

  it("still checks the secret first, so a stranger learns nothing more than /health says", async () => {
    const env = { ...gateEnv, APP_SHARED_SECRET: "the-secret" };
    expect((await call("/config", { env, headers: { "x-dottie-app-version": "0.1" } })).status).toBe(401);
    expect((await call("/config", { env, headers: { "x-dottie-app-version": "0.1", "x-clicky-secret": "the-secret" } })).status).toBe(426);
  });

  it("refuses an old helper through Gemini CLI's key, after its secret is checked", async () => {
    const env = { ...gateEnv, APP_SHARED_SECRET: "the-secret" };
    const listPath = "/gemini/v1beta/models";
    expect((await call(listPath, { env, headers: { "x-goog-api-key": `wrong:${installID}:v1.0.92` } })).status).toBe(401);
    expect((await call(listPath, { env, headers: { "x-goog-api-key": `the-secret:${installID}` } })).status).toBe(426);
    expect((await call(listPath, { env, headers: { "x-goog-api-key": `the-secret:${installID}:v1.0.91` } })).status).toBe(426);
    expect((await call(listPath, { env, headers: { "x-goog-api-key": `the-secret:${installID}:v1.0.92` } })).status).toBe(200);
    expect((await call(listPath, { env, headers: { "x-goog-api-key": `the-secret:${installID}:vdevelopment` } })).status).toBe(200);
  });

  it("lets everything through while the gate is off", async () => {
    expect((await call("/config", { env: { MINIMUM_APP_VERSION: "" } })).status).toBe(200);
  });
});
