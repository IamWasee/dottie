//
//  HomeClickysView.swift
//  leanring-buddy
//
//  Home → Dots in the revamp's design (design step 4, 50-dots.js): every
//  Dot in a list on the left (its logo, a status light, the step it's on
//  or its latest line, with All / Working / Needs me / Done), and on the
//  right the one picked: its logo, job, status, Stop, its skills and the
//  Activity, Chat, Files, Routines and Settings tabs (HomeDotTabs.swift).
//  New Dot opens a sheet (HomeNewDotSheet.swift). Dots are "Clickys" in
//  type names.
//

import AppKit
import SwiftUI

struct HomeClickysView: View {
    @ObservedObject var clickyRoster: ClickyRoster
    @State private var selectedAgentID: UUID?
    @State private var listFilter: HomeDotsPlan.ListFilter = .all
    @State private var isShowingNewDotSheet = false
    @State private var selectedTabIndex = 0

    var body: some View {
        VStack(spacing: 0) {
            HomePageHeader(title: "Dots") {
                DottieKitButton(title: "New Dot", systemImageName: "plus", kind: .primary) {
                    isShowingNewDotSheet = true
                }
            }
            if clickyRoster.agents.isEmpty {
                emptyState
            } else {
                HStack(spacing: 0) {
                    dotList
                        .frame(width: 300)
                    Rectangle().fill(DS.Colors.borderSubtle).frame(width: 1)
                    if let selectedAgent {
                        HomeDotPage(clickyRoster: clickyRoster, agent: selectedAgent, selectedTabIndex: $selectedTabIndex)
                            .id(selectedAgent.id)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .sheet(isPresented: $isShowingNewDotSheet) {
            HomeNewDotSheet(clickyRoster: clickyRoster) { createdAgent in
                isShowingNewDotSheet = false
                if let createdAgent {
                    selectedAgentID = createdAgent.id
                    selectedTabIndex = 0
                }
            }
        }
        .onReceive(clickyRoster.$agentIDRequestedInHome) { requestedAgentID in
            guard let requestedAgentID else { return }
            isShowingNewDotSheet = false
            selectedAgentID = requestedAgentID
            listFilter = .all
            if let requestedTabIndex = clickyRoster.dotTabIndexRequestedInHome {
                selectedTabIndex = requestedTabIndex
            }
            clickyRoster.clearHomeRequest()
        }
    }

    private var selectedAgent: ClickyAgent? {
        if let selectedAgentID, let agent = clickyRoster.agent(withID: selectedAgentID) { return agent }
        return sortedAgents.first
    }

    /// Dots that need the user first, then working ones, then the rest by
    /// latest activity.
    private var sortedAgents: [ClickyAgent] {
        clickyRoster.agents.sorted { firstAgent, secondAgent in
            let firstRank = Self.listRank(dotState(of: firstAgent))
            let secondRank = Self.listRank(dotState(of: secondAgent))
            if firstRank != secondRank { return firstRank < secondRank }
            return firstAgent.lastActivityAt > secondAgent.lastActivityAt
        }
    }

    private static func listRank(_ dotState: HomeDotsPlan.DotState) -> Int {
        switch dotState {
        case .needsYou: return 0
        case .working: return 1
        case .failed: return 2
        case .done: return 3
        case .idle: return 4
        }
    }

    private func dotState(of agent: ClickyAgent) -> HomeDotsPlan.DotState {
        HomeDotPage.dotState(of: agent, in: clickyRoster)
    }

    // MARK: Empty page

    private var emptyState: some View {
        VStack(spacing: 12) {
            Spacer()
            DottieDotLogo(identity: DottieDotIdentity.forNewDot(runningIdentities: []), size: 64)
            Text("Make your first Dot")
                .dottieTextStyle(.title3)
                .foregroundColor(DS.Colors.textPrimary)
            Text("Dots are helpers that work in the background while you do other things: research, files, data entry and jobs that repeat. They tell you in the notch when they\u{2019}re done.")
                .dottieTextStyle(.body)
                .foregroundColor(DS.Colors.textSecondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 380)
            DottieKitButton(title: "New Dot", systemImageName: "plus", kind: .primary) {
                isShowingNewDotSheet = true
            }
            .padding(.top, 6)
            Spacer()
            Spacer()
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 40)
    }

    // MARK: List

    private var dotList: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                ForEach(HomeDotsPlan.ListFilter.allCases, id: \.self) { filter in
                    DottieChip(title: filter.title, isSelected: listFilter == filter) { listFilter = filter }
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 14)
            ScrollView {
                VStack(spacing: 2) {
                    let shownAgents = sortedAgents.filter { listFilter.shows(dotState(of: $0)) }
                    if shownAgents.isEmpty {
                        Text("No Dots here right now")
                            .dottieTextStyle(.caption)
                            .foregroundColor(DS.Colors.textTertiary)
                            .padding(.top, 16)
                    }
                    ForEach(Array(shownAgents.enumerated()), id: \.element.id) { order, agent in
                        HomeDotRow(
                            clickyRoster: clickyRoster,
                            agent: agent,
                            dotState: dotState(of: agent),
                            isSelected: agent.id == selectedAgent?.id
                        ) {
                            selectedAgentID = agent.id
                        }
                        .dottieAppear(order: order)
                    }
                }
                // Rows slide into their new places when the filter changes.
                .animation(DottieMotion.selection, value: listFilter)
                .padding(.horizontal, 8)
                .padding(.bottom, 12)
            }
        }
    }
}

/// One Dot in the list: logo, name, status light, time and its latest line
/// (amber when it needs the user, red when it stopped with a problem).
private struct HomeDotRow: View {
    @ObservedObject var clickyRoster: ClickyRoster
    let agent: ClickyAgent
    let dotState: HomeDotsPlan.DotState
    let isSelected: Bool
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                DottieDotLogo(identity: clickyRoster.dotIdentity(for: agent), size: 36)
                    .opacity(dotState == .idle ? 0.55 : 1)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(agent.name)
                            .dottieTextStyle(.bodyEmphasised)
                            .foregroundColor(DS.Colors.textPrimary)
                            .lineLimit(1)
                        DottieStatusDot(status: HomeDotPage.statusDotStatus(for: dotState))
                        if agent.hasUnreadReply == true {
                            Text("New")
                                .dottieTextStyle(.captionEmphasised)
                                .foregroundColor(DS.Colors.accentText)
                        }
                        Spacer(minLength: 4)
                        Text(HomeDotsPlan.listTimeText(lastActivityAt: agent.lastActivityAt, now: Date()))
                            .dottieTextStyle(.caption)
                            .foregroundColor(DS.Colors.textTertiary)
                    }
                    Text(clickyRoster.liveStatusLine(for: agent))
                        .dottieTextStyle(.caption)
                        .foregroundColor(lineColour)
                        .lineLimit(1)
                }
            }
            .padding(.leading, 8)
            .padding(.trailing, 10)
            .frame(height: 56)
            .background(
                RoundedRectangle(cornerRadius: DSRadius.medium, style: .continuous)
                    .fill(isSelected ? DS.Colors.surface2 : (isHovered ? DS.Colors.surface1 : Color.clear))
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(DottiePressableStyle())
        .onHover { hovering in isHovered = hovering }
        .pointerCursor()
    }

    private var lineColour: Color {
        switch dotState {
        case .needsYou: return DS.Colors.warningText
        case .failed: return DS.Colors.destructiveText
        default: return DS.Colors.textSecondary
        }
    }
}

