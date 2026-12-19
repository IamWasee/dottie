import { env as workerBindings } from "cloudflare:test";
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import worker from "../src/index";
import type { Env } from "../src/index";
import {
  AccountStore,
  accountBilling,
  accountResponse,
  hasServiceKey,
  helperKeyResponse,
  makeHelperKey,
  monthKey,
  planMonthlyLimits,
  planOverrides,
  planRefusal,
  recordAccountSpend,
  updateAccountBilling,
  userForCustomer,
  verifyHelperKey,
  clerkPrimaryEmail,
  unlimitedAccountEmails,
  DEFAULT_PLAN_LIMITS,
  featureUse,
  spendBar,
  talkBudgetWeight,
} from "../src/accounts";
import { billingDonePage, billingPortalResponse, checkoutResponse, handleStripeWebhook, isGenuineStripeEvent, paymentsReady, planForPrice, planForSubscription, stripeForm, stripePrices } from "../src/stripeBilling";
import { signedInAccount } from "../src/clerkAuth";
import { splitPassthroughKey } from "../src/usageLimits";
import { fakeFetch, jsonAnswer } from "./helpers";

const deployedLimits = (workerBindings as unknown as Env).PLAN_MONTHLY_LIMITS;

const ACCOUNT_STORE = (workerBindings as unknown as Env).ACCOUNT_STORE!;
const PRICES = "pro_monthly=price_pro_m,pro_yearly=price_pro_y,max_monthly=price_max_m,max_yearly=price_max_y";
let storeNumber = 0;
const freshUser = () => `user_unit_${(storeNumber += 1)}_${Date.now()}`;

/** A store binding whose every call fails, like one Cloudflare can't reach. */
const brokenStore = {
  idFromName: (name: string) => name,
  get: () => ({ fetch: async () => { throw new Error("store unreachable"); } }),
} as unknown as DurableObjectNamespace;

async function webhookRequest(event: unknown, secret = "whsec_unit", signedAt = Math.floor(Date.now() / 1000)): Promise<Request> {
  const payload = typeof event === "string" ? event : JSON.stringify(event);
  const key = await crypto.subtle.importKey("raw", new TextEncoder().encode(secret), { name: "HMAC", hash: "SHA-256" }, false, ["sign"]);
  const signature = new Uint8Array(await crypto.subtle.sign("HMAC", key, new TextEncoder().encode(`${signedAt}.${payload}`)));
  const hex = [...signature].map((byte) => byte.toString(16).padStart(2, "0")).join("");
  return new Request("https://worker.test/stripe/webhook", { method: "POST", headers: { "stripe-signature": `t=${signedAt},v1=${hex}` }, body: payload });
}

beforeEach(() => {
  vi.spyOn(console, "warn").mockImplementation(() => {});
  vi.spyOn(console, "error").mockImplementation(() => {});
  vi.spyOn(console, "log").mockImplementation(() => {});
});

afterEach(() => {
  vi.unstubAllGlobals();
  vi.restoreAllMocks();
});

describe("plan settings", () => {
  it("reads limits per plan, keeps Free's no-helpers default and skips nonsense", () => {
    expect(planMonthlyLimits(undefined)).toEqual(DEFAULT_PLAN_LIMITS);
    expect(planMonthlyLimits(" pro: chat=100 , dollars=12.5 ; max:search=5,bogus=3,chat=-1,voice=,screen_jobs=300 ; team:chat=1 ; nonsense")).toEqual({
      free: DEFAULT_PLAN_LIMITS.free,
      pro: { chat: 100, dollars: 12.5 },
      max: { search: 5, screen_jobs: 300 },
    });
    expect(planMonthlyLimits("free:chat=10").free).toEqual({ chat: 10 });
  });

  it("reads plans set by hand", () => {
    expect([...planOverrides(" user_a=max, user_b=gold ,=pro,user_c=free")]).toEqual([["user_a", "max"], ["user_c", "free"]]);
    expect(planOverrides(undefined).size).toBe(0);
  });

  it("names the month in UTC", () => {
    expect(monthKey(new Date("2026-12-31T23:59:59Z"))).toBe("2026-12");
  });
});

