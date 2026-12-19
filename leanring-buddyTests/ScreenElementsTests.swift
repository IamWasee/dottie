//
//  ScreenElementsTests.swift
//  leanring-buddyTests
//
//  The front window's controls as a numbered list for the step model:
//  numbering, duplicates, the cap, the list's words, the number an action
//  asks for and the check right before acting.
//

import Foundation
import Testing
@testable import Dottie

@MainActor
struct ScreenElementsTests {
    private typealias Plan = DottieScreenElementsPlan

    private func element(_ label: String, kind: String = "button", role: String = "AXButton", x centerX: Double, y centerY: Double) -> Plan.Element {
        Plan.Element(number: 0, role: role, kind: kind, label: label, centerX: centerX, centerY: centerY)
    }

    @Test func numberedTopToBottomThenLeftToRight() {
        let numbered = Plan.numbered([
            element("Send", x: 900, y: 900),
            element("Search", x: 500, y: 100),
            element("Back", x: 50, y: 100)
        ])
        #expect(numbered.map(\.label) == ["Back", "Search", "Send"])
        #expect(numbered.map(\.number) == [1, 2, 3])
    }

    @Test func emptyLabelsAreLeftOutAndLabelsTrimmed() {
        let numbered = Plan.numbered([element("  ", x: 1, y: 1), element(" OK ", x: 2, y: 2)])
        #expect(numbered.count == 1)
        #expect(numbered.first?.label == "OK")
        #expect(numbered.first?.number == 1)
    }

    @Test func theSameControlReadTwiceIsListedOnce() {
        let numbered = Plan.numbered([element("Save", x: 100, y: 100), element("Save", x: 104, y: 103)])
        #expect(numbered.count == 1)
    }

    @Test func twoControlsWithTheSameWordsFarApartAreBothListed() {
        let numbered = Plan.numbered([element("Reply", x: 100, y: 100), element("Reply", x: 100, y: 400)])
        #expect(numbered.count == 2)
        // A link and a button with the same words in one spot are different controls.
        let mixed = Plan.numbered([element("Help", x: 10, y: 10), element("Help", kind: "link", role: "AXLink", x: 10, y: 10)])
        #expect(mixed.count == 2)
    }

    @Test func atMostSixtyAreListed() {
        let many = (0..<200).map { element("Row \($0)", x: 100, y: Double($0 * 5)) }
        let numbered = Plan.numbered(many)
        #expect(numbered.count == Plan.maximumListed)
        #expect(numbered.last?.number == Plan.maximumListed)
    }

    @Test func theListTellsTheModelHowToUseIt() {
        let text = Plan.listText(Plan.numbered([element("Compose", x: 80.4, y: 120.6)]))
        #expect(text.contains("element"))
        #expect(text.contains("#1 button \"Compose\" (x 80, y 121)"))
        #expect(Plan.listText([]).isEmpty)
    }

    @Test func longLabelsAreCutInTheList() {
        let text = Plan.listText(Plan.numbered([element(String(repeating: "w", count: 120), x: 1, y: 1)]))
        #expect(!text.contains(String(repeating: "w", count: 51)))
    }

    @Test func theSameControlInTheSamePlaceIsStillGood() {
        let listed = element("Send", x: 500, y: 500)
        #expect(Plan.changedReason(listed: listed, now: element("Send", x: 505, y: 495)) == nil)
    }

    @Test func aGoneChangedOrMovedControlIsRefused() {
        let listed = element("Send", x: 500, y: 500)
        #expect(Plan.changedReason(listed: listed, now: nil) == "it's gone from the screen")
        #expect(Plan.changedReason(listed: listed, now: element("Delete", x: 500, y: 500))?.contains("Delete") == true)
        #expect(Plan.changedReason(listed: listed, now: element("Send", kind: "link", role: "AXLink", x: 500, y: 500)) != nil)
        #expect(Plan.changedReason(listed: listed, now: element("Send", x: 500, y: 600)) == "it moved since the screenshot")
    }

    @Test func aRefusalNamesTheNumberAndWhy() {
        let result = Plan.refusedResult(number: 7, reason: "it moved since the screenshot")
        #expect(result.hasPrefix("not done"))
        #expect(result.contains("#7"))
        #expect(result.contains("moved"))
    }

    @Test func theNumberAnActionAsksFor() {
        #expect(Plan.requestedNumber(in: ["element": NSNumber(value: 4)]) == 4)
        #expect(Plan.requestedNumber(in: ["element": NSNumber(value: 4.0)]) == 4)
        #expect(Plan.requestedNumber(in: ["element": NSNumber(value: 4.5)]) == nil)
        #expect(Plan.requestedNumber(in: ["element": NSNumber(value: 0)]) == nil)
        #expect(Plan.requestedNumber(in: ["element": NSNumber(value: -3)]) == nil)
        #expect(Plan.requestedNumber(in: ["element": "4"]) == nil)
        #expect(Plan.requestedNumber(in: [:]) == nil)
    }

    @Test func numbersFromAModelAnswerAreRead() throws {
        let answerJSON = Data(#"{"label":"Send","element":12}"#.utf8)
        let arguments = try #require(try JSONSerialization.jsonObject(with: answerJSON) as? [String: Any])
        #expect(Plan.requestedNumber(in: arguments) == 12)
    }

    @Test func anUnlistedNumberIsRefusedBeforeActing() {
        let screenElements = DottieScreenElements()
        guard case .failure(let failure) = screenElements.recheck(number: 3) else {
            Issue.record("a number from no list was accepted")
            return
        }
        #expect(failure.text.contains("#3"))
    }

    @Test func clickHoverAndTypeTakeAnElementNumber() {
        for name in ["click", "hover", "type_text"] {
            let declaration = DottieScreenTaskRunner.functionDeclarations.first { $0["name"] as? String == name }
            let parameters = declaration?["parameters"] as? [String: Any] ?? [:]
            let properties = parameters["properties"] as? [String: Any] ?? [:]
            let elementProperty = properties["element"] as? [String: Any]
            #expect(elementProperty?["type"] as? String == "integer", "\(name) has no element number")
            #expect(!(parameters["required"] as? [String] ?? []).contains("box_2d"), "\(name) still needs box_2d")
        }
    }
}
