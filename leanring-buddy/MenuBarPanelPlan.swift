//
//  MenuBarPanelPlan.swift
//  leanring-buddy
//
//  The pure parts of the revamp's menu bar panel (design step 6,
//  70-menubar.js): the status under Dottie's name (Ready, Listening…,
//  Offline, or Ready with one thing off), which permission the banner
//  names when one is off and what it says, and the Dots row's line.
//  Foundation only, so it can be unit tested.
//

import Foundation

enum MenuBarPanelPlan {
    enum StatusLight: Equatable {
        case ready
        case busy
        case needsYou
        case off
    }

    enum VoiceActivity: Equatable {
        case idle
        case listening
        case thinking
        case speaking
    }

    struct Status: Equatable {
        let text: String
        let light: StatusLight
    }

    /// Setting up comes first; then a missing permission; then no
    /// internet; then what she's doing.
    static func status(hasCompletedOnboarding: Bool, allPermissionsGranted: Bool, isOnline: Bool, voiceActivity: VoiceActivity) -> Status {
        if !hasCompletedOnboarding { return Status(text: "Getting set up", light: .needsYou) }
        if !allPermissionsGranted { return Status(text: "Ready, with one thing off", light: .needsYou) }
        switch voiceActivity {
        case .listening: return Status(text: "Listening\u{2026}", light: .busy)
        case .thinking: return Status(text: "Thinking\u{2026}", light: .busy)
        case .speaking: return Status(text: "Talking", light: .busy)
        case .idle: return isOnline ? Status(text: "Ready", light: .ready) : Status(text: "Offline", light: .off)
        }
    }

    struct MissingPermission: Equatable {
        let title: String
        let explanation: String
    }

    /// The first permission that's off, in the order Dottie needs them most.
    static func firstMissingPermission(hasMicrophone: Bool, hasScreenRecording: Bool, hasScreenContent: Bool, hasAccessibility: Bool) -> MissingPermission? {
        if !hasMicrophone { return MissingPermission(title: "The microphone is off", explanation: "I can\u{2019}t hear you when you hold the talk keys.") }
        if !hasScreenRecording { return MissingPermission(title: "Screen Recording is off", explanation: "I can\u{2019}t see your screen to help with it.") }
        if !hasAccessibility { return MissingPermission(title: "Accessibility is off", explanation: "I can\u{2019}t click, type or move windows for you.") }
        if !hasScreenContent { return MissingPermission(title: "Screen sharing is off", explanation: "I can\u{2019}t look at the screen when you ask.") }
        return nil
    }

    /// "3 Dots working", "1 Dot needs you", "No Dots working".
    static func dotsLine(workingCount: Int, needingYouCount: Int) -> String {
        if needingYouCount > 0 { return needingYouCount == 1 ? "1 Dot needs you" : "\(needingYouCount) Dots need you" }
        if workingCount == 0 { return "No Dots working" }
        return workingCount == 1 ? "1 Dot working" : "\(workingCount) Dots working"
    }

    static let offlineBannerText = "Offline. I can still open apps and control music."
}
