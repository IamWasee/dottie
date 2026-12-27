//
//  WatchCountdownTests.swift
//  leanring-buddyTests
//
//  A watch that runs out its time must still learn (Wasee, 23 Dec: "watch
//  me" saved no lesson). Stopping a watch cancels its countdown, and the
//  learning runs in the countdown's own task, so these check that the
//  cancel never reaches the learning, that a watch stopped early doesn't
//  learn twice, and which failed asks are tried again.
//

import Foundation
import Testing
@testable import Dottie

@MainActor
struct WatchCountdownTests {
    /// What the countdown's work noted, in order.
    private final class Notes {
        var lines: [String] = []
    }

    /// Waits until `condition` holds, five seconds at most.
    private func wait(until condition: @MainActor () -> Bool) async {
        for _ in 0..<500 where !condition() {
            try? await Task.sleep(nanoseconds: 10_000_000)
        }
    }

    @Test func learningSurvivesTheCancelThatStopsTheWatch() async {
        let countdown = DottieWatchCountdown()
        let notes = Notes()
        countdown.start(seconds: 0.01) {
            // What stopping a watch does first.
            countdown.cancel()
            // A model request throws straight away in a cancelled task, as this sleep does.
            do {
                try await Task.sleep(nanoseconds: 20_000_000)
                notes.lines.append("learned")
            } catch {
                notes.lines.append("request cancelled")
            }
        }
        await wait { !notes.lines.isEmpty }
        #expect(notes.lines == ["learned"])
    }

    @Test func aWatchStoppedEarlyDoesNotLearnAgainWhenItsTimeComes() async {
        let countdown = DottieWatchCountdown()
        let notes = Notes()
        countdown.start(seconds: 0.01) { notes.lines.append("learned twice") }
        countdown.cancel()
        // A later countdown running out shows the stopped one's time has passed too.
        let laterCountdown = DottieWatchCountdown()
        laterCountdown.start(seconds: 0.05) { notes.lines.append("later watch") }
        await wait { notes.lines.contains("later watch") }
        #expect(notes.lines == ["later watch"])
    }

    @Test func aNewCountdownReplacesTheOneBefore() async {
        let countdown = DottieWatchCountdown()
        let notes = Notes()
        // The first would run out well before the second, so it would be noted first.
        countdown.start(seconds: 0.01) { notes.lines.append("first") }
        countdown.start(seconds: 0.05) { notes.lines.append("second") }
        await wait { notes.lines.contains("second") }
        #expect(notes.lines == ["second"])
    }

    @Test func aWatchCanStartWhileTheOneBeforeIsStillLearning() async {
        let countdown = DottieWatchCountdown()
        let notes = Notes()
        countdown.start(seconds: 0.01) {
            countdown.cancel()
            countdown.start(seconds: 0.01) { notes.lines.append("second watch") }
            // Still learning until the second watch is done, however slow the Mac is.
            await wait { notes.lines.contains("second watch") }
            notes.lines.append(Task.isCancelled ? "first was cancelled" : "first learned")
        }
        await wait { notes.lines.count == 2 }
        #expect(notes.lines == ["second watch", "first learned"])
    }

    @Test func onlyPassingFailuresAreAskedAgain() {
        #expect(DottieWatchPlan.isWorthAskingAgain(after: .noConnection))
        #expect(DottieWatchPlan.isWorthAskingAgain(after: .unreadable))
        #expect(DottieWatchPlan.isWorthAskingAgain(after: .refused(statusCode: 503)))
        for statusCode in [0, 401, 403, 413, 426, 429] {
            #expect(!DottieWatchPlan.isWorthAskingAgain(after: .refused(statusCode: statusCode)))
        }
        #expect(!DottieWatchPlan.isWorthAskingAgain(after: .understood(["name": "Move a note"])))
    }
}
