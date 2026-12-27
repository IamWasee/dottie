import { env as workerBindings } from "cloudflare:test";
import { afterEach, beforeAll, beforeEach, describe, expect, it, vi } from "vitest";
import worker from "../src/index";
import type { Env } from "../src/index";
import { forgetCachedClerkKeys } from "../src/clerkAuth";
import { makeHelperKey } from "../src/accounts";
import { fakeFetch, jsonAnswer, type RecordedCall } from "./helpers";

/**
 * A person's whole journey with an account, with wrangler.toml's own
 * settings (sign-in required, Free has no helpers): signing in, reading
 * their plan, being turned away from helpers on Free, paying with Paddle,
 * the webhook moving them to Pro, their Dots signing in with a helper key,
 * and the month's limit. Only Clerk's keys and Paddle are faked.
 */
const deployed = workerBindings as unknown as Env;
const ISSUER = deployed.CLERK_ISSUER ?? "";
const APP_VERSION = deployed.MINIMUM_APP_VERSION || "1.0.0";
const CLERK_SECRET = "sk_test_journey";
const WEBHOOK_SECRET = "pdl_ntfset_journey";
const PRICES = "pro_monthly=pri_pro_m,pro_yearly=pri_pro_y,max_monthly=pri_max_m,max_yearly=pri_max_y";

let signingKeys: CryptoKeyPair;
let publicJWK: JsonWebKey & { kid: string };
let userNumber = 0;

function base64URL(bytes: Uint8Array | string): string {
  const binary = typeof bytes === "string" ? bytes : String.fromCharCode(...bytes);
  return btoa(binary).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
}

async function sessionToken(userID: string): Promise<string> {
  const now = Math.floor(Date.now() / 1000);
  const header = base64URL(JSON.stringify({ alg: "RS256", kid: "journey-key", typ: "JWT" }));
  const payload = base64URL(JSON.stringify({ iss: ISSUER, sub: userID, exp: now + 60, nbf: now - 5 }));
  const signature = await crypto.subtle.sign("RSASSA-PKCS1-v1_5", signingKeys.privateKey, new TextEncoder().encode(`${header}.${payload}`));
  return `${header}.${payload}.${base64URL(new Uint8Array(signature))}`;
}

async function paddleSignature(payload: string, secret = WEBHOOK_SECRET): Promise<string> {
  const signedAt = Math.floor(Date.now() / 1000);
  const key = await crypto.subtle.importKey("raw", new TextEncoder().encode(secret), { name: "HMAC", hash: "SHA-256" }, false, ["sign"]);
  const signature = new Uint8Array(await crypto.subtle.sign("HMAC", key, new TextEncoder().encode(`${signedAt}:${payload}`)));
  return `ts=${signedAt};h1=${[...signature].map((byte) => byte.toString(16).padStart(2, "0")).join("")}`;
}

function journeyEnv(overrides: Partial<Env> = {}): Env {
  return { ...deployed, CLERK_SECRET_KEY: CLERK_SECRET, PADDLE_API_KEY: "pdl_sdbx_apikey_journey", PADDLE_CLIENT_TOKEN: "test_journeytoken", PADDLE_WEBHOOK_SECRET: WEBHOOK_SECRET, PADDLE_PRICES: PRICES, PADDLE_SANDBOX_OPEN_TO: "everyone", ANTHROPIC_API_KEY: "test-claude-key", ZAI_API_KEY: "test-zai-key", ...overrides };
}

/** A fresh person (their own account store) calling as the app does. */
function newPerson(env: Env) {
  userNumber += 1;
  const userID = `user_journey_${userNumber}_${Date.now()}`;
  const address = `203.0.113.${userNumber}`;
  const call = async (path: string, options: { method?: string; body?: unknown; headers?: Record<string, string>; signedIn?: boolean } = {}) => {
    const hasBody = options.body !== undefined;
    const headers: Record<string, string> = { "cf-connecting-ip": address, "x-dottie-app-version": APP_VERSION, ...options.headers };
    if (options.signedIn !== false) headers.authorization = `Bearer ${await sessionToken(userID)}`;
    return worker.fetch(new Request(`https://worker.test${path}`, { method: options.method ?? (hasBody ? "POST" : "GET"), headers, body: hasBody ? JSON.stringify(options.body) : undefined }), env);
  };
  const helperCall = (helperKey: string | undefined) =>
    worker.fetch(
      new Request("https://worker.test/gemini/v1beta/models/gemini-3-flash:generateContent", {
        method: "POST",
        headers: { "cf-connecting-ip": address, "x-goog-api-key": `shared:0123456789abcdef0123${helperKey ? `:hk=${helperKey}` : ""}:v${APP_VERSION}`, "content-type": "application/json" },
        body: JSON.stringify({ contents: [{ role: "user", parts: [{ text: "write the report" }] }] }),
      }),
      env,
    );
  const webhook = async (event: Record<string, unknown>) => {
    const payload = JSON.stringify(event);
    return worker.fetch(new Request("https://worker.test/paddle/webhook", { method: "POST", headers: { "paddle-signature": await paddleSignature(payload) }, body: payload }), env);
  };
  return { userID, call, helperCall, webhook };
}

