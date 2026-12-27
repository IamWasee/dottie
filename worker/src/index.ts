/**
 * Dottie's Worker
 *
 * Holds the model keys so the app never ships with them. No Gemini behind
 * it any more: requests still use Gemini's body format (the app and Gemini
 * CLI speak it) and are answered by Claude, GLM, Groq or NIM.
 *
 * Routes:
 *   POST /chat       → streamed answer in Gemini's SSE format. "provider":
 *                      "talk" is Groq's small talk model, "request" is
 *                      Claude; anything else goes to the paid providers
 *                      (paidProviders), then Groq, then NIM.
 *   GET  /search?q=  → free web search (Bing, DuckDuckGo, Wikipedia).
 *   POST /jev        → Jev (TypeSafe's System One): boxes and done checks.
 *   GET  /config     → non-secret model names, for debugging.
 *   ANY  /gemini/*   → the Dots' route: Gemini CLI is pointed here with
 *                      GOOGLE_GEMINI_BASE_URL and sends the shared secret as
 *                      its "API key"; its model calls get the same models.
 *   /phone/*, /telegram/webhook → Dottie's phone bot (phoneRelay.ts).
 *   GET  /health     → up, has a model key, and the oldest app version answered.
 *
 * Optional: set the APP_SHARED_SECRET secret and the same value as
 * ClickyAppSharedSecret in the app's Info.plist. Requests without the
 * matching `x-clicky-secret` header are rejected, so a stranger who finds
 * your worker URL can't spend your keys.
 */

export interface Env {
  APP_SHARED_SECRET?: string;
  /** Free Groq key; when set, quick asks go to Groq first (see handleChat). */
  GROQ_API_KEY?: string;
  /** Comma-separated Groq models for text-only requests, best first. */
  GROQ_TEXT_MODELS?: string;
  /** Comma-separated Groq models for requests with pictures, best first. */
  GROQ_VISION_MODELS?: string;
  /** Free NVIDIA NIM key; when set, NIM answers when every Gemini model is busy. */
  NVIDIA_API_KEY?: string;
  /** Comma-separated NIM models to try, in order. */
  NIM_MODELS?: string;
  /** Biggest request (prompt + answer, in tokens) sent to Groq; 7000 fits its free plan. */
  GROQ_MAX_REQUEST_TOKENS?: string;
  /** Paid Claude key; when set, text asks and Dot turns go to Claude first (see paidProviders). */
  ANTHROPIC_API_KEY?: string;
  /** Comma-separated Claude models, best first. */
  ANTHROPIC_MODELS?: string;
  /** Comma-separated Claude models for a stuck screen job's second look, best first. */
  BOSS_MODELS?: string;
  /** Paid Z.ai key; when set, helpers' text turns go to GLM, and other text after Claude; never pictures. */
  ZAI_API_KEY?: string;
  /** Comma-separated GLM models, best first. */
  ZAI_MODELS?: string;
  /** Paid TypeSafe key for Jev (/jev): finding what to click and done checks. */
  JEV_API_KEY?: string;
  /** Jev model id; "jev-latest" by default. */
  JEV_MODEL?: string;
  /** Who answers first: "claude" for asks with pictures, "claude,glm" for text by default. */
  PICTURE_PROVIDER_ORDER?: string;
  TEXT_PROVIDER_ORDER?: string;
  HELPER_PROVIDER_ORDER?: string;
  GROQ_TALK_MODELS?: string;
  /** "off" turns off the talker's built-in web search (Groq's browser_search on GPT-OSS). */
  GROQ_TALK_WEB_SEARCH?: string;
  REQUEST_PROVIDER_ORDER?: string;
  PLAN_PROVIDER_ORDER?: string;
  ADVISOR_PROVIDER_ORDER?: string;
  SCREEN_PROVIDER_ORDER?: string;
  /** Seconds one model may take on a screen-job step before the next provider answers; 8 by default. */
  SCREEN_STEP_ATTEMPT_SECONDS?: string;
  /** How many of a screen step's newest screenshots go to the model (1-5, default 2). */
  SCREEN_STEP_SCREENSHOTS?: string;
  /** "model=input/output,…" dollars per million tokens, on top of DEFAULT_MODEL_PRICES; for the cost in each answer's usage. */
  MODEL_PRICES?: string;
  /** Dottie's own Telegram bot, for one-tap phone pairing (see phoneRelay.ts). */
  TELEGRAM_BOT_TOKEN?: string;
  PHONE_RELAY: DurableObjectNamespace;
  /** Cloudflare's rate limiter (wrangler.toml); absent in a setup without it, and then nothing is limited. */
  REQUEST_RATE_LIMITER?: RateLimit;
  /** Each install's counts for the day (usageLimits.ts); absent in a setup without it, and then nothing is counted. */
  INSTALL_USAGE?: DurableObjectNamespace;
  /** "voice=300,chat=3000,…": the day's limit per area for one install. */
  INSTALL_DAILY_LIMITS?: string;
  /** Comma-separated install ids that are never limited. */
  UNLIMITED_INSTALL_IDS?: string;
  /** Oldest copy of Dottie still answered ("1.0.92"); older ones get 426 and must update (appVersion.ts). Empty turns the gate off. */
  MINIMUM_APP_VERSION?: string;
  /** Clerk's Frontend API URL (https://clerk.…); turns on checking sign-in tokens (clerkAuth.ts). */
  CLERK_ISSUER?: string;
  /** "on": every request (but /health and Telegram's webhook) needs a valid Clerk session token. */
  REQUIRE_SIGN_IN?: string;
  /** Comma-separated `azp` values a token may carry (Dottie's own sign-in origins). */
  CLERK_AUTHORIZED_PARTIES?: string;
  /** Clerk's secret key; signs the Dots' helper keys (accounts.ts). */
  CLERK_SECRET_KEY?: string;
  /** The Pre-ship check's key (x-dottie-service-key): counts as signed in, with no plan limits. */
  DOTTIE_SERVICE_KEY?: string;
  /** Each account's plan, Paddle customer and month (accounts.ts); absent in a setup without it, and then nothing is counted. */
  ACCOUNT_STORE?: DurableObjectNamespace;
  /** "free:helpers=0;pro:chat=20000,dollars=15;max:": limits per plan and month. */
  PLAN_MONTHLY_LIMITS?: string;
  /** Secret: comma-separated emails whose accounts are never limited (the owner's). */
  TALK_BUDGET_WEIGHT?: string;
  UNLIMITED_ACCOUNT_EMAILS?: string;
  /** "user_abc=max": plans set by hand, over what Paddle says. */
  ACCOUNT_PLAN_OVERRIDES?: string;
  /** Paddle (paddleBilling.ts): the API key and the webhook's secret key (secrets), Paddle.js's client token, the price ids and an optional website checkout page. */
  PADDLE_API_KEY?: string;
  PADDLE_WEBHOOK_SECRET?: string;
  PADDLE_CLIENT_TOKEN?: string;
  PADDLE_PRICES?: string;
  PADDLE_CHECKOUT_PAGE?: string;
  /** "everyone" opens Paddle's sandbox to any account; otherwise only the owner's can test payments. */
  PADDLE_SANDBOX_OPEN_TO?: string;
}

