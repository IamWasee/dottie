//
//  CompanionPanelView.swift
//  leanring-buddy
//
//  The menu bar panel in the revamp's design (design step 6, 70-menubar.js):
//  a small dark panel under Dottie's menu bar icon. Dottie's eyes, name and
//  status, how to talk and type to her, a banner when she's offline or a
//  permission is off, her voice, the Dots at work, away mode, gameplay
//  recording, Open Home and Quit. Before she's set up it shows the setup
//  steps instead. Always dark; it never takes focus.
//

import AVFoundation
import SwiftUI

struct CompanionPanelView: View {
    @ObservedObject var companionManager: CompanionManager
    @ObservedObject private var gameplayRecorder = DottieGameplayRecorder.shared
    @ObservedObject private var awayMode = DottieAwayMode.shared
    @ObservedObject private var clickyRoster: ClickyRoster
    @State private var chosenKokoroVoiceName = DottieKokoroVoices.chosenVoice().name

    init(companionManager: CompanionManager) {
        self.companionManager = companionManager
        self._clickyRoster = ObservedObject(wrappedValue: companionManager.clickyRoster)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            panelHeader
            if companionManager.hasCompletedOnboarding {
                talkHint
                if !companionManager.allPermissionsGranted {
                    permissionBanner
                } else if !clickyRoster.isNetworkAvailable {
                    offlineBanner
                }
            } else {
                // First run happens in its own window; this reopens it.
                VStack(alignment: .leading, spacing: 10) {
                    Text("Let\u{2019}s get you set up: a few permissions, a voice, then say hi.")
                        .dottieTextStyle(.caption)
                        .foregroundColor(DS.Colors.floatTextSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                    DottieKitButton(title: "Set up Dottie", kind: .primary, surfaceKind: .floating) {
                        companionManager.firstRunWindowManager.show()
                    }
                }
                .padding(.horizontal, 8)
                .padding(.bottom, 10)
            }

            if companionManager.hasCompletedOnboarding {
                panelRule
                voiceRow
                dotsRow
                awayModeRow
                // The owner's only, and shown while one runs so it can be stopped.
                if DottieExtraFeatures.isShown(.gameplayRecording) || gameplayRecorder.isRecording {
                    gameplayRecordingRow
                }
            }
            panelRule
            if companionManager.hasCompletedOnboarding {
                PanelRow(systemImageName: "house", title: "Open Home") {
                    companionManager.openHomeWindow()
                }
                PanelRow(systemImageName: "play.circle", title: "Replay the intro") {
                    companionManager.replayOnboarding()
                }
            }
            PanelRow(systemImageName: "power", title: "Quit Dottie", trailingText: "\u{2318}Q") {
                NSApp.terminate(nil)
            }
        }
        .padding(.top, 12)
        .padding(.bottom, 8)
        .padding(.horizontal, 8)
        .frame(width: 272)
        .background(panelBackground)
        .environment(\.colorScheme, .dark)
    }

    // MARK: - Header

    private var panelStatus: MenuBarPanelPlan.Status {
        let voiceActivity: MenuBarPanelPlan.VoiceActivity
        switch companionManager.voiceState {
        case .idle: voiceActivity = .idle
        case .listening: voiceActivity = .listening
        case .processing: voiceActivity = .thinking
        case .responding: voiceActivity = .speaking
        }
        return MenuBarPanelPlan.status(
            hasCompletedOnboarding: companionManager.hasCompletedOnboarding,
            allPermissionsGranted: companionManager.allPermissionsGranted,
            isOnline: clickyRoster.isNetworkAvailable,
            voiceActivity: voiceActivity
        )
    }

