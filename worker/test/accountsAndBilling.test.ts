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
import { billingDonePage, billingPayPage, billingPortalResponse, checkoutResponse, handlePaddleWebhook, isGenuinePaddleEvent, paddleAPIBase, paddlePrices, paymentsReady, planForPrice, planForSubscription, type BillingSettings } from "../src/paddleBilling";
import { signedInAccount } from "../src/clerkAuth";
import { splitPassthroughKey } from "../src/usageLimits";
import { fakeFetch, jsonAnswer } from "./helpers";

const deployedLimits = (workerBindings as unknown as Env).PLAN_MONTHLY_LIMITS;

const ACCOUNT_STORE = (workerBindings as unknown as Env).ACCOUNT_STORE!;
const PRICES = "pro_monthly=pri_pro_m,pro_yearly=pri_pro_y,max_monthly=pri_max_m,max_yearly=pri_max_y";
const API_KEY = "pdl_sdbx_apikey_unit";
const CLIENT_TOKEN = "test_unitclienttoken";
let storeNumber = 0;
const freshUser = () => `user_unit_${(storeNumber += 1)}_${Date.now()}`;

/** A store binding whose every call fails, like one Cloudflare can't reach. */
const brokenStore = {
  idFromName: (name: string) => name,
  get: () => ({ fetch: async () => { throw new Error("store unreachable"); } }),
} as unknown as DurableObjectNamespace;

