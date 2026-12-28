/**
 * Accounts and plans (Wasee, 19 Dec: "make sign in required and then add
 * account types, free, pro, max"). Each signed-in Clerk user has one
 * AccountStore Durable Object holding their plan (none, "free"; or Pro, Max or Control, set by
 * Paddle's webhook, paddleBilling.ts), their Paddle customer and this
 * month's use per area. Limits are per month (Wasee, 4 Dec: monthly caps,
 * no daily cap blocking first) and come from PLAN_MONTHLY_LIMITS:
 *
 *   "free:helpers=0;pro:chat=20000,dollars=15;max:"
 *
 * An area left out has no limit. Free users get no helpers (Wasee, 29 Nov),
 * so Free's helpers are 0 unless the setting says otherwise.
 *
 * Two keys stand in for a Clerk session where one can't be sent:
 * - a helper key: Gemini CLI (the Dots) can only send an "API key", so the
 *   app asks POST /account/helper-key for a signed key good for a day and
 *   puts it in that key (":hk=<key>"). It names the user, so helpers count
 *   against the same account.
 * - the service key (DOTTIE_SERVICE_KEY): the release's Pre-ship check asks
 *   the live Worker with no person signed in. It has no plan limits.
 *
 * Without the ACCOUNT_STORE binding nothing is counted, and a store that
 * fails never blocks anyone.
 */
import { isSameSecret, jsonResponse } from "./http";
import { costCategoryKey, usageArea, type UsageArea } from "./usageLimits";

export type PlanName = "free" | "pro" | "max" | "control";
export const PLAN_NAMES: PlanName[] = ["free", "pro", "max", "control"];

/**
 * What people count in a plan (Wasee, 19 Dec): a voice ask, a screen job,
 * a guide or a coding build counts once, on the request that starts it
 * (the app marks it with `x-dottie-use`), not every model call inside it.
 * Meeting minutes are added when a meeting's notes are written; pictures
 * are the picture library's size, kept on the Mac.
 */
export type FeatureUseName = "voice_asks" | "screen_jobs" | "guides" | "coding_builds" | "meeting_minutes" | "pictures";
export const FEATURE_USE_NAMES: FeatureUseName[] = ["voice_asks", "screen_jobs", "guides", "coding_builds", "meeting_minutes", "pictures"];

/** Uses whose amount is added after the fact (the Mac stops a meeting at the limit), so they never refuse the request that reports them. */
const AMOUNT_USES: FeatureUseName[] = ["meeting_minutes"];

/**
 * The two bars people see (Wasee, 19 Dec): talking, and one for work (screen
 * jobs, guides, coding builds, helpers), each a share of the plan's monthly
 * spending shown as a percentage, never as dollars or names.
 */
export type SpendBar = "talk_dollars" | "work_dollars";
export const SPEND_BARS: SpendBar[] = ["talk_dollars", "work_dollars"];

/** The cost categories (the app's x-dottie-cost-category, or the Worker's own "jev" and "helpers") on the work bar; everything else is talking. */
const WORK_CATEGORIES = new Set([
  "screen_job_steps", "screen_job_plan", "jev", "jev_advisor", "tv_jobs", "guides", "drawing_and_teaching",
  "watch_and_learn", "smart_replays", "page_to_sheet", "app_tasks", "helpers",
]);

/** The bar a request's spend goes on, from its cost category key ("screen_job_steps/screen"). */
export function spendBar(categoryKey: string): SpendBar {
  return WORK_CATEGORIES.has(categoryKey.split("/")[0]) ? "work_dollars" : "talk_dollars";
}

/**
 * What a plan may use in a month: a number per area or feature, dollars per
 * side, dollars in all, and the budget (the one bar people see). No entry
 * means no limit.
 */
export type MonthlyLimitName = UsageArea | FeatureUseName | SpendBar | "dollars" | "budget";
export type PlanLimits = Partial<Record<MonthlyLimitName, number>>;

const LIMIT_NAMES: MonthlyLimitName[] = ["voice", "chat", "speech", "dictation", "helpers", "search", ...FEATURE_USE_NAMES, ...SPEND_BARS, "dollars", "budget"];

