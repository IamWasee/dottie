//
//  HomeSpaceRootView.swift
//  leanring-buddy
//
//  Clicky's Home window: the conversation so far, background Clickys, their
//  skills and settings, in one place.
//  HomeWindowManager at the bottom owns the NSWindow.
//

import AppKit
import SwiftUI

struct HomeSpaceRootView: View {
    enum HomeSection: String, CaseIterable, Identifiable {
        case conversation = "Conversation"
        case appsSheKnows = "Apps she knows"
        case notesAndDrawings = "Notes and drawings"
        case connections = "Connections"
        case clickys = "Dots"
        case skills = "Skills"
        case projects = "Projects"
        case code = "Code"
        case pictures = "Pictures"
        case smartReplays = "Smart Replays"
        case smartHome = "Smart Home"
        /// Shown as Connections in the revamp's sidebar; kept so older
        /// requests ("open Tools") still land on the same page.
        case tools = "Tools"
        case brain = "Brain"
        case meetings = "Meetings"
        case phone = "Phone"
        case profile = "Profile"
        /// Not a sidebar page any more: the gear beside the account row
        /// opens the Settings window (DottieSettingsWindow).
        case settings = "Settings"
        /// The secret tab (DottieAdminMode). Left out of allCases so nothing
        /// that lists Home's pages (Dottie's about_me, the walkthrough) can
        /// give it away.
        case admin = "Admin"

        static var allCases: [HomeSection] {
            [.conversation, .appsSheKnows, .notesAndDrawings, .connections, .clickys, .skills,
             .projects, .code, .pictures, .smartReplays, .smartHome, .brain, .meetings, .phone, .profile, .settings]
        }

        var id: String { rawValue }

        /// The sidebar row that shows this page: Tools lives under
        /// Connections now, everything else is its own row.
        var shownInSidebarAs: HomeSection {
            self == .tools ? .connections : self
        }

        var symbolName: String {
            switch self {
            case .conversation: return "bubble.left.and.bubble.right"
            case .appsSheKnows: return "square.grid.2x2"
            case .notesAndDrawings: return "pencil.and.outline"
            case .connections: return "link"
            case .clickys: return "circle.grid.2x2"
            case .projects: return "folder"
            case .code: return "chevron.left.forwardslash.chevron.right"
            case .pictures: return "photo.on.rectangle.angled"
            case .smartReplays: return "arrow.counterclockwise.circle"
            case .smartHome: return "house"
            case .skills: return "sparkles"
            case .tools: return "wrench.and.screwdriver"
            case .brain: return "brain.head.profile"
            case .meetings: return "waveform"
            case .phone: return "iphone"
            case .profile: return "star"
            case .settings: return "gearshape"
            case .admin: return "checkmark.shield"
            }
        }
    }

    /// The pages under the collapsible "More" row (Wasee, 9 Dec;
    /// `MORE_PAGES` in 35-home-kit.js), nested under it. Admin is last and
    /// only once the secret phrase unlocked it.
    static var moreSections: [HomeSection] {
        HomeMorePagesPlan.morePageTitles(adminIsUnlocked: DottieAdminMode.isUnlockedInDefaults)
            .compactMap { HomeSection(rawValue: $0) }
    }

    /// One row of the sidebar's page list, top to bottom
    /// (design/figma-builder/src/35-home-kit.js, homeWindow).
    enum SidebarLayoutRow {
        case page(HomeSection, isNested: Bool)
        /// The 8 pt gap after Connections and before More.
        case groupGap
        /// The folding "More" row.
        case moreHeader

        var height: CGFloat {
            switch self {
            case .page(_, let isNested): return isNested ? HomeSpaceRootView.sidebarNestedRowHeight : HomeSpaceRootView.sidebarRowHeight
            case .groupGap: return HomeSpaceRootView.sidebarGroupGap
            case .moreHeader: return HomeSpaceRootView.sidebarRowHeight
            }
        }
    }

    /// Conversation with Apps she knows, Notes and drawings and Connections
    /// nested under it, then Dots and Skills (Wasee, 4 Dec), then More.
    static func sidebarLayoutRows(showsMoreSections: Bool) -> [SidebarLayoutRow] {
        var layoutRows: [SidebarLayoutRow] = [
            .page(.conversation, isNested: false),
            .page(.appsSheKnows, isNested: true),
            .page(.notesAndDrawings, isNested: true),
            .page(.connections, isNested: true),
            .groupGap,
            .page(.clickys, isNested: false),
            .page(.skills, isNested: false),
            .groupGap,
            .moreHeader
        ]
        if showsMoreSections {
            layoutRows += moreSections.map { SidebarLayoutRow.page($0, isNested: true) }
        }
        return layoutRows
    }

    // Sidebar layout. DottieSelfKnowledge uses these to point at a row when
    // accessibility can't find it, so the layout below must match them.
    static let sidebarWidth: CGFloat = 220
    /// From the top of the content (under the title bar) to Dottie's name.
    static let sidebarIdentityTopInset: CGFloat = 28
    /// From the top of the content to the first page row.
    static let sidebarNavigationTopInset: CGFloat = 80
    static let sidebarRowHeight: CGFloat = 30
    static let sidebarNestedRowHeight: CGFloat = 28
    static let sidebarRowSpacing: CGFloat = 2
    static let sidebarGroupGap: CGFloat = 8

