/**
 * Paying for Pro and Max with Stripe (Wasee, 19 Dec). Card details never
 * touch Dottie: the app asks for a Checkout page and opens it in the
 * browser, Stripe takes the payment, and Stripe's webhook tells the Worker
 * which plan the account now has (accounts.ts keeps it).
 *
 *   POST /billing/checkout  {plan: "pro"|"max", period: "monthly"|"yearly"}
 *                           → {url}: Stripe Checkout, or the billing portal
 *                           for someone who already pays.
 *   POST /billing/portal    → {url}: Stripe's page to change plan, card or cancel.
 *   GET  /billing/done      → a small page the browser lands on afterwards.
 *   POST /stripe/webhook    → Stripe's events, checked with STRIPE_WEBHOOK_SECRET.
 *
 * Off (503 "Payments aren't set up yet") until STRIPE_SECRET_KEY and the
 * prices in STRIPE_PRICES ("pro_monthly=price_…,pro_yearly=…,max_monthly=…,
 * max_yearly=…") are set.
 */
import { accountBilling, rememberCustomer, updateAccountBilling, userForCustomer, type AccountSettings, type PlanName } from "./accounts";
import { jsonResponse, readJSONObject } from "./http";

export interface BillingSettings extends AccountSettings {
  STRIPE_SECRET_KEY?: string;
  STRIPE_WEBHOOK_SECRET?: string;
  /** "pro_monthly=price_…,pro_yearly=price_…,max_monthly=…,max_yearly=…" */
  STRIPE_PRICES?: string;
}

export type BillingPeriod = "monthly" | "yearly";

const STRIPE_API = "https://api.stripe.com/v1";
/** How old a webhook's signed time may be, as Stripe's own libraries allow. */
const WEBHOOK_TOLERANCE_SECONDS = 300;
/** Subscription states that keep the paid plan (past_due: Stripe is still retrying the card). */
const PAID_STATUSES = new Set(["active", "trialing", "past_due"]);

/** Price ids by "plan_period". */
export function stripePrices(pricesSetting: string | undefined): Map<string, string> {
  const prices = new Map<string, string>();
  for (const pair of (pricesSetting ?? "").split(",")) {
    const [name, priceID] = pair.split("=").map((part) => part.trim());
    if (/^(pro|max)_(monthly|yearly)$/.test(name ?? "") && priceID?.startsWith("price_")) prices.set(name, priceID);
  }
  return prices;
}

/** The plan a Stripe price stands for, or undefined for a price Dottie doesn't sell. */
export function planForPrice(priceID: string | undefined, pricesSetting: string | undefined): PlanName | undefined {
  if (!priceID) return undefined;
  for (const [name, configuredPriceID] of stripePrices(pricesSetting)) {
    if (configuredPriceID === priceID) return name.split("_")[0] as PlanName;
  }
  return undefined;
}

export function paymentsReady(settings: BillingSettings): boolean {
  return Boolean(settings.STRIPE_SECRET_KEY) && stripePrices(settings.STRIPE_PRICES).size > 0;
}

/** Stripe's form encoding, with nested keys written as a[b][c]. */
export function stripeForm(fields: Record<string, string | number | undefined>): string {
  const form = new URLSearchParams();
  for (const [name, value] of Object.entries(fields)) {
    if (value !== undefined) form.append(name, String(value));
  }
  return form.toString();
}

async function callStripe(path: string, fields: Record<string, string | number | undefined>, secretKey: string): Promise<Record<string, any> | undefined> {
  const answer = await fetch(`${STRIPE_API}${path}`, {
    method: "POST",
    headers: { authorization: `Bearer ${secretKey}`, "content-type": "application/x-www-form-urlencoded" },
    body: stripeForm(fields),
  });
  if (!answer.ok) {
    console.warn(`[billing] Stripe ${path} answered ${answer.status}: ${(await answer.text()).slice(0, 300)}`);
    return undefined;
  }
  return answer.json();
}

const notReady = () => jsonResponse({ error: "Payments aren't set up yet." }, 503);

async function portalURL(customerID: string, origin: string, secretKey: string): Promise<string | undefined> {
  const portal = await callStripe("/billing_portal/sessions", { customer: customerID, return_url: `${origin}/billing/done?result=portal` }, secretKey);
  return typeof portal?.url === "string" ? portal.url : undefined;
}

