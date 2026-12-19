/**
 * Real sign-in (security review, Wasee 12 Dec): the app signs the user in
 * with Clerk (Google, Apple, email and password) and sends Clerk's short
 * session token as `Authorization: Bearer …` on every request. The Worker
 * checks it here with Clerk's public keys (no secret needed to check), so
 * each request belongs to an account instead of an install.
 *
 * Off until CLERK_ISSUER is set (the Frontend API URL from Clerk's
 * dashboard, like https://clerk.example.com). With REQUIRE_SIGN_IN = "on"
 * a request without a valid token gets 401; until then a valid token only
 * decides whose account the request counts against.
 */
import { hasServiceKey, verifyHelperKey } from "./accounts";
import { jsonResponse } from "./http";
import { splitPassthroughKey } from "./usageLimits";

export interface ClerkSession {
  /** Clerk's user id ("user_2abc…"), or "service" for the Pre-ship check. */
  userID: string;
  /** Seconds since 1970 when the token stops working. */
  expiresAt: number;
  /** What vouched for the request: a Clerk session token (left out), a helper key (the Dots) or the service key. */
  via?: "helperKey" | "serviceKey";
}

interface JsonWebKeyWithID extends JsonWebKey {
  kid?: string;
}

/** Seconds of clock difference allowed between Clerk and Cloudflare. */
const CLOCK_SKEW_SECONDS = 5;
/** Clerk's keys rarely change; fetch them again at most once an hour (or when a token names a key not seen yet). */
const KEYS_CACHE_SECONDS = 60 * 60;

const cachedKeysByIssuer = new Map<string, { keys: JsonWebKeyWithID[]; fetchedAt: number }>();

/** Forgets the cached keys (tests). */
export function forgetCachedClerkKeys(): void {
  cachedKeysByIssuer.clear();
}

/** The issuer as configured, without a trailing slash, or undefined when sign-in is off. */
export function configuredClerkIssuer(issuerSetting: string | undefined): string | undefined {
  // A loop, not a regular expression, so a long run of slashes costs nothing.
  let trimmedIssuer = (issuerSetting ?? "").trim();
  while (trimmedIssuer.endsWith("/")) trimmedIssuer = trimmedIssuer.slice(0, -1);
  return trimmedIssuer.startsWith("https://") ? trimmedIssuer : undefined;
}