    /// How far below the top of the window's content a section's sidebar
    /// row starts (with More unfolded), or nil when it has no row.
    static func sidebarRowTopOffset(for section: HomeSection) -> CGFloat? {
        let wantedSection = section.shownInSidebarAs
        var rowTopOffset = sidebarNavigationTopInset
        for layoutRow in sidebarLayoutRows(showsMoreSections: true) {
            if case .page(let rowSection, _) = layoutRow, rowSection == wantedSection {
                return rowTopOffset
            }
            rowTopOffset += layoutRow.height + sidebarRowSpacing
        }
        return nil
    }

    @ObservedObject var companionManager: CompanionManager
    @ObservedObject var conversationStore: ConversationStore
    @ObservedObject var clickyRoster: ClickyRoster
    @ObservedObject private var adminMode = DottieAdminMode.shared
    @State private var selectedSection: HomeSection = .conversation
    /// Whether the user opened "More" themselves. More is also open while
    /// one of its pages shows, and closes again when they pick a page above it.
    @State private var userOpenedMore = false

    private var showsMoreSections: Bool {
        HomeMorePagesPlan.moreIsOpen(
            selectedPageIsUnderMore: Self.moreSections.contains(selectedSection),
            userOpenedMore: userOpenedMore
        )
    }

    var body: some View {
        HStack(spacing: 0) {
            sidebar
            Divider()
            Group {
                switch selectedSection {
                case .conversation, .settings:
                    // Settings opens in its own window, so Home never shows it.
                    HomeConversationView(
                        companionManager: companionManager,
                        conversationStore: conversationStore,
                        shortcutMonitor: companionManager.globalPushToTalkShortcutMonitor
                    )
                case .appsSheKnows:
                    HomeAppsSheKnowsView(companionManager: companionManager)
                case .notesAndDrawings:
                    HomeNotesAndDrawingsView()
                case .connections, .tools:
                    HomeConnectionsView(companionManager: companionManager, phoneBridge: companionManager.phoneBridge)
                case .clickys:
                    HomeClickysView(clickyRoster: clickyRoster)
                case .projects:
                    HomeProjectsView(projects: companionManager.projects, clickyRoster: clickyRoster)
                case .code:
                    HomeCodeView()
                case .pictures:
                    HomePicturesView(imageMemory: companionManager.imageMemory)
                case .smartReplays:
                    HomeSmartReplaysView(smartReplayStore: DottieSmartReplayStore.shared)
                case .smartHome:
                    HomeSmartHomeView(smartHome: companionManager.smartHome)
                case .skills:
                    HomeSkillsView(companionManager: companionManager, clickyRoster: clickyRoster, skillLibrary: clickyRoster.skillLibrary)
                case .brain:
                    HomeBrainView(brain: companionManager.brain)
                case .meetings:
                    HomeMeetingsView(meetingRecorder: companionManager.meetingRecorder)
                case .phone:
                    HomePhoneView(phoneBridge: companionManager.phoneBridge)
                case .profile:
                    HomeProfileView(companionManager: companionManager)
                case .admin:
                    HomeAdminView(companionManager: companionManager)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(DS.Colors.background)
        }
        // Follows the Mac's light or dark appearance, like a built-in app.
        .onReceive(clickyRoster.$agentIDRequestedInHome) { requestedAgentID in
            // The notch asked to show a Dot; HomeClickysView selects it.
            if requestedAgentID != nil {
                selectedSection = .clickys
            }
        }
        .onReceive(DottieHomeNavigator.shared.$requestedSection) { requestedSection in
            // Dottie opened a page herself (about_me open, or a walkthrough).
            guard let requestedSection else { return }
            DottieHomeNavigator.shared.requestedSection = nil
            if requestedSection == .settings {
                companionManager.openSettingsWindow()
                return
            }
            select(requestedSection.shownInSidebarAs)
        }
        .onChange(of: adminMode.isUnlocked) { _, isUnlocked in
            // Locked again from its own page: step off the hidden tab.
            if !isUnlocked && selectedSection == .admin { selectedSection = .profile }
        }
    }

    /// Shows a page, unfolding More first when the page lives there, so its
    /// row is on screen (a walkthrough points at it).
    private func select(_ section: HomeSection) {
        if !Self.moreSections.contains(section) {
            userOpenedMore = false
        }
        selectedSection = section
    }

    /// The revamp's sidebar (35-home-kit.js, homeWindow): Dottie and how
    /// she's doing at the top, the pages, and the account row with the
    /// Settings gear at the bottom.
    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 0) {
            sidebarIdentityRow
                .padding(.leading, 8)
                .padding(.top, Self.sidebarIdentityTopInset)
                .frame(height: Self.sidebarNavigationTopInset, alignment: .top)

            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: Self.sidebarRowSpacing) {
                    ForEach(Array(Self.sidebarLayoutRows(showsMoreSections: showsMoreSections).enumerated()), id: \.offset) { _, layoutRow in
                        sidebarView(for: layoutRow)
                    }
                }
            }

