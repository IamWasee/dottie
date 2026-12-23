/**
 * Paying for Pro, Max and Control with Paddle (Wasee, 19 Dec: Paddle instead of
 * Stripe, which doesn't take sellers in Bangladesh). Paddle sells as the
 * merchant of record, so it also handles sales tax. Card details never touch
 * Dottie: the app asks for a checkout and opens it in the browser, Paddle
 * takes the payment, and Paddle's webhook tells the Worker which plan the
 * account now has (accounts.ts keeps it).
 *
 *   POST /billing/checkout  {plan: "pro"|"max"|"control", period: "monthly"|"yearly"}
 *                           → {url}: this Worker's /billing/pay page for a new
 *                           Paddle transaction, or the customer portal for
 *                           someone who already pays.
 *   GET  /billing/pay?transaction=txn_…
 *                           → the page that opens Paddle's checkout (Paddle.js),
 *                           or a redirect to PADDLE_CHECKOUT_PAGE (the website)
 *                           when that is set.
 *   POST /billing/portal    → {url}: Paddle's customer portal (plan, card, cancel).
 *   GET  /billing/done      → a small page the browser lands on afterwards.
 *   POST /paddle/webhook    → Paddle's events, checked with PADDLE_WEBHOOK_SECRET.
 *
 * Off (503 "Payments aren't set up yet") until PADDLE_API_KEY,
 * PADDLE_CLIENT_TOKEN and the prices in PADDLE_PRICES ("pro_monthly=pri_…,
 * pro_yearly=…,max_monthly=…,max_yearly=…,control_monthly=…,
 * control_yearly=…") are set. A sandbox API key
 * (pdl_sdbx_…) talks to Paddle's sandbox, a live one to the real thing.
 */
import { accountBilling, isUnlimitedAccount, rememberCustomer, updateAccountBilling, userForCustomer, type AccountSettings, type PlanName } from "./accounts";
import { jsonResponse, readJSONObject } from "./http";

export interface BillingSettings extends AccountSettings {
  /** Secret: Paddle's API key (pdl_sdbx_apikey_… or pdl_live_apikey_…). */
  PADDLE_API_KEY?: string;
  /** Secret: the notification destination's secret key, for Paddle-Signature. */
  PADDLE_WEBHOOK_SECRET?: string;
  /** Not secret: Paddle.js's client-side token (test_… or live_…). */
  PADDLE_CLIENT_TOKEN?: string;
  /** "pro_monthly=pri_…,pro_yearly=pri_…,max_monthly=…,max_yearly=…" */
  PADDLE_PRICES?: string;
  /** Optional: a page on Dottie's website that opens the checkout instead of /billing/pay. */
  PADDLE_CHECKOUT_PAGE?: string;
  /** "everyone" lets any account use Paddle's sandbox (a test Worker). Otherwise only the owner's accounts can. */
  PADDLE_SANDBOX_OPEN_TO?: string;
}

export type BillingPeriod = "monthly" | "yearly";

const LIVE_API = "https://api.paddle.com";
const SANDBOX_API = "https://sandbox-api.paddle.com";
/** How old a webhook's signed time may be. Paddle signs each delivery (and each retry) as it sends it. */
const WEBHOOK_TOLERANCE_SECONDS = 300;
/** Subscription states that keep the paid plan (past_due: Paddle is still retrying the card). */
const PAID_STATUSES = new Set(["active", "trialing", "past_due"]);

export function paddleAPIBase(apiKey: string): string {
  return apiKey.startsWith("pdl_sdbx_") ? SANDBOX_API : LIVE_API;
}

/**
 * Whether this account may pay with the keys that are set. Paddle's sandbox
 * takes made-up cards, so with sandbox keys anyone could "buy" a plan for
 * nothing: only the owner's accounts (UNLIMITED_ACCOUNT_EMAILS) may, and for
 * everyone else payments aren't set up yet.
 */
