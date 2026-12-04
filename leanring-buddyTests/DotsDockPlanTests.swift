//
//  DotsDockPlanTests.swift
//  leanring-buddyTests
//
//  The Dots dock on the right edge (design/README.md step 4, 97-surfaces.js):
//  which Dots get a tile and in what order, how many fit before "+N", where
//  the card sits beside its tile, the tucked tab, the +N grid and tooltips.
//

import Darwin
import Foundation
import Testing
@testable import Dottie

@MainActor
struct DotsDockPlanTests {
    private static func dot(_ name: String, _ dotState: HomeDotsPlan.DotState, unread: Bool = false) -> DottieDotsDockPlan.DotSnapshot {
        DottieDotsDockPlan.DotSnapshot(agentID: UUID(), name: name, dotState: dotState, hasUnreadReply: unread)
    }

    @Test func needsYouFirstThenWorkingThenUnseenDoneAndIdleOrSeenOnesStayInHome() {
        let roster = [
            Self.dot("Seen done", .done),
            Self.dot("Working A", .working),
            Self.dot("Unseen done", .done, unread: true),
            Self.dot("Idle", .idle, unread: true),
            Self.dot("Asks", .needsYou),
            Self.dot("Working B", .working),
            Self.dot("Broke", .failed, unread: true),
            Self.dot("Broke and seen", .failed),
        ]
        #expect(DottieDotsDockPlan.dockedDots(roster).map(\.name) == ["Asks", "Broke", "Working A", "Working B", "Unseen done"])
        #expect(DottieDotsDockPlan.dockedDots([]).isEmpty)
    }

    @Test func tilesFitTheHeightAndTheLastPlaceBecomesPlusN() {
        // 16 padding + 14 tiles × 40 + 13 gaps × 8 = 680.
        #expect(DottieDotsDockPlan.stripHeight(placeCount: 14) == 680)
        #expect(DottieDotsDockPlan.stripHeight(placeCount: 1) == 56)
        #expect(DottieDotsDockPlan.stripHeight(placeCount: 0) == 0)
        #expect(DottieDotsDockPlan.tileLayout(dotCount: 5, availableHeight: 680) == .init(shownTileCount: 5, overflowCount: 0))
        #expect(DottieDotsDockPlan.tileLayout(dotCount: 14, availableHeight: 680) == .init(shownTileCount: 14, overflowCount: 0))
        #expect(DottieDotsDockPlan.tileLayout(dotCount: 1000, availableHeight: 680) == .init(shownTileCount: 13, overflowCount: 987))
        #expect(DottieDotsDockPlan.tileLayout(dotCount: 15, availableHeight: 690) == .init(shownTileCount: 13, overflowCount: 2))
        #expect(DottieDotsDockPlan.tileLayout(dotCount: 0, availableHeight: 680) == .init(shownTileCount: 0, overflowCount: 0))
        // A tiny screen still shows "+N" alone rather than nothing.
        #expect(DottieDotsDockPlan.tileLayout(dotCount: 3, availableHeight: 20) == .init(shownTileCount: 0, overflowCount: 3))
    }

    @Test func theStripIsCentredAndTheCardCentresOnItsTileWithinTheScreen() {
        // A 900 pt screen and a 5-tile strip (248 pt) starts 326 down.
        let fiveTileStripHeight = DottieDotsDockPlan.stripHeight(placeCount: 5)
        #expect(fiveTileStripHeight == 248)
        let alone = DottieDotsDockPlan.verticalPlacement(visibleScreenHeight: 900, stripHeight: fiveTileStripHeight, anchorTileIndex: nil, sideHeight: 300)
        #expect(alone == .init(panelTop: 326, stripOffset: 0, sideOffset: 0))

        // Tile 2's centre is 326 + 8 + 96 + 20 = 450; a 100 pt card starts at 400.
        let besideTile = DottieDotsDockPlan.verticalPlacement(visibleScreenHeight: 900, stripHeight: fiveTileStripHeight, anchorTileIndex: 2, sideHeight: 100)
        #expect(besideTile == .init(panelTop: 326, stripOffset: 0, sideOffset: 74))

        // A tall card moves up so it stays on screen; the strip doesn't move.
        let tallCard = DottieDotsDockPlan.verticalPlacement(visibleScreenHeight: 900, stripHeight: fiveTileStripHeight, anchorTileIndex: 4, sideHeight: 630)
        #expect(tallCard.panelTop + tallCard.stripOffset == 326)
        #expect(tallCard.panelTop + tallCard.sideOffset + 630 <= 900)
        #expect(tallCard.panelTop >= 0)

        // Beside the top tile of a strip as tall as the screen, a card can't go above it.
        let topTile = DottieDotsDockPlan.verticalPlacement(visibleScreenHeight: 680, stripHeight: 680, anchorTileIndex: 0, sideHeight: 300)
        #expect(topTile == .init(panelTop: 0, stripOffset: 0, sideOffset: 0))
    }

