//
//  DottieSettingsWindow.swift
//  leanring-buddy
//
//  The revamp's Settings window (design/README.md step 2, the plugin's
//  80-settings.js): its own Mac window, opened from the gear beside the
//  account row in Home's sidebar, cmd+, or Dottie herself. Account and ten
//  groups on the left, each with a coloured icon tile; the group's settings
//  in rounded cards on the right. Usage and plan lives here now, not in
//  Home. The settings themselves are HomeSettingsView's sections, shown a
//  page at a time, so every switch keeps working as before.
//

import AppKit
import SwiftUI

/// One page of the Settings window, in the order the sidebar lists them.
enum DottieSettingsPage: String, CaseIterable, Identifiable {
    case account = "Account"
    case usageAndPlan = "Usage and plan"
    case general = "General"
    case voice = "Voice"
    case shortcuts = "Shortcuts"
    case permissions = "Permissions"
    case privacyAndMemory = "Privacy and memory"
    case workingOnItsOwn = "Working on its own"
    case updates = "Updates"
    case checkEverything = "Check everything"
    case about = "About"

    var id: String { rawValue }

    /// The usage section's title, for "Upgrade" and the daily cost report.
    static let usageGroupTitle = "Usage"

    /// The ten groups under the account row.
    static var groupPages: [DottieSettingsPage] {
        allCases.filter { $0 != .account }
    }

    /// The HomeSettingsView sections each page shows, by their titles
    /// (which DottieSelfKnowledge also uses to open a section).
    var settingsGroupTitles: Set<String> {
        switch self {
        case .account: return []
        case .usageAndPlan: return [Self.usageGroupTitle]
        case .general: return ["Appearance", "Everyday", "Dictation", "Connection"]
        case .voice: return ["Voice"]
        case .shortcuts: return ["Shortcuts"]
        case .permissions: return ["Permissions"]
        case .privacyAndMemory: return ["Instant commands", "Instant replays", "History"]
        case .workingOnItsOwn: return ["Working on its own", "Using your Mac"]
        case .updates: return ["Updates"]
        case .checkEverything: return ["Check everything"]
        case .about: return []
        }
    }

    /// The page holding a settings section, like Voice for "Voice" or
    /// General for "Dictation".
    static func page(containingGroupTitle groupTitle: String) -> DottieSettingsPage? {
        allCases.first { $0.settingsGroupTitles.contains(groupTitle) }
            ?? allCases.first { $0.rawValue == groupTitle }
    }

    var systemImageName: String {
        switch self {
        case .account: return "person.crop.circle"
        case .usageAndPlan: return "chart.bar.fill"
        case .general: return "gearshape.fill"
        case .voice: return "speaker.wave.2.fill"
        case .shortcuts: return "keyboard"
        case .permissions: return "lock.fill"
        case .privacyAndMemory: return "hand.raised.fill"
        case .workingOnItsOwn: return "repeat"
        case .updates: return "arrow.down.circle.fill"
        case .checkEverything: return "checkmark"
        case .about: return "info"
        }
    }

    /// Which Dot colour family the group's icon tile uses (80-settings.js,
    /// SETTINGS_GROUPS), an index into DotPalette.all.
    var iconTileColourFamilyIndex: Int {
        switch self {
        case .account, .usageAndPlan: return 5 // teal
        case .general: return 7 // indigo
        case .voice: return 9 // pink
        case .shortcuts: return 8 // violet
        case .permissions: return 0 // coral
        case .privacyAndMemory: return 6 // sky
        case .workingOnItsOwn: return 1 // amber
        case .updates: return 4 // mint
        case .checkEverything: return 3 // lime
        case .about: return 2 // lemon
        }
    }
}

// MARK: - Window

/// Owns the Settings window, made the first time it's opened and kept
/// after it's closed, like Home's window.
final class DottieSettingsWindowManager: NSObject, NSWindowDelegate {
    private let companionManager: CompanionManager
    private let conversationStore: ConversationStore
    private(set) var settingsWindow: NSWindow?

