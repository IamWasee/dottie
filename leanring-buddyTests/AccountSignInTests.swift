//
//  AccountSignInTests.swift
//  leanring-buddyTests
//
//  Signing in to Dottie's pure parts (DottieAccountPlan): the publishable
//  key for a Clerk app, when a session token can still be sent, the header
//  the Worker reads, the name shown for the account and spotting the
//  Worker's "sign in to keep going" answer, the plans, the payment pages and
//  the Dots' helper keys. The Worker's side is tested in
//  worker/test/clerkAuth.test.ts, accountsAndBilling.test.ts and accountJourneys.test.ts.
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
        // A new token must count as fresh, or every ask for one goes to Clerk's server.
        #expect(DottieAccountPlan.tokenRenewalBufferSeconds < 60)
    }

    /// An hour of top-ups, each a little late: the token in hand is usable
    /// at every moment, right up to the next top-up.
    @Test func noSecondOfAnyMinuteIsLeftWithoutAUsableToken() {
        let secondsBetweenTopUps = DottieAccountPlan.tokenRefreshIntervalSeconds + 1
        var secondsLeft = 0.0
        for _ in 0..<120 {
            if secondsLeft <= DottieAccountPlan.tokenRenewalBufferSeconds { secondsLeft = 60 }
            secondsLeft -= secondsBetweenTopUps
            #expect(secondsLeft > DottieAccountPlan.tokenExpiryMarginSeconds)
        }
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
        #expect(DottieAccountPlan.accountLine(isSignedIn: true) == "No plan")
        #expect(DottieAccountPlan.accountLine(isSignedIn: true, plan: .pro) == "Pro plan")
        #expect(DottieAccountPlan.accountLine(isSignedIn: true, plan: .max) == "Max plan")
        #expect(DottieAccountPlan.accountLine(isSignedIn: true, plan: .control) == "Control plan")
        #expect(DottieAccountPlan.accountLine(isSignedIn: false, plan: .max) == "Not signed in")
    }

    // MARK: - Plans and paying

    @Test func theAccountAnswerIsRead() {
        let answer = Data(#"{"plan":"pro","month":"2026-12","used":{"chat":3},"limits":{"helpers":null},"subscription":{"status":"active","periodEnd":1800000000},"canManageBilling":true,"paymentsReady":true}"#.utf8)
        #expect(DottieAccountPlan.accountSummary(fromAnswer: answer) == DottieAccountPlan.AccountSummary(
            plan: .pro, canManageBilling: true, paymentsReady: true, periodEndDate: Date(timeIntervalSince1970: 1_800_000_000),
            used: ["chat": 3], limits: [:]
        ))
        let limitsAnswer = Data(#"{"plan":"free","used":{"screen_jobs":25,"odd":"x","flag":true},"limits":{"screen_jobs":25,"voice_asks":100,"helpers":0,"chat":null}}"#.utf8)
        let limitsSummary = DottieAccountPlan.accountSummary(fromAnswer: limitsAnswer)
        #expect(limitsSummary?.used == ["screen_jobs": 25])
        #expect(limitsSummary?.limits == ["screen_jobs": 25, "voice_asks": 100, "helpers": 0])
        let freeAnswer = Data(#"{"plan":"free","subscription":null,"canManageBilling":false,"paymentsReady":false}"#.utf8)
        #expect(DottieAccountPlan.accountSummary(fromAnswer: freeAnswer)?.periodEndDate == nil)
        #expect(DottieAccountPlan.accountSummary(fromAnswer: Data(#"{"plan":"gold"}"#.utf8)) == nil)
        #expect(DottieAccountPlan.accountSummary(fromAnswer: Data("not json".utf8)) == nil)
    }

    @Test func onlyTheAccountTheWorkerCallsUnlimitedIsTheOwners() {
        func isOwner(_ answer: String) -> Bool? {
            DottieAccountPlan.accountSummary(fromAnswer: Data(answer.utf8))?.isOwner
        }
        #expect(isOwner(#"{"plan":"max","unlimitedAccount":true}"#) == true)
        #expect(isOwner(#"{"plan":"max","unlimitedAccount":false}"#) == false)
        #expect(isOwner(#"{"plan":"control"}"#) == false)
        #expect(isOwner(#"{"plan":"max","unlimitedAccount":"true"}"#) == false)
        // A Mac without limits isn't the owner's account.
        #expect(isOwner(#"{"plan":"max","unlimitedMac":true,"unlimitedAccount":false}"#) == false)
    }

    @Test func eachPlanCanMoveUpOnly() {
        #expect(DottieAccountPlan.upgradeChoices(from: .free) == [.pro, .max, .control])
        #expect(DottieAccountPlan.upgradeChoices(from: .pro) == [.max, .control])
        #expect(DottieAccountPlan.upgradeChoices(from: .max) == [.control])
        #expect(DottieAccountPlan.upgradeChoices(from: .control).isEmpty)
        #expect(DottieAccountPlan.checkoutRequestBody(plan: .control, isYearly: false) == ["plan": "control", "period": "monthly"])
        #expect(DottieAccountPlan.checkoutRequestBody(plan: .max, isYearly: true) == ["plan": "max", "period": "yearly"])
        #expect(DottieAccountPlan.checkoutRequestBody(plan: .pro, isYearly: false) == ["plan": "pro", "period": "monthly"])
    }

    @Test func thePlansForSaleSayTheirPriceAndUse() {
        typealias Plan = DottieAccountPlan.AccountPlanName
        #expect(Plan.plansForSale == [.pro, .max, .control])
        #expect(Plan.plansForSale.map { DottieAccountPlan.priceText(for: $0, isYearly: false) } == ["$20 a month", "$100 a month", "$494 a month"])
        #expect(Plan.plansForSale.map { DottieAccountPlan.priceText(for: $0, isYearly: true) } == ["$200 a year", "$1,000 a year", "$4,940 a year"])
        #expect(Plan.max.useComparedToPro == "5\u{00D7} the use of Pro")
        #expect(Plan.control.useComparedToPro == "25\u{00D7} the use of Pro")
        #expect(Plan.plansForSale.allSatisfy { !$0.useComparedToPro.isEmpty })
        #expect(DottieAccountPlan.accountSummary(fromAnswer: Data(#"{"plan":"control"}"#.utf8))?.plan == .control)
    }

    @Test func freeIsNeverNamedToPeople() {
        for plan in DottieAccountPlan.AccountPlanName.allCases {
            #expect(!plan.displayName.lowercased().contains("free"))
            #expect(!DottieAccountPlan.accountLine(isSignedIn: true, plan: plan).lowercased().contains("free"))
        }
        #expect(DottieAccountPlan.AccountPlanName.free.nameToPeople == nil)
        #expect(DottieAccountPlan.AccountPlanName.control.nameToPeople == "Control")
    }

    @Test func onlyTheWorkersPayPageAndPaddlesOwnPagesAreOpened() {
        let workerHost = "dottie.example.workers.dev"
        func page(_ answer: String, workerHost: String? = workerHost) -> URL? {
            DottieAccountPlan.paymentPageURL(fromAnswer: Data(answer.utf8), workerHost: workerHost)
        }
        #expect(page(#"{"url":"https://dottie.example.workers.dev/billing/pay?transaction=txn_01abc"}"#)?.path == "/billing/pay")
        #expect(page(#"{"url":"https://Dottie.Example.Workers.dev/billing/pay?transaction=txn_01abc"}"#) != nil)
        #expect(page(#"{"url":"https://customer-portal.paddle.com/cpl_1"}"#)?.host == "customer-portal.paddle.com")
        #expect(page(#"{"url":"https://sandbox-customer-portal.paddle.com/cpl_1"}"#) != nil)
        #expect(page(#"{"url":"https://dottie.example.workers.dev/account"}"#) == nil)
        #expect(page(#"{"url":"https://dottie.example.workers.dev/billing/pay"}"#, workerHost: nil) == nil)
        #expect(page(#"{"url":"https://paddle.com.evil.example/x"}"#) == nil)
        #expect(page(#"{"url":"http://customer-portal.paddle.com/x"}"#) == nil)
        #expect(page(#"{"url":"https://checkout.stripe.com/c/pay/cs_1"}"#) == nil)
        #expect(page(#"{"error":"Payments aren't set up yet."}"#) == nil)
    }

    @Test func thePlansRefusalsAreSpotted() {
        let upgrade = Data(#"{"error":"Helper work comes with Pro and Max.","upgradeRequired":true}"#.utf8)
        let limit = Data(#"{"error":"That's this month's questions.","planLimitReached":true}"#.utf8)
        #expect(DottieAccountPlan.planRefusalMessage(statusCode: 403, body: upgrade) == "Helper work comes with Pro and Max.")
        #expect(DottieAccountPlan.planRefusalMessage(statusCode: 429, body: limit) == "That's this month's questions.")
        #expect(DottieAccountPlan.planRefusalMessage(statusCode: 429, body: Data(#"{"planLimitReached":true}"#.utf8)) == "That needs a bigger plan.")
        #expect(DottieAccountPlan.planRefusalMessage(statusCode: 429, body: Data(#"{"error":"Too many requests."}"#.utf8)) == nil)
        #expect(DottieAccountPlan.planRefusalMessage(statusCode: 401, body: upgrade) == nil)
        #expect(DottieAccountPlan.planRefusalMessage(statusCode: 403, body: nil) == nil)
    }

    // MARK: - The Dots' helper key

    @Test func aHelperKeyIsReplacedWithAnHourLeft() {
        let now = Date(timeIntervalSince1970: 1_000_000)
        #expect(DottieAccountPlan.helperKeyNeedsRefresh(expiresAt: nil, now: now))
        #expect(DottieAccountPlan.helperKeyNeedsRefresh(expiresAt: now.addingTimeInterval(59 * 60), now: now))
        #expect(!DottieAccountPlan.helperKeyNeedsRefresh(expiresAt: now.addingTimeInterval(61 * 60), now: now))
    }

    @Test func theHelperKeyGoesInGeminiCLIsKeyOnlyWhenItIsClean() {
        #expect(DottieAccountPlan.passthroughKeyHelperKeySuffix(helperKey: "dhk1.dXNlcg.1800000000.abc_-") == ":hk=dhk1.dXNlcg.1800000000.abc_-")
        #expect(DottieAccountPlan.passthroughKeyHelperKeySuffix(helperKey: nil) == "")
        #expect(DottieAccountPlan.passthroughKeyHelperKeySuffix(helperKey: "") == "")
        #expect(DottieAccountPlan.passthroughKeyHelperKeySuffix(helperKey: "dhk1:bad") == "")
        #expect(DottieAccountPlan.passthroughKeyHelperKeySuffix(helperKey: "dhk1.é") == "")
        #expect(DottieAccountPlan.passthroughKeyHelperKeySuffix(helperKey: String(repeating: "a", count: 401)) == "")
    }

    @Test func theHelperKeyAnswerIsRead() {
        let answer = Data(#"{"helperKey":"dhk1.dXNlcg.1800000000.abc","expiresAt":1800000000}"#.utf8)
        let helperKey = DottieAccountPlan.helperKey(fromAnswer: answer)
        #expect(helperKey?.helperKey == "dhk1.dXNlcg.1800000000.abc")
        #expect(helperKey?.expiresAt == Date(timeIntervalSince1970: 1_800_000_000))
        #expect(DottieAccountPlan.helperKey(fromAnswer: Data(#"{"helperKey":"a:b","expiresAt":1}"#.utf8)) == nil)
        #expect(DottieAccountPlan.helperKey(fromAnswer: Data(#"{"error":"Helpers can't sign in yet."}"#.utf8)) == nil)
    }

    // MARK: - The sign-in window

    @Test func theSignInWindowShowsOnlyOnceClerkKnowsNobodyIsSignedIn() {
        #expect(DottieAccountPlan.showsSignInRequiredWindow(canSignIn: true, isClerkLoaded: true, isSignedIn: false, workerAsksForSignIn: false))
        #expect(!DottieAccountPlan.showsSignInRequiredWindow(canSignIn: true, isClerkLoaded: false, isSignedIn: false, workerAsksForSignIn: false))
        #expect(DottieAccountPlan.showsSignInRequiredWindow(canSignIn: true, isClerkLoaded: false, isSignedIn: false, workerAsksForSignIn: true))
        #expect(!DottieAccountPlan.showsSignInRequiredWindow(canSignIn: true, isClerkLoaded: true, isSignedIn: true, workerAsksForSignIn: true))
        #expect(!DottieAccountPlan.showsSignInRequiredWindow(canSignIn: false, isClerkLoaded: true, isSignedIn: false, workerAsksForSignIn: true))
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
