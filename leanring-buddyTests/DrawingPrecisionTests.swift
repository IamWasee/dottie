//
//  DrawingPrecisionTests.swift
//  leanring-buddyTests
//
//  Precise drawing (the drawing plan's PRs 1 to 3, Wasee 23 Dec): anchors
//  measured from the words read on screen instead of a guessed box, found
//  again after a scroll, rings that clear their target's corners, and
//  labels that keep off the page's own words with a line back to their
//  mark.
//

import CoreGraphics
import Foundation
import Testing
@testable import Dottie

@MainActor
struct DrawingPrecisionTests {
    private typealias Plan = DottieAnchorMeasurePlan

    /// A line of words, each 10 points apart, read at a height.
    private func screenLine(_ texts: [String], startX: CGFloat = 100, lineY: CGFloat = 500, wordWidth: CGFloat = 40) -> Plan.ScreenLine {
        Plan.ScreenLine(words: texts.enumerated().map { wordIndex, text in
            Plan.ScreenWord(text: text, frame: CGRect(x: startX + CGFloat(wordIndex) * (wordWidth + 10), y: lineY, width: wordWidth, height: 16))
        })
    }

    // MARK: What a description names

    @Test func quotedTextIsWhatToLookFor() {
        #expect(Plan.wantedTexts(inDescription: "the “Export” button").contains("Export"))
        #expect(Plan.wantedTexts(inDescription: "the \"Total\" at the bottom").contains("Total"))
        #expect(Plan.wantedTexts(inDescription: "the word 'photosynthesis' in the second paragraph").first == "photosynthesis")
    }

    @Test func aNameAfterLabeledIsTriedLongestFirst() {
        let wanted = Plan.wantedTexts(inDescription: "the button labeled Sign in at the top")
        #expect(wanted.contains("Sign in"))
        #expect(wanted.contains("Sign"))
        let longestFirst = wanted.firstIndex(of: "Sign in") ?? 99
        #expect(longestFirst < (wanted.firstIndex(of: "Sign") ?? 0))
    }

    @Test func aControlIsNamedByTheWordsBeforeIt() {
        #expect(Plan.wantedTexts(inDescription: "the Add track button in the toolbar").contains("Add track"))
        #expect(Plan.wantedTexts(inDescription: "the search box next to the Add button") == ["Add"])
    }

    @Test func writtenOutMathIsLookedFor() {
        #expect(Plan.wantedTexts(inDescription: "the boxed equation y = -1/3 x + 29/3").contains("y = -1/3 x + 29/3"))
    }

    @Test func aDescriptionWithNothingNamedLooksForNothing() {
        #expect(Plan.wantedTexts(inDescription: "the top end of the tangent line").isEmpty)
    }

    @Test func aDotLabeledSomethingIsTheDotNotItsLabel() {
        #expect(!Plan.describesTextItself("the purple dot labeled A inside the circle"))
        #expect(!Plan.describesTextItself("the Total row of the table"))
        #expect(Plan.describesTextItself("the “Export” button"))
        #expect(Plan.describesTextItself("the boxed equation y = 2x + 1"))
    }

    @Test func controlsAreToldApartFromWords() {
        #expect(Plan.describesControl("the Add track button"))
        #expect(Plan.describesControl("the search field"))
        #expect(!Plan.describesControl("the word 'photosynthesis'"))
        #expect(!Plan.describesControl("the play button icon"))
    }

    // MARK: Finding the words on screen

    @Test func wordsMatchAcrossSpacesAndPunctuation() {
        let equationLine = screenLine(["y", "=", "-1/3x", "+", "29/3"])
        let found = Plan.matches(of: "y = -1/3 x + 29/3", in: [equationLine])
        #expect(found.count == 1)
        #expect(found.first?.minX == 100)
        #expect(found.first?.maxX == 340)
    }

    @Test func aMatchStartsAndEndsOnWholeWords() {
        let line = screenLine(["Totally", "Total", "subtotal"])
        let found = Plan.matches(of: "total", in: [line])
        #expect(found.count == 1)
        #expect(found.first?.minX == 150)
        #expect(Plan.matches(of: "tot", in: [line]).isEmpty)
    }