/** `POST /billing/checkout`: where to pay for a plan. */
export async function checkoutResponse(request: Request, url: URL, userID: string, settings: BillingSettings): Promise<Response> {
  if (!settings.STRIPE_SECRET_KEY) return notReady();
  const body = (await readJSONObject(request)) ?? {};
  const plan = body.plan;
  const period: BillingPeriod = body.period === "yearly" ? "yearly" : "monthly";
  if (plan !== "pro" && plan !== "max") return jsonResponse({ error: "Pick Pro or Max." }, 400);
  const priceID = stripePrices(settings.STRIPE_PRICES).get(`${plan}_${period}`);
  if (!priceID) return notReady();

  // Someone who already pays changes plan in Stripe's portal, so they never get two subscriptions.
  const billing = await accountBilling(userID, settings);
  if (billing?.customerID && billing.subscriptionStatus && PAID_STATUSES.has(billing.subscriptionStatus)) {
    const existingPortalURL = await portalURL(billing.customerID, url.origin, settings.STRIPE_SECRET_KEY);
    return existingPortalURL ? jsonResponse({ url: existingPortalURL, portal: true }) : jsonResponse({ error: "Stripe didn't answer. Try again." }, 502);
  }

  const session = await callStripe(
    "/checkout/sessions",
    {
      mode: "subscription",
      "line_items[0][price]": priceID,
      "line_items[0][quantity]": 1,
      client_reference_id: userID,
      customer: billing?.customerID,
      "metadata[userID]": userID,
      "subscription_data[metadata][userID]": userID,
      allow_promotion_codes: "true",
      success_url: `${url.origin}/billing/done?result=success`,
      cancel_url: `${url.origin}/billing/done?result=cancel`,
    },
    settings.STRIPE_SECRET_KEY,
  );
  return typeof session?.url === "string" ? jsonResponse({ url: session.url }) : jsonResponse({ error: "Stripe didn't answer. Try again." }, 502);
}

/** `POST /billing/portal`: Stripe's page to manage what the user pays for. */
export async function billingPortalResponse(url: URL, userID: string, settings: BillingSettings): Promise<Response> {
  if (!settings.STRIPE_SECRET_KEY) return notReady();
  const billing = await accountBilling(userID, settings);
  if (!billing?.customerID) return jsonResponse({ error: "There's nothing to manage yet. Pick a plan first." }, 404);
  const portal = await portalURL(billing.customerID, url.origin, settings.STRIPE_SECRET_KEY);
  return portal ? jsonResponse({ url: portal }) : jsonResponse({ error: "Stripe didn't answer. Try again." }, 502);
}

const DONE_PAGE_WORDS: Record<string, string> = {
  success: "You're all set. Your new plan shows in Dottie in a moment.",
  cancel: "Nothing was charged. You can pick a plan any time in Dottie.",
  portal: "All done. Any change shows in Dottie in a moment.",
};

/** `GET /billing/done`: where the browser lands after Stripe. */
export function billingDonePage(url: URL): Response {
  const words = DONE_PAGE_WORDS[url.searchParams.get("result") ?? ""] ?? DONE_PAGE_WORDS.portal;
  const page = `<!DOCTYPE html><html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>Dottie</title>
<style>body{font:17px -apple-system,BlinkMacSystemFont,sans-serif;display:flex;min-height:100vh;margin:0;align-items:center;justify-content:center;background:#f5f5f7;color:#1d1d1f}main{text-align:center;padding:32px}h1{font-size:28px;margin:0 0 12px}@media(prefers-color-scheme:dark){body{background:#1d1d1f;color:#f5f5f7}}</style></head>
<body><main><h1>Dottie</h1><p>${words}</p><p>You can close this tab.</p></main></body></html>`;
  return new Response(page, { headers: { "content-type": "text/html; charset=utf-8", "content-security-policy": "default-src 'none'; style-src 'unsafe-inline'" } });
}

// MARK: - Stripe's webhook

function hexFromBytes(bytes: Uint8Array): string {
  return [...bytes].map((byte) => byte.toString(16).padStart(2, "0")).join("");
}

