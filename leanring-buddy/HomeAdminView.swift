//
//  HomeAdminView.swift
//  leanring-buddy
//
//  Home → Admin in the revamp's design (94b-more-you.js, adminPage), the
//  secret tab (DottieAdminMode): admin unlocks (every
//  profile cosmetic, a free level) and beta features (the human auto
//  typer). Only in the sidebar once the secret phrase was said to Dottie.
//

import AppKit
import SwiftUI

struct HomeAdminView: View {
    @ObservedObject var companionManager: CompanionManager
    @ObservedObject private var adminMode = DottieAdminMode.shared
    @ObservedObject private var levels = DottieLevels.shared
    @ObservedObject private var autoTyper = DottieAutoTyper.shared
    @AppStorage(DottieExtraFeatures.shownDefaultsKey) private var showsExtraFeatures = false
    @AppStorage("dottieAutoTyperDraftText") private var draftText = ""

    var body: some View {
        VStack(spacing: 0) {
            HomePageHeader(title: "Admin") {
                Text("You found the secret tab.")
                    .dottieTextStyle(.caption)
                    .foregroundColor(DS.Colors.textTertiary)
                DottieBadge(title: "Beta", tone: .premium)
            }
            HomeMorePageColumn(contentWidth: 720) {
                HomeMoreGroup(title: "Extra features") {
                    HomeMoreRow(
                        title: "Show the extra features",
                        subtitle: "Smart Home, Code, games, levels and cursor shapes. Hidden from everyone else; nothing saved is deleted.",
                        trailing: {
                            DottieToggle(isOn: $showsExtraFeatures, accessibilityTitle: "Show the extra features")
                        }
                    )
                }

                HomeMoreGroup(title: "Admin unlocks") {
                    HomeMoreRow(
                        title: "Unlock every profile cosmetic",
                        subtitle: "Every cursor shape and notch effect, whatever Dottie\u{2019}s level.",
                        trailing: {
                            DottieToggle(
                                isOn: Binding(get: { levels.isEveryUnlockOpenedByAdmin }, set: { levels.setEveryUnlockOpenedByAdmin($0) }),
                                accessibilityTitle: "Unlock every profile cosmetic"
                            )
                        }
                    )
                    HomeMoreRowDivider()
                    HomeMoreRow(title: "Level \(levels.level) · \(levels.levelName)", trailing: {
                        DottieKitButton(title: "Skip to level \(levels.level + 1)", kind: .secondary) { levels.adminGrantNextLevel() }
                    })
                }

                autoTyperCard

                HomeAppTasksAdminSection()

                HomeMoreGroup(title: "Hide this tab", subtitle: "Takes the admin unlocks back and hides this tab until you say the phrase to Dottie again.") {
                    HomeMoreRow(title: "Lock the Admin tab", trailing: {
                        DottieKitButton(title: "Lock", systemImageName: "lock", kind: .secondary) { adminMode.lock() }
                    })
                }
            }
        }
    }

    // MARK: - Auto typer

    /// The human auto typer (adminPage's "Human auto typer"): what it does,
    /// the text box, Start and Paste, the count, four sliders and two
    /// switches, all on one card.
    private var autoTyperCard: some View {
        HomeMoreCard(padding: EdgeInsets(top: 14, leading: 16, bottom: 16, trailing: 16)) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 8) {
                    Text("Human auto typer")
                        .dottieTextStyle(.bodyEmphasised)
                        .foregroundColor(DS.Colors.textPrimary)
                    DottieBadge(title: "Beta", tone: .premium)
                }
                Text("Types into the app you were using, one real key press at a time, with uneven speed, pauses and typos it fixes. Esc stops it.")
                    .dottieTextStyle(.caption)
                    .foregroundColor(DS.Colors.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)

                HomeMoreTextBox(text: $draftText, placeholder: "Paste a paragraph or code\u{2026}", minimumHeight: 84, usesMonospacedFont: true)
                    .frame(maxHeight: 240)

