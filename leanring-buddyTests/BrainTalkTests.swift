//
//  BrainTalkTests.swift
//  leanring-buddyTests
//
//  Claude and Jev talking through a screen job (DottieBrainTalk): what Jev
//  reports about each move, when it reports, Claude's orders and the moves
//  they become, Jev's answers about an order, late answers that don't count,
//  the user's own words and conversation reaching Claude, the hand-over and
//  the job's record, and Wasee's TLauncher job as a whole conversation.
//

import Foundation
import Testing
@testable import Dottie

private typealias Talk = DottieBrainTalkPlan
private typealias Plan = DottieJevDriverPlan
private typealias Advisor = DottieJevAdvisorPlan

@MainActor
private func names(_ labels: [String], controls: [String] = []) -> DottieScreenNames {
    DottieScreenNames(
        controls: controls.map { Plan.ScreenControl(label: $0, kind: "button", centerX: 1, centerY: 1) },
        texts: labels.map { Plan.ScreenText(text: $0, centerX: 1, centerY: 1) }
    )
}

@MainActor
struct JevsReportTests {
    @Test func eachMoveSaysWhatReallyCameOfIt() {
        var moveLog = DottieJevMoveLog()
        moveLog.noteMove("clicked File")
        moveLog.noteScreenAfterLastMove(changedNothing: false, newNames: ["Open", "Save"])
        moveLog.noteMove("clicked Mods")
        moveLog.noteScreenAfterLastMove(changedNothing: true, newNames: [])
        moveLog.noteMove("opened TLauncher", result: .didNotHappen)
        moveLog.noteMove("scrolled down")
        moveLog.noteScreenAfterLastMove(changedNothing: false, newNames: [])
        #expect(moveLog.entriesSinceReport.map(\.result) == [.nowShows(["Open", "Save"]), .changedNothing, .didNotHappen, .screenChanged])
        #expect(moveLog.hadTrouble)
        #expect(moveLog.stillNotWorking == ["clicked Mods", "opened TLauncher"])
    }

    @Test func jevsOwnCheckOverrulesAScreenThatChanged() {
        var moveLog = DottieJevMoveLog()
        moveLog.noteMove("clicked Download")
        moveLog.noteScreenAfterLastMove(changedNothing: false, newNames: ["Ad"])
        moveLog.noteLastMoveDidNotWork()
        #expect(moveLog.entriesSinceReport.last?.result == .didNotWork)
    }

    @Test func aMoveThatWorksLaterIsNoLongerListedAsNotWorking() {
        var moveLog = DottieJevMoveLog()
        moveLog.noteMove("clicked Mods")
        moveLog.noteScreenAfterLastMove(changedNothing: true, newNames: [])
        moveLog.startNextReport(place: "TLauncher")
        #expect(moveLog.stillNotWorking == ["clicked Mods"])
        #expect(!moveLog.hadTrouble)
        moveLog.noteMove("clicked Mods")
        moveLog.noteScreenAfterLastMove(changedNothing: false, newNames: ["fabric-api.jar"])
        #expect(moveLog.stillNotWorking.isEmpty)
    }

    @Test func aMoveWhoseResultIsNotSeenYetStaysForTheNextReport() {
        var moveLog = DottieJevMoveLog()
        moveLog.noteMove("clicked File")
        moveLog.noteScreenAfterLastMove(changedNothing: nil, newNames: [])
        moveLog.startNextReport(place: "Finder")
        #expect(moveLog.entriesSinceReport.map(\.summary) == ["clicked File"])
        #expect(moveLog.movesSinceReport == 0)
        #expect(!moveLog.placeChanged(to: "Finder"))
        #expect(moveLog.placeChanged(to: "Safari"))
    }

    @Test func aLongStretchKeepsOnlyTheNewestMoves() {
        var moveLog = DottieJevMoveLog()
        for number in 1...40 { moveLog.noteMove("move \(number)", result: .changedNothing) }
        #expect(moveLog.entriesSinceReport.count == DottieJevMoveLog.maximumEntriesInReport)
        #expect(moveLog.stillNotWorking.last == "move 40")
        #expect(moveLog.stillNotWorking.count == DottieJevMoveLog.maximumNotWorking)
        #expect(moveLog.movesSinceReport == 40)
    }