            Spacer(minLength: 8)
            DottieDivider()
                .padding(.horizontal, 2)
            sidebarAccountRow
                .padding(.top, 8)
                .padding(.bottom, 12)
        }
        .padding(.horizontal, 10)
        .frame(width: Self.sidebarWidth)
        .frame(maxHeight: .infinity, alignment: .top)
        // The sidebar's colour runs up under the transparent title bar, as in Finder.
        .background(DS.Colors.surface1.ignoresSafeArea())
    }

    @ViewBuilder
    private func sidebarView(for layoutRow: SidebarLayoutRow) -> some View {
        switch layoutRow {
        case .page(let section, let isNested):
            DottieSidebarItem(
                title: section.rawValue,
                systemImageName: section.symbolName,
                isSelected: selectedSection.shownInSidebarAs == section,
                isNested: isNested,
                countText: section == .clickys && !clickyRoster.agents.isEmpty ? "\(clickyRoster.agents.count)" : nil,
                showsDisclosureChevron: section == .conversation,
                action: { select(section) }
            )
            .accessibilityLabel(Text(section.rawValue))
            .accessibilityAddTraits(selectedSection.shownInSidebarAs == section ? .isSelected : [])
        case .groupGap:
            Color.clear.frame(height: Self.sidebarGroupGap)
        case .moreHeader:
            HomeSidebarMoreRow(isOpen: showsMoreSections) {
                withAnimation(.easeOut(duration: 0.2)) {
                    if showsMoreSections && Self.moreSections.contains(selectedSection) {
                        // Closing More while one of its pages shows goes back to Conversation.
                        userOpenedMore = false
                        selectedSection = .conversation
                    } else {
                        userOpenedMore.toggle()
                    }
                }
            }
        }
    }

    /// Dottie's face and name, with a light for what she's doing now.
    private var sidebarIdentityRow: some View {
        HStack(spacing: 10) {
            DottieEyesBadge(size: 28, cornerRadius: 8)
            VStack(alignment: .leading, spacing: 1) {
                Text("Dottie")
                    .dottieTextStyle(.bodyEmphasised)
                    .foregroundColor(DS.Colors.textPrimary)
                HStack(spacing: 5) {
                    DottieStatusDot(status: sidebarStatus.dot, diameter: 6)
                    Text(sidebarStatus.text)
                        .dottieTextStyle(.caption)
                        .foregroundColor(DS.Colors.textTertiary)
                }
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var sidebarStatus: (dot: DottieStatusDot.Status, text: String) {
        switch companionManager.voiceState {
        case .idle: return (.done, "Ready")
        case .listening: return (.working, "Listening")
        case .processing: return (.working, "Thinking")
        case .responding: return (.working, "Talking")
        }
    }

    /// Who's using Dottie and their plan, with Settings beside it. Accounts
    /// aren't built yet (the accounts plan), so this shows the Mac's own
    /// user name and the Free plan until sign-in arrives.
    private var sidebarAccountRow: some View {
        let userName = NSFullUserName().isEmpty ? "You" : NSFullUserName()
        return HStack(spacing: 10) {
            ZStack {
                Circle().fill(DS.Colors.accentSubtle)
                Text(String(userName.prefix(1)).uppercased())
                    .dottieTextStyle(.bodyEmphasised)
                    .foregroundColor(DS.Colors.accentText)
            }
            .frame(width: 28, height: 28)
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(userName)
                    .dottieTextStyle(.bodyEmphasised)
                    .foregroundColor(DS.Colors.textPrimary)
                    .lineLimit(1)
                HStack(spacing: 6) {
                    Text("Free plan")
                        .dottieTextStyle(.caption)
                        .foregroundColor(DS.Colors.textTertiary)
                    HomeSidebarUpgradeLink {
                        companionManager.openSettingsWindow(showingGroup: DottieSettingsPage.usageGroupTitle)
                    }
                }
            }
            Spacer(minLength: 0)
            DottieIconButton(systemImageName: "gearshape", helpText: "Settings") {
                companionManager.openSettingsWindow()
            }
        }
        .padding(.leading, 8)
        .padding(.trailing, 4)
        .frame(height: 44)
    }
}

/// The folding "More" row under Skills: the pages the revamp hasn't placed yet.
private struct HomeSidebarMoreRow: View {
    let isOpen: Bool
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: "ellipsis.circle")
                    .font(.system(size: 13, weight: .medium))
                    .frame(width: 16, height: 16)
                    .foregroundColor(DS.Colors.textSecondary)
                Text("More")
                    .dottieTextStyle(.body)
                    .foregroundColor(DS.Colors.textSecondary)
                Spacer(minLength: 0)
                Image(systemName: isOpen ? "chevron.down" : "chevron.right")
                    .font(.system(size: 10, weight: .semibold))
                    .frame(width: 12, height: 12)
                    .foregroundColor(DS.Colors.textTertiary)
            }
            .padding(.horizontal, 8)
            .frame(height: HomeSpaceRootView.sidebarRowHeight)
            .background(
                RoundedRectangle(cornerRadius: DSRadius.small, style: .continuous)
                    .fill(isHovered ? DS.Colors.surface2 : Color.clear)
            )
            .contentShape(RoundedRectangle(cornerRadius: DSRadius.small, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { hovering in isHovered = hovering }
        .pointerCursor()
        .accessibilityLabel(Text(isOpen ? "Hide more pages" : "Show more pages"))
    }
}

