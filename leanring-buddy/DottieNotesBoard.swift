//
//  DottieNotesBoard.swift
//  leanring-buddy
//
//  Dottie's notes board (write_notes): a notebook window beside the
//  screen (dark or white paper, picked in its More menu; design step 7) where she writes worked math and study notes as she explains:
//  headings, subheadings, paragraphs, bullet and numbered lists, equations
//  in real math symbols, parts of the text in other colors or highlighted,
//  and pictures (a screenshot of the screen, a part of it, or a picture
//  from the web).
//
//  It lays itself out like a person writing: the next step of the same
//  working goes to the right on the same line ("place": "right"), and a
//  new problem or section goes down. Equations never break onto a new
//  line; a line wider than the window scrolls sideways. The user can
//  scroll both ways, and every new block scrolls into view.
//
//  The notes are also saved as Markdown in Application Support/Dottie/Notes
//  so they can be read again later.
//

import AppKit
import Combine
import SwiftUI

struct DottieNoteBlock: Identifiable {
    enum Kind: String, CaseIterable {
        case heading, subheading, paragraph, bullet, numbered, equation, code, picture, divider
    }

    let id = UUID()
    let kind: Kind
    /// Pretty math with color markings (DottieInkText); for code, the
    /// exact text, new lines included.
    let text: String
    let ink: DottieInk
    /// 0 for a top-level bullet, 1 or 2 for one under it.
    let indentLevel: Int
    /// For numbered blocks, worked out when added.
    var number: Int?
    let picture: NSImage?
}

struct DottieNoteRow: Identifiable {
    let id = UUID()
    var blocks: [DottieNoteBlock]
}

@MainActor
final class DottieNotesBoard: ObservableObject {
    static let shared = DottieNotesBoard()

    @Published private(set) var title = "Notes"
    @Published private(set) var rows: [DottieNoteRow] = []
    /// The block to scroll to once it's on the board.
    @Published private(set) var newestBlockID: UUID?
    /// Dark or white paper (DottieNotesPagePlan); Wasee hasn't picked one.
    @Published private(set) var pageStyle = DottieNotesPagePlan.pageStyle()
    /// Blocks are still going onto the page.
    @Published private(set) var isWriting = false
    /// The page has been saved as Markdown at least once.
    @Published private(set) var hasSavedFile = false

    private var notesPanel: NSPanel?
    private var notesFileURL: URL?
    private var writingTask: Task<Void, Never>?
    /// The kinds and texts of the last write_notes call, so a repeated
    /// call doesn't write the same notes twice.
    var lastWrittenBatchSignature: [String] = []

    /// Seconds between blocks of one batch, so they appear the way a
    /// person writes them, one after another.
    private static let secondsBetweenBlocks: Double = 0.55

    var isShowing: Bool { notesPanel?.isVisible == true }
    /// Folded down to its title bar; writing goes on underneath.
    @Published private(set) var isMinimized = false
    /// The window's height before it was folded, to unfold to.
    private var heightBeforeMinimizing: CGFloat?
    /// Height of the board folded down: the header alone.
    static let minimizedHeight: CGFloat = 44

    /// Where Dottie can put the board when asked to move it.
    enum Position: String, CaseIterable {
        case left, right, center, top_left, top_right, bottom_left, bottom_right
    }

    /// The window's frame at `position` on a screen, at its current size,
    /// kept on the screen.
    static func frame(of currentFrame: CGRect, movedTo position: Position, on visibleFrame: CGRect) -> CGRect {
        let margin: CGFloat = 20
        let width = min(currentFrame.width, visibleFrame.width - margin * 2)
        let height = min(currentFrame.height, visibleFrame.height - margin * 2)
        let leftX = visibleFrame.minX + margin
        let rightX = visibleFrame.maxX - width - margin
        let bottomY = visibleFrame.minY + margin
        let topY = visibleFrame.maxY - height - margin
        let middleX = visibleFrame.midX - width / 2
        let middleY = visibleFrame.midY - height / 2
        let origin: CGPoint
        switch position {
        case .left: origin = CGPoint(x: leftX, y: middleY)
        case .right: origin = CGPoint(x: rightX, y: middleY)
        case .center: origin = CGPoint(x: middleX, y: middleY)
        case .top_left: origin = CGPoint(x: leftX, y: topY)
        case .top_right: origin = CGPoint(x: rightX, y: topY)
        case .bottom_left: origin = CGPoint(x: leftX, y: bottomY)
        case .bottom_right: origin = CGPoint(x: rightX, y: bottomY)
        }
        return CGRect(origin: origin, size: CGSize(width: width, height: height))
    }

    /// The frame folded down to its header (or unfolded back to
    /// `fullHeight`), keeping the top edge where it is.
    static func frame(of currentFrame: CGRect, foldedTo height: CGFloat) -> CGRect {
        CGRect(x: currentFrame.minX, y: currentFrame.maxY - height, width: currentFrame.width, height: height)
    }

