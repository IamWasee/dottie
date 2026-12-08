//
//  DottieDotsDock.swift
//  leanring-buddy
//
//  The Dots dock (design step 4, 97-surfaces.js, design/brief.md §5): a
//  dark strip on the right edge of the main display with one tile per Dot
//  that is working, needs the user or finished with a reply not seen yet,
//  so the user sees their Dots work without opening anything. Clicking a
//  tile slides out the Dot's card (what it's doing now, its latest answer,
//  the steps, what it's waiting on with Allow / Always / Not now, files it
//  made, Open in Home, Message, Stop, Retry); "+N" opens a grid of every
//  docked Dot with search and filters. It never takes focus. Tuck it away
//  (right-click) and it becomes a thin tab with a count; hovering the tab
//  slides it back out. Settings → Appearance turns it off.
//

import AppKit
import Combine
import SwiftUI

/// The dock's shared state, read by its views and the window manager.
@MainActor
final class DottieDotsDockModel: ObservableObject {
    static let isEnabledDefaultsKey = "isDotsDockEnabled"
    static let isTuckedDefaultsKey = "isDotsDockTucked"

    @Published var openCardAgentID: UUID?
    @Published var isShowingOverflowGrid = false
    @Published var hoveredAgentID: UUID?
    @Published var isTucked = UserDefaults.standard.bool(forKey: DottieDotsDockModel.isTuckedDefaultsKey) {
        didSet { UserDefaults.standard.set(isTucked, forKey: Self.isTuckedDefaultsKey) }
    }
    /// The tucked dock slid out because the mouse is over it.
    @Published var isPeekingWhileTucked = false
    /// The card, grid or tooltip's measured height, to place it beside its tile.
    @Published var sideContentHeight: Double = 0
    /// The visible screen's height, set by the window manager.
    @Published var visibleScreenHeight: Double = 800

    var onOpenInHome: (UUID, Int?) -> Void = { _, _ in }

    var isStripShown: Bool { !isTucked || isPeekingWhileTucked || openCardAgentID != nil || isShowingOverflowGrid }

    func closeCardAndGrid() {
        openCardAgentID = nil
        isShowingOverflowGrid = false
    }
}

/// Borderless panels can't become key by default; the +N grid's search needs it.
private final class DottieDotsDockPanel: NSPanel {
    override var canBecomeKey: Bool { true }
}

/// The dock's non-activating panel, sized to what it shows and pinned to
/// the main display's right edge.
@MainActor
final class DottieDotsDockWindowManager {
    private let clickyRoster: ClickyRoster
    let dockModel = DottieDotsDockModel()
    private var panel: DottieDotsDockPanel?
    private var rosterCancellable: AnyCancellable?
    private var defaultsObserver: NSObjectProtocol?
    private var screenChangeObserver: NSObjectProtocol?
    private var outsideClickMonitor: Any?
    private var lastContentSize: CGSize = .zero
    /// Screen jobs can't see the dock (screenshots leave Dottie's windows
    /// out), so it steps aside while one runs and their clicks never land on it.
    private var isScreenJobRunning: () -> Bool = { false }
    private var screenJobCheckTimer: Timer?
    private var wasScreenJobRunning = false

    init(clickyRoster: ClickyRoster) {
        self.clickyRoster = clickyRoster
    }

