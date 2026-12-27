//
//  DottieBackgroundInput.swift
//  leanring-buddy
//
//  Clicks during a screen job that leave the user's mouse pointer where it
//  is (Wasee, 19 Dec). A screen job used to move the real pointer to every
//  click and leave it there, so the user couldn't touch the mouse while
//  Dottie worked. Now a click presses the control through Accessibility
//  (a button's own press, a text box's focus), or else sends the click to
//  that app only, at that spot, without moving the pointer. The real
//  pointer is still used where it has to be: hovers, drags, holding the
//  mouse, a click from a hover menu, Dottie's own windows, and an app
//  where a click sent this way changed nothing.
//

import AppKit
import ApplicationServices
import Foundation

/// The pure parts, so they can be tested.
nonisolated enum DottieBackgroundInputPlan {
    /// UserDefaults key for Settings' "Work without moving my mouse" (on by default).
    static let settingKey = "dottieWorkWithoutMovingPointer"

    /// How a click gets done.
    enum Way: Equatable {
        /// The control's own Accessibility press (buttons, links, checkboxes, menu items…).
        case pressControl
        /// Accessibility focus on a text box, so typing lands there.
        case focusTextBox
        /// The click sent to the app under the spot only; the pointer stays.
        case sendToApp
        /// The real pointer moves there and clicks, as before.
        case realPointer
    }

    /// Roles whose Accessibility press does what a click does.
    static let pressableRoles: Set<String> = [
        "AXButton", "AXLink", "AXCheckBox", "AXRadioButton", "AXMenuItem", "AXMenuBarItem",
        "AXPopUpButton", "AXMenuButton", "AXDisclosureTriangle", "AXSwitch", "AXToggle"
    ]

    /// Text boxes a click only focuses.
    static let textBoxRoles: Set<String> = ["AXTextField", "AXTextArea", "AXSearchField", "AXComboBox"]

    /// How far up from the element under the spot to look for the control
    /// (the words inside a button are often their own element).
    static let parentLevelsToCheck = 3

    /// What a click is and where, for choosing the way.
    struct ClickSituation: Equatable {
        var isSettingOn = true
        var isScreenJobRunning = true
        var clickCount = 1
        var isRightClick = false
        /// The pointer rests on a hover menu: it has to glide to the item.
        var pointerRestsOnHoverSpot = false
        /// Roles from the element under the spot upwards (nearest first).
        var rolesFromSpotUpwards: [String] = []
        /// Whether each of those elements offers AXPress, in the same order.
        var offersPressFromSpotUpwards: [Bool] = []
        /// The app under the spot is Dottie herself (her overlay or notch).
        var isDottiesOwnWindow = false
        /// No app was found under the spot.
        var hasAppUnderSpot = true
        /// A click sent to this app earlier in the job changed nothing.
        var appNeedsRealPointer = false
        /// A control's own press said it worked in this app but changed nothing.
        var pressDidNothingInApp = false
        /// Finder's file names are text boxes to Accessibility, but a click
        /// on one selects the file; focusing it selects nothing.
        var isInFinder = false
    }

    /// The way to click: the control's press, a text box's focus, a click
    /// sent to the app, or the real pointer when nothing else fits.
    static func way(for situation: ClickSituation) -> Way {
        guard situation.isSettingOn, situation.isScreenJobRunning,
              !situation.pointerRestsOnHoverSpot,
              !situation.isDottiesOwnWindow, situation.hasAppUnderSpot else { return .realPointer }
        let isPlainClick = situation.clickCount == 1 && !situation.isRightClick
        if isPlainClick {
            for (levelIndex, role) in situation.rolesFromSpotUpwards.prefix(parentLevelsToCheck + 1).enumerated() {
                let offersPress = situation.offersPressFromSpotUpwards.indices.contains(levelIndex) && situation.offersPressFromSpotUpwards[levelIndex]
                if pressableRoles.contains(role), offersPress {
                    return situation.pressDidNothingInApp ? .realPointer : .pressControl
                }
                // A text box is only the element right under the spot, never a parent.
                if levelIndex == 0, textBoxRoles.contains(role), !(situation.isInFinder && role == "AXTextField") { return .focusTextBox }
            }
        }
        return situation.appNeedsRealPointer ? .realPointer : .sendToApp
    }

    /// Whether a click that changed nothing is done once more, now with the
    /// real pointer. Never a button that could send, pay, save or delete:
    /// it may have worked without showing it.
    @MainActor static func mayClickAgainWithRealPointer(label: String) -> Bool {
        !DottieAwayMode.isRiskyLabel(label) && !DottieScriptRecordCheck.isFinalButton(label)
    }

    /// Which level (0 = the element under the spot) holds the control to press, or nil.
    static func pressLevel(rolesFromSpotUpwards: [String], offersPressFromSpotUpwards: [Bool]) -> Int? {
        for (levelIndex, role) in rolesFromSpotUpwards.prefix(parentLevelsToCheck + 1).enumerated()
        where pressableRoles.contains(role) && offersPressFromSpotUpwards.indices.contains(levelIndex) && offersPressFromSpotUpwards[levelIndex] {
            return levelIndex
        }
        return nil
    }

    /// Whether the setting is on: unset means on.
    static func isSettingOn(storedValue: Any?) -> Bool {
        (storedValue as? Bool) ?? true
    }
}

