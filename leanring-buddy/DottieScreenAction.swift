//
//  DottieScreenAction.swift
//  leanring-buddy
//
//  Things voice Dottie can do on the screen herself when the user asks:
//  click, type, press keys, scroll, open a page, and draw on the screen.
//  Besides the background agents, the voice companion can do quick, single steps directly, so "click sign in",
//  "go back" or "circle the error" happen right away. Jobs with several
//  steps go to DottieScreenTaskRunner (do_task_on_screen).
//
//  The tools are declared for Gemini Live here, and DottieScreenActionPerformer
//  carries them out with synthetic events (which need the Accessibility
//  permission the app already has for its shortcuts). CompanionManager
//  resolves where on screen each one goes, flying Dottie's cursor there first
//  so the user sees what's about to happen.
//

import AppKit
import ApplicationServices
import Carbon.HIToolbox
import Foundation

enum DottieScreenAction {
    enum ScrollDirection: String {
        case up, down, left, right
    }

    enum DrawingShape: String, CaseIterable {
        case circle, box, underline, arrow, highlight
    }

    /// x and y are 0-1000 across the turn's screen frame, like point_at_element.
    case click(normalizedX: Double, normalizedY: Double, label: String?, clickCount: Int, isRightClick: Bool)
    case typeText(text: String, pressEnterAfter: Bool)
    case pressKeys(keyCombination: String)
    case scroll(direction: ScrollDirection, amount: Int)
    case openURL(URL)
    case draw(shape: DrawingShape, normalizedX: Double, normalizedY: Double, normalizedSize: Double?, label: String?, note: String?)
    case clearDrawings

    // MARK: - Tool declarations

    static let functionNames: Set<String> = [
        "click_on_screen", "type_text", "press_keys", "scroll_screen", "open_url", "draw_on_screen", "clear_drawings"
    ]

    private static let onlyWhenAskedNote = " Only use this when the user explicitly asks you to do it for them in this turn; never on your own initiative."

    static var functionDeclarations: [[String: Any]] {
        [clickOnScreenDeclaration, typeTextDeclaration, pressKeysDeclaration, scrollScreenDeclaration, openUrlDeclaration, drawOnScreenDeclaration, clearDrawingsDeclaration]
    }

    private static var clickOnScreenDeclaration: [String: Any] {
        [
            "name": "click_on_screen",
            "description": "Click one thing on the user's screen for them, like a button, link, tab or menu item in the screenshot of the screen their cursor is on. Your cursor flies there first, then clicks. For a job of several steps use do_task_on_screen instead." + onlyWhenAskedNote,
            "parameters": [
                "type": "OBJECT",
                "properties": [
                    "x": ["type": "INTEGER", "description": "Horizontal position of the element's center, 0 (left edge of the screenshot) to 1000 (right edge)."],
                    "y": ["type": "INTEGER", "description": "Vertical position of the element's center, 0 (top edge of the screenshot) to 1000 (bottom edge)."],
                    "label": ["type": "STRING", "description": "The element's visible text or name exactly as on screen (like 'Sign in'), else a 1-3 word name."],
                    "double_click": ["type": "BOOLEAN", "description": "True to double-click."],
                    "right_click": ["type": "BOOLEAN", "description": "True to right-click."]
                ],
                "required": ["x", "y", "label"]
            ]
        ]
    }

    private static var typeTextDeclaration: [String: Any] {
        [
            "name": "type_text",
            "description": "Type text into whatever field is focused on the user's screen (click the field first if it isn't focused). Never types into password boxes." + onlyWhenAskedNote,
            "parameters": [
                "type": "OBJECT",
                "properties": [
                    "text": ["type": "STRING", "description": "Exactly the text to type."],
                    "press_enter": ["type": "BOOLEAN", "description": "True to press Return afterwards, e.g. to search or send."]
                ],
                "required": ["text"]
            ]
        ]
    }

    private static var pressKeysDeclaration: [String: Any] {
        [
            "name": "press_keys",
            "description": "Press a key or keyboard shortcut on the user's Mac. Prefer a shortcut over clicking whenever one exists; it never misses: minimize window cmd+m, hide app cmd+h, full screen ctrl+cmd+f, new window cmd+n, undo cmd+z, save cmd+s, close tab cmd+w, new tab cmd+t, reopen closed tab cmd+shift+t, next tab ctrl+tab, previous tab ctrl+shift+tab, address bar cmd+l, reload cmd+r, back cmd+[, forward cmd+], find on page cmd+f, close window cmd+shift+w, zoom cmd+= and cmd+-, plus enter, escape and tab. To switch apps, open them instead." + onlyWhenAskedNote,
            "parameters": [
                "type": "OBJECT",
                "properties": [
                    "keys": ["type": "STRING", "description": "Modifiers and one key joined by '+': cmd, shift, option, ctrl, plus a letter, digit, symbol, or a name like enter, escape, tab, space, delete, up, down, left, right, pageup, pagedown, home, end, f1-f12."]
                ],
                "required": ["keys"]
            ]
        ]
    }

