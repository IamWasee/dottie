//
//  DottieAccount.swift
//  leanring-buddy
//
//  Signing in to Dottie (the accounts plan; Wasee picked Clerk, 4 Dec, and
//  said yes to real sign-in, 12 Dec). "Sign in" opens Clerk's own sign-in
//  page in a browser sheet (Google, email and password, whatever the Clerk
//  app turns on), and the session it makes is kept in the login Keychain by
//  Clerk's SDK. While signed in, a fresh session token is kept in hand and
//  goes on every Worker request as `Authorization: Bearer`, which the Worker
//  checks (worker/src/clerkAuth.ts). The pure parts are in DottieAccountPlan.
//
//  Sign-in is required (Wasee, 19 Dec): while nobody is signed in a window
//  that can't be closed asks for it. The account's plan (Pro, Max, Control or none)
//  comes from the Worker's GET /account; Upgrade and Manage plan open
//  Paddle's checkout and portal in the browser (worker/src/paddleBilling.ts). The
//  Dots can't send a header, so they get a helper key from the Worker that
//  rides in Gemini CLI's key (ClickyWorkerConfiguration.passthroughAPIKey).
//

import AppKit
import ClerkKit
import Combine
import Foundation
import SwiftUI

@MainActor
final class DottieAccount: ObservableObject {
    static let shared = DottieAccount()

    @Published private(set) var isSignedIn = false
    @Published private(set) var isSigningIn = false
    @Published private(set) var displayName = DottieAccountPlan.displayName(
        firstName: nil, lastName: nil, username: nil, emailAddress: nil, macUserFullName: NSFullUserName()
    )
    @Published private(set) var emailAddress: String?
    /// The last sign-in problem to show beside the button, nil when none.
    @Published private(set) var lastProblemMessage: String?
    /// The Worker answered "sign in to keep going" since the last sign-in.
    @Published private(set) var workerAsksForSignIn = false
    /// The signed-in account's plan and billing, from the Worker; nil until read.
    @Published private(set) var accountSummary: DottieAccountPlan.AccountSummary?
    /// Waiting for the checkout or portal page.
    @Published private(set) var isOpeningBilling = false
    /// A checkout or portal page was opened in the browser since launch.
    private(set) var hasOpenedCheckout = false
    /// The last time the Worker said no because of the plan, in its own words.
    @Published private(set) var planRefusalMessage: String?

    var plan: DottieAccountPlan.AccountPlanName { accountSummary?.plan ?? .free }

    private var signInRequiredWindow: NSWindow?
    private var lastAccountSummaryReadDate: Date?
    private var appActivationObserver: NSObjectProtocol?
    /// The plan is read again this often while Dottie runs (and when she comes to the front, after paying in the browser).
    private static let accountSummaryRefreshIntervalSeconds: TimeInterval = 10 * 60

    private var isClerkConfigured = false
    private var tokenRefreshTask: Task<Void, Never>?
    private var authEventsTask: Task<Void, Never>?
    /// The renewal under way after a refused request; requests refused at the same time share it.
    private var tokenRenewalTask: Task<String?, Never>?
    /// The user is waiting on the refused request, so a renewal gets this long.
    nonisolated private static let tokenRenewalTimeoutSeconds: TimeInterval = 4

    /// Whether this copy has a Clerk app to sign in to (the publishable key in Info.plist).
    var canSignIn: Bool { Self.publishableKey != nil }

    private static var publishableKey: String? {
        AppBundleConfiguration.stringValue(forKey: DottieAccountPlan.publishableKeyInfoPlistKey)
    }

    // MARK: The token every Worker request carries

    /// Read by ClickyWorkerConfiguration.applyAuthenticationHeaders from any
    /// thread, so it lives behind a lock rather than on the main actor.
    nonisolated private static let sessionTokenLock = NSLock()
    nonisolated(unsafe) private static var latestSessionToken: String?

    /// A session token that can still go on a request, else nil.
    nonisolated static var usableSessionToken: String? {
        sessionTokenLock.lock()
        let sessionToken = latestSessionToken
        sessionTokenLock.unlock()
        guard let sessionToken, DottieAccountPlan.isSessionTokenUsable(sessionToken) else { return nil }
        return sessionToken
    }

    nonisolated private static func storeSessionToken(_ sessionToken: String?) {
        sessionTokenLock.lock()
        latestSessionToken = sessionToken
        sessionTokenLock.unlock()
    }

