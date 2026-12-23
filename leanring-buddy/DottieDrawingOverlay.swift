//
//  DottieDrawingOverlay.swift
//  leanring-buddy
//
//  What Dottie draws on the screen ("circle the error", each step of a
//  guide): a click-through window over each display that draws each mark
//  the way a person would with a marker, in Dottie's gold-to-purple colors.
//
//  Marks hug the thing they mark: callers pass the element's real frame
//  (from Accessibility or a vision box), and a circle is a loose ellipse just
//  past its edges, not a ring around its corners. Strokes are made to look
//  hand-drawn (DottieSketchStroke): a circle starts up and to the right,
//  wobbles a little, and overshoots its start; lines bow slightly; the pen
//  speeds up and slows down as it draws.
//
//  Marks fade after a few seconds, unless the caller keeps them (a guide
//  keeps a step's marks until the user does the step).
//

import AppKit
import Combine
import SwiftUI

struct DottieDrawing: Identifiable, Equatable {
    let id = UUID()
    let shape: DottieScreenAction.DrawingShape
    /// What the drawing marks, in global AppKit coordinates.
    let targetRect: CGRect
    let note: String?
}

/// A pen color for teaching drawings. Gold is Dottie's gold-to-purple
/// marker; the rest are flat chalk colors for telling things apart.
/// On the white teaching board each one becomes a muted Cognito color
/// (`paperHex`): the plain pen writes in Dottie's blue while it's the
/// newest thing and goes grey after, and a color is kept only where it
/// means something (design step 7, 95-drawing-example.js).
enum DottieInk: String, CaseIterable {
    case gold, white, grey, red, blue, green, yellow, pink, purple, orange

    var color: Color {
        switch self {
        case .gold: return Color(red: 1.0, green: 0.8, blue: 0.36)
        case .white: return Color(red: 0.97, green: 0.97, blue: 0.95)
        case .grey: return Color(red: 0.72, green: 0.72, blue: 0.74)
        case .red: return Color(red: 1.0, green: 0.36, blue: 0.36)
        case .blue: return Color(red: 0.36, green: 0.66, blue: 1.0)
        case .green: return Color(red: 0.4, green: 0.88, blue: 0.5)
        case .yellow: return Color(red: 1.0, green: 0.92, blue: 0.3)
        case .pink: return Color(red: 1.0, green: 0.5, blue: 0.78)
        case .purple: return Color(red: 0.72, green: 0.52, blue: 1.0)
        case .orange: return Color(red: 1.0, green: 0.6, blue: 0.24)
        }
    }

    /// The colors Cognito uses on white, sampled from its videos: dark grey
    /// for working, the revamp's old-work grey for axes and lines, maroon
    /// for the "act on this" mark (minus signs, crossings out), and muted
    /// accents.
    var paperHex: Int {
        switch self {
        case .white: return 0x585858
        case .grey: return 0x8E8E93
        case .gold: return 0xC9A24F
        case .red: return 0x92375D
        case .pink: return 0xB5487A
        case .blue: return 0x335A81
        case .green: return 0x4F9A45
        case .yellow: return 0xE3C14F
        case .purple: return 0x6B4E8F
        case .orange: return 0xD08A45
        }
    }

    /// The plain pens; every other ink is an accent that keeps its color.
    var isAccent: Bool { self != .white && self != .grey }

    /// The plain pen's color on the board while it draws the newest thing:
    /// Dottie's accent blue (the revamp's #0066CC).
    static let freshPaperHex = 0x0066CC

    func color(onPaper: Bool) -> Color {
        guard onPaper else { return color }
        return Self.color(hex: paperHex)
    }

    static func color(hex: Int) -> Color {
        Color(red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
    }

    func strokeStyle(onPaper: Bool) -> AnyShapeStyle {
        onPaper ? AnyShapeStyle(color(onPaper: true)) : strokeStyle
    }

    var strokeStyle: AnyShapeStyle {
        guard self == .gold else { return AnyShapeStyle(color) }
        return AnyShapeStyle(LinearGradient(
            colors: [
                Color(red: 1.0, green: 0.84, blue: 0.38),
                Color(red: 0.95, green: 0.45, blue: 0.55),
                Color(red: 0.55, green: 0.3, blue: 0.85)
            ],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        ))
    }
}

/// Text Dottie writes (on the board, over the screen, in the notes) can
/// color or stress parts of itself, to highlight the term that matters:
/// "{red:key term}" in a pen color, "{highlight:this}" on a marker-yellow
/// wash, "**this**" in bold. Markings can sit inside each other, and
/// anything else in braces (x^{10}) is math, left alone.
enum DottieInkText {
    struct Segment: Equatable {
        var text: String
        var ink: DottieInk?
        var isBold = false
        var isHighlighted = false
    }

    private static let markingNames: Set<String> = Set(DottieInk.allCases.map(\.rawValue)).union(["highlight", "bold"])

    static func segments(in markedText: String) -> [Segment] {
        var collectedSegments: [Segment] = []
        collect(markedText, inheriting: Segment(text: ""), into: &collectedSegments)
        return collectedSegments.filter { !$0.text.isEmpty }
    }

    /// The words alone, for measuring, speaking and saving.
    static func plainText(_ markedText: String) -> String {
        segments(in: markedText).map(\.text).joined()
    }

    /// Changes the words of every segment (like making the math pretty)
    /// and keeps the markings around them.
    static func transformingText(in markedText: String, using transform: (String) -> String) -> String {
        segments(in: markedText).map { segment in
            var written = transform(segment.text)
            if segment.isBold { written = "**\(written)**" }
            if segment.isHighlighted { written = "{highlight:\(written)}" }
            if let ink = segment.ink { written = "{\(ink.rawValue):\(written)}" }
            return written
        }.joined()
    }

    /// Ready for a SwiftUI Text: colored runs, bold runs and highlighted
    /// runs; the rest takes the Text's own color.
    /// `onPaper`: written on the white board, in its muted colors and the
    /// pale gold wash Cognito fills with.
    static func attributedString(_ markedText: String, onPaper: Bool = false) -> AttributedString {
        var attributedText = AttributedString()
        for segment in segments(in: markedText) {
            var run = AttributedString(segment.text)
            if let ink = segment.ink { run.swiftUI.foregroundColor = ink.color(onPaper: onPaper) }
            if segment.isBold { run.foundation.inlinePresentationIntent = .stronglyEmphasized }
            if segment.isHighlighted {
                run.swiftUI.backgroundColor = onPaper
                    ? DottieInk.color(hex: 0xFBE7AE)
                    : Color(red: 1.0, green: 0.86, blue: 0.2).opacity(0.38)
            }
            attributedText.append(run)
        }
        return attributedText
    }