export function bearerToken(request: Request): string | undefined {
  const authorization = request.headers.get("authorization") ?? "";
  const match = authorization.match(/^Bearer\s+([A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+)$/);
  return match?.[1];
}

function base64URLDecode(text: string): Uint8Array {
  const base64 = text.replace(/-/g, "+").replace(/_/g, "/").padEnd(Math.ceil(text.length / 4) * 4, "=");
  const binary = atob(base64);
  const bytes = new Uint8Array(binary.length);
  for (let index = 0; index < binary.length; index += 1) bytes[index] = binary.charCodeAt(index);
  return bytes;
}

function decodeJSONPart(part: string): Record<string, unknown> | undefined {
  try {
    const parsed = JSON.parse(new TextDecoder().decode(base64URLDecode(part)));
    return parsed && typeof parsed === "object" && !Array.isArray(parsed) ? (parsed as Record<string, unknown>) : undefined;
  } catch {
    return undefined;
  }
}

async function clerkKeys(issuer: string, now: number, forceRefresh: boolean): Promise<JsonWebKeyWithID[]> {
  const cached = cachedKeysByIssuer.get(issuer);
  if (cached && !forceRefresh && now - cached.fetchedAt < KEYS_CACHE_SECONDS) return cached.keys;
  const response = await fetch(`${issuer}/.well-known/jwks.json`);
  if (!response.ok) {
    console.warn(`[sign-in] Clerk's keys answered ${response.status}`);
    return cached?.keys ?? [];
  }
  const body = (await response.json()) as { keys?: JsonWebKeyWithID[] };
  const keys = Array.isArray(body.keys) ? body.keys : [];
  cachedKeysByIssuer.set(issuer, { keys, fetchedAt: now });
  return keys;
}

/**
 * The account a Clerk session token belongs to, or undefined when the token
 * is malformed, signed by another key, from another issuer, expired or not
 * yet valid. `authorizedOrigins` limits `azp` when Clerk sets it.
 */
export async function verifyClerkSessionToken(
  token: string,
  issuer: string,
  now: number = Math.floor(Date.now() / 1000),
  authorizedOrigins: string[] = [],
): Promise<ClerkSession | undefined> {
  const parts = token.split(".");
  if (parts.length !== 3) return undefined;
  const header = decodeJSONPart(parts[0]);
  const claims = decodeJSONPart(parts[1]);
  if (!header || !claims || header.alg !== "RS256" || typeof header.kid !== "string") return undefined;

  let keys = await clerkKeys(issuer, now, false);
  let signingKey = keys.find((key) => key.kid === header.kid);
  if (!signingKey) {
    keys = await clerkKeys(issuer, now, true);
    signingKey = keys.find((key) => key.kid === header.kid);
  }
  if (!signingKey) return undefined;

  let isSignatureValid = false;
  try {
    const cryptoKey = await crypto.subtle.importKey("jwk", signingKey, { name: "RSASSA-PKCS1-v1_5", hash: "SHA-256" }, false, ["verify"]);
    isSignatureValid = await crypto.subtle.verify("RSASSA-PKCS1-v1_5", cryptoKey, base64URLDecode(parts[2]), new TextEncoder().encode(`${parts[0]}.${parts[1]}`));
  } catch {
    return undefined;
  }
  if (!isSignatureValid) return undefined;

  if (claims.iss !== issuer) return undefined;
  if (typeof claims.sub !== "string" || claims.sub.length === 0) return undefined;
  if (typeof claims.exp !== "number" || claims.exp + CLOCK_SKEW_SECONDS < now) return undefined;
  if (typeof claims.nbf === "number" && claims.nbf - CLOCK_SKEW_SECONDS > now) return undefined;
  if (authorizedOrigins.length > 0 && typeof claims.azp === "string" && !authorizedOrigins.includes(claims.azp)) return undefined;
  return { userID: claims.sub, expiresAt: claims.exp };
}

/** Comma-separated CLERK_AUTHORIZED_PARTIES as a list. */
export function authorizedParties(setting: string | undefined): string[] {
  return (setting ?? "").split(",").map((party) => party.trim()).filter(Boolean);
}

/**
 * The signed-in account of a request, undefined when sign-in is off or the
 * request carries no valid token, or a 401 to send back when sign-in is
 * required and missing.
 */
export async function signedInAccount(
  request: Request,
  env: { CLERK_ISSUER?: string; REQUIRE_SIGN_IN?: string; CLERK_AUTHORIZED_PARTIES?: string; CLERK_SECRET_KEY?: string; DOTTIE_SERVICE_KEY?: string },
): Promise<{ session?: ClerkSession; refusal?: Response }> {
  const issuer = configuredClerkIssuer(env.CLERK_ISSUER);
  if (!issuer) return {};
  if (hasServiceKey(request, env)) return { session: { userID: "service", expiresAt: Number.MAX_SAFE_INTEGER, via: "serviceKey" } };
  const token = bearerToken(request);
  let session = token ? await verifyClerkSessionToken(token, issuer, undefined, authorizedParties(env.CLERK_AUTHORIZED_PARTIES)) : undefined;
  // Gemini CLI (the Dots) can't send a header, so its key carries a helper key instead.
  const helperKey = splitPassthroughKey(request.headers.get("x-goog-api-key") ?? new URL(request.url).searchParams.get("key") ?? "").helperKey;
  if (!session && helperKey) {
    const helperAccount = await verifyHelperKey(helperKey, env.CLERK_SECRET_KEY);
    if (helperAccount) session = { ...helperAccount, via: "helperKey" };
  }
  if (!session && (env.REQUIRE_SIGN_IN ?? "").trim().toLowerCase() === "on") {
    return { refusal: jsonResponse({ error: "Sign in to Dottie to keep going.", signInRequired: true }, 401) };
  }
  return { session };
}