    @Test func oneClearMatchIsUsedWithoutTheGuess() {
        let lines = [screenLine(["File", "Edit", "Export", "View"]), screenLine(["Some", "text"], lineY: 300)]
        let measured = Plan.measuredAnchor(description: "the “Export” button", modelFrame: nil, screenLines: lines)
        #expect(measured?.source == .screenText)
        #expect(measured?.frame == CGRect(x: 200, y: 500, width: 40, height: 16))
        #expect(measured?.wantedText == "Export")
        #expect(Plan.everyAnchorMeasuredWithoutGuess(descriptions: ["the “Export” button"], screenLines: lines))
    }

    @Test func theGuessPicksBetweenRepeatedWords() {
        let lines = [screenLine(["Save"], lineY: 800), screenLine(["Save"], lineY: 200)]
        let guessNearTheLowerOne = CGRect(x: 95, y: 190, width: 50, height: 30)
        let measured = Plan.measuredAnchor(description: "the Save button", modelFrame: guessNearTheLowerOne, screenLines: lines)
        #expect(measured?.source == .screenText)
        #expect(measured?.frame.minY == 200)
        // With no guess, two matches are too unsure to use.
        #expect(!Plan.everyAnchorMeasuredWithoutGuess(descriptions: ["the Save button"], screenLines: lines))
    }

    @Test func aMatchFarFromTheGuessIsNotTheThingMeant() {
        let lines = [screenLine(["Save"], startX: 1200, lineY: 800)]
        let guess = CGRect(x: 100, y: 100, width: 40, height: 20)
        let measured = Plan.measuredAnchor(description: "the Save button", modelFrame: guess, screenLines: lines)
        #expect(measured?.source == .model)
        #expect(measured?.frame == guess)
    }

    @Test func aShortNameIsNotTrustedWithoutTheGuess() {
        let lines = [screenLine(["OK"])]
        #expect(Plan.measuredAnchor(description: "the “OK” button", modelFrame: nil, screenLines: lines) == nil)
    }

    @Test func thingsThatAreNotTextKeepTheGuess() {
        let lines = [screenLine(["A"])]
        let guess = CGRect(x: 300, y: 300, width: 12, height: 12)
        let measured = Plan.measuredAnchor(description: "the purple dot labeled A", modelFrame: guess, screenLines: lines)
        #expect(measured?.source == .model)
        #expect(measured?.frame == guess)
    }

    @Test func nothingFoundAndNoGuessGivesNothing() {
        #expect(Plan.measuredAnchor(description: "the “Export” button", modelFrame: nil, screenLines: []) == nil)
    }

    // MARK: Finding it again

    @Test func wordsAreFollowedAfterAScroll() {
        let before = CGRect(x: 200, y: 500, width: 40, height: 16)
        let scrolledLines = [screenLine(["File", "Edit", "Export"], lineY: 620)]
        let followed = Plan.followedFrame(of: "Export", previousFrame: before, in: scrolledLines, maximumMove: 400)
        #expect(followed == CGRect(x: 200, y: 620, width: 40, height: 16))
        #expect(Plan.followedFrame(of: "Export", previousFrame: before, in: scrolledLines, maximumMove: 50) == nil)
        #expect(Plan.followedFrame(of: "Export", previousFrame: before, in: [], maximumMove: 400) == nil)
    }

    @Test func aButtonMovesWithItsWord() {
        let anchor = Plan.MeasuredAnchor(frame: CGRect(x: 190, y: 495, width: 80, height: 26), source: .accessibility,
                                         wantedText: "Export", textFrame: CGRect(x: 200, y: 500, width: 40, height: 16))
        let moved = anchor.moved(toTextFrame: CGRect(x: 200, y: 380, width: 40, height: 16))
        #expect(moved.frame == CGRect(x: 190, y: 375, width: 80, height: 26))
        #expect(moved.source == .accessibility)
        let guessed = Plan.MeasuredAnchor(frame: .zero, source: .model, wantedText: nil, textFrame: nil)
        #expect(guessed.moved(toTextFrame: CGRect(x: 5, y: 5, width: 5, height: 5)) == guessed)
    }