async function mayUsePayments(userID: string, settings: BillingSettings): Promise<boolean> {
  const usesSandbox = Boolean(settings.PADDLE_API_KEY?.startsWith("pdl_sdbx_") || settings.PADDLE_CLIENT_TOKEN?.startsWith("test_"));
  return !usesSandbox || settings.PADDLE_SANDBOX_OPEN_TO === "everyone" || (await isUnlimitedAccount(userID, settings));
}

/** Price ids by "plan_period". */
export function paddlePrices(pricesSetting: string | undefined): Map<string, string> {
  const prices = new Map<string, string>();
  for (const pair of (pricesSetting ?? "").split(",")) {
    const [name, priceID] = pair.split("=").map((part) => part.trim());
    if (/^(pro|max|control)_(monthly|yearly)$/.test(name ?? "") && priceID?.startsWith("pri_")) prices.set(name, priceID);
  }
  return prices;
}

/** The plan a Paddle price stands for, or undefined for a price Dottie doesn't sell. */
export function planForPrice(priceID: string | undefined, pricesSetting: string | undefined): PlanName | undefined {
  if (!priceID) return undefined;
  for (const [name, configuredPriceID] of paddlePrices(pricesSetting)) {
    if (configuredPriceID === priceID) return name.split("_")[0] as PlanName;
  }
  return undefined;
}

export function paymentsReady(settings: BillingSettings): boolean {
  return Boolean(settings.PADDLE_API_KEY) && Boolean(settings.PADDLE_CLIENT_TOKEN) && paddlePrices(settings.PADDLE_PRICES).size > 0;
}

async function callPaddle(method: "GET" | "POST", path: string, body: Record<string, unknown> | undefined, apiKey: string): Promise<Record<string, any> | undefined> {
  const answer = await fetch(`${paddleAPIBase(apiKey)}${path}`, {
    method,
    headers: { authorization: `Bearer ${apiKey}`, "content-type": "application/json" },
    body: body ? JSON.stringify(body) : undefined,
  });
  if (!answer.ok) {
    console.warn(`[billing] Paddle ${method} ${path.split("/").slice(0, 2).join("/")} answered ${answer.status}: ${(await answer.text()).slice(0, 300)}`);
    return undefined;
  }
  return (await answer.json<{ data?: Record<string, any> }>()).data;
}

const notReady = () => jsonResponse({ error: "Payments aren't set up yet." }, 503);
const paddleDidNotAnswer = () => jsonResponse({ error: "Payments didn't answer. Try again." }, 502);

async function portalURL(customerID: string, subscriptionID: string | undefined, apiKey: string): Promise<string | undefined> {
  const session = await callPaddle("POST", `/customers/${encodeURIComponent(customerID)}/portal-sessions`, subscriptionID ? { subscription_ids: [subscriptionID] } : {}, apiKey);
  const overview = session?.urls?.general?.overview;
  return typeof overview === "string" ? overview : undefined;
}

/** `POST /billing/checkout`: where to pay for a plan. */
export async function checkoutResponse(request: Request, url: URL, userID: string, settings: BillingSettings): Promise<Response> {
  if (!settings.PADDLE_API_KEY || !settings.PADDLE_CLIENT_TOKEN) return notReady();
  const body = (await readJSONObject(request)) ?? {};
  const plan = body.plan;
  const period: BillingPeriod = body.period === "yearly" ? "yearly" : "monthly";
  if (plan !== "pro" && plan !== "max" && plan !== "control") return jsonResponse({ error: "Pick Pro, Max or Control." }, 400);
  const priceID = paddlePrices(settings.PADDLE_PRICES).get(`${plan}_${period}`);
  if (!priceID || !(await mayUsePayments(userID, settings))) return notReady();

  // Someone who already pays changes plan in Paddle's portal, so they never get two subscriptions.
  const billing = await accountBilling(userID, settings);
  if (billing?.customerID && billing.subscriptionStatus && PAID_STATUSES.has(billing.subscriptionStatus)) {
    const existingPortalURL = await portalURL(billing.customerID, billing.subscriptionID, settings.PADDLE_API_KEY);
    return existingPortalURL ? jsonResponse({ url: existingPortalURL, portal: true }) : paddleDidNotAnswer();
  }

  const transaction = await callPaddle(
    "POST",
    "/transactions",
    {
      items: [{ price_id: priceID, quantity: 1 }],
      // Copied onto the subscription the checkout makes, so its events name the account.
      custom_data: { userID },
      ...(billing?.customerID ? { customer_id: billing.customerID } : {}),
    },
    settings.PADDLE_API_KEY,
  );
  if (typeof transaction?.id !== "string") return paddleDidNotAnswer();
  return jsonResponse({ url: `${url.origin}/billing/pay?transaction=${encodeURIComponent(transaction.id)}` });
}