    init(companionManager: CompanionManager, conversationStore: ConversationStore) {
        self.companionManager = companionManager
        self.conversationStore = conversationStore
    }

    func showSettingsWindow() {
        if settingsWindow == nil {
            let window = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 820, height: 620),
                styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                backing: .buffered,
                defer: false
            )
            window.title = "Settings"
            window.titleVisibility = .hidden
            window.titlebarAppearsTransparent = true
            window.isReleasedWhenClosed = false
            window.minSize = NSSize(width: 700, height: 460)
            window.contentView = NSHostingView(rootView: DottieSettingsRootView(
                companionManager: companionManager,
                conversationStore: conversationStore
            )
            .fontDesign(.rounded))
            window.center()
            window.delegate = self
            settingsWindow = window
        }

        // Opened from Home, the menu bar or by voice: Dottie may not be the
        // active app, so it activates for the window to come forward.
        NSApp.activate(ignoringOtherApps: true)
        settingsWindow?.makeKeyAndOrderFront(nil)
    }
}

// MARK: - Root view

struct DottieSettingsRootView: View {
    @ObservedObject var companionManager: CompanionManager
    @ObservedObject var conversationStore: ConversationStore
    @State private var selectedPage: DottieSettingsPage = .general
    @State private var settingsSearchText = ""
    @State private var groupToScrollTo: String?
    /// Lets the selected group's highlight slide from row to row.
    @Namespace private var settingsSelectionNamespace

    static let sidebarWidth: CGFloat = 210

    var body: some View {
        HStack(spacing: 0) {
            sidebar
            Rectangle()
                .fill(DS.Colors.borderSubtle)
                .frame(width: 1)
                .ignoresSafeArea()
            pageArea
        }
        .background(DS.Colors.background.ignoresSafeArea())
        .onReceive(DottieHomeNavigator.shared.$requestedSettingsGroup) { requestedGroup in
            // Dottie (or Upgrade, or the cost report) asked for a section:
            // open its page, clear a search that could hide it, scroll to it.
            guard let requestedGroup else { return }
            DottieHomeNavigator.shared.requestedSettingsGroup = nil
            settingsSearchText = ""
            if let requestedPage = DottieSettingsPage.page(containingGroupTitle: requestedGroup) {
                selectedPage = requestedPage
            }
            groupToScrollTo = requestedGroup
        }
    }

