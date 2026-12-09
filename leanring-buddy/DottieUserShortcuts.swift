//
//  DottieUserShortcuts.swift
//  leanring-buddy
//
//  The user's own keyboard shortcuts for each app or site (Wasee, 2 Dec):
//  Home → Admin asks for the shortcuts of the places Dottie sees most, and
//  each one is a name and the keys, recorded by pressing them until the
//  tick is clicked ("cmd+k", or "g then i" for keys pressed one after
//  another). Jev gets them as moves where they belong, named the user's
//  way, and the advisor, the guesser and the step model read them with the
//  place's card. A shortcut whose name says it deletes, sends or closes
//  something is offered only when the request asks for that. Kept in
//  Application Support/Dottie/AppTasks/shortcuts.json.
//

import Combine
import Foundation

struct DottieUserShortcut: Codable, Equatable, Identifiable {
    var id: UUID
    /// The app's bundle identifier or the site's host (DottieAppTaskPlan.placeKey).
    var placeKey: String
    var appName: String
    var name: String
    /// Key combinations pressed one after another: ["cmd+k"], or ["g", "i"].
    var keys: [String]
    var addedAt: Date
}

/// The pure parts: recording keys, how they're written, what Jev and the
/// models get, and which places to ask about.
enum DottieUserShortcutPlan {
    static let maximumKeysPerShortcut = 8
    static let maximumShortcutsPerPlace = 40
    static let maximumNameCharacters = 60
    /// Between key combinations pressed one after another ("g then i").
    static let sequenceSeparator = " then "
    /// A name with one of these makes the shortcut risky: offered only when
    /// the request uses the same word, and only on a clear pick.
    static let riskyNameWords = [
        "delete", "remove", "trash", "send", "post", "publish", "close", "quit", "archive", "discard",
        "sign out", "log out", "pay", "buy", "submit", "erase", "clear"
    ]

    /// Keys whose characters don't name them the way the key presser does.
    private static let namedKeyCodes: [UInt16: String] = [
        36: "return", 76: "return", 48: "tab", 49: "space", 51: "delete", 53: "escape",
        123: "left", 124: "right", 125: "down", 126: "up", 115: "home", 119: "end", 116: "pageup", 121: "pagedown",
        117: "forwarddelete",
        122: "f1", 120: "f2", 99: "f3", 118: "f4", 96: "f5", 97: "f6", 98: "f7", 100: "f8",
        101: "f9", 109: "f10", 103: "f11", 111: "f12"
    ]

    /// Shift turns these into other characters on a US keyboard; the key
    /// pressed is the one underneath.
    private static let shiftedCharacters: [Character: String] = [
        "!": "1", "@": "2", "#": "3", "$": "4", "%": "5", "^": "6", "&": "7", "*": "8", "(": "9", ")": "0",
        "_": "-", "+": "=", "{": "[", "}": "]", ":": ";", "\"": "'", "<": ",", ">": ".", "?": "/", "|": "\\", "~": "`"
    ]

    /// Every key the key presser knows besides the named ones.
    private static let plainKeys: Set<String> = Set("abcdefghijklmnopqrstuvwxyz0123456789[]-=;',./\\`".map(String.init))

    /// The key's name for a key press, or nil for a key that can't be
    /// pressed back (a modifier on its own, an unknown key).
    static func keyName(keyCode: UInt16, characters: String?) -> String? {
        if let namedKey = namedKeyCodes[keyCode] { return namedKey }
        guard let character = characters?.lowercased().first, characters?.count == 1 else { return nil }
        if let baseKey = shiftedCharacters[character] { return baseKey }
        let keyText = String(character)
        return plainKeys.contains(keyText) ? keyText : nil
    }

    /// "cmd+shift+t", in the order the key presser and the rest of Dottie write it.
    static func combination(command: Bool, control: Bool, option: Bool, shift: Bool, keyName: String) -> String {
        var parts: [String] = []
        if command { parts.append("cmd") }
        if control { parts.append("ctrl") }
        if option { parts.append("option") }
        if shift { parts.append("shift") }
        parts.append(keyName)
        return parts.joined(separator: "+")
    }