    func start(isScreenJobRunning: @escaping () -> Bool, onOpenInHome: @escaping (UUID, Int?) -> Void) {
        dockModel.onOpenInHome = onOpenInHome
        self.isScreenJobRunning = isScreenJobRunning
        screenJobCheckTimer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                let isRunningNow = self.isScreenJobRunning()
                if isRunningNow != self.wasScreenJobRunning {
                    self.wasScreenJobRunning = isRunningNow
                    self.refreshVisibility()
                }
            }
        }
        // objectWillChange fires before the change lands; the next main-queue turn reads it.
        rosterCancellable = clickyRoster.objectWillChange
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.refreshVisibility() }
        defaultsObserver = NotificationCenter.default.addObserver(forName: UserDefaults.didChangeNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.refreshVisibility() }
        }
        screenChangeObserver = NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.placePanel(contentSize: self?.lastContentSize ?? .zero) }
        }
        outsideClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            Task { @MainActor in self?.dockModel.closeCardAndGrid() }
        }
        refreshVisibility()
    }

    static var isEnabled: Bool {
        UserDefaults.standard.object(forKey: DottieDotsDockModel.isEnabledDefaultsKey) == nil
            ? true
            : UserDefaults.standard.bool(forKey: DottieDotsDockModel.isEnabledDefaultsKey)
    }

    private func refreshVisibility() {
        let hasDockedDots = !DottieDotsDockView.dockedDots(in: clickyRoster).isEmpty
        if Self.isEnabled && hasDockedDots && !isScreenJobRunning() {
            showPanel()
        } else {
            dockModel.closeCardAndGrid()
            panel?.orderOut(nil)
        }
    }

    private func showPanel() {
        if panel == nil {
            let dockPanel = DottieDotsDockPanel(
                contentRect: NSRect(x: 0, y: 0, width: 56, height: 56),
                styleMask: [.borderless, .nonactivatingPanel],
                backing: .buffered,
                defer: false
            )
            dockPanel.level = .statusBar
            dockPanel.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
            dockPanel.isOpaque = false
            // The dock and its card are always dark, like the notch.
            dockPanel.appearance = NSAppearance(named: .darkAqua)
            dockPanel.backgroundColor = .clear
            dockPanel.hasShadow = false
            dockPanel.isMovable = false
            dockPanel.hidesOnDeactivate = false
            dockPanel.isReleasedWhenClosed = false
            let rootView = DottieDotsDockView(clickyRoster: clickyRoster, dockModel: dockModel) { [weak self] contentSize in
                self?.placePanel(contentSize: contentSize)
            }
            let hostingView = DottieFirstClickHostingView(rootView: rootView)
            hostingView.wantsLayer = true
            hostingView.layer?.backgroundColor = .clear
            dockPanel.contentView = hostingView
            panel = dockPanel
        }
        if let screenFrame = NSScreen.main?.visibleFrame {
            dockModel.visibleScreenHeight = screenFrame.height
        }
        placePanel(contentSize: lastContentSize)
        if panel?.isVisible == false { panel?.orderFrontRegardless() }
    }

    private func placePanel(contentSize: CGSize) {
        lastContentSize = contentSize
        guard let panel, let screenFrame = NSScreen.main?.visibleFrame, contentSize.width > 0, contentSize.height > 0 else { return }
        if dockModel.visibleScreenHeight != screenFrame.height { dockModel.visibleScreenHeight = screenFrame.height }
        let placement = DottieDotsDockView.placement(dockModel: dockModel, clickyRoster: clickyRoster)
        let panelFrame = NSRect(
            x: screenFrame.maxX - contentSize.width - (dockModel.isStripShown ? DottieDotsDockPlan.edgeGap : 0),
            y: screenFrame.maxY - placement.panelTop - contentSize.height,
            width: contentSize.width,
            height: contentSize.height
        )
        if panel.frame != panelFrame { panel.setFrame(panelFrame, display: true) }
    }
}

/// Clicks on the dock work the first time, without bringing Dottie forward.
private final class DottieFirstClickHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

// MARK: - The dock

struct DottieDotsDockView: View {
    @ObservedObject var clickyRoster: ClickyRoster
    @ObservedObject var dockModel: DottieDotsDockModel
    let onContentSizeChange: (CGSize) -> Void