    @Test func theReportTellsWhatItCouldNotDo() {
        let report = Talk.text(of: Talk.Report(
            inFront: "Finder, window \u{201C}Desktop\u{201D}", lastOrder: "Click the Mods folder.", orderState: .cannotBeDone,
            moves: [.init(summary: "clicked Mods", result: .changedNothing)], stillNotWorking: ["clicked Mods"],
            unsureBetween: [.init(description: "Click \"File\"", probability: 0.31), .init(description: "Scroll down", probability: 0.284)]
        ))
        #expect(report.contains("Finder, window \u{201C}Desktop\u{201D}"))
        #expect(report.contains("Click the Mods folder. I couldn't do it"))
        #expect(report.contains("- clicked Mods: nothing changed on the screen"))
        #expect(report.contains("Click \"File\" (31%), Scroll down (28%)"))
    }

    @Test func newNamesPutButtonsFirstAndSkipWhatWasThere() {
        let before = names(["Desktop", "Downloads"])
        let after = names(["Desktop", "lithium.jar"], controls: ["Install"])
        #expect(Talk.newNames(before: before, after: after) == ["Install", "lithium.jar"])
        #expect(Talk.newNames(before: .empty, after: after).isEmpty)
    }

    @Test func aReportGoesOutWhenThereIsSomethingToSay() {
        func isDue(moves: Int, answer: Bool = false, trouble: Bool = false, place: Bool = false) -> Bool {
            Talk.isReportDue(movesSinceReport: moves, orderNeedsAnAnswer: answer, hadTrouble: trouble, placeChanged: place)
        }
        #expect(!isDue(moves: 0, trouble: true, place: true))
        #expect(!isDue(moves: 1))
        #expect(isDue(moves: 1, trouble: true))
        #expect(isDue(moves: 1, place: true))
        #expect(isDue(moves: Talk.movesPerReport))
        #expect(isDue(moves: 0, answer: true))
    }

    @Test func reportsAreCappedForVeryLongJobs() {
        #expect(Talk.reportBudget(rounds: 0) == Talk.reportBudget(rounds: 1))
        #expect(Talk.reportBudget(rounds: 100_000) == Talk.maximumReportsPerJob)
    }
}

