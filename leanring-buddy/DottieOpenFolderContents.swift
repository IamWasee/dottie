//
//  DottieOpenFolderContents.swift
//  leanring-buddy
//
//  Everything in the folder that's open in Finder, read from the disk.
//  Dottie told Wasee (27 Dec) the mods folder "only contains bmcmod" when it
//  held five mods: the window was small and scrolled, and she read only
//  what showed. While Finder is in front, a screen job now gets the whole
//  list of names, so "do I have it" is answered from the folder itself.
//

import AppKit
import ApplicationServices
import Foundation

/// The list as the models read it. Pure, so it can be unit tested.
nonisolated enum DottieOpenFolderPlan {
    static let maximumNamesListed = 150

    static func text(folderName: String, itemNames: [String]) -> String {
        let shownNames = itemNames.filter { !$0.hasPrefix(".") }.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
        guard !shownNames.isEmpty else { return "The folder open in Finder, \"\(folderName)\", is empty." }
        let listedNames = shownNames.prefix(maximumNamesListed)
        let namesLeftOut = shownNames.count - listedNames.count
        return "The folder open in Finder, \"\(folderName)\", holds \(shownNames.count) item\(shownNames.count == 1 ? "" : "s"), read from the disk. The window may show only some of them, so go by this list: "
            + listedNames.joined(separator: "; ") + (namesLeftOut > 0 ? "; and \(namesLeftOut) more." : ".")
    }

    /// The item a label on screen means: its whole name, its name without
    /// the extension, said with words around it ("the mods folder"), or cut
    /// short by Finder ("TLauncher-2…95.jar"). nil when more than one fits.
    static func itemName(labeled label: String, among itemNames: [String]) -> String? {
        let visibleNames = itemNames.filter { !$0.hasPrefix(".") }
        let trimmedLabel = label.replacingOccurrences(of: "[\"\u{201C}\u{201D}]", with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let labelWithoutWordsAround = trimmedLabel
            .replacingOccurrences(of: #"^(?:the|my)\s+"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: #"\s+(?:folder|file|icon)$"#, with: "", options: .regularExpression)
        for wantedName in [trimmedLabel, labelWithoutWordsAround] where !wantedName.isEmpty {
            if let exactName = visibleNames.first(where: { $0.lowercased() == wantedName }) { return exactName }
            let namesWithoutExtension = visibleNames.filter { ($0 as NSString).deletingPathExtension.lowercased() == wantedName }
            if !namesWithoutExtension.isEmpty { return namesWithoutExtension.count == 1 ? namesWithoutExtension[0] : nil }
        }
        let shownEnds = labelWithoutWordsAround.replacingOccurrences(of: "...", with: "\u{2026}").components(separatedBy: "\u{2026}")
        guard shownEnds.count == 2, shownEnds[0].count >= 3 else { return nil }
        let cutShortNames = visibleNames.filter {
            $0.count >= shownEnds[0].count + shownEnds[1].count && $0.lowercased().hasPrefix(shownEnds[0]) && $0.lowercased().hasSuffix(shownEnds[1])
        }
        return cutShortNames.count == 1 ? cutShortNames[0] : nil
    }

    /// The folder a Finder window shows, from the files seen in it: their
    /// folder, when the window carries its name. Files in the sidebar are
    /// elsewhere, so they don't decide it.
    static func folderPath(windowTitle: String, itemPaths: [String], displayName: (String) -> String) -> String? {
        for itemPath in itemPaths {
            let parentPath = (itemPath as NSString).deletingLastPathComponent
            if (parentPath as NSString).lastPathComponent == windowTitle || displayName(parentPath) == windowTitle { return parentPath }
        }
        return nil
    }
}

@MainActor
enum DottieOpenFolderContents {
    /// "" unless Finder is in front with a folder open.
    static func textForFrontFolder() async -> String {
        guard let frontmostApplication = NSWorkspace.shared.frontmostApplication,
              frontmostApplication.bundleIdentifier == DottieJevQuickCommands.finderBundleIdentifier,
              let folderPath = await frontFolderPath(processIdentifier: frontmostApplication.processIdentifier),
              let itemNames = try? FileManager.default.contentsOfDirectory(atPath: folderPath) else { return "" }
        return DottieOpenFolderPlan.text(folderName: FileManager.default.displayName(atPath: folderPath), itemNames: itemNames)
    }

    /// Opens the item a double-click was aimed at while Finder is in front.
    /// Returns its name, or nil when it isn't one of the open folder's (or
    /// the Desktop's) items and the click should be made.
    static func openItem(labeled label: String) async -> String? {
        guard let frontmostApplication = NSWorkspace.shared.frontmostApplication,
              frontmostApplication.bundleIdentifier == DottieJevQuickCommands.finderBundleIdentifier else { return nil }
        // With a window open its folder decides; the Desktop only without one.
        let desktopPath = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Desktop").path
        let folderPath: String
        if let openFolderPath = await frontFolderPath(processIdentifier: frontmostApplication.processIdentifier) {
            folderPath = openFolderPath
        } else {
            folderPath = desktopPath
        }
        guard let itemNames = try? FileManager.default.contentsOfDirectory(atPath: folderPath),
              let itemName = DottieOpenFolderPlan.itemName(labeled: label, among: itemNames),
              await DottieNamedItemOpener.open(URL(fileURLWithPath: folderPath).appendingPathComponent(itemName)) else { return nil }
        return itemName
    }

    private static func frontFolderPath(processIdentifier: pid_t) async -> String? {
        // Asking Finder is exact, but only when the user already allowed it:
        // macOS's question would stop the job.
        if await DottiePermissions.automationPermission(bundleIdentifier: DottieJevQuickCommands.finderBundleIdentifier, askIfNeeded: false) == noErr,
           let folderURL = DottieSkillFolderTools.frontFinderWindowFolderURL() {
            return folderURL.path
        }
        guard let window = DottieAX.element(AXUIElementCreateApplication(processIdentifier), kAXFocusedWindowAttribute),
              let windowTitle = DottieAX.string(window, kAXTitleAttribute) else { return nil }
        return DottieOpenFolderPlan.folderPath(windowTitle: windowTitle, itemPaths: filePaths(inWindow: window)) {
            FileManager.default.displayName(atPath: $0)
        }
    }

    /// The files Finder's own controls point at. Bounded, so a huge folder
    /// can't stall a step.
    private static func filePaths(inWindow window: AXUIElement) -> [String] {
        var paths: [String] = []
        var elementsToVisit = [window]
        var visitedCount = 0
        let deadline = Date().addingTimeInterval(0.25)
        while !elementsToVisit.isEmpty, visitedCount < 500, paths.count < 40, Date() < deadline {
            let element = elementsToVisit.removeFirst()
            visitedCount += 1
            if let address = DottieAX.string(element, kAXURLAttribute), let itemURL = URL(string: address), itemURL.isFileURL {
                paths.append(itemURL.path)
            }
            elementsToVisit.append(contentsOf: DottieAX.children(element))
        }
        return paths
    }
}