describe("helper keys and the service key", () => {
  it("makes a key that names its user and checks it", async () => {
    const key = await makeHelperKey("user_ü/1", 2_000_000_000, "secret");
    expect(await verifyHelperKey(key, "secret", 1_900_000_000)).toEqual({ userID: "user_ü/1", expiresAt: 2_000_000_000 });
    expect(await verifyHelperKey(key, undefined)).toBeUndefined();
    expect(await verifyHelperKey("dhk1.bad", "secret")).toBeUndefined();
    expect(await verifyHelperKey(key.replace("dhk1.", "dhk1.A"), "secret", 1_900_000_000)).toBeUndefined();
    expect(await verifyHelperKey(`dhk1.%%%.${2_000_000_000}.${key.split(".")[3]}`, "secret", 1_900_000_000)).toBeUndefined();
    expect(await verifyHelperKey(`dhk1.a.${2_000_000_000}.${key.split(".")[3]}`, "secret", 1_900_000_000)).toBeUndefined();
  });

  it("hands out a day's key, or says helpers can't sign in without Clerk's secret", async () => {
    const answer = (await (await helperKeyResponse("user_x", { CLERK_SECRET_KEY: "s" }, 1000)).json()) as { expiresAt: number };
    expect(answer.expiresAt).toBe(1000 + 86_400);
    expect((await helperKeyResponse("user_x", {})).status).toBe(503);
  });

  it("finds the helper key in Gemini CLI's key, with or without the install id and version", () => {
    expect(splitPassthroughKey("secret:0123456789abcdef0123:hk=dhk1.a.1.b:v1.0.97")).toEqual({ secret: "secret", installID: "0123456789abcdef0123", helperKey: "dhk1.a.1.b" });
    expect(splitPassthroughKey("secret:hk=dhk1.a.1.b")).toEqual({ secret: "secret", helperKey: "dhk1.a.1.b" });
    expect(splitPassthroughKey("secret:0123456789abcdef0123")).toEqual({ secret: "secret", installID: "0123456789abcdef0123" });
  });

  it("takes the service key only when it matches", () => {
    const request = (key?: string) => new Request("https://w.test", { headers: key ? { "x-dottie-service-key": key } : {} });
    expect(hasServiceKey(request("k"), { DOTTIE_SERVICE_KEY: "k" })).toBe(true);
    expect(hasServiceKey(request("x"), { DOTTIE_SERVICE_KEY: "k" })).toBe(false);
    expect(hasServiceKey(request(), { DOTTIE_SERVICE_KEY: "k" })).toBe(false);
    expect(hasServiceKey(request("k"), {})).toBe(false);
  });

  it("signs a helper in by its key, and the Pre-ship check by the service key", async () => {
    const key = await makeHelperKey("user_h", Math.floor(Date.now() / 1000) + 60, "clerk-secret");
    const env = { CLERK_ISSUER: "https://clerk.dottie.test", REQUIRE_SIGN_IN: "on", CLERK_SECRET_KEY: "clerk-secret", DOTTIE_SERVICE_KEY: "svc" };
    const helper = await signedInAccount(new Request(`https://w.test/gemini/x?key=s:hk=${key}`), env);
    expect(helper.session).toMatchObject({ userID: "user_h", via: "helperKey" });
    const service = await signedInAccount(new Request("https://w.test", { headers: { "x-dottie-service-key": "svc" } }), env);
    expect(service.session).toMatchObject({ userID: "service", via: "serviceKey" });
    expect((await signedInAccount(new Request(`https://w.test/gemini/x?key=s:hk=dhk1.forged.1.${"a".repeat(43)}`), env)).refusal?.status).toBe(401);
  });
});