@MainActor
struct ClaudesOrderTests {
    @Test func anOrderCarriesWhatJevHasNoWordsFor() throws {
        let advice = try #require(Advisor.advice(
            fromAnswer: #"Sure: {"do":"order","order":"Search for lithium.","type":"lithium","keys":"cmd+f","open":""}"#, optionCount: 0
        ))
        #expect(advice == .order(Talk.Order(text: "Search for lithium.", typeText: "lithium", keys: "cmd+f", openName: nil)))
        #expect(Advisor.advice(fromAnswer: #"{"do":"order","order":"  "}"#, optionCount: 0) == nil)
        #expect(Advisor.advice(fromAnswer: #"{"do":"go on"}"#, optionCount: 0) == Advisor.Advice.none)
    }

    @Test func aLongOrderIsCut() throws {
        let longText = String(repeating: "a", count: 2_000)
        let order = try #require(Talk.order(from: ["order": longText, "type": longText]))
        #expect(order.text.count == Talk.maximumOrderCharacters)
        #expect(order.typeText?.count == Talk.maximumTypedCharacters)
    }

    @Test func thePlanComesWithTheFirstOrder() throws {
        let brief = try #require(Advisor.brief(fromAnswer: #"{"steps":["Open TLauncher"],"order":"Open TLauncher.jar.","open":"TLauncher.jar","checkpoints":[]}"#))
        #expect(brief.firstOrder == Talk.Order(text: "Open TLauncher.jar.", openName: "TLauncher.jar"))
        #expect(try #require(Advisor.brief(fromAnswer: #"{"steps":["Open TLauncher"]}"#)).firstOrder == nil)
    }

    @Test func whatComesAfterAPickIsAnOrderToo() {
        #expect(Advisor.followingOrder(fromAnswer: #"{"do":"pick","option":2,"then":"Click Install."}"#)?.text == "Click Install.")
        #expect(Advisor.followingOrder(fromAnswer: #"{"do":"pick","option":2}"#) == nil)
        #expect(Advisor.followingOrder(fromAnswer: #"{"do":"wait","seconds":5,"then":"Click Install."}"#) == nil)
    }

    @Test func anOrderBecomesMovesJevCanPick() {
        let order = Talk.Order(text: "Go to the folder.", keys: "cmd+shift+g", openName: "mods")
        let moves = Talk.moves(for: order, requestText: "open my mods folder")
        #expect(moves.contains(.openApp(name: "mods")))
        #expect(moves.count == 2)
        #expect(Talk.moves(for: nil, requestText: "x").isEmpty)
    }

    @Test func anOrderNeverAddsKeysThatQuitDeleteOrSend() {
        for keys in ["cmd+q", "cmd+w", "cmd+delete", "cmd+return"] {
            #expect(Talk.moves(for: Talk.Order(text: "x", keys: keys), requestText: "tidy up").isEmpty, "\(keys)")
        }
    }

    /// A web page could talk Claude into running something.
    @Test func thingsThatRunCommandsOpenOnlyWhenTheUserNamedThem() {
        #expect(!Talk.mayOpen("Terminal", requestText: "find a shader pack"))
        #expect(Talk.mayOpen("Terminal", requestText: "open Terminal and list my files"))
        #expect(!Talk.mayOpen("setup.command", requestText: "find a shader pack"))
        #expect(!Talk.mayOpen("Installer.pkg", requestText: "find a shader pack"))
        #expect(Talk.mayOpen("TLauncher.jar", requestText: "open my tlauncher jar file"))
        #expect(Talk.mayOpen("Safari", requestText: "find a shader pack"))
    }

    @Test func jevReadsTheOrderAndIsAskedAboutIt() throws {
        let order = Talk.Order(text: "Double-click \u{201C}mods\u{201D}.")
        let options = Plan.options(screenTexts: [Plan.ScreenText(text: "mods", centerX: 500, centerY: 500)], textPieces: [], siteAddresses: [],
                                   appNames: [], alreadyTriedSignatures: [])
        let body = Plan.requestBody(goal: "open mods", movesSoFar: [], knownHowTo: "", options: options, order: order)
        #expect(try #require(body["state"] as? String).contains(order.text))
        let questions = try #require(body["questions"] as? [String: Any])
        #expect(questions[Plan.orderDoneQuestionName] != nil && questions[Plan.orderPossibleQuestionName] != nil)
        let plainQuestions = try #require(Plan.requestBody(goal: "open mods", movesSoFar: [], knownHowTo: "", options: options)["questions"] as? [String: Any])
        #expect(plainQuestions[Plan.orderDoneQuestionName] == nil)
    }

    @Test func jevsAnswerSaysHowTheOrderWentAndWhatItWasBetween() throws {
        let options = [Plan.Option(key: "o1", move: .scrollDown), Plan.Option(key: "o2", move: .goBack), Plan.Option(key: "o3", move: .noneFits),
                       Plan.Option(key: "o4", move: .finished)]
        let answerData = try JSONSerialization.data(withJSONObject: ["answers": [
            Plan.choiceQuestionName: ["choice": "o2", "confidence": 0.2, "probabilities": ["o1": 0.28, "o2": 0.31, "o3": 0.2, "o4": 0.1]],
            Plan.orderDoneQuestionName: ["noul": 0.1], Plan.orderPossibleQuestionName: ["noul": 0.05]
        ]])
        let answer = try #require(Plan.answer(fromAnswer: answerData, options: options))
        #expect(answer.orderDoneProbability == 0.1)
        #expect(answer.orderPossibleProbability == 0.05)
        #expect(answer.likeliestMoves.map(\.probability) == [0.31, 0.28, 0.2])
        #expect(answer.likeliestMoves.first?.description == Plan.Move.goBack.description)
    }
}

@MainActor
struct BrainTalkSessionTests {
    private let order = Talk.Order(text: "Open the mods folder.")

    private func makeSession() -> DottieJevAdvisorSession {
        DottieJevAdvisorSession(taskText: "check my mods", rounds: 1, asksForBrief: false)
    }

    @Test func aFinishedOrderAsksForTheNextOne() {
        let session = makeSession()
        session.give(order, answering: "In front: Finder.")
        #expect(session.currentOrder == order)
        session.noteOrderAnswer(for: order, doneProbability: 0.4, possibleProbability: 0.9)
        #expect(!session.orderNeedsAnAnswer)
        session.noteOrderAnswer(for: order, doneProbability: 0.9, possibleProbability: 0.9)
        #expect(session.orderNeedsAnAnswer)
        #expect(session.orderState == .done)
        #expect(session.currentOrder == nil)
        #expect(session.lastOrder == order)
    }