    private static func collect(_ text: String, inheriting attributes: Segment, into collectedSegments: inout [Segment]) {
        var plainRun = ""
        func flushPlainRun() {
            guard !plainRun.isEmpty else { return }
            var segment = attributes
            segment.text = plainRun
            collectedSegments.append(segment)
            plainRun = ""
        }

        var index = text.startIndex
        while index < text.endIndex {
            let remainingText = text[index...]
            // **bold**
            if remainingText.hasPrefix("**"),
               let closingRange = text.range(of: "**", range: text.index(index, offsetBy: 2)..<text.endIndex) {
                flushPlainRun()
                var boldAttributes = attributes
                boldAttributes.isBold = true
                collect(String(text[text.index(index, offsetBy: 2)..<closingRange.lowerBound]), inheriting: boldAttributes, into: &collectedSegments)
                index = closingRange.upperBound
                continue
            }
            // {red:…}, {highlight:…}, {bold:…}
            if text[index] == "{",
               let colonIndex = remainingText.firstIndex(of: ":"),
               markingNames.contains(String(text[text.index(after: index)..<colonIndex]).lowercased()),
               let closingBraceIndex = matchingClosingBrace(in: text, openingAt: index) {
                flushPlainRun()
                let markingName = String(text[text.index(after: index)..<colonIndex]).lowercased()
                var markedAttributes = attributes
                switch markingName {
                case "highlight": markedAttributes.isHighlighted = true
                case "bold": markedAttributes.isBold = true
                default: markedAttributes.ink = DottieInk(rawValue: markingName)
                }
                collect(String(text[text.index(after: colonIndex)..<closingBraceIndex]), inheriting: markedAttributes, into: &collectedSegments)
                index = text.index(after: closingBraceIndex)
                continue
            }
            plainRun.append(text[index])
            index = text.index(after: index)
        }
        flushPlainRun()
    }

    private static func matchingClosingBrace(in text: String, openingAt openingIndex: String.Index) -> String.Index? {
        var depth = 0
        var index = openingIndex
        while index < text.endIndex {
            if text[index] == "{" { depth += 1 }
            if text[index] == "}" {
                depth -= 1
                if depth == 0 { return index }
            }
            index = text.index(after: index)
        }
        return nil
    }
}

/// One piece of a teaching drawing (explain_on_screen): a pen stroke, a
/// dot, a filled area, handwritten text, or the white board it all sits on.
/// Points are global AppKit coordinates (bottom-left origin).
struct DottieFigure: Identifiable, Equatable {
    enum Shape: Equatable {
        /// smooth: a curve through the points instead of straight segments.
        case stroke(points: [CGPoint], closed: Bool, smooth: Bool, dashed: Bool, arrowAtStart: Bool, arrowAtEnd: Bool)
        case dot(center: CGPoint, radius: CGFloat)
        case fill(points: [CGPoint])
        /// Written left to right; `origin` is the middle of its left edge.
        case text(String, origin: CGPoint, fontSize: CGFloat)
        case board(rect: CGRect)
    }

    let id = UUID()
    /// var so a mark can follow its target after a scroll and keep its id
    /// (and so its finished drawing) instead of drawing itself again.
    var shape: Shape
    var ink: DottieInk = .gold
    var lineWidth: CGFloat = 3.5
    /// Seconds after it's added before the pen starts on it.
    var delay: Double = 0
    var drawDuration: Double = 0.6
    /// Plain-pen work from before the newest thing on the board, gone from
    /// Dottie's blue to grey. Colors the model picked never relax: each one
    /// keeps its meaning for the whole drawing.
    var isRelaxed = false
    /// How long a plain pen stays blue on the board after it's added: until
    /// the next thing in its step starts. nil keeps it blue until the next
    /// step relaxes it.
    var freshPenSeconds: Double?

    var isBoard: Bool {
        if case .board = shape { return true }
        return false
    }

    /// Whether it writes in Dottie's blue on the board right now.
    var showsFreshPen: Bool { !ink.isAccent && !isRelaxed }

    /// Its color on the white board: blue while it's the newest plain-pen
    /// work, its own paper color otherwise.
    var paperColorHex: Int { showsFreshPen ? DottieInk.freshPaperHex : ink.paperHex }

    /// This figure as earlier work: a plain pen goes grey; colors and the
    /// board stay.
    func relaxed() -> DottieFigure {
        if case .board = shape { return self }
        guard !ink.isAccent else { return self }
        var relaxedFigure = self
        relaxedFigure.isRelaxed = true
        relaxedFigure.freshPenSeconds = nil
        return relaxedFigure
    }

    /// A step's figures with each plain pen set to turn grey when the next
    /// figure of the step starts drawing; the last one stays blue until
    /// the next step.
    static func turningGreyWhenTheNextStarts(_ stepFigures: [DottieFigure]) -> [DottieFigure] {
        let startTimes = stepFigures.map(\.delay).sorted()
        return stepFigures.map { figure in
            guard !figure.ink.isAccent, !figure.isRelaxed else { return figure }
            if case .board = figure.shape { return figure }
            var fadingFigure = figure
            fadingFigure.freshPenSeconds = startTimes.first { $0 > figure.delay }
            return fadingFigure
        }
    }

    /// Whether it sits on one of the boards (and so is drawn on paper).
    static func isOnPaper(_ figure: DottieFigure, boardRects: [CGRect]) -> Bool {
        if case .board = figure.shape { return false }
        let figureCenter = CGPoint(x: figure.bounds.midX, y: figure.bounds.midY)
        return boardRects.contains { $0.contains(figureCenter) }
    }

    static func boardRects(in figures: [DottieFigure]) -> [CGRect] {
        figures.compactMap { figure in
            if case .board(let rect) = figure.shape { return rect }
            return nil
        }
    }

    /// Roughly what it covers, to know which screen draws it.
    var bounds: CGRect {
        switch shape {
        case .stroke(let points, _, _, _, _, _), .fill(let points):
            return ScreenAnnotation.boundingRect(of: points).insetBy(dx: -20, dy: -20)
        case .dot(let center, let radius):
            return CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)
        case .text(let text, let origin, let fontSize):
            let width = DottieFigure.estimatedTextWidth(text, fontSize: fontSize)
            return CGRect(x: origin.x, y: origin.y - fontSize, width: width, height: fontSize * 2)
        case .board(let rect):
            return rect
        }
    }

