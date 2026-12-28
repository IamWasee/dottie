//
//  DottieUserTakeover.swift
//  leanring-buddy
//
//  A screen job steps aside while the user uses their Mac (Wasee, 19 Dec):
//  moving the mouse, clicking, scrolling or typing pauses the job before
//  its next move, and it carries on by itself once the user has left the
//  mouse and keyboard alone for two seconds. Escape pressed once pauses it
//  too; Escape twice within a second stops it. Only the user's own input
//  counts: the moves Dottie posts carry her own process id.
//

import AppKit
import CoreGraphics
import Foundation

/// The pure parts, so they can be tested.
nonisolated enum DottieUserTakeoverPlan {
    /// UserDefaults key for Settings' "Pause when I use the mouse or keyboard" (on by default).
    static let settingKey = "dottiePauseWhenIUseTheMac"
    /// How long the user leaves the mouse and keyboard alone before the job carries on.
    static let quietSecondsBeforeCarryingOn: TimeInterval = 2
    /// Two Escapes this close together stop the job.
    static let doubleEscapeSeconds: TimeInterval = 1
    /// Pointer movement smaller than this (in points, added up) is a hand
    /// resting on the trackpad, not the user taking over.
    static let pointerMovementThatCounts: Double = 6
    /// Movement is added up over this long before it's forgotten.
    static let pointerMovementWindowSeconds: TimeInterval = 0.5

    enum InputKind: Equatable {
        case pointerMoved(distance: Double)
        case click
        case scroll
        case key
    }

    /// Input from the keyboard and mouse carries process id 0; Dottie's own
    /// moves carry hers. Anything not hers is the user's.
    static func isFromTheUser(sourceProcessID: Int64, ownProcessID: Int64) -> Bool {
        sourceProcessID != ownProcessID
    }

    /// Whether this input means the user is using the Mac. A small pointer
    /// movement counts only once it adds up past the threshold.
    static func countsAsTakingOver(_ inputKind: InputKind, movementSoFar: Double) -> Bool {
        switch inputKind {
        case .pointerMoved(let distance): return movementSoFar + abs(distance) >= pointerMovementThatCounts
        case .click, .scroll, .key: return true
        }
    }

    /// Whether the user is still busy: they used the Mac within the last two seconds.
    static func isUserBusy(lastUserInputAt: Date?, now: Date) -> Bool {
        guard let lastUserInputAt else { return false }
        return now.timeIntervalSince(lastUserInputAt) < quietSecondsBeforeCarryingOn
    }

    /// Whether this Escape is the second one within a second.
    static func isSecondEscape(previousEscapeAt: Date?, now: Date) -> Bool {
        guard let previousEscapeAt else { return false }
        let secondsBetween = now.timeIntervalSince(previousEscapeAt)
        return secondsBetween >= 0 && secondsBetween <= doubleEscapeSeconds
    }

    /// What the notch says while the job waits for the user.
    static let pausedStepText = "paused while you use your Mac · I'll carry on when you stop"
    /// What the notch says after one Escape.
    static let escapeOncePausedStepText = "paused · press Escape again to stop"

    /// Whether the setting is on: unset means on.
    static func isSettingOn(storedValue: Any?) -> Bool {
        (storedValue as? Bool) ?? true
    }
}

/// Watches the user's own mouse and keyboard while a screen job runs.
@MainActor
final class DottieUserTakeover {
    static let shared = DottieUserTakeover()

    private var eventTap: CFMachPort?
    private var eventTapRunLoopSource: CFRunLoopSource?
    private var currentJobNumber: Int?
    private(set) var lastUserInputAt: Date?
    private var lastEscapeAt: Date?
    private var pointerMovementSoFar: Double = 0
    private var pointerMovementWindowStartedAt = Date.distantPast

    var isSettingOn: Bool {
        DottieUserTakeoverPlan.isSettingOn(storedValue: UserDefaults.standard.object(forKey: DottieUserTakeoverPlan.settingKey))
    }

    /// A guide is showing the user something: a running job's moves wait
    /// until it ends, whatever the setting says.
    var isHeldForGuide = false

    /// True while a running job's moves should wait: the user has used the
    /// Mac in the last two seconds (and the setting is on), or a guide runs.
    var isUserBusy: Bool {
        guard currentJobNumber != nil else { return false }
        return isHeldForGuide || (isSettingOn && DottieUserTakeoverPlan.isUserBusy(lastUserInputAt: lastUserInputAt, now: Date()))
    }

    func beginJob(jobNumber: Int) {
        currentJobNumber = jobNumber
        lastUserInputAt = nil
        lastEscapeAt = nil
        pointerMovementSoFar = 0
        installEventTap()
    }

    /// Stops watching. A newer job's watch is left alone.
    func endJob(_ jobNumber: Int) {
        guard currentJobNumber == jobNumber else { return }
        currentJobNumber = nil
        lastUserInputAt = nil
        removeEventTap()
    }