    static func dotSnapshot(of agent: ClickyAgent, in clickyRoster: ClickyRoster) -> DottieDotsDockPlan.DotSnapshot {
        DottieDotsDockPlan.DotSnapshot(agentID: agent.id, name: agent.name,
                                       dotState: HomeDotPage.dotState(of: agent, in: clickyRoster),
                                       hasUnreadReply: agent.hasUnreadReply == true)
    }

    static func dockedDots(in clickyRoster: ClickyRoster) -> [DottieDotsDockPlan.DotSnapshot] {
        DottieDotsDockPlan.dockedDots(clickyRoster.agents.map { dotSnapshot(of: $0, in: clickyRoster) })
    }

    static func tileLayout(dockModel: DottieDotsDockModel, dockedDotCount: Int) -> DottieDotsDockPlan.TileLayout {
        DottieDotsDockPlan.tileLayout(dotCount: dockedDotCount, availableHeight: dockModel.visibleScreenHeight - 24)
    }

    static func placement(dockModel: DottieDotsDockModel, clickyRoster: ClickyRoster) -> DottieDotsDockPlan.VerticalPlacement {
        let dockedDots = dockedDots(in: clickyRoster)
        let layout = tileLayout(dockModel: dockModel, dockedDotCount: dockedDots.count)
        let placeCount = layout.shownTileCount + (layout.overflowCount > 0 ? 1 : 0)
        let stripHeight = dockModel.isStripShown ? DottieDotsDockPlan.stripHeight(placeCount: placeCount) : 72
        var anchorTileIndex: Int?
        if dockModel.isShowingOverflowGrid {
            anchorTileIndex = layout.shownTileCount
        } else if let anchoredAgentID = dockModel.openCardAgentID ?? dockModel.hoveredAgentID {
            anchorTileIndex = dockedDots.prefix(layout.shownTileCount).firstIndex { $0.agentID == anchoredAgentID }
        }
        return DottieDotsDockPlan.verticalPlacement(visibleScreenHeight: dockModel.visibleScreenHeight, stripHeight: stripHeight,
                                                    anchorTileIndex: anchorTileIndex, sideHeight: dockModel.sideContentHeight)
    }

    var body: some View {
        let dockedDots = Self.dockedDots(in: clickyRoster)
        let layout = Self.tileLayout(dockModel: dockModel, dockedDotCount: dockedDots.count)
        let placement = Self.placement(dockModel: dockModel, clickyRoster: clickyRoster)
        HStack(alignment: .top, spacing: 8) {
            sideContent(dockedDots: dockedDots)
                .padding(.top, placement.sideOffset)
            Group {
                if dockModel.isStripShown {
                    strip(dockedDots: dockedDots, layout: layout)
                } else {
                    tuckedTab(dockedDots: dockedDots)
                }
            }
            .padding(.top, placement.stripOffset)
        }
        .fixedSize()
        .onGeometryChange(for: CGSize.self, of: { geometryProxy in geometryProxy.size }, action: { contentSize in
            onContentSizeChange(contentSize)
        })
        .environment(\.colorScheme, .dark)
    }

    // MARK: Card, grid or tooltip

    @ViewBuilder
    private func sideContent(dockedDots: [DottieDotsDockPlan.DotSnapshot]) -> some View {
        Group {
            if dockModel.isShowingOverflowGrid {
                DottieDotsOverflowGrid(clickyRoster: clickyRoster, dockModel: dockModel, dockedDots: dockedDots)
            } else if let openCardAgentID = dockModel.openCardAgentID, let agent = clickyRoster.agent(withID: openCardAgentID) {
                DottieDotCard(clickyRoster: clickyRoster, dockModel: dockModel, agent: agent)
                    .id(agent.id)
            } else if let hoveredAgentID = dockModel.hoveredAgentID, let agent = clickyRoster.agent(withID: hoveredAgentID) {
                tooltip(for: agent)
            }
        }
        .onGeometryChange(for: Double.self, of: { geometryProxy in geometryProxy.size.height }, action: { measuredHeight in
            if dockModel.sideContentHeight != measuredHeight { dockModel.sideContentHeight = measuredHeight }
        })
        .transition(.move(edge: .trailing).combined(with: .opacity))
        .animation(.easeOut(duration: 0.2), value: dockModel.openCardAgentID)
    }

