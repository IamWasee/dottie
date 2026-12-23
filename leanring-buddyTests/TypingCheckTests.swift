//
//  TypingCheckTests.swift
//  leanring-buddyTests
//
//  Typed text is checked in its box and typed once more only when it
//  clearly went nowhere.
//

import CoreGraphics
import Foundation
import Testing
@testable import Dottie

@MainActor
struct TypingCheckTests {
    typealias Plan = DottieTypingCheckPlan

    private static let normalSize = CGSize(width: 200, height: 24)

    private static func box(_ value: String?, identity: Int = 1, size: CGSize? = TypingCheckTests.normalSize) -> Plan.Box {
        Plan.Box(identity: identity, value: value, size: size)
    }

    // MARK: Reading the box

    @Test func textInTheBoxLanded() {
        #expect(Plan.reading(boxBefore: Self.box(""), boxAfter: Self.box("elephant"), typedText: "elephant") == .landed)
        #expect(Plan.reading(boxBefore: nil, boxAfter: Self.box("elephant"), typedText: "elephant") == .landed)
        // Typed over the same words.
        #expect(Plan.reading(boxBefore: Self.box("cats"), boxAfter: Self.box("cats"), typedText: "cats ") == .landed)
    }

    @Test func aBoxThatFormatsTheTextStillTookIt() {
        #expect(Plan.reading(boxBefore: Self.box(""), boxAfter: Self.box("02/03/1985"), typedText: "02031985") == .landed)
    }

    @Test func anUnchangedBoxTookNothing() {
        #expect(Plan.reading(boxBefore: Self.box(""), boxAfter: Self.box(""), typedText: "elephant") == .nothingLanded)
        #expect(Plan.reading(boxBefore: Self.box("old text"), boxAfter: Self.box("old text"), typedText: "elephant") == .nothingLanded)
    }

    @Test func aBoxSelectedTooLateTookNothingOnlyWhenEmpty() {
        #expect(Plan.reading(boxBefore: nil, boxAfter: Self.box(" "), typedText: "elephant") == .nothingLanded)
        #expect(Plan.reading(boxBefore: nil, boxAfter: Self.box("Search"), typedText: "elephant") == .cannotTell)
    }

    @Test func boxesThatProveNothingAreLeftAlone() {
        #expect(Plan.reading(boxBefore: Self.box(""), boxAfter: nil, typedText: "elephant") == .cannotTell)
        #expect(Plan.reading(boxBefore: Self.box(nil), boxAfter: Self.box(nil), typedText: "elephant") == .cannotTell)
        #expect(Plan.reading(boxBefore: Self.box(nil), boxAfter: Self.box(""), typedText: "elephant") == .cannotTell)
        // The selection jumped to the next box of a code.
        #expect(Plan.reading(boxBefore: Self.box("", identity: 1), boxAfter: Self.box("", identity: 2), typedText: "4") == .cannotTell)
    }

    @Test func hiddenTinyBoxesProveNothing() {
        for size in [CGSize(width: 1, height: 16), CGSize(width: 400, height: 1), CGSize.zero, nil] {
            #expect(Plan.reading(boxBefore: Self.box("", size: size), boxAfter: Self.box("", size: size), typedText: "elephant") == .cannotTell)
        }
    }

    @Test func textThatSendsItselfOrCantBeSeenIsntChecked() {
        #expect(!Plan.canCheck("hello\n"))
        #expect(!Plan.canCheck("  "))
        #expect(!Plan.canCheck(""))
        #expect(Plan.canCheck("$412,000"))
    }

    @Test func theScreenIsReadForTheTextsStartOrEnd() {
        #expect(Plan.screenShows("Elephant", screenLines: ["Search", "elephant |"]) == true)
        #expect(Plan.screenShows("a very long sentence that scrolls away", screenLines: ["that scrolls away"]) == true)
        #expect(Plan.screenShows("12 Oak Street, Austin", screenLines: ["12 Oak", "Street, Austin"]) == true)
        #expect(Plan.screenShows("elephant", screenLines: ["Search", "Dictionary"]) == false)
        #expect(Plan.screenShows("$5", screenLines: ["Search"]) == nil)
        #expect(Plan.screenShows("東京タワー", screenLines: ["Search"]) == nil)
    }

    // MARK: Whole typing turns, on a pretend box

    /// A text box that loses the first typings, or shows them late.
    @MainActor
    private final class PretendBox {
        var value: String
        var typingsToLose: Int
        var readingsBeforeShowing: Int
        var screenLines: [String]?
        var size = TypingCheckTests.normalSize
        private(set) var typings = 0
        private(set) var selectAlls = 0
        private(set) var screenReadings = 0
        private var isAllSelected = false
        private var valueOnTheWay: String?

