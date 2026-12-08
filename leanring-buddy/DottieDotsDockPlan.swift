//
//  DottieDotsDockPlan.swift
//  leanring-buddy
//
//  The pure parts of the Dots dock on the right edge of the screen (design
//  step 4, 97-surfaces.js and design/brief.md §5): which Dots get a tile
//  (working, needing the user, or finished with a reply not seen yet; idle
//  ones live in Home) and in what order, how many tiles fit the screen's
//  height before the last becomes "+N", the tucked tab's count, the +N
//  grid's search, and the card's status line. Foundation only, so it can
//  be unit tested.
//

import Foundation

enum DottieDotsDockPlan {
    static let tileSize: Double = 40
    static let tileSpacing: Double = 8
    static let stripPadding: Double = 8
    /// The gap between the strip and the screen's right edge.
    static let edgeGap: Double = 6
    /// The card is about 320 pt wide and at most 70% of the screen tall.
    static let cardWidth: Double = 320
    static let cardMaximumHeightFraction: Double = 0.7

    struct DotSnapshot: Equatable {
        let agentID: UUID
        let name: String
        let dotState: HomeDotsPlan.DotState
        let hasUnreadReply: Bool
    }

    /// The tiles, in order: Dots that need the user first (a question, an
    /// approval, or a failed turn not seen yet), then working ones, then
    /// finished ones not seen yet. Idle Dots and finished ones the user
    /// already read aren't shown. Within a group the roster's order stays.
    static func dockedDots(_ dotSnapshots: [DotSnapshot]) -> [DotSnapshot] {
        func group(of dotSnapshot: DotSnapshot) -> Int? {
            switch dotSnapshot.dotState {
            case .needsYou: return 0
            case .failed: return dotSnapshot.hasUnreadReply ? 1 : nil
            case .working: return 2
            case .done: return dotSnapshot.hasUnreadReply ? 3 : nil
            case .idle: return nil
            }
        }
        return dotSnapshots.enumerated()
            .compactMap { position, dotSnapshot in group(of: dotSnapshot).map { (group: $0, position: position, dotSnapshot: dotSnapshot) } }
            .sorted { first, second in first.group != second.group ? first.group < second.group : first.position < second.position }
            .map(\.dotSnapshot)
    }

    struct TileLayout: Equatable {
        /// How many Dot tiles show.
        let shownTileCount: Int
        /// The "+N" tile's number, or 0 when every Dot fits.
        let overflowCount: Int
    }

    /// As many tiles as fit `availableHeight`; when they don't all fit,
    /// the last place becomes "+N" for the rest.
    static func tileLayout(dotCount: Int, availableHeight: Double) -> TileLayout {
        guard dotCount > 0 else { return TileLayout(shownTileCount: 0, overflowCount: 0) }
        let fittingPlaceCount = max(1, Int((availableHeight - 2 * stripPadding + tileSpacing) / (tileSize + tileSpacing)))
        if dotCount <= fittingPlaceCount {
            return TileLayout(shownTileCount: dotCount, overflowCount: 0)
        }
        let shownTileCount = max(0, fittingPlaceCount - 1)
        return TileLayout(shownTileCount: shownTileCount, overflowCount: dotCount - shownTileCount)
    }

    /// The strip's height for this many places (tiles plus "+N").
    static func stripHeight(placeCount: Int) -> Double {
        guard placeCount > 0 else { return 0 }
        return 2 * stripPadding + Double(placeCount) * tileSize + Double(placeCount - 1) * tileSpacing
    }

    struct VerticalPlacement: Equatable {
        /// Where the panel's top sits, measured down from the visible screen's top.
        let panelTop: Double
        /// How far below the panel's top the strip starts.
        let stripOffset: Double
        /// How far below the panel's top the card, grid or tooltip starts.
        let sideOffset: Double
    }

    /// The strip stays centred on the screen; the card, grid or tooltip
    /// beside it centres on the tile it belongs to, moved up or down just
    /// enough to stay on the screen. All in points down from the visible
    /// screen's top.
    static func verticalPlacement(visibleScreenHeight: Double, stripHeight: Double,
                                  anchorTileIndex: Int?, sideHeight: Double) -> VerticalPlacement {
        let stripTop = max(0, (visibleScreenHeight - stripHeight) / 2)
        guard let anchorTileIndex, sideHeight > 0 else {
            return VerticalPlacement(panelTop: stripTop, stripOffset: 0, sideOffset: 0)
        }
        let tileCentre = stripTop + stripPadding + Double(anchorTileIndex) * (tileSize + tileSpacing) + tileSize / 2
        let lowestSideTop = max(0, visibleScreenHeight - sideHeight)
        let sideTop = min(max(tileCentre - sideHeight / 2, 0), lowestSideTop)
        let panelTop = min(stripTop, sideTop)
        return VerticalPlacement(panelTop: panelTop, stripOffset: stripTop - panelTop, sideOffset: sideTop - panelTop)
    }

    /// The tucked tab's number: how many need the user when any do (shown
    /// orange), otherwise how many are docked.
    static func tuckedTabCount(_ dockedDots: [DotSnapshot]) -> (count: Int, needsTheUser: Bool) {
        let needingTheUserCount = dockedDots.filter { $0.dotState == .needsYou || $0.dotState == .failed }.count
        return needingTheUserCount > 0 ? (needingTheUserCount, true) : (dockedDots.count, false)
    }

    /// The +N grid: its chip, then every typed word in the Dot's name.
    static func gridDots(_ dockedDots: [DotSnapshot], filter: HomeDotsPlan.ListFilter, searchText: String) -> [DotSnapshot] {
        let searchWords = searchText.lowercased().split(whereSeparator: \.isWhitespace).map(String.init)
        return dockedDots.filter { dotSnapshot in
            guard filter.shows(dotSnapshot.dotState) else { return false }
            let lowercasedName = dotSnapshot.name.lowercased()
            return searchWords.allSatisfy { lowercasedName.contains($0) }
        }
    }

    /// "1 Dot running", "1,000 Dots running".
    static func gridTitle(dotCount: Int, locale: Locale = .current) -> String {
        let numberFormatter = NumberFormatter()
        numberFormatter.numberStyle = .decimal
        numberFormatter.locale = locale
        let countText = numberFormatter.string(from: NSNumber(value: dotCount)) ?? "\(dotCount)"
        return dotCount == 1 ? "1 Dot running" : "\(countText) Dots running"
    }

    /// What the tile's tooltip says under the name: the step it's on, else its latest task.
    static func tooltipDetail(activity: HomeDotsPlan.Activity, dotState: HomeDotsPlan.DotState) -> String {
        switch dotState {
        case .needsYou: return "Needs you"
        case .failed: return "Stopped with a problem"
        case .done: return "Done: " + (activity.taskText ?? "")
        case .working, .idle:
            if let currentStep = activity.steps.last(where: { $0.state == .inProgress }) ?? activity.steps.last {
                return currentStep.text
            }
            return activity.taskText ?? "Working"
        }
    }
}