/** `POST /billing/portal`: Paddle's page to manage what the user pays for. */
export async function billingPortalResponse(userID: string, settings: BillingSettings): Promise<Response> {
  if (!settings.PADDLE_API_KEY) return notReady();
  const billing = await accountBilling(userID, settings);
  if (!billing?.customerID) return jsonResponse({ error: "There's nothing to manage yet. Pick a plan first." }, 404);
  const portal = await portalURL(billing.customerID, billing.subscriptionID, settings.PADDLE_API_KEY);
  return portal ? jsonResponse({ url: portal }) : paddleDidNotAnswer();
}

// MARK: - Pages for the browser

function page(body: string, extraHead = ""): string {
  return `<!DOCTYPE html><html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>Dottie</title>
<style>body{font:17px -apple-system,BlinkMacSystemFont,sans-serif;display:flex;min-height:100vh;margin:0;align-items:center;justify-content:center;background:#f5f5f7;color:#1d1d1f}main{text-align:center;padding:32px}h1{font-size:28px;margin:0 0 12px}@media(prefers-color-scheme:dark){body{background:#1d1d1f;color:#f5f5f7}}</style>${extraHead}</head>
<body><main><h1>Dottie</h1>${body}</main></body></html>`;
}

const TRANSACTION_ID = /^txn_[a-z0-9]{10,60}$/;

/**
 * `GET /billing/pay?transaction=txn_…`: opens Paddle's checkout for the
 * transaction the app asked for. Paddle needs this page's domain approved
 * (Paddle → Checkout → Website approval) and set as the default payment link
 * before live payments; the sandbox takes it as it is.
 */
export function billingPayPage(url: URL, settings: BillingSettings): Response {
  const transactionID = url.searchParams.get("transaction") ?? "";
  if (!TRANSACTION_ID.test(transactionID)) {
    return new Response(page("<p>This payment link isn't right. Open it again from Dottie.</p>"), { status: 400, headers: { "content-type": "text/html; charset=utf-8" } });
  }
  if (settings.PADDLE_CHECKOUT_PAGE?.startsWith("https://")) {
    const websitePage = new URL(settings.PADDLE_CHECKOUT_PAGE);
    websitePage.searchParams.set("_ptxn", transactionID);
    return Response.redirect(websitePage.toString(), 302);
  }
  const clientToken = settings.PADDLE_CLIENT_TOKEN ?? "";
  if (!/^(test|live)_[A-Za-z0-9]+$/.test(clientToken)) {
    return new Response(page("<p>Payments aren't set up yet.</p>"), { status: 503, headers: { "content-type": "text/html; charset=utf-8" } });
  }
  // Only values checked above go into the script: the token and transaction match strict patterns.
  const checkoutSettings = {
    token: clientToken,
    sandbox: clientToken.startsWith("test_"),
    transactionId: transactionID,
    successUrl: `${url.origin}/billing/done?result=success`,
    cancelUrl: `${url.origin}/billing/done?result=cancel`,
  };
  const script = `<script src="https://cdn.paddle.com/paddle/v2/paddle.js"></script>
<script>
const dottieCheckout = ${JSON.stringify(checkoutSettings)};
let dottieCheckoutCompleted = false;
if (dottieCheckout.sandbox) Paddle.Environment.set("sandbox");
Paddle.Initialize({
  token: dottieCheckout.token,
  eventCallback: (event) => {
    if (event.name === "checkout.completed") dottieCheckoutCompleted = true;
    if (event.name === "checkout.closed" && !dottieCheckoutCompleted) location.href = dottieCheckout.cancelUrl;
  },
});
Paddle.Checkout.open({ transactionId: dottieCheckout.transactionId, settings: { displayMode: "overlay", successUrl: dottieCheckout.successUrl, allowLogout: false } });
</script>`;
  return new Response(page("<p>Opening the checkout…</p>", script), {
    headers: { "content-type": "text/html; charset=utf-8", "cache-control": "no-store", "referrer-policy": "no-referrer", "x-frame-options": "DENY" },
  });
}