/**
 * Biggest body a route takes, by its Content-Length. A long screen job
 * with a screenshot every step is about 10 MB; files for the phone (up to
 * 50 MB, Telegram's own limit) go through /phone/ and get more room.
 */
const MAXIMUM_BODY_BYTES = 32 * 1024 * 1024;
const MAXIMUM_PHONE_FILE_BYTES = 52 * 1024 * 1024;

/**
 * What the Dots' Gemini-shaped route answers: calling a model, counting
 * tokens and listing models. Everything else Gemini CLI might ask for
 * (uploading files, cached content, embeddings) is turned away.
 */
const PASSTHROUGH_MODEL_CALL = /^\/v1(?:alpha|beta)?\/models\/[^/:]+:(?:generateContent|streamGenerateContent|countTokens)$/;
const PASSTHROUGH_MODEL_LISTING = /^\/v1(?:alpha|beta)?\/models(?:\/[^/:]+)?$/;

export function isAllowedPassthrough(method: string, upstreamPath: string): boolean {
  if (method === "POST") return PASSTHROUGH_MODEL_CALL.test(upstreamPath);
  if (method === "GET") return PASSTHROUGH_MODEL_LISTING.test(upstreamPath);
  return false;
}

/** The biggest body the route at this address takes. */
function maximumBodyBytes(url: URL): number {
  return url.pathname.startsWith("/phone/") ? MAXIMUM_PHONE_FILE_BYTES : MAXIMUM_BODY_BYTES;
}

/**
 * The request, once its body is known to fit the route, or undefined when
 * it is too big. A body that says its size is taken at its word (the
 * network layer cuts it off there). A body sent in pieces with no size is
 * counted as it arrives and dropped the moment it goes over, so leaving
 * the size out is no way around the limit.
 */
export async function requestWithinSizeLimit(request: Request, maximumBytes: number): Promise<Request | undefined> {
  const declaredSize = request.headers.get("content-length");
  if (declaredSize !== null && Number.isFinite(Number(declaredSize))) {
    return Number(declaredSize) > maximumBytes ? undefined : request;
  }
  if (!request.body) return request;

  const bodyReader = request.body.getReader();
  const receivedChunks: Uint8Array[] = [];
  let receivedBytes = 0;
  for (;;) {
    const { done, value } = await bodyReader.read();
    if (done) break;
    receivedBytes += value.byteLength;
    if (receivedBytes > maximumBytes) {
      await bodyReader.cancel();
      return undefined;
    }
    receivedChunks.push(value);
  }
  const wholeBody = new Uint8Array(receivedBytes);
  let writeOffset = 0;
  for (const chunk of receivedChunks) {
    wholeBody.set(chunk, writeOffset);
    writeOffset += chunk.byteLength;
  }
  return new Request(request.url, { method: request.method, headers: request.headers, body: wholeBody });
}

