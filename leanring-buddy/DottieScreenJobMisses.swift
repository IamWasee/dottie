//
//  DottieScreenJobMisses.swift
//  leanring-buddy
//
//  Clicks that did nothing stay remembered: for the whole job, and for the
//  next try at the same job. Wasee's Minecraft job (27 Dec) clicked the same
//  search box 11 times over three tries, because what had been struck off
//  was forgotten whenever the screen changed a little, the user gave a tip
//  or the job was asked for again. Also decides when a finish is too
//  doubtful to be kept as a way that works. Foundation only, so it can be
//  unit tested.
//

import Foundation

/// The clicks of one job that did nothing.
nonisolated struct DottieJobMissedClicks: Equatable {
    static let missesToStrikeOff = 2

    private var missCountsBySignature: [String: Int] = [:]
    /// The screen check and Jev's own check can both report one move.
    private var lastCountedMoveNumber: Int?

    /// `earlierSignatures`: what did nothing in the last try at this job.
    /// Each gets one more go, since the screen may be different now.
    init(earlierSignatures: Set<String> = []) {
        for signature in earlierSignatures { missCountsBySignature[signature] = Self.missesToStrikeOff - 1 }
    }

    /// Scrolling, keys and typing are repeated for good reasons; clicking
    /// the same thing that did nothing isn't.
    private static func isAClick(_ signature: String) -> Bool {
        ["click:", "doubleclick:", "rightclick:", "hover:"].contains { signature.hasPrefix($0) }
    }

    /// Returns whether it was counted.
    @discardableResult
    mutating func noteMiss(_ signature: String, moveNumber: Int) -> Bool {
        guard Self.isAClick(signature), lastCountedMoveNumber != moveNumber else { return false }
        lastCountedMoveNumber = moveNumber
        missCountsBySignature[signature, default: 0] += 1
        return true
    }

    /// It did something after all, so its earlier misses don't count.
    mutating func noteWorked(_ signature: String) {
        missCountsBySignature[signature] = nil
    }

    /// Not offered again in this job, whatever the screen or the tips.
    var struckOff: Set<String> {
        Set(missCountsBySignature.filter { $0.value >= Self.missesToStrikeOff }.keys)
    }
}

/// The last try at a job that didn't finish, for when it's asked again.
nonisolated struct DottieEarlierTry: Equatable {
    static let rememberedForSeconds: TimeInterval = 30 * 60
    private static let similarityThatMeansTheSameJob = 0.5
    private static let maximumClicksNamed = 8

    let taskText: String
    var lastMoveAt: Date
    /// What did nothing, by the move's signature, in plain words.
    var missedClicks: [String: String] = [:]

    func isSameJob(as otherTaskText: String, now: Date) -> Bool {
        now.timeIntervalSince(lastMoveAt) <= Self.rememberedForSeconds
            && DottieTaskMatching.taskSimilarity(taskText, otherTaskText) >= Self.similarityThatMeansTheSameJob
    }

    /// What Jev and the step model read as the next try starts.
    var note: String {
        guard !missedClicks.isEmpty else { return "" }
        let clicks = missedClicks.values.sorted().prefix(Self.maximumClicksNamed).joined(separator: "; ")
        return "The last try at this same job didn't get done. These did nothing: \(clicks). Don't do them again: check the right app is in front, and take another way."
    }
}

@MainActor
final class DottieEarlierTries {
    static let shared = DottieEarlierTries()

    private var currentTry: DottieEarlierTry?

    /// A job starts. Returns the try before it when it was the same job and
    /// didn't finish.
    func begin(taskText: String, now: Date = Date()) -> DottieEarlierTry? {
        let earlierTry = currentTry.flatMap { $0.isSameJob(as: taskText, now: now) && !$0.missedClicks.isEmpty ? $0 : nil }
        // Three tries in a row still know what the first one tried.
        currentTry = DottieEarlierTry(taskText: taskText, lastMoveAt: now, missedClicks: earlierTry?.missedClicks ?? [:])
        return earlierTry
    }

    func noteMiss(signature: String, summary: String, now: Date = Date()) {
        currentTry?.missedClicks[signature] = summary
        currentTry?.lastMoveAt = now
    }

    func noteWorked(signature: String) {
        currentTry?.missedClicks[signature] = nil
    }

    /// The job got done: nothing to warn the next one about.
    func finished() { currentTry = nil }
}

/// Whether a finish may be kept as a way that works.
nonisolated enum DottieFinishDoubt {
    /// A finish is doubted when a check still said no after every chance to
    /// carry on was used, or the answer itself says something is left.
    static func isDoubted(saidItSucceeded: Bool, checkStillSaysNotDone: Bool, answerSaysPartIsLeft: Bool, hasRoundsLeft: Bool) -> Bool {
        !saidItSucceeded || checkStillSaysNotDone || answerSaysPartIsLeft || hasRoundsLeft
    }

    /// The answer the user hears. One that already says what's missing, or
    /// a job that says it didn't work, is left as it is.
    static func answer(_ answer: String, saidItSucceeded: Bool, checkStillSaysNotDone: Bool, answerSaysPartIsLeft: Bool) -> String {
        guard saidItSucceeded, checkStillSaysNotDone, !answerSaysPartIsLeft else { return answer }
        return answer + " I couldn't confirm every part got done, so have a quick look."
    }
}
