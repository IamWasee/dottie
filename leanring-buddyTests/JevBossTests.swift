//
//  JevBossTests.swift
//  leanring-buddyTests
//
//  Claude as Jev's boss with no arms (Wasee, 3 Dec): why Jev was unsure,
//  Jev rechecking itself, the boss seeing the screen and giving one move or
//  asking the user, answering a question job from the screen's words, and
//  the stuck and hand-over totals in Home → Admin (old reports still load).
//

import Foundation
import Testing
@testable import Dottie

@MainActor
struct JevBossTests {
    private typealias Boss = DottieJevBossPlan
    private typealias Plan = DottieJevDriverPlan
    private typealias Advisor = DottieJevAdvisorPlan

    private let clickInbox = Plan.Move.click(label: "Inbox", centerX: 100, centerY: 200)

    // MARK: Why Jev was unsure

    @Test func noneFitsIsItsOwnReason() {
        let answer = Plan.Answer(move: .noneFits, probability: 0.9, confidence: 0.9, doneProbability: 0.1)
        #expect(Boss.unsureReason(for: answer) == .noneFits)
    }

    @Test func aGuessIsLowConfidence() {
        let answer = Plan.Answer(move: clickInbox, probability: 0.1, confidence: 0.05, doneProbability: 0.1)
        #expect(Boss.unsureReason(for: answer) == .lowConfidence)
    }

    @Test func doneWhileTheDoneCheckSaysNoIsADoneGuess() {
        let answer = Plan.Answer(move: .finished, probability: 0.9, confidence: 0.9, doneProbability: 0.2)
        #expect(Boss.unsureReason(for: answer) == .doneGuess)
    }

    @Test func aHardToUndoMoveWithoutAClearPickIsRisky() {
        let drag = Plan.Answer(move: .drag(fromLabel: "a", fromX: 0, fromY: 0, toLabel: "b", toX: 1, toY: 1), probability: 0.3, confidence: 0.6, doneProbability: 0.1)
        #expect(Boss.unsureReason(for: drag) == .riskyMove)
    }

    @Test func endingARoundBeforeItStartedHasItsReason() {
        let answer = Plan.Answer(move: .finishedRound, probability: 0.9, confidence: 0.9, doneProbability: 0.1)
        #expect(Boss.unsureReason(for: answer, hasRoundsLeft: true, roundHasMoves: false) == .roundNotStarted)
    }

    @Test func aSurePickHasNoUnsureReason() {
        let answer = Plan.Answer(move: clickInbox, probability: 0.8, confidence: 0.7, doneProbability: 0.1)
        #expect(Boss.unsureReason(for: answer) == nil)
    }

    @Test func everyUnsureDecisionGetsAReason() {
        // The reasons follow the driver's own decision exactly.
        let moves: [Plan.Move] = [clickInbox, .noneFits, .finished, .finishedRound, .scrollDown,
                                  .releaseMouseOn(label: "Trash", centerX: 900, centerY: 900)]
        for move in moves {
            for probability in [0.05, 0.3, 0.9] {
                for doneProbability in [0.1, 0.6, 0.9] {
                    let answer = Plan.Answer(move: move, probability: probability, confidence: probability, doneProbability: doneProbability)
                    let isUnsure = Plan.decision(for: answer, heldMouseAt: (centerX: 100, centerY: 100)) == .unsure
                    let hasReason = Boss.unsureReason(for: answer, heldMouseAt: (centerX: 100, centerY: 100)) != nil
                    #expect(isUnsure == hasReason)
                }
            }
        }
    }

    // MARK: 1. Jev rechecks itself

    @Test func theRecheckGoesInJevsNextAsk() throws {
        let options = Plan.options(screenTexts: [], textPieces: [], siteAddresses: [], appNames: [], alreadyTriedSignatures: [])
        let body = Plan.requestBody(goal: "archive the newest email", movesSoFar: ["opened Mail"], knownHowTo: "", options: options,
                                    recheckLine: Boss.recheckLine)
        let state = try #require(body["state"] as? String)
        #expect(state.contains("Look again before you pick"))
        let plainBody = Plan.requestBody(goal: "archive the newest email", movesSoFar: [], knownHowTo: "", options: options)
        let plainState = try #require(plainBody["state"] as? String)
        #expect(!plainState.contains("Look again before you pick"))
    }

    // MARK: 2. The boss gives the one move

