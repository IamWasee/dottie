//
//  DottieTypingCheck.swift
//  leanring-buddy
//
//  Checks that text Dottie typed really landed in the text box, and types it
//  once more when it didn't (Wasee, 23 Dec: jobs got stuck after typing that
//  went nowhere). The box is read through Accessibility before and after.
//  Typing twice into a box that did take the text is worse than a miss, so
//  it only types again when the box says nothing changed AND the text isn't
//  anywhere on screen; whenever it can't tell, it leaves things as they are.
//

import AppKit
import ApplicationServices
import Vision

/// The rules, kept apart from the Mac so they can be unit tested.
enum DottieTypingCheckPlan {
    /// The selected text box at one moment.
    struct Box: Equatable {
        /// The same for two readings of the same box.
        let identity: Int
        /// nil when the box doesn't say what it holds.
        let value: String?
        let size: CGSize?
    }

    enum Reading: Equatable {
        case landed
        /// The box holds just what it held before the typing.
        case nothingLanded
        case cannotTell
    }

    enum Outcome: Equatable {
        case landed
        case landedOnSecondTry
        case didNotLand
        case cannotTell
    }

    /// How long a slow app gets to show the text before it counts as lost.
    /// Text that landed is seen on the first reading, so it waits for nothing.
    static let secondsForTextToShow = 1.0
    static let secondsBetweenReadings = 0.05

    /// Google Docs, terminals and code editors take typing in a hidden, tiny
    /// text box that always reads empty, so a box this small proves nothing.
    static let smallestTrustedBox = CGSize(width: 20, height: 10)

    /// Text with a new line in it may have sent itself and emptied the box,
    /// and spaces alone can't be seen.
    static func canCheck(_ typedText: String) -> Bool {
        !typedText.contains(where: \.isNewline) && !typedText.trimmingCharacters(in: .whitespaces).isEmpty
    }

    static func reading(boxBefore: Box?, boxAfter: Box?, typedText: String) -> Reading {
        guard let boxAfter, let valueAfter = boxAfter.value else { return .cannotTell }
        if valueAfter.contains(typedText.trimmingCharacters(in: .whitespaces)) { return .landed }
        guard let size = boxAfter.size, size.width >= smallestTrustedBox.width, size.height >= smallestTrustedBox.height else {
            return .cannotTell
        }
        guard let boxBefore else {
            // The box was only selected once the typing was over: still
            // empty means the text went out before the box was ready.
            return valueAfter.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? .nothingLanded : .cannotTell
        }
        // The selection moved on to another box by itself (a code's digits).
        guard boxBefore.identity == boxAfter.identity, let valueBefore = boxBefore.value else { return .cannotTell }
        // Any change counts: boxes format what they're given ("0203" → "02/03").
        return valueAfter == valueBefore ? .nothingLanded : .landed
    }

    /// Whether the typed text can be read on the screen, or nil when it's
    /// too short or not plain English letters, which the reading can miss.
    /// Its start or its end is enough, since a long
    /// text scrolls inside its box.
    static func screenShows(_ typedText: String, screenLines: [String]) -> Bool? {
        func lettersAndDigits(_ text: String) -> String { String(text.lowercased().filter { $0.isLetter || $0.isNumber }) }
        let typedLetters = lettersAndDigits(typedText)
        guard typedLetters.count >= 3, typedLetters.allSatisfy(\.isASCII) else { return nil }
        let screenLetters = lettersAndDigits(screenLines.joined())
        return screenLetters.contains(typedLetters.prefix(12)) || screenLetters.contains(typedLetters.suffix(12))
    }
}

@MainActor
enum DottieTypingCheck {
    /// What the check does on the Mac, handed in so tests can stand in for it.
    struct Hands {
        var readBox: @MainActor () -> DottieTypingCheckPlan.Box?
        var selectAll: @MainActor () -> Void
        var type: @MainActor (String) async -> Void
        var wait: @MainActor (Double) async -> Void
        /// nil when the screen couldn't be read.
        var readScreenLines: @MainActor () async -> [String]?
    }