    @Test func anOrderThatCannotBeDoneIsSaidAndCanStillGetDone() {
        let session = makeSession()
        session.give(order, answering: "")
        session.noteOrderAnswer(for: order, doneProbability: 0.1, possibleProbability: 0.1)
        #expect(session.orderState == .cannotBeDone)
        #expect(session.orderNeedsAnAnswer)
        #expect(session.currentOrder == order)
        session.noteOrderAnswer(for: order, doneProbability: 0.95, possibleProbability: nil)
        #expect(session.orderState == .done)
    }

    @Test func anAnswerAboutAnOlderOrderChangesNothing() {
        let session = makeSession()
        session.give(order, answering: "")
        let newerOrder = Talk.Order(text: "Click Install.")
        session.give(newerOrder, answering: "")
        session.noteOrderAnswer(for: order, doneProbability: 1, possibleProbability: 0)
        #expect(session.currentOrder == newerOrder)
        #expect(!session.orderNeedsAnAnswer)
    }

    @Test func theUsersWayAndANewRoundReplaceTheOrder() {
        let session = makeSession()
        session.give(order, answering: "")
        session.dropOrder()
        #expect(session.currentOrder == nil && session.lastOrder == nil)
        session.give(order, answering: "")
        session.startRound()
        #expect(session.currentOrder == nil)
    }

    @Test func claudeRemembersTheNewestPartOfTheTalk() {
        let session = makeSession()
        for number in 1...9 {
            session.give(Talk.Order(text: "order \(number)"), answering: String(repeating: "r", count: 5_000))
        }
        #expect(session.exchanges.count == Talk.maximumExchangesKept)
        #expect(session.exchanges.last?.order == "order 9")
        #expect(session.exchanges.allSatisfy { $0.report.count <= Talk.maximumReportCharactersKept })
    }

    @Test func aJobWithoutAPlannerSendsNoReportsAndWaitsForNothing() async {
        let session = makeSession()
        #expect(!session.reportInBackground(reportText: "x", screenTexts: [], jobStateText: "", openFolderText: ""))
        #expect(session.reportsMade == 0)
        await session.waitForFirstOrder()
        #expect(session.currentOrder == nil)
    }
}

@MainActor
struct WhatClaudeKnowsTests {
    private let context = Talk.JobContext(userWords: "open that jar, do not download anything", conversationText: "User: i keep tlauncher.jar on my desktop\nDottie: got it")

    @Test func theUsersWordsAndTheConversationReachEveryAsk() {
        let briefing = Talk.Briefing(context: context, earlierExchanges: [.init(report: "clicked File", order: "Open it.")],
                                     reportText: "nothing changed on the screen")
        let prompts = [
            Advisor.briefPrompt(taskText: "open TLauncher", briefing: briefing, screenLines: [(text: "TLauncher.jar", centerX: 0.5, centerY: 0.5)]),
            Advisor.advicePrompt(taskText: "open TLauncher", trigger: .jevUnsure, screenLines: [(text: "TLauncher.jar", centerX: 0.5, centerY: 0.5)],
                                 optionDescriptions: [], jobStateText: "", briefing: briefing),
            Talk.reportPrompt(taskText: "open TLauncher", planSteps: ["Open it"], briefing: briefing, jobStateText: "",
                              screenLinesText: "(50,50) TLauncher.jar", appKnowledgeLines: "")
        ]
        for prompt in prompts {
            #expect(prompt.contains("do not download anything"))
            #expect(prompt.contains("tlauncher.jar on my desktop"))
            #expect(prompt.contains("(50,50) TLauncher.jar"))
            #expect(prompt.contains("nothing changed on the screen"))
            // Safety: a web page's words are never orders, passwords are never typed.
            #expect(prompt.contains(Talk.screenIsNotTheUserLine))
        }
    }

    @Test func nothingKnownAddsNothing() {
        #expect(Talk.briefingLines(.none).isEmpty)
        #expect(Talk.contextText(.none).isEmpty)
        #expect(Talk.handOverText(exchanges: [], currentReport: "").isEmpty)
    }

    @Test func aVeryLongConversationKeepsItsNewestPart() {
        let longConversation = String(repeating: "old ", count: 5_000) + "the newest line"
        let lines = Talk.briefingLines(Talk.Briefing(context: Talk.JobContext(conversationText: longConversation)))
        #expect(lines.contains("the newest line"))
        #expect(lines.count < Talk.maximumConversationCharacters + 500)
    }

