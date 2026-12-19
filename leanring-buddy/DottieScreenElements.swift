//
//  DottieScreenElements.swift
//  leanring-buddy
//
//  The front window's controls as a numbered list for the screen job's
//  step model (Wasee, 19 Dec). Each look, the model gets the buttons,
//  links, text boxes and menus Accessibility reads in the front window,
//  numbered, with where each sits; it can act on one by its number
//  ("element": 7) instead of guessing a box on the screenshot. Right
//  before acting, Dottie reads that control again and refuses if it's gone,
//  now says something else or moved, so a move planned on an older screen
//  never lands on the wrong thing.
//

import AppKit
import ApplicationServices
import Foundation

/// The pure parts, so they can be tested.
enum DottieScreenElementsPlan {
    /// One control, where it sits on the screenshot (0-1000).
    struct Element: Equatable {
        var number: Int
        var role: String
        var kind: String
        var label: String
        var centerX: Double
        var centerY: Double
    }

    /// The most controls listed in one look; more would cost more than they help.
    static let maximumListed = 60
    /// Moved further than this (0-1000 across the screenshot) means it's not where the model saw it.
    static let movedTooFarDistance: Double = 15

    /// The controls worth listing, each once, top to bottom then left to
    /// right, numbered from 1, at most `maximumListed`.
    static func numbered(_ candidates: [Element]) -> [Element] {
        var keptElements: [Element] = []
        for candidate in candidates.sorted(by: { ($0.centerY, $0.centerX) < ($1.centerY, $1.centerX) }) {
            let trimmedLabel = candidate.label.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmedLabel.isEmpty else { continue }
            let isDuplicate = keptElements.contains { keptElement in
                keptElement.kind == candidate.kind && keptElement.label == trimmedLabel
                    && abs(keptElement.centerX - candidate.centerX) < 10 && abs(keptElement.centerY - candidate.centerY) < 10
            }
            guard !isDuplicate else { continue }
            var keptElement = candidate
            keptElement.label = trimmedLabel
            keptElements.append(keptElement)
            if keptElements.count == maximumListed { break }
        }
        return keptElements.enumerated().map { index, element in
            var numberedElement = element
            numberedElement.number = index + 1
            return numberedElement
        }
    }

    /// The list as the model reads it with each screenshot.
    static func listText(_ elements: [Element]) -> String {
        guard !elements.isEmpty else { return "" }
        let lines = elements.map { element in
            "#\(element.number) \(element.kind) \"\(element.label.prefix(50))\" (x \(Int(element.centerX.rounded())), y \(Int(element.centerY.rounded())))"
        }
        return "Controls in the front window, read from the app itself. To act on one of these exactly, pass its number as element in click, hover or type_text (box_2d isn't needed then):\n"
            + lines.joined(separator: "\n")
    }

    /// Why the control the model picked isn't the one on screen any more,
    /// or nil when it's still the same (same kind and words, about the same place).
    static func changedReason(listed: Element, now: Element?) -> String? {
        guard let now else { return "it's gone from the screen" }
        if now.role != listed.role || now.label != listed.label {
            return "it now says \"\(now.label.prefix(50))\""
        }
        let movedDistance = hypot(now.centerX - listed.centerX, now.centerY - listed.centerY)
        if movedDistance > movedTooFarDistance {
            return "it moved since the screenshot"
        }
        return nil
    }

    /// What the job hears when a picked control changed.
    static func refusedResult(number: Int, reason: String) -> String {
        "not done: element #\(number) changed since that screenshot (\(reason)). Look at the new screenshot and its list, then pick again."
    }

    /// The element number an action asked for, if any (a whole number from 1).
    static func requestedNumber(in arguments: [String: Any]) -> Int? {
        guard let numberValue = arguments["element"] as? NSNumber else { return nil }
        let number = numberValue.intValue
        return number >= 1 && Double(number) == numberValue.doubleValue ? number : nil
    }
}

/// Reads the front window's controls, keeping each one's Accessibility
/// element so it can be checked again right before acting.
@MainActor
final class DottieScreenElements {
    private struct ListedElement {
        let element: DottieScreenElementsPlan.Element
        let accessibilityElement: AXUIElement
    }

    private var listedElements: [ListedElement] = []
    private var listedDisplayFrame: CGRect = .zero

    /// Reads the front window's controls on this display and returns the
    /// list text for the model ("" when there's nothing to list).
    func readList(onDisplay displayFrame: CGRect) -> String {
        let candidates = Self.readControls(onDisplay: displayFrame)
        let numberedElements = DottieScreenElementsPlan.numbered(candidates.map(\.element))
        // Each numbered element keeps its own Accessibility element.
        listedElements = numberedElements.compactMap { numberedElement in
            guard let match = candidates.first(where: { candidate in
                candidate.element.label.trimmingCharacters(in: .whitespacesAndNewlines) == numberedElement.label
                    && candidate.element.kind == numberedElement.kind
                    && candidate.element.centerX == numberedElement.centerX && candidate.element.centerY == numberedElement.centerY
            }) else { return nil }
            return ListedElement(element: numberedElement, accessibilityElement: match.accessibilityElement)
        }
        listedDisplayFrame = displayFrame
        return DottieScreenElementsPlan.listText(listedElements.map(\.element))
    }