async function webhookRequest(event: unknown, secret = "pdl_ntfset_unit", signedAt = Math.floor(Date.now() / 1000)): Promise<Request> {
  const payload = typeof event === "string" ? event : JSON.stringify(event);
  const key = await crypto.subtle.importKey("raw", new TextEncoder().encode(secret), { name: "HMAC", hash: "SHA-256" }, false, ["sign"]);
  const signature = new Uint8Array(await crypto.subtle.sign("HMAC", key, new TextEncoder().encode(`${signedAt}:${payload}`)));
  const hex = [...signature].map((byte) => byte.toString(16).padStart(2, "0")).join("");
  return new Request("https://worker.test/paddle/webhook", { method: "POST", headers: { "paddle-signature": `ts=${signedAt};h1=${hex}` }, body: payload });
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
      control: DEFAULT_PLAN_LIMITS.control,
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

describe("Paddle settings", () => {
  it("reads only Dottie's own prices and picks sandbox or live by the key", () => {
    expect([...paddlePrices("pro_monthly=pri_1, max_yearly=pri_2, team_monthly=pri_3, pro_yearly=price_4, control_monthly=pri_5")]).toEqual([["pro_monthly", "pri_1"], ["max_yearly", "pri_2"], ["control_monthly", "pri_5"]]);
    expect(paddlePrices(undefined).size).toBe(0);
    expect(planForPrice("pri_2", "max_yearly=pri_2")).toBe("max");
    expect(planForPrice("pri_5", "control_monthly=pri_5")).toBe("control");
    expect(planForPrice("pri_9", "max_yearly=pri_2")).toBeUndefined();
    expect(planForPrice(undefined, PRICES)).toBeUndefined();
    expect(paymentsReady({ PADDLE_API_KEY: API_KEY, PADDLE_CLIENT_TOKEN: CLIENT_TOKEN, PADDLE_PRICES: PRICES })).toBe(true);
    expect(paymentsReady({ PADDLE_API_KEY: API_KEY, PADDLE_PRICES: PRICES })).toBe(false);
    expect(paymentsReady({ PADDLE_API_KEY: API_KEY, PADDLE_CLIENT_TOKEN: CLIENT_TOKEN })).toBe(false);
    expect(paddleAPIBase("pdl_sdbx_apikey_x")).toBe("https://sandbox-api.paddle.com");
    expect(paddleAPIBase("pdl_live_apikey_x")).toBe("https://api.paddle.com");
  });

  it("gives a plan only to a paid subscription with a known, active price", () => {
    const subscription = (status: string, items: unknown = [{ status: "active", price: { id: "pri_max_m" } }]) => ({ status, items });
    expect(planForSubscription(subscription("active"), PRICES)).toBe("max");
    expect(planForSubscription(subscription("trialing"), PRICES)).toBe("max");
    expect(planForSubscription(subscription("past_due"), PRICES)).toBe("max");
    expect(planForSubscription(subscription("paused"), PRICES)).toBe("free");
    expect(planForSubscription(subscription("canceled"), PRICES)).toBe("free");
    expect(planForSubscription(subscription("active", [{ status: "active", price: { id: "pri_other" } }]), PRICES)).toBe("free");
    expect(planForSubscription(subscription("active", [{ status: "inactive", price: { id: "pri_max_m" } }, { status: "active", price_id: "pri_pro_y" }]), PRICES)).toBe("pro");
    expect(planForSubscription(subscription("active", null), PRICES)).toBe("free");
  });
});

describe("Checkout and the customer portal", () => {
  const checkout = (body: unknown) => new Request("https://worker.test/billing/checkout", { method: "POST", body: JSON.stringify(body) });
  const ready = { ACCOUNT_STORE, PADDLE_SANDBOX_OPEN_TO: "everyone", PADDLE_API_KEY: API_KEY, PADDLE_CLIENT_TOKEN: CLIENT_TOKEN, PADDLE_PRICES: PRICES };

  it("says payments aren't set up, or asks for a real plan", async () => {
    const url = new URL("https://worker.test/billing/checkout");
    expect((await checkoutResponse(checkout({ plan: "pro" }), url, "u", {})).status).toBe(503);
    expect((await checkoutResponse(checkout({ plan: "pro" }), url, "u", { PADDLE_API_KEY: API_KEY })).status).toBe(503);
    expect((await checkoutResponse(checkout({ plan: "pro" }), url, "u", { PADDLE_API_KEY: API_KEY, PADDLE_CLIENT_TOKEN: CLIENT_TOKEN })).status).toBe(503);
    expect((await checkoutResponse(checkout({ plan: "gold" }), url, "u", ready)).status).toBe(400);
    expect((await billingPortalResponse("u", {})).status).toBe(503);
  });

  it("makes a transaction for a yearly Max and sends the app to the pay page, and says so when Paddle fails", async () => {
    const url = new URL("https://worker.test/billing/checkout");
    const userID = freshUser();
    const calls = fakeFetch([["sandbox-api.paddle.com/transactions", jsonAnswer({ data: { id: "txn_01abcdefghij" } })]]);
    expect(await (await checkoutResponse(checkout({ plan: "max", period: "yearly" }), url, userID, ready)).json()).toEqual({ url: "https://worker.test/billing/pay?transaction=txn_01abcdefghij" });
    expect(JSON.parse(calls[0].bodyText)).toEqual({ items: [{ price_id: "pri_max_y", quantity: 1 }], custom_data: { userID } });
    expect(calls[0].headers.get("authorization")).toBe(`Bearer ${API_KEY}`);
    fakeFetch([["/transactions", new Response("no", { status: 500 })]]);
    expect((await checkoutResponse(checkout({ plan: "pro" }), url, freshUser(), ready)).status).toBe(502);
  });

  it("names a known customer on a new checkout", async () => {
    const userID = freshUser();
    await updateAccountBilling(userID, { customerID: "ctm_known" }, 0, ready);
    const calls = fakeFetch([["/transactions", jsonAnswer({ data: { id: "txn_01abcdefghij" } })]]);
    await checkoutResponse(checkout({ plan: "pro" }), new URL("https://worker.test/billing/checkout"), userID, ready);
    expect(JSON.parse(calls[0].bodyText).customer_id).toBe("ctm_known");
  });

  it("sends a subscriber to the portal, and says so when there's nothing to manage or Paddle fails", async () => {
    const url = new URL("https://worker.test/billing/portal");
    expect((await billingPortalResponse(freshUser(), ready)).status).toBe(404);
    const subscriber = freshUser();
    await updateAccountBilling(subscriber, { plan: "pro", customerID: "ctm_p", subscriptionID: "sub_p", subscriptionStatus: "active" }, 5, ready);
    const calls = fakeFetch([["/customers/ctm_p/portal-sessions", jsonAnswer({ data: { urls: { general: { overview: "https://sandbox-customer-portal.paddle.com/cpl_1" } } } })]]);
    expect(await (await billingPortalResponse(subscriber, ready)).json()).toEqual({ url: "https://sandbox-customer-portal.paddle.com/cpl_1" });
    expect(JSON.parse(calls[0].bodyText)).toEqual({ subscription_ids: ["sub_p"] });
    expect(await (await checkoutResponse(checkout({ plan: "max" }), url, subscriber, ready)).json()).toEqual({ url: "https://sandbox-customer-portal.paddle.com/cpl_1", portal: true });
    const customerOnly = freshUser();
    await updateAccountBilling(customerOnly, { customerID: "ctm_c" }, 0, ready);
    const customerCalls = fakeFetch([["/customers/ctm_c/portal-sessions", jsonAnswer({ data: { urls: { general: {} } } })]]);
    expect((await billingPortalResponse(customerOnly, ready)).status).toBe(502);
    expect(JSON.parse(customerCalls[0].bodyText)).toEqual({});
    fakeFetch([["portal-sessions", new Response("no", { status: 500 })]]);
    expect((await billingPortalResponse(subscriber, ready)).status).toBe(502);
    expect((await checkoutResponse(checkout({ plan: "max" }), url, subscriber, ready)).status).toBe(502);
  });

  it("opens Paddle's checkout on the pay page, only for a real transaction and token", async () => {
    const pay = (query: string, settings: BillingSettings = ready) => billingPayPage(new URL(`https://worker.test/billing/pay${query}`), settings);
    const sandboxPage = pay("?transaction=txn_01abcdefghij");
    expect(sandboxPage.status).toBe(200);
    expect(sandboxPage.headers.get("x-frame-options")).toBe("DENY");
    const sandboxText = await sandboxPage.text();
    expect(sandboxText).toContain("https://cdn.paddle.com/paddle/v2/paddle.js");
    expect(sandboxText).toContain('"transactionId":"txn_01abcdefghij"');
    expect(sandboxText).toContain('"sandbox":true');
    expect(sandboxText).toContain('"successUrl":"https://worker.test/billing/done?result=success"');
    expect(await pay("?transaction=txn_01abcdefghij", { ...ready, PADDLE_CLIENT_TOKEN: "live_realtoken" }).text()).toContain('"sandbox":false');
    expect(pay("?transaction=txn_01abcdefghij</script>").status).toBe(400);
    expect(pay("").status).toBe(400);
    expect(pay("?transaction=txn_01abcdefghij", { ...ready, PADDLE_CLIENT_TOKEN: "test_bad\"token" }).status).toBe(503);
    expect(pay("?transaction=txn_01abcdefghij", { ...ready, PADDLE_CLIENT_TOKEN: undefined }).status).toBe(503);
    const website = pay("?transaction=txn_01abcdefghij", { ...ready, PADDLE_CHECKOUT_PAGE: "https://dottie.example/pay" });
    expect(website.status).toBe(302);
    expect(website.headers.get("location")).toBe("https://dottie.example/pay?_ptxn=txn_01abcdefghij");
    expect(pay("?transaction=txn_01abcdefghij", { ...ready, PADDLE_CHECKOUT_PAGE: "http://dottie.example/pay" }).status).toBe(200);
  });

  it("shows a page after paying, cancelling or managing", async () => {
    for (const [result, words] of [["success", "all set"], ["cancel", "Nothing was charged"], ["portal", "All done"], ["", "All done"]]) {
      const page = billingDonePage(new URL(`https://worker.test/billing/done?result=${result}`));
      expect(page.headers.get("content-type")).toContain("text/html");
      expect(await page.text()).toContain(words);
    }
  });
});

describe("the deployed Paddle setup", () => {
  it("names six different prices and a checkout token", () => {
    const deployed = workerBindings as unknown as Env;
    const prices = paddlePrices(deployed.PADDLE_PRICES);
    expect([...prices.keys()].sort()).toEqual(["control_monthly", "control_yearly", "max_monthly", "max_yearly", "pro_monthly", "pro_yearly"]);
    expect(new Set(prices.values()).size).toBe(6);
    expect(deployed.PADDLE_CLIENT_TOKEN).toMatch(/^(test|live)_[A-Za-z0-9]+$/);
    expect(deployed.PADDLE_SANDBOX_OPEN_TO).toBeUndefined();
  });
});

describe("Paddle's webhook", () => {
  const settings = { ACCOUNT_STORE, PADDLE_SANDBOX_OPEN_TO: "everyone", PADDLE_WEBHOOK_SECRET: "pdl_ntfset_unit", PADDLE_PRICES: PRICES, PADDLE_API_KEY: API_KEY };
  const subscription = (userID: string | undefined, overrides: Record<string, unknown> = {}) => ({
    id: "sub_w", status: "active", customer_id: "ctm_w", custom_data: userID ? { userID } : null,
    items: [{ status: "active", price: { id: "pri_pro_m" } }], current_billing_period: { ends_at: "2027-01-19T00:00:00Z" }, ...overrides,
  });

  it("checks the signature and its time", async () => {
    const now = 1_800_000_000;
    const request = await webhookRequest({ event_type: "x" }, "pdl_ntfset_unit", now);
    const signature = request.headers.get("paddle-signature")!;
    expect(await isGenuinePaddleEvent(await request.clone().text(), signature, "pdl_ntfset_unit", now)).toBe(true);
    expect(await isGenuinePaddleEvent(await request.clone().text(), `${signature};h1=${"0".repeat(64)}`, "pdl_ntfset_unit", now)).toBe(true);
    expect(await isGenuinePaddleEvent(await request.clone().text(), signature, "pdl_ntfset_unit", now + 301)).toBe(false);
    expect(await isGenuinePaddleEvent("changed", signature, "pdl_ntfset_unit", now)).toBe(false);
    expect(await isGenuinePaddleEvent("{}", "ts=abc;h1=00", "pdl_ntfset_unit", now)).toBe(false);
    expect(await isGenuinePaddleEvent("{}", `ts=${now}`, "pdl_ntfset_unit", now)).toBe(false);
    expect(await isGenuinePaddleEvent("{}", `ts=${now};h1=short`, "pdl_ntfset_unit", now)).toBe(false);
    expect(await isGenuinePaddleEvent("{}", `ts=${now};h1`, "pdl_ntfset_unit", now)).toBe(false);
  });

  it("turns away an unsigned, wrongly signed or broken event, and waits for its secret", async () => {
    expect((await handlePaddleWebhook(await webhookRequest({}), {})).status).toBe(503);
    expect((await handlePaddleWebhook(await webhookRequest({}, "pdl_ntfset_other"), settings)).status).toBe(400);
    expect((await handlePaddleWebhook(await webhookRequest("not json"), settings)).status).toBe(400);
  });

  it("acknowledges events it doesn't use and subscriptions it can't place", async () => {
    expect(await (await handlePaddleWebhook(await webhookRequest({ event_type: "customer.updated", data: {} }), settings)).json()).toEqual({ received: true });
    expect(await (await handlePaddleWebhook(await webhookRequest({ event_type: "transaction.completed", data: {} }), settings)).json()).toEqual({ received: true });
    expect(await (await handlePaddleWebhook(await webhookRequest({ data: {} }), settings)).json()).toEqual({ received: true });
    expect(await (await handlePaddleWebhook(await webhookRequest({ event_type: "subscription.updated", data: { customer_id: "ctm_nobody" } }), settings)).json()).toEqual({ received: true, matched: false });
    expect(await (await handlePaddleWebhook(await webhookRequest({ event_type: "subscription.updated" }), settings)).json()).toEqual({ received: true, matched: false });
  });

  it("sets the plan from a subscription that names the account, and drops it when cancelled", async () => {
    const userID = freshUser();
    const created = { event_type: "subscription.created", occurred_at: "2026-12-19T10:00:00Z", data: subscription(userID) };
    expect((await handlePaddleWebhook(await webhookRequest(created), settings)).status).toBe(200);
    expect(await accountBilling(userID, settings)).toMatchObject({ plan: "pro", customerID: "ctm_w", subscriptionID: "sub_w", subscriptionStatus: "active", periodEnd: Date.parse("2027-01-19T00:00:00Z") / 1000 });
    const canceled = { event_type: "subscription.canceled", occurred_at: "2026-12-20T10:00:00Z", data: subscription(undefined, { status: "canceled", current_billing_period: null }) };
    expect((await handlePaddleWebhook(await webhookRequest(canceled), settings)).status).toBe(200);
    expect(await accountBilling(userID, settings)).toMatchObject({ plan: "free", subscriptionStatus: "canceled" });
    const late = { event_type: "subscription.updated", occurred_at: "2026-12-19T11:00:00Z", data: subscription(userID) };
    await handlePaddleWebhook(await webhookRequest(late), settings);
    expect((await accountBilling(userID, settings))?.plan).toBe("free");
  });

  it("finds the subscription after the payment when its own event came first with no account", async () => {
    const userID = freshUser();
    const customerID = `ctm_${userID}`;
    const early = { event_type: "subscription.created", occurred_at: "2026-12-19T10:00:00Z", data: subscription(undefined, { customer_id: customerID }) };
    expect(await (await handlePaddleWebhook(await webhookRequest(early), settings)).json()).toEqual({ received: true, matched: false });
    const calls = fakeFetch([["sandbox-api.paddle.com/subscriptions/sub_t", jsonAnswer({ data: subscription(undefined, { id: "sub_t", customer_id: customerID, items: [{ status: "active", price: { id: "pri_max_y" } }] }) })]]);
    const paid = { event_type: "transaction.completed", occurred_at: "2026-12-19T10:00:05Z", data: { customer_id: customerID, subscription_id: "sub_t", custom_data: { userID } } };
    expect((await handlePaddleWebhook(await webhookRequest(paid), settings)).status).toBe(200);
    expect(calls[0].method).toBe("GET");
    expect(await accountBilling(userID, settings)).toMatchObject({ plan: "max", customerID, subscriptionID: "sub_t" });
    const renewal = { event_type: "subscription.updated", occurred_at: "2026-12-19T12:00:00Z", data: subscription(undefined, { id: "sub_t", customer_id: customerID }) };
    await handlePaddleWebhook(await webhookRequest(renewal), settings);
    expect((await accountBilling(userID, settings))?.plan).toBe("pro");
  });

  it("gives nobody but the owner a plan from the sandbox's test cards", async () => {
    const closed = { ...settings, PADDLE_SANDBOX_OPEN_TO: undefined };
    const event = (userID: string) => ({ event_type: "subscription.created", occurred_at: "2026-12-23T10:00:00Z", data: subscription(userID, { customer_id: `ctm_${userID}` }) });
    const stranger = freshUser();
    expect(await (await handlePaddleWebhook(await webhookRequest(event(stranger)), closed)).json()).toEqual({ received: true, matched: false });
    // The payment's own event can't link a stranger either, nor can one when the owner list is set but the email is someone else's.
    const withOwner = { ...closed, UNLIMITED_ACCOUNT_EMAILS: "owner@example.com" };
    const tellEmail = (userID: string, email: string) => ACCOUNT_STORE.get(ACCOUNT_STORE.idFromName(`user:${userID}`)).fetch("https://account/email", { method: "POST", body: JSON.stringify({ email }) });
    await tellEmail(stranger, "someone@example.com");
    fakeFetch([["/subscriptions/", jsonAnswer({ data: subscription(stranger) })]]);
    await handlePaddleWebhook(await webhookRequest({ event_type: "transaction.completed", data: { customer_id: "ctm_s", subscription_id: "sub_s", custom_data: { userID: stranger } } }), withOwner);
    expect((await accountBilling(stranger, settings))?.plan ?? "free").toBe("free");
    const owner = freshUser();
    await tellEmail(owner, "owner@example.com");
    await handlePaddleWebhook(await webhookRequest(event(owner)), withOwner);
    expect((await accountBilling(owner, settings))?.plan).toBe("pro");
    // Real keys: anyone who paid gets their plan.
    const buyer = freshUser();
    await handlePaddleWebhook(await webhookRequest(event(buyer)), { ...closed, PADDLE_API_KEY: "pdl_live_apikey_unit" });
    expect((await accountBilling(buyer, settings))?.plan).toBe("pro");
  });

  it("asks Paddle to try again when it can't read the subscription or the store fails", async () => {
    fakeFetch([["/subscriptions/", new Response("no", { status: 503 })]]);
    const paid = { event_type: "transaction.completed", occurred_at: "2026-12-19T10:00:05Z", data: { customer_id: "ctm_r", subscription_id: "sub_r", custom_data: { userID: freshUser() } } };
    expect((await handlePaddleWebhook(await webhookRequest(paid), settings)).status).toBe(500);
    const noKey = { event_type: "transaction.completed", data: { subscription_id: "sub_r" } };
    expect((await handlePaddleWebhook(await webhookRequest(noKey), { ...settings, PADDLE_API_KEY: undefined })).status).toBe(200);
    const event = { event_type: "subscription.updated", occurred_at: "nonsense", data: subscription("u") };
    expect((await handlePaddleWebhook(await webhookRequest(event), { ...settings, ACCOUNT_STORE: brokenStore })).status).toBe(500);
  });

  it("is reached before the shared secret, and its errors don't leak", async () => {
    const env = { ...(workerBindings as unknown as Env), APP_SHARED_SECRET: "shared", PADDLE_WEBHOOK_SECRET: "pdl_ntfset_unit", PADDLE_PRICES: PRICES };
    expect((await worker.fetch(await webhookRequest({ event_type: "customer.updated", data: {} }), env)).status).toBe(200);
    vi.spyOn(Request.prototype, "text").mockRejectedValueOnce(new Error("boom"));
    expect((await worker.fetch(await webhookRequest({}), env)).status).toBe(500);
    expect((await worker.fetch(new Request("https://worker.test/billing/pay?transaction=txn_01abcdefghij"), { ...env, PADDLE_CLIENT_TOKEN: CLIENT_TOKEN })).status).toBe(200);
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
