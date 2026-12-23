//
//  DottieAccountPlan.swift
//  leanring-buddy
//
//  The pure parts of signing in to Dottie with Clerk (the accounts plan,
//  Wasee 12 Dec: real sign-in): the publishable key a Clerk Frontend API
//  address stands for, how long a session token can still be sent, the
//  Authorization header the Worker checks, the name and line shown for the
//  account, spotting the Worker's "sign in to keep going" answer, the
//  plan (Pro, Max, Control or none), paying with Paddle and the Dots' helper keys.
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

    /// A top-up asks Clerk for a new token when the kept one has less than
    /// this left. It has to outlast the wait until the next top-up: at 20
    /// seconds, a token with 25 left was kept and ran out before the next
    /// one, so for a few seconds of every minute asks went out with no
    /// sign-in and the Worker refused them (Wasee's log, 23 Dec).
    static let tokenRenewalBufferSeconds: TimeInterval = tokenRefreshIntervalSeconds + tokenExpiryMarginSeconds + 5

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
    static func accountLine(isSignedIn: Bool, plan: AccountPlanName = .free) -> String {
        guard isSignedIn else { return "Not signed in" }
        return plan.nameToPeople.map { $0 + " plan" } ?? plan.displayName
    }

    // MARK: Plans (worker/src/accounts.ts)

    /// The plans the Worker knows ("free", "pro", "max", "control"). Free
    /// isn't a plan to people (Wasee, 23 Dec: never mention it), so an
    /// account without a paid one shows "No plan".
    enum AccountPlanName: String, CaseIterable {
        case free
        case pro
        case max
        case control

        /// The plans for sale, in the order they're shown.
        static let plansForSale: [AccountPlanName] = [.pro, .max, .control]

        /// The plan's name in a sentence, nil without a paid plan.
        var nameToPeople: String? { self == .free ? nil : displayName }

        var displayName: String {
            switch self {
            case .free: return "No plan"
            case .pro: return "Pro"
            case .max: return "Max"
            case .control: return "Control"
            }
        }

        /// US dollars a month, paid monthly (Wasee: $20, $100, and $494 on 23 Dec).
        var dollarsPerMonth: Int {
            switch self {
            case .free: return 0
            case .pro: return 20
            case .max: return 100
            case .control: return 494
            }
        }

        /// US dollars a year, paid yearly: two months less than twelve.
        var dollarsPerYear: Int { dollarsPerMonth * 10 }

        /// How much use the plan gives, measured in Pro's (the Worker's
        /// budgets in wrangler.toml are 13, 65 and 325).
        var useComparedToPro: String {
            switch self {
            case .free: return ""
            case .pro: return "Everyday use, all month"
            case .max: return "5\u{00D7} the use of Pro"
            case .control: return "25\u{00D7} the use of Pro"
            }
        }
    }

    /// What `GET /account` says about the signed-in account.
    struct AccountSummary: Equatable {
        var plan: AccountPlanName
        /// The person pays through Paddle, so Manage plan opens Paddle's customer portal.
        var canManageBilling: Bool
        /// The Worker has Paddle set up, so Upgrade can open a checkout.
        var paymentsReady: Bool
        /// When the paid period ends or renews, nil without a paid plan.
        var periodEndDate: Date?
        /// This month's use by name ("screen_jobs": 12).
        var used: [String: Double] = [:]
        /// The plan's limits by name; a name left out has no limit.
        var limits: [String: Double] = [:]
        /// The account is Dottie's owner's (the Worker checks its verified
        /// email). Only the owner sees what Dottie spent (Wasee, 23 Dec).
        var isOwner = false
    }

    /// Reads `GET /account`'s answer, nil when it isn't one.
    static func accountSummary(fromAnswer answerData: Data) -> AccountSummary? {
        guard let answer = try? JSONSerialization.jsonObject(with: answerData) as? [String: Any],
              let planText = answer["plan"] as? String,
              let plan = AccountPlanName(rawValue: planText) else { return nil }
        let subscription = answer["subscription"] as? [String: Any]
        let periodEndSeconds = subscription?["periodEnd"] as? Double
        return AccountSummary(
            plan: plan,
            canManageBilling: answer["canManageBilling"] as? Bool == true,
            paymentsReady: answer["paymentsReady"] as? Bool == true,
            periodEndDate: periodEndSeconds.map { Date(timeIntervalSince1970: $0) },
            used: numbers(in: answer["used"]),
            limits: numbers(in: answer["limits"]),
            isOwner: answer["unlimitedAccount"] as? Bool == true
        )
    }

    /// The numbers in a JSON object; null (no limit) and anything else left out.
    private static func numbers(in value: Any?) -> [String: Double] {
        guard let object = value as? [String: Any] else { return [:] }
        return object.compactMapValues { ($0 as? NSNumber).flatMap { CFGetTypeID($0) == CFBooleanGetTypeID() ? nil : $0.doubleValue } }
    }

    /// The plans someone on `currentPlan` can move up to.
    static func upgradeChoices(from currentPlan: AccountPlanName) -> [AccountPlanName] {
        switch currentPlan {
        case .free: return AccountPlanName.plansForSale
        case .pro: return [.max, .control]
        case .max: return [.control]
        case .control: return []
        }
    }

    /// "$20 a month" or "$200 a year".
    static func priceText(for plan: AccountPlanName, isYearly: Bool) -> String {
        let dollars = isYearly ? plan.dollarsPerYear : plan.dollarsPerMonth
        let dollarsText = dollars.formatted(.number.locale(Locale(identifier: "en_US")))
        return "$\(dollarsText) a \(isYearly ? "year" : "month")"
    }

    /// The body of `POST /billing/checkout`.
    static func checkoutRequestBody(plan: AccountPlanName, isYearly: Bool) -> [String: String] {
        ["plan": plan.rawValue, "period": isYearly ? "yearly" : "monthly"]
    }

    /// The payment page in an answer from /billing/checkout or /billing/portal,
    /// only when it is an https page of Dottie's own Worker (its /billing/pay
    /// page, which opens Paddle's checkout) or of Paddle itself (the customer
    /// portal), so a wrong answer can't open any other site.
    static func paymentPageURL(fromAnswer answerData: Data, workerHost: String?) -> URL? {
        guard let answer = try? JSONSerialization.jsonObject(with: answerData) as? [String: Any],
              let urlText = answer["url"] as? String,
              let pageURL = URL(string: urlText),
              pageURL.scheme == "https",
              let host = pageURL.host?.lowercased() else { return nil }
        let isPaddlePage = host == "paddle.com" || host.hasSuffix(".paddle.com")
        let isWorkerPayPage = host == workerHost?.lowercased() && pageURL.path == "/billing/pay"
        return isPaddlePage || isWorkerPayPage ? pageURL : nil
    }

    /// The Worker's words when it says no to an ask because of the plan:
    /// 403 `upgradeRequired` (no helpers without a paid plan) or 429 `planLimitReached`
    /// (the month is used up). Nil for any other answer.
    static func planRefusalMessage(statusCode: Int, body: Data?) -> String? {
        guard statusCode == 403 || statusCode == 429,
              let body,
              let answer = try? JSONSerialization.jsonObject(with: body) as? [String: Any],
              answer["upgradeRequired"] as? Bool == true || answer["planLimitReached"] as? Bool == true else { return nil }
        return answer["error"] as? String ?? "That needs a bigger plan."
    }

    // MARK: Helper keys (the Dots can't send a header)

    /// A helper key with less than this left is replaced before a Dot's turn.
    static let helperKeyRefreshMarginSeconds: TimeInterval = 60 * 60

    /// Whether a new helper key is needed before a Dot's next turn.
    static func helperKeyNeedsRefresh(expiresAt: Date?, now: Date = Date()) -> Bool {
        guard let expiresAt else { return true }
        return expiresAt.timeIntervalSince(now) < helperKeyRefreshMarginSeconds
    }

    /// What goes after the install id in Gemini CLI's key (":hk=dhk1.…"), or
    /// "" when there is no key or it has characters the Worker won't read.
    static func passthroughKeyHelperKeySuffix(helperKey: String?) -> String {
        guard let helperKey, !helperKey.isEmpty, helperKey.count <= 400,
              helperKey.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || "._-".contains($0)) }) else { return "" }
        return ":hk=" + helperKey
    }

    /// Reads `POST /account/helper-key`'s answer.
    static func helperKey(fromAnswer answerData: Data) -> (helperKey: String, expiresAt: Date)? {
        guard let answer = try? JSONSerialization.jsonObject(with: answerData) as? [String: Any],
              let helperKey = answer["helperKey"] as? String,
              let expirySeconds = answer["expiresAt"] as? Double,
              !passthroughKeyHelperKeySuffix(helperKey: helperKey).isEmpty else { return nil }
        return (helperKey, Date(timeIntervalSince1970: expirySeconds))
    }

    /// Whether the window that asks the person to sign in shows: only once
    /// Clerk has loaded (so a kept session isn't mistaken for none) and
    /// nobody is signed in, or the Worker said so.
    static func showsSignInRequiredWindow(canSignIn: Bool, isClerkLoaded: Bool, isSignedIn: Bool, workerAsksForSignIn: Bool) -> Bool {
        guard canSignIn, !isSignedIn else { return false }
        return isClerkLoaded || workerAsksForSignIn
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