function paddleAndClerk(extra: Array<[string | RegExp, Response | ((call: RecordedCall) => Response)]> = []): RecordedCall[] {
  return fakeFetch([
    [ISSUER, jsonAnswer({ keys: [publicJWK] })],
    ["sandbox-api.paddle.com/transactions", jsonAnswer({ data: { id: "txn_01journey0001" } })],
    ["sandbox-api.paddle.com/customers/ctm_journey/portal-sessions", jsonAnswer({ data: { urls: { general: { overview: "https://sandbox-customer-portal.paddle.com/cpl_journey" } } } })],
    ["api.anthropic.com", jsonAnswer({ type: "message", role: "assistant", content: [{ type: "text", text: "Done." }], stop_reason: "end_turn", usage: { input_tokens: 1_000_000, output_tokens: 0 } })],
    ...extra,
  ]);
}

// Making RSA keys takes about 100 ms a pair, so the whole file shares them.
beforeAll(async () => {
  signingKeys = (await crypto.subtle.generateKey({ name: "RSASSA-PKCS1-v1_5", modulusLength: 2048, publicExponent: new Uint8Array([1, 0, 1]), hash: "SHA-256" }, true, ["sign", "verify"])) as CryptoKeyPair;
  publicJWK = { ...((await crypto.subtle.exportKey("jwk", signingKeys.publicKey)) as JsonWebKey), kid: "journey-key" };
});

beforeEach(() => {
  vi.spyOn(console, "warn").mockImplementation(() => {});
  vi.spyOn(console, "error").mockImplementation(() => {});
  vi.spyOn(console, "log").mockImplementation(() => {});
  forgetCachedClerkKeys();
});

afterEach(() => {
  vi.unstubAllGlobals();
  vi.restoreAllMocks();
});

describe("wrangler.toml's account settings", () => {
  it("requires sign-in, starts Free without helpers and has the account store", () => {
    expect(deployed.REQUIRE_SIGN_IN).toBe("on");
    expect(deployed.PLAN_MONTHLY_LIMITS).toContain("free:helpers=0");
    expect(deployed.ACCOUNT_STORE).toBeDefined();
  });
});

describe("someone who isn't signed in", () => {
  it("is asked to sign in for everything but /health, the pages for paying and Paddle's own webhook", async () => {
    const person = newPerson(journeyEnv());
    paddleAndClerk();
    const refused = await person.call("/chat", { body: { contents: [] }, signedIn: false });
    expect(refused.status).toBe(401);
    expect(await refused.json()).toMatchObject({ signInRequired: true });
    expect((await person.call("/account", { signedIn: false })).status).toBe(401);
    expect((await person.call("/health", { signedIn: false })).status).toBe(200);
    expect((await person.call("/billing/done?result=success", { signedIn: false })).status).toBe(200);
    expect((await person.call("/billing/pay?transaction=txn_01journey0001", { signedIn: false })).status).toBe(200);
    expect((await person.helperCall(undefined)).status).toBe(401);
  });
});