/**
 * How much of talking's real cost drains the budget (Wasee, 19 Dec: "talking
 * drains less", so talking feels unlimited on Pro and Max). Work drains its
 * full cost. TALK_BUDGET_WEIGHT changes it.
 */
export const DEFAULT_TALK_BUDGET_WEIGHT = 0.25;

/** The talking weight from the setting: a number from 0 to 1, else the default. */
export function talkBudgetWeight(setting: string | undefined): number {
  const weight = Number(setting);
  return setting !== undefined && setting.trim() !== "" && Number.isFinite(weight) && weight >= 0 && weight <= 1 ? weight : DEFAULT_TALK_BUDGET_WEIGHT;
}

/**
 * Wasee's limits (19 Dec): one monthly budget that talking and work both
 * drain (talking at a quarter of its cost), $1 on Free, $13 on Pro and $65
 * on Max, shown to people as one percentage bar; Free also gets an hour of
 * meeting notes, 10 pictures and no helpers. Pictures on Pro and Max are
 * 100 (the 9 Nov plan). Control ($494 a month, Wasee 23 Dec) gets 25 times
 * Pro's budget, about the same share of its price. Real dollars and each side's share are still
 * recorded (dollars, talk_dollars, work_dollars).
 */
export const DEFAULT_PLAN_LIMITS: Record<PlanName, PlanLimits> = {
  free: { helpers: 0, meeting_minutes: 60, pictures: 10, budget: 1 },
  pro: { pictures: 100, budget: 13 },
  max: { pictures: 100, budget: 65 },
  control: { pictures: 100, budget: 325 },
};

/**
 * How far past a spent budget work that already started may go: a tenth of
 * it, and never less than 10 cents. Starts are refused right at the limit;
 * without this a screen job was cut off halfway through a form.
 */
export function dollarsToFinishRunningWork(limit: number): number {
  return limit > 0 ? Math.max(0.1, limit * 0.1) : 0;
}

/** The header the app puts on the request that starts a voice ask, screen job, guide or coding build ("screen_jobs"), or reports meeting minutes ("meeting_minutes=42"). */
export const FEATURE_USE_HEADER = "x-dottie-use";

/** The use a request reports, or undefined. Pictures are counted on the Mac, so the header can't name them. */
export function featureUse(headerValue: string | null): { name: FeatureUseName; amount: number } | undefined {
  const match = /^([a-z_]{1,40})(?:=(\d{1,4}))?$/.exec((headerValue ?? "").trim());
  if (!match) return undefined;
  const name = match[1] as FeatureUseName;
  if (!FEATURE_USE_NAMES.includes(name) || name === "pictures") return undefined;
  const amount = match[2] === undefined ? 1 : Number(match[2]);
  if (!AMOUNT_USES.includes(name)) return { name, amount: 1 };
  return amount > 0 ? { name, amount } : undefined;
}

/** What the user is told about an area. */
const AREA_WORDS: Record<MonthlyLimitName, string> = {
  voice: "voice sessions",
  chat: "questions and screen work",
  speech: "spoken answers",
  dictation: "dictation",
  helpers: "helper work",
  search: "web searches",
  voice_asks: "voice asks",
  screen_jobs: "screen jobs",
  guides: "guides",
  coding_builds: "coding builds",
  meeting_minutes: "meeting notes",
  pictures: "pictures",
  talk_dollars: "talking",
  work_dollars: "screen work",
  dollars: "AI use",
  budget: "Dottie use",
};

/** How a refusal names the plan. "Free" is never said to people (Wasee, 23 Dec): without a plan there is nothing to name. */
const PLAN_WORDS: Record<PlanName, string> = { free: "", pro: " on the Pro plan", max: " on the Max plan", control: " on the Control plan" };