    /// Cognito's lines are thin (2-2.5 px at 960 wide), so lines on the
    /// board are drawn a quarter thinner than over the screen.
    static let paperLineWidthScale: CGFloat = 0.75

    static func estimatedTextWidth(_ text: String, fontSize: CGFloat) -> CGFloat {
        CGFloat(DottieInkText.plainText(text).count) * fontSize * 0.62 + 6
    }

    /// The same figure moved by a distance, keeping its id, so a mark
    /// pinned to something on screen follows it after a scroll.
    func moved(by move: CGVector) -> DottieFigure {
        func moved(_ point: CGPoint) -> CGPoint { CGPoint(x: point.x + move.dx, y: point.y + move.dy) }
        var movedFigure = self
        switch shape {
        case .stroke(let points, let closed, let smooth, let dashed, let arrowAtStart, let arrowAtEnd):
            movedFigure.shape = .stroke(points: points.map(moved), closed: closed, smooth: smooth, dashed: dashed,
                                        arrowAtStart: arrowAtStart, arrowAtEnd: arrowAtEnd)
        case .dot(let center, let radius):
            movedFigure.shape = .dot(center: moved(center), radius: radius)
        case .fill(let points):
            movedFigure.shape = .fill(points: points.map(moved))
        case .text(let text, let origin, let fontSize):
            movedFigure.shape = .text(text, origin: moved(origin), fontSize: fontSize)
        case .board(let rect):
            movedFigure.shape = .board(rect: rect.offsetBy(dx: move.dx, dy: move.dy))
        }
        return movedFigure
    }

    /// The same figure moved and scaled from one board to a resized one
    /// (board_size), drawn again quickly in its new place.
    func refitted(from oldBoard: CGRect, to newBoard: CGRect) -> DottieFigure {
        let scale = newBoard.width / max(oldBoard.width, 1)
        func moved(_ point: CGPoint) -> CGPoint {
            CGPoint(x: newBoard.minX + (point.x - oldBoard.minX) * scale, y: newBoard.minY + (point.y - oldBoard.minY) * scale)
        }
        let refittedShape: Shape
        switch shape {
        case .stroke(let points, let closed, let smooth, let dashed, let arrowAtStart, let arrowAtEnd):
            refittedShape = .stroke(points: points.map(moved), closed: closed, smooth: smooth, dashed: dashed, arrowAtStart: arrowAtStart, arrowAtEnd: arrowAtEnd)
        case .dot(let center, let radius):
            refittedShape = .dot(center: moved(center), radius: radius * scale)
        case .fill(let points):
            refittedShape = .fill(points: points.map(moved))
        case .text(let text, let origin, let fontSize):
            refittedShape = .text(text, origin: moved(origin), fontSize: max(12, fontSize * scale))
        case .board(let rect):
            let movedCorner = moved(rect.origin)
            refittedShape = .board(rect: CGRect(x: movedCorner.x, y: movedCorner.y, width: rect.width * scale, height: rect.height * scale))
        }
        return DottieFigure(shape: refittedShape, ink: ink, lineWidth: lineWidth, delay: 0, drawDuration: 0.2, isRelaxed: isRelaxed,
                            freshPenSeconds: freshPenSeconds == nil ? nil : 0.2)
    }
}

@MainActor
final class DottieDrawingOverlayManager: ObservableObject {
    @Published private(set) var drawings: [DottieDrawing] = []
    /// Teaching drawings. They stay until cleared, or a while after the
    /// explanation ends.
    @Published private(set) var figures: [DottieFigure] = [] {
        didSet { updateBoardHandle() }
    }
    private var figureFadeOutTask: Task<Void, Never>?
    /// The user dragged the board somewhere else (old rect, new rect).
    var onUserMovedBoard: ((CGRect, CGRect) -> Void)?
    /// The user closed the board with its × button.
    var onUserClosedBoard: (() -> Void)?
    /// The board's bar in its top-right corner (move, Save to notes, close):
    /// the overlay itself lets every click through, so this is how the user
    /// moves, keeps or closes the board.
    private var boardHandlePanel: NSPanel?
    static let boardHandleSize = CGSize(width: 176, height: 32)

    private static let drawingLifetimeSeconds: TimeInterval = 8
    private var overlayWindows: [NSWindow] = []
    private var fadeOutTask: Task<Void, Never>?

    /// Adds a mark. `fadesOut: false` keeps it until `clear()`.
    func add(_ drawing: DottieDrawing, fadesOut: Bool = true) {
        showWindowsIfNeeded()
        drawings.append(drawing)
        if fadesOut {
            scheduleFadeOut()
        } else {
            fadeOutTask?.cancel()
        }
    }

    func clear() {
        fadeOutTask?.cancel()
        drawings.removeAll()
        clearFigures()
    }

    /// `relaxingEarlierWork`: a new teaching step; plain-pen work already on
    /// a board goes from blue to grey so only the newest thing stands out.
    func addFigures(_ newFigures: [DottieFigure], relaxingEarlierWork: Bool = false) {
        guard !newFigures.isEmpty else { return }
        showWindowsIfNeeded()
        figureFadeOutTask?.cancel()
        if relaxingEarlierWork {
            figures = Self.relaxingEarlierWorkOnBoards(figures)
        }
        drawnStepCount = DottieFigure.boardRects(in: figures).isEmpty ? 1 : drawnStepCount + 1
        figures.append(contentsOf: DottieFigure.turningGreyWhenTheNextStarts(newFigures))
    }

    static func relaxingEarlierWorkOnBoards(_ currentFigures: [DottieFigure]) -> [DottieFigure] {
        let boardRects = DottieFigure.boardRects(in: currentFigures)
        guard !boardRects.isEmpty else { return currentFigures }
        return currentFigures.map { figure in
            DottieFigure.isOnPaper(figure, boardRects: boardRects) ? figure.relaxed() : figure
        }
    }

    func clearFigures() {
        figureFadeOutTask?.cancel()
        figures.removeAll()
        drawnStepCount = 0
    }

    /// Moves the marks pinned to something on screen after it scrolled.
    func moveFigures(withIDs figureIDs: Set<UUID>, by move: CGVector) {
        guard !figureIDs.isEmpty else { return }
        figures = figures.map { figureIDs.contains($0.id) ? $0.moved(by: move) : $0 }
    }

    /// Takes away marks whose target left the screen, so they don't sit
    /// over the wrong thing.
    func removeFigures(withIDs figureIDs: Set<UUID>) {
        guard !figureIDs.isEmpty else { return }
        figures.removeAll { figureIDs.contains($0.id) }
    }