    // MARK: Sidebar

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 12) {
            DottieSettingsSearchField(searchText: $settingsSearchText)
                .padding(.horizontal, 4)
                .padding(.top, 22)

            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 2) {
                    DottieSettingsAccountRow(isSelected: isShowing(.account), selectionNamespace: settingsSelectionNamespace) {
                        show(.account)
                    }
                    Color.clear.frame(height: 6)
                    ForEach(DottieSettingsPage.groupPages) { page in
                        DottieSettingsGroupRow(page: page, isSelected: isShowing(page), selectionNamespace: settingsSelectionNamespace) {
                            show(page)
                        }
                    }
                }
            }
        }
        .padding(.horizontal, 8)
        .frame(width: Self.sidebarWidth - 1)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(DS.Colors.surface1.ignoresSafeArea())
    }

    private func isShowing(_ page: DottieSettingsPage) -> Bool {
        settingsSearchText.isEmpty && selectedPage == page
    }

    private func show(_ page: DottieSettingsPage) {
        withAnimation(DottieMotion.page) {
            settingsSearchText = ""
            selectedPage = page
        }
    }

    // MARK: Page

    private var pageArea: some View {
        VStack(alignment: .leading, spacing: 0) {
            // The page title sits in the title bar's row, like System Settings.
            Text(settingsSearchText.isEmpty ? selectedPage.rawValue : "Search results")
                .dottieTextStyle(.headline)
                .foregroundColor(DS.Colors.textPrimary)
                .padding(.horizontal, 28)
                .frame(height: 52)
            pageContent
                // A new page slides up a touch and fades in, like Home's pages.
                .id(settingsSearchText.isEmpty ? selectedPage.rawValue : "search")
                .transition(.asymmetric(
                    insertion: .opacity.combined(with: .offset(y: 8)),
                    removal: .opacity
                ))
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
        .ignoresSafeArea(edges: .top)
    }

    @ViewBuilder
    private var pageContent: some View {
        if !settingsSearchText.isEmpty {
            settingsSections(showing: nil, pageHeader: nil)
        } else {
            switch selectedPage {
            case .about:
                DottieSettingsAboutPage(openUpdates: { show(.updates) })
            case .account:
                settingsSections(showing: selectedPage.settingsGroupTitles, pageHeader: AnyView(DottieSettingsAccountHeader()))
            case .usageAndPlan:
                settingsSections(showing: selectedPage.settingsGroupTitles, pageHeader: AnyView(DottieSettingsPlanCard()))
            default:
                settingsSections(showing: selectedPage.settingsGroupTitles, pageHeader: nil)
            }
        }
    }

    private func settingsSections(showing visibleGroupTitles: Set<String>?, pageHeader: AnyView?) -> some View {
        HomeSettingsView(
            companionManager: companionManager,
            conversationStore: conversationStore,
            shortcutMonitor: companionManager.globalPushToTalkShortcutMonitor,
            visibleGroupTitles: visibleGroupTitles,
            settingsSearchText: settingsSearchText,
            groupToScrollTo: $groupToScrollTo,
            pageHeader: pageHeader
        )
        // A new page starts at its top rather than the last page's scroll spot.
        .id(settingsSearchText.isEmpty ? selectedPage.rawValue : "search")
    }
}

// MARK: - Sidebar pieces

/// The search field at the top of the sidebar (28 pt, surface 2, 7 pt radius).
private struct DottieSettingsSearchField: View {
    @Binding var searchText: String

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 12))
                .foregroundColor(DS.Colors.textTertiary)
            TextField("Search", text: $searchText)
                .textFieldStyle(.plain)
                .dottieTextStyle(.body)
            if !searchText.isEmpty {
                Button {
                    searchText = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 12))
                        .foregroundColor(DS.Colors.textTertiary)
                }
                .buttonStyle(DottiePressableStyle())
                .pointerCursor()
                .help("Clear search")
            }
        }
        .padding(.horizontal, 8)
        .frame(height: 28)
        .background(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(DS.Colors.surface2)
        )
    }
}

/// The account row at the top of the groups: avatar, name and plan, or
/// the Mac's own user name while nobody is signed in (DottieAccount).
private struct DottieSettingsAccountRow: View {
    let isSelected: Bool
    let selectionNamespace: Namespace.ID
    let action: () -> Void
    @ObservedObject private var dottieAccount = DottieAccount.shared
    @State private var isHovered = false

    var body: some View {
        let userName = dottieAccount.displayName
        return Button(action: action) {
            HStack(spacing: 10) {
                DottieSettingsAvatar(userName: userName, size: 32)
                VStack(alignment: .leading, spacing: 1) {
                    Text(userName)
                        .dottieTextStyle(.bodyEmphasised)
                        .foregroundColor(DS.Colors.textPrimary)
                        .lineLimit(1)
                    Text(DottieAccountPlan.accountLine(isSignedIn: dottieAccount.isSignedIn, plan: dottieAccount.plan))
                        .dottieTextStyle(.caption)
                        .foregroundColor(DS.Colors.textTertiary)
                }
                Spacer(minLength: 0)
            }
            .padding(.leading, 8)
            .frame(height: 48)
            .background {
                ZStack {
                    RoundedRectangle(cornerRadius: DSRadius.medium, style: .continuous)
                        .fill(isHovered && !isSelected ? DS.Colors.surface2 : Color.clear)
                    if isSelected {
                        DottieSlidingSelectionPill(selectionNamespace: selectionNamespace)
                    }
                }
            }
            .animation(DottieMotion.hover, value: isHovered)
            .contentShape(RoundedRectangle(cornerRadius: DSRadius.medium, style: .continuous))
        }
        .buttonStyle(DottiePressableStyle())
        .onHover { hovering in isHovered = hovering }
        .pointerCursor()
        .accessibilityLabel(Text("Account"))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

}

/// A round avatar with the first letter of the name, on the accent tint.
private struct DottieSettingsAvatar: View {
    let userName: String
    let size: CGFloat

