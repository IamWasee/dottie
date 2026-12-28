//
//  RiskPlanTests.swift
//  leanring-buddyTests
//
//  Tests for the one safety check in front of every risky move: which
//  words and keys are risky (in the languages Dottie's users have on their
//  Macs), when Return sends, what needs a yes, and that nothing goes ahead
//  while the user is away without their phone saying Allow.
//

import Foundation
import Testing
@testable import Dottie

@MainActor
struct RiskPlanTests {
    private typealias Plan = DottieRiskPlan

    // MARK: Words

    @Test(arguments: [
        ("Pay now", Plan.Kind.pays), ("Place your order", .pays), ("Delete account", .deletes), ("Send", .sends), ("Submit", .sends),
        ("Approve", .commits), ("Book appointment", .commits), ("Sign document", .commits), ("Accept invite", .commits),
        ("Enviar", .sends), ("Supprimer", .deletes), ("Jetzt kaufen", .pays), ("Löschen", .deletes),
        ("পাঠান", .sends), ("মুছে ফেলুন", .deletes), ("भेजें", .sends), ("حذف", .deletes), ("删除邮件", .deletes), ("送信する", .sends), ("결제하기", .pays)
    ])
    func riskyButtonsAreKnown(label: String, kind: DottieRiskPlan.Kind) {
        #expect(Plan.kind(ofLabel: label) == kind)
    }

    @Test(arguments: [
        "Sender", "Repost settings", "Payment details", "Next", "Sign in", "Sign up with Google", "Sign out", "Accept all cookies",
        "Books", "The book you were reading last week", "Facebook", "Posteingang", ""
    ])
    func everydayWordsAreNot(label: String) {
        #expect(Plan.kind(ofLabel: label) == nil)
    }

    @Test func theRealControlCountsWhenTheModelsNameIsVague() {
        #expect(Plan.kind(ofClickOn: "blue button", controlText: "Delete account", isTextBox: false) == .deletes)
        #expect(Plan.kind(ofClickOn: "Send", controlText: "Pay and send", isTextBox: false) == .pays)
        #expect(Plan.kind(ofClickOn: "Search", controlText: "Search", isTextBox: false) == nil)
    }

    @Test func clickingIntoAMessageBoxIsNotSending() {
        #expect(Plan.kind(ofClickOn: "Send a message", controlText: "Send a message to Sam", isTextBox: true) == nil)
    }

    // MARK: Return

    private func field(_ role: String, label: String = "", app: String = "com.apple.Safari", site: String = "", defaultButton: String = "") -> Plan.FocusedField {
        Plan.FocusedField(role: role, label: label, appBundleIdentifier: app, siteHost: site, defaultButtonText: defaultButton)
    }

    @Test func returnSendsWhereMessagesAreWritten() {
        #expect(Plan.kindOfReturn(in: field("AXTextArea", app: "com.tinyspeck.slackmacgap")) == .sends)
        #expect(Plan.kindOfReturn(in: field("AXTextArea", site: "web.whatsapp.com")) == .sends)
        #expect(Plan.kindOfReturn(in: field("AXTextField", label: "Write a comment…", site: "facebook.com")) == .sends)
    }

    @Test func returnPressesARiskyDefaultButton() {
        #expect(Plan.kindOfReturn(in: field("AXTextField", label: "Card number", defaultButton: "Pay")) == .pays)
        #expect(Plan.kindOfReturn(in: field("AXTextField", label: "Name", defaultButton: "OK")) == nil)
    }

    @Test func returnIsFreeInSearchBoxesAndDocuments() {
        #expect(Plan.kindOfReturn(in: field("AXTextField", label: "Search messages", app: "com.tinyspeck.slackmacgap")) == nil)
        #expect(Plan.kindOfReturn(in: field("AXTextField", label: "Address and search bar")) == nil)
        #expect(Plan.kindOfReturn(in: field("AXSearchField", app: "com.apple.MobileSMS")) == nil)
        #expect(Plan.kindOfReturn(in: field("AXTextArea", app: "com.apple.TextEdit", defaultButton: "Send")) == nil)
        #expect(Plan.kindOfReturn(in: field("")) == nil)
    }

    @Test func commandReturnSendsAnywhere() {
        #expect(Plan.kind(ofNormalizedKeys: DottieRiskyCountdownPlan.normalizedKeys("Command+Return")) == .sends)
        #expect(Plan.kind(ofNormalizedKeys: "cmd+shift+delete") == .deletes)
        #expect(Plan.kind(ofNormalizedKeys: "cmd+q") == .quits)
        #expect(Plan.kind(ofNormalizedKeys: "shift+return") == nil)
    }