const DONE_PAGE_WORDS: Record<string, string> = {
  success: "You're all set. Your new plan shows in Dottie in a moment.",
  cancel: "Nothing was charged. You can pick a plan any time in Dottie.",
  portal: "All done. Any change shows in Dottie in a moment.",
};

/** `GET /billing/done`: where the browser lands after paying. */
export function billingDonePage(url: URL): Response {
  const words = DONE_PAGE_WORDS[url.searchParams.get("result") ?? ""] ?? DONE_PAGE_WORDS.portal;
  return new Response(page(`<p>${words}</p><p>You can close this tab.</p>`), {
    headers: { "content-type": "text/html; charset=utf-8", "content-security-policy": "default-src 'none'; style-src 'unsafe-inline'" },
  });
}

// MARK: - Paddle's webhook

function hexFromBytes(bytes: Uint8Array): string {
  return [...bytes].map((byte) => byte.toString(16).padStart(2, "0")).join("");
}

function timingSafeTextEqual(first: string, second: string): boolean {
  let difference = 0;
  for (let index = 0; index < first.length; index += 1) difference |= first.charCodeAt(index) ^ second.charCodeAt(index);
  return difference === 0;
}

/**
 * Whether a webhook body really comes from Paddle: its Paddle-Signature
 * header ("ts=…;h1=…", h1 repeated while a secret is being rotated) is the
 * HMAC-SHA256 of "ts:body" with the destination's secret key.
 */
export async function isGenuinePaddleEvent(payload: string, signatureHeader: string, webhookSecret: string, now: number = Math.floor(Date.now() / 1000)): Promise<boolean> {
  const parts = signatureHeader.split(";").map((part) => part.trim().split("="));
  const signedAt = Number(parts.find(([name]) => name === "ts")?.[1]);
  const signatures = parts.filter(([name]) => name === "h1").map(([, value]) => value ?? "");
  if (!Number.isFinite(signedAt) || signatures.length === 0 || Math.abs(now - signedAt) > WEBHOOK_TOLERANCE_SECONDS) return false;
  const key = await crypto.subtle.importKey("raw", new TextEncoder().encode(webhookSecret), { name: "HMAC", hash: "SHA-256" }, false, ["sign"]);
  const expected = hexFromBytes(new Uint8Array(await crypto.subtle.sign("HMAC", key, new TextEncoder().encode(`${signedAt}:${payload}`))));
  return signatures.some((signature) => signature.length === expected.length && timingSafeTextEqual(signature, expected));
}

/** The plan a subscription gives: its price's plan while it is paid for, else "free". */
export function planForSubscription(subscription: Record<string, any>, pricesSetting: string | undefined): PlanName {
  if (!PAID_STATUSES.has(subscription.status)) return "free";
  const items: Array<Record<string, any>> = Array.isArray(subscription.items) ? subscription.items : [];
  for (const item of items) {
    if (item.status === "inactive") continue;
    const plan = planForPrice(item.price?.id ?? item.price_id, pricesSetting);
    if (plan) return plan;
  }
  return "free";
}