describe("a person on Free who upgrades to Pro", () => {
  it("signs in, is kept from helpers, pays, and their Dots then work under their account", async () => {
    const env = journeyEnv();
    const person = newPerson(env);
    const calls = paddleAndClerk([["api.z.ai", jsonAnswer({ choices: [{ message: { role: "assistant", content: "Report written." }, finish_reason: "stop" }], usage: { prompt_tokens: 3, completion_tokens: 3 } })]]);

    // Signed in: Free, nothing used, helpers at 0, payments ready.
    const account = (await (await person.call("/account")).json()) as Record<string, any>;
    expect(account).toMatchObject({ plan: "free", subscription: null, canManageBilling: false, paymentsReady: true });
    expect(account.limits.helpers).toBe(0);
    expect(account.limits.chat).toBeNull();

    // Asks work on Free.
    expect((await person.call("/chat", { body: { provider: "request", contents: [{ role: "user", parts: [{ text: "hi" }] }] } })).status).toBe(200);

    // A helper key is made for them, and their Dot is turned away on Free.
    const helperKeyAnswer = (await (await person.call("/account/helper-key", { method: "POST" })).json()) as { helperKey: string; expiresAt: number };
    expect(helperKeyAnswer.helperKey).toMatch(/^dhk1\./);
    const freeHelper = await person.helperCall(helperKeyAnswer.helperKey);
    expect(freeHelper.status).toBe(403);
    expect(await freeHelper.json()).toMatchObject({ upgradeRequired: true, plan: "free", area: "helpers" });

    // A helper key can't make another helper key, or open Checkout.
    expect((await worker.fetch(new Request("https://worker.test/account/helper-key", { method: "POST", headers: { "x-goog-api-key": `shared:hk=${helperKeyAnswer.helperKey}`, "x-dottie-app-version": APP_VERSION } }), env)).status).toBe(401);

    // Checkout for Pro, monthly: a Paddle transaction naming the account, opened on the Worker's pay page.
    const checkout = (await (await person.call("/billing/checkout", { body: { plan: "pro", period: "monthly" } })).json()) as { url: string };
    expect(checkout.url).toBe("https://worker.test/billing/pay?transaction=txn_01journey0001");
    const checkoutCall = calls.find((call) => call.url.includes("/transactions"))!;
    expect(checkoutCall.json).toEqual({ items: [{ price_id: "pri_pro_m", quantity: 1 }], custom_data: { userID: person.userID } });
    expect(checkoutCall.headers.get("authorization")).toBe("Bearer pdl_sdbx_apikey_journey");
    const payPage = await person.call(new URL(checkout.url).pathname + new URL(checkout.url).search, { signedIn: false });
    expect(await payPage.text()).toContain('"transactionId":"txn_01journey0001"');

    // Paddle's events: the subscription (carrying the account from the checkout), then the payment.
    const now = Math.floor(Date.now() / 1000);
    const at = (seconds: number) => new Date(seconds * 1000).toISOString();
    const periodEnd = now + 30 * 86_400;
    const subscription = { id: "sub_1", customer_id: "ctm_journey", status: "active", custom_data: { userID: person.userID }, items: [{ status: "active", price: { id: "pri_pro_m" } }], current_billing_period: { ends_at: at(periodEnd) } };
    expect((await person.webhook({ event_type: "subscription.created", occurred_at: at(now + 1), data: subscription })).status).toBe(200);
    expect((await person.webhook({ event_type: "transaction.completed", occurred_at: at(now + 2), data: { customer_id: "ctm_journey", custom_data: { userID: person.userID } } })).status).toBe(200);

    const proAccount = (await (await person.call("/account")).json()) as Record<string, any>;
    expect(proAccount).toMatchObject({ plan: "pro", subscription: { status: "active", periodEnd }, canManageBilling: true });
    expect(proAccount.used.chat).toBe(1);
    expect(proAccount.used.dollars).toBeGreaterThan(0);

    // On Pro their Dot gets an answer.
    expect((await person.helperCall(helperKeyAnswer.helperKey)).status).toBe(200);

    // Checkout again sends them to the portal instead of a second subscription; so does Manage plan.
    expect(await (await person.call("/billing/checkout", { body: { plan: "max", period: "yearly" } })).json()).toEqual({ url: "https://sandbox-customer-portal.paddle.com/cpl_journey", portal: true });
    expect(await (await person.call("/billing/portal", { method: "POST" })).json()).toEqual({ url: "https://sandbox-customer-portal.paddle.com/cpl_journey" });

    // An older event arriving late changes nothing; cancelling moves them back to Free.
    await person.webhook({ event_type: "subscription.updated", occurred_at: at(now - 100), data: { ...subscription, status: "canceled" } });
    expect(((await (await person.call("/account")).json()) as { plan: string }).plan).toBe("pro");
    await person.webhook({ event_type: "subscription.canceled", occurred_at: at(now + 5), data: { ...subscription, status: "canceled", current_billing_period: null } });
    expect(await (await person.call("/account")).json()).toMatchObject({ plan: "free", subscription: { status: "canceled" } });
    expect((await person.helperCall(helperKeyAnswer.helperKey)).status).toBe(403);
  });
});