/// "Upgrade" beside the plan name: accent text, underlined on hover.
private struct HomeSidebarUpgradeLink: View {
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            Text("Upgrade")
                .dottieTextStyle(.captionEmphasised)
                .foregroundColor(DS.Colors.accentText)
                .underline(isHovered)
        }
        .buttonStyle(.plain)
        .onHover { hovering in isHovered = hovering }
        .pointerCursor()
        .help("Usage and plan")
    }
}

// MARK: - Settings

/// The settings sections, shown a page at a time in the Settings window
/// (DottieSettingsWindow): it passes which sections its page holds, or
/// none and the search words when the user searches.
struct HomeSettingsView: View {
    @ObservedObject var companionManager: CompanionManager
    @ObservedObject var conversationStore: ConversationStore
    @ObservedObject var shortcutMonitor: GlobalPushToTalkShortcutMonitor
    /// The section titles this page shows (DottieSettingsPage), or nil for every section.
    var visibleGroupTitles: Set<String>?
    /// What's typed in the Settings window's search field. Empty shows every visible section.
    var settingsSearchText: String = ""
    /// A section Dottie asked to show; scrolled to once laid out, then cleared.
    @Binding var groupToScrollTo: String?
    /// Shown above the sections (Usage and plan's plan card, Account's profile).
    var pageHeader: AnyView?

    private let isCuaDriverInstalled = ClickyComputerUse.locateCuaDriverExecutable() != nil
    private let isCuaDriverBundled = ClickyComputerUse.isCuaDriverBundled
    // Same key ClickyComputerUse.isAlwaysAllowed reads.
    @AppStorage(ClickyComputerUse.alwaysAllowDefaultsKey) private var isComputerUseAlwaysAllowed = false
    // Same keys ClickyDictationController reads.
    @AppStorage("clickyDictationEnabled") private var isDictationEnabled = true
    @AppStorage(ClickyNotifications.enabledDefaultsKey) private var areDotNotificationsEnabled = true
    @AppStorage(DottieDotsDockModel.isEnabledDefaultsKey) private var isDotsDockEnabled = true
    @AppStorage(ScreenAnnotationManager.enabledDefaultsKey) private var isScreenAnnotationEnabled = true
    @AppStorage(ClickyDictationController.customWordsDefaultsKey) private var dictationCustomWords = ""
    @AppStorage(ClickyWorkerConfiguration.userWorkerBaseURLDefaultsKey) private var userWorkerBaseURL = ""
    /// Kept in the Keychain (ClickyWorkerConfiguration), not UserDefaults.
    @State private var userAppSharedSecret = ClickyWorkerConfiguration.userAppSharedSecret
    @State private var serverCheckMessage: String?
    @State private var learnedTipCount = DottieScreenLessons.shared.count
    @State private var isCheckingServer = false
    @AppStorage(DictationDictionary.learnsCorrectionsDefaultsKey) private var learnsDictationCorrections = true
    @AppStorage(DictationLanguageCatalog.autoDetectDefaultsKey) private var isDictationLanguageAutoDetected = true
    @AppStorage(DictationLiveTranscriber.enabledDefaultsKey) private var showsDictationLiveText = true
    @AppStorage(DictationLanguageCatalog.languageCodeDefaultsKey) private var dictationLanguageCode = DictationLanguageCatalog.defaultLanguageCode
    @ObservedObject private var dictationDictionary = DictationDictionary.shared