/// Does screen-job clicks without moving the user's pointer.
@MainActor
enum DottieBackgroundInput {
    /// Apps (by process id) where a click sent to the app changed nothing
    /// this job, so their clicks use the real pointer for the rest of it.
    private static var processesNeedingRealPointer: Set<pid_t> = []
    /// Apps where a control's own press said it worked and changed nothing.
    private static var processesWherePressDoesNothing: Set<pid_t> = []
    /// The app the last sent click went to, if it was sent to the app.
    private static var lastSentClickProcessID: pid_t?
    /// The app whose control the last click pressed, if it was a press.
    private static var lastPressProcessID: pid_t?

    static var isSettingOn: Bool {
        DottieBackgroundInputPlan.isSettingOn(storedValue: UserDefaults.standard.object(forKey: DottieBackgroundInputPlan.settingKey))
    }

    /// A new job starts with every app trusted again.
    static func beginJob() {
        processesNeedingRealPointer = []
        processesWherePressDoesNothing = []
        lastSentClickProcessID = nil
        lastPressProcessID = nil
    }

    /// The last move changed nothing on screen. If it was a click sent to
    /// an app, that app gets the real pointer from now on in this job.
    /// Returns whether the move was a click made without the pointer, so the
    /// same click with the real pointer may still work: it used to be struck
    /// off after the try that never reached the app (Wasee, 27 Dec: "it
    /// doesn't click when it's saying it's clicking").
    @discardableResult
    static func noteLastMoveChangedNothing() -> Bool {
        if let lastPressProcessID {
            processesWherePressDoesNothing.insert(lastPressProcessID)
            self.lastPressProcessID = nil
            DottieLog.notice("🖱️ Pressing a control changed nothing; using the real pointer for that app's controls for the rest of the job")
            return true
        }
        guard let lastSentClickProcessID else { return false }
        if processesNeedingRealPointer.insert(lastSentClickProcessID).inserted {
            DottieLog.notice("🖱️ A click sent to an app changed nothing; using the real pointer there for the rest of the job")
        }
        self.lastSentClickProcessID = nil
        return true
    }

