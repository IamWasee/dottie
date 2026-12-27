//
//  HomeMeetingsView.swift
//  leanring-buddy
//
//  Home → Meetings in the revamp's design (94b-more-you.js: meetingsPage,
//  meetingsLivePage): the meeting card at the top (off, or taking notes
//  with its timer), live help (its switch and notes for Dottie), the live
//  transcript and the suggested answer while it runs, and every saved
//  meeting's notes.
//

import AppKit
import SwiftUI

struct HomeMeetingsView: View {
    @ObservedObject var meetingRecorder: DottieMeetingRecorder

    var body: some View {
        VStack(spacing: 0) {
            HomePageHeader(title: "Meetings") {
                DottieIconButton(systemImageName: "folder", helpText: "Show saved meetings in Finder") {
                    NSWorkspace.shared.open(DottieMeetingRecorder.meetingsFolderURL)
                }
            }
            HomeMorePageColumn(contentWidth: 720) {
                meetingCard
                if let statusNote = meetingRecorder.statusNote {
                    HomeMoreIntro(text: statusNote)
                }
                if meetingRecorder.isRecording {
                    HomeMeetingLiveTranscript(meetingRecorder: meetingRecorder, liveHelp: meetingRecorder.liveHelp)
                } else {
                    HomeMeetingLiveHelpSettings(meetingRecorder: meetingRecorder)
                    savedMeetings
                }
            }
        }
        .onAppear { meetingRecorder.reloadPastMeetings() }
    }

    /// The big card at the top (meetingHero): off, writing up, or taking
    /// notes with the time so far.
    private var meetingCard: some View {
        let isLive = meetingRecorder.isRecording
        return HomeMoreCard(cornerRadius: 12, fill: isLive ? DS.Colors.accentSubtle : DS.Colors.surface1, padding: EdgeInsets(top: 16, leading: 16, bottom: 16, trailing: 16)) {
            HStack(spacing: 14) {
                HomeMoreIconTile(systemImageName: isLive ? "record.circle" : "mic", size: 44, colourFamily: isLive ? DotPalette.coral : nil)
                VStack(alignment: .leading, spacing: 3) {
                    Text(cardTitle)
                        .dottieTextStyle(.headline)
                        .foregroundColor(DS.Colors.textPrimary)
                    Text(isLive
                         ? "Listening to your mic and the Mac\u{2019}s audio. The audio isn\u{2019}t saved. The words are, with your notes."
                         : "Dottie writes down what\u{2019}s said, then saves notes with decisions and action items. Or just say \u{201C}take notes\u{201D}.")
                        .dottieTextStyle(.caption)
                        .foregroundColor(DS.Colors.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 8)
                if isLive {
                    DottieKitButton(title: "Stop and save", systemImageName: "stop.fill", kind: .secondary) {
                        _ = meetingRecorder.stop()
                    }
                    .keyboardShortcut(.defaultAction)
                } else if meetingRecorder.isSummarizing {
                    ProgressView().controlSize(.small)
                } else {
                    DottieKitButton(title: "Start taking notes", systemImageName: "mic", kind: .primary) {
                        Task { _ = await meetingRecorder.start() }
                    }
                }
            }
        }
    }

    private var cardTitle: String {
        if meetingRecorder.isRecording {
            return "Taking notes · \(meetingRecorder.elapsedText)"
        }
        if meetingRecorder.isSummarizing { return "Writing up the notes\u{2026}" }
        return "Meeting notes are off"
    }

    private var savedMeetings: some View {
        HomeMoreGroup(title: "Saved meetings") {
            if meetingRecorder.pastMeetings.isEmpty {
                HomeMoreRow(title: "No meetings yet", subtitle: "Notes from each meeting show up here.", trailing: { EmptyView() })
            }
            ForEach(Array(meetingRecorder.pastMeetings.enumerated()), id: \.element.id) { meetingIndex, meeting in
                if meetingIndex > 0 { HomeMoreRowDivider() }
                let notesText = (try? String(contentsOf: meeting.fileURL, encoding: .utf8)) ?? ""
                HomeMoreRow(
                    title: meeting.title,
                    subtitle: HomeMorePagesPlan.meetingSubtitle(
                        startedAt: meeting.date,
                        durationSeconds: nil,
                        actionItemCount: HomeMorePagesPlan.actionItemCount(inMeetingNotes: notesText),
                        now: Date()
                    ),
                    leading: { HomeMoreIconTile(systemImageName: "doc.text", size: 32) },
                    trailing: {
                        DottieKitButton(title: "Open notes", kind: .secondary) { NSWorkspace.shared.open(meeting.fileURL) }
                    }
                )
            }
        }
    }
}

/// While notes are being taken (meetingsLivePage): what each side says,
/// "Them" and "You", and the suggested answer as it also shows in the notch.
private struct HomeMeetingLiveTranscript: View {
    @ObservedObject var meetingRecorder: DottieMeetingRecorder
    @ObservedObject var liveHelp: DottieMeetingLiveHelp