/**
 * True when this caller has used up its requests for the minute. Counted
 * per address, so one person hammering the Worker can't spend everyone's
 * quota. A limiter that fails never blocks anyone.
 */
async function isOverRateLimit(request: Request, env: Env): Promise<boolean> {
  if (!env.REQUEST_RATE_LIMITER) return false;
  const callerAddress = request.headers.get("cf-connecting-ip") ?? "unknown";
  try {
    const { success } = await env.REQUEST_RATE_LIMITER.limit({ key: callerAddress });
    return !success;
  } catch (error) {
    console.warn(`[rate limit] the limiter failed: ${error}`);
    return false;
  }
}

function tooManyRequestsResponse(): Response {
  return new Response(JSON.stringify({ error: "Too many requests. Wait a minute and try again." }), {
    status: 429,
    headers: { "content-type": "application/json", "retry-after": "60" },
  });
}

/** What a caller is told when something breaks here; the detail goes to the log only. */
const SERVER_ERROR_MESSAGE = "Something went wrong on Dottie's server.";

import { handleJev } from "./jev";
import { DEFAULT_BOSS_MODELS, anthropicProvider, answerWithProvider, canAnswer, estimatedTokens, fittedForProvider, groqBrowserSearchTools, groqProvider, imageCount, nimProvider, zaiProvider, type ChatProvider } from "./chatCompletions";
import { isSameSecret, jsonResponse, readJSONObject } from "./http";
import { handlePhoneRelay } from "./phoneRelay";
import { handleSearch } from "./search";
import { type AnswerSpend, JEV_DOLLARS_PER_ANSWER, costCategoryKey, installSpendResponse, recordInstallSpend, splitPassthroughKey, usageRefusal } from "./usageLimits";
import { configuredMinimumVersion, updateRequiredRefusal } from "./appVersion";
import { signedInAccount, type ClerkSession } from "./clerkAuth";
import { accountResponse, helperKeyResponse, planRefusal, recordAccountSpend } from "./accounts";
import { billingDonePage, billingPayPage, billingPortalResponse, checkoutResponse, handlePaddleWebhook, paymentsReady } from "./paddleBilling";
export { PhoneRelay } from "./phoneRelay";
export { AccountStore } from "./accounts";
export { InstallUsage } from "./usageLimits";