    /// Clicks at `appKitPoint` without moving the pointer when it can.
    /// Returns false when the caller should click with the real pointer.
    static func click(at appKitPoint: CGPoint, clickCount: Int, isRightClick: Bool) -> Bool {
        lastSentClickProcessID = nil
        lastPressProcessID = nil
        let quartzPoint = DottieScreenActionPerformer.quartzPoint(fromAppKit: appKitPoint)
        let elementsFromSpotUpwards = elementChain(atQuartzPoint: quartzPoint)
        let processID = elementsFromSpotUpwards.first.flatMap(owningProcessID(of:))
        let ownProcessID = ProcessInfo.processInfo.processIdentifier
        let situation = DottieBackgroundInputPlan.ClickSituation(
            isSettingOn: isSettingOn,
            isScreenJobRunning: DottieScreenJobPointer.keepsPointerWhereItActs,
            clickCount: clickCount,
            isRightClick: isRightClick,
            pointerRestsOnHoverSpot: DottieScreenJobPointer.restsOnHoverSpot,
            rolesFromSpotUpwards: elementsFromSpotUpwards.map(role(of:)),
            offersPressFromSpotUpwards: elementsFromSpotUpwards.map(offersPress(_:)),
            isDottiesOwnWindow: processID == ownProcessID,
            hasAppUnderSpot: processID != nil,
            appNeedsRealPointer: processID.map(processesNeedingRealPointer.contains) ?? false,
            pressDidNothingInApp: processID.map(processesWherePressDoesNothing.contains) ?? false,
            isInFinder: processID.flatMap { NSRunningApplication(processIdentifier: $0)?.bundleIdentifier } == DottieJevQuickCommands.finderBundleIdentifier
        )
        switch DottieBackgroundInputPlan.way(for: situation) {
        case .pressControl:
            guard let pressLevel = DottieBackgroundInputPlan.pressLevel(rolesFromSpotUpwards: situation.rolesFromSpotUpwards,
                                                                       offersPressFromSpotUpwards: situation.offersPressFromSpotUpwards),
                  AXUIElementPerformAction(elementsFromSpotUpwards[pressLevel], kAXPressAction as CFString) == .success else {
                return sendClick(to: processID, atQuartzPoint: quartzPoint, clickCount: clickCount, isRightClick: isRightClick)
            }
            lastPressProcessID = processID
            return true
        case .focusTextBox:
            let textBox = elementsFromSpotUpwards[0]
            if AXUIElementSetAttributeValue(textBox, kAXFocusedAttribute as CFString, kCFBooleanTrue) == .success, isFocused(textBox) {
                return true
            }
            return sendClick(to: processID, atQuartzPoint: quartzPoint, clickCount: clickCount, isRightClick: isRightClick)
        case .sendToApp:
            return sendClick(to: processID, atQuartzPoint: quartzPoint, clickCount: clickCount, isRightClick: isRightClick)
        case .realPointer:
            return false
        }
    }

    /// Scrolls the content at `appKitPoint` in the app there, without
    /// moving the pointer. Returns false when the caller should use the real pointer.
    static func scroll(verticalLines: Int32, horizontalLines: Int32, steps: Int, at appKitPoint: CGPoint) -> Bool {
        guard isSettingOn, DottieScreenJobPointer.keepsPointerWhereItActs, !DottieScreenJobPointer.restsOnHoverSpot else { return false }
        let quartzPoint = DottieScreenActionPerformer.quartzPoint(fromAppKit: appKitPoint)
        guard let element = elementChain(atQuartzPoint: quartzPoint).first,
              let processID = owningProcessID(of: element),
              processID != ProcessInfo.processInfo.processIdentifier,
              !processesNeedingRealPointer.contains(processID) else { return false }
        lastPressProcessID = nil
        let eventSource = CGEventSource(stateID: .hidSystemState)
        for _ in 0..<max(1, steps) {
            let scrollEvent = CGEvent(scrollWheelEvent2Source: eventSource, units: .line, wheelCount: 2,
                                      wheel1: verticalLines, wheel2: horizontalLines, wheel3: 0)
            scrollEvent?.location = quartzPoint
            scrollEvent?.postToPid(processID)
        }
        lastSentClickProcessID = processID
        return true
    }

    // MARK: - Accessibility and events