    /// Whether any of these marks is still up.
    func hasFigures(withIDs figureIDs: Set<UUID>) -> Bool {
        figures.contains { figureIDs.contains($0.id) }
    }

    /// Resizes the board that's up: the board and everything drawn on it
    /// move and scale to the new rect; marks elsewhere on the screen stay.
    func refitBoardFigures(from oldBoard: CGRect, to newBoard: CGRect) {
        figures = figures.map { figure in
            Self.belongsToBoard(figure, oldBoard) ? figure.refitted(from: oldBoard, to: newBoard) : figure
        }
    }

    /// Whether a figure moves with the board. Its middle on the board is
    /// enough, and so is most of a stroke's points being on it: a long
    /// arrow or curve drawn on the board can have its middle off it, and
    /// was left behind on the screen when the board moved.
    static func belongsToBoard(_ figure: DottieFigure, _ boardRect: CGRect) -> Bool {
        let boardArea = boardRect.insetBy(dx: -40, dy: -40)
        let figureCenter = CGPoint(x: figure.bounds.midX, y: figure.bounds.midY)
        if boardArea.contains(figureCenter) { return true }
        guard case .stroke(let points, _, _, _, _, _) = figure.shape, !points.isEmpty else { return false }
        let pointsOnBoard = points.filter { boardArea.contains($0) }.count
        return pointsOnBoard * 2 > points.count
    }

    /// Where the bar sits for a board: inside its top-right corner, where
    /// the design puts Save to notes and close.
    static func boardHandleFrame(for boardRect: CGRect) -> CGRect {
        CGRect(x: boardRect.maxX - boardHandleSize.width - 8, y: boardRect.maxY - boardHandleSize.height - 8,
               width: boardHandleSize.width, height: boardHandleSize.height)
    }

    /// The board, moved by the user's drag: same size, shifted by how far
    /// the grip went.
    static func boardMovedByDrag(_ boardRect: CGRect, dragDistance: CGSize) -> CGRect {
        boardRect.offsetBy(dx: dragDistance.width, dy: dragDistance.height)
    }

    /// Shows the grip on the first board, or hides it when no board is up.
    private func updateBoardHandle() {
        guard let boardRect = DottieFigure.boardRects(in: figures).first else {
            boardHandlePanel?.orderOut(nil)
            return
        }
        let handleFrame = Self.boardHandleFrame(for: boardRect)
        if let boardHandlePanel {
            boardHandlePanel.setFrame(handleFrame, display: true)
            boardHandlePanel.orderFrontRegardless()
            return
        }
        let panel = NSPanel(contentRect: handleFrame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        // Above the drawing's overlay, so it takes the clicks the overlay lets through.
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.screenSaver.rawValue - 1)
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        // The board is white paper, so its bar is light too.
        panel.appearance = NSAppearance(named: .aqua)
        panel.contentView = NSHostingView(rootView: DottieBoardHandleView(
            onDragEnded: { [weak self] dragDistance in self?.finishBoardDrag(dragDistance: dragDistance) },
            onDragChanged: { [weak self] dragDistance in self?.followBoardDrag(dragDistance: dragDistance) },
            onSaveToNotes: { [weak self] in self?.saveBoardToNotes() ?? false },
            onClose: { [weak self] in self?.onUserClosedBoard?() }
        ))
        panel.orderFrontRegardless()
        boardHandlePanel = panel
    }

    /// While dragging only the grip follows the pointer; the board moves
    /// once, when the drag ends, so the drawing isn't redrawn every frame.
    private func followBoardDrag(dragDistance: CGSize) {
        guard let boardRect = DottieFigure.boardRects(in: figures).first else { return }
        let movedHandleFrame = Self.boardHandleFrame(for: Self.boardMovedByDrag(boardRect, dragDistance: dragDistance))
        boardHandlePanel?.setFrameOrigin(movedHandleFrame.origin)
    }

    private func finishBoardDrag(dragDistance: CGSize) {
        guard let boardRect = DottieFigure.boardRects(in: figures).first,
              dragDistance.width != 0 || dragDistance.height != 0 else { return }
        let movedBoard = Self.boardMovedByDrag(boardRect, dragDistance: dragDistance)
        refitBoardFigures(from: boardRect, to: movedBoard)
        onUserMovedBoard?(boardRect, movedBoard)
    }

    /// Save to notes on the board's bar: the finished drawing as a picture
    /// on the notes board, under a line saying when it was drawn. false
    /// when there's no board or it couldn't be drawn.
    @discardableResult
    func saveBoardToNotes() -> Bool {
        guard let boardRect = DottieFigure.boardRects(in: figures).first,
              let snapshot = Self.snapshot(of: figures, onBoard: boardRect) else {
            DottieLog.warning("Save to notes found no board to save")
            return false
        }
        let caption = DottieBoardSnapshotPlan.caption(drawnAt: Date(), stepCount: drawnStepCount)
        let pictureBlock = DottieNoteBlock(kind: .picture, text: caption, ink: .white, indentLevel: 0, number: nil, picture: snapshot)
        DottieNotesBoard.shared.write([DottieNotesBoard.PlacedBlock(block: pictureBlock, goesRight: false)])
        DottieLog.notice("Saved the drawing on the board to the notes board")
        return true
    }

    /// How many teaching steps drew on the board that's up, for the
    /// snapshot's caption.
    private var drawnStepCount = 0

    /// The board and everything on it drawn finished into a picture, at
    /// twice its size so it stays sharp on a Retina notes board.
    static func snapshot(of currentFigures: [DottieFigure], onBoard boardRect: CGRect) -> NSImage? {
        let boardFigures = currentFigures.filter { figure in
            if case .board(let rect) = figure.shape { return rect == boardRect }
            return belongsToBoard(figure, boardRect)
        }
        let snapshotView = ZStack(alignment: .topLeading) {
            ForEach(boardFigures) { figure in
                DottieFigureView(figure: figure, screenFrame: boardRect, onPaper: !figure.isBoard, startsFinished: true)
            }
        }
        .frame(width: boardRect.width, height: boardRect.height, alignment: .topLeading)
        .environment(\.colorScheme, .light)
        let renderer = ImageRenderer(content: snapshotView)
        renderer.scale = 2
        return renderer.nsImage
    }