export default {
  async fetch(incomingRequest: Request, env: Env, ctx?: ExecutionContext): Promise<Response> {
    const url = new URL(incomingRequest.url);

    const request = await requestWithinSizeLimit(incomingRequest, maximumBodyBytes(url));
    if (!request) {
      return jsonResponse({ error: "That request is too big." }, 413);
    }

    // Gemini CLI can only send an "API key", so the Dots' route
    // authenticates with that key instead of x-clicky-secret. Google's
    // clients send it as x-goog-api-key or, some of them, as ?key=.
    if (url.pathname.startsWith("/gemini/")) {
      // The app puts its install id after the secret ("secret:install-id").
      const sentKey = splitPassthroughKey(request.headers.get("x-goog-api-key") ?? url.searchParams.get("key") ?? "").secret;
      if (env.APP_SHARED_SECRET && !isSameSecret(sentKey, env.APP_SHARED_SECRET)) {
        return new Response("Unauthorized", { status: 401 });
      }
      const passthroughUpdateRefusal = updateRequiredRefusal(request, url, env.MINIMUM_APP_VERSION);
      if (passthroughUpdateRefusal) return passthroughUpdateRefusal;
      const passthroughSignIn = await signedInAccount(request, env);
      if (passthroughSignIn.refusal) return passthroughSignIn.refusal;
      const upstreamPath = url.pathname.slice("/gemini".length);
      if (!isAllowedPassthrough(request.method, upstreamPath)) {
        return jsonResponse({ error: "This part of the Gemini API isn't available through Dottie." }, 403);
      }
      if (await isOverRateLimit(request, env)) return tooManyRequestsResponse();
      const passthroughUsageRefusal = await limitsRefusal(request, url, env, passthroughSignIn.session);
      if (passthroughUsageRefusal) return passthroughUsageRefusal;
      try {
        return await withSpendRecorded(await handleGeminiPassthrough(request, url, env), request, url, env, ctx, costCategoryKey(request, url, undefined), undefined, passthroughSignIn.session);
      } catch (error) {
        console.error(`[/gemini] Unhandled error:`, error);
        return jsonResponse({ error: SERVER_ERROR_MESSAGE }, 500);
      }
    }

    // Paddle's webhook carries its own signature; the checkout page and the page after paying are for a browser.
    if (request.method === "POST" && url.pathname === "/paddle/webhook") {
      try {
        return await handlePaddleWebhook(request, env);
      } catch (error) {
        console.error(`[/paddle/webhook] Unhandled error:`, error);
        return jsonResponse({ error: SERVER_ERROR_MESSAGE }, 500);
      }
    }
    if (request.method === "GET" && url.pathname === "/billing/done") return billingDonePage(url);
    if (request.method === "GET" && url.pathname === "/billing/pay") return billingPayPage(url, env);

    // Telegram's webhook for Dottie's phone bot carries its own secret.
    if (url.pathname === "/telegram/webhook") {
      return (await handlePhoneRelay(request, url, env)) ?? new Response("Not found", { status: 404 });
    }

    // Open to anyone: says the Worker is up and has a model key, nothing more.
    // The release workflow and Dottie's Settings use it to check an address.
    // It doesn't say which other keys are set or whether a secret is
    // needed: that would tell a stranger what is worth trying.
    if (request.method === "GET" && url.pathname === "/health") {
      return jsonResponse({
        ok: true,
        app: "dottie",
        hasModelKey: Boolean(env.ANTHROPIC_API_KEY || env.ZAI_API_KEY || env.GROQ_API_KEY || env.NVIDIA_API_KEY),
        // The oldest copy still answered, so the app can ask for an update
        // before its first request is refused. Public, like the releases.
        minimumAppVersion: configuredMinimumVersion(env.MINIMUM_APP_VERSION) ?? null,
      });
    }

    const presentedSecret = request.headers.get("x-clicky-secret") ?? splitPassthroughKey(request.headers.get("x-goog-api-key") ?? "").secret;
    if (env.APP_SHARED_SECRET && !isSameSecret(presentedSecret, env.APP_SHARED_SECRET)) {
      return new Response("Unauthorized", { status: 401 });
    }

    const updateRefusal = updateRequiredRefusal(request, url, env.MINIMUM_APP_VERSION);
    if (updateRefusal) return updateRefusal;
    const signIn = await signedInAccount(request, env);
    if (signIn.refusal) return signIn.refusal;

    // The Mac's long poll for phone messages (one call every 25 seconds) isn't counted.
    const isPhoneLongPoll = url.pathname === "/phone/telegram/getUpdates";
    if (!isPhoneLongPoll && (await isOverRateLimit(request, env))) return tooManyRequestsResponse();
    const usageRefusalResponse = await limitsRefusal(request, url, env, signIn.session);
    if (usageRefusalResponse) return usageRefusalResponse;

    try {
      const phoneRelayResponse = await handlePhoneRelay(request, url, env);
      if (phoneRelayResponse) return phoneRelayResponse;

      if (request.method === "GET" && url.pathname === "/search") {
        return await handleSearch(url);
      }

      const accountRouteResponse = await answerAccountRoute(request, url, env, signIn.session);
      if (accountRouteResponse) return accountRouteResponse;

      // This install's own spend for the last 31 days (asks, tokens, estimated dollars).
      if (request.method === "GET" && url.pathname === "/usage") {
        return await installSpendResponse(request, url, env);
      }

      if (request.method === "GET" && url.pathname === "/config") {
        return jsonResponse({
          groq: env.GROQ_API_KEY
            ? { textModels: env.GROQ_TEXT_MODELS || "default", visionModels: env.GROQ_VISION_MODELS || "default" }
            : "off",
          nimBackup: env.NVIDIA_API_KEY ? env.NIM_MODELS || "default" : "off",
          claude: env.ANTHROPIC_API_KEY ? env.ANTHROPIC_MODELS || "default" : "off",
          glm: env.ZAI_API_KEY ? env.ZAI_MODELS || "default" : "off",
          jev: env.JEV_API_KEY ? env.JEV_MODEL || "default" : "off",
        });
      }

      if (request.method !== "POST") {
        return new Response("Method not allowed", { status: 405 });
      }

      if (url.pathname === "/chat") {
        const category = costCategoryKey(request, url, await chatRole(request));
        return await withSpendRecorded(await handleChat(request, env), request, url, env, ctx, category, undefined, signIn.session);
      }

      if (url.pathname === "/jev") {
        const jevSpend = { asks: 1, dollars: JEV_DOLLARS_PER_ANSWER, unpricedAsks: 0, inputTokens: 0, outputTokens: 0 };
        return await withSpendRecorded(await handleJev(request, env.JEV_API_KEY, env.JEV_MODEL), request, url, env, ctx, costCategoryKey(request, url, undefined), jevSpend, signIn.session);
      }
    } catch (error) {
      console.error(`[${url.pathname}] Unhandled error:`, error);
      return jsonResponse({ error: SERVER_ERROR_MESSAGE }, 500);
    }

    return new Response("Not found", { status: 404 });
  },
};

/** The role a /chat body asks for ("talk", "request", "screen", "plan"…), read from a copy so the body stays unread. */
async function chatRole(request: Request): Promise<string | undefined> {
  const body = await request.clone().json<{ provider?: unknown }>().catch(() => undefined);
  return typeof body?.provider === "string" ? body.provider : undefined;
}

/** The person's account a request counts against: a signed-in user's, never the Pre-ship check's. */
function accountUserID(session: ClerkSession | undefined): string | undefined {
  return session && session.via !== "serviceKey" ? session.userID : undefined;
}

