//
//  LockedBrowserJobTests.swift
//  leanring-buddyTests
//
//  Unit tests for web jobs done in the browser while the Mac is locked
//  (DottieLockedBrowserPlan): which jobs go that way, the step prompt,
//  reading the model's move, the page's numbered parts, the risky-button
//  and password checks, the hand-over note for the screen job after the
//  unlock, a whole job's path, and a speed check.
//

import Foundation
import Testing
@testable import Dottie

private let samplePageText = """
title: Kaggle
url: https://www.kaggle.com/

parts:
[1] link "Competitions"
[2] box:search "Search" = "knee"
[3] button "Sign In"
[4] box:password "Password"
[5] button "Delete account"
[6] box:checkbox "Remember me" (not checked)

page text:
Welcome to Kaggle
"""

@MainActor
struct LockedBrowserWebJobTests {

    @Test func aJobNamingASiteIsAWebJob() {
        #expect(DottieLockedBrowserPlan.isWebJob(taskText: "check my rank on kaggle.com", scriptableBrowserIsOpen: true, browserWasInFront: false))
        #expect(DottieLockedBrowserPlan.isWebJob(taskText: "open https://example.org and read the title", scriptableBrowserIsOpen: true, browserWasInFront: false))
    }

    @Test func webWordsMakeAWebJob() {
        #expect(DottieLockedBrowserPlan.isWebJob(taskText: "search youtube for lofi", scriptableBrowserIsOpen: true, browserWasInFront: false))
        #expect(DottieLockedBrowserPlan.isWebJob(taskText: "close the third tab", scriptableBrowserIsOpen: true, browserWasInFront: false))
    }

    @Test func aPlainJobCountsWhenTheBrowserWasInFront() {
        let taskText = "click the first result and tell me the price"
        #expect(DottieLockedBrowserPlan.isWebJob(taskText: taskText, scriptableBrowserIsOpen: true, browserWasInFront: true))
        #expect(!DottieLockedBrowserPlan.isWebJob(taskText: taskText, scriptableBrowserIsOpen: true, browserWasInFront: false))
    }

    @Test func aJobNamingADesktopAppNeedsTheScreen() {
        #expect(!DottieLockedBrowserPlan.isWebJob(taskText: "copy the kaggle.com rank into excel", scriptableBrowserIsOpen: true, browserWasInFront: true))
        #expect(!DottieLockedBrowserPlan.isWebJob(taskText: "open the downloads folder in finder", scriptableBrowserIsOpen: true, browserWasInFront: true))
    }

    @Test func noScriptableBrowserMeansNoWebJob() {
        #expect(!DottieLockedBrowserPlan.isWebJob(taskText: "search youtube for lofi", scriptableBrowserIsOpen: false, browserWasInFront: true))
    }

    @Test func aJobTriedInTheBrowserAlreadyWaitsForTheUnlock() {
        let handedOver = DottieLockedBrowserPlan.handOverText(taskText: "search youtube for lofi", reason: "it needs a password", moveSummaries: [])
        #expect(!DottieLockedBrowserPlan.isWebJob(taskText: handedOver, scriptableBrowserIsOpen: true, browserWasInFront: true))
    }

    @Test func webWordsOnlyCountAsWholeWords() {
        // "arc" sits inside "search" and "march", "tab" inside "table".
        #expect(!DottieLockedBrowserPlan.isWebJob(taskText: "make a table of march sales", scriptableBrowserIsOpen: true, browserWasInFront: false))
    }

    @Test func webAddressesAreSpotted() {
        #expect(DottieLockedBrowserPlan.namesWebAddress("go to docs.google.com"))
        #expect(DottieLockedBrowserPlan.namesWebAddress("www.example"))
        #expect(DottieLockedBrowserPlan.namesWebAddress("http://localhost:3000"))
        #expect(!DottieLockedBrowserPlan.namesWebAddress("rename report.pdf"))
        #expect(!DottieLockedBrowserPlan.namesWebAddress("open notes"))
    }
}

@MainActor
struct LockedBrowserMoveTests {