/** The slice of the Worker's settings accounts read. */
export interface AccountSettings {
  ACCOUNT_STORE?: DurableObjectNamespace;
  /** "free:helpers=0;pro:chat=20000;max:": limits per plan and month. */
  PLAN_MONTHLY_LIMITS?: string;
  /** "user_abc=max,user_def=pro": plans set by hand (the owner, testers), over what Paddle says. */
  ACCOUNT_PLAN_OVERRIDES?: string;
  /** Comma-separated install ids that are never limited (the owner's Macs). */
  UNLIMITED_INSTALL_IDS?: string;
  /** Clerk's secret key; signs helper keys (never sent anywhere). */
  CLERK_SECRET_KEY?: string;
  /** The Pre-ship check's key (x-dottie-service-key). */
  DOTTIE_SERVICE_KEY?: string;
  /** How much of talking's cost drains the budget, 0 to 1 (0.25 by default). */
  TALK_BUDGET_WEIGHT?: string;
  /** Comma-separated emails whose accounts are never limited (the owner's). A secret, so the email stays out of the public code. */
  UNLIMITED_ACCOUNT_EMAILS?: string;
}

/** The never-limited emails, lowercased. */
export function unlimitedAccountEmails(setting: string | undefined): string[] {
  return (setting ?? "").split(",").map((email) => email.trim().toLowerCase()).filter((email) => email.includes("@"));
}

const CLERK_API = "https://api.clerk.com/v1";

/**
 * The account's verified primary email from Clerk's own API (the session
 * token doesn't carry it), "" when it has none, or undefined when Clerk
 * couldn't be asked. Asked once per account; the store keeps the answer.
 */
export async function clerkPrimaryEmail(userID: string, clerkSecretKey: string | undefined): Promise<string | undefined> {
  if (!clerkSecretKey) return undefined;
  try {
    const answer = await fetch(`${CLERK_API}/users/${encodeURIComponent(userID)}`, { headers: { authorization: `Bearer ${clerkSecretKey}` } });
    if (!answer.ok) {
      console.warn(`[accounts] Clerk's user lookup answered ${answer.status}`);
      return undefined;
    }
    const user = await answer.json<{ primary_email_address_id?: string; email_addresses?: Array<{ id?: string; email_address?: string; verification?: { status?: string } }> }>();
    const primary = user.email_addresses?.find((address) => address.id === user.primary_email_address_id);
    return primary?.verification?.status === "verified" && primary.email_address ? primary.email_address.toLowerCase() : "";
  } catch (error) {
    console.warn(`[accounts] couldn't ask Clerk for an account's email: ${error}`);
    return undefined;
  }
}

/** Looks up and keeps the account's email when it isn't known yet; true when it is known now. */
async function learnAccountEmail(store: DurableObjectStub, userID: string, settings: AccountSettings): Promise<boolean> {
  const email = await clerkPrimaryEmail(userID, settings.CLERK_SECRET_KEY);
  if (email === undefined) return false;
  await store.fetch("https://account/email", { method: "POST", body: JSON.stringify({ email }) });
  return true;
}

/** Whether the account's verified email is one of the never-limited ones. False when that can't be told. */
export async function isUnlimitedAccount(userID: string, settings: AccountSettings): Promise<boolean> {
  const unlimitedEmails = unlimitedAccountEmails(settings.UNLIMITED_ACCOUNT_EMAILS);
  const store = accountStore(settings, `user:${userID}`);
  if (!store || unlimitedEmails.length === 0) return false;
  const knownEmail = async () => (await (await store.fetch("https://account/email")).json<{ email: string | null }>()).email;
  let email = await knownEmail();
  if (email === null && (await learnAccountEmail(store, userID, settings))) email = await knownEmail();
  return email !== null && unlimitedEmails.includes(email);
}

export function isPlanName(value: unknown): value is PlanName {
  return typeof value === "string" && (PLAN_NAMES as string[]).includes(value);
}