/** When the paid period ends, in seconds since 1970. */
function subscriptionPeriodEnd(subscription: Record<string, any>): number | undefined {
  const endsAt = Date.parse(subscription.current_billing_period?.ends_at ?? "");
  return Number.isFinite(endsAt) ? Math.floor(endsAt / 1000) : undefined;
}

/** Writes what a subscription says onto its account. */
async function applySubscription(subscription: Record<string, any>, eventTime: number, settings: BillingSettings, eventType: string): Promise<boolean> {
  const customerID = typeof subscription.customer_id === "string" ? subscription.customer_id : undefined;
  const namedUser = subscription.custom_data?.userID;
  const userID = typeof namedUser === "string" ? namedUser : customerID ? await userForCustomer(customerID, settings) : undefined;
  if (typeof userID !== "string") {
    console.warn(`[billing] a subscription (${eventType}) named no Dottie account`);
    return false;
  }
  if (!(await mayUsePayments(userID, settings))) {
    console.warn(`[billing] ${eventType}: a sandbox subscription for an account that may not test payments was ignored`);
    return false;
  }
  if (customerID) await rememberCustomer(customerID, userID, settings);
  const plan = planForSubscription(subscription, settings.PADDLE_PRICES);
  await updateAccountBilling(
    userID,
    { plan, customerID, subscriptionID: subscription.id, subscriptionStatus: subscription.status, periodEnd: subscriptionPeriodEnd(subscription) },
    eventTime,
    settings,
  );
  console.log(`[billing] ${eventType}: an account is now on ${plan}`);
  return true;
}

/** `POST /paddle/webhook`. Answers 200 to anything genuine (even events it ignores), so Paddle doesn't retry them. */
export async function handlePaddleWebhook(request: Request, settings: BillingSettings): Promise<Response> {
  if (!settings.PADDLE_WEBHOOK_SECRET) return jsonResponse({ error: "Payments aren't set up yet." }, 503);
  const payload = await request.text();
  if (!(await isGenuinePaddleEvent(payload, request.headers.get("paddle-signature") ?? "", settings.PADDLE_WEBHOOK_SECRET))) {
    return jsonResponse({ error: "Bad signature" }, 400);
  }
  let event: Record<string, any>;
  try {
    event = JSON.parse(payload);
  } catch {
    return jsonResponse({ error: "Bad event" }, 400);
  }
  const eventType = typeof event.event_type === "string" ? event.event_type : "";
  const data: Record<string, any> = event.data ?? {};
  const occurredAt = Date.parse(event.occurred_at ?? "");
  const eventTime = Number.isFinite(occurredAt) ? occurredAt / 1000 : 0;

  try {
    if (eventType === "transaction.completed") {
      const userID = data.custom_data?.userID;
      if (typeof userID === "string" && typeof data.customer_id === "string" && (await mayUsePayments(userID, settings))) {
        await rememberCustomer(data.customer_id, userID, settings);
        // Links the customer with time 0, so it never undoes a subscription event.
        await updateAccountBilling(userID, { customerID: data.customer_id }, 0, settings);
      }
      // The subscription's own events may have come first and found no account; read it now that the customer is linked.
      if (typeof data.subscription_id === "string" && settings.PADDLE_API_KEY) {
        const subscription = await callPaddle("GET", `/subscriptions/${encodeURIComponent(data.subscription_id)}`, undefined, settings.PADDLE_API_KEY);
        if (!subscription) return jsonResponse({ error: "Try again" }, 500);
        await applySubscription({ ...subscription, custom_data: subscription.custom_data ?? data.custom_data }, eventTime, settings, eventType);
      }
    } else if (eventType.startsWith("subscription.")) {
      const matched = await applySubscription(data, eventTime, settings, eventType);
      if (!matched) return jsonResponse({ received: true, matched: false });
    }
  } catch (error) {
    console.error(`[billing] couldn't apply a Paddle event:`, error);
    return jsonResponse({ error: "Try again" }, 500);
  }
  return jsonResponse({ received: true });
}