    // MARK: - Writing

    struct PlacedBlock {
        let block: DottieNoteBlock
        let goesRight: Bool
    }

    /// Writes the blocks one after another. Headings, subheadings and
    /// dividers always start a new line.
    func write(_ placedBlocks: [PlacedBlock]) {
        show()
        isWriting = true
        let earlierWritingTask = writingTask
        writingTask = Task { [weak self] in
            await earlierWritingTask?.value
            for placedBlock in placedBlocks {
                guard let self, !Task.isCancelled else { return }
                self.append(placedBlock)
                try? await Task.sleep(nanoseconds: UInt64(Self.secondsBetweenBlocks * 1_000_000_000))
            }
            guard let self, !Task.isCancelled else { return }
            self.saveMarkdown()
            self.isWriting = false
        }
    }

    private func append(_ placedBlock: PlacedBlock) {
        var block = placedBlock.block
        if block.kind == .numbered {
            let previousBlock = rows.last?.blocks.last
            if let previousBlock, previousBlock.kind == .numbered, previousBlock.indentLevel == block.indentLevel {
                block.number = (previousBlock.number ?? 0) + 1
            } else {
                block.number = 1
            }
        }
        let alwaysStartsNewLine = [.heading, .subheading, .divider].contains(block.kind)
        if placedBlock.goesRight, !alwaysStartsNewLine, !rows.isEmpty {
            rows[rows.count - 1].blocks.append(block)
        } else {
            rows.append(DottieNoteRow(blocks: [block]))
        }
        newestBlockID = block.id
    }

    /// A fresh page. Its title names the saved file.
    func startNewPage(title newTitle: String?) {
        writingTask?.cancel()
        writingTask = nil
        isWriting = false
        rows.removeAll()
        newestBlockID = nil
        lastWrittenBatchSignature = []
        title = newTitle?.isEmpty == false ? newTitle! : "Notes"
        notesFileURL = nil
        hasSavedFile = false
    }

    /// White or dark paper, from the board's More menu. Kept for next time.
    func setPageStyle(_ newPageStyle: DottieNotesPagePlan.PageStyle) {
        DottieNotesPagePlan.choosePageStyle(newPageStyle)
        pageStyle = newPageStyle
        applyPageStyle(to: notesPanel)
    }

    private func applyPageStyle(to panel: NSPanel?) {
        guard let panel else { return }
        panel.appearance = NSAppearance(named: pageStyle.isDark ? .darkAqua : .aqua)
        panel.backgroundColor = NSColor(DottieInk.color(hex: pageStyle.backgroundHex))
    }

    // MARK: - The window