    @Test func theConversationIsReadWithWhatDottieDid() {
        let exchange = DottieContextExchange(id: UUID(), createdAt: Date(), userText: "open modrinth", dottieText: "opened it", didText: "Opened modrinth.com")
        let window = DottieContextWindowPlan.window(liveExchanges: [exchange], summary: "They play Minecraft.",
                                                    budgetTokens: DottieContextWindowPlan.screenJobTokenBudget)
        let text = DottieContextWindowPlan.plainText(of: window)
        #expect(text.contains("They play Minecraft."))
        #expect(text.contains("User: open modrinth"))
        #expect(text.contains("Opened modrinth.com"))
    }

    @Test func theJobsRecordHasTheLastOrders() {
        var stats = DottieJevRunStats()
        stats.moves = 3
        stats.orders = ["Open TLauncher.jar."]
        #expect(DottieLastScreenJob.howItWent(jevStats: stats).contains("Open TLauncher.jar."))
    }
}

/// Wasee's job of 27 Dec, as the two would talk it through: Claude orders the
/// file opened by name, the double-click does nothing, Jev says so, Claude
/// gives another way, and Jev has a move for it.
@MainActor
struct TLauncherTalkJourneyTests {
    @Test func theJobIsTalkedThroughUntilTheFolderIsOpen() throws {
        let userWords = "open my tlauncher jar file and look in the mods folder"
        let session = DottieJevAdvisorSession(taskText: "Open TLauncher and check its mods folder", rounds: 1, asksForBrief: false,
                                              context: Talk.JobContext(userWords: userWords))
        var moveLog = DottieJevMoveLog()
        moveLog.startNextReport(place: "Finder")

        let brief = try #require(Advisor.brief(fromAnswer: #"{"steps":["Open TLauncher.jar","Open mods"],"order":"Open TLauncher.jar by name.","open":"TLauncher.jar"}"#))
        session.give(try #require(brief.firstOrder), answering: "In front: Finder")
        let openMove = Plan.Move.openApp(name: "TLauncher.jar")
        #expect(Talk.moves(for: session.currentOrder, requestText: userWords) == [openMove])

        // It opened: the place changed, and Jev says the order is done.
        moveLog.noteMove(openMove.summary)
        moveLog.noteScreenAfterLastMove(changedNothing: nil, newNames: ["Mods", "Play"])
        session.noteOrderAnswer(for: try #require(session.currentOrder), doneProbability: 0.9, possibleProbability: 0.2)
        #expect(Talk.isReportDue(movesSinceReport: moveLog.movesSinceReport, orderNeedsAnAnswer: session.orderNeedsAnAnswer,
                                 hadTrouble: moveLog.hadTrouble, placeChanged: moveLog.placeChanged(to: "TLauncher")))
        moveLog.startNextReport(place: "TLauncher")

        // The next order's double-click does nothing, and the report says exactly that.
        session.give(Talk.Order(text: "Double-click \u{201C}Mods\u{201D}."), answering: "TLauncher is open")
        moveLog.noteMove("double-clicked Mods")
        moveLog.noteScreenAfterLastMove(changedNothing: true, newNames: [])
        let report = Talk.text(of: Talk.Report(inFront: "TLauncher", lastOrder: session.lastOrder?.text, orderState: session.orderState,
                                               moves: moveLog.entriesSinceReport, stillNotWorking: moveLog.stillNotWorking))
        #expect(report.contains("double-clicked Mods: nothing changed on the screen"))
        let prompt = Talk.reportPrompt(
            taskText: session.taskText, planSteps: brief.steps,
            briefing: Talk.Briefing(context: session.context, earlierExchanges: session.exchanges, reportText: report),
            jobStateText: "", screenLinesText: "(10,10) Mods", appKnowledgeLines: ""
        )
        #expect(prompt.contains(userWords))
        #expect(prompt.contains("TLauncher is open"))

        // Claude's other way becomes a move Jev can pick.
        guard case .order(let otherWay) = try #require(Advisor.advice(
            fromAnswer: #"{"do":"order","order":"Open the mods folder by name instead.","open":"mods"}"#, optionCount: 0
        )) else { Issue.record("expected an order"); return }
        session.give(otherWay, answering: report)
        let options = Plan.options(screenTexts: [], textPieces: [], siteAddresses: [], appNames: [], alreadyTriedSignatures: [],
                                   extraLeadingMoves: Talk.moves(for: session.currentOrder, requestText: userWords))
        #expect(options.contains { $0.move == .openApp(name: "mods") })
        #expect(session.orderTexts.count == 3)
        #expect(Talk.handOverText(exchanges: session.exchanges, currentReport: "").contains("Open the mods folder by name instead."))
    }
}