/**
 * The install's day and the account's month, checked side by side so the
 * second check adds no wait. Undefined means go ahead.
 */
async function limitsRefusal(request: Request, url: URL, env: Env, session: ClerkSession | undefined): Promise<Response | undefined> {
  const userID = accountUserID(session);
  const [installRefusal, accountRefusal] = await Promise.all([
    usageRefusal(request, url, env, userID !== undefined),
    userID ? planRefusal(request, url, userID, env) : Promise.resolve(undefined),
  ]);
  return accountRefusal ?? installRefusal;
}

/**
 * The routes about the signed-in account: its plan and month (GET
 * /account), the Dots' helper key, and paying with Paddle. Undefined for
 * any other route.
 */
async function answerAccountRoute(request: Request, url: URL, env: Env, session: ClerkSession | undefined): Promise<Response | undefined> {
  const isAccountRoute =
    (request.method === "GET" && url.pathname === "/account") ||
    (request.method === "POST" && ["/account/helper-key", "/billing/checkout", "/billing/portal"].includes(url.pathname));
  if (!isAccountRoute) return undefined;
  // Only a person signed in with Clerk: not a helper key (which could then renew itself) nor the service key.
  const userID = session && !session.via ? session.userID : undefined;
  if (!userID) return jsonResponse({ error: "Sign in to Dottie to keep going.", signInRequired: true }, 401);
  if (url.pathname === "/account") return await accountResponse(request, userID, env, paymentsReady(env));
  if (url.pathname === "/account/helper-key") return await helperKeyResponse(userID, env);
  if (url.pathname === "/billing/checkout") return await checkoutResponse(request, url, userID, env);
  return await billingPortalResponse(userID, env);
}

/**
 * Hands the answer back and adds what it cost to the install's spend for
 * the day and the account's month, after the answer has gone (or right
 * away without a context, in tests).
 */
async function withSpendRecorded(
  answer: Response,
  request: Request,
  url: URL,
  env: Env,
  ctx: ExecutionContext | undefined,
  category: string,
  fixedSpend?: AnswerSpend,
  session?: ClerkSession
): Promise<Response> {
  const userID = env.ACCOUNT_STORE ? accountUserID(session) : undefined;
  if ((!env.INSTALL_USAGE && !userID) || !answer.ok) return answer;
  const recording = recordInstallSpend(answer.clone(), request, url, env, category, fixedSpend).then(async (spend) => {
    if (userID && spend) await recordAccountSpend(userID, spend.dollars, env, new Date(), category);
  });
  if (ctx) ctx.waitUntil(recording);
  else await recording;
  return answer;
}

/**
 * Answers a chat request in Gemini's request and streaming format (the app
 * and Gemini CLI speak it) with no Gemini behind it. The optional
 * "provider" field picks the route: "talk" is Groq's small talk model
 * alone, "request" is Claude alone. Anything else goes to the paid
 * providers first (paidProviders), then Groq ("provider": "groq" or not),
 * then NIM; when none of them answers the caller gets a 503.
 */