    /// A token to send a refused request again with (DottieSignInRetry): the
    /// one in hand if it was topped up meanwhile, else a new one from Clerk.
    /// Nil when nobody is signed in or Clerk didn't give one in time.
    func sessionToken(afterRefusalOf refusedToken: String?) async -> String? {
        if let sessionTokenInHand = Self.usableSessionToken, sessionTokenInHand != refusedToken {
            return sessionTokenInHand
        }
        guard isClerkConfigured, Clerk.shared.session?.status == .active else { return nil }
        if let tokenRenewalTask { return await tokenRenewalTask.value }
        let newTokenRenewalTask = Task { await Self.renewedSessionToken() }
        tokenRenewalTask = newTokenRenewalTask
        let renewedToken = await newTokenRenewalTask.value
        tokenRenewalTask = nil
        return renewedToken
    }

    private static func renewedSessionToken() async -> String? {
        do {
            let renewedToken = try await withThrowingTaskGroup(of: String?.self) { renewalGroup in
                renewalGroup.addTask { @MainActor in
                    // Past Clerk's own copy: the Worker just refused that one.
                    try await Clerk.shared.auth.getToken(.init(skipCache: true))
                }
                renewalGroup.addTask {
                    try await Task.sleep(nanoseconds: UInt64(tokenRenewalTimeoutSeconds * 1_000_000_000))
                    throw URLError(.timedOut)
                }
                defer { renewalGroup.cancelAll() }
                return try await renewalGroup.next() ?? nil
            }
            // Signed out while waiting: the token is no longer theirs to use.
            guard let renewedToken, Clerk.shared.session?.status == .active else { return nil }
            storeSessionToken(renewedToken)
            return renewedToken
        } catch {
            DottieLog.warning("Couldn't renew the sign-in after the Worker refused a request")
            return nil
        }
    }

    // MARK: The Dots' helper key

    nonisolated private static let helperKeyLock = NSLock()
    nonisolated(unsafe) private static var latestHelperKey: String?
    nonisolated(unsafe) private static var latestHelperKeyExpiryDate: Date?

    /// What goes after the install id in Gemini CLI's key: the helper key
    /// while it still works, else "".
    nonisolated static var passthroughKeyHelperKeySuffix: String {
        helperKeyLock.lock()
        defer { helperKeyLock.unlock() }
        guard let latestHelperKeyExpiryDate, latestHelperKeyExpiryDate > Date() else { return "" }
        return DottieAccountPlan.passthroughKeyHelperKeySuffix(helperKey: latestHelperKey)
    }

    nonisolated private static func storeHelperKey(_ helperKey: String?, expiryDate: Date?) {
        helperKeyLock.lock()
        latestHelperKey = helperKey
        latestHelperKeyExpiryDate = expiryDate
        helperKeyLock.unlock()
    }

    nonisolated private static var helperKeyExpiryDate: Date? {
        helperKeyLock.lock()
        defer { helperKeyLock.unlock() }
        return latestHelperKeyExpiryDate
    }

    /// Gets a new helper key before a Dot's turn when the one in hand has
    /// less than an hour left. Signed out, the Dot goes without one and the
    /// Worker asks for sign-in.
    func refreshHelperKeyIfNeeded() async {
        guard isSignedIn, DottieAccountPlan.helperKeyNeedsRefresh(expiresAt: Self.helperKeyExpiryDate) else { return }
        guard let (answerData, statusCode) = await sendWorkerRequest(route: "/account/helper-key", method: "POST"),
              statusCode == 200,
              let (helperKey, expiryDate) = DottieAccountPlan.helperKey(fromAnswer: answerData) else {
            DottieLog.warning("Couldn't get a helper key for the Dots")
            return
        }
        Self.storeHelperKey(helperKey, expiryDate: expiryDate)
    }

    // MARK: Starting