    func show() {
        if let notesPanel {
            notesPanel.orderFrontRegardless()
            return
        }
        isMinimized = false
        heightBeforeMinimizing = nil
        let screenFrame = (NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main)?.visibleFrame
            ?? CGRect(x: 0, y: 0, width: 1440, height: 900)
        let panelWidth = min(640, screenFrame.width * 0.45)
        let panelHeight = screenFrame.height * 0.86
        let panelFrame = CGRect(
            x: screenFrame.maxX - panelWidth - 20,
            y: screenFrame.midY - panelHeight / 2,
            width: panelWidth,
            height: panelHeight
        )
        // Non-activating, so opening it never takes the keyboard away from
        // the app the user is in; it still scrolls and takes clicks.
        let panel = NSPanel(
            contentRect: panelFrame,
            styleMask: [.titled, .closable, .resizable, .nonactivatingPanel, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        panel.titleVisibility = .hidden
        panel.titlebarAppearsTransparent = true
        // Moved by its header only (DottieWindowDragArea): dragging over the
        // notes selects text, so the user can copy any part of them.
        panel.isMovableByWindowBackground = false
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        applyPageStyle(to: panel)
        panel.contentView = NSHostingView(rootView: DottieNotesBoardView(notesBoard: self))
        panel.orderFrontRegardless()
        notesPanel = panel
    }

    func close() {
        notesPanel?.orderOut(nil)
    }

    /// Folds the board down to its header, out of the way.
    func minimize() {
        guard let notesPanel, !isMinimized else { return }
        heightBeforeMinimizing = notesPanel.frame.height
        notesPanel.minSize = CGSize(width: 360, height: Self.minimizedHeight)
        isMinimized = true
        notesPanel.setFrame(Self.frame(of: notesPanel.frame, foldedTo: Self.minimizedHeight), display: true, animate: true)
    }

    /// Unfolds a minimized board.
    func restore() {
        guard let notesPanel else { return }
        notesPanel.orderFrontRegardless()
        guard isMinimized else { return }
        isMinimized = false
        let fullHeight = heightBeforeMinimizing ?? 600
        notesPanel.setFrame(Self.frame(of: notesPanel.frame, foldedTo: fullHeight), display: true, animate: true)
        notesPanel.minSize = CGSize(width: 360, height: 300)
    }

    /// Moves the board to a side or corner of its screen.
    func move(to position: Position) {
        show()
        guard let notesPanel else { return }
        let visibleFrame = (notesPanel.screen ?? NSScreen.main)?.visibleFrame ?? notesPanel.frame
        notesPanel.setFrame(Self.frame(of: notesPanel.frame, movedTo: position, on: visibleFrame), display: true, animate: true)
    }

    // MARK: - Saving

    static var notesFolderURL: URL {
        let applicationSupportURL = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return applicationSupportURL.appendingPathComponent("Dottie/Notes", isDirectory: true)
    }

    /// The page as Markdown, colors and highlights left out.
    var markdown: String {
        var lines = ["# \(title)", ""]
        for row in rows {
            let rowTexts = row.blocks.map { block -> String in
                let plainText = DottieInkText.plainText(block.text)
                let indent = String(repeating: "  ", count: block.indentLevel)
                switch block.kind {
                case .heading: return "## \(plainText)"
                case .subheading: return "### \(plainText)"
                case .paragraph: return plainText
                case .bullet: return "\(indent)- \(plainText)"
                case .numbered: return "\(indent)\(block.number ?? 1). \(plainText)"
                case .equation: return "    \(plainText)"
                case .code: return "```\n\(block.text)\n```"
                case .picture: return "[picture\(plainText.isEmpty ? "" : ": \(plainText)")]"
                case .divider: return "---"
                }
            }
            // Blocks written side by side stay on one line.
            lines.append(rowTexts.joined(separator: "    "))
            lines.append("")
        }
        return lines.joined(separator: "\n")
    }

    private func saveMarkdown() {
        guard !rows.isEmpty else { return }
        if notesFileURL == nil {
            let dateFormatter = DateFormatter()
            dateFormatter.dateFormat = "yyyy-MM-dd HH.mm"
            let safeTitle = title.components(separatedBy: CharacterSet(charactersIn: "/:\\")).joined(separator: "-")
            notesFileURL = Self.notesFolderURL.appendingPathComponent("\(dateFormatter.string(from: Date())) \(safeTitle).md")
        }
        guard let notesFileURL else { return }
        try? FileManager.default.createDirectory(at: Self.notesFolderURL, withIntermediateDirectories: true)
        DottieFileSaver.save(text: markdown, to: notesFileURL)
        hasSavedFile = true
    }

    func revealSavedNotes() {
        if let notesFileURL, FileManager.default.fileExists(atPath: notesFileURL.path) {
            NSWorkspace.shared.activateFileViewerSelecting([notesFileURL])
        } else {
            try? FileManager.default.createDirectory(at: Self.notesFolderURL, withIntermediateDirectories: true)
            NSWorkspace.shared.open(Self.notesFolderURL)
        }
    }
}

// MARK: - Views

private struct DottieNotesBoardView: View {
    @ObservedObject var notesBoard: DottieNotesBoard

    private var pageStyle: DottieNotesPagePlan.PageStyle { notesBoard.pageStyle }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            if !notesBoard.isMinimized {
                Rectangle()
                    .fill(DottieInk.color(hex: pageStyle.hairlineHex))
                    .frame(height: 1)
                notesScroll
            }
        }
        .frame(minWidth: 360, minHeight: DottieNotesBoard.minimizedHeight, alignment: .topLeading)
        .background(DottieInk.color(hex: pageStyle.backgroundHex))
        .environment(\.colorScheme, pageStyle.isDark ? .dark : .light)
    }

    private var notesScroll: some View {
        ScrollViewReader { scrollProxy in
            // Both ways: equations never wrap, so a long line of
            // working scrolls sideways instead of running off the edge.
            ScrollView([.vertical, .horizontal]) {
                VStack(alignment: .leading, spacing: 16) {
                    ForEach(notesBoard.rows) { row in
                        HStack(alignment: .firstTextBaseline, spacing: 36) {
                            ForEach(row.blocks) { block in
                                DottieNoteBlockView(block: block, pageStyle: pageStyle)
                                    .id(block.id)
                            }
                        }
                    }
                }
                // The design's page: a 64 pt left margin, 36 pt down.
                .padding(.leading, 64)
                .padding(.trailing, 40)
                .padding(.vertical, 36)
                .frame(minWidth: 0, alignment: .topLeading)
            }
            .onChange(of: notesBoard.newestBlockID) { _, newestBlockID in
                guard let newestBlockID else { return }
                withAnimation(.easeOut(duration: 0.35)) {
                    scrollProxy.scrollTo(newestBlockID, anchor: .bottomTrailing)
                }
            }
        }
    }