    @Test func aClickIsRead() {
        #expect(DottieLockedBrowserPlan.move(fromReply: #"{"do":"click","part":12}"#) == .click(partNumber: 12))
    }

    @Test func partNumbersWrittenOtherWaysAreRead() {
        #expect(DottieLockedBrowserPlan.move(fromReply: #"{"do":"click","part":"12"}"#) == .click(partNumber: 12))
        #expect(DottieLockedBrowserPlan.move(fromReply: #"{"do":"click","part":"[7]"}"#) == .click(partNumber: 7))
        #expect(DottieLockedBrowserPlan.move(fromReply: #"{"do":"click","part":3.0}"#) == .click(partNumber: 3))
        #expect(DottieLockedBrowserPlan.move(fromReply: #"{"do":"click","part":3.5}"#) == nil)
        #expect(DottieLockedBrowserPlan.move(fromReply: #"{"do":"click"}"#) == nil)
    }

    @Test func typingIsReadWithAndWithoutReturn() {
        #expect(DottieLockedBrowserPlan.move(fromReply: #"{"do":"type","part":2,"text":"cats","return":true}"#)
                == .type(partNumber: 2, text: "cats", pressesReturn: true))
        #expect(DottieLockedBrowserPlan.move(fromReply: #"{"do":"type","part":2,"text":"cats"}"#)
                == .type(partNumber: 2, text: "cats", pressesReturn: false))
        #expect(DottieLockedBrowserPlan.move(fromReply: #"{"do":"type","part":2,"text":"cats","return":"yes"}"#)
                == .type(partNumber: 2, text: "cats", pressesReturn: true))
        #expect(DottieLockedBrowserPlan.move(fromReply: #"{"do":"type","part":2,"text":""}"#) == nil)
    }

    @Test func openScrollAndBackAreRead() {
        #expect(DottieLockedBrowserPlan.move(fromReply: #"{"do":"open","url":"kaggle.com"}"#) == .open(address: "kaggle.com"))
        #expect(DottieLockedBrowserPlan.move(fromReply: #"{"do":"open","url":"  "}"#) == nil)
        #expect(DottieLockedBrowserPlan.move(fromReply: #"{"do":"scroll","direction":"up"}"#) == .scroll(goesDown: false))
        #expect(DottieLockedBrowserPlan.move(fromReply: #"{"do":"scroll"}"#) == .scroll(goesDown: true))
        #expect(DottieLockedBrowserPlan.move(fromReply: #"{"do":"back"}"#) == .back)
    }

    @Test func doneAndNeedsTheScreenAreRead() {
        #expect(DottieLockedBrowserPlan.move(fromReply: #"{"do":"done","answer":"You're 312th."}"#) == .done(answer: "You're 312th."))
        #expect(DottieLockedBrowserPlan.move(fromReply: #"{"do":"done"}"#) == .done(answer: "Done."))
        #expect(DottieLockedBrowserPlan.move(fromReply: #"{"do":"needs_screen","why":"needs Excel"}"#) == .needsTheScreen(reason: "needs Excel"))
        #expect(DottieLockedBrowserPlan.move(fromReply: #"{"do":"needs_screen"}"#) == .needsTheScreen(reason: "it needs the screen"))
    }

    @Test func aMoveWrappedInWordsOrAFenceIsRead() {
        let replyText = "Sure:\n```json\n{\"do\":\"click\",\"part\":1}\n```"
        #expect(DottieLockedBrowserPlan.move(fromReply: replyText) == .click(partNumber: 1))
    }

    @Test func answersThatArentMovesAreNil() {
        #expect(DottieLockedBrowserPlan.move(fromReply: "I'll click Competitions") == nil)
        #expect(DottieLockedBrowserPlan.move(fromReply: #"{"do":"dance"}"#) == nil)
        #expect(DottieLockedBrowserPlan.move(fromReply: #"{"part":1}"#) == nil)
    }
}

@MainActor
struct LockedBrowserPageTests {