    /// Waits, before a move, while the user is using the Mac. `progress`
    /// shows the pause in the notch and that the job carries on after.
    func waitWhileUserIsBusy(progress: (String) -> Void) async {
        guard isUserBusy else { return }
        DottieLog.notice("✋ The user is using the Mac, so the screen job waits")
        progress(DottieUserTakeoverPlan.pausedStepText)
        while isUserBusy, !Task.isCancelled {
            try? await Task.sleep(nanoseconds: 200_000_000)
        }
        if !Task.isCancelled {
            progress("carrying on")
        }
    }

    /// The user pressed Escape while a job runs. Returns true for the
    /// second press within a second (stop the job); the first only pauses it.
    func noteEscape() -> Bool {
        let now = Date()
        let isSecondPress = DottieUserTakeoverPlan.isSecondEscape(previousEscapeAt: lastEscapeAt, now: now)
        lastEscapeAt = isSecondPress ? nil : now
        lastUserInputAt = now
        return isSecondPress
    }

    /// One input event from the tap.
    fileprivate func note(_ inputKind: DottieUserTakeoverPlan.InputKind) {
        let now = Date()
        if now.timeIntervalSince(pointerMovementWindowStartedAt) > DottieUserTakeoverPlan.pointerMovementWindowSeconds {
            pointerMovementSoFar = 0
            pointerMovementWindowStartedAt = now
        }
        let takesOver = DottieUserTakeoverPlan.countsAsTakingOver(inputKind, movementSoFar: pointerMovementSoFar)
        if case .pointerMoved(let distance) = inputKind {
            pointerMovementSoFar += abs(distance)
        }
        if takesOver {
            lastUserInputAt = now
            pointerMovementSoFar = 0
        }
    }

    // MARK: - The event tap

    private func installEventTap() {
        guard eventTap == nil else { return }
        let watchedEventTypes: [CGEventType] = [
            .mouseMoved, .leftMouseDown, .rightMouseDown, .otherMouseDown,
            .leftMouseDragged, .rightMouseDragged, .scrollWheel, .keyDown
        ]
        let eventMask = watchedEventTypes.reduce(CGEventMask(0)) { currentMask, eventType in
            currentMask | (CGEventMask(1) << eventType.rawValue)
        }
        let eventTapCallback: CGEventTapCallBack = { _, eventType, event, _ in
            DottieUserTakeover.handleTapEvent(eventType: eventType, event: event)
            return Unmanaged.passUnretained(event)
        }
        // Listen only: the user's input always reaches their apps.
        guard let createdEventTap = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .tailAppendEventTap, options: .listenOnly,
                                                      eventsOfInterest: eventMask, callback: eventTapCallback, userInfo: nil) else {
            DottieLog.warning("⚠️ Couldn't watch the mouse and keyboard during the screen job")
            return
        }
        guard let createdRunLoopSource = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, createdEventTap, 0) else {
            CFMachPortInvalidate(createdEventTap)
            return
        }
        eventTap = createdEventTap
        eventTapRunLoopSource = createdRunLoopSource
        CFRunLoopAddSource(CFRunLoopGetMain(), createdRunLoopSource, .commonModes)
        CGEvent.tapEnable(tap: createdEventTap, enable: true)
    }

    private func removeEventTap() {
        if let eventTapRunLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), eventTapRunLoopSource, .commonModes)
            self.eventTapRunLoopSource = nil
        }
        if let eventTap {
            CFMachPortInvalidate(eventTap)
            self.eventTap = nil
        }
    }

    /// Runs on the main run loop, where the tap's source was added.
    private nonisolated static func handleTapEvent(eventType: CGEventType, event: CGEvent) {
        if eventType == .tapDisabledByTimeout || eventType == .tapDisabledByUserInput {
            MainActor.assumeIsolated {
                if let eventTap = DottieUserTakeover.shared.eventTap {
                    CGEvent.tapEnable(tap: eventTap, enable: true)
                }
            }
            return
        }
        let ownProcessID = Int64(ProcessInfo.processInfo.processIdentifier)
        guard DottieUserTakeoverPlan.isFromTheUser(sourceProcessID: event.getIntegerValueField(.eventSourceUnixProcessID),
                                                   ownProcessID: ownProcessID) else { return }
        let inputKind: DottieUserTakeoverPlan.InputKind
        switch eventType {
        case .mouseMoved, .leftMouseDragged, .rightMouseDragged:
            let distance = abs(event.getDoubleValueField(.mouseEventDeltaX)) + abs(event.getDoubleValueField(.mouseEventDeltaY))
            inputKind = .pointerMoved(distance: distance)
        case .scrollWheel:
            inputKind = .scroll
        case .keyDown:
            // Escape is handled by the shortcut monitor (once pauses, twice stops).
            guard event.getIntegerValueField(.keyboardEventKeycode) != 53 else { return }
            inputKind = .key
        default:
            inputKind = .click
        }
        MainActor.assumeIsolated {
            DottieUserTakeover.shared.note(inputKind)
        }
    }
}
