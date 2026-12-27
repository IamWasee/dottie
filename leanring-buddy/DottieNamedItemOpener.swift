//
//  DottieNamedItemOpener.swift
//  leanring-buddy
//
//  Opens an app the user keeps as a file on the Desktop or in Downloads
//  ("my tlauncher jar file"). Wasee (27 Dec) asked for TLauncher four times
//  and Dottie looked for it with Spotlight and on a web page, because only
//  the Applications folders were searched. A launcher that already has a
//  window is brought forward instead of being started a second time.
//

import AppKit
import Foundation

/// Which file a spoken name means. Pure, so it can be unit tested.
nonisolated enum DottieNamedItemPlan {
    /// Only things that run: a document with the same name is never opened as an app.
    static let runnableExtensions: Set<String> = ["app", "jar", "command"]
    private static let minimumKeyLength = 3
    /// Words said around a name ("the tlauncher jar file").
    private static let wordsAroundAName: Set<String> = ["the", "my", "a", "an", "jar", "file", "app", "application", "called", "named"]

    static func isRunnable(_ itemName: String) -> Bool {
        runnableExtensions.contains((itemName as NSString).pathExtension.lowercased())
    }

    /// A name as it's compared: letters and digits only, without its
    /// extension and a version or copy number at its end ("TLauncher-2.895 (1).jar" → "tlauncher").
    static func nameKey(_ name: String) -> String {
        let nameWithoutExtension = isRunnable(name) ? (name as NSString).deletingPathExtension : name
        let versionEnding = #"(?:[\s_.\-]+(?:v?\d[\d._\-]*|\(\d+\)|mac|macos|installer|setup|copy)|\s*\(\d+\))+$"#
        return nameWithoutExtension.lowercased()
            .replacingOccurrences(of: versionEnding, with: "", options: .regularExpression)
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .joined()
    }

    static func spokenKey(_ spokenName: String) -> String {
        nameKey(spokenName.lowercased().split(separator: " ").filter { !wordsAroundAName.contains(String($0)) }.joined(separator: " "))
    }

    /// The one item a spoken name means, the plainest file name first.
    static func bestItem(named spokenName: String, among itemNames: [String]) -> String? {
        let wantedKey = spokenKey(spokenName)
        guard wantedKey.count >= minimumKeyLength else { return nil }
        return itemNames
            .filter { isRunnable($0) && nameKey($0) == wantedKey }
            .min { ($0.count, $0) < ($1.count, $1) }
    }

    /// The items a longer request names anywhere in it, for Jev's "open" moves.
    static func items(namedIn requestText: String, among itemNames: [String]) -> [String] {
        let words = requestText.lowercased().components(separatedBy: CharacterSet.alphanumerics.inverted).filter { !$0.isEmpty }
        var spokenKeys = Set<String>()
        for groupLength in 1...3 where words.count >= groupLength {
            for startIndex in 0...(words.count - groupLength) {
                let group = words[startIndex..<(startIndex + groupLength)]
                if groupLength == 1, DottieTaskMatching.genericWords.contains(group[startIndex]) { continue }
                spokenKeys.insert(group.joined())
            }
        }
        return itemNames.filter { isRunnable($0) && nameKey($0).count > minimumKeyLength && spokenKeys.contains(nameKey($0)) }.sorted()
    }

    /// Whether a request talks about files at all, so the user's folders
    /// are only read (and macOS only asks about them) when it does.
    static func mentionsAFile(_ requestText: String) -> Bool {
        requestText.range(of: #"(?:\b(?:jar|desktop|downloads|file)|launcher)\b"#, options: [.regularExpression, .caseInsensitive]) != nil
    }

    /// Whether an open window belongs to the item: a jar runs as "java",
    /// so its window's title says what it is.
    static func windowBelongs(toItemNamed itemName: String, ownerName: String, windowTitle: String) -> Bool {
        let itemKey = nameKey(itemName)
        guard itemKey.count >= minimumKeyLength else { return false }
        return nameKey(ownerName) == itemKey || nameKey(windowTitle).hasPrefix(itemKey)
    }

    /// What a request or tip says to open: "no, open tlauncher first" →
    /// "tlauncher". nil when it doesn't say to open anything.
    static func thingToOpen(in text: String) -> String? {
        let askedText = DottieAskedWords.withoutLimits(text)
        let pattern = #"(?i)\b(?:open|launch|start|run)\s+(?:up\s+)?(?:(?:the|my|a|that|this)\s+)*([\p{L}\p{N}][\p{L}\p{N} ._'\-]{1,40}?)"#
            + #"(?=\s+(?:first|instead|now|please|then|and|before|from|on|in|jar|file|app|application|to|so)\b|[,;!?]|\.(?:\s|$)|\s*$)"#
        guard let expression = try? NSRegularExpression(pattern: pattern),
              let match = expression.firstMatch(in: askedText, range: NSRange(askedText.startIndex..., in: askedText)),
              let nameRange = Range(match.range(at: 1), in: askedText) else { return nil }
        return String(askedText[nameRange])
    }

    /// The same, only when opening it is the request's first step.
    static func firstThingToOpen(in requestText: String) -> String? {
        let opening = #"(?i)^\s*(?:(?:on (?:my|the) screen|hey|ok|okay|dottie|please|so|first|can you|can u|could you)[,\s]+)*(?:open|launch|start|run)\s"#
        guard requestText.range(of: opening, options: .regularExpression) != nil else { return nil }
        return thingToOpen(in: requestText)
    }
}

@MainActor
enum DottieNamedItemOpener {
    /// A launcher written in Java takes a few seconds to show its window.
    private static let secondsToWaitForItsWindow: TimeInterval = 10

    private static var foldersToSearch: [URL] {
        let homeFolderURL = FileManager.default.homeDirectoryForCurrentUser
        return ["Desktop", "Downloads", "Documents", "Applications"].map { homeFolderURL.appendingPathComponent($0) }
            + [URL(fileURLWithPath: "/Applications"), homeFolderURL]
    }

    private static func itemNames(in folderURL: URL) -> [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: folderURL.path)) ?? []).filter { !$0.hasPrefix(".") }
    }

    static func itemURL(named spokenName: String) -> URL? {
        itemURL(named: spokenName, inFolders: foldersToSearch)
    }

    static func itemURL(named spokenName: String, inFolders folderURLs: [URL]) -> URL? {
        for folderURL in folderURLs {
            if let itemName = DottieNamedItemPlan.bestItem(named: spokenName, among: itemNames(in: folderURL)) {
                return folderURL.appendingPathComponent(itemName)
            }
        }
        return nil
    }

    /// Names of the items a request talks about, as "open" moves for Jev.
    static func namesOfItems(namedIn requestText: String) -> [String] {
        guard DottieNamedItemPlan.mentionsAFile(requestText) else { return [] }
        let namedItems = foldersToSearch.flatMap { DottieNamedItemPlan.items(namedIn: requestText, among: itemNames(in: $0)) }
        var seenKeys = Set<String>()
        return namedItems
            .filter { seenKeys.insert(DottieNamedItemPlan.nameKey($0)).inserted }
            .map { ($0 as NSString).deletingPathExtension }
    }

    /// What a request or tip says to open, when it's an item Dottie can
    /// start herself and not an installed app.
    static func openableName(_ spokenName: String?) -> String? {
        guard let spokenName, DottieInstalledApps.shared.installedApp(matchingSpokenName: spokenName) == nil,
              itemURL(named: spokenName) != nil else { return nil }
        return spokenName
    }

    /// Brings the item's window forward, or starts it and waits for its window.
    static func open(_ itemURL: URL) async -> Bool {
        let itemName = itemURL.lastPathComponent
        if let runningApplication = applicationShowing(itemNamed: itemName) {
            DottieLog.notice("📂 \(itemName) is already open, bringing it forward")
            return runningApplication.activate()
        }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        do {
            _ = try await NSWorkspace.shared.open(itemURL, configuration: configuration)
        } catch {
            DottieLog.warning("⚠️ Couldn't open \(itemName): \(error.localizedDescription)")
            return false
        }
        DottieLog.notice("📂 Opened \(itemName) from the user's own folders")
        let deadline = Date().addingTimeInterval(secondsToWaitForItsWindow)
        while Date() < deadline, !Task.isCancelled {
            if let openedApplication = applicationShowing(itemNamed: itemName) {
                openedApplication.activate()
                return true
            }
            try? await Task.sleep(nanoseconds: 300_000_000)
        }
        return true
    }

    /// The app whose window is this item's. A browser tab or a Finder
    /// window with the same name isn't it.
    private static func applicationShowing(itemNamed itemName: String) -> NSRunningApplication? {
        for window in DottieScreenTaskRunner.windowSnapshot().windows.values
        where DottieNamedItemPlan.windowBelongs(toItemNamed: itemName, ownerName: window.appName, windowTitle: window.title) {
            guard let application = NSRunningApplication(processIdentifier: window.processID),
                  application.bundleIdentifier != DottieJevQuickCommands.finderBundleIdentifier,
                  !DottieBrowser.isBrowser(bundleIdentifier: application.bundleIdentifier),
                  // A note or document that happens to carry the name.
                  !(application.bundleURL?.path.contains("/Applications/") ?? false) else { continue }
            return application
        }
        return nil
    }
}
