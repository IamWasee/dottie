//
//  RiskyCountdownTests.swift
//  leanring-buddyTests
//
//  The countdown before a screen job sends, deletes, pays or quits: which
//  keys and clicks are risky, the name the notch shows, its lines, how a
//  countdown ends, and the countdown itself with Cancel and Do it now.
//

import Foundation
import Testing
@testable import Dottie

@MainActor
@Suite(.serialized)
struct RiskyCountdownTests {
    private typealias Plan = DottieRiskyCountdownPlan

    /// Waits up to two seconds for a countdown to start, so a test can never hang.
    private func waitUntilCounting(_ countdown: DottieRiskyCountdown) async {
        for _ in 0..<200 where !countdown.isCounting {
            try? await Task.sleep(nanoseconds: 10_000_000)
        }
        #expect(countdown.isCounting)
    }

    @Test func keysAreWrittenOneWay() {
        #expect(Plan.normalizedKeys("Command + Shift + W") == "cmd+shift+w")
        #expect(Plan.normalizedKeys("shift+cmd+w") == "cmd+shift+w")
        #expect(Plan.normalizedKeys("⌘+Q") == "cmd+q")
        #expect(Plan.normalizedKeys("alt+cmd+esc") == "cmd+option+escape")
        #expect(Plan.normalizedKeys("control+c") == "ctrl+c")
    }

    @Test func quittingClosingAndDeletingKeysAreRisky() {
        #expect(Plan.isRiskyKeys("cmd+q"))
        #expect(Plan.isRiskyKeys("Command+W"))
        #expect(Plan.isRiskyKeys("cmd+delete"))
        #expect(Plan.isRiskyKeys("option+cmd+escape"))
        #expect(Plan.isRiskyKeys("cmd+option+esc"))
    }

    @Test func everydayKeysAreNotRisky() {
        #expect(!Plan.isRiskyKeys("cmd+c"))
        #expect(!Plan.isRiskyKeys("cmd+t"))
        #expect(!Plan.isRiskyKeys("return"))
        #expect(!Plan.isRiskyKeys("delete"))
        #expect(!Plan.isRiskyKeys(""))
    }

    @Test func theNotchShowsTheRiskyWords() {
        #expect(Plan.shownLabel(modelLabel: "blue button", controlText: " Delete ") == "Delete")
        #expect(Plan.shownLabel(modelLabel: "Send", controlText: "Send now") == "Send")
        #expect(Plan.shownLabel(modelLabel: "  ", controlText: "Pay") == "Pay")
        #expect(Plan.shownLabel(modelLabel: String(repeating: "a", count: 80), controlText: "").count == 40)
    }

    @Test func linesCountDownAndNeverGoBelowZero() {
        #expect(Plan.countdownLine(label: "Send", secondsLeft: 5) == "Clicking \u{201C}Send\u{201D} in 5 s")
        #expect(Plan.countdownLine(label: "Send", secondsLeft: -2).hasSuffix("in 0 s"))
        #expect(Plan.keysCountdownLine(keys: "cmd+q", secondsLeft: 3) == "Pressing cmd+q in 3 s")
        #expect(Plan.keysCountdownLine(keys: "cmd+q", secondsLeft: -1).hasSuffix("in 0 s"))
    }

    @Test func aCancelTellsTheJobToStopThere() {
        let result = Plan.cancelledResult(label: "Send")
        #expect(result.hasPrefix("not done"))
        #expect(result.contains("\"Send\""))
    }

    @Test func onlyCancelStopsTheMove() {
        #expect(Plan.goesAhead(after: .timeUp))
        #expect(Plan.goesAhead(after: .doItNow))
        #expect(!Plan.goesAhead(after: .cancelled))
    }

    @Test func unsetMeansOn() {
        #expect(Plan.isSettingOn(storedValue: nil))
        #expect(!Plan.isSettingOn(storedValue: false))
    }

    /// A countdown of its own, so tests don't share answers, at the Mac.
    private func countdownAtTheMac() -> DottieRiskyCountdown {
        let countdown = DottieRiskyCountdown()
        countdown.isAway = { false }
        return countdown
    }

    @Test func safeKeysGoAheadAtOnce() async {
        let countdown = countdownAtTheMac()
        #expect(await countdown.allowRiskyKeys("cmd+c"))
        #expect(!countdown.isCounting)
    }

    @Test func doItNowEndsTheCountdownAndGoesAhead() async {
        let countdown = countdownAtTheMac()
        guard countdown.isSettingOn else { return }
        let countdownTask = Task { await countdown.allowRiskyKeys("cmd+q") }
        await waitUntilCounting(countdown)
        #expect(countdown.countdownLine?.contains("cmd+q") == true)
        #expect(!countdown.isQuestion)
        countdown.doItNow()
        #expect(await countdownTask.value)
        #expect(countdown.countdownLine == nil)
    }

    @Test func cancelStopsTheMoveAndItIsNotAskedAgain() async {
        let countdown = countdownAtTheMac()
        guard countdown.isSettingOn else { return }
        countdown.beginJob(taskText: "close the window")
        let countdownTask = Task { await countdown.allowRiskyKeys("cmd+w") }
        await waitUntilCounting(countdown)
        countdown.cancel()
        #expect(await countdownTask.value == false)
        #expect(countdown.refusedMove == "cmd+w")
        #expect(await countdown.allowRiskyKeys("cmd+w") == false)
        #expect(!countdown.isCounting)
        // The next job starts clean.
        countdown.beginJob(taskText: "something else")
        #expect(countdown.refusedMove == nil)
    }

    @Test func cancelWithNoCountdownDoesNothing() {
        DottieRiskyCountdown.shared.cancel()
        DottieRiskyCountdown.shared.doItNow()
        #expect(!DottieRiskyCountdown.shared.isCounting)
    }
}
