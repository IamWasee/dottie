/**
 * The minimum version gate (security review, Wasee 12 Dec): the Worker
 * holds the oldest copy of Dottie it still answers (MINIMUM_APP_VERSION in
 * wrangler.toml). Every copy sends its version, as the x-dottie-app-version
 * header or, from Gemini CLI, after the install id in its key
 * ("secret:install-id:v1.0.92"). A copy that is older, or sends no version
 * at all (every copy from before the gate), gets 426 with the version it
 * needs, and the app shows its blocking "Update Dottie" screen.
 *
 * This makes people update; it isn't a lock. Anyone can send any version,
 * and the shared secret (soon sign-in) is what keeps strangers out.
 * Copies built in Xcode send "development" and are always answered.
 */
import { jsonResponse } from "./http";

export const APP_VERSION_HEADER = "x-dottie-app-version";
export const DEVELOPMENT_APP_VERSION = "development";

const RELEASE_VERSION_PATTERN = /^\d+(?:\.\d+){0,3}$/;
const KEY_VERSION_SUFFIX_PATTERN = /:v(\d+(?:\.\d+){0,3}|development)$/;

/** The version after the install id in Gemini CLI's key, if there is one. */
export function versionInPassthroughKey(sentKey: string): string | undefined {
  return sentKey.match(KEY_VERSION_SUFFIX_PATTERN)?.[1];
}

/** The key without its version suffix, as it was before the gate. */
export function passthroughKeyWithoutVersion(sentKey: string): string {
  return sentKey.replace(KEY_VERSION_SUFFIX_PATTERN, "");
}

/** -1, 0 or 1, comparing "1.0.92" with "1.0.100" part by part as numbers. */
export function compareVersions(first: string, second: string): number {
  const firstParts = first.split(".").map((part) => Number.parseInt(part, 10) || 0);
  const secondParts = second.split(".").map((part) => Number.parseInt(part, 10) || 0);
  for (let index = 0; index < Math.max(firstParts.length, secondParts.length); index += 1) {
    const difference = (firstParts[index] ?? 0) - (secondParts[index] ?? 0);
    if (difference !== 0) return difference > 0 ? 1 : -1;
  }
  return 0;
}

/** The configured minimum, or undefined when the gate is off (empty or not a version). */
export function configuredMinimumVersion(minimumAppVersionSetting: string | undefined): string | undefined {
  const trimmedSetting = (minimumAppVersionSetting ?? "").trim();
  return RELEASE_VERSION_PATTERN.test(trimmedSetting) ? trimmedSetting : undefined;
}

/** Whether a copy that sent this version (or none) must update first. */
export function mustUpdate(sentVersion: string | undefined, minimumVersion: string | undefined): boolean {
  if (!minimumVersion) return false;
  const trimmedVersion = (sentVersion ?? "").trim();
  if (trimmedVersion === DEVELOPMENT_APP_VERSION) return false;
  if (!RELEASE_VERSION_PATTERN.test(trimmedVersion)) return true;
  return compareVersions(trimmedVersion, minimumVersion) < 0;
}

/** The version a request says it comes from: its header, else the end of Gemini CLI's key. */
export function sentAppVersion(request: Request, url: URL): string | undefined {
  const headerVersion = request.headers.get(APP_VERSION_HEADER);
  if (headerVersion) return headerVersion;
  return versionInPassthroughKey(request.headers.get("x-goog-api-key") ?? url.searchParams.get("key") ?? "");
}

/** The 426 answer for a copy that is too old, or undefined when it may go on. */
export function updateRequiredRefusal(request: Request, url: URL, minimumAppVersionSetting: string | undefined): Response | undefined {
  const minimumVersion = configuredMinimumVersion(minimumAppVersionSetting);
  if (!mustUpdate(sentAppVersion(request, url), minimumVersion)) return undefined;
  return jsonResponse(
    {
      error: `This copy of Dottie is too old. Update to ${minimumVersion} or newer in Settings → Updates.`,
      updateRequired: true,
      minimumAppVersion: minimumVersion,
    },
    426,
  );
}