    /// The title bar (96-notes-board.js): the page's title in the middle,
    /// the saved status, Share and More on the right.
    private var header: some View {
        ZStack {
            Text(notesBoard.title)
                .dottieTextStyle(.bodyEmphasised)
                .foregroundColor(DottieInk.color(hex: pageStyle.primaryTextHex))
                .lineLimit(1)
                .padding(.horizontal, 150)
            HStack(spacing: 8) {
                Spacer()
                if let savedStatusText = DottieNotesPagePlan.savedStatusText(hasSavedFile: notesBoard.hasSavedFile, isWriting: notesBoard.isWriting) {
                    HStack(spacing: 4) {
                        Image(systemName: notesBoard.isWriting ? "pencil" : "checkmark")
                            .font(.system(size: 10, weight: .semibold))
                        Text(savedStatusText)
                            .dottieTextStyle(.caption)
                    }
                    .foregroundColor(DottieInk.color(hex: pageStyle.tertiaryTextHex))
                    .fixedSize()
                }
                ShareLink(item: notesBoard.markdown) {
                    headerIcon(systemImageName: "square.and.arrow.up")
                }
                .buttonStyle(.plain)
                .help("Share the notes")
                .pointerCursor()
                headerButton(systemImageName: notesBoard.isMinimized ? "chevron.down" : "minus",
                             helpText: notesBoard.isMinimized ? "Show the notes" : "Minimize the notes") {
                    if notesBoard.isMinimized { notesBoard.restore() } else { notesBoard.minimize() }
                }
                moreMenu
            }
        }
        // Room for the window's traffic lights on the left.
        .padding(.leading, 78)
        .padding(.trailing, 12)
        .frame(height: DottieNotesBoard.minimizedHeight)
        // The header is the handle that moves the window.
        .background(DottieWindowDragArea())
    }

    private var moreMenu: some View {
        Menu {
            Picker("Page", selection: Binding(get: { notesBoard.pageStyle }, set: { notesBoard.setPageStyle($0) })) {
                ForEach(DottieNotesPagePlan.PageStyle.allCases, id: \.self) { pageStyle in
                    Text(pageStyle.title).tag(pageStyle)
                }
            }
            .pickerStyle(.inline)
            Divider()
            Button("Copy the notes") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(notesBoard.markdown, forType: .string)
            }
            Button("Show saved notes") { notesBoard.revealSavedNotes() }
            Divider()
            Button("Clear the page") { notesBoard.startNewPage(title: nil) }
        } label: {
            headerIcon(systemImageName: "ellipsis")
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("More")
        .pointerCursor()
    }

    private func headerIcon(systemImageName: String) -> some View {
        Image(systemName: systemImageName)
            .font(.system(size: 13, weight: .medium))
            .foregroundColor(DottieInk.color(hex: pageStyle.secondaryTextHex))
            .frame(width: 28, height: 28)
            .contentShape(Rectangle())
    }

    private func headerButton(systemImageName: String, helpText: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            headerIcon(systemImageName: systemImageName)
        }
        .buttonStyle(.plain)
        .help(helpText)
        .pointerCursor()
    }
}

/// One block, written in left to right like a pen.
private struct DottieNoteBlockView: View {
    let block: DottieNoteBlock
    let pageStyle: DottieNotesPagePlan.PageStyle
    @State private var writingProgress: CGFloat = 0

    /// Paragraphs and list items wrap at the design's 600 pt page width;
    /// equations never do.
    private static let wrappingWidth: CGFloat = 600

    /// Equations in a handwritten face, the rest in the system font
    /// (the brief: SF Pro everywhere, handwritten-looking math).
    private static func handwriting(size: CGFloat) -> Font {
        NSFont(name: "Noteworthy-Bold", size: size) != nil
            ? .custom("Noteworthy-Bold", size: size)
            : .system(size: size, weight: .semibold, design: .rounded)
    }

    /// The plain pens follow the page; a color keeps its meaning, muted on
    /// white paper the way the drawings are.
    private var inkColor: Color {
        switch block.ink {
        case .white: return DottieInk.color(hex: pageStyle.primaryTextHex)
        case .grey: return DottieInk.color(hex: pageStyle.secondaryTextHex)
        default: return pageStyle.isDark ? block.ink.color : block.ink.color(onPaper: true)
        }
    }

    var body: some View {
        content
            .contextMenu {
                if block.kind != .picture && block.kind != .divider {
                    Button("Copy") {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(
                            block.kind == .code ? block.text : DottieInkText.plainText(block.text), forType: .string)
                    }
                }
            }
            .mask(
                GeometryReader { proxy in
                    Rectangle().frame(width: proxy.size.width * writingProgress, height: proxy.size.height)
                }
            )
            .onAppear {
                let plainLength = DottieInkText.plainText(block.text).count
                let writingSeconds = block.kind == .picture ? 0.5 : min(max(Double(plainLength) * 0.035, 0.3), 1.8)
                withAnimation(.linear(duration: writingSeconds)) {
                    writingProgress = 1
                }
            }
    }

