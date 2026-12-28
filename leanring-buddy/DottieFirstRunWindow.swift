//
//  DottieFirstRunWindow.swift
//  leanring-buddy
//
//  The revamp's first run (design step 8, flow A in 98f-flows.js): its own
//  window the first time Dottie opens, one page at a time. Pick a
//  plan first (Pro, Max or Control; Wasee, 23 Dec); Welcome; Let me
//  see and help, the five must-have permissions with one Allow button that
//  walks through them as the rows turn green; Dottie will reopen, said
//  before macOS restarts her for Screen Recording; Pick a voice; a yes or
//  no to learning the user's apps as they use them; and Say hi, which starts the intro and the demo. It picks up where it was when
//  macOS reopens Dottie. The pages and their order are DottieFirstRunPlan.
//

import AppKit
import Combine
import SwiftUI

@MainActor
final class DottieFirstRunWindowManager {
    private weak var companionManager: CompanionManager?
    private var firstRunWindow: NSWindow?

    init(companionManager: CompanionManager) {
        self.companionManager = companionManager
    }

    var isShowing: Bool { firstRunWindow?.isVisible == true }

    func show() {
        guard let companionManager else { return }
        NotificationCenter.default.post(name: .clickyDismissPanel, object: nil)
        if let firstRunWindow {
            firstRunWindow.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }
        let window = NSWindow(
            contentRect: CGRect(x: 0, y: 0, width: 560, height: 500),
            styleMask: [.titled, .closable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isMovableByWindowBackground = true
        window.isReleasedWhenClosed = false
        window.title = "Set up Dottie"
        window.contentView = NSHostingView(rootView: DottieFirstRunView(
            companionManager: companionManager,
            onFinish: { [weak self] in self?.finish() }
        )
        .fontDesign(.rounded))
        window.center()
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        firstRunWindow = window
        DottieLog.notice("Opened first run")
    }

    /// Say hi's Start: the window goes and the intro with its demo plays.
    private func finish() {
        UserDefaults.standard.removeObject(forKey: DottieFirstRunPlan.savedPageDefaultsKey)
        firstRunWindow?.orderOut(nil)
        firstRunWindow = nil
        DottieLog.notice("Finished first run")
        companionManager?.triggerOnboarding()
    }
}

private struct DottieFirstRunView: View {
    @ObservedObject var companionManager: CompanionManager
    let onFinish: () -> Void
    @ObservedObject private var permissions = DottiePermissions.shared
    @ObservedObject private var dottieAccount = DottieAccount.shared
    @State private var currentPage = DottieFirstRunPlan.startPage(
        savedPageName: UserDefaults.standard.string(forKey: DottieFirstRunPlan.savedPageDefaultsKey))
    @State private var hasSeenReopenNotice = false
    @State private var isAsking = false
    @State private var chosenKokoroVoiceName = DottieKokoroVoices.chosenVoice().name

    /// While a permission page is up, statuses are read again every second,
    /// so a switch flipped in System Settings turns its row green.
    private let permissionRefreshTimer = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    private var allowedPermissions: Set<DottieFirstRunPlan.MustHavePermission> {
        Set(DottieFirstRunPlan.MustHavePermission.allCases.filter { mustHavePermission in
            guard let permissionKind = DottiePermissions.Kind(rawValue: mustHavePermission.rawValue) else { return false }
            return permissions.statuses[permissionKind] == .allowed
        })
    }

    var body: some View {
        VStack(spacing: 14) {
            switch currentPage {
            case .plans: plansPage
            case .welcome: welcomePage
            case .permissions: permissionsPage
            case .reopenNotice: reopenNoticePage
            case .voice: voicePage
            case .learnApps: learnAppsPage
            case .sayHi: sayHiPage
            }
        }
        .padding(.horizontal, 32)
        .padding(.top, 48)
        .padding(.bottom, 28)
        .frame(width: 560, height: 500, alignment: .top)
        .background(DS.Colors.background)
        .task { await permissions.refresh() }
        .onReceive(permissionRefreshTimer) { _ in
            guard currentPage == .permissions, !isAsking else { return }
            Task { await permissions.refresh() }
        }
        .onChange(of: currentPage) { _, newPage in
            UserDefaults.standard.set(newPage.rawValue, forKey: DottieFirstRunPlan.savedPageDefaultsKey)
        }
        .animation(.easeOut(duration: 0.2), value: currentPage)
    }

    private func centredText(_ text: String, style: DottieTextStyle, color: Color = DS.Colors.textPrimary) -> some View {
        Text(text)
            .dottieTextStyle(style)
            .foregroundColor(color)
            .multilineTextAlignment(.center)
            .frame(maxWidth: 400)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func goToPage(after page: DottieFirstRunPlan.Page) {
        if let nextPage = DottieFirstRunPlan.page(after: page) {
            currentPage = nextPage
        }
    }

    // MARK: - Pages

    /// The first thing a new user sees. It moves on by itself once a plan
    /// is paid for in the browser.
    private var plansPage: some View {
        VStack(spacing: 14) {
            centredText("Pick your plan", style: .title1)
            Spacer(minLength: 0)
            DottiePlanChoicesView(dottieAccount: dottieAccount)
            if let lastProblemMessage = dottieAccount.lastProblemMessage {
                centredText(lastProblemMessage, style: .caption, color: DS.Colors.textSecondary)
            }
            Spacer(minLength: 0)
            DottieKitButton(title: "No, I\u{2019}ll use free for now", kind: .plain) { goToPage(after: .plans) }
        }
        .onAppear { leavePlansPageIfPaid() }
        .onChange(of: dottieAccount.plan) { _, _ in leavePlansPageIfPaid() }
        .task {
            // Paddle tells the Worker a moment after the payment, so the
            // plan is read again until it shows.
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 5_000_000_000)
                if dottieAccount.hasOpenedCheckout { await dottieAccount.refreshAccountSummary() }
            }
        }
    }

    private func leavePlansPageIfPaid() {
        guard currentPage == .plans, DottieFirstRunPlan.skipsPlansPage(plan: dottieAccount.plan) else { return }
        goToPage(after: .plans)
    }

    private var welcomePage: some View {
        VStack(spacing: 14) {
            Spacer(minLength: 0)
            DottieEyesBadge(size: 72, cornerRadius: 20)
            centredText("Hi, I\u{2019}m Dottie", style: .title1)
            centredText("I can see your screen, hear you and click for you, only when you ask.", style: .body, color: DS.Colors.textSecondary)
            DottieKitButton(title: "Let\u{2019}s go", kind: .primary) { goToPage(after: .welcome) }
                .padding(.top, 6)
            Spacer(minLength: 0)
        }
    }

    private var permissionsPage: some View {
        let allowed = allowedPermissions
        return VStack(spacing: 14) {
            centredText("Let me see and help", style: .title3)
            VStack(spacing: 6) {
                ForEach(DottieFirstRunPlan.MustHavePermission.allCases, id: \.self) { mustHavePermission in
                    let isAllowed = allowed.contains(mustHavePermission)
                    HStack(spacing: 10) {
                        VStack(alignment: .leading, spacing: 1) {
                            Text(mustHavePermission.title)
                                .dottieTextStyle(.bodyEmphasised)
                                .foregroundColor(DS.Colors.textPrimary)
                            Text(mustHavePermission.reason)
                                .dottieTextStyle(.caption)
                                .foregroundColor(DS.Colors.textTertiary)
                        }
                        Spacer(minLength: 0)
                        Image(systemName: isAllowed ? "checkmark.circle.fill" : "circle")
                            .font(.system(size: 16))
                            .foregroundColor(isAllowed ? DS.Colors.success : DS.Colors.textTertiary)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(RoundedRectangle(cornerRadius: DSRadius.medium, style: .continuous).fill(DS.Colors.surface1))
                    .animation(.easeOut(duration: 0.2), value: isAllowed)
                }
            }
            Spacer(minLength: 0)
            if let allowButtonTitle = DottieFirstRunPlan.allowButtonTitle(allowed: allowed) {
                DottieKitButton(title: isAsking ? "Waiting for you\u{2026}" : allowButtonTitle, kind: .primary) {
                    allowNextPermission()
                }
                .disabled(isAsking)
                DottieKitButton(title: "Continue without the rest", kind: .plain) { continuePastPermissions() }
            } else {
                DottieKitButton(title: "Continue", kind: .primary) { continuePastPermissions() }
            }
        }
    }

    private var reopenNoticePage: some View {
        VStack(spacing: 14) {
            Spacer(minLength: 0)
            Image(systemName: "arrow.clockwise")
                .font(.system(size: 32, weight: .medium))
                .foregroundColor(DS.Colors.accentText)
            centredText("Dottie will reopen", style: .title3)
            centredText("macOS needs to restart Dottie after Screen Recording. You\u{2019}ll land right back here.",
                        style: .body, color: DS.Colors.textSecondary)
            DottieKitButton(title: "Allow Screen Recording", kind: .primary) {
                hasSeenReopenNotice = true
                currentPage = .permissions
                allowNextPermission()
            }
            .padding(.top, 6)
            Spacer(minLength: 0)
        }
    }

    private var voicePage: some View {
        VStack(spacing: 18) {
            Spacer(minLength: 0)
            centredText("Pick a voice", style: .title3)
            HStack(spacing: 10) {
                ForEach(DottieKokoroVoices.all) { voice in
                    let isChosen = voice.name == chosenKokoroVoiceName
                    VStack(spacing: 8) {
                        DottieIconButton(systemImageName: "play.fill", helpText: "Play \(voice.name)") {
                            DottieKokoroSpeaker.shared.togglePreview(voice)
                        }
                        Text(voice.name)
                            .dottieTextStyle(.bodyEmphasised)
                            .foregroundColor(DS.Colors.textPrimary)
                        Text(voice.sound)
                            .dottieTextStyle(.caption)
                            .foregroundColor(DS.Colors.textTertiary)
                            .lineLimit(1)
                    }
                    .padding(12)
                    .frame(width: 92)
                    .background(RoundedRectangle(cornerRadius: DSRadius.large, style: .continuous).fill(DS.Colors.background))
                    .overlay(
                        RoundedRectangle(cornerRadius: DSRadius.large, style: .continuous)
                            .stroke(isChosen ? DS.Colors.accent : DS.Colors.borderSubtle, lineWidth: isChosen ? 2 : 1)
                    )
                    .contentShape(Rectangle())
                    .onTapGesture {
                        DottieKokoroVoices.choose(voice.name)
                        chosenKokoroVoiceName = voice.name
                    }
                    .pointerCursor()
                }
            }
            DottieKitButton(title: "Continue", kind: .primary) { goToPage(after: .voice) }
            Spacer(minLength: 0)
        }
    }

    /// Learning apps by watching is what Dottie is for, and it needs a
    /// clear yes, so it's asked once here instead of sitting behind two
    /// switches nobody finds.
    private var learnAppsPage: some View {
        VStack(spacing: 14) {
            Spacer(minLength: 0)
            Image(systemName: "eye")
                .font(.system(size: 32, weight: .medium))
                .foregroundColor(DS.Colors.accentText)
            centredText("Can I learn your apps as you use them?", style: .title3)
            centredText("I\u{2019}ll remember the words and buttons on the pages you open and what each click does, so I\u{2019}m quicker there. It\u{2019}s kept on this Mac, and parts of it go to my AI when I do a job in that app. Password apps are never read.",
                        style: .body, color: DS.Colors.textSecondary)
            DottieKitButton(title: "Yes, learn them", kind: .primary) {
                DottieAppMemory.shared.setLearnsAppsAsUserGoes(true)
                goToPage(after: .learnApps)
            }
            .padding(.top, 6)
            DottieKitButton(title: "Not now", kind: .plain) {
                DottieAppMemory.shared.setLearnsAppsAsUserGoes(false)
                goToPage(after: .learnApps)
            }
            Spacer(minLength: 0)
        }
    }

    private var sayHiPage: some View {
        VStack(spacing: 16) {
            Spacer(minLength: 0)
            centredText("Hold these and say hi", style: .title3)
            HStack(spacing: 8) {
                ForEach(companionManager.globalPushToTalkShortcutMonitor.talkHotkey.keyCapsuleLabels, id: \.self) { keyLabel in
                    Text(DottieFirstRunPlan.keyCapTitle(forLabel: keyLabel))
                        .dottieTextStyle(.headline)
                        .foregroundColor(DS.Colors.textPrimary)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .overlay(RoundedRectangle(cornerRadius: DSRadius.medium, style: .continuous).stroke(DS.Colors.borderStrong, lineWidth: 1))
                }
            }
            centredText("I\u{2019}ll show you around and answer from the notch.", style: .body, color: DS.Colors.textSecondary)
            DottieKitButton(title: "Start", kind: .primary, action: onFinish)
                .padding(.top, 6)
            Spacer(minLength: 0)
        }
    }

    // MARK: - Permissions

    private func allowNextPermission() {
        let allowed = allowedPermissions
        let pageForAllowing = DottieFirstRunPlan.pageForAllowing(allowed: allowed, hasSeenReopenNotice: hasSeenReopenNotice)
        guard pageForAllowing == .permissions else {
            currentPage = pageForAllowing
            return
        }
        guard let nextPermission = DottieFirstRunPlan.nextPermissionToAsk(allowed: allowed),
              let permissionKind = DottiePermissions.Kind(rawValue: nextPermission.rawValue) else { return }
        isAsking = true
        Task { @MainActor in
            await permissions.ask(for: permissionKind)
            await permissions.refresh()
            isAsking = false
        }
    }

    /// Screen sharing (ScreenCaptureKit's own prompt) comes once Screen
    /// Recording is on, the same as the menu bar panel asked for it.
    private func continuePastPermissions() {
        companionManager.refreshAllPermissions()
        if companionManager.hasScreenRecordingPermission && !companionManager.hasScreenContentPermission {
            companionManager.requestScreenContentPermission()
        }
        goToPage(after: .permissions)
    }
}