    var body: some View {
        ZStack {
            Circle().fill(DS.Colors.accentSubtle)
            Text(String(userName.prefix(1)).uppercased())
                .font(.system(size: size * 0.42, weight: .semibold))
                .foregroundColor(DS.Colors.accentText)
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

/// One group in the sidebar: a 20 pt coloured tile with a white icon, then
/// the group's name; accent tint when it's the page showing.
private struct DottieSettingsGroupRow: View {
    let page: DottieSettingsPage
    let isSelected: Bool
    let selectionNamespace: Namespace.ID
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                ZStack {
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .fill(DotPalette.all[page.iconTileColourFamilyIndex][3])
                    Image(systemName: page.systemImageName)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(.white)
                }
                .frame(width: 20, height: 20)
                Text(page.rawValue)
                    .dottieTextStyle(isSelected ? .bodyEmphasised : .body)
                    .foregroundColor(isSelected ? DS.Colors.accentText : DS.Colors.textPrimary)
                    .lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(.leading, 8)
            .frame(height: 28)
            .background {
                ZStack {
                    RoundedRectangle(cornerRadius: DSRadius.small, style: .continuous)
                        .fill(isHovered && !isSelected ? DS.Colors.surface2 : Color.clear)
                    if isSelected {
                        DottieSlidingSelectionPill(selectionNamespace: selectionNamespace)
                    }
                }
            }
            .contentShape(RoundedRectangle(cornerRadius: DSRadius.small, style: .continuous))
            .animation(DottieMotion.hover, value: isHovered)
        }
        .buttonStyle(DottiePressableStyle())
        .onHover { hovering in isHovered = hovering }
        .pointerCursor()
        .accessibilityLabel(Text(page.rawValue))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

// MARK: - Page pieces

/// A heading (optional) over a rounded card of rows, for the pages that
/// aren't HomeSettingsView sections (80-settings.js, "Form group").
private struct DottieSettingsFormGroup<Rows: View>: View {
    var heading: String?
    @ViewBuilder var rows: () -> Rows

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let heading {
                Text(heading)
                    .dottieTextStyle(.bodyEmphasised)
                    .foregroundColor(DS.Colors.textPrimary)
            }
            VStack(alignment: .leading, spacing: 0) {
                rows()
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: DSRadius.large, style: .continuous)
                    .fill(DS.Colors.surface1)
            )
            .overlay(
                RoundedRectangle(cornerRadius: DSRadius.large, style: .continuous)
                    .stroke(DS.Colors.borderSubtle, lineWidth: 1)
            )
            .clipShape(RoundedRectangle(cornerRadius: DSRadius.large, style: .continuous))
        }
    }
}

/// One form row: a label with an optional line under it, and a control.
private struct DottieSettingsFormRow<Control: View>: View {
    let label: String
    var detail: String?
    var labelStyle: DottieTextStyle = .body
    @ViewBuilder var control: () -> Control

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(label)
                    .dottieTextStyle(labelStyle)
                    .foregroundColor(DS.Colors.textPrimary)
                if let detail {
                    Text(detail)
                        .dottieTextStyle(.caption)
                        .foregroundColor(DS.Colors.textTertiary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 0)
            control()
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
    }
}

/// A form row that opens something: the whole row is the button.
private struct DottieSettingsLinkRow: View {
    let label: String
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            DottieSettingsFormRow(label: label) {
                Image(systemName: "chevron.right")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(DS.Colors.textTertiary)
            }
            .background(isHovered ? DS.Colors.surface2 : Color.clear)
            .contentShape(Rectangle())
        }
        .buttonStyle(DottiePressableStyle())
        .onHover { hovering in isHovered = hovering }
        .pointerCursor()
    }
}