/** Each plan's limits: the defaults, with the setting's plans on top. A plan named in the setting replaces its defaults. */
export function planMonthlyLimits(limitsSetting: string | undefined): Record<PlanName, PlanLimits> {
  const limits: Record<PlanName, PlanLimits> = { free: { ...DEFAULT_PLAN_LIMITS.free }, pro: { ...DEFAULT_PLAN_LIMITS.pro }, max: { ...DEFAULT_PLAN_LIMITS.max }, control: { ...DEFAULT_PLAN_LIMITS.control } };
  for (const planPart of (limitsSetting ?? "").split(";")) {
    const separatorIndex = planPart.indexOf(":");
    if (separatorIndex < 0) continue;
    const planName = planPart.slice(0, separatorIndex).trim().toLowerCase();
    if (!isPlanName(planName)) continue;
    const planLimits: PlanLimits = {};
    for (const pair of planPart.slice(separatorIndex + 1).split(",")) {
      const [name, value] = pair.split("=").map((part) => part.trim());
      const limit = Number(value);
      if ((LIMIT_NAMES as string[]).includes(name) && value !== "" && Number.isFinite(limit) && limit >= 0) {
        planLimits[name as MonthlyLimitName] = limit;
      }
    }
    limits[planName] = planLimits;
  }
  return limits;
}

/** Plans set by hand, by Clerk user id. */
export function planOverrides(overridesSetting: string | undefined): Map<string, PlanName> {
  const overrides = new Map<string, PlanName>();
  for (const pair of (overridesSetting ?? "").split(",")) {
    const [userID, planName] = pair.split("=").map((part) => part.trim());
    if (userID && isPlanName(planName)) overrides.set(userID, planName);
  }
  return overrides;
}

/** "2026-12": the month counts belong to (UTC). */
export function monthKey(now: Date): string {
  return now.toISOString().slice(0, 7);
}

function secondsUntilNextMonth(now: Date): number {
  const nextMonth = Date.UTC(now.getUTCFullYear(), now.getUTCMonth() + 1, 1);
  return Math.max(1, Math.ceil((nextMonth - now.getTime()) / 1000));
}

// MARK: - Helper keys

const HELPER_KEY_PREFIX = "dhk1";
/** How long a helper key works: a day, so a key copied out of a process list stops working soon. */
export const HELPER_KEY_LIFETIME_SECONDS = 24 * 60 * 60;
const HELPER_KEY_PATTERN = /^dhk1\.([A-Za-z0-9_-]{1,200})\.(\d{1,12})\.([A-Za-z0-9_-]{43})$/;

function base64URLFromBytes(bytes: Uint8Array): string {
  let binary = "";
  for (const byte of bytes) binary += String.fromCharCode(byte);
  return btoa(binary).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
}

function textFromBase64URL(text: string): string | undefined {
  try {
    const base64 = text.replace(/-/g, "+").replace(/_/g, "/").padEnd(Math.ceil(text.length / 4) * 4, "=");
    const binary = atob(base64);
    return new TextDecoder("utf-8", { fatal: true, ignoreBOM: false }).decode(Uint8Array.from(binary, (character) => character.charCodeAt(0)));
  } catch {
    return undefined;
  }
}

async function hmacBytes(keyText: string, message: string): Promise<Uint8Array> {
  const key = await crypto.subtle.importKey("raw", new TextEncoder().encode(keyText), { name: "HMAC", hash: "SHA-256" }, false, ["sign"]);
  return new Uint8Array(await crypto.subtle.sign("HMAC", key, new TextEncoder().encode(message)));
}

/** The key helper keys are signed with: Clerk's secret key run through HMAC with a label, so the secret itself signs nothing. */
async function helperSigningKey(clerkSecretKey: string): Promise<string> {
  return base64URLFromBytes(await hmacBytes(clerkSecretKey, "dottie-helper-key-v1"));
}

/** A helper key for this user, good until `expiresAt` (seconds since 1970). */
export async function makeHelperKey(userID: string, expiresAt: number, clerkSecretKey: string): Promise<string> {
  const userPart = base64URLFromBytes(new TextEncoder().encode(userID));
  const unsigned = `${HELPER_KEY_PREFIX}.${userPart}.${expiresAt}`;
  const signature = base64URLFromBytes(await hmacBytes(await helperSigningKey(clerkSecretKey), unsigned));
  return `${unsigned}.${signature}`;
}