    @Test func marksFollowOnlyWhenEveryAnchorMovedTheSameWay() {
        let before = [CGRect(x: 0, y: 100, width: 10, height: 10), CGRect(x: 50, y: 300, width: 10, height: 10)]
        let scrolled = before.map { $0.offsetBy(dx: 0, dy: 120) }
        #expect(Plan.sharedMove(from: before, to: scrolled) == CGVector(dx: 0, dy: 120))
        let changedPage = [before[0].offsetBy(dx: 0, dy: 120), before[1].offsetBy(dx: 0, dy: -40)]
        #expect(Plan.sharedMove(from: before, to: changedPage) == nil)
        #expect(Plan.sharedMove(from: [], to: []) == nil)
        #expect(!Plan.isWorthFollowing(CGVector(dx: 1, dy: 1)))
        #expect(Plan.isWorthFollowing(CGVector(dx: 0, dy: 40)))
    }

    @Test func theFollowSearchStaysOnTheDisplay() {
        let display = CGRect(x: 0, y: 0, width: 1440, height: 900)
        let area = Plan.followSearchArea(around: CGRect(x: 10, y: 880, width: 40, height: 16), displayFrame: display)
        #expect(display.contains(area))
        #expect(area.contains(CGRect(x: 10, y: 880, width: 40, height: 16)))
    }

    // MARK: Rings that clear their target

    @Test func aRingAroundAWordClearsItsCorners() {
        for target in [CGRect(x: 100, y: 100, width: 200, height: 20), CGRect(x: 0, y: 0, width: 40, height: 40),
                       CGRect(x: 0, y: 0, width: 10, height: 300), CGRect(x: 5, y: 5, width: 1, height: 1)] {
            let ring = DottieTeaching.ellipsePoints(in: DottieMarkFit.enclosingEllipseRect(around: target, margin: 4))
            #expect(DottieMarkFit.ringEncloses(ring, target: target, margin: 2), "ring cut \(target)")
        }
    }

    @Test func theOldRingCutAWordsCorners() {
        // What a ring used to be: an ellipse inside the box plus 10 by 8.
        let word = CGRect(x: 100, y: 100, width: 200, height: 20)
        let oldRing = DottieTeaching.ellipsePoints(in: word.insetBy(dx: -10, dy: -8))
        #expect(!DottieMarkFit.ringEncloses(oldRing, target: word, margin: 0))
    }

    @Test func aRingAroundAWordStaysCloseToIt() {
        let word = CGRect(x: 0, y: 0, width: 200, height: 20)
        let radii = DottieMarkFit.enclosingEllipseRadii(around: word, margin: 4)
        #expect(radii.width < 150)
        #expect(radii.height < 30)
        let square = DottieMarkFit.enclosingEllipseRadii(around: CGRect(x: 0, y: 0, width: 40, height: 40), margin: 4)
        #expect(abs(square.width - square.height) < 0.001)
    }

    @Test func aRingThatOverlapsItselfStillCounts() {
        let target = CGRect(x: -10, y: -10, width: 20, height: 20)
        let loopAndABit = (0...60).map { index -> CGPoint in
            let angle = CGFloat(index) / 50 * 2 * .pi
            return CGPoint(x: cos(angle) * 40, y: sin(angle) * 40)
        }
        #expect(DottieMarkFit.ringEncloses(loopAndABit, target: target, margin: 2))
        #expect(!DottieMarkFit.ringEncloses(loopAndABit, target: CGRect(x: 30, y: 30, width: 40, height: 40), margin: 0))
        #expect(!DottieMarkFit.ringEncloses([], target: target, margin: 0))
    }