    @Test func aStuckJevGetsTheBossWhoMustGiveAMoveOrAsk() {
        let prompt = Advisor.advicePrompt(taskText: "add a patient", trigger: .jevUnsure, screenLines: [], optionDescriptions: ["click Patient"], jobStateText: "")
        #expect(prompt.contains("You are Jev's boss"))
        #expect(prompt.contains("can't act on a note"))
        #expect(prompt.contains(#""do":"ask""#))
        let checkpointPrompt = Advisor.advicePrompt(taskText: "add a patient", trigger: .userHint("use the menu"), screenLines: [], optionDescriptions: [], jobStateText: "")
        #expect(!checkpointPrompt.contains("You are Jev's boss"))
    }

    @Test func theBossCanAskTheUser() {
        #expect(Advisor.advice(fromAnswer: #"{"do":"ask","question":"Which patient should I open?"}"#, optionCount: 3)
                == .ask(question: "Which patient should I open?"))
        #expect(Advisor.advice(fromAnswer: #"{"do":"ask","question":"   "}"#, optionCount: 3) == nil)
        #expect(Advisor.advice(fromAnswer: #"{"do":"ask"}"#, optionCount: 3) == nil)
        let longQuestion = String(repeating: "why ", count: 100)
        if case .ask(let question) = Advisor.advice(fromAnswer: #"{"do":"ask","question":"\#(longQuestion)"}"#, optionCount: 3) {
            #expect(question.count <= Boss.maximumQuestionCharacters)
        } else {
            Issue.record("expected a question")
        }
    }

    @Test func aQuestionThatCameBackWhileJevWentOnIsNotAsked() {
        // Only the boss, waited for, puts a question to the user.
        #expect(Advisor.use(of: .askUser(question: "Which one?"), askedOnSameScreen: true, currentOptions: []) == .nothing)
    }

    // MARK: 3. Asking the user

    @Test func theFallbackQuestionNamesTheJobShortly() {
        let question = Boss.fallbackQuestion(taskText: "add three new patients named Jane, John and Ali with their birthdays from the email")
        #expect(question.hasPrefix("I'm stuck on \"add three new patients"))
        #expect(question.contains("…"))
        #expect(question.count < 160)
    }

    @Test func theUsersAnswerIsWhatJevReadsNext() {
        let note = Boss.userAnswerNote(question: "Which patient?", answer: "the second one, Jane Doe")
        #expect(note.contains("Which patient?"))
        #expect(note.contains("the second one, Jane Doe"))
        let longNote = Boss.userAnswerNote(question: "q", answer: String(repeating: "a", count: 2000))
        #expect(longNote.count < 600)
    }

    // MARK: Answering a question job from the screen

    @Test func theScreenAnswerPromptHasTheQuestionAndTheScreensWords() {
        let prompt = Boss.screenAnswerPrompt(taskText: "what's my rank on the RSNA knee competition",
                                             screenLines: [(text: "Your rank: 312th", centerX: 0.5, centerY: 0.2), (text: "Leaderboard", centerX: 0.1, centerY: 0.1)])
        #expect(prompt.contains("what's my rank"))
        #expect(prompt.contains("Your rank: 312th"))
        // Top to bottom.
        let leaderboardIndex = prompt.range(of: "Leaderboard")?.lowerBound
        let rankIndex = prompt.range(of: "Your rank")?.lowerBound
        #expect(leaderboardIndex != nil && rankIndex != nil && leaderboardIndex! < rankIndex!)
        #expect(prompt.contains(#""found":false"#))
    }

    @Test func aFoundAnswerIsSaidAndAMissingOneHandsOver() {
        #expect(Boss.screenAnswer(fromAnswer: #"{"found":true,"answer":"Your rank is 312th."}"#) == "Your rank is 312th.")
        #expect(Boss.screenAnswer(fromAnswer: #"Here: {"found":true,"answer":"  It's 14°C.  "}"#) == "It's 14°C.")
        #expect(Boss.screenAnswer(fromAnswer: #"{"found":false}"#) == nil)
        #expect(Boss.screenAnswer(fromAnswer: #"{"found":true,"answer":""}"#) == nil)
        #expect(Boss.screenAnswer(fromAnswer: "no json") == nil)
    }

    // MARK: Totals in Home → Admin

    private func report(handOver: DottieJevStuckReason?, stuck: [DottieJevStuckReason: Int] = [:], boss: Int = 0, bossMoves: Int = 0,
                        asked: Int = 0, answered: Int = 0, fromScreen: Bool = false, rechecks: Int = 0) -> DottieJobReport {
        var stats = DottieJevRunStats()
        stats.handOverReason = handOver
        stats.stuckReasons = stuck
        stats.bossCalls = boss
        stats.bossMoves = bossMoves
        stats.userQuestions = asked
        stats.userAnswers = answered
        stats.answeredFromScreen = fromScreen
        stats.rechecks = rechecks
        var jobReport = DottieJobReport()
        jobReport.addJevRun(stats)
        return jobReport
    }

    @Test func handOversAndStuckMomentsAreCountedByReason() {
        let reports = [
            report(handOver: .screenUnchanged, stuck: [.screenUnchanged: 2], boss: 1),
            report(handOver: .screenUnchanged, stuck: [.screenUnchanged: 1, .noneFits: 1], boss: 2, bossMoves: 1, asked: 1),
            report(handOver: nil, stuck: [.lowConfidence: 1], boss: 1, bossMoves: 1, rechecks: 1),
            report(handOver: nil, fromScreen: true),
            report(handOver: .questionNotAnswered, asked: 1, answered: 1)
        ]
        let totals = Boss.totals(of: reports)
        #expect(totals.jobs == 5)
        #expect(totals.handOvers == [.screenUnchanged: 2, .questionNotAnswered: 1])
        #expect(totals.stuckMoments == [.screenUnchanged: 3, .noneFits: 1, .lowConfidence: 1])
        #expect(totals.bossCalls == 4 && totals.bossMoves == 2)
        #expect(totals.questionsAsked == 2 && totals.questionsAnswered == 1)
        #expect(totals.answeredFromScreen == 1 && totals.rechecks == 1)
        let text = Boss.totalsText(totals)
        #expect(text.contains("Dottie handed over 3 of 5 jobs: moves didn't change the screen 2, the answer wasn't on the screen 1."))
        #expect(text.contains("Stuck moments: moves didn't change the screen 3"))
        #expect(text.contains("gave her 2 moves"))
        #expect(text.contains("answered 1 questions from the screen"))
    }

    @Test func noReportsSaySo() {
        #expect(Boss.totalsText(Boss.totals(of: [])) == "No screen jobs reported yet.")
    }

    @Test func reportsSavedBeforeStillLoadAndCountNothing() throws {
        let oldReportData = try JSONEncoder().encode(DottieJobReport())
        let oldReportText = String(decoding: oldReportData, as: UTF8.self)
        #expect(!oldReportText.contains("handOverReason"))
        let loadedReport = try JSONDecoder().decode(DottieJobReport.self, from: oldReportData)
        #expect(loadedReport.handOverReason == nil && loadedReport.stuckReasons == nil)
        let totals = Boss.totals(of: [loadedReport])
        #expect(totals.handOvers.isEmpty && totals.bossCalls == 0)
    }

    @Test func aReportKeepsItsReasonsThroughASave() throws {
        let savedReport = report(handOver: .stepChecksFailed, stuck: [.stepChecksFailed: 2], boss: 1)
        let loadedReport = try JSONDecoder().decode(DottieJobReport.self, from: JSONEncoder().encode(savedReport))
        #expect(loadedReport.handOverReason == "stepChecksFailed")
        #expect(loadedReport.stuckReasons == ["stepChecksFailed": 2])
        #expect(loadedReport.bossCalls == 1)
    }

    @Test func theLogLineSaysWhyAJobWasHandedOver() {
        let line = DottieAppMemoryTrial.logLine(report(handOver: .noneFits))
        #expect(line.hasSuffix(", handed over: none of the moves fit"))
        #expect(!DottieAppMemoryTrial.logLine(report(handOver: nil)).contains("handed over"))
    }

    @Test func everyReasonHasATitle() {
        for reason in DottieJevStuckReason.allCases {
            #expect(!reason.title.isEmpty)
        }
    }

    // MARK: Speed

    @Test func countingAFullReportListIsQuick() {
        let reports = (0..<300).map { index in
            report(handOver: index % 3 == 0 ? .screenUnchanged : nil, stuck: [.noneFits: 1, .lowConfidence: index % 4], boss: 1)
        }
        let startedAt = Date()
        for _ in 0..<50 {
            _ = Boss.totalsText(Boss.totals(of: reports))
        }
        // Drawn with Home → Admin: 50 redraws of 300 reports well under a second.
        #expect(Date().timeIntervalSince(startedAt) < 2)
    }
}
