//
//  ScriptRunsTests.swift
//  leanring-buddyTests
//
//  Remembering where a screen job stopped: the final buttons it pressed
//  are kept for a day, asked about when the same job comes again, and a
//  job that carries on starts at the round it stopped on.
//

import Foundation
import Testing
@testable import Dottie

@MainActor
struct ScriptRunsTests {
    private typealias Plan = DottieScriptRunsPlan
    private let request = "Add 3 new patients: Jane Doe, 02/03/1985; John Smith, 04/05/1990; Ann Lee, 06/07/1992"
    private let startedAt = Date(timeIntervalSince1970: 1_000_000)

    private func stoppedRuns(round: Int = 1) -> [DottieUnfinishedRun] {
        Plan.runs([], notingButton: "Create New Patient", forRequest: request, round: round, now: startedAt)
    }

    @Test func aPressedFinalButtonIsKept() {
        let run = Plan.unfinishedRun(forRequest: request.uppercased(), in: stoppedRuns(), now: startedAt.addingTimeInterval(60))
        #expect(run?.pressedButtons == ["Create New Patient"])
        #expect(run?.round == 1)
    }

    @Test func anotherRequestOrAnOldRunIsNotAskedAbout() {
        #expect(Plan.unfinishedRun(forRequest: "add patient Bob Ray", in: stoppedRuns(), now: startedAt) == nil)
        #expect(Plan.unfinishedRun(forRequest: request, in: stoppedRuns(), now: startedAt.addingTimeInterval(Plan.keptForSeconds + 1)) == nil)
    }

    @Test func moreButtonsAndRoundsAddToTheSameRun() {
        var runs = Plan.runs(stoppedRuns(), notingButton: "Confirm", forRequest: request, round: 1, now: startedAt)
        runs = Plan.runs(runs, notingRound: 2, forRequest: request)
        #expect(runs.count == 1)
        #expect(runs[0].pressedButtons == ["Create New Patient", "Confirm"])
        #expect(runs[0].round == 2)
        #expect(Plan.runs(runs, notingRound: 1, forRequest: request)[0].round == 2)
    }

    @Test func aFinishedJobIsForgotten() {
        #expect(Plan.runs(stoppedRuns(), withoutRequest: request).isEmpty)
        #expect(Plan.runs(stoppedRuns(), withoutRequest: "something else").count == 1)
    }

    @Test func onlyTheNewestRunsAreKept() {
        var runs: [DottieUnfinishedRun] = []
        for number in 0..<40 {
            runs = Plan.runs(runs, notingButton: "Save", forRequest: "job \(number)", round: 1, now: startedAt)
        }
        #expect(runs.count == Plan.maximumRuns)
        #expect(runs.last?.request == "job 39")
    }

    @Test func theQuestionSaysWhereItStopped() {
        let run = stoppedRuns(round: 2)[0]
        #expect(Plan.question(about: run, totalRounds: 3).contains("on 2 of 3"))
        #expect(Plan.question(about: run, totalRounds: 3).contains("Create New Patient"))
        #expect(!Plan.question(about: run, totalRounds: 1).contains(" of "))
    }

    @Test func onlyStartOverStartsOver() {
        #expect(Plan.saysStartOver("start over"))
        #expect(Plan.saysStartOver("do it from the beginning please"))
        #expect(!Plan.saysStartOver("carry on"))
        #expect(!Plan.saysStartOver("don't start over"))
        #expect(!Plan.saysStartOver("yes"))
    }

    @Test func journeyAStoppedListCarriesOnAtItsRound() {
        let run = stoppedRuns(round: 2)[0]
        let memory = Plan.memory(carryingOn: run, taskText: request)
        #expect(memory.totalRounds == 3)
        #expect(memory.currentRound == 2)
        #expect(memory.totalMovesNoted > 0)
        #expect(Plan.note(carryingOn: run).contains("Never create, send or delete the same thing twice"))
    }

    @Test func aSingleJobCarriesOnWithWhatItPressed() {
        let run = DottieUnfinishedRun(request: "add patient Jane Doe", pressedButtons: ["Create"], round: 1, lastPressedAt: startedAt)
        let memory = Plan.memory(carryingOn: run, taskText: run.request)
        #expect(memory.currentRound == 1)
        #expect(memory.movesThisRound.contains { $0.contains("Create") })
    }

    @Test func runsAreSavedAsTheyAre() throws {
        let runs = stoppedRuns(round: 2)
        #expect(try JSONDecoder().decode([DottieUnfinishedRun].self, from: JSONEncoder().encode(runs)) == runs)
    }
}
