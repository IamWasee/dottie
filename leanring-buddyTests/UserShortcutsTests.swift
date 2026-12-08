//
//  UserShortcutsTests.swift
//  leanring-buddyTests
//
//  The user's own keyboard shortcuts per app or site (Wasee, 2 Dec):
//  recording keys as combinations the key presser takes, keys pressed one
//  after another, how Admin shows them, Jev offering them where they
//  belong (named the user's way, risky ones only when asked and on a clear
//  pick), what the models read, which places Dottie asks about, and a
//  shortcut surviving a save.
//

import Foundation
import Testing
@testable import Dottie

@MainActor
struct UserShortcutsTests {
    private typealias Shortcuts = DottieUserShortcutPlan
    private typealias Plan = DottieJevDriverPlan

    private func shortcut(_ name: String, _ keys: [String], place: String = "mail.google.com", appName: String = "Gmail",
                          addedAt: Date = Date()) -> DottieUserShortcut {
        DottieUserShortcut(id: UUID(), placeKey: place, appName: appName, name: name, keys: keys, addedAt: addedAt)
    }

    private func place(_ placeKey: String, pages: Int = 0, tasks: Int = 0, notes: Int = 0) -> DottieKnownPlace {
        DottieKnownPlace(placeKey: placeKey, appName: placeKey, pagesSeen: pages, taskCount: tasks, howToCount: 0, noteCount: notes,
                         hasCard: false, lastSeen: nil)
    }

    // MARK: Recording keys

    @Test func lettersNumbersAndNamedKeysAreRecordedByTheirPressableNames() {
        #expect(Shortcuts.keyName(keyCode: 40, characters: "k") == "k")
        #expect(Shortcuts.keyName(keyCode: 40, characters: "K") == "k")
        #expect(Shortcuts.keyName(keyCode: 18, characters: "1") == "1")
        #expect(Shortcuts.keyName(keyCode: 36, characters: "\r") == "return")
        #expect(Shortcuts.keyName(keyCode: 53, characters: "\u{1b}") == "escape")
        #expect(Shortcuts.keyName(keyCode: 126, characters: nil) == "up")
        #expect(Shortcuts.keyName(keyCode: 122, characters: nil) == "f1")
    }

    @Test func shiftedSymbolsAreRecordedAsTheKeyUnderneath() {
        #expect(Shortcuts.keyName(keyCode: 47, characters: ">") == ".")
        #expect(Shortcuts.keyName(keyCode: 44, characters: "?") == "/")
        #expect(Shortcuts.keyName(keyCode: 18, characters: "!") == "1")
    }

    @Test func keysThatCantBePressedBackAreLeftOut() {
        #expect(Shortcuts.keyName(keyCode: 999, characters: "é") == nil)
        #expect(Shortcuts.keyName(keyCode: 999, characters: nil) == nil)
        #expect(Shortcuts.keyName(keyCode: 999, characters: "ab") == nil)
    }

    @Test func combinationsAreWrittenTheWayTheKeyPresserReadsThem() {
        #expect(Shortcuts.combination(command: true, control: false, option: false, shift: true, keyName: "t") == "cmd+shift+t")
        #expect(Shortcuts.combination(command: true, control: true, option: true, shift: true, keyName: "k") == "cmd+ctrl+option+shift+k")
        #expect(Shortcuts.combination(command: false, control: false, option: false, shift: false, keyName: "g") == "g")
    }

    @Test func aShortcutKeepsAtMostEightPresses() {
        var keys: [String] = []
        for _ in 0..<20 { keys = Shortcuts.appending("j", to: keys) }
        #expect(keys.count == Shortcuts.maximumKeysPerShortcut)
    }

    // MARK: Keys pressed one after another

    @Test func keysPressedOneAfterAnotherAreWrittenWithThen() {
        #expect(Shortcuts.keysText(["g", "i"]) == "g then i")
        #expect(Shortcuts.keysText(["cmd+k"]) == "cmd+k")
        #expect(Shortcuts.keyPresses(in: "g then i") == ["g", "i"])
        #expect(Shortcuts.keyPresses(in: "cmd+shift+t") == ["cmd+shift+t"])
        // A comma key stays one press.
        #expect(Shortcuts.keyPresses(in: "cmd+,") == ["cmd+,"])
    }

