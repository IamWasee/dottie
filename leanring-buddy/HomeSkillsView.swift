//
//  HomeSkillsView.swift
//  leanring-buddy
//
//  Home → Skills in the revamp's design (design step 5, 60-skills.js and
//  62-skills-tabs.js): a marketplace of things that give Dottie and the
//  Dots new abilities. Discover has search, All / Skills / Connectors /
//  Tools, categories, three featured cards and a grid with Add or Added;
//  a card opens its details (HomeSkillsSheets.swift). Installed lists what
//  was added with the Dots that use each skill. Made by me has the user's
//  skills and the how-tos learned by watching, with New skill, Let Dottie
//  write one and Add a skill folder. Skills are stored by
//  ClickySkillLibrary, connectors by DottieToolsStore, tools by
//  DottieCLIToolsManager.
//

import AppKit
import SwiftUI

struct HomeSkillsView: View {
    @ObservedObject var companionManager: CompanionManager
    @ObservedObject var clickyRoster: ClickyRoster
    @ObservedObject var skillLibrary: ClickySkillLibrary
    @ObservedObject private var toolsStore = DottieToolsStore.shared
    @ObservedObject private var commandLineTools = DottieCLIToolsManager.shared

    @State private var selectedTabIndex = 0
    @State private var searchText = ""
    @State private var kindFilter: HomeSkillsPlan.KindFilter = .all
    @State private var selectedCategory: HomeSkillsPlan.Category?
    @State private var sortOrder: HomeSkillsPlan.SortOrder = .popular
    @State private var itemShownInDetail: HomeSkillsPlan.Item?
    @State private var isShowingNewSkillSheet = false
    @State private var skillDescriptionForDottie: String?
    @State private var problemTextByItemID: [String: String] = [:]
    @State private var importProblemText: String?

