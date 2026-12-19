//
//  AccountSignInTests.swift
//  leanring-buddyTests
//
//  Signing in to Dottie's pure parts (DottieAccountPlan): the publishable
//  key for a Clerk app, when a session token can still be sent, the header
//  the Worker reads, the name shown for the account and spotting the
//  Worker's "sign in to keep going" answer. The Worker's side is tested in
//  worker/test/clerkAuth.test.ts.
//

import Foundation
import Testing
@testable import Dottie

struct AccountSignInTests {
    /// A session token shaped like Clerk's (the Mac never checks its signature).
    private static func sessionToken(expiringAt expiryDate: Date) -> String {
        func base64URL(_ text: String) -> String {
            Data(text.utf8).base64EncodedString()
                .replacingOccurrences(of: "+", with: "-")
                .replacingOccurrences(of: "/", with: "_")
                .replacingOccurrences(of: "=", with: "")
        }
        let header = base64URL(#"{"alg":"RS256","kid":"ins_test","typ":"JWT"}"#)
        let claims = base64URL(#"{"sub":"user_123","iss":"https://casual-grub-341.clerk.accounts.dev","exp":\#(Int(expiryDate.timeIntervalSince1970))}"#)
        return "\(header).\(claims).signature"
    }

    // MARK: - The Clerk app's publishable key

    @Test func aDevelopmentFrontendAPIGivesATestKey() {
        let publishableKey = DottieAccountPlan.publishableKey(fromFrontendAPIURL: "https://casual-grub-341.clerk.accounts.dev")
        #expect(publishableKey == "pk_test_Y2FzdWFsLWdydWItMzQxLmNsZXJrLmFjY291bnRzLmRldiQ")
    }

    @Test func aProductionFrontendAPIGivesALiveKey() {
        let publishableKey = DottieAccountPlan.publishableKey(fromFrontendAPIURL: "clerk.dottie.app")
        #expect(publishableKey?.hasPrefix("pk_live_") == true)
        #expect(DottieAccountPlan.frontendAPIURL(fromPublishableKey: publishableKey ?? "")?.absoluteString == "https://clerk.dottie.app")
    }

    @Test func notAnAddressGivesNoKey() {
        #expect(DottieAccountPlan.publishableKey(fromFrontendAPIURL: "") == nil)
        #expect(DottieAccountPlan.publishableKey(fromFrontendAPIURL: "http://casual-grub-341.clerk.accounts.dev") == nil)
        #expect(DottieAccountPlan.publishableKey(fromFrontendAPIURL: "localhost") == nil)
    }

    @Test func theKeyInTheAppPointsAtWaseesClerkApp() {
        // The same key is in Info.plist (ClerkPublishableKey).
        let frontendAPIURL = DottieAccountPlan.frontendAPIURL(fromPublishableKey: "pk_test_Y2FzdWFsLWdydWItMzQxLmNsZXJrLmFjY291bnRzLmRldiQ")
        #expect(frontendAPIURL?.absoluteString == "https://casual-grub-341.clerk.accounts.dev")
    }

    @Test func somethingElseIsNotAPublishableKey() {
        #expect(DottieAccountPlan.frontendAPIURL(fromPublishableKey: "sk_test_abc") == nil)
        #expect(DottieAccountPlan.frontendAPIURL(fromPublishableKey: "pk_test_!!!") == nil)
        // Decodes, but without Clerk's "$" marker.
        #expect(DottieAccountPlan.frontendAPIURL(fromPublishableKey: "pk_test_ZXhhbXBsZS5jb20") == nil)
    }

    // MARK: - The session token

    @Test func aFreshTokenIsSent() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let sessionToken = Self.sessionToken(expiringAt: now.addingTimeInterval(60))
        #expect(DottieAccountPlan.expiryDate(ofSessionToken: sessionToken) == now.addingTimeInterval(60))
        #expect(DottieAccountPlan.isSessionTokenUsable(sessionToken, now: now))
    }

    @Test func aTokenAboutToRunOutIsNotSent() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        #expect(!DottieAccountPlan.isSessionTokenUsable(Self.sessionToken(expiringAt: now.addingTimeInterval(4)), now: now))
        #expect(!DottieAccountPlan.isSessionTokenUsable(Self.sessionToken(expiringAt: now.addingTimeInterval(-30)), now: now))
    }