        init(value: String = "", typingsToLose: Int = 0, readingsBeforeShowing: Int = 0, screenLines: [String]? = ["Dictionary"]) {
            self.value = value
            self.typingsToLose = typingsToLose
            self.readingsBeforeShowing = readingsBeforeShowing
            self.screenLines = screenLines
        }

        var hands: DottieTypingCheck.Hands {
            DottieTypingCheck.Hands(
                readBox: { self.read() },
                selectAll: { self.selectAlls += 1; self.isAllSelected = true },
                type: { self.take($0) },
                wait: { _ in },
                readScreenLines: { self.screenReadings += 1; return self.screenLines }
            )
        }

        private func read() -> Plan.Box {
            if let valueOnTheWay {
                if readingsBeforeShowing == 0 {
                    value = valueOnTheWay
                    self.valueOnTheWay = nil
                } else {
                    readingsBeforeShowing -= 1
                }
            }
            return TypingCheckTests.box(value, size: size)
        }

        private func take(_ text: String) {
            typings += 1
            guard typings > typingsToLose else { return }
            valueOnTheWay = isAllSelected ? text : value + text
            isAllSelected = false
        }
    }

    @Test func textThatLandsIsTypedOnceAndTheScreenIsntRead() async {
        let pretendBox = PretendBox()
        #expect(await DottieTypingCheck.type("elephant", hands: pretendBox.hands) == .landed)
        #expect(pretendBox.value == "elephant")
        #expect(pretendBox.typings == 1)
        #expect(pretendBox.screenReadings == 0)
    }

    @Test func lostTextIsTypedOnceMore() async {
        let pretendBox = PretendBox(typingsToLose: 1)
        #expect(await DottieTypingCheck.type("elephant", hands: pretendBox.hands) == .landedOnSecondTry)
        #expect(pretendBox.value == "elephant")
        #expect(pretendBox.typings == 2)
    }

    @Test func aLostReplacementStillReplacesTheOldText() async {
        let pretendBox = PretendBox(value: "old text", typingsToLose: 1)
        #expect(await DottieTypingCheck.type("elephant", selectsAllFirst: true, hands: pretendBox.hands) == .landedOnSecondTry)
        #expect(pretendBox.value == "elephant")
        #expect(pretendBox.selectAlls == 2)
    }

    @Test func aBoxThatRefusesTheTextIsTriedTwiceAtMost() async {
        let pretendBox = PretendBox(typingsToLose: 100)
        #expect(await DottieTypingCheck.type("elephant", hands: pretendBox.hands) == .didNotLand)
        #expect(pretendBox.typings == 2)
    }

    @Test func aSlowBoxIsWaitedForNotTypedIntoTwice() async {
        let pretendBox = PretendBox(readingsBeforeShowing: 10)
        #expect(await DottieTypingCheck.type("elephant", hands: pretendBox.hands) == .landed)
        #expect(pretendBox.value == "elephant")
        #expect(pretendBox.typings == 1)
    }

    @Test func textSeenOnScreenIsNeverTypedTwice() async {
        let pretendBox = PretendBox(typingsToLose: 100, screenLines: ["the elephant"])
        #expect(await DottieTypingCheck.type("elephant", hands: pretendBox.hands) == .cannotTell)
        #expect(pretendBox.typings == 1)
    }

    @Test func aScreenThatCantBeReadMeansNoSecondTyping() async {
        let pretendBox = PretendBox(typingsToLose: 100, screenLines: nil)
        #expect(await DottieTypingCheck.type("elephant", hands: pretendBox.hands) == .cannotTell)
        #expect(pretendBox.typings == 1)
    }

    @Test func aHiddenBoxIsTypedIntoOnce() async {
        let pretendBox = PretendBox(typingsToLose: 100)
        pretendBox.size = CGSize(width: 1, height: 1)
        #expect(await DottieTypingCheck.type("elephant", hands: pretendBox.hands) == .cannotTell)
        #expect(pretendBox.typings == 1)
        #expect(pretendBox.screenReadings == 0)
    }

    @Test func aMessageThatSendsItselfIsTypedOnce() async {
        let pretendBox = PretendBox(typingsToLose: 100)
        #expect(await DottieTypingCheck.type("on my way\n", hands: pretendBox.hands) == .cannotTell)
        #expect(pretendBox.typings == 1)
    }

    @Test func aStoppedJobNeverTypesAgain() async {
        let pretendBox = PretendBox(typingsToLose: 100)
        let stoppedTyping = Task { @MainActor in
            withUnsafeCurrentTask { $0?.cancel() }
            return await DottieTypingCheck.type("elephant", hands: pretendBox.hands)
        }
        #expect(await stoppedTyping.value == .cannotTell)
        #expect(pretendBox.typings == 1)
    }
}