    /// Lets the user read the finished drawing, then fades it.
    func fadeFigures(after seconds: TimeInterval) {
        figureFadeOutTask?.cancel()
        figureFadeOutTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
            guard let self, !Task.isCancelled else { return }
            self.figures.removeAll()
        }
    }

    private func scheduleFadeOut() {
        fadeOutTask?.cancel()
        fadeOutTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(Self.drawingLifetimeSeconds * 1_000_000_000))
            guard let self, !Task.isCancelled else { return }
            self.drawings.removeAll()
        }
    }

    /// One window per display, made on first use and rebuilt if the
    /// displays changed.
    private func showWindowsIfNeeded() {
        let screenFrames = NSScreen.screens.map(\.frame)
        guard overlayWindows.map(\.frame) != screenFrames else { return }
        overlayWindows.forEach { $0.orderOut(nil) }
        overlayWindows = NSScreen.screens.map { screen in
            let window = NSWindow(contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
            window.isOpaque = false
            window.backgroundColor = .clear
            window.hasShadow = false
            window.ignoresMouseEvents = true
            // Just under the cursor's overlay, so the pen stays on top of
            // the board and the drawing.
            window.level = NSWindow.Level(rawValue: NSWindow.Level.screenSaver.rawValue - 1)
            window.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
            window.isReleasedWhenClosed = false
            let hostingView = NSHostingView(rootView: DottieDrawingCanvasView(overlayManager: self, screenFrame: screen.frame))
            hostingView.wantsLayer = true
            hostingView.layer?.backgroundColor = .clear
            window.contentView = hostingView
            window.setFrame(screen.frame, display: false)
            window.orderFrontRegardless()
            return window
        }
    }
}

private struct DottieDrawingCanvasView: View {
    @ObservedObject var overlayManager: DottieDrawingOverlayManager
    let screenFrame: CGRect

    var body: some View {
        ZStack(alignment: .topLeading) {
            let boardRects = DottieFigure.boardRects(in: overlayManager.figures)
            ForEach(overlayManager.figures.filter { $0.bounds.intersects(screenFrame) }) { figure in
                DottieFigureView(figure: figure, screenFrame: screenFrame,
                                 onPaper: DottieFigure.isOnPaper(figure, boardRects: boardRects))
                    .transition(.opacity)
            }
            ForEach(overlayManager.drawings.filter { $0.targetRect.intersects(screenFrame) }) { drawing in
                DottieDrawingMarkView(drawing: drawing, localTargetRect: localRect(for: drawing.targetRect), canvasSize: screenFrame.size)
                    .transition(.opacity)
            }
        }
        .frame(width: screenFrame.width, height: screenFrame.height, alignment: .topLeading)
        // The window covers the whole display, menu bar and notch included.
        // Without this, on a Mac with a notch SwiftUI kept the canvas out of
        // the notch's safe area, so every mark landed lower than the thing
        // it marked.
        .ignoresSafeArea()
        .animation(.easeOut(duration: 0.4), value: overlayManager.drawings)
        .animation(.easeOut(duration: 0.5), value: overlayManager.figures)
    }

    /// Global AppKit (bottom-left origin) to this screen's SwiftUI space.
    private func localRect(for globalRect: CGRect) -> CGRect {
        CGRect(
            x: globalRect.minX - screenFrame.minX,
            y: screenFrame.maxY - globalRect.maxY,
            width: globalRect.width,
            height: globalRect.height
        )
    }
}

private struct DottieDrawingMarkView: View {
    let drawing: DottieDrawing
    let localTargetRect: CGRect
    let canvasSize: CGSize
    @State private var drawProgress: CGFloat = 0
    @State private var highlightOpacity: Double = 0

    private static let markGradient = LinearGradient(
        colors: [
            Color(red: 1.0, green: 0.84, blue: 0.38),
            Color(red: 0.95, green: 0.45, blue: 0.55),
            Color(red: 0.55, green: 0.3, blue: 0.85)
        ],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )

    private var sketch: DottieSketchStroke {
        DottieSketchStroke(shape: drawing.shape, targetRect: localTargetRect, seed: drawing.id.hashValue)
    }

    var body: some View {
        let sketch = self.sketch
        ZStack(alignment: .topLeading) {
            if drawing.shape == .highlight {
                // A soft wash over the area under the hand-drawn edge.
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(Color(red: 1.0, green: 0.86, blue: 0.4).opacity(0.13))
                    .frame(width: sketch.paddedRect.width, height: sketch.paddedRect.height)
                    .offset(x: sketch.paddedRect.minX, y: sketch.paddedRect.minY)
                    .opacity(highlightOpacity)
            }

            sketch.path
                .trim(from: 0, to: drawProgress)
                .stroke(Self.markGradient, style: StrokeStyle(lineWidth: drawing.shape == .highlight ? 2.5 : 3.5, lineCap: .round, lineJoin: .round))
                .shadow(color: .black.opacity(0.3), radius: 1.5, x: 0, y: 1)

            if let note = drawing.note {
                Text(note)
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                    .foregroundColor(.white)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 5)
                    .background(Capsule().fill(Color(red: 0.32, green: 0.15, blue: 0.45).opacity(0.92)))
                    .fixedSize()
                    .position(notePosition(for: sketch))
                    .opacity(Double(drawProgress))
            }
        }
        .onAppear {
            // A pen speeds into the stroke and eases out at the end.
            withAnimation(.timingCurve(0.45, 0.05, 0.25, 1, duration: sketch.drawDuration)) {
                drawProgress = 1
            }
            withAnimation(.easeOut(duration: 0.35)) {
                highlightOpacity = 1
            }
        }
    }

    /// Below the mark, or above it near the bottom of the screen; at the
    /// tail for an arrow.
    private func notePosition(for sketch: DottieSketchStroke) -> CGPoint {
        if drawing.shape == .arrow, let tail = sketch.arrowTail {
            return CGPoint(x: tail.x, y: tail.y - 16)
        }
        let markBounds = sketch.paddedRect
        let below = CGPoint(x: markBounds.midX, y: markBounds.maxY + 18)
        if below.y + 16 < canvasSize.height { return below }
        return CGPoint(x: markBounds.midX, y: markBounds.minY - 18)
    }
}

/// One teaching figure, drawn the way a pen would: strokes grow from their
/// start, text is written left to right, the board fades in.
private struct DottieFigureView: View {
    let figure: DottieFigure
    let screenFrame: CGRect
    /// On the white board: Cognito's muted colors, thinner lines, no shadows.
    let onPaper: Bool
    @State private var progress: CGFloat
    /// A fresh plain pen on the board that went grey once the next thing
    /// in its step started.
    @State private var hasTurnedGrey: Bool

    /// startsFinished: drawn whole at once, for the Save to notes picture.
    init(figure: DottieFigure, screenFrame: CGRect, onPaper: Bool, startsFinished: Bool = false) {
        self.figure = figure
        self.screenFrame = screenFrame
        self.onPaper = onPaper
        _progress = State(initialValue: startsFinished ? 1 : 0)
        _arrowHeadOpacity = State(initialValue: startsFinished ? 1 : 0)
        // The saved picture shows the finished drawing, all in its old greys.
        _hasTurnedGrey = State(initialValue: startsFinished)
    }

