//
//  GameplayInputScopeTests.swift
//  leanring-buddyTests
//
//  A gameplay recording writes keys down only for the game: not for Dottie,
//  not for an app the user switches to halfway through.
//

import Foundation
import Testing
@testable import Dottie

struct GameplayInputScopeTests {

    private func app(_ processIdentifier: Int32, _ name: String, isDottie: Bool = false, openedLater: Bool = false) -> DottieGameplayInputScope.FrontApp {
        DottieGameplayInputScope.FrontApp(processIdentifier: processIdentifier, name: name, isDottie: isDottie, openedAfterRecordingStarted: openedLater)
    }

    @Test func keysTypedInAnotherAppAreLeftOutUntilTheGameIsBack() {
        var scope = DottieGameplayInputScope(appInFrontAtStart: app(1, "Roblox"))
        #expect(scope.isRecordedAppInFront)
        scope.appCameToFront(app(2, "Messages"), isRecordedAppStillRunning: true)
        #expect(!scope.isRecordedAppInFront)
        scope.appCameToFront(app(3, "Safari", openedLater: true), isRecordedAppStillRunning: true)
        #expect(!scope.isRecordedAppInFront)
        scope.appCameToFront(app(1, "Roblox"), isRecordedAppStillRunning: true)
        #expect(scope.isRecordedAppInFront)
        #expect(scope.recordedAppName == "Roblox")
    }

    @Test func startedFromDottieTheNextAppIsTheGame() {
        var scope = DottieGameplayInputScope(appInFrontAtStart: app(9, "Dottie", isDottie: true))
        #expect(!scope.isRecordedAppInFront)
        scope.appCameToFront(app(1, "Roblox"), isRecordedAppStillRunning: false)
        #expect(scope.isRecordedAppInFront)
        scope.appCameToFront(app(9, "Dottie", isDottie: true), isRecordedAppStillRunning: true)
        #expect(!scope.isRecordedAppInFront)
    }

    @Test func aLauncherThatQuitHandsOverToTheGameItStarted() {
        var scope = DottieGameplayInputScope(appInFrontAtStart: app(1, "TLauncher"))
        // An app that was already open isn't the game.
        scope.appCameToFront(app(2, "Mail"), isRecordedAppStillRunning: false)
        #expect(!scope.isRecordedAppInFront)
        scope.appCameToFront(app(3, "java", openedLater: true), isRecordedAppStillRunning: false)
        #expect(scope.isRecordedAppInFront)
        #expect(scope.recordedAppName == "java")
    }
}
