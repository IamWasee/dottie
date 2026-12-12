//
//  HomeSmartReplaysView.swift
//  leanring-buddy
//
//  Home → Smart Replays in the revamp's design (93-more-work.js,
//  replaysPage): every replay the user showed Dottie in a list on the left,
//  with watch me's privacy switch at its foot, and the picked one open for
//  editing on the right (name, smart or commercial, steps, the line she
//  says at the end, the phrases that start it), with Save, Run and Delete.
//  Changes are saved when the user presses Save, so half-typed steps
//  never run.
//

import SwiftUI

struct HomeSmartReplaysView: View {
    @ObservedObject var smartReplayStore: DottieSmartReplayStore
    /// Watch me's privacy switch (the watch me review): off keeps what the
    /// user types off the model's page; private-looking values never go.
    @AppStorage(DottieWatchPlan.sendsTypedTextDefaultsKey) private var watchMeSendsTypedText = true
    @State private var selectedReplayID: UUID?
    @State private var recordingStatus: String?
    @State private var isRecording = DottieSmartReplayRecorder.shared.isRecording

    private var selectedReplay: DottieSmartReplay? {
        if let selectedReplayID, let replay = smartReplayStore.replay(withID: selectedReplayID) { return replay }
        return smartReplayStore.replays.first
    }

    var body: some View {
        VStack(spacing: 0) {
            HomePageHeader(title: "Smart Replays") {
                if let recordingStatus {
                    Text(recordingStatus)
                        .dottieTextStyle(.caption)
                        .foregroundColor(DS.Colors.textTertiary)
                        .lineLimit(1)
                }
                DottieKitButton(
                    title: isRecording ? "Done recording" : "Record a replay",
                    systemImageName: isRecording ? "stop.fill" : "record.circle",
                    kind: .primary
                ) {
                    Task { @MainActor in
                        recordingStatus = await DottieSmartReplayTools.startOrStopRecordingFromHome(kind: .smart)
                        isRecording = DottieSmartReplayRecorder.shared.isRecording
                    }
                }
            }
            HStack(spacing: 0) {
                replayList
                    .frame(width: 290)
                Rectangle().fill(DS.Colors.borderSubtle).frame(width: 1)
                Group {
                    if let selectedReplay {
                        ScrollView {
                            HomeSmartReplayEditor(savedSmartReplay: selectedReplay, smartReplayStore: smartReplayStore)
                                // A fresh editor when the saved copy changes (by voice,
                                // or another replay was picked), so the fields show it.
                                .id("\(selectedReplay.id)-\(selectedReplay.hashValueForEditing)")
                        }
                    } else {
                        DottieEmptyState(
                            message: "No smart replays yet",
                            detail: "Say \u{201C}create a smart replay of me doing this\u{201D}, do the job, then say \u{201C}done\u{201D}. It appears here, ready to edit."
                        )
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
        }
    }

    /// The replays on surface 1, then the watch me switch at the foot.
    private var replayList: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(smartReplayStore.replays) { smartReplay in
                        replayListItem(smartReplay)
                    }
                }
                .padding(.horizontal, 8)
                .padding(.top, 10)
            }
            DottieDivider()
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 1) {
                    Text("Watch me reads what I type")
                        .dottieTextStyle(.captionEmphasised)
                        .foregroundColor(DS.Colors.textPrimary)
                    Text("Passwords and private values are never sent.")
                        .dottieTextStyle(.caption)
                        .foregroundColor(DS.Colors.textTertiary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 8)
                DottieToggle(isOn: $watchMeSendsTypedText, accessibilityTitle: "Watch me reads what I type")
            }
            .padding(.horizontal, 12)
            .frame(height: 64)
        }
        .background(DS.Colors.surface1)
    }

    private func replayListItem(_ smartReplay: DottieSmartReplay) -> some View {
        let isSelected = smartReplay.id == selectedReplay?.id
        return Button {
            selectedReplayID = smartReplay.id
        } label: {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(smartReplay.name)
                        .dottieTextStyle(.bodyEmphasised)
                        .foregroundColor(isSelected ? DS.Colors.accentText : DS.Colors.textPrimary)
                        .lineLimit(1)
                    DottieBadge(title: smartReplay.kind.title, tone: smartReplay.kind == .commercial ? .premium : .neutral)
                }
                Text(HomeMorePagesPlan.replaySubtitle(
                    stepCount: smartReplay.steps.count,
                    runCount: smartReplay.runCount,
                    lastRunAt: smartReplay.lastRunAt,
                    now: Date()
                ))
                .dottieTextStyle(.caption)
                .foregroundColor(DS.Colors.textTertiary)
                .lineLimit(1)
            }
            .padding(.horizontal, 10)
            .frame(maxWidth: .infinity, minHeight: 56, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(isSelected ? DS.Colors.accentSubtle : Color.clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(DottiePressableStyle())
        .pointerCursor()
    }
}