    @Test func aBrokenTokenIsNotSent() {
        #expect(!DottieAccountPlan.isSessionTokenUsable("not-a-token"))
        #expect(!DottieAccountPlan.isSessionTokenUsable("a.b.c"))
        #expect(DottieAccountPlan.expiryDate(ofSessionToken: "") == nil)
    }

    @Test func theTokenGoesInABearerHeader() {
        #expect(DottieAccountPlan.authorizationHeaderValue(forSessionToken: "abc") == "Bearer abc")
    }

    @Test func nobodySignedInSendsNoToken() {
        // The test host never starts Clerk, so no request carries a token.
        var request = URLRequest(url: URL(string: "https://example.com/chat")!)
        ClickyWorkerConfiguration.applyAuthenticationHeaders(to: &request)
        #expect(request.value(forHTTPHeaderField: "Authorization") == nil)
    }

    @Test func refreshingKeepsATokenInHandBeforeItRunsOut() {
        // Clerk's tokens live 60 s; a refresh every 30 s keeps one usable.
        #expect(DottieAccountPlan.tokenRefreshIntervalSeconds + DottieAccountPlan.tokenExpiryMarginSeconds < 60)
    }

    // MARK: - The name and line shown

    @Test func theAccountShowsThePersonsName() {
        #expect(DottieAccountPlan.displayName(firstName: "Wasee", lastName: nil, username: "celly", emailAddress: "w@example.com", macUserFullName: "Mac User") == "Wasee")
        #expect(DottieAccountPlan.displayName(firstName: "Ada", lastName: "Lovelace", username: nil, emailAddress: nil, macUserFullName: "") == "Ada Lovelace")
    }

    @Test func withNoNameItFallsBackInOrder() {
        #expect(DottieAccountPlan.displayName(firstName: " ", lastName: nil, username: "celly", emailAddress: nil, macUserFullName: "Mac User") == "celly")
        #expect(DottieAccountPlan.displayName(firstName: nil, lastName: nil, username: nil, emailAddress: "dot@example.com", macUserFullName: "Mac User") == "dot")
        #expect(DottieAccountPlan.displayName(firstName: nil, lastName: nil, username: nil, emailAddress: nil, macUserFullName: "Mac User") == "Mac User")
        #expect(DottieAccountPlan.displayName(firstName: nil, lastName: nil, username: nil, emailAddress: nil, macUserFullName: "") == "You")
    }

    @Test func theLineUnderTheNameSaysWhetherSignedIn() {
        #expect(DottieAccountPlan.accountLine(isSignedIn: true) == "Free plan")
        #expect(DottieAccountPlan.accountLine(isSignedIn: false) == "Not signed in")
    }

    // MARK: - The Worker asking for sign-in

    @Test func theWorkersSignInRefusalIsSpotted() {
        let refusalBody = Data(#"{"error":"Sign in to Dottie to keep going.","signInRequired":true}"#.utf8)
        #expect(DottieAccountPlan.isSignInRequiredRefusal(statusCode: 401, body: refusalBody))
    }

    @Test func otherAnswersAreNotASignInRefusal() {
        let refusalBody = Data(#"{"signInRequired":true}"#.utf8)
        #expect(!DottieAccountPlan.isSignInRequiredRefusal(statusCode: 426, body: refusalBody))
        #expect(!DottieAccountPlan.isSignInRequiredRefusal(statusCode: 401, body: Data(#"{"error":"Wrong secret"}"#.utf8)))
        #expect(!DottieAccountPlan.isSignInRequiredRefusal(statusCode: 401, body: nil))
        #expect(!DottieAccountPlan.isSignInRequiredRefusal(statusCode: 401, body: Data("not json".utf8)))
    }

    // MARK: - Speed

    @Test func checkingTheTokenOnEveryRequestIsQuick() {
        // Runs on every Worker request. Thread CPU time, fastest of 5 rounds,
        // so the other tests running beside it on CI don't count.
        let sessionToken = Self.sessionToken(expiringAt: Date().addingTimeInterval(60))
        var roundMilliseconds: [Double] = []
        for _ in 0..<5 {
            let roundStartNanoseconds = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
            for _ in 0..<1_000 { _ = DottieAccountPlan.isSessionTokenUsable(sessionToken) }
            let roundCPUNanoseconds = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) - roundStartNanoseconds
            roundMilliseconds.append(Double(roundCPUNanoseconds) / 1_000_000)
        }
        let fastestRoundMilliseconds = roundMilliseconds.min() ?? .infinity
        #expect(fastestRoundMilliseconds < 200, "1,000 token checks took \(fastestRoundMilliseconds) ms")
    }
}
