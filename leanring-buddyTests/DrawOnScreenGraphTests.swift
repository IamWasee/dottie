//
//  DrawOnScreenGraphTests.swift
//  leanring-buddyTests
//
//  Drawing a graph on axes already on screen (a worksheet's empty
//  velocity-time axes): points as anchor@x,y inside the anchored graph
//  area, so the curve itself is drawn and not only its labels, and
//  written text kept on the display instead of running off its edge
//  (Wasee, 28 Nov).
//

import CoreGraphics
import Foundation
import Testing
@testable import Dottie

@MainActor
struct DrawOnScreenGraphTests {
    private let laptopScreen = CGRect(x: 0, y: 0, width: 1440, height: 875)
    /// The empty axes' area above the time axis, in AppKit points.
    private let graphFrame = CGRect(x: 600, y: 300, width: 400, height: 200)

    private func space(screenBounds: CGRect?) -> DottieTeaching.Space {
        DottieTeaching.Space(boardRect: nil, anchorFrames: ["graph": graphFrame], screenPoint: { normalizedX, normalizedY in
            CGPoint(x: normalizedX / 1000 * 1440, y: 875 - normalizedY / 1000 * 875)
        }, screenBounds: screenBounds)
    }

    /// The skydiver ask: sketch the velocity-time graph on the worksheet's
    /// own axes, with a label per phase.
    private let skydiverArguments: [String: Any] = [
        "surface": "screen",
        "anchors": [
            ["name": "graph", "describe": "the area above the time axis and right of the velocity axis, from the 0 where they cross to the 25 and up to the arrow"]
        ],
        "steps": [
            ["kind": "curve", "points": ["graph@0,1000", "graph@150,600", "graph@350,350", "graph@550,300"], "color": "blue",
             "say": "it speeds up, then less and less"],
            ["kind": "line", "points": ["graph@550,300", "graph@800,300"], "color": "green", "say": "terminal velocity"],
            ["kind": "line", "points": ["graph@800,300", "graph@850,850"], "color": "red", "say": "the parachute opens"],
            ["kind": "text", "points": ["graph@1000,300"], "text": "Phase 2: velocity levels off (flat line = terminal velocity)"]
        ]
    ]

    // MARK: Reading anchor@x,y

    @Test func aPointInsideAnAnchorIsReadAsItsNameAndPosition() {
        let parsed = DottieTeaching.anchorAndPosition("graph@300,700")
        #expect(parsed?.anchorName == "graph")
        #expect(parsed?.horizontalPosition == 300)
        #expect(parsed?.verticalPosition == 700)
        let spaced = DottieTeaching.anchorAndPosition("Graph @ 0, 1000")
        #expect(spaced?.anchorName == "graph")
        #expect(spaced?.verticalPosition == 1000)
    }

    @Test func otherPointsAreNotPointsInsideAnAnchor() {
        #expect(DottieTeaching.anchorAndPosition("graph") == nil)
        #expect(DottieTeaching.anchorAndPosition("graph.top") == nil)
        #expect(DottieTeaching.anchorAndPosition("300,700") == nil)
        #expect(DottieTeaching.anchorAndPosition("@300,700") == nil)
        #expect(DottieTeaching.anchorAndPosition("graph@300") == nil)
    }

    @Test func theAnchorAPointNamesIsFoundWithOrWithoutAnEdgeOrPosition() {
        #expect(DottieTeaching.anchorName(of: "graph") == "graph")
        #expect(DottieTeaching.anchorName(of: "Graph.top") == "graph")
        #expect(DottieTeaching.anchorName(of: "graph@300,700") == "graph")
    }

    // MARK: Where the points land

    @Test func positionsGoAcrossAndDownTheAnchorsBox() {
        let space = space(screenBounds: nil)
        #expect(space.point("graph@0,1000") == CGPoint(x: 600, y: 300))
        #expect(space.point("graph@1000,0") == CGPoint(x: 1000, y: 500))
        #expect(space.point("graph@500,500") == CGPoint(x: 800, y: 400))
    }

    @Test func positionsPastTheBoxStayOnItsEdge() {
        let space = space(screenBounds: nil)
        #expect(space.point("graph@1200,-50") == CGPoint(x: 1000, y: 500))
    }

    @Test func aPositionInsideAnAnchorThatWasntFoundIsNoPoint() {
        let space = space(screenBounds: nil)
        #expect(space.point("tangent@300,700") == nil)
    }

