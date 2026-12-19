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

import AppKit
import ClerkKit
import Combine
import Foundation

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

    private var isClerkConfigured = false
    private var tokenRefreshTask: Task<Void, Never>?
    private var authEventsTask: Task<Void, Never>?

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
            return
        }
        do {
            // Clerk keeps its own copy and only asks its server when that
            // copy is within 20 seconds of running out.
            let sessionToken = try await Clerk.shared.auth.getToken(.init(expirationBuffer: 20))
            Self.storeSessionToken(sessionToken)
        } catch {
            // Offline for a moment: the next round tries again.
            DottieLog.warning("Couldn't get a fresh sign-in token from Clerk")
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
        guard DottieAccountPlan.isSignInRequiredRefusal(statusCode: statusCode, body: body) else { return }
        Task { @MainActor in
            guard !shared.workerAsksForSignIn else { return }
            shared.workerAsksForSignIn = true
            DottieLog.warning("The Worker asks the user to sign in to Dottie")
        }
    }
}