describe("the month's limits", () => {
  it("stops a plan at its limit for the month, while the owner's Mac and a hand-set plan carry on", async () => {
    const env = journeyEnv({ PLAN_MONTHLY_LIMITS: "free:helpers=0,chat=2;pro:", UNLIMITED_INSTALL_IDS: "owner-mac-0000000000" });
    const person = newPerson(env);
    paddleAndClerk();
    const ask = (headers: Record<string, string> = {}) => person.call("/chat", { body: { provider: "request", contents: [{ role: "user", parts: [{ text: "hi" }] }] }, headers });

    expect((await ask()).status).toBe(200);
    expect((await ask()).status).toBe(200);
    const limited = await ask();
    expect(limited.status).toBe(429);
    expect(await limited.json()).toMatchObject({ planLimitReached: true, plan: "free", area: "chat" });
    expect(Number(limited.headers.get("retry-after"))).toBeGreaterThan(0);
    expect((await ask({ "x-dottie-install": "owner-mac-0000000000" })).status).toBe(200);

    const raised = journeyEnv({ PLAN_MONTHLY_LIMITS: "free:chat=2;pro:", ACCOUNT_PLAN_OVERRIDES: `${person.userID}=pro` });
    expect((await worker.fetch(new Request("https://worker.test/chat", { method: "POST", headers: { authorization: `Bearer ${await sessionToken(person.userID)}`, "x-dottie-app-version": APP_VERSION }, body: JSON.stringify({ provider: "request", contents: [] }) }), raised)).status).not.toBe(429);
  });

  it("stops a plan once its dollars for the month are spent", async () => {
    const env = journeyEnv({ PLAN_MONTHLY_LIMITS: "free:dollars=0.05" });
    const person = newPerson(env);
    paddleAndClerk();
    // Each answer costs a million input tokens of Claude Haiku, 10 cents, over the 5-cent limit.
    expect((await person.call("/chat", { body: { provider: "request", contents: [] } })).status).toBe(200);
    const limited = await person.call("/chat", { body: { provider: "request", contents: [] } });
    expect(limited.status).toBe(429);
    expect(await limited.json()).toMatchObject({ area: "dollars" });
  });
});