/** The user a helper key belongs to, or undefined when it is malformed, forged or out of date. */
export async function verifyHelperKey(helperKey: string, clerkSecretKey: string | undefined, now: number = Math.floor(Date.now() / 1000)): Promise<{ userID: string; expiresAt: number } | undefined> {
  if (!clerkSecretKey) return undefined;
  const match = helperKey.match(HELPER_KEY_PATTERN);
  if (!match) return undefined;
  const expiresAt = Number(match[2]);
  if (expiresAt < now) return undefined;
  const userID = textFromBase64URL(match[1]);
  if (!userID) return undefined;
  const expected = await makeHelperKey(userID, expiresAt, clerkSecretKey);
  if (!isSameSecret(helperKey, expected)) return undefined;
  return { userID, expiresAt };
}

/** `POST /account/helper-key`: a fresh helper key for the signed-in user. */
export async function helperKeyResponse(userID: string, settings: AccountSettings, now: number = Math.floor(Date.now() / 1000)): Promise<Response> {
  if (!settings.CLERK_SECRET_KEY) return jsonResponse({ error: "Helpers can't sign in yet." }, 503);
  const expiresAt = now + HELPER_KEY_LIFETIME_SECONDS;
  return jsonResponse({ helperKey: await makeHelperKey(userID, expiresAt, settings.CLERK_SECRET_KEY), expiresAt });
}

/** True when the request carries the Pre-ship check's service key. */
export function hasServiceKey(request: Request, settings: AccountSettings): boolean {
  const sentKey = request.headers.get("x-dottie-service-key") ?? "";
  return Boolean(settings.DOTTIE_SERVICE_KEY && sentKey && isSameSecret(sentKey, settings.DOTTIE_SERVICE_KEY));
}

// MARK: - Counting each account's month

function accountStore(settings: AccountSettings, name: string): DurableObjectStub | undefined {
  return settings.ACCOUNT_STORE?.get(settings.ACCOUNT_STORE.idFromName(name));
}

/** Whether this request comes from one of the owner's Macs (never limited). */
function isUnlimitedInstall(request: Request, settings: AccountSettings): boolean {
  const installID = request.headers.get("x-dottie-install") ?? "";
  const unlimitedInstallIDs = (settings.UNLIMITED_INSTALL_IDS ?? "").split(",").map((id) => id.trim()).filter(Boolean);
  return installID !== "" && unlimitedInstallIDs.includes(installID);
}

/**
 * Counts this request against the user's month, and answers with the
 * refusal to send back when their plan doesn't include the area (403,
 * `upgradeRequired`) or they've used it up (429, `planLimitReached`).
 * Undefined means go ahead.
 */
export async function planRefusal(request: Request, url: URL, userID: string, settings: AccountSettings, now = new Date()): Promise<Response | undefined> {
  const area = usageArea(request.method, url.pathname);
  const use = featureUse(request.headers.get(FEATURE_USE_HEADER));
  const bar = spendBar(costCategoryKey(request, url, undefined));
  const store = accountStore(settings, `user:${userID}`);
  if ((!area && !use) || !store || isUnlimitedInstall(request, settings)) return undefined;

  const limits = planMonthlyLimits(settings.PLAN_MONTHLY_LIMITS);
  const unlimitedEmails = unlimitedAccountEmails(settings.UNLIMITED_ACCOUNT_EMAILS);
  let verdict: { allowed: boolean; plan: PlanName; limitName?: MonthlyLimitName; limit?: number; needsEmail?: boolean };
  try {
    const count = async (skipEmail: boolean) =>
      (await store.fetch("https://account/count", {
        method: "POST",
        body: JSON.stringify({ area, use, bar, month: monthKey(now), limits, planOverride: planOverrides(settings.ACCOUNT_PLAN_OVERRIDES).get(userID), unlimitedEmails, skipEmail }),
      })).json<typeof verdict>();
    verdict = await count(false);
    // The first ask of an account, while never-limited emails are set: learn its email once, then count.
    if (verdict.needsEmail) verdict = await count(!(await learnAccountEmail(store, userID, settings)));
  } catch (error) {
    console.warn(`[accounts] the account store failed: ${error}`);
    return undefined;
  }
  if (verdict.allowed) return undefined;

  const limitName = verdict.limitName ?? area ?? use?.name ?? "dollars";
  if (verdict.limit === 0) {
    const verb = (FEATURE_USE_NAMES as string[]).includes(limitName) ? "come" : "comes";
    return jsonResponse({ error: `${AREA_WORDS[limitName][0].toUpperCase()}${AREA_WORDS[limitName].slice(1)} ${verb} with Pro, Max and Control.`, upgradeRequired: true, plan: verdict.plan, area: limitName }, 403);
  }
  // Control is the top plan, so there's nothing to move up to.
  const nextStep = verdict.plan === "free" ? "Pick a plan for more, or it starts" : verdict.plan === "control" ? "It starts" : "Upgrade for more, or it starts";
  return new Response(
    JSON.stringify({ error: `That's this month's ${AREA_WORDS[limitName]}${PLAN_WORDS[verdict.plan]}. ${nextStep} over next month.`, planLimitReached: true, plan: verdict.plan, area: limitName }),
    { status: 429, headers: { "content-type": "application/json", "retry-after": String(secondsUntilNextMonth(now)) } },
  );
}