describe("each account's month", () => {
  it("lets everything through without a store, a counted area or for the owner's Mac", async () => {
    const chat = new Request("https://w.test/chat", { method: "POST", headers: { "x-dottie-install": "owner-mac" } });
    expect(await planRefusal(chat, new URL(chat.url), "u", {})).toBeUndefined();
    expect(await planRefusal(new Request("https://w.test/config"), new URL("https://w.test/config"), "u", { ACCOUNT_STORE })).toBeUndefined();
    expect(await planRefusal(chat, new URL(chat.url), "u", { ACCOUNT_STORE, PLAN_MONTHLY_LIMITS: "free:chat=0", UNLIMITED_INSTALL_IDS: "owner-mac" })).toBeUndefined();
  });

  it("never blocks anyone when the store fails", async () => {
    const warn = vi.spyOn(console, "warn").mockImplementation(() => {});
    const chat = new Request("https://w.test/chat", { method: "POST" });
    expect(await planRefusal(chat, new URL(chat.url), "u", { ACCOUNT_STORE: brokenStore, PLAN_MONTHLY_LIMITS: "free:chat=0" })).toBeUndefined();
    await recordAccountSpend("u", 1, { ACCOUNT_STORE: brokenStore });
    expect(warn).toHaveBeenCalledTimes(2);
  });

  it("starts the counts again each month and keeps the plan", async () => {
    const userID = freshUser();
    const chat = new Request("https://w.test/chat", { method: "POST" });
    const settings = { ACCOUNT_STORE, PLAN_MONTHLY_LIMITS: "free:chat=1" };
    await updateAccountBilling(userID, { plan: "free", customerID: "cus_m" }, 10, settings);
    expect(await planRefusal(chat, new URL(chat.url), userID, settings, new Date("2026-11-30T12:00:00Z"))).toBeUndefined();
    expect((await planRefusal(chat, new URL(chat.url), userID, settings, new Date("2026-11-30T12:00:00Z")))?.status).toBe(429);
    expect(await planRefusal(chat, new URL(chat.url), userID, settings, new Date("2026-12-01T00:00:00Z"))).toBeUndefined();
    expect((await accountBilling(userID, settings))?.customerID).toBe("cus_m");
  });

  it("adds only real dollars, and nothing without a store", async () => {
    const userID = freshUser();
    await recordAccountSpend(userID, 0.25, { ACCOUNT_STORE });
    await recordAccountSpend(userID, -3, { ACCOUNT_STORE });
    await recordAccountSpend(userID, 0.25, {});
    const store = ACCOUNT_STORE.get(ACCOUNT_STORE.idFromName(`user:${userID}`));
    await store.fetch("https://account/spend", { method: "POST", body: JSON.stringify({ month: monthKey(new Date()), dollars: "lots" }) });
    const summary = (await (await accountResponse(new Request("https://w.test/account"), userID, { ACCOUNT_STORE }, false)).json()) as { used: { dollars: number } };
    expect(summary.used.dollars).toBe(0.25);
  });

  it("answers without a store with nothing, and a store asked for a path it doesn't know with 404", async () => {
    expect(await accountBilling("u", {})).toBeUndefined();
    expect(await updateAccountBilling("u", {}, 1, {})).toBe(false);
    expect(await userForCustomer("cus", {})).toBeUndefined();
    expect((await accountResponse(new Request("https://w.test"), "u", {}, false)).status).toBe(503);
    const store = ACCOUNT_STORE.get(ACCOUNT_STORE.idFromName("unit-404"));
    expect((await store.fetch("https://account/nowhere")).status).toBe(404);
    expect((await store.fetch("https://account/owner", { method: "POST", body: "not json" })).status).toBe(200);
  });

  it("links a customer from Checkout without undoing a newer plan", async () => {
    const userID = freshUser();
    await updateAccountBilling(userID, { plan: "max", subscriptionStatus: "active" }, 50, { ACCOUNT_STORE });
    expect(await updateAccountBilling(userID, { customerID: "cus_l", plan: "free" }, 0, { ACCOUNT_STORE })).toBe(true);
    expect(await updateAccountBilling(userID, { customerID: "cus_other" }, 0, { ACCOUNT_STORE })).toBe(false);
    expect(await updateAccountBilling(userID, { plan: "gold" as never }, 60, { ACCOUNT_STORE })).toBe(true);
    expect(await accountBilling(userID, { ACCOUNT_STORE })).toMatchObject({ plan: "max", customerID: "cus_l" });
  });
});