    private func tooltip(for agent: ClickyAgent) -> some View {
        let dotState = HomeDotPage.dotState(of: agent, in: clickyRoster)
        let activity = HomeDotsPlan.activity(from: clickyRoster.transcriptsByAgentID[agent.id] ?? [], isRunning: clickyRoster.isRunning(agent))
        return VStack(alignment: .leading, spacing: 1) {
            Text(agent.name)
                .dottieTextStyle(.captionEmphasised)
                .foregroundColor(DS.Colors.floatTextPrimary)
            Text(DottieDotsDockPlan.tooltipDetail(activity: activity, dotState: dotState))
                .dottieTextStyle(.caption)
                .foregroundColor(DS.Colors.floatTextSecondary)
                .lineLimit(1)
                .frame(maxWidth: 240, alignment: .leading)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: DSRadius.medium, style: .continuous).fill(DS.Colors.floatRaised))
        .allowsHitTesting(false)
    }

    // MARK: Strip

    private func strip(dockedDots: [DottieDotsDockPlan.DotSnapshot], layout: DottieDotsDockPlan.TileLayout) -> some View {
        VStack(spacing: DottieDotsDockPlan.tileSpacing) {
            ForEach(dockedDots.prefix(layout.shownTileCount), id: \.agentID) { dotSnapshot in
                if let agent = clickyRoster.agent(withID: dotSnapshot.agentID) {
                    tile(agent: agent, dotSnapshot: dotSnapshot)
                        .transition(.scale(scale: 0.6).combined(with: .opacity))
                }
            }
            if layout.overflowCount > 0 {
                Button {
                    dockModel.openCardAgentID = nil
                    dockModel.isShowingOverflowGrid.toggle()
                } label: {
                    Text("+\(layout.overflowCount)")
                        .dottieTextStyle(.captionEmphasised)
                        .foregroundColor(DS.Colors.floatTextPrimary)
                        .frame(width: DottieDotsDockPlan.tileSize, height: DottieDotsDockPlan.tileSize)
                        .background(RoundedRectangle(cornerRadius: DSRadius.large, style: .continuous).fill(DS.Colors.floatTile))
                }
                .buttonStyle(.plain)
                .pointerCursor()
            }
        }
        .padding(DottieDotsDockPlan.stripPadding)
        .background(RoundedRectangle(cornerRadius: DSRadius.dock, style: .continuous).fill(DS.Colors.floatPanel))
        .overlay(RoundedRectangle(cornerRadius: DSRadius.dock, style: .continuous).stroke(DS.Colors.floatHairline, lineWidth: 1))
        .animation(.spring(response: 0.35, dampingFraction: 0.6), value: dockedDots.map(\.agentID))
        .onHover { isHovering in
            if isHovering { return }
            guard dockModel.isTucked else { return }
            // Slide back in a moment after the mouse leaves, unless a card is open.
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(600))
                if dockModel.openCardAgentID == nil && !dockModel.isShowingOverflowGrid {
                    dockModel.isPeekingWhileTucked = false
                }
            }
        }
        .contextMenu { tuckMenuItem }
    }

    private func tile(agent: ClickyAgent, dotSnapshot: DottieDotsDockPlan.DotSnapshot) -> some View {
        Button {
            dockModel.isShowingOverflowGrid = false
            dockModel.hoveredAgentID = nil
            dockModel.openCardAgentID = dockModel.openCardAgentID == agent.id ? nil : agent.id
        } label: {
            DottieDotTile(identity: clickyRoster.dotIdentity(for: agent), state: Self.tileState(for: dotSnapshot))
        }
        .buttonStyle(.plain)
        .pointerCursor()
        .onHover { isHovering in
            if isHovering {
                dockModel.hoveredAgentID = agent.id
            } else if dockModel.hoveredAgentID == agent.id {
                dockModel.hoveredAgentID = nil
            }
        }
        .contextMenu {
            Button("Open in Home") { dockModel.onOpenInHome(agent.id, nil) }
            if clickyRoster.isRunning(agent) {
                Button("Stop", role: .destructive) { clickyRoster.stopAgent(agent) }
            }
            Divider()
            tuckMenuItem
        }
    }

    @ViewBuilder
    private var tuckMenuItem: some View {
        if dockModel.isTucked {
            Button("Keep the dock out") {
                dockModel.isTucked = false
                dockModel.isPeekingWhileTucked = false
            }
        } else {
            Button("Tuck the dock away") {
                dockModel.closeCardAndGrid()
                dockModel.isTucked = true
            }
        }
    }

    static func tileState(for dotSnapshot: DottieDotsDockPlan.DotSnapshot) -> DottieDotTile.State {
        switch dotSnapshot.dotState {
        case .working: return .working
        case .needsYou: return .needsYou
        case .done: return .done
        case .failed: return .failed
        case .idle: return .idle
        }
    }

    private func tuckedTab(dockedDots: [DottieDotsDockPlan.DotSnapshot]) -> some View {
        let tabCount = DottieDotsDockPlan.tuckedTabCount(dockedDots)
        return HStack(spacing: 6) {
            Text("\(tabCount.count)")
                .dottieTextStyle(.captionEmphasised)
                .foregroundColor(.white)
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(Capsule().fill(tabCount.needsTheUser ? DS.Colors.floatNeedsYou : DS.Colors.floatRaised))
            RoundedRectangle(cornerRadius: 3, style: .continuous)
                .fill(DS.Colors.floatPanel)
                .frame(width: 6, height: 72)
        }
        .frame(height: 72)
        .contentShape(Rectangle())
        .onHover { isHovering in
            if isHovering { dockModel.isPeekingWhileTucked = true }
        }
        .contextMenu { tuckMenuItem }
        .help("Your Dots")
    }
}