    @ViewBuilder
    private var content: some View {
        let indent = CGFloat(block.indentLevel) * 24
        switch block.kind {
        case .heading:
            writtenText(font: .system(size: 26, weight: .bold))
                .padding(.top, 10)
                .frame(maxWidth: Self.wrappingWidth, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
        case .subheading:
            writtenText(font: .system(size: 19, weight: .semibold))
                .padding(.top, 4)
                .frame(maxWidth: Self.wrappingWidth, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
        case .paragraph:
            writtenText(font: .system(size: 15))
                .lineSpacing(3)
                .frame(maxWidth: Self.wrappingWidth, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
        case .bullet, .numbered:
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(block.kind == .numbered ? "\(block.number ?? 1)." : (block.indentLevel == 0 ? "\u{2022}" : "\u{25E6}"))
                    .font(.system(size: 15))
                    .foregroundColor(DottieInk.color(hex: pageStyle.secondaryTextHex))
                writtenText(font: .system(size: 15))
                    .frame(maxWidth: Self.wrappingWidth - indent, alignment: .leading)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.leading, indent)
        case .equation:
            // One line, never broken: a long one scrolls sideways.
            writtenText(font: Self.handwriting(size: 30))
                .fixedSize()
                .padding(.leading, indent)
        case .code:
            DottieNotesCodeBlockView(code: block.text)
                .padding(.leading, indent)
        case .picture:
            VStack(alignment: .leading, spacing: 8) {
                if let picture = block.picture {
                    Image(nsImage: picture)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(maxWidth: Self.wrappingWidth, maxHeight: 340, alignment: .leading)
                        .clipShape(RoundedRectangle(cornerRadius: DSRadius.medium, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: DSRadius.medium, style: .continuous)
                            .stroke(DottieInk.color(hex: pageStyle.hairlineHex), lineWidth: 1))
                }
                if !block.text.isEmpty {
                    Text(DottieInkText.attributedString(block.text, onPaper: !pageStyle.isDark))
                        .dottieTextStyle(.caption)
                        .foregroundColor(DottieInk.color(hex: pageStyle.tertiaryTextHex))
                        .textSelection(.enabled)
                        .frame(maxWidth: Self.wrappingWidth, alignment: .leading)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        case .divider:
            Rectangle()
                .fill(DottieInk.color(hex: pageStyle.hairlineHex))
                .frame(width: Self.wrappingWidth, height: 1)
                .padding(.vertical, 6)
        }
    }

    private func writtenText(font: Font) -> some View {
        Text(DottieInkText.attributedString(block.text, onPaper: !pageStyle.isDark))
            .font(font)
            .foregroundColor(inkColor)
            .textSelection(.enabled)
    }
}

// MARK: - Voice tool

@MainActor
enum DottieNotesTools: DottieToolModule {
    static let functionName = "write_notes"

    static var tools: [DottieTool] {
        [
            DottieTool(
                name: functionName,
                description: "Write notes on Dottie's notes board, a dark notebook window beside the screen, while you explain: worked math and science, study notes, summaries, step-by-step solutions. Use it on your own whenever an explanation has working, formulas or several points worth keeping, and for any ask to take or write notes. blocks are written in order, like a person writing: heading for a topic, subheading for a part, paragraph for a sentence or two, bullet and numbered for lists (indent 1 or 2 for points under a point), equation for one line of math, code for any code, terminal command or file contents (one block per snippet, new lines kept, written exactly with a Copy button; always use it when the user asks for commands or code), picture for a screenshot or a picture from the web, divider between sections. Write math and science in real symbols, never in words: \"p = ¹⁄₁₆x⁴\", \"(¹⁄₁₆x⁴)^½ = ¼x²\", \"3 × 4 ÷ 2\", \"a² + b² = c²\", \"√x\", \"∫ x² dx\", \"Δv/Δt\", \"x ≤ 3\", \"π r²\", \"θ = 30°\", \"H₂O\", \"CO₂ + H₂O ⇌ H₂CO₃\", \"SO₄²⁻\", \"F = ma\", \"9.8 m/s²\"; x^2, *, sqrt, ->, <=>, H2O typed plainly are turned into symbols too. Color part of a line to highlight it: {red:key term}, {blue:…}, {green:…}, {yellow:…}, {highlight:…} for a marker wash, **bold**. Write for someone who doesn't think in symbols: state the rule first as a short line with {highlight:…} (\"Dividing powers: subtract the powers\"); then one small change per equation, each followed with place right by a short plain-words reason in a color (\"{blue:minus a minus is a plus}\"); give the parts that belong together the same color (the 3 and the −3 both {red:…}); when a shortcut way of seeing it helps, add it as a paragraph (\"x⁻³ on the bottom is the same as x³ on top\"); end with the answer alone as {highlight:…}. Never * or ^ in what you write. Numbers: digits in math, measurements, money, times, dates, scores and anything 10 or more (3x⁶, 5 cm, $12, 9:30, 42); words for small everyday counts in a sentence (\"two ways to do this\", \"the first step\"); if the user asks for one style, use that from then on. place right keeps going on the same line: the next step of the same working, its reason, or a second equation beside it; down (the default) starts a new line, for a new problem, point or section. Equations never wrap; the board scrolls both ways. Each call adds to the page; new_page true starts a clean page with that title. After calling, say only a few words; say the explanation itself, don't read the notes out word for word.",
                parameters: [
                    "type": "OBJECT",
                    "properties": [
                        "blocks": [
                            "type": "ARRAY",
                            "items": [
                                "type": "OBJECT",
                                "properties": [
                                    "kind": ["type": "STRING", "enum": DottieNoteBlock.Kind.allCases.map(\.rawValue)],
                                    "text": ["type": "STRING", "description": "The words or math, with {color:…} or **bold** where something should stand out. For a picture, its caption."],
                                    "place": ["type": "STRING", "enum": ["right", "down"], "description": "right: same line, after the last block (the next step of the same working). down: a new line. Default down."],
                                    "indent": ["type": "INTEGER", "description": "bullet or numbered under another point: 1 or 2. Default 0."],
                                    "color": ["type": "STRING", "enum": DottieInk.allCases.map(\.rawValue), "description": "The whole block's pen color. Default white, gold for headings."],
                                    "picture": ["type": "STRING", "description": "picture only: \"screen\" for a screenshot of the screen, \"screen: <what to cut out, described>\" for just one part of it (like \"screen: the graph in the middle of the video\"), or a web address of a picture or of a page with a picture."]
                                ],
                                "required": ["kind"]
                            ]
                        ],
                        "new_page": ["type": "BOOLEAN", "description": "Start a clean page first. Use for a new topic; leave it out to keep adding."],
                        "title": ["type": "STRING", "description": "With new_page: the page's title, like \"Indices: fractional powers\"."],
                        "action": ["type": "STRING", "enum": ["write", "show", "close", "clear", "move", "minimize", "restore"], "description": "write (default) adds the blocks; show brings the board back; close hides it; clear empties the page; move puts the board at position (when the user asks to move it or it covers what they need); minimize folds it down to its title bar; restore unfolds it."],
                        "position": ["type": "STRING", "enum": DottieNotesBoard.Position.allCases.map(\.rawValue), "description": "With move: where the board goes on the screen."]
                    ]
                ],
                audiences: [.voice]
            ) { arguments in
                await perform(arguments)
            }
        ]
    }

    /// What a block is written as. Code is written exactly: made pretty,
    /// from_pretrained became fromₚretrained and **inputs became × ×inputs,
    /// so text blocks that hold code become code blocks.
    static func writtenBlock(kind: DottieNoteBlock.Kind, rawText: String) -> (kind: DottieNoteBlock.Kind, text: String) {
        let writtenAsText: Set<DottieNoteBlock.Kind> = [.paragraph, .bullet, .numbered, .equation]
        let writtenKind = writtenAsText.contains(kind) && DottieMathText.looksLikeCode(rawText) ? .code : kind
        return (kind: writtenKind, text: writtenKind == .code ? rawText : DottieMathText.pretty(rawText))
    }

    /// One batch of blocks as text, so a repeated call with the same notes
    /// is noticed and written once.
    static func batchSignature(of blocks: [DottieNoteBlock]) -> [String] {
        blocks.map { "\($0.kind.rawValue):\($0.text)" }
    }

    private static func perform(_ arguments: [String: Any]) async -> String {
        let notesBoard = DottieNotesBoard.shared
        switch (arguments["action"] as? String)?.lowercased() ?? "write" {
        case "show":
            notesBoard.show()
            return "the notes board is open."
        case "close":
            notesBoard.close()
            return "closed the notes board."
        case "clear":
            notesBoard.startNewPage(title: arguments["title"] as? String)
            return "cleared the notes board."
        case "move":
            guard let position = (arguments["position"] as? String).flatMap({ DottieNotesBoard.Position(rawValue: $0.lowercased()) }) else {
                return "error: give a position: " + DottieNotesBoard.Position.allCases.map(\.rawValue).joined(separator: ", ") + "."
            }
            notesBoard.move(to: position)
            return "moved the notes board to the \(position.rawValue.replacingOccurrences(of: "_", with: " "))."
        case "minimize":
            notesBoard.minimize()
            return "minimized the notes board."
        case "restore":
            notesBoard.restore()
            return "the notes board is open again."
        default:
            break
        }

        let startsNewPage = (arguments["new_page"] as? Bool) ?? ((arguments["new_page"] as? NSNumber)?.boolValue ?? false)
        if startsNewPage {
            notesBoard.startNewPage(title: (arguments["title"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines))
        }

        let rawBlocks = ((arguments["blocks"] as? [Any]) ?? []).compactMap { $0 as? [String: Any] }.prefix(60)
        guard !rawBlocks.isEmpty else { return "error: give blocks, each with a kind and text." }

        var placedBlocks: [DottieNotesBoard.PlacedBlock] = []
        var pictureProblems: [String] = []
        for rawBlock in rawBlocks {
            guard var kind = (rawBlock["kind"] as? String).flatMap({ DottieNoteBlock.Kind(rawValue: $0.lowercased()) }) else { continue }
            let rawText = (rawBlock["text"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let written = writtenBlock(kind: kind, rawText: rawText)
            kind = written.kind
            let text = written.text
            if kind != .picture && kind != .divider && text.isEmpty { continue }
            let defaultInk: DottieInk = (kind == .heading || kind == .subheading) ? .gold : .white
            let ink = (rawBlock["color"] as? String).flatMap { DottieInk(rawValue: $0.lowercased()) } ?? defaultInk
            let indentLevel = min(max((rawBlock["indent"] as? NSNumber)?.intValue ?? 0, 0), 2)

            var picture: NSImage?
            if kind == .picture {
                let pictureSource = (rawBlock["picture"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "screen"
                picture = await DottieNotesPictures.picture(from: pictureSource)
                if picture == nil {
                    pictureProblems.append(pictureSource)
                    continue
                }
            }
            let goesRight = (rawBlock["place"] as? String)?.lowercased() == "right"
            placedBlocks.append(DottieNotesBoard.PlacedBlock(
                block: DottieNoteBlock(kind: kind, text: text, ink: ink, indentLevel: indentLevel, number: nil, picture: picture),
                goesRight: goesRight
            ))
        }
        guard !placedBlocks.isEmpty else {
            return pictureProblems.isEmpty ? "error: nothing to write." : "couldn't get the picture (\(pictureProblems.joined(separator: ", "))). say so in a few words."
        }
        // The same notes sent twice (a repeated call) are written once.
        let batchSignature = batchSignature(of: placedBlocks.map(\.block))
        if batchSignature == notesBoard.lastWrittenBatchSignature {
            return "those notes are already on the board. say a few words, don't write them again."
        }
        notesBoard.lastWrittenBatchSignature = batchSignature
        notesBoard.write(placedBlocks)
        var result = "writing \(placedBlocks.count) block\(placedBlocks.count == 1 ? "" : "s") on the notes board. say a few words, not the notes themselves."
        if !pictureProblems.isEmpty {
            result += " couldn't get the picture from \(pictureProblems.joined(separator: ", "))."
        }
        return result
    }
}

// MARK: - Pictures

@MainActor
enum DottieNotesPictures {
    /// "screen", "screen: <part described>" or a web address.
    static func picture(from source: String) async -> NSImage? {
        let loweredSource = source.lowercased()
        if loweredSource == "screen" || loweredSource.hasPrefix("screen:") {
            let partDescription = loweredSource.hasPrefix("screen:")
                ? String(source.dropFirst("screen:".count)).trimmingCharacters(in: .whitespacesAndNewlines)
                : ""
            return await screenPicture(partDescription: partDescription)
        }
        var address = source
        if !address.contains("://") { address = "https://" + address }
        guard let url = URL(string: address), ["http", "https"].contains(url.scheme?.lowercased() ?? "") else { return nil }
        return await webPicture(from: url)
    }

    /// The screen, or one part of it found the way drawings find things
    /// (one sharp screenshot, every anchor at once).
    private static func screenPicture(partDescription: String) async -> NSImage? {
        // The notes board itself shouldn't be in its own picture.
        let notesBoardWasShowing = DottieNotesBoard.shared.isShowing
        if notesBoardWasShowing { DottieNotesBoard.shared.close() }
        defer { if notesBoardWasShowing { DottieNotesBoard.shared.show() } }
        try? await Task.sleep(nanoseconds: 150_000_000)

        guard let screenshot = await DottieDisplayCapture.captureActiveDisplay(maximumDimension: 2000) else { return nil }
        let wholeScreenPicture = NSImage(cgImage: screenshot.image, size: NSSize(width: screenshot.image.width, height: screenshot.image.height))
        guard !partDescription.isEmpty else { return wholeScreenPicture }

        let foundFrames = await DottieTeaching.locateAnchors(
            [DottieTeaching.Anchor(name: "part", description: partDescription)],
            displayFrame: screenshot.displayFrame,
            userQuestion: partDescription
        )
        guard let partFrame = foundFrames["part"] else { return wholeScreenPicture }
        // Global AppKit points (bottom-left origin) → screenshot pixels
        // (top-left origin), with a little room around the part.
        let paddedFrame = partFrame.insetBy(dx: -12, dy: -12).intersection(screenshot.displayFrame)
        let pixelsPerPoint = CGFloat(screenshot.image.width) / screenshot.displayFrame.width
        let pixelRect = CGRect(
            x: (paddedFrame.minX - screenshot.displayFrame.minX) * pixelsPerPoint,
            y: (screenshot.displayFrame.maxY - paddedFrame.maxY) * pixelsPerPoint,
            width: paddedFrame.width * pixelsPerPoint,
            height: paddedFrame.height * pixelsPerPoint
        ).integral
        guard let croppedImage = screenshot.image.cropping(to: pixelRect) else { return wholeScreenPicture }
        return NSImage(cgImage: croppedImage, size: NSSize(width: croppedImage.width, height: croppedImage.height))
    }

    /// A picture's address, or a page's: then the page's own preview
    /// picture (og:image), the one sites show when they're shared.
    private static func webPicture(from url: URL) async -> NSImage? {
        var request = URLRequest(url: url)
        request.timeoutInterval = 12
        request.setValue("Mozilla/5.0 (Macintosh; Intel Mac OS X 14_0) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Safari/605.1.15", forHTTPHeaderField: "User-Agent")
        guard let (responseData, response) = await DottieLoggedRequest.send(request) else { return nil }
        let contentType = (response as? HTTPURLResponse)?.value(forHTTPHeaderField: "Content-Type")?.lowercased() ?? ""
        if contentType.hasPrefix("image/") || !contentType.contains("html"), let image = NSImage(data: responseData) {
            return image
        }
        guard contentType.contains("html"),
              let pageText = String(data: responseData.prefix(400_000), encoding: .utf8) ?? String(data: responseData.prefix(400_000), encoding: .isoLatin1),
              let previewAddress = previewPictureAddress(in: pageText),
              let previewURL = URL(string: previewAddress, relativeTo: url)?.absoluteURL,
              previewURL != url else { return nil }
        guard let (pictureData, _) = await DottieLoggedRequest.fetch(from: previewURL) else { return nil }
        return NSImage(data: pictureData)
    }

    private static func previewPictureAddress(in pageText: String) -> String? {
        let patterns = [
            #"<meta[^>]+property=["']og:image(?::url)?["'][^>]+content=["']([^"']+)["']"#,
            #"<meta[^>]+content=["']([^"']+)["'][^>]+property=["']og:image(?::url)?["']"#,
            #"<meta[^>]+name=["']twitter:image["'][^>]+content=["']([^"']+)["']"#
        ]
        for pattern in patterns {
            guard let expression = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]),
                  let match = expression.firstMatch(in: pageText, range: NSRange(pageText.startIndex..., in: pageText)),
                  let addressRange = Range(match.range(at: 1), in: pageText) else { continue }
            return String(pageText[addressRange]).replacingOccurrences(of: "&amp;", with: "&")
        }
        return nil
    }
}

/// Code or a command on the notes board: exactly as given, in a monospaced
/// box that never wraps, with a Copy button.
struct DottieNotesCodeBlockView: View {
    let code: String
    @State private var wasJustCopied = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Spacer()
                Button {
                    DottieClipboardTools.copy(code)
                    wasJustCopied = true
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { wasJustCopied = false }
                } label: {
                    Label(wasJustCopied ? "Copied" : "Copy", systemImage: wasJustCopied ? "checkmark" : "doc.on.doc")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(.primary.opacity(wasJustCopied ? 0.95 : 0.7))
                }
                .buttonStyle(.plain)
                .pointerCursor()
            }
            ScrollView(.horizontal, showsIndicators: false) {
                Text(verbatim: code)
                    .font(.system(size: 14, design: .monospaced))
                    .foregroundColor(.primary.opacity(0.92))
                    .textSelection(.enabled)
                    .fixedSize()
            }
        }
        .padding(12)
        .frame(maxWidth: 560, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.primary.opacity(0.05)))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(Color.primary.opacity(0.12), lineWidth: 1))
    }
}

/// A view the window can be dragged by. The notes board isn't moved by
/// its background (that would steal drags meant for selecting text), so
/// its header is this.
struct DottieWindowDragArea: NSViewRepresentable {
    final class DragView: NSView {
        override func mouseDown(with event: NSEvent) {
            window?.performDrag(with: event)
        }
    }

    func makeNSView(context: Context) -> NSView { DragView() }
    func updateNSView(_ nsView: NSView, context: Context) {}
}