    /// Sets up Clerk once at launch and picks up a session kept from before.
    func start() {
        guard !isClerkConfigured, let publishableKey = Self.publishableKey else { return }
        isClerkConfigured = true
        Clerk.configure(
            publishableKey: publishableKey,
            options: Clerk.Options(
                // Nothing about Dottie's users goes to Clerk's telemetry.
                telemetryEnabled: false,
                // Dottie has her own Update Dottie window (DottieMinimumVersionGate).
                updateRequiredViewEnabled: false
            )
        )
        authEventsTask = Task { [weak self] in
            for await authEvent in Clerk.shared.auth.events {
                if case .sessionChanged = authEvent {
                    await self?.refreshFromClerk()
                }
            }
        }
        // Back from paying in the browser: read the plan again.
        appActivationObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in await self?.refreshAccountSummary() }
        }
        tokenRefreshTask = Task { [weak self] in
            while !Task.isCancelled {
                await self?.refreshFromClerk()
                try? await Task.sleep(nanoseconds: UInt64(DottieAccountPlan.tokenRefreshIntervalSeconds * 1_000_000_000))
            }
        }
    }

    /// Reads who is signed in and tops up the session token.
    private func refreshFromClerk() async {
        guard isClerkConfigured else { return }
        let currentUser = Clerk.shared.user
        let hasActiveSession = Clerk.shared.session?.status == .active
        isSignedIn = hasActiveSession
        emailAddress = currentUser?.primaryEmailAddress?.emailAddress
        displayName = DottieAccountPlan.displayName(
            firstName: currentUser?.firstName,
            lastName: currentUser?.lastName,
            username: currentUser?.username,
            emailAddress: emailAddress,
            macUserFullName: NSFullUserName()
        )
        guard hasActiveSession else {
            Self.storeSessionToken(nil)
            Self.storeHelperKey(nil, expiryDate: nil)
            accountSummary = nil
            lastAccountSummaryReadDate = nil
            updateSignInRequiredWindow()
            return
        }
        do {
            // Clerk keeps its own copy and only asks its server when that
            // copy wouldn't last until the next top-up.
            let sessionToken = try await Clerk.shared.auth.getToken(.init(expirationBuffer: DottieAccountPlan.tokenRenewalBufferSeconds))
            Self.storeSessionToken(sessionToken)
        } catch {
            // Offline for a moment: the next round tries again.
            DottieLog.warning("Couldn't get a fresh sign-in token from Clerk")
        }
        updateSignInRequiredWindow()
        let isAccountSummaryStale = lastAccountSummaryReadDate.map {
            Date().timeIntervalSince($0) > Self.accountSummaryRefreshIntervalSeconds
        } ?? true
        if isAccountSummaryStale {
            await refreshAccountSummary()
        }
    }

    // MARK: The plan

    /// Reads the plan and billing from the Worker (GET /account).
    func refreshAccountSummary() async {
        guard isSignedIn, Self.usableSessionToken != nil else { return }
        guard let (answerData, statusCode) = await sendWorkerRequest(route: "/account", method: "GET"),
              statusCode == 200,
              let summary = DottieAccountPlan.accountSummary(fromAnswer: answerData) else { return }
        lastAccountSummaryReadDate = Date()
        if summary.plan != accountSummary?.plan {
            DottieLog.notice("The account's plan is \(summary.plan.displayName)")
            planRefusalMessage = nil
        }
        accountSummary = summary
        DottieAdminMode.shared.lockUnlessOwner(isOwner: summary.isOwner)
    }

    /// Dottie's owner is signed in, so dollars, tokens and the daily cost
    /// report show. False until the Worker has said so.
    var isOwner: Bool { isSignedIn && accountSummary?.isOwner == true }

    // MARK: What the plan counts (Wasee, 19 Dec)

    /// The month's use and limit of one kind from the last summary.
    private func useAndLimit(of kind: DottieFeatureUse.Kind) -> (used: Double, limit: Double?) {
        (accountSummary?.used[kind.rawValue] ?? 0, accountSummary?.limits[kind.rawValue])
    }

    /// Called as a voice ask, screen job, guide or coding build starts: the
    /// words to tell the user when the month's are used up (nothing runs),
    /// or nil after marking the start so the Worker counts it once.
    func startFeatureUse(_ kind: DottieFeatureUse.Kind) -> String? {
        if let budgetRefusal = DottieFeatureUse.budgetRefusalMessage(used: budgetUsed, limit: budgetLimit, planName: plan.nameToPeople) {
            DottieLog.notice("The plan's budget is used up this month")
            return budgetRefusal
        }
        let (used, limit) = useAndLimit(of: kind)
        if let refusal = DottieFeatureUse.refusalMessage(kind: kind, used: used, limit: limit, planName: plan.nameToPeople) {
            DottieLog.notice("The plan's \(public: kind.rawValue) are used up this month")
            return refusal
        }
        DottieFeatureUse.markStart(kind)
        accountSummary?.used[kind.rawValue] = used + 1
        return nil
    }

    private var budgetUsed: Double { accountSummary?.used[DottieFeatureUse.budgetName] ?? 0 }
    private var budgetLimit: Double? { accountSummary?.limits[DottieFeatureUse.budgetName] }

    /// How full the month's bar is, 0 to 100 (nil: no budget, as on the owner's account).
    var budgetPercent: Int? { DottieFeatureUse.budgetPercent(used: budgetUsed, limit: budgetLimit) }

    /// Meeting minutes used and the plan's minutes (nil: no limit).
    var meetingMinutesUseAndLimit: (used: Double, limit: Double?) { useAndLimit(of: .meetingMinutes) }

    /// The plan's picture limit (nil: no limit).
    var pictureLimit: Double? { useAndLimit(of: .pictures).limit }

    /// Minutes of meeting notes left this month (nil: no limit).
    var meetingMinutesLeft: Double? {
        let (used, limit) = useAndLimit(of: .meetingMinutes)
        return DottieFeatureUse.meetingMinutesLeft(used: used, limit: limit)
    }

    /// Words for a meeting that can't start because the month's hour is used.
    var meetingRefusalMessage: String? {
        let (used, limit) = useAndLimit(of: .meetingMinutes)
        return DottieFeatureUse.refusalMessage(kind: .meetingMinutes, used: used, limit: limit, planName: plan.nameToPeople)
    }

    /// Reports a finished meeting's minutes with its notes request.
    func reportMeetingMinutes(_ minutes: Int) {
        DottieFeatureUse.markStart(.meetingMinutes, amount: minutes)
        accountSummary?.used[DottieFeatureUse.Kind.meetingMinutes.rawValue] = useAndLimit(of: .meetingMinutes).used + Double(minutes)
    }

    /// Words for a picture that won't fit the plan's library, or nil.
    func pictureRefusalMessage(picturesKept: Int) -> String? {
        DottieFeatureUse.refusalMessage(kind: .pictures, used: Double(picturesKept), limit: useAndLimit(of: .pictures).limit, planName: plan.nameToPeople)
    }

    /// Opens the checkout for a plan in the browser (or Paddle's portal for
    /// someone who already pays).
    func openCheckout(for upgradePlan: DottieAccountPlan.AccountPlanName, isYearly: Bool) {
        openPaymentPage(
            route: "/billing/checkout",
            body: DottieAccountPlan.checkoutRequestBody(plan: upgradePlan, isYearly: isYearly)
        )
    }

    /// Opens Paddle's page to change plan, card or cancel.
    func openBillingPortal() {
        openPaymentPage(route: "/billing/portal", body: nil)
    }

    private func openPaymentPage(route: String, body: [String: String]?) {
        guard !isOpeningBilling else { return }
        isOpeningBilling = true
        lastProblemMessage = nil
        Task {
            defer { isOpeningBilling = false }
            guard let (answerData, statusCode) = await sendWorkerRequest(route: route, method: "POST", jsonBody: body) else {
                lastProblemMessage = "Couldn't reach Dottie's server. Try again."
                return
            }
            let workerHost = ClickyWorkerConfiguration.url(forRoute: "/").host
            guard statusCode == 200, let paymentPageURL = DottieAccountPlan.paymentPageURL(fromAnswer: answerData, workerHost: workerHost) else {
                let answer = try? JSONSerialization.jsonObject(with: answerData) as? [String: Any]
                lastProblemMessage = answer?["error"] as? String ?? "Payments didn't open. Try again."
                DottieLog.warning("The payment page didn't open")
                return
            }
            hasOpenedCheckout = true
            NSWorkspace.shared.open(paymentPageURL)
        }
    }

    /// One request to the Worker with the usual headers; nil when it couldn't be sent.
    private func sendWorkerRequest(route: String, method: String, jsonBody: [String: String]? = nil) async -> (Data, Int)? {
        var request = URLRequest(url: ClickyWorkerConfiguration.url(forRoute: route))
        request.httpMethod = method
        request.timeoutInterval = 20
        ClickyWorkerConfiguration.applyAuthenticationHeaders(to: &request)
        if let jsonBody {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try? JSONSerialization.data(withJSONObject: jsonBody)
        }
        do {
            let (answerData, response) = try await DottieSignInRetry.data(for: request)
            let statusCode = (response as? HTTPURLResponse)?.statusCode ?? 0
            Self.noteWorkerAnswer(statusCode: statusCode, body: answerData)
            return (answerData, statusCode)
        } catch {
            DottieLog.warning("A request about the account didn't reach the Worker")
            return nil
        }
    }

    // MARK: Signing in and out

    /// Opens Clerk's sign-in page in a browser sheet; the session it makes
    /// is picked up straight away.
    func signIn() {
        guard isClerkConfigured, !isSigningIn else { return }
        isSigningIn = true
        lastProblemMessage = nil
        Task {
            defer { isSigningIn = false }
            do {
                try await Clerk.shared.auth.startHostedAuth()
                workerAsksForSignIn = false
                DottieLog.notice("Signed in to Dottie")
            } catch is CancellationError {
                // The user closed the sign-in sheet.
            } catch {
                lastProblemMessage = "Sign-in didn't finish. Try again."
                DottieLog.warning("Sign-in to Dottie didn't finish")
            }
            await refreshFromClerk()
        }
    }

    func signOut() {
        guard isClerkConfigured else { return }
        Task {
            do {
                try await Clerk.shared.auth.signOut()
                DottieLog.notice("Signed out of Dottie")
            } catch {
                lastProblemMessage = "Couldn't sign out. Try again."
                DottieLog.warning("Signing out of Dottie failed")
            }
            await refreshFromClerk()
        }
    }

    // MARK: The Worker asking for sign-in

    /// Called with Worker answers on the busiest paths (beside the version
    /// gate's check). Only the "sign in to keep going" 401 does anything.
    nonisolated static func noteWorkerAnswer(statusCode: Int, body: Data?) {
        if let planRefusalMessage = DottieAccountPlan.planRefusalMessage(statusCode: statusCode, body: body) {
            Task { @MainActor in
                shared.planRefusalMessage = planRefusalMessage
                DottieLog.notice("The Worker said no because of the plan")
            }
            return
        }
        guard DottieAccountPlan.isSignInRequiredRefusal(statusCode: statusCode, body: body) else { return }
        Task { @MainActor in
            guard !shared.workerAsksForSignIn else { return }
            shared.workerAsksForSignIn = true
            DottieLog.warning("The Worker asks the user to sign in to Dottie")
            shared.updateSignInRequiredWindow()
        }
    }

    // MARK: The window that asks for sign-in

    /// Shows the sign-in window while nobody is signed in (once Clerk has
    /// loaded, so a kept session isn't mistaken for none), and closes it
    /// once someone is.
    private func updateSignInRequiredWindow() {
        let showsWindow = DottieAccountPlan.showsSignInRequiredWindow(
            canSignIn: canSignIn,
            isClerkLoaded: isClerkConfigured && Clerk.shared.isLoaded,
            isSignedIn: isSignedIn,
            workerAsksForSignIn: workerAsksForSignIn
        )
        guard showsWindow else {
            if isSignedIn { workerAsksForSignIn = false }
            signInRequiredWindow?.orderOut(nil)
            signInRequiredWindow = nil
            return
        }
        // The Update Dottie window comes first: an old copy can't sign in anyway.
        guard DottieMinimumVersionGate.shared.requiredVersion == nil, signInRequiredWindow == nil else { return }
        NotificationCenter.default.post(name: .clickyDismissPanel, object: nil)
        // Titled but with no close button: Dottie does nothing until someone signs in.
        let window = NSWindow(
            contentRect: CGRect(x: 0, y: 0, width: 400, height: 300),
            styleMask: [.titled, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isMovableByWindowBackground = true
        window.isReleasedWhenClosed = false
        window.title = "Sign in to Dottie"
        window.contentView = NSHostingView(rootView: DottieSignInRequiredView(account: self).fontDesign(.rounded))
        window.center()
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        signInRequiredWindow = window
        DottieLog.notice("Showed the Sign in to Dottie window")
    }
}

/// The sign-in window's page: Dottie's face, Sign in and Quit.
private struct DottieSignInRequiredView: View {
    @ObservedObject var account: DottieAccount

    var body: some View {
        VStack(spacing: 16) {
            DottieEyesBadge(size: 64, cornerRadius: 18)
            Text("Sign in to Dottie")
                .dottieTextStyle(.title3)
                .foregroundColor(DS.Colors.textPrimary)
            if let lastProblemMessage = account.lastProblemMessage {
                Text(lastProblemMessage)
                    .dottieTextStyle(.caption)
                    .foregroundColor(DS.Colors.textSecondary)
                    .multilineTextAlignment(.center)
            }
            DottieKitButton(title: account.isSigningIn ? "Signing in…" : "Sign in", kind: .primary) {
                account.signIn()
            }
            .disabled(account.isSigningIn)
            DottieKitButton(title: "Quit Dottie", kind: .plain) { NSApp.terminate(nil) }
        }
        .padding(28)
        .frame(width: 400)
    }
}
