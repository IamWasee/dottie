//
//  HomeBrainView.swift
//  leanring-buddy
//
//  Home → Brain in the revamp's design (94-more-home.js): three tabs in
//  the title bar. What she knows: the notes about the user as cards, and
//  the routines she noticed. Timeline: what happened, by day (episodic
//  memory), and the newest memories. Tools and privacy: what Dottie sees,
//  the apps she never looks at, the folders the brain can read, the MCP
//  servers it and the Dots can call (keys never shown), and a way to wipe
//  it all.
//

import AppKit
import SwiftUI

struct HomeBrainView: View {
    @ObservedObject var brain: DottieBrain
    @State private var selectedTabIndex = 0
    @State private var editedProfile = ""
    @State private var isEditingProfile = false
    @State private var editedMCPJSON = ""
    @State private var mcpMessage: String?
    @State private var isEditingToolsJSON = false
    @State private var isConfirmingForget = false
    @State private var timelineSearchText = ""
    @State private var isSearchingTimeline = false

    private static let tabTitles = ["What she knows", "Timeline", "Tools and privacy"]

    var body: some View {
        VStack(spacing: 0) {
            HomePageHeader(title: "Brain") {
                if selectedTabIndex == 1 {
                    if isSearchingTimeline {
                        TextField("Search the timeline", text: $timelineSearchText)
                            .textFieldStyle(HomeMoreFieldStyle())
                            .frame(width: 180)
                    }
                    DottieIconButton(systemImageName: "magnifyingglass", helpText: "Search") {
                        isSearchingTimeline.toggle()
                        if !isSearchingTimeline { timelineSearchText = "" }
                    }
                }
                DottieSegmentedControl(segmentTitles: Self.tabTitles, selectedSegmentIndex: $selectedTabIndex)
                    .fixedSize()
            }
            switch selectedTabIndex {
            case 1:
                timelineTab
            case 2:
                toolsAndPrivacyTab
            default:
                whatSheKnowsTab
            }
        }
        .onAppear {
            editedMCPJSON = brain.mcpServersJSON.isEmpty
                ? "{\n  \"mcpServers\": {\n  }\n}"
                : brain.mcpServersJSON
        }
        .sheet(isPresented: $isEditingProfile) { profileEditorSheet }
        .sheet(isPresented: $isEditingToolsJSON) { toolsJSONSheet }
        .alert("Forget everything?", isPresented: $isConfirmingForget) {
            Button("Forget", role: .destructive) { DottieForgetting.forgetEverythingLearned(brain: brain) }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Deletes every memory, the timeline, the notes about you, everything learned about your apps and the records of past jobs. Your conversation, Smart Replays, skills, shared folders and tools stay.")
        }
    }

    // MARK: - What she knows