    private var paperColor: Color {
        let showsBlue = figure.showsFreshPen && !hasTurnedGrey
        return DottieInk.color(hex: showsBlue ? DottieInk.freshPaperHex : figure.ink.paperHex)
    }
    private var inkColor: Color { onPaper ? paperColor : figure.ink.color }
    private var inkStyle: AnyShapeStyle { onPaper ? AnyShapeStyle(paperColor) : figure.ink.strokeStyle }
    private var shownLineWidth: CGFloat { onPaper ? figure.lineWidth * DottieFigure.paperLineWidthScale : figure.lineWidth }
    private var shadowColor: Color { onPaper ? .clear : .black.opacity(0.4) }
    /// Arrowheads go on once the line reaches its end.
    @State private var arrowHeadOpacity: Double

    /// Clean rounded lettering, like the Cognito explainers the user
    /// picked over marker handwriting.
    private static func boardLettering(size: CGFloat) -> Font {
        .system(size: size, weight: .semibold, design: .rounded)
    }

    var body: some View {
        content
            .onAppear {
                let animation: Animation
                switch figure.shape {
                case .text: animation = .linear(duration: figure.drawDuration)
                case .board: animation = .easeOut(duration: 0.25)
                case .fill, .dot: animation = .easeOut(duration: figure.drawDuration)
                case .stroke: animation = .timingCurve(0.45, 0.05, 0.25, 1, duration: figure.drawDuration)
                }
                withAnimation(animation.delay(figure.delay)) {
                    progress = 1
                }
                withAnimation(.easeOut(duration: 0.15).delay(figure.delay + figure.drawDuration * 0.92)) {
                    arrowHeadOpacity = 1
                }
                if let freshPenSeconds = figure.freshPenSeconds {
                    withAnimation(.easeOut(duration: 0.4).delay(freshPenSeconds)) {
                        hasTurnedGrey = true
                    }
                }
            }
    }

    @ViewBuilder
    private var content: some View {
        switch figure.shape {
        case .board(let rect):
            let localBoard = localRect(rect)
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                // Solid white paper like Cognito's, so the page behind
                // doesn't show through the writing.
                .fill(Color.white)
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .stroke(DottieInk.color(hex: 0xE0E0E5), lineWidth: 1)
                )
                .shadow(color: .black.opacity(0.25), radius: 18, x: 0, y: 8)
                .frame(width: localBoard.width, height: localBoard.height)
                .position(x: localBoard.midX, y: localBoard.midY)
                // Slides in from the right as it appears (design step 7).
                .offset(x: (1 - progress) * 40)
                .opacity(Double(progress))

        case .fill(let points):
            Path { path in
                path.addLines(points.map(localPoint))
                path.closeSubpath()
            }
            .fill(inkColor.opacity(onPaper ? 0.25 : 0.2))
            .opacity(Double(progress))

        case .dot(let center, let radius):
            Circle()
                .fill(inkColor)
                .frame(width: radius * 2, height: radius * 2)
                .shadow(color: shadowColor, radius: 1.5, x: 0, y: 1)
                .scaleEffect(progress)
                .position(localPoint(center))

        case .text(let text, let origin, let fontSize):
            let localOrigin = localPoint(origin)
            Text(DottieInkText.attributedString(text, onPaper: onPaper))
                .font(Self.boardLettering(size: fontSize))
                .foregroundColor(inkColor)
                .fixedSize()
                .shadow(color: onPaper ? .clear : .black.opacity(0.55), radius: 1.5, x: 0, y: 1)
                .mask(
                    GeometryReader { proxy in
                        Rectangle().frame(width: proxy.size.width * progress, height: proxy.size.height)
                    }
                )
                .frame(width: 2400, alignment: .leading)
                .position(x: localOrigin.x + 1200, y: localOrigin.y)

        case .stroke(let points, let closed, let smooth, let dashed, let arrowAtStart, let arrowAtEnd):
            let localPoints = points.map(localPoint)
            ZStack {
                Self.strokePath(through: localPoints, closed: closed, smooth: smooth)
                    .trim(from: 0, to: progress)
                    .stroke(inkStyle, style: StrokeStyle(
                        lineWidth: shownLineWidth,
                        lineCap: .round,
                        lineJoin: .round,
                        dash: dashed ? [10, 8] : []
                    ))
                Self.arrowHeads(for: localPoints, atStart: arrowAtStart, atEnd: arrowAtEnd, size: 9 + shownLineWidth * 1.6)
                    .stroke(inkStyle, style: StrokeStyle(lineWidth: shownLineWidth, lineCap: .round, lineJoin: .round))
                    .opacity(arrowHeadOpacity)
            }
            .shadow(color: shadowColor, radius: 1.5, x: 0, y: 1)
        }
    }

    private func localPoint(_ globalPoint: CGPoint) -> CGPoint {
        CGPoint(x: globalPoint.x - screenFrame.minX, y: screenFrame.maxY - globalPoint.y)
    }

    private func localRect(_ globalRect: CGRect) -> CGRect {
        CGRect(x: globalRect.minX - screenFrame.minX, y: screenFrame.maxY - globalRect.maxY, width: globalRect.width, height: globalRect.height)
    }

    private static func strokePath(through points: [CGPoint], closed: Bool, smooth: Bool) -> Path {
        var path = Path()
        guard let firstPoint = points.first else { return path }
        guard smooth, points.count > 2 else {
            path.move(to: firstPoint)
            for point in points.dropFirst() { path.addLine(to: point) }
            if closed { path.closeSubpath() }
            return path
        }
        // Catmull-Rom, wrapping around for a closed curve.
        let loopPoints = closed ? points + [firstPoint] : points
        path.move(to: firstPoint)
        for index in 0..<(loopPoints.count - 1) {
            let previous = index > 0 ? loopPoints[index - 1] : (closed ? points[points.count - 1] : loopPoints[0])
            let current = loopPoints[index]
            let next = loopPoints[index + 1]
            let afterNext = index + 2 < loopPoints.count ? loopPoints[index + 2] : (closed ? loopPoints[1] : next)
            let control1 = CGPoint(x: current.x + (next.x - previous.x) / 6, y: current.y + (next.y - previous.y) / 6)
            let control2 = CGPoint(x: next.x - (afterNext.x - current.x) / 6, y: next.y - (afterNext.y - current.y) / 6)
            path.addCurve(to: next, control1: control1, control2: control2)
        }
        return path
    }

    private static func arrowHeads(for points: [CGPoint], atStart: Bool, atEnd: Bool, size: CGFloat) -> Path {
        var path = Path()
        func addHead(tip: CGPoint, from previous: CGPoint) {
            let direction = atan2(tip.y - previous.y, tip.x - previous.x)
            for wingAngle in [CGFloat.pi * 0.82, -CGFloat.pi * 0.82] {
                path.move(to: CGPoint(x: tip.x + size * cos(direction + wingAngle), y: tip.y + size * sin(direction + wingAngle)))
                path.addLine(to: tip)
            }
        }
        if atEnd, points.count >= 2 {
            addHead(tip: points[points.count - 1], from: points[points.count - 2])
        }
        if atStart, points.count >= 2 {
            addHead(tip: points[0], from: points[1])
        }
        return path
    }
}