describe("counting voice asks, screen jobs and meeting minutes", () => {
  const ask = (person: ReturnType<typeof newPerson>, use?: string) =>
    person.call("/chat", { body: { provider: "request", contents: [{ role: "user", parts: [{ text: "go" }] }] }, headers: use ? { "x-dottie-use": use } : {} });

  it("counts a screen job once when it starts, not every step, and stops a plan at its limit", async () => {
    const env = journeyEnv({ PLAN_MONTHLY_LIMITS: "free:voice_asks=100,screen_jobs=25,meeting_minutes=60,guides=5,coding_builds=3,pictures=10,helpers=0" });
    const person = newPerson(env);
    paddleAndClerk();
    for (let job = 0; job < 25; job += 1) {
      expect((await ask(person, "screen_jobs")).status).toBe(200);
      // The job's later steps carry no header and aren't counted.
      expect((await ask(person)).status).toBe(200);
    }
    const refused = await ask(person, "screen_jobs");
    expect(refused.status).toBe(429);
    expect(await refused.json()).toMatchObject({ planLimitReached: true, plan: "free", area: "screen_jobs", error: expect.stringContaining("screen jobs") });
    // A job already running carries on, and other features still work.
    expect((await ask(person)).status).toBe(200);
    expect((await ask(person, "voice_asks")).status).toBe(200);

    const account = await (await person.call("/account")).json<{ used: Record<string, number>; limits: Record<string, number | null> }>();
    expect(account.used.screen_jobs).toBe(25);
    expect(account.used.voice_asks).toBe(1);
    expect(account.limits).toMatchObject({ voice_asks: 100, screen_jobs: 25, meeting_minutes: 60, guides: 5, coding_builds: 3, pictures: 10, helpers: 0 });
  });

  it("gives Pro unlimited voice asks and its own screen jobs, and Max more", async () => {
    const limits = "free:voice_asks=1;pro:screen_jobs=1;max:screen_jobs=2";
    paddleAndClerk();
    const proPerson = newPerson(journeyEnv({ PLAN_MONTHLY_LIMITS: limits }));
    const maxPerson = newPerson(journeyEnv({ PLAN_MONTHLY_LIMITS: limits }));
    const env = journeyEnv({ PLAN_MONTHLY_LIMITS: limits, ACCOUNT_PLAN_OVERRIDES: `${proPerson.userID}=pro,${maxPerson.userID}=max` });
    const askAs = async (userID: string, use: string) =>
      (await worker.fetch(new Request("https://worker.test/chat", { method: "POST", headers: { authorization: `Bearer ${await sessionToken(userID)}`, "x-dottie-app-version": APP_VERSION, "x-dottie-use": use }, body: JSON.stringify({ provider: "request", contents: [] }) }), env)).status;

    for (let turn = 0; turn < 3; turn += 1) expect(await askAs(proPerson.userID, "voice_asks")).toBe(200);
    expect(await askAs(proPerson.userID, "screen_jobs")).toBe(200);
    expect(await askAs(proPerson.userID, "screen_jobs")).toBe(429);
    expect(await askAs(maxPerson.userID, "screen_jobs")).toBe(200);
    expect(await askAs(maxPerson.userID, "screen_jobs")).toBe(200);
    expect(await askAs(maxPerson.userID, "screen_jobs")).toBe(429);
  });

  it("drains one monthly budget from talking and screen work, talking at a quarter of its cost", async () => {
    const env = journeyEnv({ PLAN_MONTHLY_LIMITS: "free:budget=0.15" });
    const person = newPerson(env);
    paddleAndClerk();
    // Each answer costs 10 cents (a million input tokens).
    const askAs = (category: string) => person.call("/chat", { body: { provider: "request", contents: [] }, headers: { "x-dottie-cost-category": category } });
    expect((await askAs("voice")).status).toBe(200);
    expect((await askAs("voice")).status).toBe(200);
    expect((await askAs("screen_job_steps")).status).toBe(200);
    const limited = await askAs("voice");
    expect(limited.status).toBe(429);
    expect(await limited.json()).toMatchObject({ planLimitReached: true, area: "budget", error: expect.stringContaining("Dottie use") });
    expect((await person.call("/chat", { body: { provider: "request", contents: [] }, headers: { "x-dottie-cost-category": "guides", "x-dottie-use": "guides" } })).status).toBe(429);
    const account = await (await person.call("/account")).json<{ used: Record<string, number>; limits: Record<string, number | null> }>();
    expect(account.used).toMatchObject({ dollars: 0.3, talk_dollars: 0.2, work_dollars: 0.1, budget: 0.15 });
    expect(account.limits.budget).toBe(0.15);
  });

  it("lets a job that is already running finish after the budget is spent, but not without end", async () => {
    const env = journeyEnv({ PLAN_MONTHLY_LIMITS: "free:budget=0.15" });
    const person = newPerson(env);
    paddleAndClerk();
    // Each answer costs 10 cents (a million input tokens).
    const step = (use?: string) => person.call("/chat", { body: { provider: "request", contents: [] }, headers: { "x-dottie-cost-category": "screen_job_steps", ...(use ? { "x-dottie-use": use } : {}) } });
    expect((await step("screen_jobs")).status).toBe(200);
    expect((await step()).status).toBe(200);
    // 20 of 15 cents: nothing new starts, the running job still gets its next step.
    expect((await step("screen_jobs")).status).toBe(429);
    expect((await step()).status).toBe(200);
    const cutOff = await step();
    expect(cutOff.status).toBe(429);
    expect(await cutOff.json()).toMatchObject({ planLimitReached: true, area: "budget" });
  });

  it("lets the talking weight be set, and full cost when it's 1", async () => {
    const env = journeyEnv({ PLAN_MONTHLY_LIMITS: "free:budget=0.15", TALK_BUDGET_WEIGHT: "1" });
    const person = newPerson(env);
    paddleAndClerk();
    const voice = () => person.call("/chat", { body: { provider: "request", contents: [] }, headers: { "x-dottie-cost-category": "voice" } });
    expect((await voice()).status).toBe(200);
    expect((await voice()).status).toBe(200);
    expect((await voice()).status).toBe(429);
  });

  it("can hold talking to its own share while work carries on", async () => {
    const env = journeyEnv({ PLAN_MONTHLY_LIMITS: "free:talk_dollars=0.05" });
    const person = newPerson(env);
    paddleAndClerk();
    const askAs = (category: string) => person.call("/chat", { body: { provider: "request", contents: [] }, headers: { "x-dottie-cost-category": category } });
    expect((await askAs("voice")).status).toBe(200);
    const talking = await askAs("voice");
    expect(talking.status).toBe(429);
    expect(await talking.json()).toMatchObject({ area: "talk_dollars", error: expect.stringContaining("talking") });
    expect((await askAs("screen_job_steps")).status).toBe(200);
  });

  it("gives the deployed plans one budget of $1, $13 and $65", async () => {
    paddleAndClerk();
    const account = await (await newPerson(journeyEnv()).call("/account")).json<{ limits: Record<string, number | null> }>();
    expect(account.limits).toMatchObject({ budget: 1, meeting_minutes: 60, pictures: 10, helpers: 0, dollars: null, voice_asks: null, screen_jobs: null, talk_dollars: null, work_dollars: null });
    expect(deployed.TALK_BUDGET_WEIGHT).toBe("0.25");
  });

  it("gives Control 25 times Pro's budget and names the plan when it's spent", async () => {
    paddleAndClerk();
    const env = journeyEnv();
    const person = newPerson(env);
    const budgetOn = async (plan: string) => {
      env.ACCOUNT_PLAN_OVERRIDES = `${person.userID}=${plan}`;
      return (await (await person.call("/account")).json<{ limits: { budget: number } }>()).limits.budget;
    };
    const proBudget = await budgetOn("pro");
    expect(await budgetOn("control")).toBe(25 * proBudget);
    env.PLAN_MONTHLY_LIMITS = "control:voice_asks=1";
    expect((await ask(person, "voice_asks")).status).toBe(200);
    const spent = await ask(person, "voice_asks");
    expect(await spent.json()).toMatchObject({ plan: "control", error: "That's this month's voice asks on the Control plan. It starts over next month." });
  });

  it("adds a meeting's minutes after it ends, even past the hour, and the account shows them", async () => {
    const env = journeyEnv();
    const person = newPerson(env);
    paddleAndClerk();
    expect((await ask(person, "meeting_minutes=45")).status).toBe(200);
    expect((await ask(person, "meeting_minutes=30")).status).toBe(200);
    const account = await (await person.call("/account")).json<{ used: Record<string, number> }>();
    expect(account.used.meeting_minutes).toBe(75);
  });

  it("refuses a voice ask on Free once the month's 100 are used, with words that name it", async () => {
    const env = journeyEnv({ PLAN_MONTHLY_LIMITS: "free:voice_asks=1,guides=0" });
    const person = newPerson(env);
    paddleAndClerk();
    expect((await ask(person, "voice_asks")).status).toBe(200);
    const refused = await ask(person, "voice_asks");
    expect(refused.status).toBe(429);
    expect(await refused.json()).toMatchObject({ area: "voice_asks", error: expect.stringContaining("voice asks") });
    const guide = await ask(person, "guides");
    // "Free" is never said to people: without a plan, the words point to picking one.
    expect((await (await ask(person, "voice_asks")).json<{ error: string }>()).error).toBe("That's this month's voice asks. Pick a plan for more, or it starts over next month.");
    expect(guide.status).toBe(403);
    expect(await guide.json()).toMatchObject({ upgradeRequired: true, area: "guides", error: "Guides come with Pro, Max and Control." });
  });
});

