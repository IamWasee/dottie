//
//  SpeedCheckTests.swift
//  leanring-buddyTests
//
//  The app's only speed checks (27 Dec purge: about 90 of them took 32 of
//  the suite's 36 seconds and caused most of its random failures). One per
//  piece of code that runs on every ask, every screen job step or every time
//  Home draws, and that gets slower as the screen, the answer or the script
//  gets longer. Add one here only for code like that; a small function
//  doesn't need one, and other test files hold none.
//
//  Each piece runs five times and only the fastest counts, in this thread's
//  own processor time, so the tests running beside it don't matter. Every
//  limit is ten times or more what a CI Mac needs: a check fails when the
//  code became many times slower, not when the machine is busy.
//

import CoreGraphics
import Foundation
import Testing
@testable import Dottie

@MainActor
@Suite(.serialized)
struct SpeedCheckTests {

    private func fastestMilliseconds(ofFiveRuns work: () -> Void) -> Double {
        var fastestNanoseconds = UInt64.max
        for _ in 0..<5 {
            let startNanoseconds = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
            work()
            fastestNanoseconds = min(fastestNanoseconds, clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) - startNanoseconds)
        }
        return Double(fastestNanoseconds) / 1_000_000
    }

    /// A screen packed with text, as Vision reads a full spreadsheet.
    private func packedScreenTexts(count: Int) -> [DottieJevDriverPlan.ScreenText] {
        (0..<count).map { textNumber in
            DottieJevDriverPlan.ScreenText(text: "Row \(textNumber) Smith 04/05/1990", centerX: 100, centerY: Double(textNumber) * 2.5)
        }
    }

    // MARK: Every ask

    @Test func sortingAHundredAsksBeforeTheTalker() {
        let milliseconds = fastestMilliseconds {
            for askNumber in 0..<100 {
                _ = DottieTalkerProtocol.isClearlyAnAskToDoSomething("hey dottie can you please turn on focus mode number \(askNumber)")
                _ = DottieTalkerProtocol.claimsToHaveDoneSomething("sure, i'll keep that in mind and maybe check back later \(askNumber)")
            }
        }
        #expect(milliseconds < 250, "100 asks took \(milliseconds) ms")
    }

    @Test func checkingLongAnswersForFalsePrivacyPromises() {
        let longAnswer = String(repeating: "i never look at that page, and your notes are on the left side of the screen. ", count: 25)
        let milliseconds = fastestMilliseconds {
            for _ in 0..<10 {
                _ = DottiePrivacyFacts.truthfulAnswer(longAnswer, question: "where do my notes go when i close the app?")
            }
        }
        #expect(milliseconds < 500, "10 answers took \(milliseconds) ms")
    }

    @Test func fillingTheContextWindowFromAFullConversation() {
        let longMessage = String(repeating: "word ", count: 48)
        let savedEntries = (0..<200).map { entryNumber in
            ConversationEntry(id: UUID(), createdAt: Date(timeIntervalSince1970: 1_800_000_000 + Double(entryNumber) * 60),
                              inputKind: .voice, userText: longMessage, clickyText: longMessage)
        }
        let milliseconds = fastestMilliseconds {
            let liveExchanges = DottieContextWindowPlan.liveExchanges(from: savedEntries, state: DottieContextWindowState())
            let window = DottieContextWindowPlan.window(liveExchanges: liveExchanges, summary: longMessage,
                                                        budgetTokens: DottieContextWindowPlan.requestTokenBudget)
            _ = DottieContextWindowPlan.contents(of: window)
            _ = DottieContextWindowPlan.exchangesToFold(liveExchanges: liveExchanges)
        }
        #expect(milliseconds < 50, "200 saved exchanges took \(milliseconds) ms")
    }

    @Test func readingAStreamedAnswerOfAThousandPieces() {
        let oneEvent = "data: {\"candidates\":[{\"content\":{\"parts\":[{\"text\":\"word \"}]}}]}\r\n\r\n"
        let responseData = Data(String(repeating: oneEvent, count: 1_000).utf8)
        var answerLength = 0
        let milliseconds = fastestMilliseconds {
            answerLength = GeminiServerSentEvents.text(from: responseData).count
        }
        #expect(answerLength == 5_000)
        #expect(milliseconds < 200, "1,000 pieces took \(milliseconds) ms")
    }

    @Test func checkingALongAppleScriptBeforeItRuns() {
        let longScript = String(repeating: "tell application \"Music\" to set sound volume to 40\n", count: 200)
        let milliseconds = fastestMilliseconds {
            _ = DottieMacActions.isRisky(longScript)
            _ = DottieMacActions.runsShellCommands(longScript)
        }
        #expect(milliseconds < 500, "a 200-line script took \(milliseconds) ms")
    }

    // MARK: Every screen job step

    @Test func buildingJevsQuestionFromAPackedScreen() {
        let screenTexts = packedScreenTexts(count: 300)
        let screenControls = (0..<100).map { controlNumber in
            DottieJevDriverPlan.ScreenControl(label: "Tool \(controlNumber)", kind: "button", centerX: 900, centerY: Double(controlNumber))
        }
        let taskText = "drag row 5 smith onto row 9 smith"
        let milliseconds = fastestMilliseconds {
            let options = DottieJevDriverPlan.options(
                screenTexts: DottieJevDriverPlan.clickableTexts(from: screenTexts, taskText: taskText),
                textPieces: ["smith"], siteAddresses: ["youtube.com"], appNames: ["Safari"],
                alreadyTriedSignatures: [], screenControls: screenControls, taskText: taskText, offersAppMemory: true
            )
            _ = DottieJevDriverPlan.requestBody(goal: taskText, movesSoFar: [], knownHowTo: "", options: options)
        }
        #expect(milliseconds < 200, "one Jev step took \(milliseconds) ms")
    }

    @Test func wordingJevsReportOnAPackedScreen() {
        let screenTexts = packedScreenTexts(count: 400)
        let namesBefore = DottieScreenNames(controls: [], texts: Array(screenTexts.prefix(50)))
        let namesAfter = DottieScreenNames(controls: [], texts: screenTexts)
        let milliseconds = fastestMilliseconds {
            var moveLog = DottieJevMoveLog()
            moveLog.noteMove("clicked Row 5")
            moveLog.noteScreenAfterLastMove(changedNothing: false, newNames: DottieBrainTalkPlan.newNames(before: namesBefore, after: namesAfter))
            _ = DottieBrainTalkPlan.text(of: DottieBrainTalkPlan.Report(inFront: "Safari", moves: moveLog.entriesSinceReport))
        }
        #expect(milliseconds < 50, "one report took \(milliseconds) ms")
    }

    @Test func readingABigFolderAndALongRequestOnEachStep() {
        let itemNames = (0..<3_000).map { "mod number \($0).jar" }
        let longRequest = String(repeating: "open the folder, do not download, move or delete anything, then check it. ", count: 40)
        let milliseconds = fastestMilliseconds {
            _ = DottieOpenFolderPlan.text(folderName: "mods", itemNames: itemNames)
            _ = DottieAskedWords.withoutLimits(longRequest)
        }
        #expect(milliseconds < 400, "a 3,000 item folder took \(milliseconds) ms")
    }

    @Test func doingASavedTasksStepOnAPackedScreen() throws {
        let screenTexts = packedScreenTexts(count: 400)
        let savedStep = try #require(DottieAppTaskPlan.step(
            from: .click(label: "Row 399 Smith 04/05/1990", centerX: 100, centerY: 997), pageTitle: "Sheet", requestText: "open row"
        ))
        let expectedLook = DottieScriptLook(appeared: ["First Name", "Last Name", "DOB"], timesSeen: 2)
        let milliseconds = fastestMilliseconds {
            _ = DottieAppTaskPlan.replayStep(savedStep, recordedForRequest: "open row", newRequest: "open row",
                                             screenTexts: screenTexts, screenControls: [], frontSiteHost: nil, frontAppName: nil)
            _ = DottieScriptCheckPlan.verdict(expected: expectedLook, screenNames: DottieScreenNames(controls: [], texts: screenTexts),
                                              nextTargetIsShown: false)
        }
        #expect(milliseconds < 400, "one saved step took \(milliseconds) ms")
    }

    // MARK: Every drawing, and every time Home draws

    @Test func findingADrawingsAnchorsInAFullScreenOfWords() {
        let screenLines = (0..<120).map { lineNumber in
            DottieAnchorMeasurePlan.ScreenLine(words: (0..<12).map { wordNumber in
                DottieAnchorMeasurePlan.ScreenWord(text: "word\(lineNumber)x\(wordNumber)",
                                                   frame: CGRect(x: 100 + wordNumber * 50, y: lineNumber * 18, width: 40, height: 16))
            })
        }
        let descriptions = ["the “word60x6” link", "the button labeled word119x11", "the boxed equation y = 2x + 1", "the dot labeled A"]
        let milliseconds = fastestMilliseconds {
            for description in descriptions {
                _ = DottieAnchorMeasurePlan.measuredAnchor(description: description, modelFrame: CGRect(x: 300, y: 1000, width: 40, height: 20),
                                                           screenLines: screenLines)
            }
        }
        #expect(milliseconds < 200, "4 anchors among 1,440 words took \(milliseconds) ms")
    }

    @Test func drawingAFortyStepLesson() {
        let steps: [[String: Any]] = (0..<40).map { stepNumber in
            switch stepNumber % 4 {
            case 0: return ["kind": "plot", "points": ["100,100", "900,900"], "text": "x^2 - 3"]
            case 1: return ["kind": "chart", "points": ["100,100", "900,900"], "text": "Mon: 12; Tue: 9; Wed: 15; Thu: 4"]
            case 2: return ["kind": "grid", "points": ["100,100", "900,900"], "text": "20x20"]
            default: return ["kind": "text", "points": ["100,\(stepNumber * 20)"], "text": "Step \(stepNumber): x² + 1"]
            }
        }
        let space = DottieTeaching.Space(boardRect: CGRect(x: 800, y: 100, width: 600, height: 600), anchorFrames: [:], screenPoint: { _, _ in nil })
        var drawnStepCount = 0
        let milliseconds = fastestMilliseconds {
            guard let plan = DottieTeaching.Plan(arguments: ["steps": steps]), plan.problems.isEmpty else { return }
            drawnStepCount = plan.steps.filter { step in DottieTeaching.draw(step, in: space) != nil }.count
        }
        #expect(drawnStepCount == 40)
        #expect(milliseconds < 600, "40 steps took \(milliseconds) ms")
    }

    @Test func drawingAScreenfulOfLongAnswersInHome() {
        let longAnswer = String(repeating: "- **Node:** a point that never moves. `code` and *more*\n", count: 40)
        let milliseconds = fastestMilliseconds {
            for _ in 0..<10 {
                _ = ConversationMarkdown.attributedText(from: longAnswer)
            }
        }
        #expect(milliseconds < 500, "10 long answers took \(milliseconds) ms")
    }
}