describe("Stripe settings", () => {
  it("reads only Dottie's four prices", () => {
    expect([...stripePrices("pro_monthly=price_1, max_yearly=price_2, team_monthly=price_3, pro_yearly=prod_4")]).toEqual([["pro_monthly", "price_1"], ["max_yearly", "price_2"]]);
    expect(planForPrice("price_2", "max_yearly=price_2")).toBe("max");
    expect(planForPrice("price_9", "max_yearly=price_2")).toBeUndefined();
    expect(planForPrice(undefined, PRICES)).toBeUndefined();
    expect(paymentsReady({ STRIPE_SECRET_KEY: "sk", STRIPE_PRICES: PRICES })).toBe(true);
    expect(paymentsReady({ STRIPE_SECRET_KEY: "sk" })).toBe(false);
    expect(stripeForm({ a: 1, "b[c]": "d e", skipped: undefined })).toBe("a=1&b%5Bc%5D=d+e");
  });

  it("gives a plan only to a paid subscription with a known price", () => {
    const subscription = (status: string, priceID = "price_max_m") => ({ status, items: { data: [{ price: { id: priceID } }] } });
    expect(planForSubscription(subscription("active"), "customer.subscription.updated", PRICES)).toBe("max");
    expect(planForSubscription(subscription("past_due"), "customer.subscription.updated", PRICES)).toBe("max");
    expect(planForSubscription(subscription("unpaid"), "customer.subscription.updated", PRICES)).toBe("free");
    expect(planForSubscription(subscription("active", "price_other"), "customer.subscription.updated", PRICES)).toBe("free");
    expect(planForSubscription(subscription("active"), "customer.subscription.deleted", PRICES)).toBe("free");
  });
});

describe("Checkout and the billing portal", () => {
  const checkout = (body: unknown) => new Request("https://worker.test/billing/checkout", { method: "POST", body: JSON.stringify(body) });

  it("says payments aren't set up, or asks for a real plan", async () => {
    const url = new URL("https://worker.test/billing/checkout");
    expect((await checkoutResponse(checkout({ plan: "pro" }), url, "u", {})).status).toBe(503);
    expect((await checkoutResponse(checkout({ plan: "pro" }), url, "u", { STRIPE_SECRET_KEY: "sk" })).status).toBe(503);
    expect((await checkoutResponse(checkout({ plan: "gold" }), url, "u", { STRIPE_SECRET_KEY: "sk", STRIPE_PRICES: PRICES })).status).toBe(400);
    expect((await billingPortalResponse(url, "u", {})).status).toBe(503);
  });

  it("asks Stripe for a yearly Max checkout, and says so when Stripe fails", async () => {
    const settings = { ACCOUNT_STORE, STRIPE_SECRET_KEY: "sk", STRIPE_PRICES: PRICES };
    const url = new URL("https://worker.test/billing/checkout");
    const calls = fakeFetch([["checkout/sessions", jsonAnswer({ url: "https://checkout.stripe.com/x" })]]);
    expect(await (await checkoutResponse(checkout({ plan: "max", period: "yearly" }), url, freshUser(), settings)).json()).toEqual({ url: "https://checkout.stripe.com/x" });
    expect(new URLSearchParams(calls[0].bodyText).get("line_items[0][price]")).toBe("price_max_y");
    fakeFetch([["checkout/sessions", new Response("no", { status: 500 })]]);
    expect((await checkoutResponse(checkout({ plan: "pro" }), url, freshUser(), settings)).status).toBe(502);
  });

  it("sends a subscriber to the portal, and says so when there's nothing to manage or Stripe fails", async () => {
    const settings = { ACCOUNT_STORE, STRIPE_SECRET_KEY: "sk", STRIPE_PRICES: PRICES };
    const url = new URL("https://worker.test/billing/portal");
    expect((await billingPortalResponse(url, freshUser(), settings)).status).toBe(404);
    const subscriber = freshUser();
    await updateAccountBilling(subscriber, { plan: "pro", customerID: "cus_p", subscriptionStatus: "active" }, 5, settings);
    fakeFetch([["billing_portal", new Response("no", { status: 500 })]]);
    expect((await billingPortalResponse(url, subscriber, settings)).status).toBe(502);
    expect((await checkoutResponse(checkout({ plan: "max" }), url, subscriber, settings)).status).toBe(502);
  });

  it("shows a page after paying, cancelling or managing", async () => {
    for (const [result, words] of [["success", "all set"], ["cancel", "Nothing was charged"], ["portal", "All done"], ["", "All done"]]) {
      const page = billingDonePage(new URL(`https://worker.test/billing/done?result=${result}`));
      expect(page.headers.get("content-type")).toContain("text/html");
      expect(await page.text()).toContain(words);
    }
  });
});