    private static var scrollScreenDeclaration: [String: Any] {
        [
            "name": "scroll_screen",
            "description": "Scroll the window under the user's mouse." + onlyWhenAskedNote,
            "parameters": [
                "type": "OBJECT",
                "properties": [
                    "direction": ["type": "STRING", "enum": ["up", "down", "left", "right"], "description": "Which way the content should move into view: down shows what's below."],
                    "amount": ["type": "INTEGER", "description": "How far, 1 (a little) to 10 (a lot). 3 is about half a screen."]
                ],
                "required": ["direction"]
            ]
        ]
    }

    private static var openUrlDeclaration: [String: Any] {
        [
            "name": "open_url",
            "description": "Open a web page in the user's default browser." + onlyWhenAskedNote,
            "parameters": [
                "type": "OBJECT",
                "properties": [
                    "url": ["type": "STRING", "description": "The full address, starting with https://."]
                ],
                "required": ["url"]
            ]
        ]
    }

    private static var drawOnScreenDeclaration: [String: Any] {
        [
            "name": "draw_on_screen",
            "description": "Quickly mark one control or area of an app: a circle or box around it, an arrow pointing at it, an underline below it, or a soft highlight over a whole area (a panel or section), with an optional short note. It fades away after a few seconds. Use it when the user asks you to circle or mark something. To explain anything (math, a diagram, a video, several things at once), use explain_on_screen instead, which finds things exactly and draws step by step.",
            "parameters": [
                "type": "OBJECT",
                "properties": [
                    "shape": ["type": "STRING", "enum": DrawingShape.allCases.map(\.rawValue), "description": "What to draw."],
                    "x": ["type": "INTEGER", "description": "Horizontal center of the thing, 0-1000 across the frame."],
                    "y": ["type": "INTEGER", "description": "Vertical center of the thing, 0-1000 down the frame."],
                    "size": ["type": "INTEGER", "description": "Rough width of the thing, 0-1000 across the frame. Leave out for something button-sized."],
                    "label": ["type": "STRING", "description": "The thing's visible text or name, used to find it exactly."],
                    "note": ["type": "STRING", "description": "Optional few-word note written next to the drawing."]
                ],
                "required": ["shape", "x", "y"]
            ]
        ]
    }

    private static var clearDrawingsDeclaration: [String: Any] {
        [
            "name": "clear_drawings",
            "description": "Erase everything you drew on the screen.",
            "parameters": ["type": "OBJECT", "properties": [String: Any]()]
        ]
    }

    init?(functionName: String, arguments: [String: Any]) {
        func number(_ key: String) -> Double? { (arguments[key] as? NSNumber)?.doubleValue }
        func text(_ key: String) -> String? {
            let value = (arguments[key] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
            return value?.isEmpty == false ? value : nil
        }
        func flag(_ key: String) -> Bool { (arguments[key] as? Bool) ?? ((arguments[key] as? NSNumber)?.boolValue ?? false) }

        switch functionName {
        case "click_on_screen":
            guard let x = number("x"), let y = number("y") else { return nil }
            self = .click(normalizedX: x, normalizedY: y, label: text("label"),
                          clickCount: flag("double_click") ? 2 : 1, isRightClick: flag("right_click"))
        case "type_text":
            guard let typedText = arguments["text"] as? String, !typedText.isEmpty else { return nil }
            self = .typeText(text: typedText, pressEnterAfter: flag("press_enter"))
        case "press_keys":
            guard let keys = text("keys") else { return nil }
            self = .pressKeys(keyCombination: keys)
        case "scroll_screen":
            guard let direction = text("direction").flatMap({ ScrollDirection(rawValue: $0.lowercased()) }) else { return nil }
            self = .scroll(direction: direction, amount: Int(number("amount") ?? 3))
        case "open_url":
            guard var address = text("url") else { return nil }
            if !address.contains("://") { address = "https://" + address }
            guard let url = URL(string: address), ["http", "https"].contains(url.scheme?.lowercased() ?? "") else { return nil }
            self = .openURL(url)
        case "draw_on_screen":
            guard let shape = text("shape").flatMap({ DrawingShape(rawValue: $0.lowercased()) }),
                  let x = number("x"), let y = number("y") else { return nil }
            self = .draw(shape: shape, normalizedX: x, normalizedY: y, normalizedSize: number("size"),
                         label: text("label"), note: text("note"))
        case "clear_drawings":
            self = .clearDrawings
        default:
            return nil
        }
    }
}

// MARK: - Performing actions

/// Synthetic mouse and keyboard events. Points are global AppKit
/// coordinates (bottom-left origin), like the rest of the app.
@MainActor
enum DottieScreenActionPerformer {
    static var canPostEvents: Bool { AXIsProcessTrusted() }