// MARK: - The card

/// A Dot's card beside the dock: who it is and how it stands, what it's
/// doing now, its latest answer, its steps, what it's waiting on, files it
/// made and what the user can do.
private struct DottieDotCard: View {
    @ObservedObject var clickyRoster: ClickyRoster
    @ObservedObject var dockModel: DottieDotsDockModel
    let agent: ClickyAgent
    @ObservedObject private var mausBot = DottieMausBot.shared
    @ObservedObject private var thumbnailCache = NotchPeekThumbnailCache.shared
    @State private var madeFiles: [NotchPeekFile] = []
    @State private var scrolledContentHeight: Double = 200

    private static let thumbnailSize = CGSize(width: 88, height: 60)

    private var dotState: HomeDotsPlan.DotState { HomeDotPage.dotState(of: agent, in: clickyRoster) }
    private var activity: HomeDotsPlan.Activity {
        HomeDotsPlan.activity(from: clickyRoster.transcriptsByAgentID[agent.id] ?? [], isRunning: clickyRoster.isRunning(agent))
    }

    var body: some View {
        let maximumCardHeight = dockModel.visibleScreenHeight * DottieDotsDockPlan.cardMaximumHeightFraction
        ScrollView {
            cardContent
                .onGeometryChange(for: Double.self, of: { geometryProxy in geometryProxy.size.height }, action: { measuredHeight in
                    scrolledContentHeight = measuredHeight
                })
        }
        .scrollIndicators(.never)
        .frame(width: DottieDotsDockPlan.cardWidth, height: min(scrolledContentHeight, maximumCardHeight))
        .background(RoundedRectangle(cornerRadius: DSRadius.extraLarge, style: .continuous).fill(DS.Colors.floatPanel))
        .overlay(RoundedRectangle(cornerRadius: DSRadius.extraLarge, style: .continuous).stroke(DS.Colors.floatHairline, lineWidth: 1))
        .task(id: agent.id) {
            clickyRoster.markRead(agentID: agent.id)
            await loadMadeFiles()
        }
    }