private extension DottieSmartReplay {
    /// Changes whenever anything the editor shows changes.
    var hashValueForEditing: Int {
        var hasher = Hasher()
        hasher.combine(name)
        hasher.combine(kind)
        hasher.combine(steps)
        hasher.combine(closingMessage)
        hasher.combine(voiceShortcuts)
        return hasher.finalize()
    }
}

/// The picked replay, edited on the right (replaysPage's "Replay editor").
/// Holds its own draft until Save.
private struct HomeSmartReplayEditor: View {
    let savedSmartReplay: DottieSmartReplay
    @ObservedObject var smartReplayStore: DottieSmartReplayStore

    @State private var draftSmartReplay: DottieSmartReplay
    @State private var draftClosingMessage: String
    @State private var newPhraseText = ""
    @State private var isAddingPhrase = false
    @State private var statusMessage: String?

    init(savedSmartReplay: DottieSmartReplay, smartReplayStore: DottieSmartReplayStore) {
        self.savedSmartReplay = savedSmartReplay
        self.smartReplayStore = smartReplayStore
        _draftSmartReplay = State(initialValue: savedSmartReplay)
        _draftClosingMessage = State(initialValue: savedSmartReplay.closingMessage ?? "")
    }

    private var draftWithTextFields: DottieSmartReplay {
        var replayToSave = draftSmartReplay
        replayToSave.closingMessage = draftClosingMessage
        return replayToSave
    }

    private var hasUnsavedChanges: Bool {
        draftSmartReplay != savedSmartReplay || draftClosingMessage != (savedSmartReplay.closingMessage ?? "")
    }

    private var kindSegmentIndex: Binding<Int> {
        Binding(
            get: { draftSmartReplay.kind == .commercial ? 1 : 0 },
            set: { draftSmartReplay.kind = $0 == 1 ? .commercial : .smart }
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                TextField("Name", text: $draftSmartReplay.name)
                    .textFieldStyle(HomeMoreFieldStyle())
                DottieSegmentedControl(segmentTitles: ["Smart", "Commercial"], selectedSegmentIndex: kindSegmentIndex)
                    .fixedSize()
            }
            Text("Commercial replays are for filming: exactly these steps, at a calm pace, nothing extra.")
                .dottieTextStyle(.caption)
                .foregroundColor(DS.Colors.textTertiary)

            sectionTitle("Steps")
            VStack(alignment: .leading, spacing: 6) {
                ForEach(Array(draftSmartReplay.steps.indices), id: \.self) { stepIndex in
                    stepRow(at: stepIndex)
                }
            }
            DottieKitButton(title: "Add a step", systemImageName: "plus", kind: .plain) {
                draftSmartReplay.steps.append("")
            }

            sectionTitle("Say at the end of every run")
            TextField("Nothing", text: $draftClosingMessage)
                .textFieldStyle(HomeMoreFieldStyle())

            sectionTitle("Phrases that start it")
            phraseChips
            Text("Anything that means the same works too.")
                .dottieTextStyle(.caption)
                .foregroundColor(DS.Colors.textTertiary)

            HStack(spacing: 8) {
                DottieKitButton(title: "Save", kind: .primary) {
                    smartReplayStore.save(draftWithTextFields)
                    statusMessage = "Saved."
                }
                .disabled(!hasUnsavedChanges)
                .keyboardShortcut(.defaultAction)

                DottieKitButton(title: "Run", systemImageName: "play.fill", kind: .secondary) {
                    if hasUnsavedChanges {
                        smartReplayStore.save(draftWithTextFields)
                    }
                    guard let startSmartReplayJob = DottieSmartReplayTools.startSmartReplayJob,
                          let replayToRun = smartReplayStore.replay(withID: savedSmartReplay.id) else {
                        statusMessage = "Replays can't run right now."
                        return
                    }
                    statusMessage = startSmartReplayJob(replayToRun, nil)
                }

                if let statusMessage {
                    Text(statusMessage)
                        .dottieTextStyle(.caption)
                        .foregroundColor(DS.Colors.textTertiary)
                        .lineLimit(2)
                }

                Spacer()

                DottieKitButton(title: "Delete", kind: .destructive) {
                    let isConfirmed = DottieConfirmation.ask(
                        title: "Delete the smart replay \u{201C}\(savedSmartReplay.name)\u{201D}?",
                        detail: "Its \(savedSmartReplay.steps.count) steps, closing line and phrases are removed.",
                        confirmButtonTitle: "Delete"
                    )
                    if isConfirmed {
                        smartReplayStore.delete(savedSmartReplay.id)
                    }
                }
            }
        }
        .padding(.horizontal, 24)
        .padding(.top, 18)
        .padding(.bottom, 24)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func sectionTitle(_ title: String) -> some View {
        Text(title)
            .dottieTextStyle(.bodyEmphasised)
            .foregroundColor(DS.Colors.textPrimary)
    }