                HStack(spacing: 8) {
                    if autoTyper.isBusy {
                        DottieKitButton(title: "Stop", systemImageName: "stop.fill", kind: .secondary) { autoTyper.stop() }
                    } else {
                        DottieKitButton(title: "Start typing", systemImageName: "play.fill", kind: .primary) {
                            autoTyper.start(text: draftText, handFocusBackToPreviousApp: true)
                        }
                        .disabled(draftText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                    DottieKitButton(title: "Paste from clipboard", systemImageName: "doc.on.doc", kind: .secondary) {
                        draftText = NSPasteboard.general.string(forType: .string) ?? draftText
                    }
                    if !draftText.isEmpty && !autoTyper.isBusy {
                        DottieKitButton(title: "Clear", kind: .plain) { draftText = "" }
                    }
                    Spacer(minLength: 0)
                    Text(HomeMorePagesPlan.characterCountText(draftText.count))
                        .dottieTextStyle(.caption)
                        .foregroundColor(DS.Colors.textTertiary)
                }

                autoTyperStatus

                LazyVGrid(columns: [GridItem(.flexible(), spacing: 24), GridItem(.flexible(), spacing: 24)], alignment: .leading, spacing: 14) {
                    HomeMoreSlider(
                        label: "Speed",
                        valueText: "\(Int(autoTyper.settings.wordsPerMinute)) words a minute",
                        value: $autoTyper.settings.wordsPerMinute,
                        range: 20...160,
                        step: 5
                    )
                    HomeMoreSlider(
                        label: "Typos",
                        valueText: autoTyper.settings.typoChance == 0 ? "none" : "about \(Int((autoTyper.settings.typoChance * 100).rounded())) in 100 letters",
                        value: $autoTyper.settings.typoChance,
                        range: 0...0.12,
                        step: 0.01
                    )
                    HomeMoreSlider(
                        label: "Unevenness",
                        valueText: unevennessText,
                        value: $autoTyper.settings.speedVariation,
                        range: 0...1,
                        step: 0.1
                    )
                    HomeMoreSlider(
                        label: "Wait before typing",
                        valueText: "\(Int(autoTyper.settings.startDelaySeconds)) s",
                        value: $autoTyper.settings.startDelaySeconds,
                        range: 1...10,
                        step: 1
                    )
                }
                switchRow(label: "Stop to think now and then", isOn: $autoTyper.settings.thinkingPauses)
                switchRow(label: "Typing a new file in a code editor", isOn: $autoTyper.settings.editorIndentsNewLines)
                Text("Turn this on for code editors like VS Code, IntelliJ or Xcode, in a new or empty file: the editor\u{2019}s own indentation and the brackets, quotes and tags it adds itself don\u{2019}t double up. You can also say \u{201C}type what\u{2019}s on my clipboard like a human\u{201D} to Dottie.")
                    .dottieTextStyle(.caption)
                    .foregroundColor(DS.Colors.textTertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func switchRow(label: String, isOn: Binding<Bool>) -> some View {
        HStack {
            Text(label)
                .dottieTextStyle(.body)
                .foregroundColor(DS.Colors.textPrimary)
            Spacer(minLength: 12)
            DottieToggle(isOn: isOn, accessibilityTitle: label)
        }
        .frame(height: 24)
    }

    private var unevennessText: String {
        switch autoTyper.settings.speedVariation {
        case ..<0.25: return "steady"
        case ..<0.6: return "natural"
        default: return "very uneven"
        }
    }

    @ViewBuilder
    private var autoTyperStatus: some View {
        switch autoTyper.phase {
        case .idle:
            if let lastProblemText = autoTyper.lastProblemText {
                Text(lastProblemText)
                    .font(.system(size: 11))
                    .foregroundColor(DS.Colors.warningText)
            }
        case .countingDown(let secondsLeft):
            Text("Click where it should type. Starting in \(secondsLeft)…")
                .font(.system(size: 12, weight: .medium))
                .foregroundColor(DS.Colors.accentText)
        case .typing:
            VStack(alignment: .leading, spacing: 4) {
                ProgressView(value: Double(autoTyper.typedCharacterCount), total: Double(max(autoTyper.totalCharacterCount, 1)))
                    .tint(DS.Colors.accent)
                Text("Typing at about \(Int(autoTyper.currentWordsPerMinute)) words a minute · \(autoTyper.fixedTypoCount) typos fixed · Esc stops")
                    .font(.system(size: 11))
                    .foregroundColor(DS.Colors.textTertiary)
            }
        case .finished:
            Text("Done: \(autoTyper.totalCharacterCount) characters, \(autoTyper.fixedTypoCount) typos fixed along the way.")
                .font(.system(size: 11))
                .foregroundColor(DS.Colors.success)
        case .stopped:
            Text("Stopped after \(autoTyper.typedCharacterCount) of \(autoTyper.totalCharacterCount) characters.")
                .font(.system(size: 11))
                .foregroundColor(DS.Colors.textTertiary)
        }
    }
}