    private var cardContent: some View {
        let currentActivity = activity
        let currentDotState = dotState
        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                DottieDotLogo(identity: clickyRoster.dotIdentity(for: agent), size: 32)
                VStack(alignment: .leading, spacing: 1) {
                    Text(agent.name)
                        .dottieTextStyle(.bodyEmphasised)
                        .foregroundColor(DS.Colors.floatTextPrimary)
                        .lineLimit(1)
                    Text(HomeDotsPlan.statusLine(dotState: currentDotState,
                                                 doneStepCount: currentActivity.steps.filter { $0.state == .done }.count,
                                                 timeText: HomeDotsPlan.listTimeText(lastActivityAt: agent.lastActivityAt, now: Date())))
                        .dottieTextStyle(.caption)
                        .foregroundColor(statusColour(currentDotState))
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
            }

            Text(nowLine(currentActivity, dotState: currentDotState))
                .dottieTextStyle(.bodyEmphasised)
                .foregroundColor(DS.Colors.floatTextPrimary)
                .fixedSize(horizontal: false, vertical: true)

            if let latestReply = currentActivity.latestReply {
                Text(latestReply)
                    .dottieTextStyle(.caption)
                    .foregroundColor(DS.Colors.floatTextSecondary)
                    .lineLimit(3)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if !currentActivity.steps.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(Array(currentActivity.steps.suffix(6).enumerated()), id: \.offset) { _, step in
                        HStack(spacing: 8) {
                            Image(systemName: step.state == .done ? "checkmark.circle.fill" : (step.state == .failed ? "exclamationmark.circle.fill" : "asterisk"))
                                .font(.system(size: 12, weight: .semibold))
                                .frame(width: 14)
                                .foregroundColor(step.state == .done ? DS.Colors.floatDone
                                                 : step.state == .failed ? DS.Colors.floatFailed
                                                 : (currentDotState == .needsYou ? DS.Colors.floatNeedsYou : DS.Colors.floatProgress))
                            Text(step.text)
                                .dottieTextStyle(step.state == .inProgress ? .captionEmphasised : .caption)
                                .foregroundColor(DS.Colors.floatTextPrimary)
                                .lineLimit(1)
                                .truncationMode(.middle)
                        }
                    }
                }
            }

            waitingOnYouBlock

