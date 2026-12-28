//
//  DottieGameplayInputScope.swift
//  leanring-buddy
//
//  Which app a gameplay recording may write keys and clicks down for: the
//  game, and nothing else. The recorder used to log every key pressed on the
//  whole Mac while it ran, so a message or a password typed in another app
//  halfway through ended up in the recording. Foundation only, so it can be
//  unit tested.
//

import Foundation

nonisolated struct DottieGameplayInputScope: Equatable {
    /// An app coming to the front.
    struct FrontApp: Equatable {
        let processIdentifier: Int32
        let name: String
        /// Dottie herself is never the game.
        let isDottie: Bool
        /// A game a launcher starts opens after the recording did.
        let openedAfterRecordingStarted: Bool
    }

    /// The app the recording is about: the one in front when it started, or
    /// the first one to come forward when Dottie was in front.
    private(set) var recordedProcessIdentifier: Int32?
    private(set) var recordedAppName: String?
    private(set) var isRecordedAppInFront = false

    init(appInFrontAtStart: FrontApp?) {
        if let appInFrontAtStart {
            appCameToFront(appInFrontAtStart, isRecordedAppStillRunning: false)
        }
    }

    /// `isRecordedAppStillRunning`: a launcher that quits hands over to the
    /// game it started; while the recorded app runs, nothing replaces it.
    mutating func appCameToFront(_ frontApp: FrontApp, isRecordedAppStillRunning: Bool) {
        let mayBecomeTheRecordedApp = recordedProcessIdentifier == nil
            || (!isRecordedAppStillRunning && frontApp.openedAfterRecordingStarted)
        if !frontApp.isDottie, mayBecomeTheRecordedApp {
            recordedProcessIdentifier = frontApp.processIdentifier
            recordedAppName = frontApp.name
        }
        isRecordedAppInFront = frontApp.processIdentifier == recordedProcessIdentifier
    }
}