    @Test func aCircleStepAroundAnAnchorClearsIt() {
        let word = CGRect(x: 400, y: 400, width: 180, height: 22)
        let space = DottieTeaching.Space(boardRect: nil, anchorFrames: ["total": word], screenPoint: { _, _ in nil })
        let step = DottieTeaching.Step(kind: .circle, points: ["total"], text: nil, ink: nil, size: nil, caption: nil, say: nil, range: [], style: nil)
        guard let drawn = DottieTeaching.draw(step, in: space),
              case .stroke(let ring, _, _, _, _, _) = drawn.figures.first?.shape else {
            Issue.record("the circle is drawn")
            return
        }
        #expect(DottieMarkFit.ringEncloses(ring, target: word, margin: 2))
    }

    @Test func distanceFromAnEdgeIsMeasuredOutsideAndIn() {
        let target = CGRect(x: 0, y: 0, width: 100, height: 50)
        #expect(DottieMarkFit.distanceFromEdge(of: target, to: CGPoint(x: 104, y: 25)) == 4)
        #expect(DottieMarkFit.distanceFromEdge(of: target, to: CGPoint(x: 50, y: 45)) == -5)
        #expect(abs(DottieMarkFit.distanceFromEdge(of: target, to: CGPoint(x: 103, y: 54)) - 5) < 0.001)
    }

    // MARK: Labels that keep off the page

    /// A line along the bottom and its label well above it.
    private func lineWithLabelAbove() -> (drawn: DottieTeaching.DrawnStep, labelRect: CGRect, lineStep: CGFloat) {
        var drawnStep = DottieTeaching.DrawnStep()
        let line = [CGPoint(x: 100, y: 20), CGPoint(x: 400, y: 20)]
        drawnStep.add(.stroke(points: line, closed: false, smooth: false, dashed: false, arrowAtStart: false, arrowAtEnd: false),
                      ink: .red, pen: line)
        drawnStep.addLabel("the total", centeredAt: CGPoint(x: 250, y: 140), ink: .red)
        let labelRect = DottieTeaching.textRects(of: drawnStep.figures)[0]
        return (drawnStep, labelRect, labelRect.height * 0.8)
    }

    private func strokeCount(_ drawn: DottieTeaching.DrawnStep) -> Int {
        drawn.figures.filter { if case .stroke = $0.shape { return true } else { return false } }.count
    }

    @Test func aLabelMovedFarFromItsMarkGetsALineBackToIt() {
        let (drawnStep, labelRect, lineStep) = lineWithLabelAbove()
        // The page's own words fill the line the label wanted and the lines
        // just above and below it.
        let pageWords = [labelRect, labelRect.offsetBy(dx: 0, dy: lineStep), labelRect.offsetBy(dx: 0, dy: -lineStep)]
        let screen = CGRect(x: 0, y: 0, width: 1440, height: 900)
        let nudged = DottieTeaching.nudgedClearOfText(drawnStep, occupiedTextRects: pageWords, boardRect: screen, maximumLineShift: 3)
        let movedLabel = DottieTeaching.textRects(of: nudged.figures)[0]
        #expect(!pageWords.contains { $0.intersects(movedLabel) })
        #expect(strokeCount(nudged) == 2, "the line and a leader back to it")
        guard case .stroke(let leaderPoints, _, _, _, _, _) = nudged.figures.last?.shape else {
            Issue.record("the leader is drawn last")
            return
        }
        // It ends just above the line, under the label.
        #expect(abs((leaderPoints.last?.y ?? 0) - 24) < 1)
        #expect(abs((leaderPoints.last?.x ?? 0) - 250) < 1)
    }

    @Test func aLabelMovedALittleGetsNoLeader() {
        let (drawnStep, labelRect, _) = lineWithLabelAbove()
        let nudged = DottieTeaching.nudgedClearOfText(drawnStep, occupiedTextRects: [labelRect], boardRect: CGRect(x: 0, y: 0, width: 1000, height: 1000))
        #expect(DottieTeaching.textRects(of: nudged.figures)[0] != labelRect)
        #expect(strokeCount(nudged) == 1)
    }