    @Test func partNamesAreReadFromThePage() {
        let partNames = DottieLockedBrowserPlan.partNames(inPageText: samplePageText)
        #expect(partNames[1] == "Competitions")
        #expect(partNames[2] == "Search")
        #expect(partNames[5] == "Delete account")
        #expect(partNames[99] == nil)
    }

    @Test func passwordBoxesAreSpotted() {
        #expect(DottieLockedBrowserPlan.isPasswordBox(partNumber: 4, pageText: samplePageText))
        #expect(!DottieLockedBrowserPlan.isPasswordBox(partNumber: 2, pageText: samplePageText))
        #expect(!DottieLockedBrowserPlan.isPasswordBox(partNumber: 44, pageText: samplePageText))
    }

    @Test func riskyButtonsAreSpotted() {
        #expect(DottieLockedBrowserPlan.isRiskyButton(named: "Delete account"))
        #expect(DottieLockedBrowserPlan.isRiskyButton(named: "Send"))
        #expect(DottieLockedBrowserPlan.isRiskyButton(named: "Check out"))
        #expect(!DottieLockedBrowserPlan.isRiskyButton(named: "Competitions"))
        #expect(!DottieLockedBrowserPlan.isRiskyButton(named: "Sending tips"), "whole words only")
        #expect(!DottieLockedBrowserPlan.isRiskyButton(named: ""))
    }

    @Test func theStepPromptCarriesTheJobTheMovesAndThePage() {
        let prompt = DottieLockedBrowserPlan.stepPrompt(taskText: "find my rank", moveSummaries: ["opened kaggle.com", "clicked [1] Competitions"], pageText: samplePageText)
        #expect(prompt.contains("The job: find my rank"))
        #expect(prompt.contains("1. opened kaggle.com"))
        #expect(prompt.contains("2. clicked [1] Competitions"))
        #expect(prompt.contains("[3] button \"Sign In\""))
        #expect(DottieLockedBrowserPlan.stepPrompt(taskText: "x", moveSummaries: [], pageText: "").contains("none yet"))
    }

    @Test func theStepPromptKeepsOnlyRecentMovesAndAShortPage() {
        let manyMoves = (1...30).map { "move \($0)" }
        let longPage = String(repeating: "a", count: 50_000)
        let prompt = DottieLockedBrowserPlan.stepPrompt(taskText: "x", moveSummaries: manyMoves, pageText: longPage)
        #expect(!prompt.contains("move 18\n"))
        #expect(prompt.contains("move 30"))
        #expect(prompt.count < 12_000)
    }

    @Test func theInstructionsSayWhatNeverHappensWhileLocked() {
        let instruction = DottieLockedBrowserPlan.systemInstruction
        #expect(instruction.contains("never type a password"))
        #expect(instruction.contains("needs_screen"))
    }

    @Test func summariesSayWhatEachMoveDid() {
        #expect(DottieLockedBrowserPlan.summary(of: .click(partNumber: 1), partName: "Competitions") == "clicked [1] Competitions")
        #expect(DottieLockedBrowserPlan.summary(of: .click(partNumber: 9), partName: nil) == "clicked [9]")
        #expect(DottieLockedBrowserPlan.summary(of: .type(partNumber: 2, text: "knee", pressesReturn: true), partName: "Search")
                == "typed \"knee\" into [2] Search and pressed Return")
        #expect(DottieLockedBrowserPlan.summary(of: .open(address: "kaggle.com"), partName: nil) == "opened kaggle.com")
        #expect(DottieLockedBrowserPlan.summary(of: .scroll(goesDown: false), partName: nil) == "scrolled up")
        #expect(DottieLockedBrowserPlan.summary(of: .back, partName: nil) == "went back")
        #expect(DottieLockedBrowserPlan.summary(of: .done(answer: "312th"), partName: nil) == "done: 312th")
        #expect(DottieLockedBrowserPlan.summary(of: .needsTheScreen(reason: "Excel"), partName: nil) == "needs the screen: Excel")
    }

    @Test func addressesGetHttps() {
        #expect(DottieLockedBrowserPlan.normalizedAddress("kaggle.com") == "https://kaggle.com")
        #expect(DottieLockedBrowserPlan.normalizedAddress("http://localhost:3000") == "http://localhost:3000")
    }

    @Test func theHandOverNoteKeepsTheJobAndWhatWasDone() {
        let moves = (1...10).map { "move \($0)" }
        let handedOver = DottieLockedBrowserPlan.handOverText(taskText: "find my rank", reason: "the mac was unlocked", moveSummaries: moves)
        #expect(handedOver.hasPrefix("find my rank"))
        #expect(handedOver.contains("the mac was unlocked"))
        #expect(handedOver.contains("move 10"))
        #expect(!handedOver.contains("move 2;"), "only the last 8 moves")
        #expect(DottieLockedBrowserPlan.handOverText(taskText: "x", reason: "y", moveSummaries: []).contains("nothing yet"))
    }
}

