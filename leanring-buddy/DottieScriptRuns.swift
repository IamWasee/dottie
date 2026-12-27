//
//  DottieScriptRuns.swift
//  leanring-buddy
//
//  Remembers where a screen job stopped (safe runs, Wasee, 25 Dec). A job
//  that was stopped or got stuck after pressing "Create New Patient" and
//  was then asked for again started from the top and added the same patient
//  twice. Every final button a job presses (save, create, send, delete) is
//  written down as it's pressed and dropped when the job finishes; asked
//  for the same job again within a day, Dottie asks whether to carry on or
//  start over, and without an answer she never repeats what's done.
//

import Foundation

/// A screen job that pressed something final and hasn't finished.
struct DottieUnfinishedRun: Codable, Equatable {
    let request: String
    /// The final buttons it pressed, in order.
    var pressedButtons: [String]
    /// The round of a repeated job it was on, from 1.
    var round: Int
    var lastPressedAt: Date
}

enum DottieScriptRunsPlan {
    static let maximumRuns = 20
    static let maximumButtonsKept = 200
    static let keptForSeconds: TimeInterval = 24 * 60 * 60

    private static func isSameRequest(_ first: String, _ second: String) -> Bool {
        DottieAppMemoryPlan.comparableWords(first) == DottieAppMemoryPlan.comparableWords(second)
    }

    static func runs(_ runs: [DottieUnfinishedRun], notingButton label: String, forRequest request: String, round: Int, now: Date) -> [DottieUnfinishedRun] {
        var run = unfinishedRun(forRequest: request, in: runs, now: now)
            ?? DottieUnfinishedRun(request: request, pressedButtons: [], round: round, lastPressedAt: now)
        run.pressedButtons = Array((run.pressedButtons + [label]).suffix(maximumButtonsKept))
        run.round = max(run.round, round)
        run.lastPressedAt = now
        let otherRuns = runs.filter { !isSameRequest($0.request, request) && now.timeIntervalSince($0.lastPressedAt) < keptForSeconds }
        return Array((otherRuns + [run]).suffix(maximumRuns))
    }

    static func runs(_ runs: [DottieUnfinishedRun], notingRound round: Int, forRequest request: String) -> [DottieUnfinishedRun] {
        runs.map { run in
            guard isSameRequest(run.request, request) else { return run }
            var updatedRun = run
            updatedRun.round = max(run.round, round)
            return updatedRun
        }
    }

    static func runs(_ runs: [DottieUnfinishedRun], withoutRequest request: String) -> [DottieUnfinishedRun] {
        runs.filter { !isSameRequest($0.request, request) }
    }

    static func unfinishedRun(forRequest request: String, in runs: [DottieUnfinishedRun], now: Date) -> DottieUnfinishedRun? {
        runs.last { isSameRequest($0.request, request) && !$0.pressedButtons.isEmpty && now.timeIntervalSince($0.lastPressedAt) < keptForSeconds }
    }

    static func question(about run: DottieUnfinishedRun, totalRounds: Int) -> String {
        let place = totalRounds > 1 ? " on \(run.round) of \(totalRounds)" : ""
        return "Last time this stopped\(place) after I pressed “\(run.pressedButtons.last ?? "")”. Should I carry on from there, or start over?"
    }

    static func saysStartOver(_ answer: String) -> Bool {
        let words = " " + DottieAppMemoryPlan.comparableWords(answer) + " "
        let refusals = [" don t start", " dont start", " do not start", " not from the start"]
        guard !refusals.contains(where: words.contains) else { return false }
        return [" start over ", " start again ", " start from the ", " from the start ", " from the beginning ", " restart ", " from scratch ", " fresh "]
            .contains(where: words.contains)
    }

    /// The job's memory for carrying on: the rounds before the one it
    /// stopped on count as done, and what it pressed counts as moves.
    static func memory(carryingOn run: DottieUnfinishedRun, taskText: String) -> DottieJobMemory {
        var jobMemory = DottieJobMemory(taskText: taskText)
        for _ in 1..<max(1, min(run.round, jobMemory.totalRounds)) {
            jobMemory.noteMove("done in the earlier run")
            jobMemory.finishRound()
        }
        jobMemory.noteMove("the earlier run pressed \"\(run.pressedButtons.last ?? "")\"")
        return jobMemory
    }

    static func note(carryingOn run: DottieUnfinishedRun) -> String {
        let pressedList = run.pressedButtons.suffix(6).map { "\"\($0)\"" }.joined(separator: ", ")
        return "This same job was started earlier and stopped before it was done. It already pressed: \(pressedList). "
            + "Look at what's already there first, and carry on with what's missing. Never create, send or delete the same thing twice."
    }
}

@MainActor
final class DottieScriptRuns {
    static let shared = DottieScriptRuns()

    private var runs: [DottieUnfinishedRun]
    private let fileURL: URL
    /// The round the running job is on.
    private var currentRound = 1

    private init() {
        let applicationSupportURL = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        fileURL = applicationSupportURL.appendingPathComponent("Dottie/AppTasks/unfinished-runs.json")
        runs = DottieFileLoader.load([DottieUnfinishedRun].self, from: fileURL) ?? []
    }

    func unfinishedRun(forRequest request: String) -> DottieUnfinishedRun? {
        currentRound = 1
        return DottieScriptRunsPlan.unfinishedRun(forRequest: request, in: runs, now: Date())
    }

    /// Written down as it's pressed, so a crash or a stop doesn't lose it.
    func noteClick(label: String, request: String?) {
        guard let request, DottieScriptRecordCheck.isFinalButton(label) else { return }
        runs = DottieScriptRunsPlan.runs(runs, notingButton: label, forRequest: request, round: currentRound, now: Date())
        save()
    }

    func noteRound(_ round: Int, request: String) {
        currentRound = round
        let updatedRuns = DottieScriptRunsPlan.runs(runs, notingRound: round, forRequest: request)
        guard updatedRuns != runs else { return }
        runs = updatedRuns
        save()
    }

    /// The job finished, or the user wants it from the start.
    func forget(request: String) {
        let remainingRuns = DottieScriptRunsPlan.runs(runs, withoutRequest: request)
        guard remainingRuns != runs else { return }
        runs = remainingRuns
        save()
    }

    func forgetAll() {
        runs = []
        save()
    }

    private func save() {
        guard let runsData = try? JSONEncoder().encode(runs) else { return }
        try? FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        DottieFileSaver.save(runsData, to: fileURL)
    }
}