    /// Grip (move up or down), number, the step's words, remove.
    private func stepRow(at stepIndex: Int) -> some View {
        HStack(spacing: 8) {
            Menu {
                Button("Move up") { draftSmartReplay.steps.swapAt(stepIndex, stepIndex - 1) }
                    .disabled(stepIndex == 0)
                Button("Move down") { draftSmartReplay.steps.swapAt(stepIndex, stepIndex + 1) }
                    .disabled(stepIndex >= draftSmartReplay.steps.count - 1)
            } label: {
                Image(systemName: "line.3.horizontal")
                    .font(.system(size: 11))
                    .foregroundColor(DS.Colors.textTertiary)
                    .frame(width: 14, height: 28)
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .help("Move this step")
            .pointerCursor()
            Text("\(stepIndex + 1).")
                .dottieTextStyle(.body)
                .foregroundColor(DS.Colors.textTertiary)
                .frame(minWidth: 18, alignment: .trailing)
            TextField("What to do", text: stepBinding(at: stepIndex))
                .textFieldStyle(HomeMoreFieldStyle())
            DottieIconButton(systemImageName: "xmark", helpText: "Remove step") {
                guard draftSmartReplay.steps.indices.contains(stepIndex) else { return }
                draftSmartReplay.steps.remove(at: stepIndex)
            }
        }
    }

    /// The phrases as chips, each with its own remove, then "Add a phrase".
    private var phraseChips: some View {
        let phrases = draftSmartReplay.voiceShortcuts.filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        return HStack(spacing: 6) {
            ForEach(Array(phrases.enumerated()), id: \.offset) { _, phrase in
                DottieChip(title: phrase, systemImageName: "xmark", isSelected: true) {
                    draftSmartReplay.voiceShortcuts.removeAll { $0 == phrase }
                }
                .help("Remove this phrase")
            }
            if isAddingPhrase {
                TextField("a phrase", text: $newPhraseText)
                    .textFieldStyle(HomeMoreFieldStyle())
                    .frame(width: 180)
                    .onSubmit { addPhrase() }
            }
            DottieChip(title: isAddingPhrase ? "Add" : "Add a phrase", systemImageName: "plus", isSelected: false) {
                if isAddingPhrase { addPhrase() } else { isAddingPhrase = true }
            }
        }
    }

    private func addPhrase() {
        let trimmedPhrase = newPhraseText.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedPhrase.isEmpty && !draftSmartReplay.voiceShortcuts.contains(trimmedPhrase) {
            draftSmartReplay.voiceShortcuts.append(trimmedPhrase)
        }
        newPhraseText = ""
        isAddingPhrase = false
    }

    /// A binding that survives the step being removed while SwiftUI still
    /// draws the old row.
    private func stepBinding(at stepIndex: Int) -> Binding<String> {
        Binding(
            get: { draftSmartReplay.steps.indices.contains(stepIndex) ? draftSmartReplay.steps[stepIndex] : "" },
            set: { newStepText in
                guard draftSmartReplay.steps.indices.contains(stepIndex) else { return }
                draftSmartReplay.steps[stepIndex] = newStepText
            }
        )
    }
}