/// A whole locked web job's path through the pure parts: it's picked as a
/// web job, the model's answers become moves on the page's parts, a risky
/// button stops it, and the note it leaves keeps it off the browser path.
@MainActor
struct LockedBrowserJourneyTests {

    @Test func aJobGoesThroughTheBrowserAndHandsOverAtARiskyButton() {
        let taskText = "on kaggle.com search knee and delete my account"
        #expect(DottieLockedBrowserPlan.isWebJob(taskText: taskText, scriptableBrowserIsOpen: true, browserWasInFront: false))

        var moveSummaries: [String] = []
        let partNames = DottieLockedBrowserPlan.partNames(inPageText: samplePageText)

        let typeMove = DottieLockedBrowserPlan.move(fromReply: #"{"do":"type","part":2,"text":"knee","return":true}"#)
        #expect(typeMove != nil)
        if let typeMove, case .type(let partNumber, _, _) = typeMove {
            #expect(!DottieLockedBrowserPlan.isPasswordBox(partNumber: partNumber, pageText: samplePageText))
            moveSummaries.append(DottieLockedBrowserPlan.summary(of: typeMove, partName: partNames[partNumber]))
        }

        let clickMove = DottieLockedBrowserPlan.move(fromReply: #"{"do":"click","part":5}"#)
        guard case .click(let riskyPartNumber)? = clickMove else {
            Issue.record("expected a click")
            return
        }
        #expect(DottieLockedBrowserPlan.isRiskyButton(named: partNames[riskyPartNumber] ?? ""))

        let handedOver = DottieLockedBrowserPlan.handOverText(taskText: taskText, reason: "\"Delete account\" needs the user's yes", moveSummaries: moveSummaries)
        #expect(handedOver.contains("typed \"knee\" into [2] Search and pressed Return"))
        #expect(!DottieLockedBrowserPlan.isWebJob(taskText: handedOver, scriptableBrowserIsOpen: true, browserWasInFront: true))
    }

    @Test func aPasswordStopsTheJob() {
        let typeMove = DottieLockedBrowserPlan.move(fromReply: #"{"do":"type","part":4,"text":"hunter2"}"#)
        guard case .type(let partNumber, _, _)? = typeMove else {
            Issue.record("expected typing")
            return
        }
        #expect(DottieLockedBrowserPlan.isPasswordBox(partNumber: partNumber, pageText: samplePageText))
    }
}

@MainActor
struct LockedBrowserSpeedTests {

    /// Each step reads the page's parts and the model's move on the main
    /// thread; 300 steps of both stay well under a second.
    @Test func readingMovesAndPagesIsQuick() {
        let bigPageText = samplePageText + "\n" + (7...150).map { "[\($0)] link \"Result number \($0)\"" }.joined(separator: "\n")
        let startedAt = Date()
        for stepNumber in 0..<300 {
            _ = DottieLockedBrowserPlan.partNames(inPageText: bigPageText)
            _ = DottieLockedBrowserPlan.move(fromReply: "{\"do\":\"click\",\"part\":\(stepNumber % 150 + 1)}")
            _ = DottieLockedBrowserPlan.isWebJob(taskText: "search youtube for lofi \(stepNumber)", scriptableBrowserIsOpen: true, browserWasInFront: false)
        }
        #expect(Date().timeIntervalSince(startedAt) < 3)
    }
}
