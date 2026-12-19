//
//  DottieAccountPlan.swift
//  leanring-buddy
//
//  The pure parts of signing in to Dottie with Clerk (the accounts plan,
//  Wasee 12 Dec: real sign-in): the publishable key a Clerk Frontend API
//  address stands for, how long a session token can still be sent, the
//  Authorization header the Worker checks, the name and line shown for the
//  account, and spotting the Worker's "sign in to keep going" answer.
//  Foundation only, so it can be unit tested. The Clerk side is
//  DottieAccount.swift; the Worker's is worker/src/clerkAuth.ts.
//

import Foundation

nonisolated enum DottieAccountPlan {
    /// Info.plist key holding Clerk's publishable key. It isn't a secret:
    /// it only names the Clerk app (its Frontend API address, encoded).
    static let publishableKeyInfoPlistKey = "ClerkPublishableKey"

    /// Seconds between topping up the session token while signed in. Clerk's
    /// session tokens live 60 seconds, so a fresh one is always in hand
    /// before the old one runs out, and no ask ever waits for Clerk.
    static let tokenRefreshIntervalSeconds: TimeInterval = 30

    /// A token this close to running out isn't sent: the Worker allows 5
    /// seconds of clock difference, and the request needs time to get there.
    static let tokenExpiryMarginSeconds: TimeInterval = 5

    /// Clerk's publishable key for a Frontend API address
    /// ("https://casual-grub-341.clerk.accounts.dev"): "pk_test_" for a
    /// development instance (on clerk.accounts.dev), else "pk_live_", then
    /// the host and a "$" in base64 without padding, the way Clerk writes it.
    static func publishableKey(fromFrontendAPIURL frontendAPIURLText: String) -> String? {
        let trimmedText = frontendAPIURLText.trimmingCharacters(in: .whitespacesAndNewlines)
        let textWithScheme = trimmedText.contains("://") ? trimmedText : "https://" + trimmedText
        guard let frontendAPIURL = URL(string: textWithScheme),
              frontendAPIURL.scheme?.lowercased() == "https",
              let host = frontendAPIURL.host?.lowercased(),
              host.contains(".") else { return nil }
        let isDevelopmentInstance = host.hasSuffix(".clerk.accounts.dev")
        let encodedHost = Data((host + "$").utf8).base64EncodedString()
            .replacingOccurrences(of: "=", with: "")
        return (isDevelopmentInstance ? "pk_test_" : "pk_live_") + encodedHost
    }

    /// The Frontend API address a publishable key stands for, or nil when
    /// the text isn't a Clerk publishable key.
    static func frontendAPIURL(fromPublishableKey publishableKey: String) -> URL? {
        let trimmedKey = publishableKey.trimmingCharacters(in: .whitespacesAndNewlines)
        let knownPrefixes = ["pk_test_", "pk_live_"]
        guard let matchingPrefix = knownPrefixes.first(where: { trimmedKey.hasPrefix($0) }) else { return nil }
        guard let decodedHostWithMarker = decodedBase64Text(String(trimmedKey.dropFirst(matchingPrefix.count))),
              decodedHostWithMarker.hasSuffix("$") else { return nil }
        let host = String(decodedHostWithMarker.dropLast())
        guard !host.isEmpty, !host.contains("/"), host.contains(".") else { return nil }
        return URL(string: "https://" + host)
    }

    /// When a session token (a JWT) runs out, read from its "exp" claim.
    /// The Mac doesn't check the signature: the Worker does.
    static func expiryDate(ofSessionToken sessionToken: String) -> Date? {
        let tokenParts = sessionToken.split(separator: ".", omittingEmptySubsequences: false)
        guard tokenParts.count == 3,
              let claimsText = decodedBase64Text(String(tokenParts[1])),
              let claimsData = claimsText.data(using: .utf8),
              let claims = try? JSONSerialization.jsonObject(with: claimsData) as? [String: Any],
              let expirySeconds = claims["exp"] as? Double else { return nil }
        return Date(timeIntervalSince1970: expirySeconds)
    }

    /// Whether a session token can still go on a request at `now`.
    static func isSessionTokenUsable(_ sessionToken: String, now: Date = Date()) -> Bool {
        guard let expiryDate = expiryDate(ofSessionToken: sessionToken) else { return false }
        return expiryDate.timeIntervalSince(now) > tokenExpiryMarginSeconds
    }

    /// The Authorization header value the Worker reads (`bearerToken` in clerkAuth.ts).
    static func authorizationHeaderValue(forSessionToken sessionToken: String) -> String {
        "Bearer " + sessionToken
    }

    /// The name shown for the account: the person's own name, else their
    /// user name, else the part of their email before the @, else the Mac's
    /// user name (signed out, or an account with none of these).
    static func displayName(
        firstName: String?,
        lastName: String?,
        username: String?,
        emailAddress: String?,
        macUserFullName: String
    ) -> String {
        let fullName = [firstName, lastName]
            .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: " ")
        if !fullName.isEmpty { return fullName }
        if let username = username?.trimmingCharacters(in: .whitespacesAndNewlines), !username.isEmpty {
            return username
        }
        if let emailAddress, let localPart = emailAddress.split(separator: "@").first, !localPart.isEmpty {
            return String(localPart)
        }
        let trimmedMacUserFullName = macUserFullName.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmedMacUserFullName.isEmpty ? "You" : trimmedMacUserFullName
    }

    /// The short line under the name in the sidebar and Settings.
    static func accountLine(isSignedIn: Bool) -> String {
        isSignedIn ? "Free plan" : "Not signed in"
    }

    /// Whether a Worker answer is its "sign in to keep going" refusal
    /// (401 with `signInRequired`, sent once REQUIRE_SIGN_IN is on).
    static func isSignInRequiredRefusal(statusCode: Int, body: Data?) -> Bool {
        guard statusCode == 401 else { return false }
        guard let body,
              let answer = try? JSONSerialization.jsonObject(with: body) as? [String: Any] else { return false }
        return answer["signInRequired"] as? Bool == true
    }

    /// Base64 or base64url text without padding, decoded as UTF-8.
    private static func decodedBase64Text(_ encodedText: String) -> String? {
        var standardBase64 = encodedText
            .replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        let missingPadding = (4 - standardBase64.count % 4) % 4
        standardBase64 += String(repeating: "=", count: missingPadding)
        guard let decodedData = Data(base64Encoded: standardBase64) else { return nil }
        return String(data: decodedData, encoding: .utf8)
    }
}