/// Builds a hand-drawn-looking path for a mark. Deterministic per seed, so a
/// mark keeps its shape while it animates.
struct DottieSketchStroke {
    let shape: DottieScreenAction.DrawingShape
    let targetRect: CGRect
    private(set) var path = Path()
    /// The area the mark covers, a little larger than the target.
    private(set) var paddedRect: CGRect = .zero
    private(set) var arrowTail: CGPoint?
    private var random: SeededRandom

    /// Longer marks take a little longer to draw, like a real pen.
    var drawDuration: Double {
        switch shape {
        case .circle: return 0.55
        case .box, .highlight: return 0.6
        case .underline: return 0.35
        case .arrow: return 0.5
        }
    }

    init(shape: DottieScreenAction.DrawingShape, targetRect: CGRect, seed: Int) {
        self.shape = shape
        self.targetRect = targetRect.standardized
        self.random = SeededRandom(seed: UInt64(bitPattern: Int64(seed)))
        switch shape {
        case .circle: buildCircle()
        case .box, .highlight: buildBox()
        case .underline: buildUnderline()
        case .arrow: buildArrow()
        }
    }

    /// A loose ellipse just past the target's edges: starts up and to the
    /// right, goes around once with a slight wobble, and overshoots. Sized
    /// so it clears the target's corners, with the wobble and the overshoot
    /// only ever outward; a tilt that would still cut a corner is dropped.
    private mutating func buildCircle() {
        let radii = DottieMarkFit.enclosingEllipseRadii(around: targetRect, margin: 5)
        let center = CGPoint(x: targetRect.midX, y: targetRect.midY)
        paddedRect = CGRect(x: center.x - radii.width, y: center.y - radii.height, width: radii.width * 2, height: radii.height * 2)

        let tilt = CGFloat(random.next(in: -0.06...0.06))
        let startAngle = -CGFloat.pi * 0.32 + CGFloat(random.next(in: -0.15...0.15))
        let sweep = CGFloat.pi * 2 + CGFloat(random.next(in: 0.28...0.45))
        let wobblePhase = CGFloat(random.next(in: 0...(2 * Double.pi)))
        let wobbleAmount = CGFloat(random.next(in: 0.025...0.045))
        // The end swings slightly outside the start, so the overlap reads
        // as one quick loop rather than a closed ring.
        let endGrowth = CGFloat(random.next(in: 0.04...0.07))

        func ringPoints(tilt ringTilt: CGFloat) -> [CGPoint] {
            let pointCount = 72
            return (0...pointCount).map { index in
                let progress = CGFloat(index) / CGFloat(pointCount)
                let angle = startAngle + sweep * progress
                let wave = sin(2 * angle + wobblePhase) + 0.5 * sin(3 * angle - wobblePhase)
                let wobble = 1 + wobbleAmount * (0.5 + 0.5 * wave / 1.5)
                let growth = 1 + endGrowth * max(0, (progress - 0.82) / 0.18)
                let x = cos(angle) * radii.width * wobble * growth
                let y = sin(angle) * radii.height * wobble * growth
                return CGPoint(
                    x: center.x + x * cos(ringTilt) - y * sin(ringTilt),
                    y: center.y + x * sin(ringTilt) + y * cos(ringTilt)
                )
            }
        }
        var points = ringPoints(tilt: tilt)
        if !DottieMarkFit.ringEncloses(points, target: targetRect, margin: 2) {
            points = ringPoints(tilt: 0)
        }
        path = Self.smoothPath(through: points)
    }

    /// Four slightly bowed strokes drawn in one go, closing a touch past the
    /// first corner like a quick marker box.
    private mutating func buildBox() {
        let padding: CGFloat = shape == .highlight ? 6 : 7
        let box = targetRect.insetBy(dx: -padding, dy: -padding)
        paddedRect = box
        let corners = [
            CGPoint(x: box.minX, y: box.minY),
            CGPoint(x: box.maxX, y: box.minY),
            CGPoint(x: box.maxX, y: box.maxY),
            CGPoint(x: box.minX, y: box.maxY)
        ]
        var points: [CGPoint] = []
        for sideIndex in 0..<4 {
            let start = corners[sideIndex]
            let end = corners[(sideIndex + 1) % 4]
            let sideLength = max(hypot(end.x - start.x, end.y - start.y), 1)
            let bow = CGFloat(random.next(in: -1...1)) * min(4, sideLength * 0.02)
            let normal = CGPoint(x: -(end.y - start.y) / sideLength, y: (end.x - start.x) / sideLength)
            let stepCount = 12
            for step in 0...stepCount where !(sideIndex > 0 && step == 0) {
                let t = CGFloat(step) / CGFloat(stepCount)
                let bend = sin(t * .pi) * bow
                let jitterX = CGFloat(random.next(in: -0.6...0.6))
                let jitterY = CGFloat(random.next(in: -0.6...0.6))
                points.append(CGPoint(
                    x: start.x + (end.x - start.x) * t + normal.x * bend + jitterX,
                    y: start.y + (end.y - start.y) * t + normal.y * bend + jitterY
                ))
            }
        }
        if points.count > 1 {
            let first = points[0]
            let second = points[1]
            points.append(CGPoint(x: first.x + (second.x - first.x) * 0.9, y: first.y + (second.y - first.y) * 0.9 + 1.5))
        }
        path = Self.smoothPath(through: points)
    }