    @Test func adminShowsKeysWithMacSymbols() {
        #expect(Shortcuts.displayText(["cmd+shift+t"]) == "⌘⇧T")
        #expect(Shortcuts.displayText(["g", "i"]) == "G, then I")
        #expect(Shortcuts.displayText(["ctrl+option+return"]) == "⌃⌥↩")
    }

    // MARK: What Jev gets

    @Test func jevGetsThePlacesShortcutsNamedTheUsersWay() {
        let shortcuts = [shortcut("Go to inbox", ["g", "i"]), shortcut("Bold", ["cmd+b"], place: "com.apple.notes", appName: "Notes")]
        let commands = Shortcuts.jevCommands(shortcuts, forPlace: "mail.google.com")
        #expect(commands.count == 1)
        #expect(commands.first?.keys == "g then i")
        #expect(commands.first?.meaning.contains("Go to inbox") == true)
        #expect(commands.first?.isRisky == false)
    }

    @Test func theUsersShortcutIsOfferedFirstAndWinsOverAGeneralMeaning() {
        let placeCommands = Shortcuts.jevCommands([shortcut("Search mail", ["cmd+f"])], forPlace: "mail.google.com")
        let commands = DottieJevQuickCommands.commands(forTask: "find the invoice", isBrowserInFront: true, frontSiteHost: "mail.google.com",
                                                       frontAppBundleIdentifier: "com.google.Chrome", placeCommands: placeCommands)
        let findCommands = commands.filter { $0.keys == "cmd+f" }
        #expect(findCommands.count == 1)
        #expect(findCommands.first?.meaning.contains("Search mail") == true)
    }

    @Test func jevsOptionsIncludeTheUsersShortcut() {
        let placeCommands = Shortcuts.jevCommands([shortcut("Go to inbox", ["g", "i"])], forPlace: "mail.google.com")
        let moves = Plan.options(screenTexts: [], textPieces: [], siteAddresses: [], appNames: [], alreadyTriedSignatures: [],
                                 frontSiteHost: "mail.google.com", taskText: "open my inbox", isBrowserInFront: true,
                                 frontAppBundleIdentifier: "com.google.Chrome", placeCommands: placeCommands).map(\.move)
        let offersIt = moves.contains { move in
            if case .pressKeys(let keys, let meaning) = move { return keys == "g then i" && meaning.contains("Go to inbox") }
            return false
        }
        #expect(offersIt)
    }

    @Test func aRiskyShortcutIsOfferedOnlyWhenAskedAndNeedsAClearPick() {
        let placeCommands = Shortcuts.jevCommands([shortcut("Delete message", ["#"])], forPlace: "mail.google.com")
        #expect(placeCommands.first?.isRisky == true)
        let notAsked = DottieJevQuickCommands.commands(forTask: "open the newest email", isBrowserInFront: true, frontSiteHost: "mail.google.com",
                                                       frontAppBundleIdentifier: nil, placeCommands: placeCommands)
        #expect(!notAsked.contains { $0.keys == "#" })
        let asked = DottieJevQuickCommands.commands(forTask: "delete the newest email", isBrowserInFront: true, frontSiteHost: "mail.google.com",
                                                    frontAppBundleIdentifier: nil, placeCommands: placeCommands)
        let riskyCommand = asked.first { $0.keys == "#" }
        #expect(riskyCommand != nil)
        let move = Plan.Move.pressKeys(keys: "#", meaning: riskyCommand?.labeledMeaning ?? "")
        #expect(Plan.movesNeedingClearPick(move))
        #expect(!Plan.movesNeedingClearPick(.pressKeys(keys: "g then i", meaning: "Go to inbox (the user's own shortcut in Gmail)")))
    }