/// Usage and plan's top card: the plan, Get Pro / Get Max (Paddle's
/// checkout in the browser, monthly or yearly) and Manage plan (Paddle's
/// customer portal) for someone who pays (DottieAccount, worker/src/paddleBilling.ts).
private struct DottieSettingsPlanCard: View {
    @ObservedObject private var dottieAccount = DottieAccount.shared
    @State private var billingPeriodIndex = 0

    var body: some View {
        DottieSettingsFormGroup {
            DottieSettingsFormRow(
                label: DottieAccountPlan.accountLine(isSignedIn: dottieAccount.isSignedIn, plan: dottieAccount.plan),
                detail: planDetail,
                labelStyle: .headline
            ) {
                if dottieAccount.accountSummary?.canManageBilling == true {
                    DottieKitButton(title: "Manage plan", kind: .secondary) {
                        dottieAccount.openBillingPortal()
                    }
                    .disabled(dottieAccount.isOpeningBilling)
                }
            }
            // The month's use (Wasee, 19 Dec): one bar as a percentage, never
            // dollars, plus meeting minutes and pictures as counts.
            if dottieAccount.isSignedIn, let budgetPercent = dottieAccount.budgetPercent {
                DottieDivider()
                DottieSettingsFormRow(label: "This month", detail: "\(budgetPercent)% used") {
                    ProgressView(value: Double(budgetPercent), total: 100)
                        .progressViewStyle(.linear)
                        .frame(width: 160)
                        .tint(budgetPercent >= 90 ? .orange : .accentColor)
                }
            }
            if dottieAccount.isSignedIn, let meetingMinutesLimit = dottieAccount.meetingMinutesUseAndLimit.limit {
                DottieDivider()
                DottieSettingsFormRow(label: "Meeting notes", detail: "\(Int(min(dottieAccount.meetingMinutesUseAndLimit.used, meetingMinutesLimit))) of \(Int(meetingMinutesLimit)) min") { EmptyView() }
            }
            if dottieAccount.isSignedIn, let pictureLimit = dottieAccount.pictureLimit {
                DottieDivider()
                DottieSettingsFormRow(label: "Pictures", detail: "Up to \(Int(pictureLimit))") { EmptyView() }
            }
            let upgradeChoices = DottieAccountPlan.upgradeChoices(from: dottieAccount.plan)
            if dottieAccount.isSignedIn, !upgradeChoices.isEmpty, dottieAccount.accountSummary?.canManageBilling != true {
                DottieDivider()
                DottieSettingsFormRow(label: "Upgrade") {
                    HStack(spacing: 8) {
                        DottieSegmentedControl(segmentTitles: ["Monthly", "Yearly"], selectedSegmentIndex: $billingPeriodIndex)
                        ForEach(upgradeChoices, id: \.self) { upgradePlan in
                            DottieKitButton(title: "Get " + upgradePlan.displayName, kind: upgradePlan == upgradeChoices.first ? .primary : .secondary) {
                                dottieAccount.openCheckout(for: upgradePlan, isYearly: billingPeriodIndex == 1)
                            }
                            .disabled(dottieAccount.isOpeningBilling || dottieAccount.accountSummary?.paymentsReady != true)
                        }
                    }
                }
            }
        }
        .task { await dottieAccount.refreshAccountSummary() }
    }

    private var planDetail: String? {
        if let lastProblemMessage = dottieAccount.lastProblemMessage { return lastProblemMessage }
        if let planRefusalMessage = dottieAccount.planRefusalMessage { return planRefusalMessage }
        if let periodEndDate = dottieAccount.accountSummary?.periodEndDate {
            return "Renews " + periodEndDate.formatted(date: .abbreviated, time: .omitted)
        }
        return nil
    }
}