    static func click(at appKitPoint: CGPoint, clickCount: Int, isRightClick: Bool) {
        // During a screen job the click is done without moving the user's
        // pointer when it can be (DottieBackgroundInput).
        if DottieBackgroundInput.click(at: appKitPoint, clickCount: clickCount, isRightClick: isRightClick) {
            return
        }
        let originalMouseLocation = quartzPoint(fromAppKit: NSEvent.mouseLocation)
        let clickLocation = quartzPoint(fromAppKit: appKitPoint)
        let eventSource = CGEventSource(stateID: .hidSystemState)
        let (downType, upType): (CGEventType, CGEventType) = isRightClick ? (.rightMouseDown, .rightMouseUp) : (.leftMouseDown, .leftMouseUp)
        let mouseButton: CGMouseButton = isRightClick ? .right : .left

        CGEvent(mouseEventSource: eventSource, mouseType: .mouseMoved, mouseCursorPosition: clickLocation, mouseButton: mouseButton)?
            .post(tap: .cghidEventTap)
        for clickNumber in 1...max(1, clickCount) {
            let mouseDown = CGEvent(mouseEventSource: eventSource, mouseType: downType, mouseCursorPosition: clickLocation, mouseButton: mouseButton)
            let mouseUp = CGEvent(mouseEventSource: eventSource, mouseType: upType, mouseCursorPosition: clickLocation, mouseButton: mouseButton)
            mouseDown?.setIntegerValueField(.mouseEventClickState, value: Int64(clickNumber))
            mouseUp?.setIntegerValueField(.mouseEventClickState, value: Int64(clickNumber))
            mouseDown?.post(tap: .cghidEventTap)
            mouseUp?.post(tap: .cghidEventTap)
        }

        // During a screen job the pointer stays where it clicked, so a menu
        // that opened under it stays open; it goes back when the job ends.
        if DottieScreenJobPointer.keepsPointerWhereItActs {
            DottieScreenJobPointer.notePlaced(clickLocation)
            return
        }
        // Put the user's pointer back where it was, a beat after the click
        // lands, so Dottie doesn't steal their mouse.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
            CGWarpMouseCursorPosition(originalMouseLocation)
            CGAssociateMouseAndMouseCursorPosition(1)
        }
    }

    /// Moves the pointer to `appKitPoint` in small steps without clicking,
    /// so whatever it passes over and lands on sees the mouse arrive (menus
    /// that open on hover, a video's controls). `isHover` marks a spot Jev
    /// hovered on purpose, so the next click glides from it too.
    static func glidePointer(to appKitPoint: CGPoint, isHover: Bool) async {
        let targetLocation = quartzPoint(fromAppKit: appKitPoint)
        let startLocation = CGEvent(source: nil)?.location ?? targetLocation
        let eventSource = CGEventSource(stateID: .hidSystemState)
        let pathPoints = DottieScreenJobPointerPlan.glidePath(from: startLocation, to: targetLocation)
        let stepDelayNanoseconds = UInt64(DottieScreenJobPointerPlan.glideSeconds / Double(pathPoints.count) * 1_000_000_000)
        for pathPoint in pathPoints {
            CGEvent(mouseEventSource: eventSource, mouseType: .mouseMoved, mouseCursorPosition: pathPoint, mouseButton: .left)?
                .post(tap: .cghidEventTap)
            try? await Task.sleep(nanoseconds: stepDelayNanoseconds)
        }
        DottieScreenJobPointer.notePlaced(targetLocation, isHover: isHover)
    }

    /// True when the focused field is a password box (or secure input is on).
    static var isFocusedFieldSecure: Bool {
        if IsSecureEventInputEnabled() { return true }
        let systemWideElement = AXUIElementCreateSystemWide()
        var focusedElementValue: CFTypeRef?
        guard AXUIElementCopyAttributeValue(systemWideElement, kAXFocusedUIElementAttribute as CFString, &focusedElementValue) == .success,
              let focusedElement = DottieAccessibilityCast.element(focusedElementValue) else { return false }
        for attributeName in [kAXRoleAttribute, kAXSubroleAttribute] {
            var attributeValue: CFTypeRef?
            if AXUIElementCopyAttributeValue(focusedElement, attributeName as CFString, &attributeValue) == .success,
               (attributeValue as? String) == "AXSecureTextField" {
                return true
            }
        }
        return false
    }

