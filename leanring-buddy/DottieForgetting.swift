//
//  DottieForgetting.swift
//  leanring-buddy
//
//  Forgetting in one go. What Dottie learns about an app or site is kept in
//  many places (pages, tasks, guide, how-tos, lessons, notes, replays, tips,
//  corrections, learned shortcuts, the timeline), and Forget used to reach
//  only some of them, so a forgotten site's typed names stayed in a replay
//  or a tip. Every store is asked here, by one rule for what belongs to a
//  place. What the user made themselves (Smart Replays, "when I say"
//  shortcuts, skills, gameplay recordings) always stays.
//

import Foundation

/// Decides what belongs to the app or site being forgotten.
struct DottieForgottenPlace: Equatable {
    /// A site's host or an app's bundle identifier, lowercased.
    let placeKey: String
    let appName: String

    init(placeKey: String, appName: String) {
        self.placeKey = placeKey.lowercased()
        // A site learned through a browser can carry the browser's name, and
        // forgetting the site must not take the whole browser with it.
        let isBrowserNameOnASite = DottieBrowser.knownBrowserNames.contains(appName)
            && !DottieBrowser.knownBrowserIdentifiers.contains(placeKey.lowercased())
        self.appName = isBrowserNameOnASite ? "" : appName.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Something noted with where it happened: a replay, a timeline entry.
    func isWhere(address: String?, bundleIdentifier: String?) -> Bool {
        let siteHost = address.flatMap { $0.isEmpty ? nil : Self.host(of: $0) }
        guard siteHost != nil || bundleIdentifier != nil else { return false }
        return DottieAppTaskPlan.placeKey(siteHost: siteHost, bundleIdentifier: bundleIdentifier ?? "") == placeKey
    }

    /// Something noted only with an app's name. For a site that name is the
    /// browser's, so its address in the words decides instead.
    func isAbout(recordedAppName: String?, text: String) -> Bool {
        if let recordedAppName, !appName.isEmpty, recordedAppName.caseInsensitiveCompare(appName) == .orderedSame { return true }
        return namesTheAddress(text)
    }

    /// A learned shortcut's steps that open this site, or this app by name.
    func isOpened(byStepWithArguments arguments: [String: String]) -> Bool {
        arguments.values.contains { value in
            if namesTheAddress(value) { return true }
            guard !appName.isEmpty else { return false }
            let words = value.lowercased()
            return ["open", "launch", "activate", "quit", "close"].contains { words == "\($0) \(appName.lowercased())" }
                || words.contains("application \"\(appName.lowercased())\"")
        }
    }

    /// "kaggle.com" in "go to www.kaggle.com/rank", but not in "notkaggle.com".
    private func namesTheAddress(_ text: String) -> Bool {
        guard placeKey.contains(".") else { return false }
        let pattern = "(?<![a-z0-9-])" + NSRegularExpression.escapedPattern(for: placeKey) + "(?![a-z0-9-]|\\.[a-z0-9])"
        return text.lowercased().range(of: pattern, options: .regularExpression) != nil
    }

    private static func host(of address: String) -> String? {
        URL(string: address.contains("://") ? address : "https://" + address)?.host
    }
}

@MainActor
enum DottieForgetting {
    /// Everything Dottie learned about one app or site, everywhere.
    static func forget(placeKey: String, appName: String) {
        let place = DottieForgottenPlace(placeKey: placeKey, appName: appName)
        DottieAppNotes.shared.forgetEverything(aboutPlace: placeKey)
        DottieAppLessons.shared.forget(appName: place.appName)
        DottieGettingStarted.shared.forgetJob(inPlace: placeKey)
        DottieScreenLessons.shared.forget(place)
        for replay in DottieReplayStore.shared.replays where place.isWhere(address: replay.siteHost, bundleIdentifier: replay.appBundleIdentifier) {
            DottieReplayStore.shared.forget(replay.id)
        }
        DottieLearnedShortcutStore.shared.forgetLearned(about: place)
        let episodeIDs = DottieEpisodicMemory.shared.episodes
            .filter { place.isWhere(address: $0.url, bundleIdentifier: $0.bundleIdentifier) }
            .map(\.id)
        DottieEpisodicMemory.shared.delete(Set(episodeIDs))
        DottieLog.notice("🧠 Forgot one app or site everywhere, as the user asked")
    }

    /// Home → Brain's Forget everything: what Dottie knows about the user
    /// and all she learned by working, with the records of her jobs.
    static func forgetEverythingLearned(brain: DottieBrain) {
        brain.forgetEverything()
        DottieAppMemory.shared.forgetAll()
        DottieAppTasks.shared.forgetAll()
        DottieAppGuides.shared.forgetAll()
        DottieAppNotes.shared.forgetAll()
        DottieWatchAndLearn.shared.forgetAll()
        DottieLessons.shared.forgetAll()
        DottieGettingStarted.shared.forgetJob(inPlace: nil)
        DottieAppLessons.shared.forgetAll()
        DottieScreenLessons.shared.forgetAll()
        DottieReplayStore.shared.forgetAll()
        DottieLearnedShortcutStore.shared.forgetLearned(about: nil)
        DottieJobReports.shared.forgetAll()
        DottieScriptRuns.shared.forgetAll()
        removeJobRecords()
        DottieLog.notice("🧠 Forgot everything learned, as the user asked")
    }

    /// The pictures of clicks and the long jobs' ledgers, which can show
    /// what was on screen or typed. Both folders are made again when needed.
    private static func removeJobRecords() {
        guard let applicationSupportURL = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else { return }
        for folderName in ["ClickChecks", "JobLedgers"] {
            try? FileManager.default.removeItem(at: applicationSupportURL.appendingPathComponent("Dottie/\(folderName)", isDirectory: true))
        }
    }
}