    var body: some View {
        ScrollViewReader { scrollProxy in
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                if let pageHeader {
                    pageHeader
                }

                if !settingsSearchText.isEmpty && !hasAnySettingsGroupMatchingSearch {
                    Text("No settings match \"\(settingsSearchText)\".")
                        .font(.system(size: 13))
                        .foregroundColor(DS.Colors.textSecondary)
                }

                settingsGroup(title: "Permissions") {
                    HomePermissionsSettings()
                }

                settingsGroup(title: "Updates") {
                    HomeUpdateSettings()
                }
                settingsGroup(title: "Helpers: Claude via MausBot") { DottieMausBotSettingsCard() }

                settingsGroup(title: "Usage") {
                    HomeUsageSettings()
                }

                settingsGroup(title: "Check everything") {
                    HomeSelfCheckSettings()
                }

                settingsGroup(title: "Instant commands") {
                    HomeInstantLaneSettings()
                }

                settingsGroup(title: "Instant replays") {
                    HomeReplaySettings()
                }

                settingsGroup(title: "Working on its own") {
                    HomeWorkingAloneSettings()
                }

                settingsGroup(title: "Voice") {
                    HomeKokoroVoiceChooser()
                    DottiePersonalitySettings(companionManager: companionManager)
                }

                settingsGroup(title: "Shortcuts") {
                    settingsRow(label: "Talk to Dottie") {
                        ClickyHotkeyRecorderField(
                            hotkey: shortcutMonitor.talkHotkey,
                            onRecord: { shortcutMonitor.setTalkHotkey($0) },
                            onRecordingChanged: { shortcutMonitor.isSuspendedForRecording = $0 }
                        )
                    }
                    settingsRow(label: "Dictate") {
                        ClickyHotkeyRecorderField(
                            hotkey: shortcutMonitor.dictationHotkey,
                            onRecord: { shortcutMonitor.setDictationHotkey($0) },
                            onRecordingChanged: { shortcutMonitor.isSuspendedForRecording = $0 }
                        )
                    }
                    if shortcutMonitor.talkHotkey != .defaultTalk || shortcutMonitor.dictationHotkey != .defaultDictation {
                        settingsRow(label: "Back to ctrl + option and right option") {
                            Button("Reset") { shortcutMonitor.resetHotkeysToDefaults() }
                        }
                    }
                    settingsHint("Click a shortcut, then press the new one: modifier keys on their own (like right option or fn), or modifiers with a key (like cmd + shift + space). You hold it the same way to talk or dictate.")
                    settingsRow(label: "Circle things with the cursor while you talk") {
                        Toggle("", isOn: $isScreenAnnotationEnabled)
                            .labelsHidden()
                            .toggleStyle(.switch)
                    }
                    settingsHint("While you hold the talk shortcut, move the cursor around something to circle it. Dottie sees exactly what you marked.")
                    DottieEverydayShortcutRows(shortcuts: DottieEveryday.shared.shortcuts, shortcutMonitor: shortcutMonitor)
                }

                settingsGroup(title: "Everyday") {
                    DottieEverydaySettings(focus: DottieEveryday.shared.focus)
                }

                settingsGroup(title: "Appearance") {
                    settingsRow(label: "Show Dottie in the notch") {
                        Toggle("", isOn: Binding(
                            get: { companionManager.isNotchEnabled },
                            set: { companionManager.setNotchEnabled($0) }
                        ))
                        .labelsHidden()
                        .toggleStyle(.switch)
                    }
                    settingsRow(label: "Show working Dots on the right edge") {
                        Toggle("", isOn: $isDotsDockEnabled)
                            .labelsHidden()
                            .toggleStyle(.switch)
                    }
                    settingsRow(label: "Keep the blue cursor visible") {
                        Toggle("", isOn: Binding(
                            get: { companionManager.isClickyCursorEnabled },
                            set: { companionManager.setClickyCursorEnabled($0) }
                        ))
                        .labelsHidden()
                        .toggleStyle(.switch)
                    }
                    settingsHint("With the cursor off, it only appears while you're talking to Dottie.")
                    HomeCursorShapeSettings(cursorPet: companionManager.cursorPet)
                    settingsRow(label: "Notify me when a Dot finishes or needs me") {
                        Toggle("", isOn: $areDotNotificationsEnabled)
                            .labelsHidden()
                            .toggleStyle(.switch)
                    }
                    settingsHint("Shown while you're in another app. Click one to open that Dot; a request to use your Mac can be answered right from it.")
                }

                settingsGroup(title: "Dictation") {
                    settingsRow(label: "Hold \(shortcutMonitor.dictationHotkey.displayText) to dictate") {
                        Toggle("", isOn: $isDictationEnabled)
                            .labelsHidden()
                            .toggleStyle(.switch)
                    }
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Words to spell your way")
                            .font(.system(size: 13))
                            .foregroundColor(DS.Colors.textPrimary)
                        TextField("Names, product words, jargon (comma-separated)", text: $dictationCustomWords)
                            .textFieldStyle(.roundedBorder)
                            .font(.system(size: 12))
                    }
                    settingsHint("Hold the shortcut, talk, and let go: Dottie types the cleaned-up text wherever your cursor is. If there's nowhere to type, it goes to your clipboard.")
                    settingsRow(label: "Show my words in the notch as I speak") {
                        Toggle("", isOn: $showsDictationLiveText)
                            .labelsHidden()
                            .toggleStyle(.switch)
                    }
                    settingsRow(label: "Detect the language automatically") {
                        Toggle("", isOn: $isDictationLanguageAutoDetected)
                            .labelsHidden()
                            .toggleStyle(.switch)
                    }
                    if !isDictationLanguageAutoDetected {
                        settingsRow(label: "Language") {
                            Picker("", selection: $dictationLanguageCode) {
                                ForEach(DictationLanguageCatalog.languages) { language in
                                    Text(language.displayName).tag(language.code)
                                }
                            }
                            .labelsHidden()
                            .pickerStyle(.menu)
                            .frame(maxWidth: 180)
                        }
                    }
                    settingsHint("Auto-detect follows you across languages, even mid-sentence. Pin one language for the most accurate results.")
                    settingsRow(label: "Learn words I correct") {
                        Toggle("", isOn: $learnsDictationCorrections)
                            .labelsHidden()
                            .toggleStyle(.switch)
                    }
                    settingsHint("When you fix a name or word right after dictating, Dottie adds your spelling to your dictionary and uses it next time.")
                    if !dictationDictionary.learnedCorrections.isEmpty {
                        learnedWordsList
                    }
                }

                settingsGroup(title: "Using your Mac") {
                    settingsRow(label: "Computer-use driver") {
                        Text(isCuaDriverBundled ? "Built in" : (isCuaDriverInstalled ? "Installed" : "Missing"))
                            .foregroundColor(isCuaDriverInstalled ? DS.Colors.textSecondary : DS.Colors.warningText)
                    }
                    settingsRow(label: "Let Dots run commands, click and type without asking") {
                        Toggle("", isOn: $isComputerUseAlwaysAllowed)
                            .labelsHidden()
                            .toggleStyle(.switch)
                    }
                    settingsHint(isCuaDriverInstalled
                        ? "Dots can always look at your apps, search the web and work on files in their own folders. With this off, they ask before they run commands, use connected apps, click or type. Answering \"Always allow\" turns this on."
                        : "Dots operate apps through cua-driver, which the build normally puts inside Dottie. This build doesn't have it (it couldn't be downloaded while building). Rebuild with a network connection, or install it with: /bin/bash -c \"$(curl -fsSL https://cua.ai/driver/install.sh)\"")
                    settingsRow(label: "Tips Dottie learned from her jobs: \(learnedTipCount)") {
                        Button("Forget them") {
                            DottieScreenLessons.shared.forgetAll()
                            learnedTipCount = 0
                        }
                        .disabled(learnedTipCount == 0)
                    }
                    settingsHint("After each screen or TV job she keeps a tip for next time. Tips that keep working move to the top; ones that keep failing are dropped on their own.")
                }

                settingsGroup(title: "Connection") {
                    connectionSettings
                }

                settingsGroup(title: "History") {
                    settingsRow(label: "\(conversationStore.entries.count) saved exchanges") {
                        Button("Clear") { companionManager.forgetWholeConversation() }
                            .pointerCursor()
                    }
                }
            }
            .padding(.horizontal, 28)
            .padding(.top, 8)
            .padding(.bottom, 24)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        // Dottie opened a section herself: scroll to it once laid out.
        .onAppear { scrollToRequestedGroup(using: scrollProxy) }
        .onChange(of: groupToScrollTo) { _, _ in scrollToRequestedGroup(using: scrollProxy) }
        }
    }

    private func scrollToRequestedGroup(using scrollProxy: ScrollViewProxy) {
        guard let requestedGroup = groupToScrollTo else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
            withAnimation { scrollProxy.scrollTo(requestedGroup, anchor: .top) }
            groupToScrollTo = nil
        }
    }

    /// Words for what each section holds, so searching "hotkey" or "update"
    /// finds the right section even when the word isn't in its title. Keyed
    /// by the section title passed to `settingsGroup`.
    private static let settingsSearchKeywordsByGroupTitle: [String: String] = [
        "Permissions": "accessibility screen recording microphone mic speech notifications allow access privacy",
        "Updates": "update version download new release check latest",
        "Helpers: Claude via MausBot": "claude mausbot helper anthropic model subscription bot",
        "Usage": "usage tokens cost gemini claude count speed",
        "Check everything": "check test diagnose self-check problems broken working",
        "Instant commands": "instant fast speed quick no ai learn learned shortcut shortcuts open app window snap music volume when i say",
        "Instant replays": "replay record recording clip video save",
        "Working on its own": "away mode phone approve allow deny claude sonnet screen jobs guess folders documents desktop downloads background report screen awake screensaver sleep lock caffeinate",
        "Voice": "voice personality speak sound live classic mode tone talk",
        "Shortcuts": "shortcut hotkey keyboard key talk dictate circle annotate cursor ctrl option",
        "Everyday": "everyday focus shortcuts habits",
        "Appearance": "appearance notch cursor shape pet look show hide notifications dots",
        "Dictation": "dictation dictate type words spelling language dictionary corrections live text",
        "Using your Mac": "computer use mac driver cua click type allow tips lessons",
        "Connection": "connection server worker url secret network",
        "History": "history conversation clear forget saved exchanges",
    ]

    private func settingsGroupMatchesSearch(title: String) -> Bool {
        let searchWords = settingsSearchText
            .lowercased()
            .split(whereSeparator: { $0.isWhitespace })
            .map(String.init)
        guard !searchWords.isEmpty else { return true }
        let searchableGroupText = (title + " " + (Self.settingsSearchKeywordsByGroupTitle[title] ?? "")).lowercased()
        return searchWords.allSatisfy { searchableGroupText.contains($0) }
    }

    private var hasAnySettingsGroupMatchingSearch: Bool {
        Self.settingsSearchKeywordsByGroupTitle.keys.contains { groupTitle in
            isGroupOnThisPage(title: groupTitle) && settingsGroupMatchesSearch(title: groupTitle)
        }
    }

    private func isGroupOnThisPage(title: String) -> Bool {
        visibleGroupTitles?.contains(title) ?? true
    }

    @ViewBuilder
    private func settingsGroup<Content: View>(title: String, @ViewBuilder content: () -> Content) -> some View {
        if isGroupOnThisPage(title: title) && settingsGroupMatchesSearch(title: title) {
            settingsGroupCard(title: title, content: content)
        }
    }

    /// A heading over a rounded card of rows (80-settings.js, "Form group").
    private func settingsGroupCard<Content: View>(title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .dottieTextStyle(.bodyEmphasised)
                .foregroundColor(DS.Colors.textPrimary)
            VStack(alignment: .leading, spacing: 10) {
                content()
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: DSRadius.large, style: .continuous)
                    .fill(DS.Colors.surface1)
            )
            .overlay(
                RoundedRectangle(cornerRadius: DSRadius.large, style: .continuous)
                    .stroke(DS.Colors.borderSubtle, lineWidth: 1)
            )
        }
        // Lets Dottie scroll straight to a section (DottieHomeNavigator).
        .id(title)
    }

    private func settingsRow<Accessory: View>(label: String, @ViewBuilder accessory: () -> Accessory) -> some View {
        HStack {
            Text(label)
                .font(.system(size: 13))
                .foregroundColor(DS.Colors.textPrimary)
            Spacer()
            accessory()
                .font(.system(size: 12))
        }
    }

    // MARK: - Connection

    @ViewBuilder
    private var connectionSettings: some View {
        if let builtInWorkerBaseURL = ClickyWorkerConfiguration.builtInWorkerBaseURL, userWorkerBaseURL.isEmpty {
            settingsRow(label: "Server") {
                Text(builtInWorkerBaseURL)
                    .foregroundColor(DS.Colors.textSecondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            settingsHint("Built into this copy of Dottie. It holds the AI keys, so the app never sees them.")
        } else {
            VStack(alignment: .leading, spacing: 6) {
                Text("Server address")
                    .font(.system(size: 13))
                    .foregroundColor(DS.Colors.textPrimary)
                HStack(spacing: 8) {
                    TextField("https://dottie.yourname.workers.dev", text: $userWorkerBaseURL)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 12))
                    Button(isCheckingServer ? "Checking…" : "Check") { checkServer() }
                        .disabled(userWorkerBaseURL.isEmpty || isCheckingServer)
                        .pointerCursor()
                }
                SecureField("App secret (only if the server has one)", text: Binding(
                    get: { userAppSharedSecret },
                    set: { typedSecret in
                        userAppSharedSecret = typedSecret
                        ClickyWorkerConfiguration.userAppSharedSecret = typedSecret
                    }
                ))
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 12))
            }
            if let serverCheckMessage {
                Text(serverCheckMessage)
                    .font(.system(size: 11))
                    .foregroundColor(serverCheckMessage.hasPrefix("Connected") ? DS.Colors.textSecondary : DS.Colors.warningText)
                    .fixedSize(horizontal: false, vertical: true)
            }
            settingsHint("This copy of Dottie wasn't built with a server address. Paste the address of the Dottie server (whoever set up Dottie for you has it; INSTALL.md explains how to make one).")
        }
    }

    private func checkServer() {
        isCheckingServer = true
        serverCheckMessage = nil
        let addressToCheck = userWorkerBaseURL
        Task { @MainActor in
            let healthCheckResult = await ClickyWorkerConfiguration.checkHealth(ofBaseURL: addressToCheck)
            isCheckingServer = false
            switch healthCheckResult {
            case .ready:
                serverCheckMessage = "Connected. Dottie is ready to talk."
            case .missingModelKey:
                serverCheckMessage = "The server is up but has no model key yet. Add ANTHROPIC_API_KEY and ZAI_API_KEY to it (see INSTALL.md)."
            case .unreachable(let reason):
                serverCheckMessage = "Couldn't reach it: \(reason)"
            }
        }
    }

    // MARK: - Learned words

    private var learnedWordsList: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(dictationDictionary.learnedCorrections.count == 1
                     ? "1 learned word"
                     : "\(dictationDictionary.learnedCorrections.count) learned words")
                    .font(.system(size: 13))
                    .foregroundColor(DS.Colors.textPrimary)
                Spacer(minLength: 0)
                Button("Clear all") { dictationDictionary.removeAll() }
                    .buttonStyle(.plain)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundColor(DS.Colors.textSecondary)
                    .pointerCursor()
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 120), spacing: 6, alignment: .leading)], alignment: .leading, spacing: 6) {
                ForEach(dictationDictionary.learnedCorrections) { learnedCorrection in
                    learnedWordChip(learnedCorrection)
                }
            }
        }
    }

    private func learnedWordChip(_ learnedCorrection: DictationLearnedCorrection) -> some View {
        HStack(spacing: 4) {
            Text(learnedCorrection.corrected)
                .font(.system(size: 12))
                .foregroundColor(DS.Colors.textPrimary)
                .lineLimit(1)
                .truncationMode(.tail)
            Spacer(minLength: 0)
            Button(action: { dictationDictionary.remove(word: learnedCorrection.corrected) }) {
                Image(systemName: "xmark")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundColor(DS.Colors.textTertiary)
            }
            .buttonStyle(.plain)
            .pointerCursor()
            .help("Remove this word from your dictionary")
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(DS.Colors.surface2)
        )
        .help("Learned when you changed \u{201C}\(learnedCorrection.original)\u{201D} to \u{201C}\(learnedCorrection.corrected)\u{201D}")
    }

    private func settingsHint(_ hintText: String) -> some View {
        Text(hintText)
            .font(.system(size: 11))
            .foregroundColor(DS.Colors.textTertiary)
            .fixedSize(horizontal: false, vertical: true)
    }
}

