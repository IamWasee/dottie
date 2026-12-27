//
//  DottieExtraFeatures.swift
//  leanring-buddy
//
//  The features that don't help Dottie work in an app or learn one: the
//  smart home, games and levels, the code editor, gameplay recording and
//  the human auto typer. The teardown (27 Dec) found about 7,900 lines of
//  them beside the real job, so they're hidden, not deleted: their pages
//  leave Home, their tools aren't offered, and everything they saved stays
//  on disk. The owner can bring them back with one switch in Home → Admin.
//  Foundation only, so it can be unit tested.
//

import Foundation

nonisolated enum DottieExtraFeatures {
    /// Admin's "Show the extra features" switch. Off unless the owner turns it on.
    static let shownDefaultsKey = "dottieExtraFeaturesShown"

    enum Feature: CaseIterable {
        case smartHome, gamesAndLevels, codeEditor, gameplayRecording, autoTyper

        /// The voice tools that belong to it.
        var toolNames: Set<String> {
            switch self {
            case .smartHome: return ["control_device", "home_devices", "tv_task"]
            case .gamesAndLevels: return ["game", "dottie_level", "change_cursor"]
            case .codeEditor: return ["code_editor", "code_on_screen"]
            case .gameplayRecording: return ["gameplay_recording"]
            case .autoTyper: return ["auto_type"]
            }
        }

        /// Its page under More in Home's sidebar, when it has one.
        var homePageTitle: String? {
            switch self {
            case .smartHome: return "Smart Home"
            case .codeEditor: return "Code"
            case .gamesAndLevels, .gameplayRecording, .autoTyper: return nil
            }
        }
    }

    /// What shows: nothing without the switch, except a smart home the user
    /// had already set up, which would otherwise be stuck with no page.
    static func shownFeatures(switchIsOn: Bool, adminIsUnlocked: Bool, smartHomeIsSetUp: Bool) -> Set<Feature> {
        var shown: Set<Feature> = smartHomeIsSetUp ? [.smartHome] : []
        if switchIsOn { shown.formUnion([.smartHome, .gamesAndLevels, .codeEditor]) }
        // These two only ever belong to the owner.
        if adminIsUnlocked { shown.formUnion([.gameplayRecording, .autoTyper]) }
        return shown
    }

    static var shownNow: Set<Feature> {
        let adminIsUnlocked = DottieAdminMode.isUnlockedInDefaults
        return shownFeatures(
            switchIsOn: adminIsUnlocked && UserDefaults.standard.bool(forKey: shownDefaultsKey),
            adminIsUnlocked: adminIsUnlocked,
            smartHomeIsSetUp: smartHomeWasSetUp
        )
    }

    static func isShown(_ feature: Feature) -> Bool { shownNow.contains(feature) }

    static func hiddenToolNames(shown: Set<Feature>) -> Set<String> {
        Feature.allCases.filter { !shown.contains($0) }.reduce(into: Set<String>()) { $0.formUnion($1.toolNames) }
    }

    static func hiddenHomePageTitles(shown: Set<Feature>) -> Set<String> {
        Set(Feature.allCases.filter { !shown.contains($0) }.compactMap(\.homePageTitle))
    }

    /// Whether a TV, a light bridge or Home Assistant was ever added, read
    /// once from the smart home's own file as Dottie starts.
    private static let smartHomeWasSetUp: Bool = {
        guard let applicationSupportURL = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first,
              let setupData = try? Data(contentsOf: applicationSupportURL.appendingPathComponent("Dottie/home.json")) else { return false }
        return holdsASetUpDevice(setupData)
    }()

    static func holdsASetUpDevice(_ setupData: Data) -> Bool {
        guard let setup = try? JSONSerialization.jsonObject(with: setupData) as? [String: Any] else { return false }
        return setup.values.contains { value in
            if let list = value as? [Any] { return !list.isEmpty }
            if let text = value as? String { return !text.isEmpty }
            return false
        }
    }
}