    /// The listed control with this number, read again now: its spot
    /// (0-1000 on the screenshot) and words, or why it can't be used.
    func recheck(number: Int) -> Result<DottieScreenElementsPlan.Element, RecheckFailure> {
        guard let listed = listedElements.first(where: { $0.element.number == number }) else {
            return .failure(RecheckFailure(text: "not done: there's no element #\(number) in the latest list. Use a number from the list, or box_2d."))
        }
        let elementNow = Self.element(from: listed.accessibilityElement, displayFrame: listedDisplayFrame)
        if let reason = DottieScreenElementsPlan.changedReason(listed: listed.element, now: elementNow.map { now in
            var renumbered = now
            renumbered.number = number
            return renumbered
        }) {
            return .failure(RecheckFailure(text: DottieScreenElementsPlan.refusedResult(number: number, reason: reason)))
        }
        return .success(elementNow ?? listed.element)
    }

    struct RecheckFailure: Error {
        let text: String
    }

    // MARK: - Reading Accessibility

    private struct Candidate {
        let element: DottieScreenElementsPlan.Element
        let accessibilityElement: AXUIElement
    }

    /// One Accessibility round trip per element, in this order.
    private static let attributeNames = [kAXRoleAttribute, kAXTitleAttribute, kAXDescriptionAttribute, kAXHelpAttribute, "AXPlaceholderValue",
                                         kAXPositionAttribute, kAXSizeAttribute, kAXChildrenAttribute] as CFArray

    /// The front window's named controls on this display. Bounded (a
    /// quarter second, 800 elements), so a huge web page can't stall a step.
    private static func readControls(onDisplay displayFrame: CGRect) -> [Candidate] {
        guard let frontmostApplication = NSWorkspace.shared.frontmostApplication,
              frontmostApplication.processIdentifier != ProcessInfo.processInfo.processIdentifier else { return [] }
        let applicationElement = AXUIElementCreateApplication(frontmostApplication.processIdentifier)
        var focusedWindowValue: CFTypeRef?
        guard AXUIElementCopyAttributeValue(applicationElement, kAXFocusedWindowAttribute as CFString, &focusedWindowValue) == .success,
              let focusedWindow = DottieAccessibilityCast.element(focusedWindowValue) else { return [] }
        var candidates: [Candidate] = []
        var elementsToVisit: [(element: AXUIElement, depth: Int)] = [(focusedWindow, 0)]
        var visitedCount = 0
        let deadline = Date().addingTimeInterval(0.25)
        while let next = elementsToVisit.popLast(), visitedCount < 800, candidates.count < 200, Date() < deadline {
            visitedCount += 1
            var valuesArray: CFArray?
            guard AXUIElementCopyMultipleAttributeValues(next.element, attributeNames, AXCopyMultipleAttributeOptions(rawValue: 0), &valuesArray) == .success,
                  let values = valuesArray as? [AnyObject], values.count == 8 else { continue }
            if let element = element(fromValues: values, displayFrame: displayFrame) {
                candidates.append(Candidate(element: element, accessibilityElement: next.element))
            }
            guard next.depth < 25, let childElements = values[7] as? [AXUIElement] else { continue }
            elementsToVisit.append(contentsOf: childElements.reversed().map { ($0, next.depth + 1) })
        }
        return candidates
    }

    /// One element read again now, or nil when it's gone.
    private static func element(from accessibilityElement: AXUIElement, displayFrame: CGRect) -> DottieScreenElementsPlan.Element? {
        var valuesArray: CFArray?
        guard AXUIElementCopyMultipleAttributeValues(accessibilityElement, attributeNames, AXCopyMultipleAttributeOptions(rawValue: 0), &valuesArray) == .success,
              let values = valuesArray as? [AnyObject], values.count == 8 else { return nil }
        return element(fromValues: values, displayFrame: displayFrame)
    }

    /// A control from its attribute values (role, four names, position, size), or nil when it isn't one.
    private static func element(fromValues values: [AnyObject], displayFrame: CGRect) -> DottieScreenElementsPlan.Element? {
        let role = values[0] as? String ?? ""
        guard DottieJevDriverPlan.controlKind(forRole: role) != nil,
              let positionAXValue = DottieAccessibilityCast.axValue(values[5]),
              let sizeAXValue = DottieAccessibilityCast.axValue(values[6]) else { return nil }
        var position = CGPoint.zero
        var size = CGSize.zero
        guard AXValueGetValue(positionAXValue, .cgPoint, &position), AXValueGetValue(sizeAXValue, .cgSize, &size) else { return nil }
        let label = values[1...4].lazy.compactMap { $0 as? String }.first { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty } ?? ""
        let primaryDisplayHeight = NSScreen.screens.first?.frame.maxY ?? 0
        guard let control = DottieJevDriverPlan.screenControl(label: label, role: role, accessibilityFrame: CGRect(origin: position, size: size),
                                                             displayFrame: displayFrame, primaryDisplayHeight: primaryDisplayHeight) else { return nil }
        return DottieScreenElementsPlan.Element(number: 0, role: role, kind: control.kind, label: control.label, centerX: control.centerX, centerY: control.centerY)
    }
}