    var body: some View {
        VStack(spacing: 0) {
            HomePageHeader(title: "Skills") {
                DottieSegmentedControl(segmentTitles: ["Discover", "Installed", "Made by me"], selectedSegmentIndex: $selectedTabIndex)
                    .frame(width: 300)
                if selectedTabIndex == 0 {
                    Menu {
                        ForEach(HomeSkillsPlan.SortOrder.allCases, id: \.self) { sortChoice in
                            Button(sortChoice.title) { sortOrder = sortChoice }
                        }
                    } label: {
                        Text(sortOrder.title)
                    }
                    .menuStyle(.borderlessButton)
                    .fixedSize()
                    .pointerCursor()
                    .help("Sort")
                }
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    switch selectedTabIndex {
                    case 1: installedTab
                    case 2: madeByMeTab
                    default: discoverTab
                    }
                }
                .padding(.horizontal, 24)
                .padding(.top, 20)
                .padding(.bottom, 24)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear {
            skillLibrary.reload()
            toolsStore.refreshStatuses()
        }
        .task { await commandLineTools.refresh() }
        .sheet(item: $itemShownInDetail) { shownItem in
            HomeSkillDetailSheet(
                item: shownItem,
                clickyRoster: clickyRoster,
                isAdded: isAdded(shownItem),
                isBusy: isBusy(shownItem),
                problemText: problemTextByItemID[shownItem.id],
                onAdd: { add(shownItem) },
                onRemove: { remove(shownItem) },
                onClose: { itemShownInDetail = nil }
            )
        }
        .sheet(isPresented: $isShowingNewSkillSheet) {
            HomeNewSkillSheet(clickyRoster: clickyRoster, skillLibrary: skillLibrary) { _ in
                isShowingNewSkillSheet = false
            }
        }
        .sheet(item: Binding(
            get: { skillDescriptionForDottie.map { HomeSkillWriteRequest(startingText: $0) } },
            set: { if $0 == nil { skillDescriptionForDottie = nil } }
        )) { writeRequest in
            HomeLetDottieWriteSkillSheet(startingText: writeRequest.startingText) { finalDescription in
                skillDescriptionForDottie = nil
                if let finalDescription {
                    _ = companionManager.startClickyTask(clickyName: nil, taskText: HomeSkillsPlan.writeSkillTaskText(describing: finalDescription))
                }
            }
        }
        .alert("Couldn't add that skill", isPresented: Binding(
            get: { importProblemText != nil },
            set: { if !$0 { importProblemText = nil } }
        )) {
            Button("OK") { importProblemText = nil }
        } message: {
            Text(importProblemText ?? "")
        }
    }

    // MARK: - The catalog

    /// Dottie's starter skills, the user's own skills, then every connector and tool.
    private var allItems: [HomeSkillsPlan.Item] {
        let starterItems = DottieStarterSkills.all.map(HomeSkillsPlan.item(for:))
        let starterSkillNames = Set(DottieStarterSkills.all.map(\.skillName))
        let ownSkillItems = skillLibrary.skills
            .filter { !starterSkillNames.contains($0.name) }
            .map { HomeSkillsPlan.item(forLibrarySkillNamed: $0.name, description: $0.description) }
        let connectorItems = DottieMCPPresets.all.map { preset in
            HomeSkillsPlan.item(forConnectorPresetID: preset.id, title: preset.title, summary: preset.summary,
                                symbolName: preset.symbolName, needsKey: preset.needsKey,
                                signsInInTheBrowser: preset.config.args.contains { $0.hasPrefix("mcp-remote") },
                                launcher: preset.launcher)
        }
        let toolItems = DottieCLICatalog.all.map { tool in
            HomeSkillsPlan.item(forCommandLineToolID: tool.id, title: tool.title, summary: tool.summary)
        }
        return starterItems + ownSkillItems + connectorItems + toolItems
    }

    func isAdded(_ item: HomeSkillsPlan.Item) -> Bool {
        switch item.source {
        case .starterSkill(let skillName), .librarySkill(let skillName):
            return skillLibrary.skill(named: skillName) != nil
        case .connectorPreset(let presetID):
            return toolsStore.config(for: presetID) != nil
        case .commandLineTool(let toolID):
            return commandLineTools.installedToolIDs.contains(toolID)
        }
    }

    private func isBusy(_ item: HomeSkillsPlan.Item) -> Bool {
        if case .commandLineTool(let toolID) = item.source { return commandLineTools.installProgress[toolID] != nil }
        return false
    }

    func add(_ item: HomeSkillsPlan.Item) {
        problemTextByItemID[item.id] = nil
        switch item.source {
        case .starterSkill(let skillName):
            guard let starterSkill = DottieStarterSkills.starterSkill(named: skillName) else { return }
            do {
                let createdSkill = try skillLibrary.createSkill(displayName: starterSkill.displayName,
                                                                description: starterSkill.whenToUse,
                                                                instructions: starterSkill.instructions)
                clickyRoster.enableSkillForAllAgents(createdSkill.name)
                ClickyAnalytics.trackSkillChanged(action: "added_from_marketplace")
            } catch {
                problemTextByItemID[item.id] = error.localizedDescription
            }
        case .librarySkill:
            break
        case .connectorPreset(let presetID):
            guard let preset = DottieMCPPresets.preset(withID: presetID) else { return }
            if preset.fields.contains(where: { !$0.isOptional }) {
                // Keys, folders and addresses are typed in the Connections setup.
                itemShownInDetail = nil
                DottieHomeNavigator.shared.requestedSection = .connections
                return
            }
            if let problemText = toolsStore.addPreset(preset, values: [:], folders: [:]) {
                problemTextByItemID[item.id] = problemText
            }
        case .commandLineTool(let toolID):
            guard let tool = DottieCLICatalog.tool(withID: toolID) else { return }
            if !commandLineTools.isHomebrewInstalled {
                problemTextByItemID[item.id] = "Needs Homebrew first. Settings has a button that installs it."
                return
            }
            Task {
                await commandLineTools.install(tool)
                if !commandLineTools.isInstalled(tool) {
                    problemTextByItemID[item.id] = commandLineTools.lastProblem ?? "Couldn't install \(tool.title)."
                }
            }
        }
    }

    func remove(_ item: HomeSkillsPlan.Item) {
        switch item.source {
        case .starterSkill(let skillName), .librarySkill(let skillName):
            if let skill = skillLibrary.skill(named: skillName) { clickyRoster.deleteSkill(skill) }
        case .connectorPreset(let presetID):
            toolsStore.remove(presetID)
        case .commandLineTool:
            break
        }
        itemShownInDetail = nil
    }

    // MARK: - Discover

    @ViewBuilder
    private var discoverTab: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 13))
                .foregroundColor(DS.Colors.textTertiary)
            TextField("Search skills, connectors and tools", text: $searchText)
                .textFieldStyle(.plain)
                .dottieTextStyle(.body)
        }
        .padding(.horizontal, 10)
        .frame(height: 32)
        .background(RoundedRectangle(cornerRadius: DSRadius.medium, style: .continuous).fill(DS.Colors.surface1))
        .overlay(RoundedRectangle(cornerRadius: DSRadius.medium, style: .continuous)
            .stroke(searchText.isEmpty ? DS.Colors.borderSubtle : DS.Colors.accent, lineWidth: 1))

        HStack(spacing: 6) {
            ForEach(HomeSkillsPlan.KindFilter.allCases, id: \.self) { chipFilter in
                DottieChip(title: chipFilter.title, isSelected: kindFilter == chipFilter) { kindFilter = chipFilter }
            }
        }
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 14) {
                ForEach(HomeSkillsPlan.Category.allCases, id: \.self) { category in
                    Button {
                        selectedCategory = selectedCategory == category ? nil : category
                    } label: {
                        Text(category.rawValue)
                            .dottieTextStyle(selectedCategory == category ? .bodyEmphasised : .body)
                            .foregroundColor(selectedCategory == category ? DS.Colors.accentText : DS.Colors.textSecondary)
                    }
                    .buttonStyle(DottiePressableStyle())
                    .pointerCursor()
                }
            }
        }

        let catalogItems = allItems
        let shownItems = HomeSkillsPlan.sorted(
            HomeSkillsPlan.items(catalogItems, kindFilter: kindFilter, category: selectedCategory, searchText: searchText),
            by: sortOrder
        )
        let isNarrowed = !searchText.isEmpty || kindFilter != .all || selectedCategory != nil
        if shownItems.isEmpty {
            emptySearch
        } else {
            if !isNarrowed {
                Text("Featured")
                    .dottieTextStyle(.headline)
                    .foregroundColor(DS.Colors.textPrimary)
                    .padding(.top, 6)
                LazyVGrid(columns: Self.gridColumns, alignment: .leading, spacing: 16) {
                    ForEach(Array(HomeSkillsPlan.featuredItems(catalogItems).enumerated()), id: \.element.id) { order, featuredItem in
                        card(featuredItem, isFeatured: true)
                            .dottieHoverLift()
                            .dottieAppear(order: order)
                    }
                }
            }
            Text(isNarrowed ? "\(shownItems.count) found" : "Everything")
                .dottieTextStyle(.headline)
                .foregroundColor(DS.Colors.textPrimary)
                .padding(.top, 6)
            LazyVGrid(columns: Self.gridColumns, alignment: .leading, spacing: 16) {
                ForEach(Array(shownItems.filter { isNarrowed || !$0.isFeatured }.enumerated()), id: \.element.id) { order, shownItem in
                    card(shownItem, isFeatured: false)
                        .dottieHoverLift()
                        .dottieAppear(order: order)
                }
            }
        }
    }

    /// Three columns at 1100 pt, two at 900.
    private static let gridColumns = [GridItem(.adaptive(minimum: 250), spacing: 16, alignment: .top)]

    private func card(_ item: HomeSkillsPlan.Item, isFeatured: Bool) -> some View {
        HomeSkillCard(
            item: item,
            isFeatured: isFeatured,
            isAdded: isAdded(item),
            isBusy: isBusy(item),
            problemText: problemTextByItemID[item.id],
            onOpen: { itemShownInDetail = item },
            onAdd: { add(item) }
        )
    }

    private var emptySearch: some View {
        DottieEmptyState(
            message: searchText.isEmpty ? "Nothing here yet" : "No skills match \u{201C}\(searchText)\u{201D}",
            detail: "Dottie can write a skill for it from a short description.",
            actionTitle: "Ask Dottie to make one",
            actionSystemImageName: "sparkles",
            action: { skillDescriptionForDottie = searchText }
        )
        .padding(.top, 80)
    }

    // MARK: - Installed

    @ViewBuilder
    private var installedTab: some View {
        let addedItems = allItems.filter { isAdded($0) }
        Text(HomeSkillsPlan.installedSummary(addedCount: addedItems.count))
            .dottieTextStyle(.caption)
            .foregroundColor(DS.Colors.textTertiary)
        if addedItems.isEmpty {
            Text("Nothing added yet. Add skills, connectors and tools from Discover.")
                .dottieTextStyle(.body)
                .foregroundColor(DS.Colors.textSecondary)
                .padding(.top, 8)
        }
        ForEach(addedItems) { addedItem in
            listRow(addedItem)
        }
        if addedItems.contains(where: { $0.kind == .skill }) && !clickyRoster.agents.isEmpty {
            Text("Click a Dot\u{2019}s logo to give it the skill or take it away.")
                .dottieTextStyle(.caption)
                .foregroundColor(DS.Colors.textTertiary)
        }
    }

    // MARK: - Made by me

    @ViewBuilder
    private var madeByMeTab: some View {
        HStack(spacing: 8) {
            DottieKitButton(title: "New skill", systemImageName: "plus", kind: .primary) { isShowingNewSkillSheet = true }
            DottieKitButton(title: "Let Dottie write one", systemImageName: "sparkles") { skillDescriptionForDottie = "" }
            DottieKitButton(title: "Add a skill folder", systemImageName: "folder", kind: .plain) { importSkillFolder() }
            Spacer()
            DottieKitButton(title: "Show in Finder", kind: .plain) { skillLibrary.revealLibraryInFinder() }
        }
        let starterSkillNames = Set(DottieStarterSkills.all.map(\.skillName))
        let ownSkills = skillLibrary.skills.filter { !starterSkillNames.contains($0.name) }
        let watchedSkills = ownSkills.filter { HomeSkillsPlan.isLearnedByWatching(skillName: $0.name) }
        let madeSkills = ownSkills.filter { !HomeSkillsPlan.isLearnedByWatching(skillName: $0.name) }
        if ownSkills.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                Text("No skills of your own yet")
                    .dottieTextStyle(.bodyEmphasised)
                    .foregroundColor(DS.Colors.textPrimary)
                Text("A skill is a how-to a Dot follows when a task calls for it, like your report format or the steps of a weekly chore. Make one, let Dottie write it, or show Dottie a job with \u{201C}watch me\u{201D} and it becomes a skill by itself.")
                    .dottieTextStyle(.body)
                    .foregroundColor(DS.Colors.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.top, 10)
        }
        if !watchedSkills.isEmpty {
            Text("Learned by watching")
                .dottieTextStyle(.headline)
                .foregroundColor(DS.Colors.textPrimary)
                .padding(.top, 6)
            ForEach(watchedSkills) { watchedSkill in
                listRow(HomeSkillsPlan.item(forLibrarySkillNamed: watchedSkill.name, description: watchedSkill.description))
            }
        }
        if !madeSkills.isEmpty {
            Text("Made by you")
                .dottieTextStyle(.headline)
                .foregroundColor(DS.Colors.textPrimary)
                .padding(.top, 6)
            ForEach(madeSkills) { madeSkill in
                listRow(HomeSkillsPlan.item(forLibrarySkillNamed: madeSkill.name, description: madeSkill.description))
            }
        }
    }

    // MARK: - Rows

    private func listRow(_ item: HomeSkillsPlan.Item) -> some View {
        HStack(spacing: 12) {
            HomeSkillIcon(item: item, size: 36)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.name)
                    .dottieTextStyle(.bodyEmphasised)
                    .foregroundColor(DS.Colors.textPrimary)
                    .lineLimit(1)
                Text(rowSubtitle(item))
                    .dottieTextStyle(.caption)
                    .foregroundColor(DS.Colors.textTertiary)
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            if item.kind == .skill, let skillName = librarySkillName(of: item) {
                HStack(spacing: 4) {
                    ForEach(clickyRoster.agents) { agent in
                        let isOn = clickyRoster.isSkill(skillName, enabledFor: agent)
                        Button {
                            clickyRoster.setSkill(skillName, enabled: !isOn, forAgentID: agent.id)
                        } label: {
                            DottieDotLogo(identity: clickyRoster.dotIdentity(for: agent), size: 22)
                                .opacity(isOn ? 1 : 0.25)
                        }
                        .buttonStyle(DottiePressableStyle())
                        .pointerCursor()
                        .help(isOn ? "\(agent.name) uses it. Click to take it away." : "Give it to \(agent.name)")
                    }
                }
            }
            if item.maker == .you, let skillName = librarySkillName(of: item), let skill = skillLibrary.skill(named: skillName) {
                DottieKitButton(title: "Edit", kind: .plain) { NSWorkspace.shared.open(skill.skillFileURL) }
                    .help("Opens its SKILL.md in your text editor")
            }
            Menu {
                Button("Details") { itemShownInDetail = item }
                if let skillName = librarySkillName(of: item), let skill = skillLibrary.skill(named: skillName) {
                    Button("Show in Finder") { skillLibrary.revealInFinder(skill) }
                }
                if item.kind != .tool {
                    Divider()
                    Button("Remove", role: .destructive) { remove(item) }
                }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(DS.Colors.textSecondary)
                    .frame(width: 24, height: 24)
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .pointerCursor()
            .help("More")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(RoundedRectangle(cornerRadius: DSRadius.large, style: .continuous).stroke(DS.Colors.borderSubtle, lineWidth: 1))
        .contentShape(Rectangle())
        .onTapGesture { itemShownInDetail = item }
    }

    private func librarySkillName(of item: HomeSkillsPlan.Item) -> String? {
        switch item.source {
        case .starterSkill(let skillName), .librarySkill(let skillName): return skillName
        case .connectorPreset, .commandLineTool: return nil
        }
    }

    private func rowSubtitle(_ item: HomeSkillsPlan.Item) -> String {
        guard let skillName = librarySkillName(of: item) else { return item.makerLine }
        let usingDotCount = clickyRoster.agents.filter { clickyRoster.isSkill(skillName, enabledFor: $0) }.count
        let usageLine = HomeSkillsPlan.usageLine(usingDotCount: usingDotCount, totalDotCount: clickyRoster.agents.count)
        let makerText = HomeSkillsPlan.isLearnedByWatching(skillName: skillName) ? "by you \u{00B7} learned by watching" : item.maker.title
        return "\(makerText) \u{00B7} \(usageLine)"
    }

    // MARK: - Adding a folder

    private func importSkillFolder() {
        let openPanel = NSOpenPanel()
        openPanel.canChooseDirectories = true
        openPanel.canChooseFiles = false
        openPanel.allowsMultipleSelection = false
        openPanel.prompt = "Add Skill"
        openPanel.message = "Choose a skill folder (one with a SKILL.md file in it), or a folder of skill folders to add them all."
        guard openPanel.runModal() == .OK, let chosenFolderURL = openPanel.url else { return }

        // A folder of skills (no SKILL.md of its own): add every skill in it.
        let isSingleSkillFolder = FileManager.default.fileExists(atPath: chosenFolderURL.appendingPathComponent("SKILL.md").path)
        if !isSingleSkillFolder {
            let folderInstallResult = skillLibrary.installSkills(fromFolder: chosenFolderURL)
            for installedSkill in folderInstallResult.installedSkills {
                clickyRoster.enableSkillForAllAgents(installedSkill.name)
            }
            if !folderInstallResult.installedSkills.isEmpty {
                ClickyAnalytics.trackSkillChanged(action: "imported")
            }
            if folderInstallResult.installedSkills.isEmpty && folderInstallResult.alreadyInstalledSkillNames.isEmpty {
                importProblemText = ClickySkillLibraryError.missingSkillFile.localizedDescription
            } else if !folderInstallResult.failedSkillMessages.isEmpty {
                importProblemText = folderInstallResult.failedSkillMessages.joined(separator: "\n")
            }
            return
        }

        do {
            let importedSkill = try skillLibrary.importSkill(fromFolder: chosenFolderURL)
            clickyRoster.enableSkillForAllAgents(importedSkill.name)
            ClickyAnalytics.trackSkillChanged(action: "imported")
        } catch {
            importProblemText = error.localizedDescription
        }
    }
}