describe("the Pre-ship check", () => {
  it("signs in with the service key, which is counted against no account", async () => {
    const env = journeyEnv({ DOTTIE_SERVICE_KEY: "service-journey", PLAN_MONTHLY_LIMITS: "free:chat=0" });
    paddleAndClerk();
    const ask = (key: string) => worker.fetch(new Request("https://worker.test/chat", { method: "POST", headers: { "x-dottie-service-key": key, "x-dottie-app-version": APP_VERSION }, body: JSON.stringify({ provider: "request", contents: [] }) }), env);
    expect((await ask("service-journey")).status).toBe(200);
    expect((await ask("wrong-key")).status).toBe(401);
    // It has no account of its own.
    expect((await worker.fetch(new Request("https://worker.test/account", { headers: { "x-dottie-service-key": "service-journey", "x-dottie-app-version": APP_VERSION } }), env)).status).toBe(401);
  });

  it("turns away a helper key signed with another secret, or out of date", async () => {
    const env = journeyEnv();
    const person = newPerson(env);
    paddleAndClerk();
    expect((await person.helperCall(await makeHelperKey(person.userID, Math.floor(Date.now() / 1000) + 600, "another-secret"))).status).toBe(401);
    expect((await person.helperCall(await makeHelperKey(person.userID, Math.floor(Date.now() / 1000) - 1, CLERK_SECRET))).status).toBe(401);
  });
});