            if currentDotState == .done && !madeFiles.isEmpty {
                HStack(spacing: 8) {
                    ForEach(madeFiles) { madeFile in
                        Button {
                            NSWorkspace.shared.open(madeFile.url)
                        } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                Group {
                                    if let thumbnail = thumbnailCache.thumbnail(for: madeFile) {
                                        Image(nsImage: thumbnail).resizable().aspectRatio(contentMode: .fill)
                                    } else {
                                        DS.Colors.floatTile
                                    }
                                }
                                .frame(width: Self.thumbnailSize.width, height: Self.thumbnailSize.height)
                                .clipShape(RoundedRectangle(cornerRadius: DSRadius.small, style: .continuous))
                                Text(madeFile.url.lastPathComponent)
                                    .dottieTextStyle(.caption)
                                    .foregroundColor(DS.Colors.floatTextSecondary)
                                    .lineLimit(1)
                                    .frame(width: Self.thumbnailSize.width, alignment: .leading)
                            }
                        }
                        .buttonStyle(.plain)
                        .pointerCursor()
                        .onDrag { NSItemProvider(contentsOf: madeFile.url) ?? NSItemProvider() }
                        .onAppear { thumbnailCache.loadThumbnailIfNeeded(for: madeFile, pointSize: Self.thumbnailSize) }
                        .help("Open \(madeFile.url.lastPathComponent)")
                    }
                }
            }

            HStack(spacing: 4) {
                if currentDotState == .failed {
                    DottieKitButton(title: "Retry", kind: .primary, surfaceKind: .floating) {
                        clickyRoster.sendMessage("Please try again, carrying on from where you stopped.", to: agent)
                    }
                }
                DottieKitButton(title: "Open in Home", kind: .plain, surfaceKind: .floating) {
                    dockModel.closeCardAndGrid()
                    dockModel.onOpenInHome(agent.id, nil)
                }
                DottieKitButton(title: "Message", kind: .plain, surfaceKind: .floating) {
                    dockModel.closeCardAndGrid()
                    dockModel.onOpenInHome(agent.id, HomeDotPage.chatTabIndex)
                }
                if currentDotState == .working || currentDotState == .needsYou {
                    Spacer(minLength: 0)
                    DottieKitButton(title: "Stop", kind: .destructive, surfaceKind: .floating) {
                        clickyRoster.stopAgent(agent)
                    }
                }
            }
        }
        .padding(16)
        .frame(width: DottieDotsDockPlan.cardWidth, alignment: .leading)
    }

    @ViewBuilder
    private var waitingOnYouBlock: some View {
        if let computerUseRequestText = clickyRoster.pendingComputerUseRequest(for: agent) {
            waitingBlock(title: "Let \(agent.name) use your Mac?", detailText: computerUseRequestText) {
                DottieKitButton(title: "Allow", kind: .primary, surfaceKind: .floating) {
                    clickyRoster.approveComputerUse(for: agent, alwaysAllow: false)
                }
                DottieKitButton(title: "Always", surfaceKind: .floating) {
                    clickyRoster.approveComputerUse(for: agent, alwaysAllow: true)
                }
                .help("Let Dots click and type on your Mac without asking. You can turn this off in Settings.")
                DottieKitButton(title: "Not now", kind: .plain, surfaceKind: .floating) {
                    clickyRoster.declineComputerUse(for: agent)
                }
            }
        } else if let approvalText = clickyRoster.pendingMausBotApproval(for: agent) {
            waitingBlock(title: "Needs your OK in MausBot", detailText: approvalText) {
                DottieKitButton(title: "Open MausBot", kind: .primary, surfaceKind: .floating) { mausBot.openMausBot() }
            }
        }
    }

    private func waitingBlock<Buttons: View>(title: String, detailText: String, @ViewBuilder buttons: () -> Buttons) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .dottieTextStyle(.captionEmphasised)
                .foregroundColor(DS.Colors.floatTextPrimary)
            Text(detailText)
                .dottieTextStyle(.caption)
                .foregroundColor(DS.Colors.floatTextSecondary)
                .lineLimit(6)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 6) { buttons() }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: DSRadius.large, style: .continuous).fill(DS.Colors.floatNeedsYouTint))
        .overlay(RoundedRectangle(cornerRadius: DSRadius.large, style: .continuous).stroke(DS.Colors.floatNeedsYouLine, lineWidth: 1))
    }

    private func nowLine(_ currentActivity: HomeDotsPlan.Activity, dotState: HomeDotsPlan.DotState) -> String {
        if let approvalText = clickyRoster.pendingMausBotApproval(for: agent) { return "Waiting for your OK: \(approvalText)" }
        if clickyRoster.pendingComputerUseRequest(for: agent) != nil { return "Waiting for you before it uses your Mac" }
        switch dotState {
        case .working:
            return currentActivity.steps.last(where: { $0.state == .inProgress })?.text ?? currentActivity.taskText ?? "Working"
        case .failed:
            return "Stopped: \(currentActivity.taskText ?? "its last task")"
        default:
            return currentActivity.taskText ?? "Ready for a task"
        }
    }

    private func statusColour(_ dotState: HomeDotsPlan.DotState) -> Color {
        switch dotState {
        case .working: return DS.Colors.floatProgress
        case .needsYou: return DS.Colors.floatNeedsYou
        case .done: return DS.Colors.floatDone
        case .failed: return DS.Colors.floatFailed
        case .idle: return DS.Colors.floatTextTertiary
        }
    }

    private func loadMadeFiles() async {
        let workspace = (agentID: agent.id, agentName: agent.name, workspaceURL: clickyRoster.workspaceURL(for: agent))
        madeFiles = await Task.detached(priority: .userInitiated) {
            NotchPeekFileIndex.newestFiles(inWorkspaces: [workspace], limit: 2)
        }.value
    }
}