describe("Stripe's webhook", () => {
  const settings = { ACCOUNT_STORE, STRIPE_WEBHOOK_SECRET: "whsec_unit", STRIPE_PRICES: PRICES };

  it("checks the signature and its time", async () => {
    const now = 1_800_000_000;
    const request = await webhookRequest({ type: "x" }, "whsec_unit", now);
    const signature = request.headers.get("stripe-signature")!;
    expect(await isGenuineStripeEvent(await request.clone().text(), signature, "whsec_unit", now)).toBe(true);
    expect(await isGenuineStripeEvent(await request.clone().text(), signature, "whsec_unit", now + 301)).toBe(false);
    expect(await isGenuineStripeEvent("changed", signature, "whsec_unit", now)).toBe(false);
    expect(await isGenuineStripeEvent("{}", "t=abc,v1=00", "whsec_unit", now)).toBe(false);
    expect(await isGenuineStripeEvent("{}", `t=${now}`, "whsec_unit", now)).toBe(false);
    expect(await isGenuineStripeEvent("{}", `t=${now},v1=short`, "whsec_unit", now)).toBe(false);
  });

  it("turns away an unsigned, wrongly signed or broken event, and waits for its secret", async () => {
    expect((await handleStripeWebhook(await webhookRequest({}), {})).status).toBe(503);
    expect((await handleStripeWebhook(await webhookRequest({}, "whsec_other"), settings)).status).toBe(400);
    expect((await handleStripeWebhook(await webhookRequest("not json"), settings)).status).toBe(400);
  });

  it("acknowledges events it doesn't use and subscriptions it can't place", async () => {
    expect(await (await handleStripeWebhook(await webhookRequest({ type: "invoice.paid", data: { object: {} } }), settings)).json()).toEqual({ received: true });
    expect(await (await handleStripeWebhook(await webhookRequest({ type: "checkout.session.completed", data: { object: {} } }), settings)).json()).toEqual({ received: true });
    expect(await (await handleStripeWebhook(await webhookRequest({ type: "customer.subscription.updated", data: { object: { customer: "cus_nobody" } } }), settings)).json()).toEqual({ received: true, matched: false });
    expect(await (await handleStripeWebhook(await webhookRequest({ type: "customer.subscription.updated", data: { object: {} } }), settings)).json()).toEqual({ received: true, matched: false });
  });

  it("reads the period end from older API versions and a user named in the metadata", async () => {
    const userID = freshUser();
    const event = { type: "customer.subscription.updated", created: 100, data: { object: { id: "sub_o", status: "active", current_period_end: 999, metadata: { userID }, items: { data: [{ price: { id: "price_max_y" } }] } } } };
    expect((await handleStripeWebhook(await webhookRequest(event), settings)).status).toBe(200);
    expect(await accountBilling(userID, settings)).toMatchObject({ plan: "max", periodEnd: 999, subscriptionID: "sub_o" });
  });

  it("asks Stripe to try again when the store fails", async () => {
    const event = { type: "customer.subscription.updated", created: 1, data: { object: { metadata: { userID: "u" }, status: "active" } } };
    expect((await handleStripeWebhook(await webhookRequest(event), { ...settings, ACCOUNT_STORE: brokenStore })).status).toBe(500);
  });

  it("is reached before the shared secret, and its errors don't leak", async () => {
    const env = { ...(workerBindings as unknown as Env), APP_SHARED_SECRET: "shared", STRIPE_WEBHOOK_SECRET: "whsec_unit", STRIPE_PRICES: PRICES };
    expect((await worker.fetch(await webhookRequest({ type: "invoice.paid", data: { object: {} } }), env)).status).toBe(200);
    const broken = { ...env, STRIPE_WEBHOOK_SECRET: undefined };
    vi.spyOn(Request.prototype, "text").mockRejectedValueOnce(new Error("boom"));
    expect((await worker.fetch(await webhookRequest({}), { ...broken, STRIPE_WEBHOOK_SECRET: "whsec_unit" })).status).toBe(500);
  });
});