/// Account's top: the avatar, name and plan, the email signed in with,
/// and Sign in or Sign out (DottieAccount, Clerk).
private struct DottieSettingsAccountHeader: View {
    @ObservedObject private var dottieAccount = DottieAccount.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack(spacing: 14) {
                DottieSettingsAvatar(userName: dottieAccount.displayName, size: 56)
                VStack(alignment: .leading, spacing: 2) {
                    Text(dottieAccount.displayName)
                        .dottieTextStyle(.title3)
                        .foregroundColor(DS.Colors.textPrimary)
                    Text(dottieAccount.isSignedIn ? DottieAccountPlan.accountLine(isSignedIn: true, plan: dottieAccount.plan) : "This Mac · Not signed in")
                        .dottieTextStyle(.body)
                        .foregroundColor(DS.Colors.textSecondary)
                }
            }
            DottieSettingsFormGroup {
                if dottieAccount.isSignedIn {
                    DottieSettingsFormRow(label: "Email") {
                        Text(dottieAccount.emailAddress ?? "None")
                            .dottieTextStyle(.body)
                            .foregroundColor(DS.Colors.textSecondary)
                    }
                    DottieDivider()
                }
                DottieSettingsFormRow(label: "Plan") {
                    Text(dottieAccount.plan.displayName)
                        .dottieTextStyle(.body)
                        .foregroundColor(DS.Colors.textSecondary)
                }
                if dottieAccount.canSignIn {
                    DottieDivider()
                    DottieSettingsFormRow(
                        label: dottieAccount.isSignedIn ? "Signed in" : "Sign in",
                        detail: dottieAccount.lastProblemMessage
                    ) {
                        if dottieAccount.isSignedIn {
                            DottieKitButton(title: "Sign out", kind: .secondary) {
                                dottieAccount.signOut()
                            }
                        } else {
                            DottieKitButton(title: dottieAccount.isSigningIn ? "Signing in…" : "Sign in", kind: .primary) {
                                dottieAccount.signIn()
                            }
                            .disabled(dottieAccount.isSigningIn)
                        }
                    }
                }
            }
        }
    }
}

/// About: Dottie's face, name and version, and where to read more.
private struct DottieSettingsAboutPage: View {
    let openUpdates: () -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                VStack(spacing: 8) {
                    DottieEyesBadge(size: 64, cornerRadius: 18)
                    Text("Dottie")
                        .dottieTextStyle(.title3)
                        .foregroundColor(DS.Colors.textPrimary)
                    Text(Self.versionText)
                        .dottieTextStyle(.body)
                        .foregroundColor(DS.Colors.textSecondary)
                }
                .padding(.top, 16)
                .frame(maxWidth: .infinity)

                DottieSettingsFormGroup {
                    DottieSettingsLinkRow(label: "Updates", action: openUpdates)
                    DottieDivider()
                    DottieSettingsLinkRow(label: "Dottie's website") {
                        if let websiteURL = URL(string: "https://dottie-site.vercel.app") {
                            NSWorkspace.shared.open(websiteURL)
                        }
                    }
                    DottieDivider()
                    DottieSettingsLinkRow(label: "Release notes") {
                        if let releasesURL = URL(string: "https://github.com/IamWasee/dottie-releases/releases") {
                            NSWorkspace.shared.open(releasesURL)
                        }
                    }
                }
            }
            .padding(.horizontal, 28)
            .padding(.top, 8)
            .padding(.bottom, 24)
        }
    }

    private static var versionText: String {
        let shortVersion = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? DottieUpdater.currentVersion
        let buildNumber = Bundle.main.infoDictionary?["CFBundleVersion"] as? String
        return buildNumber.map { "Version \(shortVersion) (\($0))" } ?? "Version \(shortVersion)"
    }
}