/** Adds an answer's estimated dollars to the user's month (after the answer went back). */
export async function recordAccountSpend(userID: string, dollars: number, settings: AccountSettings, now = new Date(), categoryKey = ""): Promise<void> {
  const store = accountStore(settings, `user:${userID}`);
  if (!store || !(dollars > 0)) return;
  const bar = spendBar(categoryKey);
  try {
    await store.fetch("https://account/spend", { method: "POST", body: JSON.stringify({ month: monthKey(now), dollars, bar, budgetDollars: bar === "talk_dollars" ? dollars * talkBudgetWeight(settings.TALK_BUDGET_WEIGHT) : dollars }) });
  } catch (error) {
    console.warn(`[accounts] couldn't record an account's spend: ${error}`);
  }
}

/** What an account's store holds about its plan and Paddle. */
export interface AccountBilling {
  plan: PlanName;
  customerID?: string;
  subscriptionID?: string;
  subscriptionStatus?: string;
  /** Seconds since 1970 when the paid period ends. */
  periodEnd?: number;
}

/** The plan and Paddle details of one user (no counting). */
export async function accountBilling(userID: string, settings: AccountSettings): Promise<AccountBilling | undefined> {
  const store = accountStore(settings, `user:${userID}`);
  if (!store) return undefined;
  return (await store.fetch("https://account/billing")).json<AccountBilling>();
}

/** Writes an account's billing (the Paddle webhook); `eventCreated` keeps an older event from undoing a newer one. */
export async function updateAccountBilling(userID: string, change: Partial<AccountBilling>, eventCreated: number, settings: AccountSettings): Promise<boolean> {
  const store = accountStore(settings, `user:${userID}`);
  if (!store) return false;
  const answer = await store.fetch("https://account/billing", { method: "POST", body: JSON.stringify({ change, eventCreated }) });
  return (await answer.json<{ updated: boolean }>()).updated;
}

/** Remembers which user a Paddle customer belongs to, so an event that names only the customer finds them. */
export async function rememberCustomer(customerID: string, userID: string, settings: AccountSettings): Promise<void> {
  await accountStore(settings, `customer:${customerID}`)?.fetch("https://account/owner", { method: "POST", body: JSON.stringify({ userID }) });
}

export async function userForCustomer(customerID: string, settings: AccountSettings): Promise<string | undefined> {
  const store = accountStore(settings, `customer:${customerID}`);
  if (!store) return undefined;
  return (await (await store.fetch("https://account/owner")).json<{ userID?: string }>()).userID;
}