    @Test func riskyWordsAreFoundAsWholeWords() {
        #expect(Shortcuts.riskyWords(inName: "Send now") == ["send"])
        #expect(Shortcuts.riskyWords(inName: "Sign out of the account") == ["sign out"])
        #expect(Shortcuts.riskyWords(inName: "Sender list").isEmpty)
        #expect(Shortcuts.riskyWords(inName: "Bold").isEmpty)
    }

    // MARK: What the models read

    @Test func theModelsReadThePlacesShortcuts() {
        let text = Shortcuts.knowledgeText([shortcut("Go to inbox", ["g", "i"]), shortcut("Compose", ["c"])], forPlace: "mail.google.com")
        #expect(text.hasPrefix("The user's own keyboard shortcuts in Gmail"))
        #expect(text.contains("- Go to inbox: g then i"))
        #expect(text.contains("- Compose: c"))
        #expect(Shortcuts.knowledgeText([], forPlace: "mail.google.com").isEmpty)
    }

    // MARK: Which places Dottie asks about

    @Test func dottieAsksAboutTheBusiestPlacesWithNoShortcutsYet() {
        let places = [place("notion.so", pages: 10), place("mail.google.com", pages: 30), place("com.apple.mail", tasks: 2), place("quiet.app")]
        let asked = Shortcuts.placesToAskAbout(knownPlaces: places, shortcuts: [shortcut("Compose", ["c"])], limit: 3)
        // Gmail already has one; quiet.app has nothing going on.
        #expect(asked.map(\.placeKey) == ["notion.so", "com.apple.mail"])
        #expect(Shortcuts.askText(for: places[0]).contains("notion.so"))
    }

    // MARK: Keeping them

    @Test func aSameNamedShortcutIsReplaced() {
        let first = shortcut("Compose", ["c"])
        let replacement = shortcut("compose", ["cmd+n"])
        let kept = Shortcuts.keptShortcuts([first], adding: replacement)
        #expect(kept.count == 1)
        #expect(kept.first?.keys == ["cmd+n"])
    }

    @Test func eachPlaceKeepsItsNewestShortcuts() {
        var kept: [DottieUserShortcut] = [shortcut("Other place", ["x"], place: "notion.so")]
        for index in 0..<(Shortcuts.maximumShortcutsPerPlace + 5) {
            kept = Shortcuts.keptShortcuts(kept, adding: shortcut("Shortcut \(index)", ["\(index % 10)"], addedAt: Date(timeIntervalSince1970: Double(index))))
        }
        let gmailShortcuts = Shortcuts.shortcuts(kept, forPlace: "mail.google.com")
        #expect(gmailShortcuts.count == Shortcuts.maximumShortcutsPerPlace)
        #expect(gmailShortcuts.first?.name == "Shortcut 5")
        #expect(Shortcuts.shortcuts(kept, forPlace: "notion.so").count == 1)
    }

    @Test func aShortcutNeedsANameAndKeys() {
        #expect(Shortcuts.isComplete(name: "Bold", keys: ["cmd+b"]))
        #expect(!Shortcuts.isComplete(name: "  ", keys: ["cmd+b"]))
        #expect(!Shortcuts.isComplete(name: "Bold", keys: []))
    }

    @Test func aShortcutSurvivesASave() throws {
        let saved = [shortcut("Go to inbox", ["g", "i"])]
        let loaded = try JSONDecoder().decode([DottieUserShortcut].self, from: JSONEncoder().encode(saved))
        #expect(loaded == saved)
    }

    // MARK: Speed

    @Test func jevsShortcutsForAPlaceAreQuickToFind() {
        let shortcuts = (0..<400).map { index in shortcut("Shortcut \(index)", ["cmd+\(index % 10)"], place: "place\(index % 20).com") }
        let startedAt = Date()
        for _ in 0..<500 {
            _ = Shortcuts.jevCommands(shortcuts, forPlace: "place3.com")
        }
        // Looked up once per Jev step: 500 lookups well under a second.
        #expect(Date().timeIntervalSince(startedAt) < 2)
    }
}