    /// The recorded keys with one more press, up to the most a shortcut keeps.
    static func appending(_ combination: String, to keys: [String]) -> [String] {
        guard keys.count < maximumKeysPerShortcut else { return keys }
        return keys + [combination]
    }

    /// "g then i", the way Jev's moves and saved tasks write keys.
    static func keysText(_ keys: [String]) -> String {
        keys.joined(separator: sequenceSeparator)
    }

    /// The key combinations to press, one after another, for keys written
    /// either way ("cmd+k" or "g then i").
    static func keyPresses(in keysText: String) -> [String] {
        keysText.components(separatedBy: sequenceSeparator)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
    }

    /// "⌘⇧T, then G" for Home → Admin.
    static func displayText(_ keys: [String]) -> String {
        keys.map(displayText(ofCombination:)).joined(separator: ", then ")
    }

    static func displayText(ofCombination combination: String) -> String {
        let parts = combination.split(separator: "+", omittingEmptySubsequences: false).map(String.init)
        let symbols: [String: String] = ["cmd": "⌘", "ctrl": "⌃", "option": "⌥", "shift": "⇧"]
        let keyNames: [String: String] = [
            "return": "↩", "tab": "⇥", "space": "Space", "delete": "⌫", "escape": "Esc", "left": "←", "right": "→",
            "down": "↓", "up": "↑", "forwarddelete": "⌦", "pageup": "Page Up", "pagedown": "Page Down", "home": "Home", "end": "End"
        ]
        let modifierText = parts.dropLast().compactMap { symbols[$0] }.joined()
        let keyName = parts.last ?? ""
        return modifierText + (keyNames[keyName] ?? keyName.uppercased())
    }

    /// The words of the name that make the shortcut risky.
    static func riskyWords(inName name: String) -> [String] {
        let paddedName = " " + DottieJevDriverPlan.comparableWords(name) + " "
        return riskyNameWords.filter { paddedName.contains(" " + DottieJevDriverPlan.comparableWords($0) + " ") }
    }

    /// A shortcut worth saving: a name and at least one key.
    static func isComplete(name: String, keys: [String]) -> Bool {
        !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !keys.isEmpty
    }

    static func shortcuts(_ shortcuts: [DottieUserShortcut], forPlace placeKey: String) -> [DottieUserShortcut] {
        let wantedKey = placeKey.lowercased()
        return shortcuts.filter { $0.placeKey == wantedKey }.sorted { $0.addedAt < $1.addedAt }
    }

    /// Jev's moves for the place in front, named the user's way.
    static func jevCommands(_ allShortcuts: [DottieUserShortcut], forPlace placeKey: String) -> [DottieJevQuickCommand] {
        shortcuts(allShortcuts, forPlace: placeKey).map { shortcut in
            DottieJevQuickCommand(keys: keysText(shortcut.keys), meaning: "\(shortcut.name) (the user's own shortcut in \(shortcut.appName))",
                                  scope: .everywhere, askWords: riskyWords(inName: shortcut.name))
        }
    }

    /// The place's shortcuts for the advisor, the guesser and the step model.
    static func knowledgeText(_ allShortcuts: [DottieUserShortcut], forPlace placeKey: String) -> String {
        let placeShortcuts = shortcuts(allShortcuts, forPlace: placeKey)
        guard let appName = placeShortcuts.last?.appName else { return "" }
        let lines = placeShortcuts.map { "- \($0.name): \(keysText($0.keys))" }
        return "The user's own keyboard shortcuts in \(appName) (press_keys takes them; \"then\" means one after another):\n" + lines.joined(separator: "\n")
    }

    /// How much Dottie has to do with a place, to ask about the busiest first.
    static func activity(of place: DottieKnownPlace) -> Int {
        place.pagesSeen + 3 * place.taskCount + 3 * place.howToCount + 2 * place.noteCount
    }

