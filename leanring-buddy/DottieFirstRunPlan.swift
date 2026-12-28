//
//  DottieFirstRunPlan.swift
//  leanring-buddy
//
//  The pure parts of the revamp's first run (design step 8, flow A in
//  98f-flows.js): the pages in order (Pick a plan, Welcome, Let me see and help, Dottie
//  will reopen, Pick a voice, Learn your apps, Say hi), the five must-have permissions with
//  the reason each is asked for, which one the Allow button asks for next,
//  and where to pick up after macOS reopens Dottie for Screen Recording.
//  Foundation only, so it can be unit tested.
//

import Foundation

enum DottieFirstRunPlan {
    enum Page: String, CaseIterable, Sendable {
        case plans
        case welcome
        case permissions
        case reopenNotice
        case voice
        case learnApps
        case sayHi
    }

    /// The five permissions Dottie can't work without, in the order she asks.
    enum MustHavePermission: String, CaseIterable, Sendable {
        case accessibility
        case screenRecording
        case microphone
        case speechRecognition
        case inputMonitoring

        var title: String {
            switch self {
            case .accessibility: return "Accessibility"
            case .screenRecording: return "Screen Recording"
            case .microphone: return "Microphone"
            case .speechRecognition: return "Speech Recognition"
            case .inputMonitoring: return "Input Monitoring"
            }
        }

        var reason: String {
            switch self {
            case .accessibility: return "To click and type for you"
            case .screenRecording: return "To see what you see"
            case .microphone: return "To hear you"
            case .speechRecognition: return "To turn speech into text"
            case .inputMonitoring: return "For the talk shortcut"
            }
        }
    }

    /// The first must-have that isn't allowed yet, or nil when all are.
    static func nextPermissionToAsk(allowed allowedPermissions: Set<MustHavePermission>) -> MustHavePermission? {
        MustHavePermission.allCases.first { !allowedPermissions.contains($0) }
    }

    /// "Allow the first one", "Allow the next one", or nil once all are allowed.
    static func allowButtonTitle(allowed allowedPermissions: Set<MustHavePermission>) -> String? {
        guard nextPermissionToAsk(allowed: allowedPermissions) != nil else { return nil }
        return allowedPermissions.isEmpty ? "Allow the first one" : "Allow the next one"
    }

    /// Where the Allow button goes: macOS quits and reopens Dottie after
    /// Screen Recording, so the reopen page comes first, once.
    static func pageForAllowing(allowed allowedPermissions: Set<MustHavePermission>, hasSeenReopenNotice: Bool) -> Page {
        if nextPermissionToAsk(allowed: allowedPermissions) == .screenRecording, !hasSeenReopenNotice {
            return .reopenNotice
        }
        return .permissions
    }

    /// The page after this one's main button.
    static func page(after page: Page) -> Page? {
        switch page {
        case .plans: return .welcome
        case .welcome: return .permissions
        case .permissions: return .voice
        case .reopenNotice: return .permissions
        case .voice: return .learnApps
        case .learnApps: return .sayHi
        case .sayHi: return nil
        }
    }

    /// The plans page goes by itself once the account has a paid plan: just
    /// paid in the browser, or from before.
    static func skipsPlansPage(plan: DottieAccountPlan.AccountPlanName) -> Bool {
        plan != .free
    }

    static let savedPageDefaultsKey = "firstRunSavedPage"

    /// Where first run opens: back where the user was (macOS reopens Dottie
    /// mid-way for Screen Recording), but never on the reopen page itself.
    static func startPage(savedPageName: String?) -> Page {
        guard let savedPageName, let savedPage = Page(rawValue: savedPageName) else { return .plans }
        return savedPage == .reopenNotice ? .permissions : savedPage
    }

    /// A talk shortcut key cap as the design draws it: "ctrl" → "⌃ control",
    /// "left option" → "⌥ left option"; a plain key stays as it is.
    static func keyCapTitle(forLabel keyLabel: String) -> String {
        let symbolsByModifierName: [(name: String, symbol: String, spokenName: String)] = [
            ("ctrl", "\u{2303}", "control"), ("option", "\u{2325}", "option"), ("shift", "\u{21E7}", "shift"), ("cmd", "\u{2318}", "command")
        ]
        for modifier in symbolsByModifierName where keyLabel == modifier.name || keyLabel.hasSuffix(" " + modifier.name) {
            let sidePrefix = keyLabel.dropLast(modifier.name.count)
            return "\(modifier.symbol) \(sidePrefix)\(modifier.spokenName)"
        }
        return keyLabel
    }
}