async function handleChat(request: Request, env: Env): Promise<Response> {
  const requestBody = await readJSONObject(request);
  if (!requestBody) {
    return jsonResponse({ error: "the body must be a JSON object" }, 400);
  }
  const wantedRole = requestBody.provider;
  // A screen step can take Claude's moves one at a time as they're written.
  const streamsMoves = wantedRole === "screen" && requestBody.streamMoves === true;
  delete requestBody.model;
  delete requestBody.provider;
  delete requestBody.streamMoves;

  // Talking: Groq alone, on its small talk model, text only.
  if (wantedRole === "talk") return await answerTalk(env, requestBody);
  // Requests the talker handed over: Claude (Haiku) only, nothing else.
  if (wantedRole === "request") {
    const requestOrder = env.REQUEST_PROVIDER_ORDER || "claude";
    if (paidProviders(env, requestBody, false, requestOrder).length === 0) {
      console.warn(`[/chat] no key for the request route (${requestOrder}): set ANTHROPIC_API_KEY`);
      return jsonResponse({ error: "Claude couldn't answer this request" }, 503);
    }
    const requestResponse = await answerWithPaidProviders(env, requestBody, true, "/chat", requestOrder);
    return requestResponse ?? jsonResponse({ error: "Claude couldn't answer this request" }, 503);
  }

  // A stuck screen job's second look: Claude on a stronger model, only when
  // the advisor had no move and at most twice a job (the app counts).
  if (wantedRole === "boss") {
    const bossEnv: Env = { ...env, ANTHROPIC_MODELS: env.BOSS_MODELS || DEFAULT_BOSS_MODELS };
    const bossAnswer = await answerWithPaidProviders(bossEnv, requestBody, true, "/chat", "claude", BOSS_ATTEMPT_MILLISECONDS);
    return bossAnswer ?? jsonResponse({ error: NO_MODEL_ANSWERED_MESSAGE }, 503);
  }

  // A screen step: the app waits about 20 s in all, so each model gets a
  // short try and the next provider still answers in time. In round 2 of
  // 1.0.80 GLM held steps for its whole 45 s try, the app gave up at 20 s
  // and Claude, next in line, never got the step.
  const attemptLimitMilliseconds = wantedRole === "screen" ? screenStepAttemptMilliseconds(env.SCREEN_STEP_ATTEMPT_SECONDS) : undefined;
  // A screen step needs the screen as it is now, not the last five: every
  // older screenshot made GLM read up to five full-size pictures a step.
  const routedBody = wantedRole === "screen" ? keepingNewestScreenshots(requestBody, screenStepScreenshotCount(env.SCREEN_STEP_SCREENSHOTS)) : requestBody;
  // A screen job's plan in words and a screen step: Claude only (Wasee,
  // 27 Nov). GLM answered "no model could answer" mid-demo; Jev does the
  // deciding and Claude is the one backup. PLAN_PROVIDER_ORDER and
  // SCREEN_PROVIDER_ORDER can bring GLM back without a code change.
  let forcedOrder: string | undefined;
  if (wantedRole === "plan") forcedOrder = env.PLAN_PROVIDER_ORDER || DEFAULT_PLAN_PROVIDER_ORDER;
  // Jev's advisor (text only: the screen's words and Jev's options): Claude
  // Haiku (Wasee, 27 Nov), never GLM unless ADVISOR_PROVIDER_ORDER says so.
  if (wantedRole === "advisor") forcedOrder = env.ADVISOR_PROVIDER_ORDER || DEFAULT_ADVISOR_PROVIDER_ORDER;
  if (wantedRole === "screen") forcedOrder = env.SCREEN_PROVIDER_ORDER || DEFAULT_SCREEN_PROVIDER_ORDER;
  // Plan, advisor and screen steps stay on their own providers: no Groq
  // or NIM after them (NIM's first model is GLM), "just Claude" (Wasee, 27 Nov).
  const answer = forcedOrder
    ? await answerWithPaidProviders(env, routedBody, true, "/chat", forcedOrder, attemptLimitMilliseconds, streamsMoves)
    : await answerWithAnyProvider(env, routedBody, true, "/chat", attemptLimitMilliseconds);
  return answer ?? jsonResponse({ error: NO_MODEL_ANSWERED_MESSAGE }, 503);
}

/** How long each of the boss's models may take; the app waits 30 s in all. */
export const BOSS_ATTEMPT_MILLISECONDS = 20_000;

/** The order a screen job's plan (`"provider": "plan"`) asks the paid providers in. */
export const DEFAULT_PLAN_PROVIDER_ORDER = "claude";

/** The order Jev's advisor (`"provider": "advisor"`) asks the paid providers in. */
export const DEFAULT_ADVISOR_PROVIDER_ORDER = "claude";

/** The order asks with pictures (pointing, drawings' anchors) go to the paid providers in: Claude only (Wasee, 27 Nov). */
export const DEFAULT_PICTURE_PROVIDER_ORDER = "claude";

/** The order a screen step (`"provider": "screen"`) asks the paid providers in. */
export const DEFAULT_SCREEN_PROVIDER_ORDER = "claude";

/** How many of a screen step's screenshots are sent on, by default 2. */
export const DEFAULT_SCREEN_STEP_SCREENSHOTS = 2;

/** SCREEN_STEP_SCREENSHOTS as a count; the default when unset or not a whole number from 1 to 5. */
export function screenStepScreenshotCount(setting: string | undefined): number {
  const count = Number(setting ?? "");
  return Number.isInteger(count) && count >= 1 && count <= 5 ? count : DEFAULT_SCREEN_STEP_SCREENSHOTS;
}

/**
 * The body with only its newest screenshots left as pictures; older ones
 * become a short note so the steps still read in order. Pictures the user
 * shared sit before the first screenshot in the first turn and are always
 * kept, since the job is about finding them.
 */
export function keepingNewestScreenshots(body: Record<string, unknown>, screenshotsToKeep: number): Record<string, unknown> {
  type Part = { inlineData?: { mimeType?: string } } & Record<string, unknown>;
  type Content = { parts?: Part[] } & Record<string, unknown>;
  const contents = structuredClone((body.contents ?? []) as Content[]);
  const isPicture = (part: Part) => (part.inlineData?.mimeType ?? "").startsWith("image/");
  const firstTurnParts = contents[0]?.parts ?? [];
  const firstTurnScreenshotIndex = firstTurnParts.map(isPicture).lastIndexOf(true);
  let screenshotsLeft = screenshotsToKeep;
  for (let contentIndex = contents.length - 1; contentIndex >= 0; contentIndex -= 1) {
    const parts = contents[contentIndex].parts ?? [];
    for (let partIndex = parts.length - 1; partIndex >= 0; partIndex -= 1) {
      if (!isPicture(parts[partIndex])) continue;
      const isSharedPicture = contentIndex === 0 && partIndex < firstTurnScreenshotIndex;
      if (isSharedPicture) continue;
      if (screenshotsLeft > 0) {
        screenshotsLeft -= 1;
      } else {
        parts[partIndex] = { text: "(an earlier screenshot, left out)" };
      }
    }
  }
  return { ...body, contents };
}