    var body: some View {
        HomeMoreGroup(title: "Live transcript") {
            if liveHelp.isRunning {
                let recentLines = Array(liveHelp.liveLines.suffix(12))
                if recentLines.isEmpty {
                    HomeMoreRow(title: "Listening", subtitle: "What each side says shows up here as it\u{2019}s said.", trailing: { EmptyView() })
                }
                ForEach(Array(recentLines.enumerated()), id: \.element.id) { lineIndex, liveLine in
                    if lineIndex > 0 { HomeMoreRowDivider() }
                    saidRow(speakerName: liveLine.speakerName, text: liveLine.text)
                }
            } else {
                let recentLines = Array(meetingRecorder.transcriptLines.suffix(30))
                if recentLines.isEmpty {
                    HomeMoreRow(title: "Listening", subtitle: "The first lines show up within a minute.", trailing: { EmptyView() })
                }
                ForEach(Array(recentLines.enumerated()), id: \.offset) { lineIndex, line in
                    if lineIndex > 0 { HomeMoreRowDivider() }
                    saidRow(speakerName: nil, text: line)
                }
            }
        }
        if let statusNote = liveHelp.statusNote {
            HomeMoreIntro(text: statusNote)
        }
        if let latestSuggestion = liveHelp.latestSuggestion, !latestSuggestion.suggestedLines.isEmpty {
            HomeMoreCard(fill: DS.Colors.surface2, padding: EdgeInsets(top: 12, leading: 14, bottom: 12, trailing: 14)) {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 6) {
                        Image(systemName: "sparkles")
                            .font(.system(size: 12))
                        Text("You could say")
                            .dottieTextStyle(.captionEmphasised)
                    }
                    .foregroundColor(DS.Colors.accentText)
                    ForEach(Array(latestSuggestion.suggestedLines.enumerated()), id: \.offset) { _, suggestedLine in
                        Text(suggestedLine)
                            .dottieTextStyle(.body)
                            .foregroundColor(DS.Colors.textPrimary)
                            .textSelection(.enabled)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Text("Shown in the notch too, never spoken.")
                        .dottieTextStyle(.caption)
                        .foregroundColor(DS.Colors.textTertiary)
                }
            }
        }
    }

    private func saidRow(speakerName: String?, text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            if let speakerName {
                Text(speakerName)
                    .dottieTextStyle(.captionEmphasised)
                    .foregroundColor(speakerName == "You" ? DS.Colors.accentText : DS.Colors.textSecondary)
                    .frame(width: 44, alignment: .leading)
            }
            Text(text)
                .dottieTextStyle(.body)
                .foregroundColor(text.hasPrefix("[") ? DS.Colors.textTertiary : DS.Colors.textPrimary)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
    }
}

/// Live help's switch and the notes for Dottie, before a meeting.
private struct HomeMeetingLiveHelpSettings: View {
    @ObservedObject var meetingRecorder: DottieMeetingRecorder
    @State private var isLiveHelpEnabled = DottieMeetingLiveHelp.isEnabled
    @AppStorage(DottieMeetingLiveHelp.prepNotesDefaultsKey) private var prepNotes = ""

    var body: some View {
        HomeMoreGroup(title: "Live help") {
            HomeMoreRow(
                title: "Suggest answers during the meeting",
                subtitle: "When someone asks you something, a short answer shows in the notch, never out loud. \u{2318}\u{21E7}Return asks any time.",
                trailing: {
                    DottieToggle(
                        isOn: Binding(
                            get: { isLiveHelpEnabled },
                            set: { newValue in
                                isLiveHelpEnabled = newValue
                                meetingRecorder.setLiveHelpEnabled(newValue)
                            }
                        ),
                        accessibilityTitle: "Suggest answers during the meeting"
                    )
                }
            )
        }
        VStack(alignment: .leading, spacing: 6) {
            Text("Notes for Dottie")
                .dottieTextStyle(.bodyEmphasised)
                .foregroundColor(DS.Colors.textPrimary)
            HomeMoreTextBox(
                text: $prepNotes,
                placeholder: "The agenda, who you\u{2019}re meeting, prices, what you want out of it. Live help uses these.",
                minimumHeight: 72
            )
        }
    }
}

/// A titled card, the same look as the other Home sections.
struct HomeCard<Content: View>: View {
    let title: String
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title.uppercased())
                .font(.system(size: 10, weight: .semibold))
                .foregroundColor(DS.Colors.textTertiary)
            VStack(alignment: .leading, spacing: 10) {
                content()
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: DS.CornerRadius.large, style: .continuous)
                    .fill(DS.Colors.surface1)
            )
            .overlay(
                RoundedRectangle(cornerRadius: DS.CornerRadius.large, style: .continuous)
                    .stroke(DS.Colors.borderSubtle, lineWidth: 0.5)
            )
        }
    }
}

struct HomeHint: View {
    let text: String

    init(_ text: String) {
        self.text = text
    }

    var body: some View {
        Text(text)
            .font(.system(size: 11))
            .foregroundColor(DS.Colors.textTertiary)
            .fixedSize(horizontal: false, vertical: true)
    }
}