    @Test func theTuckedTabCountsWhoNeedsTheUserElseEveryone() {
        let somebodyAsks = [Self.dot("A", .needsYou), Self.dot("B", .working), Self.dot("C", .failed, unread: true)]
        #expect(DottieDotsDockPlan.tuckedTabCount(somebodyAsks).count == 2)
        #expect(DottieDotsDockPlan.tuckedTabCount(somebodyAsks).needsTheUser)
        let allWorking = [Self.dot("A", .working), Self.dot("B", .working), Self.dot("C", .done, unread: true)]
        #expect(DottieDotsDockPlan.tuckedTabCount(allWorking).count == 3)
        #expect(!DottieDotsDockPlan.tuckedTabCount(allWorking).needsTheUser)
    }

    @Test func theGridFiltersByChipAndEverySearchWord() {
        let dockedDots = [Self.dot("Kiki-03 Coral 3", .working), Self.dot("Bouba-01 Mint 3", .needsYou), Self.dot("Invoices", .done, unread: true)]
        #expect(DottieDotsDockPlan.gridDots(dockedDots, filter: .all, searchText: "").count == 3)
        #expect(DottieDotsDockPlan.gridDots(dockedDots, filter: .needsMe, searchText: "").map(\.name) == ["Bouba-01 Mint 3"])
        #expect(DottieDotsDockPlan.gridDots(dockedDots, filter: .all, searchText: "kiki coral").map(\.name) == ["Kiki-03 Coral 3"])
        #expect(DottieDotsDockPlan.gridDots(dockedDots, filter: .all, searchText: "kiki mint").isEmpty)
        #expect(DottieDotsDockPlan.gridDots(dockedDots, filter: .done, searchText: "  INVOICES ").map(\.name) == ["Invoices"])
        #expect(DottieDotsDockPlan.gridTitle(dotCount: 1000, locale: Locale(identifier: "en_US")) == "1,000 Dots running")
        #expect(DottieDotsDockPlan.gridTitle(dotCount: 1) == "1 Dot running")
    }

    @Test func theTooltipSaysTheStepItIsOn() {
        let workingActivity = HomeDotsPlan.Activity(
            taskText: "file receipts",
            steps: [.init(text: "Read Mail", state: .done), .init(text: "Open Xero", state: .inProgress)],
            latestReply: nil, earlierTasks: []
        )
        #expect(DottieDotsDockPlan.tooltipDetail(activity: workingActivity, dotState: .working) == "Open Xero")
        let noSteps = HomeDotsPlan.Activity(taskText: "file receipts", steps: [], latestReply: nil, earlierTasks: [])
        #expect(DottieDotsDockPlan.tooltipDetail(activity: noSteps, dotState: .working) == "file receipts")
        #expect(DottieDotsDockPlan.tooltipDetail(activity: noSteps, dotState: .done) == "Done: file receipts")
        #expect(DottieDotsDockPlan.tooltipDetail(activity: noSteps, dotState: .needsYou) == "Needs you")
        #expect(DottieDotsDockPlan.tooltipDetail(activity: noSteps, dotState: .failed) == "Stopped with a problem")
    }

    /// The dock works out its tiles each time the roster changes, which is
    /// many times a second while Dots answer. With all 1,000 Dots running
    /// it must stay well under a frame. Timed in this thread's CPU time.
    @Test func sortingAThousandDotsIsQuick() {
        let states: [HomeDotsPlan.DotState] = [.working, .needsYou, .done, .failed, .idle]
        let roster = (0..<1000).map { Self.dot("Dot \($0)", states[$0 % states.count], unread: $0 % 3 == 0) }
        var roundNanoseconds: [UInt64] = []
        for _ in 0..<5 {
            let startNanoseconds = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
            let docked = DottieDotsDockPlan.dockedDots(roster)
            _ = DottieDotsDockPlan.tileLayout(dotCount: docked.count, availableHeight: 860)
            _ = DottieDotsDockPlan.gridDots(docked, filter: .working, searchText: "dot 9")
            roundNanoseconds.append(clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) - startNanoseconds)
        }
        let medianMilliseconds = Double(roundNanoseconds.sorted()[roundNanoseconds.count / 2]) / 1_000_000
        #expect(medianMilliseconds < 8)
    }
}