    private static func sendClick(to processID: pid_t?, atQuartzPoint quartzPoint: CGPoint, clickCount: Int, isRightClick: Bool) -> Bool {
        guard let processID, processID != ProcessInfo.processInfo.processIdentifier,
              !processesNeedingRealPointer.contains(processID) else { return false }
        let eventSource = CGEventSource(stateID: .hidSystemState)
        let (downType, upType): (CGEventType, CGEventType) = isRightClick ? (.rightMouseDown, .rightMouseUp) : (.leftMouseDown, .leftMouseUp)
        let mouseButton: CGMouseButton = isRightClick ? .right : .left
        for clickNumber in 1...max(1, clickCount) {
            let mouseDown = CGEvent(mouseEventSource: eventSource, mouseType: downType, mouseCursorPosition: quartzPoint, mouseButton: mouseButton)
            let mouseUp = CGEvent(mouseEventSource: eventSource, mouseType: upType, mouseCursorPosition: quartzPoint, mouseButton: mouseButton)
            mouseDown?.setIntegerValueField(.mouseEventClickState, value: Int64(clickNumber))
            mouseUp?.setIntegerValueField(.mouseEventClickState, value: Int64(clickNumber))
            mouseDown?.postToPid(processID)
            mouseUp?.postToPid(processID)
        }
        lastSentClickProcessID = processID
        return true
    }

    /// The element under the spot and its parents, nearest first. Dottie's
    /// own see-through windows (the cursor overlay, drawings) are skipped:
    /// the app whose window is under them is asked instead.
    private static func elementChain(atQuartzPoint quartzPoint: CGPoint) -> [AXUIElement] {
        let ownProcessID = ProcessInfo.processInfo.processIdentifier
        var elementUnderSpot = element(in: AXUIElementCreateSystemWide(), atQuartzPoint: quartzPoint)
        if elementUnderSpot.flatMap(owningProcessID(of:)) == ownProcessID,
           let otherAppProcessID = processIDOfTopWindow(atQuartzPoint: quartzPoint, skipping: ownProcessID) {
            elementUnderSpot = element(in: AXUIElementCreateApplication(otherAppProcessID), atQuartzPoint: quartzPoint)
        }
        guard let elementUnderSpot else { return [] }
        var chain = [elementUnderSpot]
        while chain.count <= DottieBackgroundInputPlan.parentLevelsToCheck {
            var parentValue: CFTypeRef?
            guard AXUIElementCopyAttributeValue(chain[chain.count - 1], kAXParentAttribute as CFString, &parentValue) == .success,
                  let parent = DottieAccessibilityCast.element(parentValue) else { break }
            chain.append(parent)
        }
        return chain
    }

    private static func element(in containerElement: AXUIElement, atQuartzPoint quartzPoint: CGPoint) -> AXUIElement? {
        var foundElement: AXUIElement?
        guard AXUIElementCopyElementAtPosition(containerElement, Float(quartzPoint.x), Float(quartzPoint.y), &foundElement) == .success else { return nil }
        return foundElement
    }

    /// The app owning the frontmost normal window under the spot, apart from `skippedProcessID`.
    private static func processIDOfTopWindow(atQuartzPoint quartzPoint: CGPoint, skipping skippedProcessID: pid_t) -> pid_t? {
        guard let windowList = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else { return nil }
        for windowInfo in windowList {
            guard (windowInfo[kCGWindowLayer as String] as? Int) == 0,
                  let windowProcessID = windowInfo[kCGWindowOwnerPID as String] as? Int32, windowProcessID != skippedProcessID,
                  let boundsDictionary = windowInfo[kCGWindowBounds as String] as? NSDictionary,
                  let windowBounds = CGRect(dictionaryRepresentation: boundsDictionary as CFDictionary),
                  windowBounds.contains(quartzPoint) else { continue }
            return windowProcessID
        }
        return nil
    }

    private static func role(of element: AXUIElement) -> String {
        var roleValue: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXRoleAttribute as CFString, &roleValue) == .success else { return "" }
        return roleValue as? String ?? ""
    }

    private static func offersPress(_ element: AXUIElement) -> Bool {
        var actionNames: CFArray?
        guard AXUIElementCopyActionNames(element, &actionNames) == .success,
              let names = actionNames as? [String] else { return false }
        return names.contains(kAXPressAction as String)
    }

    private static func owningProcessID(of element: AXUIElement) -> pid_t? {
        var processID: pid_t = 0
        guard AXUIElementGetPid(element, &processID) == .success, processID > 0 else { return nil }
        return processID
    }

    private static func isFocused(_ element: AXUIElement) -> Bool {
        var focusedValue: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXFocusedAttribute as CFString, &focusedValue) == .success else { return false }
        return (focusedValue as? Bool) ?? false
    }
}