    /// True when a text box (field, search field, text area) is selected,
    /// so typing would land somewhere.
    static var isTextFieldFocused: Bool {
        let systemWideElement = AXUIElementCreateSystemWide()
        var focusedElementValue: CFTypeRef?
        var roleValue: CFTypeRef?
        guard AXUIElementCopyAttributeValue(systemWideElement, kAXFocusedUIElementAttribute as CFString, &focusedElementValue) == .success,
              let focusedElement = DottieAccessibilityCast.element(focusedElementValue),
              AXUIElementCopyAttributeValue(focusedElement, kAXRoleAttribute as CFString, &roleValue) == .success,
              let role = roleValue as? String else { return false }
        return ["AXTextField", "AXTextArea", "AXSearchField", "AXComboBox"].contains(role)
    }

    /// What the selected text box holds, or nil when no text box is
    /// selected or it doesn't say (a later round's replayed typing is checked with it).
    static var focusedTextFieldValue: String? {
        guard isTextFieldFocused else { return nil }
        let systemWideElement = AXUIElementCreateSystemWide()
        var focusedElementValue: CFTypeRef?
        var textValue: CFTypeRef?
        guard AXUIElementCopyAttributeValue(systemWideElement, kAXFocusedUIElementAttribute as CFString, &focusedElementValue) == .success,
              let focusedElement = DottieAccessibilityCast.element(focusedElementValue),
              AXUIElementCopyAttributeValue(focusedElement, kAXValueAttribute as CFString, &textValue) == .success else { return nil }
        return textValue as? String
    }