    /// The places to ask the user about: the busiest ones with no shortcut yet.
    static func placesToAskAbout(knownPlaces: [DottieKnownPlace], shortcuts allShortcuts: [DottieUserShortcut], limit: Int = 3) -> [DottieKnownPlace] {
        let placesWithShortcuts = Set(allShortcuts.map(\.placeKey))
        return knownPlaces
            .filter { !placesWithShortcuts.contains($0.placeKey) && activity(of: $0) > 0 }
            .sorted { activity(of: $0) == activity(of: $1) ? $0.placeKey < $1.placeKey : activity(of: $0) > activity(of: $1) }
            .prefix(limit)
            .map { $0 }
    }

    static func askText(for place: DottieKnownPlace) -> String {
        "Which keyboard shortcuts do you use in \(place.appName)? Add them and Dottie will use them there."
    }

    /// The list with a new shortcut added: a same-named one at the place is
    /// replaced, and each place keeps its newest ones.
    static func keptShortcuts(_ allShortcuts: [DottieUserShortcut], adding newShortcut: DottieUserShortcut) -> [DottieUserShortcut] {
        let newName = DottieJevDriverPlan.comparableWords(newShortcut.name)
        var kept = allShortcuts.filter { !($0.placeKey == newShortcut.placeKey && DottieJevDriverPlan.comparableWords($0.name) == newName) }
        kept.append(newShortcut)
        let placeShortcuts = shortcuts(kept, forPlace: newShortcut.placeKey)
        if placeShortcuts.count > maximumShortcutsPerPlace {
            let droppedIDs = Set(placeShortcuts.prefix(placeShortcuts.count - maximumShortcutsPerPlace).map(\.id))
            kept.removeAll { droppedIDs.contains($0.id) }
        }
        return kept
    }
}

/// The store, saved as JSON beside the app notes.
@MainActor
final class DottieUserShortcuts: ObservableObject {
    static let shared = DottieUserShortcuts()

    @Published private(set) var shortcuts: [DottieUserShortcut] = []
    private let fileURL: URL

    private init() {
        let applicationSupportURL = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        fileURL = applicationSupportURL.appendingPathComponent("Dottie/AppTasks/shortcuts.json")
        shortcuts = DottieFileLoader.load([DottieUserShortcut].self, from: fileURL) ?? []
    }

    func shortcuts(forPlace placeKey: String) -> [DottieUserShortcut] {
        DottieUserShortcutPlan.shortcuts(shortcuts, forPlace: placeKey)
    }

    func jevCommands(forPlace placeKey: String) -> [DottieJevQuickCommand] {
        DottieUserShortcutPlan.jevCommands(shortcuts, forPlace: placeKey)
    }

    func knowledgeText(forPlace placeKey: String) -> String {
        DottieUserShortcutPlan.knowledgeText(shortcuts, forPlace: placeKey)
    }

    @discardableResult
    func add(name: String, keys: [String], placeKey: String, appName: String) -> Bool {
        let trimmedName = String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(DottieUserShortcutPlan.maximumNameCharacters))
        guard DottieUserShortcutPlan.isComplete(name: trimmedName, keys: keys) else { return false }
        let shortcut = DottieUserShortcut(id: UUID(), placeKey: placeKey.lowercased(), appName: appName, name: trimmedName,
                                          keys: Array(keys.prefix(DottieUserShortcutPlan.maximumKeysPerShortcut)), addedAt: Date())
        shortcuts = DottieUserShortcutPlan.keptShortcuts(shortcuts, adding: shortcut)
        save()
        DottieLog.notice("⌨️ Saved a keyboard shortcut the user added for an app or site")
        return true
    }

    func forget(shortcutID: UUID) {
        shortcuts.removeAll { $0.id == shortcutID }
        save()
    }

    /// Home → Admin's Forget on a place drops its shortcuts too.
    func forgetEverything(aboutPlace placeKey: String) {
        let forgottenKey = placeKey.lowercased()
        guard shortcuts.contains(where: { $0.placeKey == forgottenKey }) else { return }
        shortcuts.removeAll { $0.placeKey == forgottenKey }
        save()
    }

    private func save() {
        try? FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        guard let shortcutsData = try? JSONEncoder().encode(shortcuts) else { return }
        _ = DottieFileSaver.save(shortcutsData, to: fileURL)
    }
}