/** How long one model may take on a screen step, by default 15 s: Claude is the only one asked now, inside the app's 20 s. */
export const DEFAULT_SCREEN_STEP_ATTEMPT_SECONDS = 15;

/** SCREEN_STEP_ATTEMPT_SECONDS in milliseconds; the default when unset or not a number from 1 to 60. */
export function screenStepAttemptMilliseconds(setting: string | undefined): number {
  const seconds = Number.parseFloat(setting ?? "");
  const usableSeconds = Number.isFinite(seconds) && seconds >= 1 && seconds <= 60 ? seconds : DEFAULT_SCREEN_STEP_ATTEMPT_SECONDS;
  return Math.round(usableSeconds * 1000);
}

/** The provider with its tries cut to at most the limit; unchanged without one. */
export function withAttemptLimit(provider: ChatProvider, attemptLimitMilliseconds: number | undefined): ChatProvider {
  if (attemptLimitMilliseconds === undefined || provider.attemptTimeoutMilliseconds <= attemptLimitMilliseconds) return provider;
  return { ...provider, attemptTimeoutMilliseconds: attemptLimitMilliseconds };
}

/** What a caller hears when every model is busy, down or has no key. */
const NO_MODEL_ANSWERED_MESSAGE = "No model could answer right now. Try again in a moment.";

/**
 * The paid providers, then Groq, then NIM; undefined when none answered.
 * Screen jobs send a screenshot every step, so each one gets only as much
 * of the request as fits it.
 */
async function answerWithAnyProvider(
  env: Env,
  geminiBody: Record<string, unknown>,
  streaming: boolean,
  routeName: string,
  attemptLimitMilliseconds?: number,
  forcedOrder?: string
): Promise<Response | undefined> {
  const paidResponse = await answerWithPaidProviders(env, geminiBody, streaming, routeName, forcedOrder, attemptLimitMilliseconds);
  if (paidResponse) return paidResponse;
  const backups: ChatProvider[] = [];
  const groq = groqFromEnv(env);
  if (groq) backups.push(groq);
  if (env.NVIDIA_API_KEY) backups.push(nimProvider(env.NVIDIA_API_KEY, env.NIM_MODELS));
  for (const unlimitedBackup of backups) {
    const backup = withAttemptLimit(unlimitedBackup, attemptLimitMilliseconds);
    const fittedBody = fittedForProvider(backup, geminiBody, routeName === "/chat");
    if (!canAnswer(backup, fittedBody)) {
      console.warn(`[${routeName}] too big for ${backup.name}`);
      continue;
    }
    const backupResponse = await answerWithProvider(backup, fittedBody, streaming, { pricesSetting: env.MODEL_PRICES });
    if (backupResponse) return backupResponse;
    console.warn(`[${routeName}] ${backup.name} couldn't answer`);
  }
  console.error(`[${routeName}] no model answered`);
  return undefined;
}

/**
 * The paid providers whose keys are set, in the order they answer: Claude
 * for asks with pictures (screen steps, pointing), only GLM for
 * helpers' text turns (celly's call), Claude first for other text. PICTURE_PROVIDER_ORDER,
 * HELPER_PROVIDER_ORDER and TEXT_PROVIDER_ORDER change the order without a
 * code change.
 */
export function paidProviders(env: Env, geminiBody: Record<string, unknown>, isHelperTurn = false, forcedOrder?: string): ChatProvider[] {
  const available: Record<string, ChatProvider | undefined> = {
    claude: env.ANTHROPIC_API_KEY ? anthropicProvider(env.ANTHROPIC_API_KEY, env.ANTHROPIC_MODELS) : undefined,
    glm: env.ZAI_API_KEY ? zaiProvider(env.ZAI_API_KEY, env.ZAI_MODELS) : undefined,
  };
  let order: string;
  if (forcedOrder) {
    order = forcedOrder;
  } else if (imageCount(geminiBody) > 0) {
    order = env.PICTURE_PROVIDER_ORDER || DEFAULT_PICTURE_PROVIDER_ORDER;
  } else if (isHelperTurn) {
    order = env.HELPER_PROVIDER_ORDER || "glm";
  } else {
    order = env.TEXT_PROVIDER_ORDER || "claude,glm";
  }
  const providers: ChatProvider[] = [];
  for (const name of order.split(",").map((part) => part.trim().toLowerCase())) {
    const provider = available[name];
    if (provider && !providers.includes(provider)) providers.push(provider);
  }
  return providers;
}

