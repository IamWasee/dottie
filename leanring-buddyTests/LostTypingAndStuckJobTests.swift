//
//  LostTypingAndStuckJobTests.swift
//  leanring-buddyTests
//
//  Two faults that stopped screen jobs on 23 Dec: text typed right after a
//  shortcut was lost, and a stuck job gave up when the first boss had no move.
//

import CoreGraphics
import Foundation
import Testing
@testable import Dottie

@MainActor
struct LostTypingAndStuckJobTests {
    typealias Plan = DottieJevAdvisorPlan

    // MARK: Typing after a shortcut

    private static let modifierFlags: CGEventFlags = [.maskCommand, .maskShift, .maskAlternate, .maskControl]

    @Test func typedTextNeverCarriesAModifierKey() throws {
        for isKeyDown in [true, false] {
            var characters = Array("elephant".utf16)
            let source = CGEventSource(stateID: .hidSystemState)
            let keyEvent = try #require(DottieScreenActionPerformer.textKeyEvent(source: source, characters: &characters, isKeyDown: isKeyDown))
            #expect(keyEvent.flags.isDisjoint(with: Self.modifierFlags))
            #expect(keyEvent.type == (isKeyDown ? .keyDown : .keyUp))
        }
    }

    @Test func typedTextKeepsItsCharacters() throws {
        for text in ["elephant", "Ünïcode ✓", "$412,000"] {
            var characters = Array(text.utf16)
            let keyEvent = try #require(DottieScreenActionPerformer.textKeyEvent(source: nil, characters: &characters, isKeyDown: true))
            var readLength = 0
            var readCharacters = [UniChar](repeating: 0, count: 32)
            keyEvent.keyboardGetUnicodeString(maxStringLength: 32, actualStringLength: &readLength, unicodeString: &readCharacters)
            #expect(String(utf16CodeUnits: readCharacters, count: readLength) == text)
        }
    }

    // MARK: The stronger boss

    @Test func aStuckJobWithNoMoveGetsTheStrongerBoss() {
        #expect(Plan.needsStrongerBoss(after: nil, trigger: .moveFailed, callsLeft: 2))
        #expect(Plan.needsStrongerBoss(after: Plan.Advice.none, trigger: .jevUnsure, callsLeft: 1))
        #expect(Plan.needsStrongerBoss(after: .ask(question: "Which one?"), trigger: .moveFailed, callsLeft: 1))
    }

    @Test func anAnswerWithAMoveNeverPaysForTheStrongerBoss() {
        let movesGiven: [Plan.Advice] = [
            .done, .wait(seconds: 5), .note("scroll down"), .pick(optionNumber: 1, note: nil),
            .clickThing(description: "the search box", typeText: "cats")
        ]
        for advice in movesGiven {
            #expect(!Plan.needsStrongerBoss(after: advice, trigger: .moveFailed, callsLeft: 2))
        }
    }

    @Test func adviceJevDoesntWaitForStaysOnTheNormalModel() {
        #expect(!Plan.needsStrongerBoss(after: nil, trigger: .timeShown(seconds: 5), callsLeft: 2))
        #expect(!Plan.needsStrongerBoss(after: nil, trigger: .userHint("use search"), callsLeft: 2))
    }

    @Test func theStrongerBossIsAskedTwiceAJobAtMost() {
        #expect(Plan.maximumStrongerBossCallsPerJob == 2)
        #expect(!Plan.needsStrongerBoss(after: nil, trigger: .moveFailed, callsLeft: 0))
        let session = DottieJevAdvisorSession(taskText: "open the deal", rounds: 50, asksForBrief: false)
        #expect(session.strongerBossCallsLeft == 2)
    }

    @Test func theStrongerBosssMoveIsFollowed() {
        #expect(Plan.adviceToFollow(firstAdvice: .ask(question: "Which one?"), strongerAdvice: .done) == .done)
        #expect(Plan.adviceToFollow(firstAdvice: nil, strongerAdvice: .wait(seconds: 3)) == .wait(seconds: 3))
    }

    @Test func theFirstQuestionIsKeptWhenTheStrongerBossHasNothing() {
        let question = Plan.Advice.ask(question: "Which one?")
        #expect(Plan.adviceToFollow(firstAdvice: question, strongerAdvice: nil) == question)
        #expect(Plan.adviceToFollow(firstAdvice: question, strongerAdvice: Plan.Advice.none) == question)
        #expect(Plan.adviceToFollow(firstAdvice: nil, strongerAdvice: nil) == nil)
    }

    // MARK: What a stopped job says

    @Test func aRefusedSignInSaysSoInsteadOfAnErrorNumber() {
        let reason = DottieScreenTaskRunner.stepModelFailureReason(statusCode: 401, wasBusy: false)
        #expect(reason.contains("sign in"))
        #expect(!reason.contains("401"))
        #expect(DottieScreenTaskRunner.stepModelFailureReason(statusCode: 500, wasBusy: false).contains("error 500"))
    }

    @Test func aSpentMonthIsSaidAsItIsAndNotAsBusyModels() {
        let spentMonth = Data(#"{"error":"That's this month's Dottie use.","planLimitReached":true,"plan":"pro","area":"budget"}"#.utf8)
        let refused = DottieScreenTaskRunner.stepRequestError(statusCode: 429, body: spentMonth)
        #expect(refused.userInfo[DottieScreenTaskRunner.planRefusalKey] as? String == "That's this month's Dottie use.")
        // A plain rate limit is still worth another try.
        let busy = DottieScreenTaskRunner.stepRequestError(statusCode: 429, body: Data(#"{"error":"slow down"}"#.utf8))
        #expect(busy.userInfo[DottieScreenTaskRunner.planRefusalKey] == nil)
        #expect(busy.code == 429)
    }
}