/** `GET /account`: the plan, this month's use and the plan's limits (null = no limit). */
export async function accountResponse(request: Request, userID: string, settings: AccountSettings, paymentsReady: boolean, now = new Date()): Promise<Response> {
  const store = accountStore(settings, `user:${userID}`);
  if (!store) return jsonResponse({ error: "Accounts aren't available right now." }, 503);
  const readSummary = async () =>
    (await store.fetch(`https://account/summary?month=${monthKey(now)}`)).json<{ billing: AccountBilling; used: Partial<Record<MonthlyLimitName, number>>; email?: string | null }>();
  let summary = await readSummary();
  const unlimitedEmails = unlimitedAccountEmails(settings.UNLIMITED_ACCOUNT_EMAILS);
  if (unlimitedEmails.length > 0 && typeof summary.email !== "string" && (await learnAccountEmail(store, userID, settings))) summary = await readSummary();
  const isUnlimitedAccount = typeof summary.email === "string" && unlimitedEmails.includes(summary.email);
  const plan = isUnlimitedAccount ? "max" : (planOverrides(settings.ACCOUNT_PLAN_OVERRIDES).get(userID) ?? summary.billing.plan);
  const planLimits = isUnlimitedAccount ? {} : planMonthlyLimits(settings.PLAN_MONTHLY_LIMITS)[plan];
  const limits = Object.fromEntries(LIMIT_NAMES.map((name) => [name, planLimits[name] ?? null]));
  return jsonResponse({
    plan,
    month: monthKey(now),
    used: summary.used,
    limits,
    unlimitedMac: isUnlimitedInstall(request, settings),
    unlimitedAccount: isUnlimitedAccount,
    subscription: summary.billing.subscriptionStatus ? { status: summary.billing.subscriptionStatus, periodEnd: summary.billing.periodEnd ?? null } : null,
    canManageBilling: Boolean(summary.billing.customerID),
    paymentsReady,
  });
}

/**
 * One store per account (`user:<clerk id>`) and one per Paddle customer
 * (`customer:<id>`, just the user it belongs to).
 */
export class AccountStore {
  constructor(private state: DurableObjectState) {}