    private var panelHeader: some View {
        let status = panelStatus
        return HStack(spacing: 10) {
            DottieEyesBadge(size: 32, cornerRadius: 9)
            VStack(alignment: .leading, spacing: 2) {
                Text("Dottie")
                    .dottieTextStyle(.bodyEmphasised)
                    .foregroundColor(DS.Colors.floatTextPrimary)
                HStack(spacing: 5) {
                    DottieStatusDot(status: statusDotStatus(status.light), surfaceKind: .floating, diameter: 6)
                    Text(status.text)
                        .dottieTextStyle(.caption)
                        .foregroundColor(DS.Colors.floatTextSecondary)
                }
            }
            Spacer(minLength: 0)
            if companionManager.voiceState == .listening {
                HStack(spacing: 2) {
                    ForEach(Array([5.0, 10, 14, 8, 12, 6].enumerated()), id: \.offset) { _, barHeight in
                        RoundedRectangle(cornerRadius: 1)
                            .fill(DS.Colors.floatProgress)
                            .frame(width: 2, height: barHeight)
                    }
                }
            }
        }
        .padding(.horizontal, 8)
        .padding(.bottom, 8)
    }

    private func statusDotStatus(_ statusLight: MenuBarPanelPlan.StatusLight) -> DottieStatusDot.Status {
        switch statusLight {
        case .ready: return .done
        case .busy: return .working
        case .needsYou: return .needsYou
        case .off: return .idle
        }
    }

    private var talkHint: some View {
        PanelTalkShortcutHint(shortcutMonitor: companionManager.globalPushToTalkShortcutMonitor,
                              globalShortcuts: DottieEveryday.shared.shortcuts)
            .padding(.horizontal, 8)
            .padding(.bottom, 8)
    }

    // MARK: - Banners