    // MARK: What a move needs

    private func check(_ kind: Plan.Kind?, task: String = "", isAway: Bool = false, isCountdownOn: Bool = true, wasApproved: Bool = false) -> Plan.Check {
        Plan.check(for: kind, taskText: task, isAway: isAway, isCountdownOn: isCountdownOn, wasApproved: wasApproved)
    }

    @Test func moneyAndDeletingAlwaysWaitForAYes() {
        #expect(check(.pays, task: "buy the airpods") == .askAtTheMac)
        #expect(check(.pays, task: "buy the airpods", wasApproved: true) == .askAtTheMac)
        #expect(check(.deletes, task: "delete the draft") == .askAtTheMac)
        // One yes covers the rest of the same job's deletes.
        #expect(check(.deletes, task: "delete the 40 drafts", wasApproved: true) == .countdown)
    }

    @Test func sendingCountsDownOnlyWhenTheUserAskedForIt() {
        #expect(check(.sends, task: "email Sam that I'm late") == .countdown)
        #expect(check(.sends, task: "write a draft to Sam") == .askAtTheMac)
        #expect(check(.sends, task: "write the email but do not send it") != .none)
        #expect(check(.commits, task: "approve the time off request") == .countdown)
        #expect(check(.commits, task: "open the time off request") == .askAtTheMac)
    }

    @Test func safeMovesAndTheSwitchedOffCountdownGoAheadAtTheMac() {
        #expect(check(nil) == .none)
        #expect(check(.sends, isCountdownOn: false) == .none)
    }

    @Test func awayEveryRiskyMoveGoesToThePhoneWhateverTheSettingSays() {
        for kind in Plan.Kind.allCases {
            #expect(check(kind, task: "send, delete, buy and approve it", isAway: true, isCountdownOn: true) == .askOnPhone)
            #expect(check(kind, task: "send, delete, buy and approve it", isAway: true, isCountdownOn: false) == .askOnPhone)
        }
        #expect(check(.sends, isAway: true, wasApproved: true) == .none)
        #expect(check(.pays, isAway: true, wasApproved: true) == .askOnPhone)
    }

    // MARK: The gate itself

    @Test func awayTheMoveFollowsThePhonesAnswer() async {
        for phoneSaysYes in [true, false] {
            let gate = DottieRiskyCountdown()
            var askedQuestions: [String] = []
            gate.isAway = { true }
            gate.askPhone = { question in
                askedQuestions.append(question)
                return phoneSaysYes
            }
            gate.beginJob(taskText: "email Sam")
            let isAllowed = await gate.allow(.sends, name: "Send", moveText: "click \u{201C}Send\u{201D}") { _ in "" }
            #expect(isAllowed == phoneSaysYes)
            #expect(askedQuestions.count == 1)
            #expect(askedQuestions.first?.contains("email Sam") == true)
            // Asked once: the same button gets the same answer for the rest of the job.
            #expect(await gate.allow(.sends, name: "Send", moveText: "") { _ in "" } == phoneSaysYes)
            #expect(askedQuestions.count == 1)
        }
    }

    @Test func atTheMacAPaymentWaitsForDoIt() async {
        let gate = DottieRiskyCountdown()
        guard gate.isSettingOn else { return }
        gate.isAway = { false }
        gate.beginJob(taskText: "buy the airpods")
        let askTask = Task { await gate.allow(.pays, name: "Pay", moveText: "click \u{201C}Pay\u{201D}") { _ in "" } }
        for _ in 0..<200 where !gate.isCounting { try? await Task.sleep(nanoseconds: 10_000_000) }
        #expect(gate.isQuestion)
        #expect(gate.countdownLine == "Should I click \u{201C}Pay\u{201D}?")
        gate.doItNow()
        #expect(await askTask.value)
        #expect(!gate.isQuestion)
    }

    @Test func theUsersWordsAreReadAsYesOrNo() {
        #expect(DottieScriptRecordCheck.saysYes("Allow"))
        #expect(DottieScriptRecordCheck.saysYes("yeah go ahead"))
        #expect(!DottieScriptRecordCheck.saysYes("Deny"))
        #expect(!DottieScriptRecordCheck.saysYes("no, cancel that"))
    }
}