    @Test func plainPointsAndEdgesStillWorkTheSame() {
        let space = space(screenBounds: nil)
        #expect(space.point("graph.left") == CGPoint(x: 600, y: 400))
        #expect(space.point("500,500") == CGPoint(x: 720, y: 437.5))
    }

    // MARK: Checking the steps

    @Test func aCurveOnAListedAnchorCanBeDrawn() {
        let plan = DottieTeaching.Plan(arguments: skydiverArguments)
        #expect(plan?.problems.isEmpty == true)
        #expect(plan?.surface == .screen)
    }

    @Test func aPositionInsideAnAnchorThatIsntListedIsRefusedWithHowToFixIt() {
        let arguments: [String: Any] = ["steps": [["kind": "curve", "points": ["graph@0,1000", "graph@500,300"]]]]
        let problems = DottieTeaching.Plan(arguments: arguments)?.problems ?? []
        #expect(problems.count == 1)
        let mentionsTheForm = problems.first?.contains("anchor@x,y") ?? false
        #expect(mentionsTheForm)
    }

    @Test func theToolTellsTheModelHowToDrawOnAxesOnScreen() {
        let declaration = String(describing: DottieTeaching.functionDeclaration)
        #expect(declaration.contains("graph@0,1000"))
        #expect(declaration.contains("anchor@x,y"))
    }

    // MARK: Text kept on the display

    @Test func textPastTheDisplaysRightEdgeIsMovedBackOnIt() {
        let arguments: [String: Any] = ["surface": "screen",
                                        "steps": [["kind": "text", "points": ["980,500"], "text": "Phase 1: velocity rises from 0"]]]
        guard let step = DottieTeaching.Plan(arguments: arguments)?.steps.first,
              let drawn = DottieTeaching.draw(step, in: space(screenBounds: laptopScreen)) else {
            Issue.record("the text step wasn't drawn")
            return
        }
        let textBounds = DottieTeaching.textRects(of: drawn.figures)
        #expect(!textBounds.isEmpty)
        let allOnScreen = textBounds.allSatisfy { $0.maxX <= laptopScreen.maxX }
        #expect(allOnScreen)
    }

    @Test func withoutADisplayGivenTextIsLeftWhereItWasWritten() {
        let arguments: [String: Any] = ["surface": "screen",
                                        "steps": [["kind": "text", "points": ["980,500"], "text": "Phase 1: velocity rises from 0"]]]
        guard let step = DottieTeaching.Plan(arguments: arguments)?.steps.first,
              let drawn = DottieTeaching.draw(step, in: space(screenBounds: nil)) else {
            Issue.record("the text step wasn't drawn")
            return
        }
        let runsOff = DottieTeaching.textRects(of: drawn.figures).contains { $0.maxX > laptopScreen.maxX }
        #expect(runsOff)
    }

    // MARK: The whole skydiver drawing

    @Test func theSkydiverGraphIsDrawnOnTheWorksheetsAxes() {
        guard let plan = DottieTeaching.Plan(arguments: skydiverArguments) else {
            Issue.record("the plan wasn't read")
            return
        }
        let space = space(screenBounds: laptopScreen)
        var strokePoints: [CGPoint] = []
        var textBounds: [CGRect] = []
        var missedSteps = 0
        for step in plan.steps {
            guard let drawn = DottieTeaching.draw(step, in: space) else {
                missedSteps += 1
                continue
            }
            textBounds += DottieTeaching.textRects(of: drawn.figures)
            for figure in drawn.figures {
                if case .stroke(let points, _, _, _, _, _) = figure.shape { strokePoints += points }
            }
        }
        #expect(missedSteps == 0)
        #expect(!strokePoints.isEmpty)
        let curveOnTheAxes = strokePoints.allSatisfy { graphFrame.insetBy(dx: -1, dy: -1).contains($0) }
        #expect(curveOnTheAxes)
        let labelsOnScreen = textBounds.allSatisfy { laptopScreen.contains($0) }
        #expect(labelsOnScreen)
    }

    // MARK: Speed

    @Test func pointsInsideAnAnchorAreQuick() {
        let space = space(screenBounds: laptopScreen)
        let started = Date()
        for pointNumber in 0..<10_000 {
            _ = space.point("graph@\(pointNumber % 1000),\(pointNumber % 700)")
        }
        #expect(Date().timeIntervalSince(started) < 2)
    }
}