/// The Dot picked in the list: who it is and its five tabs.
struct HomeDotPage: View {
    @ObservedObject var clickyRoster: ClickyRoster
    let agent: ClickyAgent
    @Binding var selectedTabIndex: Int
    /// .key while the Home window is the one the user is looking at.
    @Environment(\.controlActiveState) private var controlActiveState

    static let tabTitles = ["Activity", "Chat", "Files", "Routines", "Settings"]
    static let chatTabIndex = 1

    static func dotState(of agent: ClickyAgent, in clickyRoster: ClickyRoster) -> HomeDotsPlan.DotState {
        HomeDotsPlan.dotState(
            isRunning: clickyRoster.isRunning(agent),
            isWaitingForTheUser: clickyRoster.pendingComputerUseRequest(for: agent) != nil,
            latestMessageKind: HomeDotsPlan.latestMessageKind(in: clickyRoster.transcriptsByAgentID[agent.id] ?? [])
        )
    }

    static func statusDotStatus(for dotState: HomeDotsPlan.DotState) -> DottieStatusDot.Status {
        switch dotState {
        case .working: return .working
        case .needsYou: return .needsYou
        case .done: return .done
        case .failed: return .failed
        case .idle: return .idle
        }
    }

    private var dotState: HomeDotsPlan.DotState { Self.dotState(of: agent, in: clickyRoster) }