    /// A slightly rising, slightly curved line under the target.
    private mutating func buildUnderline() {
        let lineY = targetRect.maxY + 5
        let start = CGPoint(x: targetRect.minX - 3, y: lineY + CGFloat(random.next(in: 0...2)))
        let end = CGPoint(x: targetRect.maxX + 5, y: lineY - CGFloat(random.next(in: 1...3)))
        paddedRect = CGRect(x: start.x, y: targetRect.minY, width: end.x - start.x, height: targetRect.height + 9)
        var points: [CGPoint] = []
        let stepCount = 20
        for step in 0...stepCount {
            let t = CGFloat(step) / CGFloat(stepCount)
            points.append(CGPoint(
                x: start.x + (end.x - start.x) * t,
                y: start.y + (end.y - start.y) * t + sin(t * .pi) * 2.5
            ))
        }
        path = Self.smoothPath(through: points)
    }

    /// A curved arrow coming in from up and to the side, stopping just short
    /// of the target, with a two-stroke head.
    private mutating func buildArrow() {
        paddedRect = targetRect
        let comesFromLeft = targetRect.minX > 170
        let tip = CGPoint(
            x: comesFromLeft ? targetRect.minX - 6 : targetRect.maxX + 6,
            y: targetRect.midY - min(6, targetRect.height * 0.2)
        )
        let tail = CGPoint(x: tip.x + (comesFromLeft ? -110 : 110), y: tip.y - 70)
        arrowTail = tail
        let control = CGPoint(x: tail.x + (tip.x - tail.x) * 0.15, y: tip.y - 8)

        var arrowPath = Path()
        arrowPath.move(to: tail)
        arrowPath.addQuadCurve(to: tip, control: control)
        // The head follows the shaft's final direction.
        let direction = atan2(tip.y - control.y, tip.x - control.x)
        for wingAngle in [CGFloat.pi * 0.8, -CGFloat.pi * 0.78] {
            arrowPath.move(to: CGPoint(x: tip.x + 15 * cos(direction + wingAngle), y: tip.y + 15 * sin(direction + wingAngle)))
            arrowPath.addLine(to: tip)
        }
        path = arrowPath
    }

    /// Catmull-Rom through the points, so the stroke is smooth but keeps
    /// its wobble.
    private static func smoothPath(through points: [CGPoint]) -> Path {
        var smoothedPath = Path()
        guard points.count > 1 else { return smoothedPath }
        smoothedPath.move(to: points[0])
        for index in 0..<(points.count - 1) {
            let previous = points[max(index - 1, 0)]
            let current = points[index]
            let next = points[index + 1]
            let afterNext = points[min(index + 2, points.count - 1)]
            let control1 = CGPoint(x: current.x + (next.x - previous.x) / 6, y: current.y + (next.y - previous.y) / 6)
            let control2 = CGPoint(x: next.x - (afterNext.x - current.x) / 6, y: next.y - (afterNext.y - current.y) / 6)
            smoothedPath.addCurve(to: next, control1: control1, control2: control2)
        }
        return smoothedPath
    }
}

/// Small deterministic random numbers (SplitMix64).
private struct SeededRandom {
    private var state: UInt64

    init(seed: UInt64) {
        state = seed == 0 ? 0x9E37_79B9_7F4A_7C15 : seed
    }

    mutating func next(in range: ClosedRange<Double>) -> Double {
        state &+= 0x9E37_79B9_7F4A_7C15
        var mixed = state
        mixed = (mixed ^ (mixed >> 30)) &* 0xBF58_476D_1CE4_E5B9
        mixed = (mixed ^ (mixed >> 27)) &* 0x94D0_49BB_1331_11EB
        mixed ^= mixed >> 31
        let unit = Double(mixed >> 11) / Double(UInt64(1) << 53)
        return range.lowerBound + (range.upperBound - range.lowerBound) * unit
    }
}

/// The board's bar (design step 7): drag the arrows to move the board,
/// Save to notes to keep the drawing on the notes board, × to close it.
/// Drag distances are in AppKit's direction (up is positive), measured
/// from the screen so the bar moving under the pointer doesn't skew them.
private struct DottieBoardHandleView: View {
    let onDragEnded: (CGSize) -> Void
    let onDragChanged: (CGSize) -> Void
    /// true when the drawing was saved.
    let onSaveToNotes: () -> Bool
    let onClose: () -> Void
    @State private var dragStartMouseLocation: CGPoint?
    @State private var wasJustSaved = false
    @State private var isSaveHovered = false

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: "arrow.up.and.down.and.arrow.left.and.right")
                .font(.system(size: 11, weight: .semibold))
                .foregroundColor(DottieInk.color(hex: 0x6E6E73))
                .frame(width: 28, height: 28)
                .contentShape(Rectangle())
                .help("Drag to move the board")
                .gesture(
                    DragGesture(minimumDistance: 1, coordinateSpace: .global)
                        .onChanged { _ in
                            let mouseLocation = NSEvent.mouseLocation
                            let startLocation = dragStartMouseLocation ?? mouseLocation
                            if dragStartMouseLocation == nil { dragStartMouseLocation = mouseLocation }
                            onDragChanged(CGSize(width: mouseLocation.x - startLocation.x, height: mouseLocation.y - startLocation.y))
                        }
                        .onEnded { _ in
                            let mouseLocation = NSEvent.mouseLocation
                            let startLocation = dragStartMouseLocation ?? mouseLocation
                            dragStartMouseLocation = nil
                            onDragEnded(CGSize(width: mouseLocation.x - startLocation.x, height: mouseLocation.y - startLocation.y))
                        }
                )
                .pointerCursor()
            Button {
                guard onSaveToNotes() else { return }
                wasJustSaved = true
                Task { @MainActor in
                    try? await Task.sleep(nanoseconds: 1_800_000_000)
                    wasJustSaved = false
                }
            } label: {
                Label(wasJustSaved ? "Saved" : "Save to notes", systemImage: wasJustSaved ? "checkmark" : "note.text")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(DottieInk.color(hex: 0x1D1D1F))
                    .padding(.horizontal, 10)
                    .frame(height: 24)
                    .background(
                        RoundedRectangle(cornerRadius: DSRadius.small, style: .continuous)
                            .fill(DottieInk.color(hex: isSaveHovered ? 0xE8E8ED : 0xF2F2F5))
                    )
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .onHover { isSaveHovered = $0 }
            .help("Keep this drawing on the notes board")
            .pointerCursor()
            Button(action: onClose) {
                Image(systemName: "xmark")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundColor(DottieInk.color(hex: 0x6E6E73))
                    .frame(width: 28, height: 28)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Close the board")
            .pointerCursor()
        }
        .padding(.horizontal, 2)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Capsule().fill(Color.white))
        .overlay(Capsule().stroke(DottieInk.color(hex: 0xE0E0E5), lineWidth: 1))
    }
}