    /// Types the text and checks it landed, typing it once more when it
    /// clearly didn't. Password boxes are typed into but never read.
    @discardableResult
    static func type(_ text: String, selectsAllFirst: Bool = false, hands: Hands? = nil) async -> DottieTypingCheckPlan.Outcome {
        let hands = hands ?? onThisMac
        let boxBefore = hands.readBox()
        if selectsAllFirst { hands.selectAll() }
        await hands.type(text)
        guard DottieTypingCheckPlan.canCheck(text) else { return .cannotTell }

        switch await readingOnceSettled(text, boxBefore: boxBefore, hands: hands) {
        case .landed: return .landed
        case .cannotTell: return .cannotTell
        case .nothingLanded: break
        }
        DottieLog.warning("⌨️ The text Dottie typed didn't land in its box; typing it once more")
        if selectsAllFirst { hands.selectAll() }
        await hands.type(text)
        switch await readingOnceSettled(text, boxBefore: boxBefore, hands: hands) {
        case .landed: return .landedOnSecondTry
        case .cannotTell: return .cannotTell
        case .nothingLanded:
            DottieLog.warning("⌨️ The text didn't land the second time either")
            return .didNotLand
        }
    }

    /// Reads the box until it shows a change or its time is up. A box that
    /// says nothing landed is only believed when the screen agrees.
    private static func readingOnceSettled(_ text: String, boxBefore: DottieTypingCheckPlan.Box?, hands: Hands) async -> DottieTypingCheckPlan.Reading {
        func readingNow() -> DottieTypingCheckPlan.Reading {
            DottieTypingCheckPlan.reading(boxBefore: boxBefore, boxAfter: hands.readBox(), typedText: text)
        }
        var secondsWaited = 0.0
        while true {
            if Task.isCancelled { return .cannotTell }
            let reading = readingNow()
            guard reading == .nothingLanded else { return reading }
            if secondsWaited >= DottieTypingCheckPlan.secondsForTextToShow { break }
            await hands.wait(DottieTypingCheckPlan.secondsBetweenReadings)
            secondsWaited += DottieTypingCheckPlan.secondsBetweenReadings
        }
        guard let screenLines = await hands.readScreenLines(),
              DottieTypingCheckPlan.screenShows(text, screenLines: screenLines) == false,
              !Task.isCancelled else { return .cannotTell }
        // Reading the screen took a moment: the text may have shown up since.
        return readingNow()
    }

    private static var onThisMac: Hands {
        Hands(
            readBox: { selectedBox },
            selectAll: { DottieScreenActionPerformer.press(keyCombination: "cmd+a") },
            type: { await DottieScreenActionPerformer.type($0) },
            wait: { try? await Task.sleep(nanoseconds: UInt64($0 * 1_000_000_000)) },
            readScreenLines: {
                guard let screen = await DottieDisplayCapture.captureActiveDisplay(maximumDimension: 2560) else { return nil }
                let screenLines = await DottieJevDriver.readTexts(on: screen.image, recognitionLevel: .accurate).map(\.text)
                // Nothing read at all is a failed reading, not an empty screen.
                return screenLines.isEmpty ? nil : screenLines
            }
        )
    }

    private static var selectedBox: DottieTypingCheckPlan.Box? {
        guard !DottieScreenActionPerformer.isFocusedFieldSecure, DottieScreenActionPerformer.isTextFieldFocused else { return nil }
        var focusedElementValue: CFTypeRef?
        guard AXUIElementCopyAttributeValue(AXUIElementCreateSystemWide(), kAXFocusedUIElementAttribute as CFString, &focusedElementValue) == .success,
              let focusedElement = DottieAccessibilityCast.element(focusedElementValue) else { return nil }
        return DottieTypingCheckPlan.Box(
            identity: Int(bitPattern: CFHash(focusedElement)),
            value: DottieScreenActionPerformer.focusedTextFieldValue,
            size: DottieAX.axFrame(focusedElement)?.size
        )
    }
}
