//
//  DottieEverydaySettings.swift
//  leanring-buddy
//
//  Home → Settings rows for the everyday pack: the type-to-ask and
//  fix-text shortcuts, focus mode (a toggle and what it blocks), and
//  undoing the last folder cleanup.
//

import AppKit
import SwiftUI

/// Rows for the Shortcuts group.
struct DottieEverydayShortcutRows: View {
    @ObservedObject var shortcuts: DottieGlobalShortcuts
    @ObservedObject var shortcutMonitor: GlobalPushToTalkShortcutMonitor
    @AppStorage(DottieTypeBar.speaksAnswersDefaultsKey) private var speaksTypedAnswers = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            shortcutRow(label: "Type to Dottie", action: .askBar)
            everydayRow(label: "Read typed answers out loud") {
                Toggle("", isOn: $speaksTypedAnswers)
                    .labelsHidden()
                    .toggleStyle(.switch)
            }
            shortcutRow(label: "Fix selected text", action: .fixText)
        }
    }

    private func shortcutRow(label: String, action: DottieGlobalShortcuts.Action) -> some View {
        let currentHotkey = shortcuts.hotkey(for: action)
        return VStack(alignment: .trailing, spacing: 4) {
            everydayRow(label: label) {
                HStack(spacing: 8) {
                    if currentHotkey != nil {
                        Button("Turn off") { _ = shortcuts.setHotkey(nil, for: action) }
                            .buttonStyle(DottiePressableStyle())
                            .font(.system(size: 11))
                            .foregroundColor(DS.Colors.textTertiary)
                            .pointerCursor()
                    }
                    ClickyHotkeyRecorderField(
                        hotkey: currentHotkey ?? DottieGlobalShortcuts.offPlaceholder,
                        onRecord: { shortcuts.setHotkey($0, for: action) },
                        onRecordingChanged: { isRecording in
                            shortcuts.isSuspendedForRecording = isRecording
                            shortcutMonitor.isSuspendedForRecording = isRecording
                        }
                    )
                }
            }
            if let problem = shortcuts.problems[action] {
                Text(problem)
                    .font(.system(size: 11))
                    .foregroundColor(DS.Colors.warningText)
            }
        }
    }
}

/// The Everyday group: focus mode and cleanup.
struct DottieEverydaySettings: View {
    @ObservedObject var focus: DottieFocus
    @AppStorage(DottieFocus.blockedAppsDefaultsKey) private var blockedApps = DottieFocus.defaultBlockedApps
    @AppStorage(DottieFocus.blockedSitesDefaultsKey) private var blockedSites = DottieFocus.defaultBlockedSites
    @AppStorage(DottieFocus.blocksGamesDefaultsKey) private var blocksGames = true
    @AppStorage(DottieFocus.defaultMinutesDefaultsKey) private var focusMinutes = 25
    @State private var cleanupMessage: String?
    @State private var hasCleanupToUndo = DottieEveryday.shared.cleanup.hasUndo

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            everydayRow(label: focus.isActive ? "Focus mode · \(focus.minutesLeft) min left" : "Focus mode") {
                Toggle("", isOn: Binding(
                    get: { focus.isActive },
                    set: { isOn in
                        if isOn {
                            _ = focus.start(minutes: Double(focusMinutes), block: [])
                        } else {
                            focus.stop(reason: .stoppedByUser)
                        }
                    }
                ))
                .labelsHidden()
                .toggleStyle(.switch)
            }
            everydayRow(label: "Focus for") {
                DottieFocusMinutesPicker(minutes: $focusMinutes)
            }
            VStack(alignment: .leading, spacing: 6) {
                Text("Apps to block")
                    .dottieTextStyle(.body)
                    .foregroundColor(DS.Colors.textPrimary)
                TextField("", text: $blockedApps)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 12))
                Text("Sites to block")
                    .dottieTextStyle(.body)
                    .foregroundColor(DS.Colors.textPrimary)
                TextField("", text: $blockedSites)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 12))
            }
            everydayRow(label: "Block games too") {
                Toggle("", isOn: $blocksGames)
                    .labelsHidden()
                    .toggleStyle(.switch)
            }

            everydayRow(label: "Last folder cleanup") {
                Button("Undo it") {
                    cleanupMessage = DottieEveryday.shared.cleanup.undoLastCleanup()
                    hasCleanupToUndo = DottieEveryday.shared.cleanup.hasUndo
                }
                .disabled(!hasCleanupToUndo)
            }
            if let cleanupMessage {
                everydayHint(cleanupMessage)
            }
        }
        .onAppear {
            hasCleanupToUndo = DottieEveryday.shared.cleanup.hasUndo
        }
    }
}

// MARK: - Row styling (matches Home's settings rows)

private func everydayRow<Accessory: View>(label: String, @ViewBuilder accessory: () -> Accessory) -> some View {
    HStack {
        Text(label)
            .dottieTextStyle(.body)
            .foregroundColor(DS.Colors.textPrimary)
        Spacer()
        accessory()
            .dottieTextStyle(.body)
    }
}

private func everydayHint(_ text: String) -> some View {
    Text(text)
        .dottieTextStyle(.caption)
        .foregroundColor(DS.Colors.textTertiary)
        .fixedSize(horizontal: false, vertical: true)
}

// MARK: - Focus minutes

/// The minutes focus mode lasts: the usual lengths as buttons, plus a box
/// to type any other number. Kept apart so the rules can be tested.
enum DottieFocusMinutesChoice {
    static let presetMinutes = [15, 25, 45, 60, 90]
    static let shortestMinutes = 1
    static let longestMinutes = 480

    /// A typed number kept inside what focus mode can run for.
    static func clamped(_ typedMinutes: Int) -> Int {
        min(max(typedMinutes, shortestMinutes), longestMinutes)
    }
}

/// Click a length, or click the box and type one.
struct DottieFocusMinutesPicker: View {
    @Binding var minutes: Int

    var body: some View {
        HStack(spacing: 4) {
            ForEach(DottieFocusMinutesChoice.presetMinutes, id: \.self) { presetMinutes in
                DottieFocusMinutesChip(
                    title: "\(presetMinutes)",
                    isSelected: minutes == presetMinutes
                ) {
                    withAnimation(.spring(response: 0.25, dampingFraction: 0.8)) {
                        minutes = presetMinutes
                    }
                }
            }
            TextField("", value: Binding(
                get: { minutes },
                set: { typedMinutes in minutes = DottieFocusMinutesChoice.clamped(typedMinutes) }
            ), format: .number)
                .textFieldStyle(.roundedBorder)
                .multilineTextAlignment(.center)
                .frame(width: 48)
                .help("Type any number of minutes")
            Text("min")
                .dottieTextStyle(.body)
                .foregroundColor(DS.Colors.textSecondary)
        }
    }
}

private struct DottieFocusMinutesChip: View {
    let title: String
    let isSelected: Bool
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            Text(title)
                .dottieTextStyle(isSelected ? .captionEmphasised : .caption)
                .foregroundColor(isSelected ? .white : DS.Colors.textPrimary)
                .frame(minWidth: 30)
                .padding(.vertical, 4)
                .background(
                    Capsule(style: .continuous)
                        .fill(isSelected ? DS.Colors.accent : (isHovered ? DS.Colors.surface3 : DS.Colors.surface2))
                )
                .contentShape(Capsule(style: .continuous))
        }
        .buttonStyle(DottiePressableStyle())
        .onHover { hovering in isHovered = hovering }
        .pointerCursor()
    }
}
