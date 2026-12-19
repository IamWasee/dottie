//
//  UserTakeoverTests.swift
//  leanring-buddyTests
//
//  A screen job pausing while the user uses the Mac and stopping on
//  Escape twice: whose input counts, how much pointer movement counts,
//  the quiet time before carrying on and the double Escape.
//

import Foundation
import Testing
@testable import Dottie

struct UserTakeoverTests {
    private typealias Plan = DottieUserTakeoverPlan

    @Test func onlyInputNotFromDottieIsTheUsers() {
        #expect(Plan.isFromTheUser(sourceProcessID: 0, ownProcessID: 4321))
        #expect(Plan.isFromTheUser(sourceProcessID: 999, ownProcessID: 4321))
        #expect(!Plan.isFromTheUser(sourceProcessID: 4321, ownProcessID: 4321))
    }

    @Test func clicksScrollsAndKeysAlwaysCount() {
        #expect(Plan.countsAsTakingOver(.click, movementSoFar: 0))
        #expect(Plan.countsAsTakingOver(.scroll, movementSoFar: 0))
        #expect(Plan.countsAsTakingOver(.key, movementSoFar: 0))
    }

    @Test func aTinyPointerNudgeDoesNotCount() {
        #expect(!Plan.countsAsTakingOver(.pointerMoved(distance: 2), movementSoFar: 0))
        #expect(!Plan.countsAsTakingOver(.pointerMoved(distance: -3), movementSoFar: 2))
    }

    @Test func pointerMovementAddsUpPastTheThreshold() {
        #expect(Plan.countsAsTakingOver(.pointerMoved(distance: 2), movementSoFar: 4))
        #expect(Plan.countsAsTakingOver(.pointerMoved(distance: Plan.pointerMovementThatCounts), movementSoFar: 0))
        #expect(Plan.countsAsTakingOver(.pointerMoved(distance: -10), movementSoFar: 0))
    }

    @Test func busyForTwoSecondsAfterTheLastInput() {
        let now = Date()
        #expect(!Plan.isUserBusy(lastUserInputAt: nil, now: now))
        #expect(Plan.isUserBusy(lastUserInputAt: now.addingTimeInterval(-0.5), now: now))
        #expect(Plan.isUserBusy(lastUserInputAt: now.addingTimeInterval(-1.9), now: now))
        #expect(!Plan.isUserBusy(lastUserInputAt: now.addingTimeInterval(-Plan.quietSecondsBeforeCarryingOn), now: now))
        #expect(!Plan.isUserBusy(lastUserInputAt: now.addingTimeInterval(-10), now: now))
    }

    @Test func aSecondEscapeWithinASecondStops() {
        let now = Date()
        #expect(!Plan.isSecondEscape(previousEscapeAt: nil, now: now))
        #expect(Plan.isSecondEscape(previousEscapeAt: now.addingTimeInterval(-0.3), now: now))
        #expect(Plan.isSecondEscape(previousEscapeAt: now.addingTimeInterval(-Plan.doubleEscapeSeconds), now: now))
        #expect(!Plan.isSecondEscape(previousEscapeAt: now.addingTimeInterval(-1.5), now: now))
        #expect(!Plan.isSecondEscape(previousEscapeAt: now.addingTimeInterval(1), now: now))
    }

    @Test func theNotchLinesSayWhatToDo() {
        #expect(Plan.pausedStepText.contains("paused"))
        #expect(Plan.escapeOncePausedStepText.contains("Escape again"))
    }

    @Test func unsetMeansOn() {
        #expect(Plan.isSettingOn(storedValue: nil))
        #expect(!Plan.isSettingOn(storedValue: false))
        #expect(Plan.isSettingOn(storedValue: true))
    }

    @MainActor @Test func escapeOncePausesAndTwiceStops() {
        let takeover = DottieUserTakeover.shared
        // A fresh start: an old Escape from another test can't count.
        if !takeover.noteEscape() { _ = takeover.noteEscape() }
        #expect(!takeover.noteEscape())
        #expect(takeover.lastUserInputAt != nil)
        #expect(takeover.noteEscape())
        // After stopping, the next Escape starts a new pair.
        #expect(!takeover.noteEscape())
    }

    @MainActor @Test func noJobMeansNeverBusy() {
        let takeover = DottieUserTakeover.shared
        // Tests run no screen job, so a fresh Escape doesn't make the user "busy".
        _ = takeover.noteEscape()
        #expect(!takeover.isUserBusy)
    }
}