/// The text a "Let Dottie write one" sheet starts with (the search, or nothing).
struct HomeSkillWriteRequest: Identifiable {
    let startingText: String
    var id: String { startingText }
}

/// A skill's icon: its symbol on a tile in its colour family's tone 4.
struct HomeSkillIcon: View {
    let item: HomeSkillsPlan.Item
    let size: CGFloat

    var body: some View {
        let colourFamilyIndex = HomeConversationSectionsPlan.tileColourFamilyIndex(forName: item.name, familyCount: DotPalette.all.count)
        RoundedRectangle(cornerRadius: (size * 0.24).rounded(), style: .continuous)
            .fill(DotPalette.all[colourFamilyIndex][3])
            .frame(width: size, height: size)
            .overlay(
                Image(systemName: item.symbolName)
                    .font(.system(size: (size * 0.45).rounded(), weight: .semibold))
                    .foregroundColor(.white)
            )
    }
}

/// A card in Discover: icon, name, maker, one line, a badge, and Add or Added.
private struct HomeSkillCard: View {
    let item: HomeSkillsPlan.Item
    let isFeatured: Bool
    let isAdded: Bool
    let isBusy: Bool
    let problemText: String?
    let onOpen: () -> Void
    let onAdd: () -> Void
    @State private var isHovered = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 12) {
                HomeSkillIcon(item: item, size: isFeatured ? 48 : 40)
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.name)
                        .dottieTextStyle(isFeatured ? .headline : .bodyEmphasised)
                        .foregroundColor(DS.Colors.textPrimary)
                        .lineLimit(2)
                    Text(item.makerLine)
                        .dottieTextStyle(.caption)
                        .foregroundColor(DS.Colors.textTertiary)
                }
                Spacer(minLength: 0)
            }
            Text(item.summary)
                .dottieTextStyle(.body)
                .foregroundColor(DS.Colors.textSecondary)
                .lineLimit(2)
                .frame(maxWidth: .infinity, minHeight: 34, alignment: .topLeading)
            HStack(spacing: 8) {
                if let problemText {
                    Label("Couldn\u{2019}t add", systemImage: "exclamationmark.triangle")
                        .dottieTextStyle(.caption)
                        .foregroundColor(DS.Colors.destructiveText)
                        .help(problemText)
                } else if let badgeText = item.badgeText {
                    DottieBadge(title: badgeText)
                }
                Spacer(minLength: 0)
                if isBusy {
                    ProgressView().controlSize(.small)
                } else if isAdded {
                    Label("Added", systemImage: "checkmark")
                        .dottieTextStyle(.captionEmphasised)
                        .foregroundColor(DS.Colors.success)
                } else {
                    DottieKitButton(title: problemText == nil ? "Add" : "Retry",
                                    systemImageName: problemText == nil ? "plus" : "arrow.clockwise", action: onAdd)
                }
            }
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: DSRadius.extraLarge, style: .continuous)
            .fill(isFeatured ? DS.Colors.surface1 : (isHovered ? DS.Colors.surface1 : DS.Colors.background)))
        .overlay(RoundedRectangle(cornerRadius: DSRadius.extraLarge, style: .continuous)
            .stroke(problemText == nil ? DS.Colors.borderSubtle : DS.Colors.destructiveText, lineWidth: 1))
        .contentShape(Rectangle())
        .onTapGesture(perform: onOpen)
        .onHover { isHovered = $0 }
        .pointerCursor()
    }
}