// MARK: - The +N grid

private struct DottieDotsOverflowGrid: View {
    @ObservedObject var clickyRoster: ClickyRoster
    @ObservedObject var dockModel: DottieDotsDockModel
    let dockedDots: [DottieDotsDockPlan.DotSnapshot]
    @State private var searchText = ""
    @State private var listFilter: HomeDotsPlan.ListFilter = .all

    var body: some View {
        let shownDots = DottieDotsDockPlan.gridDots(dockedDots, filter: listFilter, searchText: searchText)
        VStack(alignment: .leading, spacing: 14) {
            Text(DottieDotsDockPlan.gridTitle(dotCount: dockedDots.count))
                .dottieTextStyle(.bodyEmphasised)
                .foregroundColor(DS.Colors.floatTextPrimary)
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 12))
                    .foregroundColor(DS.Colors.floatTextTertiary)
                TextField("Search Dots", text: $searchText)
                    .textFieldStyle(.plain)
                    .dottieTextStyle(.body)
            }
            .padding(.horizontal, 10)
            .frame(height: 30)
            .background(RoundedRectangle(cornerRadius: DSRadius.medium, style: .continuous).fill(DS.Colors.floatTile))
            HStack(spacing: 6) {
                ForEach([HomeDotsPlan.ListFilter.all, .needsMe, .working, .done], id: \.self) { chipFilter in
                    Button { listFilter = chipFilter } label: {
                        Text(chipFilter.title)
                            .dottieTextStyle(listFilter == chipFilter ? .captionEmphasised : .caption)
                            .foregroundColor(listFilter == chipFilter ? DS.Colors.floatTextPrimary : DS.Colors.floatTextSecondary)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .background(Capsule().fill(listFilter == chipFilter ? DS.Colors.floatRaised : DS.Colors.floatTile))
                    }
                    .buttonStyle(.plain)
                    .pointerCursor()
                }
            }
            ScrollView {
                LazyVGrid(columns: Array(repeating: GridItem(.fixed(DottieDotsDockPlan.tileSize), spacing: 12), count: 7), alignment: .leading, spacing: 12) {
                    ForEach(shownDots, id: \.agentID) { dotSnapshot in
                        if let agent = clickyRoster.agent(withID: dotSnapshot.agentID) {
                            Button {
                                dockModel.isShowingOverflowGrid = false
                                dockModel.onOpenInHome(agent.id, nil)
                            } label: {
                                DottieDotTile(identity: clickyRoster.dotIdentity(for: agent), state: DottieDotsDockView.tileState(for: dotSnapshot))
                            }
                            .buttonStyle(.plain)
                            .pointerCursor()
                            .help(agent.name)
                        }
                    }
                }
                .padding(4)
            }
            .frame(height: min(360, dockModel.visibleScreenHeight * 0.5))
        }
        .padding(.horizontal, 18)
        .padding(.top, 16)
        .padding(.bottom, 18)
        .frame(width: 420, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: DSRadius.dock, style: .continuous).fill(DS.Colors.floatPanel))
        .overlay(RoundedRectangle(cornerRadius: DSRadius.dock, style: .continuous).stroke(DS.Colors.floatHairline, lineWidth: 1))
    }
}