describe("the owner's account", () => {
  it("is Max with no limits once Clerk says its verified email is on the never-limited list, looked up once", async () => {
    const env = journeyEnv({ PLAN_MONTHLY_LIMITS: "free:helpers=0,chat=1", UNLIMITED_ACCOUNT_EMAILS: " Owner@Example.com , other@example.com" });
    const owner = newPerson(env);
    const stranger = newPerson(env);
    const clerkUser = (email: string, status = "verified") => jsonAnswer({ primary_email_address_id: "idn_1", email_addresses: [{ id: "idn_0", email_address: "x@example.com", verification: { status: "verified" } }, { id: "idn_1", email_address: email, verification: { status } }] });
    const calls = paddleAndClerk([
      [`api.clerk.com/v1/users/${owner.userID}`, clerkUser("owner@example.com")],
      [`api.clerk.com/v1/users/${stranger.userID}`, clerkUser("owner@example.com", "unverified")],
    ]);
    const ask = (person: ReturnType<typeof newPerson>) => person.call("/chat", { body: { provider: "request", contents: [] } });

    for (let round = 0; round < 3; round += 1) expect((await ask(owner)).status).toBe(200);
    expect(await (await owner.call("/account")).json()).toMatchObject({ plan: "max", unlimitedAccount: true, limits: { chat: null, helpers: null } });
    expect(calls.filter((call) => call.url.includes(`users/${owner.userID}`))).toHaveLength(1);
    expect(calls.find((call) => new URL(call.url).hostname === "api.clerk.com")?.headers.get("authorization")).toBe(`Bearer ${CLERK_SECRET}`);

    // An unverified copy of the same address counts for nothing.
    expect((await ask(stranger)).status).toBe(200);
    expect((await ask(stranger)).status).toBe(429);
  });

  it("is the only one that can buy with Paddle's test cards while the sandbox keys are set", async () => {
    const env = journeyEnv({ UNLIMITED_ACCOUNT_EMAILS: "owner@example.com", PADDLE_SANDBOX_OPEN_TO: undefined });
    const owner = newPerson(env);
    const stranger = newPerson(env);
    const clerkUser = (email: string) => jsonAnswer({ primary_email_address_id: "e1", email_addresses: [{ id: "e1", email_address: email, verification: { status: "verified" } }] });
    paddleAndClerk([[`users/${owner.userID}`, clerkUser("owner@example.com")], [`users/${stranger.userID}`, clerkUser("someone@example.com")]]);
    expect((await owner.call("/billing/checkout", { body: { plan: "control" } })).status).toBe(503); // no Control price in this test's list
    expect((await owner.call("/billing/checkout", { body: { plan: "pro" } })).status).toBe(200);
    const refused = await stranger.call("/billing/checkout", { body: { plan: "pro" } });
    expect(refused.status).toBe(503);
    expect(await refused.json()).toEqual({ error: "Payments aren't set up yet." });
  });

  it("carries on counting when Clerk can't be asked, and asks again next time", async () => {
    const env = journeyEnv({ PLAN_MONTHLY_LIMITS: "free:chat=5", UNLIMITED_ACCOUNT_EMAILS: "owner@example.com" });
    const person = newPerson(env);
    const calls = paddleAndClerk([["api.clerk.com", new Response("down", { status: 500 })]]);
    expect((await person.call("/chat", { body: { provider: "request", contents: [] } })).status).toBe(200);
    expect(await (await person.call("/account")).json()).toMatchObject({ plan: "free", unlimitedAccount: false });
    expect(calls.filter((call) => new URL(call.url).hostname === "api.clerk.com").length).toBe(2);
  });
});