    /// Types with Unicode keyboard events, a few characters at a time, which
    /// works in native, web and Electron fields without touching the clipboard.
    static func type(_ text: String) async {
        let eventSource = CGEventSource(stateID: .hidSystemState)
        let utf16Units = Array(text.utf16)
        var startIndex = 0
        while startIndex < utf16Units.count {
            // The user started using the keyboard or mouse: typing waits so
            // their keys and Dottie's don't mix.
            while DottieUserTakeover.shared.isUserBusy, !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 200_000_000)
            }
            let endIndex = min(startIndex + 16, utf16Units.count)
            var chunk = Array(utf16Units[startIndex..<endIndex])
            for isKeyDown in [true, false] {
                textKeyEvent(source: eventSource, characters: &chunk, isKeyDown: isKeyDown)?.post(tap: .cghidEventTap)
            }
            startIndex = endIndex
            try? await Task.sleep(nanoseconds: 12_000_000)
        }
    }

    /// One key event that types `characters`, with no modifier keys held.
    /// A new event starts with the modifiers macOS last saw, so right after
    /// a "cmd+f" or "cmd+a" the text went out as cmd+letters and the app
    /// dropped it: the search box stayed empty and the job got stuck
    /// (23 Dec). DottieAutoTyper clears them the same way.
    static func textKeyEvent(source: CGEventSource?, characters: inout [UInt16], isKeyDown: Bool) -> CGEvent? {
        let keyEvent = CGEvent(keyboardEventSource: source, virtualKey: 0, keyDown: isKeyDown)
        keyEvent?.flags = []
        keyEvent?.keyboardSetUnicodeString(stringLength: characters.count, unicodeString: &characters)
        return keyEvent
    }

    /// Presses a combination like "cmd+shift+t". Returns false when the key
    /// name isn't known.
    @discardableResult
    static func press(keyCombination: String) -> Bool {
        let parts = keyCombination.lowercased()
            .replacingOccurrences(of: " ", with: "")
            .split(separator: "+", omittingEmptySubsequences: false)
            .map(String.init)
        // "cmd++" means the plus key.
        var keyName = parts.last ?? ""
        if keyName.isEmpty && parts.count >= 2 { keyName = "=" }

        var flags: CGEventFlags = []
        for modifierName in parts.dropLast() where !modifierName.isEmpty {
            switch modifierName {
            case "cmd", "command", "⌘": flags.insert(.maskCommand)
            case "shift", "⇧": flags.insert(.maskShift)
            case "option", "opt", "alt", "⌥": flags.insert(.maskAlternate)
            case "ctrl", "control", "⌃": flags.insert(.maskControl)
            case "fn": flags.insert(.maskSecondaryFn)
            default: return false
            }
        }
        guard let keyCode = virtualKeyCode(forKeyName: keyName) else { return false }

        let eventSource = CGEventSource(stateID: .hidSystemState)
        let keyDown = CGEvent(keyboardEventSource: eventSource, virtualKey: keyCode, keyDown: true)
        let keyUp = CGEvent(keyboardEventSource: eventSource, virtualKey: keyCode, keyDown: false)
        keyDown?.flags = flags
        keyUp?.flags = flags
        keyDown?.post(tap: .cghidEventTap)
        keyUp?.post(tap: .cghidEventTap)
        return true
    }

    /// Holds keys down together for a while, like "w" for 1.5 seconds to
    /// walk forward in a game, or "w+shift" to sprint. Returns false when
    /// a key name isn't known.
    static func hold(keyCombination: String, seconds: Double) async -> Bool {
        let keyNames = keyCombination.lowercased()
            .replacingOccurrences(of: " ", with: "")
            .split(separator: "+")
            .map(String.init)
        let modifierKeys: [String: (keyCode: Int, flag: CGEventFlags)] = [
            "shift": (kVK_Shift, .maskShift), "ctrl": (kVK_Control, .maskControl), "control": (kVK_Control, .maskControl),
            "option": (kVK_Option, .maskAlternate), "alt": (kVK_Option, .maskAlternate),
            "cmd": (kVK_Command, .maskCommand), "command": (kVK_Command, .maskCommand)
        ]
        var heldKeys: [(keyCode: CGKeyCode, flag: CGEventFlags)] = []
        for keyName in keyNames {
            if let modifierKey = modifierKeys[keyName] {
                heldKeys.append((CGKeyCode(modifierKey.keyCode), modifierKey.flag))
            } else if let keyCode = virtualKeyCode(forKeyName: keyName) {
                heldKeys.append((keyCode, []))
            } else {
                return false
            }
        }
        guard !heldKeys.isEmpty else { return false }

        let eventSource = CGEventSource(stateID: .hidSystemState)
        var flags: CGEventFlags = []
        for heldKey in heldKeys {
            flags.insert(heldKey.flag)
            let keyDown = CGEvent(keyboardEventSource: eventSource, virtualKey: heldKey.keyCode, keyDown: true)
            keyDown?.flags = flags
            keyDown?.post(tap: .cghidEventTap)
        }
        try? await Task.sleep(nanoseconds: UInt64(min(max(seconds, 0.05), 5) * 1_000_000_000))
        // Always let go, even when the job was stopped mid-hold.
        for heldKey in heldKeys.reversed() {
            flags.remove(heldKey.flag)
            let keyUp = CGEvent(keyboardEventSource: eventSource, virtualKey: heldKey.keyCode, keyDown: false)
            keyUp?.flags = flags
            keyUp?.post(tap: .cghidEventTap)
        }
        return true
    }

    /// Moves the mouse by (deltaX, deltaY) points from `appKitPoint`
    /// (positive y is up), smoothly, with a button held or none. Games turn
    /// the camera this way: Roblox with the right button held, first-person
    /// games with no button. The pointer stays where it ends, since the
    /// game owns it.
    static func moveMouse(from appKitPoint: CGPoint, deltaX: CGFloat, deltaY: CGFloat, button: String, seconds: Double) async {
        let eventSource = CGEventSource(stateID: .hidSystemState)
        let startLocation = quartzPoint(fromAppKit: appKitPoint)
        let mouseButton: CGMouseButton = button == "right" ? .right : .left
        let (downType, dragType, upType): (CGEventType, CGEventType, CGEventType) = button == "right"
            ? (.rightMouseDown, .rightMouseDragged, .rightMouseUp)
            : (.leftMouseDown, .leftMouseDragged, .leftMouseUp)
        let holdsButton = button == "right" || button == "left"

        CGEvent(mouseEventSource: eventSource, mouseType: .mouseMoved, mouseCursorPosition: startLocation, mouseButton: mouseButton)?
            .post(tap: .cghidEventTap)
        if holdsButton {
            CGEvent(mouseEventSource: eventSource, mouseType: downType, mouseCursorPosition: startLocation, mouseButton: mouseButton)?
                .post(tap: .cghidEventTap)
        }
        let stepCount = 20
        let stepDelay = UInt64(min(max(seconds, 0.1), 3) / Double(stepCount) * 1_000_000_000)
        let stepX = deltaX / CGFloat(stepCount)
        let stepY = -deltaY / CGFloat(stepCount)
        var currentLocation = startLocation
        for _ in 0..<stepCount {
            try? await Task.sleep(nanoseconds: stepDelay)
            currentLocation = CGPoint(x: currentLocation.x + stepX, y: currentLocation.y + stepY)
            let moveEvent = CGEvent(mouseEventSource: eventSource, mouseType: holdsButton ? dragType : .mouseMoved,
                                    mouseCursorPosition: currentLocation, mouseButton: mouseButton)
            // Mouse-locked games read the deltas, not the position.
            moveEvent?.setIntegerValueField(.mouseEventDeltaX, value: Int64(stepX.rounded()))
            moveEvent?.setIntegerValueField(.mouseEventDeltaY, value: Int64(stepY.rounded()))
            moveEvent?.post(tap: .cghidEventTap)
        }
        if holdsButton {
            CGEvent(mouseEventSource: eventSource, mouseType: upType, mouseCursorPosition: currentLocation, mouseButton: mouseButton)?
                .post(tap: .cghidEventTap)
        }
    }

    // MARK: Game input

    /// Modifier keys a game may hold on their own (sprint, crouch).
    private static let gameModifierKeyCodes: [String: Int] = [
        "shift": kVK_Shift, "ctrl": kVK_Control, "control": kVK_Control,
        "option": kVK_Option, "alt": kVK_Option
    ]

    /// Presses or lets go of one key without touching the others, so a game
    /// can walk and turn, or sprint and jump, at the same time. Returns
    /// false when the key name isn't known.
    static func setKey(_ keyName: String, isDown: Bool) -> Bool {
        let lowercasedKeyName = keyName.lowercased().trimmingCharacters(in: .whitespaces)
        let keyCode: CGKeyCode
        if let modifierKeyCode = gameModifierKeyCodes[lowercasedKeyName] {
            keyCode = CGKeyCode(modifierKeyCode)
        } else if let namedKeyCode = virtualKeyCode(forKeyName: lowercasedKeyName) {
            keyCode = namedKeyCode
        } else {
            return false
        }
        let eventSource = CGEventSource(stateID: .hidSystemState)
        CGEvent(keyboardEventSource: eventSource, virtualKey: keyCode, keyDown: isDown)?
            .post(tap: .cghidEventTap)
        return true
    }

    /// Turns a game camera like a hand on a mouse: eases in and out, drifts
    /// a little off the straight line, and posts relative deltas that
    /// mouse-locked games read. `button` is "right" (Roblox), "left" or
    /// "none". Runs for `seconds`.
    static func turnCameraSmoothly(deltaX: CGFloat, deltaY: CGFloat, button: String, seconds: Double) async {
        let eventSource = CGEventSource(stateID: .hidSystemState)
        let startLocation = quartzPoint(fromAppKit: NSEvent.mouseLocation)
        let mouseButton: CGMouseButton = button == "right" ? .right : .left
        let holdsButton = button == "right" || button == "left"
        let (downType, dragType, upType): (CGEventType, CGEventType, CGEventType) = button == "right"
            ? (.rightMouseDown, .rightMouseDragged, .rightMouseUp)
            : (.leftMouseDown, .leftMouseDragged, .leftMouseUp)
        if holdsButton {
            CGEvent(mouseEventSource: eventSource, mouseType: downType, mouseCursorPosition: startLocation, mouseButton: mouseButton)?
                .post(tap: .cghidEventTap)
            // Games like Roblox only start turning the camera a frame or
            // two after the button goes down, so drags sent at once are lost.
            try? await Task.sleep(nanoseconds: 60_000_000)
        }
        let clampedSeconds = min(max(seconds, 0.08), 2)
        let stepCount = max(6, Int(clampedSeconds * 90))
        let stepDelayNanoseconds = UInt64(clampedSeconds / Double(stepCount) * 1_000_000_000)
        // A slight sideways bow, so the path isn't a ruler-straight line.
        let bowAmount = CGFloat.random(in: -0.08...0.08) * max(abs(deltaX), abs(deltaY))
        var postedX: CGFloat = 0
        var postedY: CGFloat = 0
        var currentLocation = startLocation
        for stepIndex in 1...stepCount {
            try? await Task.sleep(nanoseconds: stepDelayNanoseconds)
            let progress = CGFloat(stepIndex) / CGFloat(stepCount)
            // Smoothstep: slow start, quick middle, slow end.
            let easedProgress = progress * progress * (3 - 2 * progress)
            let bow = sin(progress * .pi) * bowAmount
            let targetX = deltaX * easedProgress + (deltaY != 0 ? bow : 0)
            let targetY = -deltaY * easedProgress + (deltaY == 0 ? bow * 0.3 : 0)
            let stepX = (targetX - postedX).rounded()
            let stepY = (targetY - postedY).rounded()
            guard stepX != 0 || stepY != 0 else { continue }
            postedX += stepX
            postedY += stepY
            currentLocation = CGPoint(x: currentLocation.x + stepX, y: currentLocation.y + stepY)
            let moveEvent = CGEvent(mouseEventSource: eventSource, mouseType: holdsButton ? dragType : .mouseMoved,
                                    mouseCursorPosition: currentLocation, mouseButton: mouseButton)
            moveEvent?.setIntegerValueField(.mouseEventDeltaX, value: Int64(stepX))
            moveEvent?.setIntegerValueField(.mouseEventDeltaY, value: Int64(stepY))
            moveEvent?.post(tap: .cghidEventTap)
        }
        if holdsButton {
            CGEvent(mouseEventSource: eventSource, mouseType: upType, mouseCursorPosition: currentLocation, mouseButton: mouseButton)?
                .post(tap: .cghidEventTap)
        }
    }

    /// The points a drag passes through, from `start` to `end`: eased (slow
    /// start and end), a few points past the start first so drag-and-drop
    /// lists notice the drag, and always ending exactly on `end`. Pure, so
    /// it can be tested.
    nonisolated static func dragPath(from start: CGPoint, to end: CGPoint, stepCount: Int) -> [CGPoint] {
        let clampedStepCount = max(4, stepCount)
        // Web drag-and-drop (sortable lists, kanban boards) only starts once
        // the pointer moved a few pixels with the button down.
        let distance = hypot(end.x - start.x, end.y - start.y)
        let nudgeLength: CGFloat = min(8, distance / 4)
        let nudge = distance > 0
            ? CGPoint(x: start.x + (end.x - start.x) / distance * nudgeLength, y: start.y + (end.y - start.y) / distance * nudgeLength)
            : start
        var points = [nudge]
        for stepIndex in 1...clampedStepCount {
            let progress = CGFloat(stepIndex) / CGFloat(clampedStepCount)
            let easedProgress = progress * progress * (3 - 2 * progress)
            points.append(CGPoint(x: nudge.x + (end.x - nudge.x) * easedProgress, y: nudge.y + (end.y - nudge.y) * easedProgress))
        }
        points[points.count - 1] = end
        return points
    }

    /// Drags like a hand with a mouse: presses at `start`, waits a moment
    /// (lists that need a press-and-hold), moves over about half a second,
    /// rests over the drop spot so it can highlight, then lets go. Both
    /// points are global AppKit points.
    static func drag(from start: CGPoint, to end: CGPoint) async {
        let eventSource = CGEventSource(stateID: .hidSystemState)
        let quartzStart = quartzPoint(fromAppKit: start)
        let quartzEnd = quartzPoint(fromAppKit: end)
        CGEvent(mouseEventSource: eventSource, mouseType: .mouseMoved, mouseCursorPosition: quartzStart, mouseButton: .left)?
            .post(tap: .cghidEventTap)
        try? await Task.sleep(nanoseconds: 80_000_000)
        CGEvent(mouseEventSource: eventSource, mouseType: .leftMouseDown, mouseCursorPosition: quartzStart, mouseButton: .left)?
            .post(tap: .cghidEventTap)
        try? await Task.sleep(nanoseconds: 180_000_000)
        let pathPoints = dragPath(from: quartzStart, to: quartzEnd, stepCount: 30)
        for pathPoint in pathPoints {
            CGEvent(mouseEventSource: eventSource, mouseType: .leftMouseDragged, mouseCursorPosition: pathPoint, mouseButton: .left)?
                .post(tap: .cghidEventTap)
            try? await Task.sleep(nanoseconds: 16_000_000)
        }
        // Drop targets highlight on hover; letting go at once can miss them.
        try? await Task.sleep(nanoseconds: 200_000_000)
        CGEvent(mouseEventSource: eventSource, mouseType: .leftMouseDragged, mouseCursorPosition: quartzEnd, mouseButton: .left)?
            .post(tap: .cghidEventTap)
        try? await Task.sleep(nanoseconds: 60_000_000)
        CGEvent(mouseEventSource: eventSource, mouseType: .leftMouseUp, mouseCursorPosition: quartzEnd, mouseButton: .left)?
            .post(tap: .cghidEventTap)
        DottieScreenJobPointer.notePlaced(quartzEnd)
    }

    /// Scrolls whatever is under the pointer, or under `appKitPoint` when
    /// given (the pointer goes back where it was afterwards).
    static func scroll(direction: DottieScreenAction.ScrollDirection, amount: Int, at appKitPoint: CGPoint? = nil) {
        let clampedAmount = max(1, min(amount, 10))
        let linesPerStep: Int32 = 4
        if let appKitPoint {
            let (backgroundVerticalLines, backgroundHorizontalLines): (Int32, Int32)
            switch direction {
            case .down: (backgroundVerticalLines, backgroundHorizontalLines) = (-linesPerStep, 0)
            case .up: (backgroundVerticalLines, backgroundHorizontalLines) = (linesPerStep, 0)
            case .right: (backgroundVerticalLines, backgroundHorizontalLines) = (0, -linesPerStep)
            case .left: (backgroundVerticalLines, backgroundHorizontalLines) = (0, linesPerStep)
            }
            // During a screen job the content scrolls without the pointer moving there.
            if DottieBackgroundInput.scroll(verticalLines: backgroundVerticalLines, horizontalLines: backgroundHorizontalLines,
                                            steps: clampedAmount, at: appKitPoint) {
                return
            }
        }
        let eventSource = CGEventSource(stateID: .hidSystemState)
        let originalMouseLocation = quartzPoint(fromAppKit: NSEvent.mouseLocation)
        if let appKitPoint {
            CGEvent(mouseEventSource: eventSource, mouseType: .mouseMoved, mouseCursorPosition: quartzPoint(fromAppKit: appKitPoint), mouseButton: .left)?
                .post(tap: .cghidEventTap)
        }
        defer {
            if let appKitPoint, DottieScreenJobPointer.keepsPointerWhereItActs {
                DottieScreenJobPointer.notePlaced(quartzPoint(fromAppKit: appKitPoint))
            } else if appKitPoint != nil {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                    CGWarpMouseCursorPosition(originalMouseLocation)
                    CGAssociateMouseAndMouseCursorPosition(1)
                }
            }
        }
        for _ in 0..<clampedAmount {
            let verticalLines: Int32
            let horizontalLines: Int32
            switch direction {
            case .down: (verticalLines, horizontalLines) = (-linesPerStep, 0)
            case .up: (verticalLines, horizontalLines) = (linesPerStep, 0)
            case .right: (verticalLines, horizontalLines) = (0, -linesPerStep)
            case .left: (verticalLines, horizontalLines) = (0, linesPerStep)
            }
            let scrollEvent = CGEvent(scrollWheelEvent2Source: eventSource, units: .line, wheelCount: 2,
                                      wheel1: verticalLines, wheel2: horizontalLines, wheel3: 0)
            if let appKitPoint {
                scrollEvent?.location = quartzPoint(fromAppKit: appKitPoint)
            }
            scrollEvent?.post(tap: .cghidEventTap)
        }
    }

    /// Quartz events use a top-left origin on the primary display.
    static func quartzPoint(fromAppKit appKitPoint: CGPoint) -> CGPoint {
        let primaryDisplayHeight = NSScreen.screens.first?.frame.maxY ?? 0
        return CGPoint(x: appKitPoint.x, y: primaryDisplayHeight - appKitPoint.y)
    }

    private static func virtualKeyCode(forKeyName keyName: String) -> CGKeyCode? {
        let namedKeys: [String: Int] = [
            "enter": kVK_Return, "return": kVK_Return, "tab": kVK_Tab, "space": kVK_Space,
            "escape": kVK_Escape, "esc": kVK_Escape, "delete": kVK_Delete, "backspace": kVK_Delete,
            "forwarddelete": kVK_ForwardDelete, "up": kVK_UpArrow, "down": kVK_DownArrow,
            "left": kVK_LeftArrow, "right": kVK_RightArrow, "pageup": kVK_PageUp, "pagedown": kVK_PageDown,
            "home": kVK_Home, "end": kVK_End,
            "f1": kVK_F1, "f2": kVK_F2, "f3": kVK_F3, "f4": kVK_F4, "f5": kVK_F5, "f6": kVK_F6,
            "f7": kVK_F7, "f8": kVK_F8, "f9": kVK_F9, "f10": kVK_F10, "f11": kVK_F11, "f12": kVK_F12,
            "a": kVK_ANSI_A, "b": kVK_ANSI_B, "c": kVK_ANSI_C, "d": kVK_ANSI_D, "e": kVK_ANSI_E,
            "f": kVK_ANSI_F, "g": kVK_ANSI_G, "h": kVK_ANSI_H, "i": kVK_ANSI_I, "j": kVK_ANSI_J,
            "k": kVK_ANSI_K, "l": kVK_ANSI_L, "m": kVK_ANSI_M, "n": kVK_ANSI_N, "o": kVK_ANSI_O,
            "p": kVK_ANSI_P, "q": kVK_ANSI_Q, "r": kVK_ANSI_R, "s": kVK_ANSI_S, "t": kVK_ANSI_T,
            "u": kVK_ANSI_U, "v": kVK_ANSI_V, "w": kVK_ANSI_W, "x": kVK_ANSI_X, "y": kVK_ANSI_Y,
            "z": kVK_ANSI_Z,
            "0": kVK_ANSI_0, "1": kVK_ANSI_1, "2": kVK_ANSI_2, "3": kVK_ANSI_3, "4": kVK_ANSI_4,
            "5": kVK_ANSI_5, "6": kVK_ANSI_6, "7": kVK_ANSI_7, "8": kVK_ANSI_8, "9": kVK_ANSI_9,
            "[": kVK_ANSI_LeftBracket, "]": kVK_ANSI_RightBracket, "-": kVK_ANSI_Minus, "=": kVK_ANSI_Equal,
            ";": kVK_ANSI_Semicolon, "'": kVK_ANSI_Quote, ",": kVK_ANSI_Comma, ".": kVK_ANSI_Period,
            "/": kVK_ANSI_Slash, "\\": kVK_ANSI_Backslash, "`": kVK_ANSI_Grave
        ]
        return namedKeys[keyName].map { CGKeyCode($0) }
    }
}