/** Whether a webhook body really comes from Stripe: its Stripe-Signature header, checked with the webhook's secret. */
export async function isGenuineStripeEvent(payload: string, signatureHeader: string, webhookSecret: string, now: number = Math.floor(Date.now() / 1000)): Promise<boolean> {
  const parts = signatureHeader.split(",").map((part) => part.trim().split("="));
  const signedAt = Number(parts.find(([name]) => name === "t")?.[1]);
  const signatures = parts.filter(([name]) => name === "v1").map(([, value]) => value ?? "");
  if (!Number.isFinite(signedAt) || signatures.length === 0 || Math.abs(now - signedAt) > WEBHOOK_TOLERANCE_SECONDS) return false;
  const key = await crypto.subtle.importKey("raw", new TextEncoder().encode(webhookSecret), { name: "HMAC", hash: "SHA-256" }, false, ["sign"]);
  const expected = hexFromBytes(new Uint8Array(await crypto.subtle.sign("HMAC", key, new TextEncoder().encode(`${signedAt}.${payload}`))));
  return signatures.some((signature) => signature.length === expected.length && timingSafeTextEqual(signature, expected));
}

function timingSafeTextEqual(first: string, second: string): boolean {
  let difference = 0;
  for (let index = 0; index < first.length; index += 1) difference |= first.charCodeAt(index) ^ second.charCodeAt(index);
  return difference === 0;
}

/** The plan a subscription gives: its price's plan while it is paid for, else Free. */
export function planForSubscription(subscription: Record<string, any>, eventType: string, pricesSetting: string | undefined): PlanName {
  if (eventType === "customer.subscription.deleted" || !PAID_STATUSES.has(subscription.status)) return "free";
  const priceID = subscription.items?.data?.[0]?.price?.id;
  return planForPrice(priceID, pricesSetting) ?? "free";
}

/** When the paid period ends: on the subscription (older API versions) or its first item (newer ones). */
function subscriptionPeriodEnd(subscription: Record<string, any>): number | undefined {
  const periodEnd = subscription.current_period_end ?? subscription.items?.data?.[0]?.current_period_end;
  return typeof periodEnd === "number" ? periodEnd : undefined;
}

/** `POST /stripe/webhook`. Answers 200 to anything genuine (even events it ignores), so Stripe doesn't retry them. */
export async function handleStripeWebhook(request: Request, settings: BillingSettings): Promise<Response> {
  if (!settings.STRIPE_WEBHOOK_SECRET) return jsonResponse({ error: "Payments aren't set up yet." }, 503);
  const payload = await request.text();
  if (!(await isGenuineStripeEvent(payload, request.headers.get("stripe-signature") ?? "", settings.STRIPE_WEBHOOK_SECRET))) {
    return jsonResponse({ error: "Bad signature" }, 400);
  }
  let event: Record<string, any>;
  try {
    event = JSON.parse(payload);
  } catch {
    return jsonResponse({ error: "Bad event" }, 400);
  }
  const object = event.data?.object ?? {};
  const eventCreated = Number(event.created) || 0;

  try {
    if (event.type === "checkout.session.completed") {
      const userID = object.client_reference_id ?? object.metadata?.userID;
      if (typeof userID === "string" && typeof object.customer === "string") {
        await rememberCustomer(object.customer, userID, settings);
        // The subscription's own events set the plan; this only links the customer (with time 0, so it never undoes them).
        await updateAccountBilling(userID, { customerID: object.customer }, 0, settings);
      }
    } else if (typeof event.type === "string" && event.type.startsWith("customer.subscription.")) {
      const customerID = typeof object.customer === "string" ? object.customer : undefined;
      const userID = object.metadata?.userID ?? (customerID ? await userForCustomer(customerID, settings) : undefined);
      if (typeof userID !== "string") {
        console.warn(`[billing] a subscription event (${event.type}) named no Dottie account`);
        return jsonResponse({ received: true, matched: false });
      }
      if (customerID) await rememberCustomer(customerID, userID, settings);
      const plan = planForSubscription(object, event.type, settings.STRIPE_PRICES);
      await updateAccountBilling(
        userID,
        { plan, customerID, subscriptionID: object.id, subscriptionStatus: event.type === "customer.subscription.deleted" ? "canceled" : object.status, periodEnd: subscriptionPeriodEnd(object) },
        eventCreated,
        settings,
      );
      console.log(`[billing] ${event.type}: an account is now on ${plan}`);
    }
  } catch (error) {
    console.error(`[billing] couldn't apply a Stripe event:`, error);
    return jsonResponse({ error: "Try again" }, 500);
  }
  return jsonResponse({ received: true });
}