  async fetch(request: Request): Promise<Response> {
    const storage = this.state.storage;
    const url = new URL(request.url);
    // The store's own paths, not Worker routes.
    const storePath = url.pathname;
    const body = request.method === "POST" ? await request.json<Record<string, any>>().catch(() => ({}) as Record<string, any>) : {};

    if (storePath === "/owner") {
      if (request.method === "POST" && typeof body.userID === "string") await storage.put("userID", body.userID);
      return jsonResponse({ userID: (await storage.get<string>("userID")) ?? null });
    }

    if (storePath === "/billing") {
      if (request.method === "POST") {
        const lastEventAt = (await storage.get<number>("lastEventAt")) ?? 0;
        const eventCreated = Number(body.eventCreated) || 0;
        const change = (body.change ?? {}) as Partial<AccountBilling>;
        const current = (await storage.get<AccountBilling>("billing")) ?? { plan: "free" };
        // Time 0 only links (a customer from Checkout): it fills what is missing and never undoes an event.
        if (eventCreated === 0) {
          const missingOnly = Object.fromEntries(Object.entries(change).filter(([name]) => current[name as keyof AccountBilling] === undefined));
          await storage.put("billing", { ...missingOnly, ...current });
          return jsonResponse({ updated: Object.keys(missingOnly).length > 0 });
        }
        if (eventCreated < lastEventAt) return jsonResponse({ updated: false });
        await storage.put("billing", { ...current, ...change, plan: isPlanName(change.plan) ? change.plan : current.plan });
        await storage.put("lastEventAt", eventCreated);
        return jsonResponse({ updated: true });
      }
      return jsonResponse((await storage.get<AccountBilling>("billing")) ?? { plan: "free" });
    }

    // A new month starts every count again; the plan and Paddle stay.
    const month = typeof body.month === "string" ? body.month : (url.searchParams.get("month") ?? "");
    if (month && (await storage.get<string>("month")) !== month) {
      const staleKeys = [...(await storage.list({ prefix: "used:" })).keys()];
      if (staleKeys.length > 0) await storage.delete(staleKeys);
      await storage.put("month", month);
    }

    if (storePath === "/email") {
      if (typeof body.email === "string") await storage.put("email", body.email.toLowerCase());
      return jsonResponse({ email: (await storage.get<string>("email")) ?? null });
    }

    if (storePath === "/summary") {
      const usedEntries = await storage.list<number>({ prefix: "used:" });
      const used = Object.fromEntries([...usedEntries.entries()].map(([key, value]) => [key.slice("used:".length), value]));
      return jsonResponse({ billing: (await storage.get<AccountBilling>("billing")) ?? { plan: "free" }, used, email: (await storage.get<string>("email")) ?? null });
    }

    if (storePath === "/spend") {
      const dollars = Number(body.dollars);
      if (Number.isFinite(dollars) && dollars > 0) {
        const budgetDollars = Number(body.budgetDollars);
        const additions: Array<[string, number]> = [
          ["used:dollars", dollars],
          ...((SPEND_BARS as unknown[]).includes(body.bar) ? [[`used:${body.bar}`, dollars] as [string, number]] : []),
          ["used:budget", Number.isFinite(budgetDollars) && budgetDollars >= 0 ? budgetDollars : dollars],
        ];
        for (const [key, amount] of additions) {
          const spentSoFar = (await storage.get<number>(key)) ?? 0;
          await storage.put(key, Math.round((spentSoFar + amount) * 1_000_000) / 1_000_000);
        }
      }
      return jsonResponse({ recorded: true });
    }

    if (storePath === "/count") {
      const billing = (await storage.get<AccountBilling>("billing")) ?? { plan: "free" };
      // The owner's email (UNLIMITED_ACCOUNT_EMAILS) is Max with no limits; an unknown email is looked up first.
      const unlimitedEmails: string[] = Array.isArray(body.unlimitedEmails) ? body.unlimitedEmails : [];
      const email = await storage.get<string>("email");
      if (unlimitedEmails.length > 0 && email === undefined && body.skipEmail !== true) return jsonResponse({ needsEmail: true, allowed: false, plan: billing.plan });
      const isUnlimitedAccount = email !== undefined && unlimitedEmails.includes(email);
      const plan: PlanName = isUnlimitedAccount ? "max" : isPlanName(body.planOverride) ? body.planOverride : billing.plan;
      const planLimits: PlanLimits = isUnlimitedAccount ? {} : (body.limits?.[plan] ?? {});
      const area = typeof body.area === "string" && body.area ? (body.area as MonthlyLimitName) : undefined;
      const use = (FEATURE_USE_NAMES as unknown[]).includes(body.use?.name) ? { name: body.use.name as FeatureUseName, amount: Math.max(1, Math.floor(Number(body.use.amount) || 1)) } : undefined;
      const areaUsed = area ? ((await storage.get<number>(`used:${area}`)) ?? 0) : 0;
      const areaLimit = area ? planLimits[area] : undefined;
      if (area && typeof areaLimit === "number" && areaUsed >= areaLimit) return jsonResponse({ allowed: false, plan, limitName: area, limit: areaLimit });
      // A start is refused once the month's are used; minutes reported after a meeting are always added.
      const useUsed = use ? ((await storage.get<number>(`used:${use.name}`)) ?? 0) : 0;
      const useLimit = use ? planLimits[use.name] : undefined;
      if (use && !AMOUNT_USES.includes(use.name) && typeof useLimit === "number" && useUsed >= useLimit) {
        return jsonResponse({ allowed: false, plan, limitName: use.name, limit: useLimit });
      }
      // Dollars: all of them, the one bar people see (the month's budget),
      // and the side this request's spend goes on (talking or work). A step
      // of work that is already running gets a little more, to finish.
      const bar = (SPEND_BARS as unknown[]).includes(body.bar) ? (body.bar as SpendBar) : undefined;
      const isStepOfRunningWork = bar === "work_dollars" && use === undefined;
      for (const limitName of ["dollars", "budget", ...(bar ? [bar] : [])] as MonthlyLimitName[]) {
        const limit = planLimits[limitName];
        if (typeof limit !== "number") continue;
        const spent = (await storage.get<number>(`used:${limitName}`)) ?? 0;
        if (spent >= limit + (isStepOfRunningWork ? dollarsToFinishRunningWork(limit) : 0)) {
          return jsonResponse({ allowed: false, plan, limitName, limit });
        }
      }
      if (area) await storage.put(`used:${area}`, areaUsed + 1);
      if (use) await storage.put(`used:${use.name}`, useUsed + use.amount);
      return jsonResponse({ allowed: true, plan });
    }

    return jsonResponse({ error: "Not found" }, 404);
  }
}