    @Test func thePointOnALineNearestAPointIsOnTheLine() {
        let segment = (start: CGPoint(x: 0, y: 0), end: CGPoint(x: 100, y: 0))
        #expect(DottieTeaching.nearestPoint(on: segment, to: CGPoint(x: 40, y: 30)) == CGPoint(x: 40, y: 0))
        #expect(DottieTeaching.nearestPoint(on: segment, to: CGPoint(x: -40, y: 30)) == CGPoint(x: 0, y: 0))
        #expect(DottieTeaching.nearestPoint(on: (start: CGPoint(x: 5, y: 5), end: CGPoint(x: 5, y: 5)), to: .zero) == CGPoint(x: 5, y: 5))
    }

    @Test func aLabelStaysPutWhenTooFewLinesAreAllowed() {
        var drawnStep = DottieTeaching.DrawnStep()
        drawnStep.addLabel("crowded", centeredAt: CGPoint(x: 500, y: 500), ink: .white)
        let labelRect = DottieTeaching.textRects(of: drawnStep.figures)[0]
        let page = (-3...3).map { lineOffset in labelRect.offsetBy(dx: 0, dy: CGFloat(lineOffset) * 20).insetBy(dx: -30, dy: -4) }
        let nudged = DottieTeaching.nudgedClearOfText(drawnStep, occupiedTextRects: page, boardRect: CGRect(x: 0, y: 0, width: 1440, height: 900),
                                                      maximumLineShift: 3)
        #expect(DottieTeaching.textRects(of: nudged.figures)[0] == labelRect)
    }

    @Test func leaderLinesGoFromTheLabelsEdgeToNearTheSpot() {
        let label = CGRect(x: 0, y: 0, width: 100, height: 20)
        let leader = DottieMarkFit.leaderLine(fromLabel: label, toSpot: CGPoint(x: 50, y: 100))
        #expect(leader != nil)
        #expect(abs((leader?.start.y ?? 0) - 24) < 0.001)
        #expect(abs((leader?.end.y ?? 0) - 96) < 0.001)
        #expect(DottieMarkFit.leaderLine(fromLabel: label, toSpot: CGPoint(x: 50, y: 10)) == nil)
    }

    // MARK: Marks that follow

    @Test func aMovedFigureKeepsItsIDAndMovesEveryPoint() {
        let stroke = DottieFigure(shape: .stroke(points: [CGPoint(x: 0, y: 0), CGPoint(x: 10, y: 10)], closed: false, smooth: false,
                                                 dashed: false, arrowAtStart: false, arrowAtEnd: true))
        let moved = stroke.moved(by: CGVector(dx: 5, dy: -20))
        #expect(moved.id == stroke.id)
        guard case .stroke(let points, _, _, _, _, let arrowAtEnd) = moved.shape else {
            Issue.record("still a stroke")
            return
        }
        #expect(points == [CGPoint(x: 5, y: -20), CGPoint(x: 15, y: -10)])
        #expect(arrowAtEnd)
        let label = DottieFigure(shape: .text("hi", origin: CGPoint(x: 1, y: 1), fontSize: 20)).moved(by: CGVector(dx: 1, dy: 1))
        guard case .text(_, let origin, let fontSize) = label.shape else { return }
        #expect(origin == CGPoint(x: 2, y: 2))
        #expect(fontSize == 20)
    }

    // MARK: Speed

    @Test func findingAnchorsInAFullScreenOfWordsStaysQuick() {
        let fullScreen = (0..<120).map { lineIndex in
            screenLine((0..<12).map { "word\(lineIndex)x\($0)" }, lineY: CGFloat(lineIndex) * 18)
        }
        let descriptions = ["the “word60x6” link", "the button labeled word119x11", "the boxed equation y = 2x + 1", "the dot labeled A"]
        let clock = ContinuousClock()
        let duration = clock.measure {
            for _ in 0..<20 {
                for description in descriptions {
                    _ = Plan.measuredAnchor(description: description, modelFrame: CGRect(x: 300, y: 1000, width: 40, height: 20), screenLines: fullScreen)
                }
            }
        }
        let milliseconds = Double(duration.components.seconds) * 1_000 + Double(duration.components.attoseconds) / 1e15
        #expect(milliseconds < 2_000, "80 anchor lookups over 1,440 words took \(milliseconds) ms")
    }
}