/** Asks the paid providers in turn; undefined when none is set or none answered. */
async function answerWithPaidProviders(
  env: Env,
  geminiBody: Record<string, unknown>,
  streaming: boolean,
  routeName: string,
  forcedOrder?: string,
  attemptLimitMilliseconds?: number,
  streamsMoves = false
): Promise<Response | undefined> {
  for (const unlimitedProvider of paidProviders(env, geminiBody, routeName === "/gemini", forcedOrder)) {
    const provider = withAttemptLimit(unlimitedProvider, attemptLimitMilliseconds);
    // Screen jobs send a screenshot every step: only the newest ones go.
    const fittedBody = fittedForProvider(provider, geminiBody, routeName === "/chat");
    if (!canAnswer(provider, fittedBody)) {
      console.warn(`[${routeName}] too big for ${provider.name}`);
      continue;
    }
    const response = await answerWithProvider(provider, fittedBody, streaming, { pricesSetting: env.MODEL_PRICES, streamsMoves });
    if (response) return response;
    console.warn(`[${routeName}] ${provider.name} couldn't answer`);
  }
  return undefined;
}

/**
 * Groq's talk models, best first; text only, so no vision models. GPT-OSS
 * 120B first: the 20B kept answering asks it should have handed to Claude
 * (Wasee, 27 Nov), and the 120B still answers a short reply in well under a
 * second on Groq. The 20B is the backup when the 120B is busy.
 */
export const DEFAULT_GROQ_TALK_MODELS = "openai/gpt-oss-120b,openai/gpt-oss-20b";

/**
 * Dottie's talker: Groq alone answers small talk or says the ask is a
 * request (the app then sends it to Claude). Never a paid model or Gemini,
 * so chatting costs next to nothing.
 */
async function answerTalk(env: Env, requestBody: Record<string, unknown>): Promise<Response> {
  if (!env.GROQ_API_KEY) return jsonResponse({ error: "talking needs GROQ_API_KEY" }, 503);
  const talkModels = env.GROQ_TALK_MODELS || DEFAULT_GROQ_TALK_MODELS;
  const groq = groqProvider(env.GROQ_API_KEY, talkModels, talkModels, env.GROQ_MAX_REQUEST_TOKENS);
  // Wasee (27 Nov): the talker searches the web itself for quick facts
  // (weather, news, scores) with Groq's own browser search.
  if (env.GROQ_TALK_WEB_SEARCH?.trim().toLowerCase() !== "off") {
    groq.builtInToolsForModel = groqBrowserSearchTools;
  }
  if (!canAnswer(groq, requestBody)) return jsonResponse({ error: "too big to talk about" }, 413);
  const groqResponse = await answerWithProvider(groq, requestBody, true, { pricesSetting: env.MODEL_PRICES });
  return groqResponse ?? jsonResponse({ error: "Groq couldn't answer" }, 503);
}

function groqFromEnv(env: Env): ChatProvider | undefined {
  return env.GROQ_API_KEY
    ? groqProvider(env.GROQ_API_KEY, env.GROQ_TEXT_MODELS, env.GROQ_VISION_MODELS, env.GROQ_MAX_REQUEST_TOKENS)
    : undefined;
}

/**
 * Gemini CLI's side of the Dots: it thinks it is talking to Gemini at
 * GOOGLE_GEMINI_BASE_URL, and this answers in Gemini's format with the
 * same models /chat uses. Model calls go to answerWithAnyProvider,
 * counting tokens is estimated here, and listing models lists the one
 * name the CLI is told to use, so nothing ever reaches Google.
 */
async function handleGeminiPassthrough(request: Request, url: URL, env: Env): Promise<Response> {
  const upstreamPath = url.pathname.slice("/gemini".length);
  if (request.method === "GET") {
    const singleModel = upstreamPath.match(/\/models\/([^/:]+)$/);
    const listedModel = (name: string) => ({ name: `models/${name}`, supportedGenerationMethods: ["generateContent", "countTokens"] });
    return singleModel
      ? jsonResponse(listedModel(decodeURIComponent(singleModel[1])))
      : jsonResponse({ models: [listedModel(DOTS_MODEL_NAME)] });
  }

  const geminiBody = await readJSONObject(request);
  if (!geminiBody) return geminiErrorResponse(400, "INVALID_ARGUMENT", "the body must be a JSON object");

  const method = upstreamPath.slice(upstreamPath.lastIndexOf(":") + 1);
  if (method === "countTokens") {
    // Gemini CLI asks before squeezing a long chat; an estimate is enough.
    const countedBody = (geminiBody.generateContentRequest as Record<string, unknown> | undefined) ?? geminiBody;
    return jsonResponse({ totalTokens: estimatedTokens(countedBody) });
  }

  const answer = await answerWithAnyProvider(env, geminiBody, method === "streamGenerateContent", "/gemini");
  return answer ?? geminiErrorResponse(503, "UNAVAILABLE", NO_MODEL_ANSWERED_MESSAGE);
}

/** The model name Gemini CLI is started with (GeminiCLIAgentRuntime.defaultAgentModel); only a label now. */
const DOTS_MODEL_NAME = "gemini-3.6-flash";

/** An error the way Gemini's API writes one, so Gemini CLI shows the message. */
function geminiErrorResponse(code: number, status: string, message: string): Response {
  return jsonResponse({ error: { code, status, message } }, code);
}