    @ViewBuilder
    private var permissionBanner: some View {
        if let missingPermission = MenuBarPanelPlan.firstMissingPermission(
            hasMicrophone: companionManager.hasMicrophonePermission,
            hasScreenRecording: companionManager.hasScreenRecordingPermission,
            hasScreenContent: companionManager.hasScreenContentPermission,
            hasAccessibility: companionManager.hasAccessibilityPermission
        ) {
            HStack(spacing: 8) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 13))
                    .foregroundColor(DS.Colors.floatNeedsYou)
                VStack(alignment: .leading, spacing: 1) {
                    Text(missingPermission.title)
                        .dottieTextStyle(.captionEmphasised)
                        .foregroundColor(DS.Colors.floatTextPrimary)
                    Text(missingPermission.explanation)
                        .dottieTextStyle(.caption)
                        .foregroundColor(DS.Colors.floatTextSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                DottieKitButton(title: "Fix", kind: .plain, surfaceKind: .floating) {
                    companionManager.openSettingsWindow(showingGroup: DottieSettingsPage.permissions.rawValue)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(RoundedRectangle(cornerRadius: DSRadius.medium, style: .continuous).fill(DS.Colors.floatNeedsYouTint))
            .overlay(RoundedRectangle(cornerRadius: DSRadius.medium, style: .continuous).stroke(DS.Colors.floatNeedsYouLine, lineWidth: 1))
            .padding(.bottom, 8)
        }
    }

    private var offlineBanner: some View {
        HStack(spacing: 8) {
            Image(systemName: "wifi.slash")
                .font(.system(size: 13))
                .foregroundColor(DS.Colors.floatTextSecondary)
            Text(MenuBarPanelPlan.offlineBannerText)
                .dottieTextStyle(.caption)
                .foregroundColor(DS.Colors.floatTextSecondary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(RoundedRectangle(cornerRadius: DSRadius.medium, style: .continuous).fill(DS.Colors.floatRaised))
        .padding(.bottom, 8)
    }

    private var panelRule: some View {
        Rectangle()
            .fill(DS.Colors.floatHairline)
            .frame(height: 1)
            .padding(.vertical, 4)
    }

    // MARK: - Rows

    /// Picks Dottie's on-Mac Kokoro voice. Picking one plays a sample.
    private var voiceRow: some View {
        Menu {
            ForEach(DottieKokoroVoices.all) { voice in
                Button {
                    DottieKokoroVoices.choose(voice.name)
                    chosenKokoroVoiceName = voice.name
                    DottieKokoroSpeaker.shared.togglePreview(voice)
                } label: {
                    if voice.name == chosenKokoroVoiceName {
                        Label("\(voice.name) \u{00B7} \(voice.sound)", systemImage: "checkmark")
                    } else {
                        Text("\(voice.name) \u{00B7} \(voice.sound)")
                    }
                }
            }
        } label: {
            PanelRowLabel(systemImageName: "speaker.wave.2", title: "Voice", trailingText: chosenKokoroVoiceName, showsChevron: true)
        }
        // The button menu style with a plain button draws the whole row as its label.
        .menuStyle(.button)
        .buttonStyle(PanelRowButtonStyle())
        .menuIndicator(.hidden)
        .pointerCursor()
        .help("Pick Dottie's voice; each plays a short sample")
    }

    private var dotsRow: some View {
        let dockedAgents = clickyRoster.agents.filter { agent in
            let dotState = HomeDotPage.dotState(of: agent, in: clickyRoster)
            return dotState == .working || dotState == .needsYou
        }
        let needingYouCount = clickyRoster.agents.filter { HomeDotPage.dotState(of: $0, in: clickyRoster) == .needsYou }.count
        return Button {
            DottieHomeNavigator.shared.requestedSection = .clickys
            companionManager.openHomeWindow()
        } label: {
            HStack(spacing: 10) {
                Image(systemName: "circle.grid.2x2")
                    .font(.system(size: 13))
                    .foregroundColor(DS.Colors.floatTextSecondary)
                    .frame(width: 16)
                Text(MenuBarPanelPlan.dotsLine(workingCount: dockedAgents.count - needingYouCount, needingYouCount: needingYouCount))
                    .dottieTextStyle(.body)
                    .foregroundColor(DS.Colors.floatTextPrimary)
                Spacer(minLength: 0)
                HStack(spacing: -4) {
                    ForEach(dockedAgents.prefix(3)) { agent in
                        DottieDotLogo(identity: clickyRoster.dotIdentity(for: agent), size: 18)
                            .overlay(RoundedRectangle(cornerRadius: 5, style: .continuous).stroke(DS.Colors.floatPanel, lineWidth: 1.5))
                    }
                }
            }
            .padding(.horizontal, 8)
            .frame(height: 30)
            .contentShape(Rectangle())
        }
        .buttonStyle(PanelRowButtonStyle())
        .pointerCursor()
    }

    /// Away mode (DottieAwayMode): Dottie keeps working while the user is
    /// gone and asks their phone before anything risky.
    private var awayModeRow: some View {
        HStack(spacing: 10) {
            Image(systemName: awayMode.isAway ? "figure.walk.departure" : "figure.walk")
                .font(.system(size: 13))
                .foregroundColor(awayMode.isAway ? DS.Colors.floatProgress : DS.Colors.floatTextSecondary)
                .frame(width: 16)
            Text("I\u{2019}m away")
                .dottieTextStyle(.body)
                .foregroundColor(DS.Colors.floatTextPrimary)
            Spacer(minLength: 0)
            DottieToggle(
                isOn: Binding(get: { awayMode.isAway }, set: { awayMode.setAway($0, from: "the menu bar") }),
                accessibilityTitle: "I'm away",
                surfaceKind: .floating
            )
        }
        .padding(.horizontal, 8)
        .frame(height: 30)
        .help(awayMode.isAway ? "Risky steps go to your phone" : "Keep working, and ask my phone before anything risky")
    }

    /// Records the user's own play (every new frame plus keys and mouse) as
    /// training data for Dottie's game reflexes.
    private var gameplayRecordingRow: some View {
        let detailText: String
        if gameplayRecorder.isRecording {
            detailText = "\(gameplayRecorder.savedFrameCount.formatted()) frames \u{00B7} \(ByteCountFormatter.string(fromByteCount: gameplayRecorder.savedByteCount, countStyle: .file))"
        } else {
            detailText = gameplayRecorder.problemMessage ?? ""
        }
        return HStack(spacing: 10) {
            Button {
                gameplayRecorder.toggleRecording()
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: gameplayRecorder.isRecording ? "stop.circle.fill" : "record.circle")
                        .font(.system(size: 13))
                        .foregroundColor(gameplayRecorder.isRecording ? DS.Colors.floatFailed : DS.Colors.floatTextSecondary)
                        .frame(width: 16)
                    VStack(alignment: .leading, spacing: 0) {
                        Text(gameplayRecorder.isRecording ? "Stop recording" : "Record gameplay")
                            .dottieTextStyle(.body)
                            .foregroundColor(DS.Colors.floatTextPrimary)
                        if !detailText.isEmpty {
                            Text(detailText)
                                .dottieTextStyle(.caption)
                                .foregroundColor(gameplayRecorder.problemMessage != nil && !gameplayRecorder.isRecording
                                                 ? DS.Colors.floatNeedsYou : DS.Colors.floatTextTertiary)
                                .lineLimit(1)
                        }
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .pointerCursor()
            .disabled(gameplayRecorder.isStarting)
            .help("Save every frame of the screen with your keys and mouse, on this Mac")
            DottieIconButton(systemImageName: "folder", helpText: "Show the recorded gameplay in Finder", surfaceKind: .floating) {
                gameplayRecorder.openGameDataFolder()
            }
        }
        .padding(.horizontal, 8)
        .frame(minHeight: 30)
    }

    // MARK: - Visual Helpers

    private var panelBackground: some View {
        let panelOutline = RoundedRectangle(cornerRadius: DSRadius.extraLarge, style: .continuous)
        return panelOutline
            .fill(DS.Colors.floatPanel)
            .overlay(panelOutline.stroke(DS.Colors.floatHairline, lineWidth: 1))
    }
}

/// "Hold ⌃ ⌥ to talk, or press ⌥ Space to type." Watches the shortcut
/// monitors so the hint changes as soon as a new shortcut is recorded.
private struct PanelTalkShortcutHint: View {
    @ObservedObject var shortcutMonitor: GlobalPushToTalkShortcutMonitor
    @ObservedObject var globalShortcuts: DottieGlobalShortcuts

    var body: some View {
        let typeShortcutText = globalShortcuts.hotkey(for: .askBar).map { ", or press \($0.displayText) to type" } ?? ""
        Text("Hold \(shortcutMonitor.talkHotkey.displayText) to talk\(typeShortcutText)")
            .dottieTextStyle(.caption)
            .foregroundColor(DS.Colors.floatTextTertiary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// A panel row's look: an icon, a title and something on the right.
private struct PanelRowLabel: View {
    let systemImageName: String
    let title: String
    var trailingText: String?
    var showsChevron = false

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: systemImageName)
                .font(.system(size: 13))
                .foregroundColor(DS.Colors.floatTextSecondary)
                .frame(width: 16)
            Text(title)
                .dottieTextStyle(.body)
                .foregroundColor(DS.Colors.floatTextPrimary)
            Spacer(minLength: 0)
            if let trailingText {
                Text(trailingText)
                    .dottieTextStyle(.caption)
                    .foregroundColor(DS.Colors.floatTextTertiary)
            }
            if showsChevron {
                Image(systemName: "chevron.up.chevron.down")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundColor(DS.Colors.floatTextTertiary)
            }
        }
        .padding(.horizontal, 8)
        .frame(height: 30)
        .contentShape(Rectangle())
    }
}

/// A row you click, with the hover highlight from the design.
private struct PanelRow: View {
    let systemImageName: String
    let title: String
    var trailingText: String?
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            PanelRowLabel(systemImageName: systemImageName, title: title, trailingText: trailingText)
        }
        .buttonStyle(PanelRowButtonStyle())
        .pointerCursor()
    }
}

private struct PanelRowButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        PanelRowButtonBody(configuration: configuration)
    }
}

private struct PanelRowButtonBody: View {
    let configuration: ButtonStyleConfiguration
    @State private var isHovered = false

    var body: some View {
        configuration.label
            .background(
                RoundedRectangle(cornerRadius: DSRadius.small, style: .continuous)
                    .fill(isHovered || configuration.isPressed ? DS.Colors.floatRaised : Color.clear)
            )
            .onHover { isHovered = $0 }
    }
}