    private var whatSheKnowsTab: some View {
        HomeMorePageColumn {
            let factCards = HomeMorePagesPlan.factCards(fromProfile: brain.profileText)
            if factCards.isEmpty {
                DottieEmptyState(
                    message: "Nothing yet",
                    detail: "Dottie writes notes here as you talk to her. Or tell her: \u{201C}remember that I\u{2019}m vegetarian\u{201D}."
                )
            } else {
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 16, alignment: .top), GridItem(.flexible(), spacing: 16, alignment: .top)], spacing: 16) {
                    ForEach(factCards, id: \.title) { factCard in
                        factCardView(factCard)
                    }
                }
            }
            HStack(spacing: 8) {
                DottieKitButton(title: "Tell Dottie something", systemImageName: "plus", kind: .secondary) {
                    editedProfile = brain.profileText
                    isEditingProfile = true
                }
                Text(brain.isUpdatingProfile ? "Updating\u{2026}" : "Or just say \u{201C}remember that I\u{2019}m vegetarian\u{201D}.")
                    .dottieTextStyle(.caption)
                    .foregroundColor(DS.Colors.textTertiary)
            }
            HomeMoreGroup(title: "Your routines") {
                DottieHabitsSection(habits: DottieHabits.shared)
            }
        }
    }

    private func factCardView(_ factCard: HomeMorePagesPlan.FactCard) -> some View {
        HomeMoreCard(padding: EdgeInsets(top: 10, leading: 14, bottom: 14, trailing: 10)) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    Image(systemName: Self.symbolName(forFactCardTitled: factCard.title))
                        .font(.system(size: 13))
                        .foregroundColor(DS.Colors.textSecondary)
                    Text(factCard.title)
                        .dottieTextStyle(.bodyEmphasised)
                        .foregroundColor(DS.Colors.textPrimary)
                    Spacer(minLength: 0)
                    Menu {
                        Button("Edit") {
                            editedProfile = brain.profileText
                            isEditingProfile = true
                        }
                        Button("Forget", role: .destructive) {
                            brain.saveProfile(HomeMorePagesPlan.profileRemovingCard(titled: factCard.title, from: brain.profileText))
                        }
                    } label: {
                        Image(systemName: "ellipsis")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundColor(DS.Colors.textTertiary)
                            .frame(width: 22, height: 22)
                    }
                    .menuStyle(.borderlessButton)
                    .menuIndicator(.hidden)
                    .fixedSize()
                    .help("Edit or forget")
                    .pointerCursor()
                }
                ForEach(Array(factCard.lines.enumerated()), id: \.offset) { _, factLine in
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Circle()
                            .fill(DS.Colors.textTertiary)
                            .frame(width: 4, height: 4)
                            .alignmentGuide(.firstTextBaseline) { dimensions in dimensions[.bottom] + 4 }
                        Text(factLine)
                            .dottieTextStyle(.body)
                            .foregroundColor(DS.Colors.textPrimary)
                            .textSelection(.enabled)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
    }

    /// A symbol for a card by what its heading talks about.
    private static func symbolName(forFactCardTitled cardTitle: String) -> String {
        let lowercasedTitle = cardTitle.lowercased()
        if lowercasedTitle.contains("answer") || lowercasedTitle.contains("like") || lowercasedTitle.contains("prefer") { return "bubble.left" }
        if lowercasedTitle.contains("project") || lowercasedTitle.contains("work") { return "folder" }
        if lowercasedTitle.contains("app") || lowercasedTitle.contains("tool") { return "square.grid.2x2" }
        if lowercasedTitle.contains("goal") { return "star" }
        return "person"
    }

    private var profileEditorSheet: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("What Dottie knows about you")
                .dottieTextStyle(.headline)
                .foregroundColor(DS.Colors.textPrimary)
            Text("Start a card with a heading (# Goals) and put one fact on each line.")
                .dottieTextStyle(.caption)
                .foregroundColor(DS.Colors.textTertiary)
            HomeMoreTextBox(text: $editedProfile, placeholder: "# About you\n- Goes by Sam", minimumHeight: 260)
            HStack(spacing: 8) {
                Spacer()
                DottieKitButton(title: "Cancel", kind: .secondary) { isEditingProfile = false }
                DottieKitButton(title: "Save", kind: .primary) {
                    brain.saveProfile(editedProfile)
                    isEditingProfile = false
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 520)
    }

    // MARK: - Timeline

    private var timelineTab: some View {
        HomeMorePageColumn(contentWidth: 720) {
            DottieEpisodeTimeline(memory: DottieEpisodicMemory.shared, searchText: timelineSearchText)
            HomeMoreGroup(title: "Latest memories") {
                if brain.recentMemories.isEmpty {
                    HomeMoreRow(title: "Nothing remembered yet.", trailing: { EmptyView() })
                }
                ForEach(Array(brain.recentMemories.suffix(25).reversed().enumerated()), id: \.element.id) { memoryIndex, memory in
                    if memoryIndex > 0 { HomeMoreRowDivider() }
                    HomeMoreRow(
                        title: memory.text,
                        subtitle: "\(memory.kind.rawValue) · \(HomeMorePagesPlan.shortDayLabel(for: memory.date, now: Date(), includesTimeToday: true))",
                        trailing: { EmptyView() }
                    )
                    .textSelection(.enabled)
                }
            }
        }
    }

    // MARK: - Tools and privacy

    private var toolsAndPrivacyTab: some View {
        HomeMorePageColumn(contentWidth: 720) {
            DottieScreenMemorySettings(brain: brain, screenMemory: DottieEpisodicMemory.shared.screenMemory, habits: DottieHabits.shared)

            HomeMoreGroup(title: "Folders the brain can read") {
                ForEach(Array(brain.folderPaths.enumerated()), id: \.element) { folderIndex, folderPath in
                    if folderIndex > 0 { HomeMoreRowDivider() }
                    HomeMoreRow(
                        title: (folderPath as NSString).abbreviatingWithTildeInPath,
                        leading: { HomeMoreIconTile(systemImageName: "folder", size: 28) },
                        trailing: {
                            DottieIconButton(systemImageName: "xmark", helpText: "Remove folder") {
                                brain.removeFolder(folderPath)
                            }
                        }
                    )
                }
                if !brain.folderPaths.isEmpty { HomeMoreRowDivider() }
                Button(action: chooseFolder) {
                    HomeMoreRow(title: "Add a folder\u{2026}", leading: { HomeMoreIconTile(systemImageName: "plus", size: 28) })
                        .contentShape(Rectangle())
                }
                .buttonStyle(DottiePressableStyle())
                .pointerCursor()
            }

            let toolSummaries = HomeMorePagesPlan.toolServerSummaries(fromJSON: brain.mcpServersJSON)
            HomeMoreGroup(title: "Tools (MCP servers)", subtitle: "The brain and every Dot can use these on their next task. Keys stay hidden and live in the Keychain.") {
                if toolSummaries.isEmpty {
                    HomeMoreRow(title: "No tools yet", subtitle: "Add one with Paste JSON, or connect apps in Connections.", trailing: { EmptyView() })
                }
                ForEach(Array(toolSummaries.enumerated()), id: \.element.name) { toolIndex, toolSummary in
                    if toolIndex > 0 { HomeMoreRowDivider() }
                    HomeMoreRow(
                        title: toolSummary.name,
                        subtitle: HomeMorePagesPlan.toolServerSubtitle(toolSummary),
                        leading: { HomeMoreIconTile(systemImageName: "chevron.left.forwardslash.chevron.right", size: 28, colourFamily: DotPalette.sky) },
                        trailing: {
                            DottieKitButton(title: "Edit", kind: .secondary) { openToolsJSON() }
                        }
                    )
                }
            }
            HStack(spacing: 8) {
                DottieKitButton(title: "Add a tool", systemImageName: "plus", kind: .secondary) { openToolsJSON() }
                DottieKitButton(title: "Paste JSON", kind: .plain) { openToolsJSON() }
                Spacer()
                DottieKitButton(title: "Forget everything\u{2026}", kind: .destructive) { isConfirmingForget = true }
            }
        }
    }

    private func openToolsJSON() {
        editedMCPJSON = brain.mcpServersJSON.isEmpty ? "{\n  \"mcpServers\": {\n  }\n}" : brain.mcpServersJSON
        mcpMessage = nil
        isEditingToolsJSON = true
    }

    /// The servers' JSON, the same shape other MCP apps use. It's the one
    /// place a key can be seen, because the user is the one typing it.
    private var toolsJSONSheet: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Tools (MCP servers)")
                .dottieTextStyle(.headline)
                .foregroundColor(DS.Colors.textPrimary)
            Text("Paste servers in the usual mcpServers JSON. Once saved, keys only show as set.")
                .dottieTextStyle(.caption)
                .foregroundColor(DS.Colors.textTertiary)
            HomeMoreTextBox(text: $editedMCPJSON, placeholder: "{ \"mcpServers\": { } }", minimumHeight: 240, usesMonospacedFont: true)
            HStack(spacing: 8) {
                if let mcpMessage {
                    Text(mcpMessage)
                        .dottieTextStyle(.caption)
                        .foregroundColor(DS.Colors.textTertiary)
                }
                Spacer()
                DottieKitButton(title: "Cancel", kind: .secondary) { isEditingToolsJSON = false }
                DottieKitButton(title: "Save", kind: .primary) {
                    if let problem = brain.saveMCPServersJSON(editedMCPJSON) {
                        mcpMessage = problem
                    } else {
                        isEditingToolsJSON = false
                    }
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 560)
    }

    private func chooseFolder() {
        let openPanel = NSOpenPanel()
        openPanel.canChooseDirectories = true
        openPanel.canChooseFiles = false
        openPanel.allowsMultipleSelection = true
        openPanel.prompt = "Share with Brain"
        guard openPanel.runModal() == .OK else { return }
        for folderURL in openPanel.urls {
            brain.addFolder(folderURL)
        }
    }
}

/// The routines Dottie noticed or was told, each a row with a way to
/// forget it (the switch for noticing them is in Tools and privacy).
struct DottieHabitsSection: View {
    @ObservedObject var habits: DottieHabits

    var body: some View {
        if habits.habits.isEmpty {
            HomeMoreRow(
                title: "None yet",
                subtitle: habits.isNoticingEnabled
                    ? "You can also tell Dottie one: \u{201C}I go to the gym Mondays at 6.\u{201D}"
                    : "Noticing routines is off (Tools and privacy). You can still tell Dottie one.",
                trailing: { EmptyView() }
            )
        }
        ForEach(Array(habits.habits.enumerated()), id: \.element.id) { habitIndex, habit in
            if habitIndex > 0 { HomeMoreRowDivider() }
            HomeMoreRow(
                title: habit.sentence,
                leading: {
                    Image(systemName: habit.source == .told ? "text.bubble" : "clock.arrow.circlepath")
                        .font(.system(size: 13))
                        .foregroundColor(DS.Colors.textTertiary)
                        .frame(width: 20)
                },
                trailing: {
                    DottieIconButton(systemImageName: "xmark", helpText: "Forget this routine") {
                        habits.forget(habit)
                    }
                }
            )
        }
    }
}