// MARK: - Voice

/// Settings → Voice: Dottie's on-Mac Kokoro voices, each with a play
/// button, so the user can hear one before choosing. Picking plays it too.
private struct HomeKokoroVoiceChooser: View {
    @ObservedObject private var kokoroSpeaker = DottieKokoroSpeaker.shared
    @State private var chosenVoiceName = DottieKokoroVoices.chosenVoice().name

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("On-Mac voice (Kokoro)")
                .font(.system(size: 13))
                .foregroundColor(DS.Colors.textPrimary)
            Text("Speaks on this Mac with no AI service. The first time downloads the voice once.")
                .font(.system(size: 11))
                .foregroundColor(DS.Colors.textTertiary)
                .fixedSize(horizontal: false, vertical: true)
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                ForEach(DottieKokoroVoices.all) { voice in
                    voiceTile(voice)
                }
            }
        }
        .onDisappear { kokoroSpeaker.stop() }
    }

    private func voiceTile(_ voice: DottieKokoroVoice) -> some View {
        let isSelected = chosenVoiceName == voice.name
        return HStack(spacing: 8) {
            Button(action: {
                DottieKokoroVoices.choose(voice.name)
                chosenVoiceName = voice.name
                kokoroSpeaker.togglePreview(voice)
            }) {
                HStack(spacing: 8) {
                    Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                        .font(.system(size: 13))
                        .foregroundColor(isSelected ? DS.Colors.textPrimary : DS.Colors.textTertiary)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(voice.name)
                            .font(.system(size: 12, weight: .medium))
                            .foregroundColor(DS.Colors.textPrimary)
                        Text(voice.sound)
                            .font(.system(size: 10))
                            .foregroundColor(DS.Colors.textTertiary)
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .pointerCursor()

            Button(action: { kokoroSpeaker.togglePreview(voice) }) {
                Group {
                    if kokoroSpeaker.loadingVoiceName == voice.name {
                        ProgressView().controlSize(.small)
                    } else {
                        Image(systemName: kokoroSpeaker.playingVoiceName == voice.name ? "stop.fill" : "play.fill")
                            .font(.system(size: 10))
                            .foregroundColor(DS.Colors.textPrimary)
                    }
                }
                .frame(width: 24, height: 24)
                .background(Circle().fill(DS.Colors.surface3))
            }
            .buttonStyle(.plain)
            .pointerCursor()
            .help("Hear \(voice.name)")
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(isSelected ? DS.Colors.accentSubtle : DS.Colors.surface2)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .stroke(isSelected ? DS.Colors.textTertiary : DS.Colors.borderSubtle, lineWidth: 0.5)
        )
    }
}

// MARK: - Cursor shape

/// Settings → Appearance: the cursor's shape and whether it roams. Saying
/// "turn into a cat" to Dottie does the same, with any emoji.
private struct HomeCursorShapeSettings: View {
    @ObservedObject var cursorPet: DottieCursorPet

    var body: some View {
        HStack {
            Text("Cursor shape")
                .font(.system(size: 13))
                .foregroundColor(DS.Colors.textPrimary)
            Spacer()
            Menu(cursorPet.costume.map { costume in costume.emoji.map { "\($0) \(costume.name)" } ?? costume.name } ?? "Arrow") {
                Button("Arrow") { cursorPet.setCostume(nil) }
                Divider()
                ForEach(DottieCursorPet.library, id: \.name) { shape in
                    Button("\(shape.emoji)  \(shape.name)") {
                        cursorPet.setCostume(DottieCursorPet.Costume(
                            name: shape.name,
                            emoji: shape.emoji,
                            symbol: nil,
                            roams: DottieCursorPet.defaultRoaming(forName: shape.name)
                        ))
                    }
                }
            }
            .font(.system(size: 12))
            .frame(width: 160)
        }
        if cursorPet.costume != nil {
            HStack {
                Text("Walk around the screen on its own")
                    .font(.system(size: 13))
                    .foregroundColor(DS.Colors.textPrimary)
                Spacer()
                Toggle("", isOn: Binding(
                    get: { cursorPet.costume?.roams == true },
                    set: { cursorPet.setRoaming($0) }
                ))
                .labelsHidden()
                .toggleStyle(.switch)
            }
        }
        Text("Or just tell Dottie \u{201C}turn into a cat\u{201D}: any emoji works. A roaming shape walks along your windows, jumps between them and hangs from the search bar, and comes back to the mouse when you talk to her.")
            .font(.system(size: 11))
            .foregroundColor(DS.Colors.textTertiary)
            .fixedSize(horizontal: false, vertical: true)
    }
}

// MARK: - Window

@MainActor
final class HomeWindowManager: NSObject, NSWindowDelegate {
    private let companionManager: CompanionManager
    private let conversationStore: ConversationStore
    private let clickyRoster: ClickyRoster
    private var homeWindow: NSWindow?

    init(companionManager: CompanionManager, conversationStore: ConversationStore, clickyRoster: ClickyRoster) {
        self.companionManager = companionManager
        self.conversationStore = conversationStore
        self.clickyRoster = clickyRoster
    }

    func showHomeWindow() {
        if homeWindow == nil {
            let window = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 920, height: 620),
                styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                backing: .buffered,
                defer: false
            )
            window.title = "Dottie"
            window.titlebarAppearsTransparent = true
            window.isReleasedWhenClosed = false
            // Room for the labeled sidebar plus a readable page.
            window.minSize = NSSize(width: 720, height: 460)
            window.contentView = NSHostingView(rootView: HomeSpaceRootView(
                companionManager: companionManager,
                conversationStore: conversationStore,
                clickyRoster: clickyRoster
            ))
            window.center()
            window.delegate = self
            homeWindow = window
        }

        // Opened from the menu bar panel or the notch, Dottie isn't the
        // active app, so it has to activate for the window to come forward
        // and take keyboard focus.
        NSApp.activate(ignoringOtherApps: true)
        homeWindow?.makeKeyAndOrderFront(nil)
    }
}