describe("never-limited emails", () => {
  it("reads the list and asks Clerk only with its secret", async () => {
    expect(unlimitedAccountEmails(" A@B.com,,nope , c@d.io")).toEqual(["a@b.com", "c@d.io"]);
    expect(unlimitedAccountEmails(undefined)).toEqual([]);
    expect(await clerkPrimaryEmail("user_1", undefined)).toBeUndefined();
    fakeFetch([["api.clerk.com", jsonAnswer({ email_addresses: [] })]]);
    expect(await clerkPrimaryEmail("user_1", "sk")).toBe("");
    vi.stubGlobal("fetch", async () => { throw new Error("offline"); });
    expect(await clerkPrimaryEmail("user_1", "sk")).toBeUndefined();
  });

  it("keeps an email the store is told, lowercased", async () => {
    const store = ACCOUNT_STORE.get(ACCOUNT_STORE.idFromName(`user:${freshUser()}`));
    expect(await (await store.fetch("https://account/email")).json()).toEqual({ email: null });
    expect(await (await store.fetch("https://account/email", { method: "POST", body: JSON.stringify({ email: "Me@X.com" }) })).json()).toEqual({ email: "me@x.com" });
  });
});

describe("the AccountStore class", () => {
  it("is the one the Worker exports", async () => {
    const { AccountStore: exported } = await import("../src/index");
    expect(exported).toBe(AccountStore);
  });
});

describe("Wasee's plan limits", () => {
  it("are the defaults and the deployed setting", () => {
    expect(DEFAULT_PLAN_LIMITS.free).toEqual({ helpers: 0, meeting_minutes: 60, pictures: 10, budget: 1 });
    expect(DEFAULT_PLAN_LIMITS.pro).toEqual({ pictures: 100, budget: 13 });
    expect(DEFAULT_PLAN_LIMITS.max).toEqual({ pictures: 100, budget: 65 });
    expect(planMonthlyLimits(deployedLimits)).toEqual(DEFAULT_PLAN_LIMITS);
  });

  it("puts screen jobs, guides, coding builds and helpers on the work side, the rest on talking", () => {
    for (const key of ["screen_job_steps/screen", "screen_job_plan/plan", "jev", "jev_advisor/advisor", "guides/default", "drawing_and_teaching/default", "helpers", "watch_and_learn/request"]) {
      expect(spendBar(key)).toBe("work_dollars");
    }
    for (const key of ["voice/talk", "voice/request", "meetings/groq", "memory/default", "unlabeled/default", ""]) {
      expect(spendBar(key)).toBe("talk_dollars");
    }
  });

  it("reads the talking weight, keeping a quarter for nonsense", () => {
    expect(talkBudgetWeight(undefined)).toBe(0.25);
    expect(talkBudgetWeight("")).toBe(0.25);
    expect(talkBudgetWeight("0.5")).toBe(0.5);
    expect(talkBudgetWeight("0")).toBe(0);
    expect(talkBudgetWeight("1")).toBe(1);
    expect(talkBudgetWeight("2")).toBe(0.25);
    expect(talkBudgetWeight("-1")).toBe(0.25);
    expect(talkBudgetWeight("lots")).toBe(0.25);
  });

  it("reads the use a request reports", () => {
    expect(featureUse("screen_jobs")).toEqual({ name: "screen_jobs", amount: 1 });
    expect(featureUse(" voice_asks ")).toEqual({ name: "voice_asks", amount: 1 });
    expect(featureUse("guides=40")).toEqual({ name: "guides", amount: 1 });
    expect(featureUse("meeting_minutes=42")).toEqual({ name: "meeting_minutes", amount: 42 });
    expect(featureUse("meeting_minutes")).toEqual({ name: "meeting_minutes", amount: 1 });
    expect(featureUse("meeting_minutes=0")).toBeUndefined();
    expect(featureUse("pictures")).toBeUndefined();
    expect(featureUse("chat")).toBeUndefined();
    expect(featureUse("screen_jobs=-1")).toBeUndefined();
    expect(featureUse(null)).toBeUndefined();
    expect(featureUse("")).toBeUndefined();
  });
});