    private var transcript: [ClickyAgentTranscriptItem] {
        clickyRoster.transcriptsByAgentID[agent.id] ?? []
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 18) {
                header
                skillChips
                DottieSegmentedControl(segmentTitles: Self.tabTitles, selectedSegmentIndex: $selectedTabIndex)
            }
            .padding(.horizontal, 28)
            .padding(.top, 24)
            .padding(.bottom, 14)
            Group {
                switch selectedTabIndex {
                case 1:
                    HomeDotChatTab(clickyRoster: clickyRoster, agent: agent)
                case 2:
                    HomeDotFilesTab(clickyRoster: clickyRoster, agent: agent)
                case 3:
                    HomeDotRoutinesTab(clickyRoster: clickyRoster, routineStore: clickyRoster.routineStore, agent: agent) {
                        selectedTabIndex = Self.chatTabIndex
                    }
                case 4:
                    HomeDotSettingsTab(clickyRoster: clickyRoster, skillLibrary: clickyRoster.skillLibrary, agent: agent)
                default:
                    HomeDotActivityTab(clickyRoster: clickyRoster, agent: agent) {
                        selectedTabIndex = Self.chatTabIndex
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
        // Seeing the Dot clears its "something new" mark, including a reply
        // that lands while it's on screen.
        .onAppear(perform: markReadIfVisible)
        .onChange(of: controlActiveState) { _, _ in markReadIfVisible() }
        .onChange(of: clickyRoster.agent(withID: agent.id)?.hasUnreadReply) { _, _ in markReadIfVisible() }
    }

    private func markReadIfVisible() {
        guard controlActiveState == .key else { return }
        clickyRoster.markRead(agentID: agent.id)
    }

    private var header: some View {
        HStack(alignment: .top, spacing: 16) {
            DottieDotLogo(identity: clickyRoster.dotIdentity(for: agent), size: 56)
            VStack(alignment: .leading, spacing: 4) {
                Text(agent.name)
                    .dottieTextStyle(.title3)
                    .foregroundColor(DS.Colors.textPrimary)
                    .lineLimit(1)
                Text(agent.isBrain == true ? "Dottie\u{2019}s second brain" : (agent.purpose.isEmpty ? "No job written yet" : agent.purpose))
                    .dottieTextStyle(.body)
                    .foregroundColor(DS.Colors.textSecondary)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 6) {
                    DottieStatusDot(status: Self.statusDotStatus(for: dotState))
                    Text(HomeDotsPlan.statusLine(
                        dotState: dotState,
                        doneStepCount: HomeDotsPlan.activity(from: transcript, isRunning: dotState == .working).steps.filter { $0.state == .done }.count,
                        timeText: HomeDotsPlan.listTimeText(lastActivityAt: agent.lastActivityAt, now: Date())
                    ))
                    .dottieTextStyle(.captionEmphasised)
                    .foregroundColor(statusColour)
                }
            }
            Spacer(minLength: 8)
            HStack(spacing: 6) {
                DottieIconButton(systemImageName: "folder", helpText: "Show what it made in Finder") {
                    clickyRoster.revealWorkspaceInFinder(for: agent)
                }
                if clickyRoster.isRunning(agent) {
                    DottieKitButton(title: "Stop", systemImageName: "stop.fill", kind: .destructive) {
                        clickyRoster.stopAgent(agent)
                    }
                }
            }
        }
    }

    private var statusColour: Color {
        switch dotState {
        case .needsYou: return DS.Colors.warningText
        case .failed: return DS.Colors.destructiveText
        case .done: return DS.Colors.success
        case .working: return DS.Colors.accentText
        case .idle: return DS.Colors.textTertiary
        }
    }

    @ViewBuilder
    private var skillChips: some View {
        let enabledSkillNames = (agent.enabledSkillNames ?? []).sorted()
        if !enabledSkillNames.isEmpty {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(enabledSkillNames, id: \.self) { skillName in
                        DottieChip(title: skillName, systemImageName: "sparkles", isSelected: false) {
                            selectedTabIndex = 4
                        }
                    }
                }
            }
        }
    }
}
