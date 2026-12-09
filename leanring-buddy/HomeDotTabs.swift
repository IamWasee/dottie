//
//  HomeDotTabs.swift
//  leanring-buddy
//
//  The five tabs of a Dot's page in Home → Dots (design step 4,
//  50-dots.js and 52-dot-tabs.js): Activity (its latest task, the steps it
//  took, what it's waiting on with Allow / Always allow / Not now, and the
//  tasks before), Chat (the conversation with its tool steps and a box to
//  message it), Files (what it made, with Quick Look thumbnails), Routines
//  (jobs that repeat: pause, run now, delete) and Settings (name, job,
//  logo, engine, using the Mac, skills, delete).
//

import AppKit
import SwiftUI

// MARK: - Activity

struct HomeDotActivityTab: View {
    @ObservedObject var clickyRoster: ClickyRoster
    let agent: ClickyAgent
    let onOpenChat: () -> Void
    @ObservedObject private var mausBot = DottieMausBot.shared

    private var activity: HomeDotsPlan.Activity {
        HomeDotsPlan.activity(from: clickyRoster.transcriptsByAgentID[agent.id] ?? [], isRunning: clickyRoster.isRunning(agent))
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                let currentActivity = activity
                if currentActivity.taskText == nil {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("No work yet")
                            .dottieTextStyle(.bodyEmphasised)
                            .foregroundColor(DS.Colors.textPrimary)
                        Text("Give \(agent.name) a task in Chat. To repeat one, say how often, like \u{201C}every Monday at 9\u{201D}.")
                            .dottieTextStyle(.body)
                            .foregroundColor(DS.Colors.textSecondary)
                        DottieKitButton(title: "Give it a task", kind: .primary, action: onOpenChat)
                    }
                } else {
                    Text(nowLine(currentActivity))
                        .dottieTextStyle(.bodyEmphasised)
                        .foregroundColor(DS.Colors.textPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                    if let latestReply = currentActivity.latestReply {
                        Text(latestReply)
                            .dottieTextStyle(.body)
                            .foregroundColor(DS.Colors.textSecondary)
                            .lineLimit(8)
                            .fixedSize(horizontal: false, vertical: true)
                            .textSelection(.enabled)
                    }
                    if !currentActivity.steps.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            ForEach(Array(currentActivity.steps.enumerated()), id: \.offset) { _, step in
                                activityStepRow(step)
                            }
                        }
                    }
                    waitingOnYouCard
                    if !currentActivity.earlierTasks.isEmpty {
                        VStack(alignment: .leading, spacing: 0) {
                            Text("Earlier tasks")
                                .dottieTextStyle(.bodyEmphasised)
                                .foregroundColor(DS.Colors.textPrimary)
                                .padding(.bottom, 4)
                            ForEach(Array(currentActivity.earlierTasks.enumerated()), id: \.offset) { _, earlierTask in
                                Button(action: onOpenChat) {
                                    HStack(spacing: 8) {
                                        if earlierTask.isRoutineRun {
                                            Image(systemName: "repeat")
                                                .font(.system(size: 11))
                                                .foregroundColor(DS.Colors.textTertiary)
                                        }
                                        Text(earlierTask.text)
                                            .dottieTextStyle(.body)
                                            .foregroundColor(DS.Colors.textPrimary)
                                            .lineLimit(1)
                                        Spacer(minLength: 8)
                                        Text(HomeDotsPlan.listTimeText(lastActivityAt: earlierTask.startedAt, now: Date()))
                                            .dottieTextStyle(.caption)
                                            .foregroundColor(DS.Colors.textTertiary)
                                        Image(systemName: "chevron.right")
                                            .font(.system(size: 10, weight: .semibold))
                                            .foregroundColor(DS.Colors.textTertiary)
                                    }
                                    .frame(height: 36)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .pointerCursor()
                                .help("See it in Chat")
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, 28)
            .padding(.bottom, 24)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func nowLine(_ currentActivity: HomeDotsPlan.Activity) -> String {
        if let approvalText = clickyRoster.pendingMausBotApproval(for: agent) {
            return "Waiting for your OK: \(approvalText)"
        }
        if clickyRoster.pendingComputerUseRequest(for: agent) != nil {
            return "Waiting for you before it uses your Mac."
        }
        if clickyRoster.isRunning(agent) {
            return "Working on: \(currentActivity.taskText ?? "")"
        }
        return "Last task: \(currentActivity.taskText ?? "")"
    }

    private func activityStepRow(_ step: HomeDotsPlan.ActivityStep) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: step.state == .done ? "checkmark.circle.fill" : (step.state == .failed ? "xmark.circle.fill" : "asterisk"))
                .font(.system(size: 13, weight: .semibold))
                .frame(width: 16)
                .foregroundColor(step.state == .done ? DS.Colors.success : (step.state == .failed ? DS.Colors.destructiveText : DS.Colors.warningText))
            Text(step.text)
                .font(.system(size: 12, design: .monospaced))
                .foregroundColor(step.state == .inProgress ? DS.Colors.textPrimary : DS.Colors.textSecondary)
                .lineLimit(2)
                .truncationMode(.middle)
        }
    }

    @ViewBuilder
    private var waitingOnYouCard: some View {
        if let computerUseRequestText = clickyRoster.pendingComputerUseRequest(for: agent) {
            HomeDotWaitingCard(title: "Let \(agent.name) use your Mac?", detailText: computerUseRequestText) {
                DottieKitButton(title: "Allow", kind: .primary) { clickyRoster.approveComputerUse(for: agent, alwaysAllow: false) }
                DottieKitButton(title: "Always allow") { clickyRoster.approveComputerUse(for: agent, alwaysAllow: true) }
                    .help("Let Dots click and type on your Mac without asking. You can turn this off in Settings.")
                DottieKitButton(title: "Not now", kind: .plain) { clickyRoster.declineComputerUse(for: agent) }
            }
        } else if let approvalText = clickyRoster.pendingMausBotApproval(for: agent) {
            HomeDotWaitingCard(title: "Needs your OK in MausBot", detailText: approvalText) {
                DottieKitButton(title: "Open MausBot", kind: .primary) { mausBot.openMausBot() }
            }
        }
    }
}

/// What a Dot is waiting on, in a card with an amber outline and its buttons.
private struct HomeDotWaitingCard<Buttons: View>: View {
    let title: String
    let detailText: String
    @ViewBuilder var buttons: () -> Buttons

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .dottieTextStyle(.bodyEmphasised)
                .foregroundColor(DS.Colors.textPrimary)
            Text(detailText)
                .dottieTextStyle(.body)
                .foregroundColor(DS.Colors.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
            HStack(spacing: 8) { buttons() }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: DSRadius.large, style: .continuous).fill(DS.Colors.surface1))
        .overlay(RoundedRectangle(cornerRadius: DSRadius.large, style: .continuous).stroke(DS.Colors.warning, lineWidth: 1))
    }
}

// MARK: - Chat

struct HomeDotChatTab: View {
    @ObservedObject var clickyRoster: ClickyRoster
    let agent: ClickyAgent
    @ObservedObject private var mausBot = DottieMausBot.shared
    @State private var draftMessage = ""

    private var transcript: [ClickyAgentTranscriptItem] {
        clickyRoster.transcriptsByAgentID[agent.id] ?? []
    }

    var body: some View {
        VStack(spacing: 12) {
            ScrollViewReader { scrollProxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 10) {
                        if transcript.isEmpty {
                            Text("No messages yet. Give \(agent.name) a task below.")
                                .dottieTextStyle(.body)
                                .foregroundColor(DS.Colors.textTertiary)
                                .padding(.top, 8)
                        }
                        ForEach(transcript) { transcriptItem in
                            HomeDotChatItemView(
                                identity: clickyRoster.dotIdentity(for: agent),
                                transcriptItem: transcriptItem
                            )
                            .contextMenu {
                                Button("Copy") { DottieClipboardTools.copy(transcriptItem.text) }
                                Button("Delete", role: .destructive) {
                                    withAnimation { clickyRoster.deleteTranscriptItem(transcriptItem.id, fromAgentID: agent.id) }
                                }
                            }
                            .id(transcriptItem.id)
                        }
                        if clickyRoster.isRunning(agent) {
                            HStack(spacing: 8) {
                                ProgressView().controlSize(.small)
                                Text(clickyRoster.liveStatusLine(for: agent))
                                    .dottieTextStyle(.caption)
                                    .foregroundColor(DS.Colors.textTertiary)
                                    .lineLimit(1)
                            }
                            .padding(.leading, 32)
                        }
                    }
                    .padding(.horizontal, 28)
                }
                .onAppear { scrollProxy.scrollTo(transcript.last?.id, anchor: .bottom) }
                .onChange(of: transcript.last?.id) { _, _ in
                    withAnimation { scrollProxy.scrollTo(transcript.last?.id, anchor: .bottom) }
                }
            }
            composer
                .padding(.horizontal, 28)
                .padding(.bottom, 16)
        }
    }

    private var composer: some View {
        HStack(spacing: 8) {
            TextField(clickyRoster.isRunning(agent) ? "Line up another task for \(agent.name)\u{2026}" : "Message \(agent.name)\u{2026}",
                      text: $draftMessage)
                .textFieldStyle(.plain)
                .dottieTextStyle(.body)
                .foregroundColor(DS.Colors.textPrimary)
                .onSubmit(sendDraft)
            if clickyRoster.isRunning(agent) {
                DottieIconButton(systemImageName: "stop.fill", helpText: "Stop") { clickyRoster.stopAgent(agent) }
            }
            Button(action: sendDraft) {
                Image(systemName: "paperplane.fill")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundColor(draftMessage.isEmpty ? DS.Colors.textTertiary : DS.Colors.accentText)
                    .frame(width: 28, height: 28)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .pointerCursor(isEnabled: !draftMessage.isEmpty)
            .disabled(draftMessage.isEmpty)
            .help("Send")
        }
        .padding(.leading, 12)
        .padding(.trailing, 6)
        .frame(height: 40)
        .background(RoundedRectangle(cornerRadius: DSRadius.large, style: .continuous).fill(DS.Colors.surface1))
        .overlay(RoundedRectangle(cornerRadius: DSRadius.large, style: .continuous).stroke(DS.Colors.borderSubtle, lineWidth: 1))
    }

    private func sendDraft() {
        let messageText = draftMessage.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !messageText.isEmpty else { return }
        draftMessage = ""
        clickyRoster.sendOrQueueMessage(messageText, to: agent)
    }
}

/// One line of a Dot's chat: the user's message in an accent bubble, the
/// Dot's beside its logo, tool steps as small lines under it, run markers
/// and status lines centred, and errors in red.
private struct HomeDotChatItemView: View {
    let identity: DottieDotIdentity
    let transcriptItem: ClickyAgentTranscriptItem

    var body: some View {
        switch transcriptItem.kind {
        case .user:
            HStack {
                Spacer(minLength: 60)
                Text(transcriptItem.text)
                    .dottieTextStyle(.body)
                    .foregroundColor(.white)
                    .textSelection(.enabled)
                    .frame(maxWidth: 340, alignment: .leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(DS.Colors.accent))
            }
        case .assistant, .error, .needsApproval, .computerUseRequest:
            HStack(alignment: .top, spacing: 8) {
                DottieDotLogo(identity: identity, size: 24)
                VStack(alignment: .leading, spacing: 6) {
                    if transcriptItem.kind == .needsApproval || transcriptItem.kind == .computerUseRequest {
                        Text(transcriptItem.kind == .needsApproval ? "Needs your OK in MausBot" : "Wants to use your Mac")
                            .dottieTextStyle(.captionEmphasised)
                            .foregroundColor(DS.Colors.warningText)
                    }
                    Text(transcriptItem.text)
                        .dottieTextStyle(.body)
                        .foregroundColor(transcriptItem.kind == .error ? DS.Colors.destructiveText : DS.Colors.textPrimary)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: 420, alignment: .leading)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(DS.Colors.surface2))
                Spacer(minLength: 0)
            }
        case .tool:
            HStack(spacing: 6) {
                Image(systemName: transcriptItem.toolSucceeded == false ? "xmark" : (transcriptItem.toolSucceeded == true ? "checkmark" : "gearshape"))
                    .font(.system(size: 10))
                    .foregroundColor(transcriptItem.toolSucceeded == false ? DS.Colors.warningText : DS.Colors.textTertiary)
                Text(transcriptItem.text)
                    .dottieTextStyle(.caption)
                    .foregroundColor(DS.Colors.textTertiary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            .padding(.leading, 44)
        case .status:
            Text(transcriptItem.text)
                .dottieTextStyle(.caption)
                .foregroundColor(DS.Colors.textTertiary)
                .frame(maxWidth: .infinity)
        case .routineRun:
            HStack(spacing: 8) {
                Rectangle().fill(DS.Colors.borderSubtle).frame(height: 1)
                Label(transcriptItem.text, systemImage: "repeat")
                    .dottieTextStyle(.captionEmphasised)
                    .foregroundColor(DS.Colors.textTertiary)
                    .fixedSize()
                Rectangle().fill(DS.Colors.borderSubtle).frame(height: 1)
            }
            .padding(.vertical, 4)
        }
    }
}

// MARK: - Files

struct HomeDotFilesTab: View {
    @ObservedObject var clickyRoster: ClickyRoster
    let agent: ClickyAgent
    @ObservedObject private var thumbnailCache = NotchPeekThumbnailCache.shared
    @State private var madeFiles: [NotchPeekFile] = []
    @State private var hasLookedForFiles = false

    /// The newest files shown; the rest are a click away in Finder.
    static let maximumShownFileCount = 60
    private static let thumbnailSize = CGSize(width: 180, height: 120)

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("What \(agent.name) made \u{00B7} newest first")
                        .dottieTextStyle(.caption)
                        .foregroundColor(DS.Colors.textTertiary)
                    Spacer()
                    DottieKitButton(title: "Show in Finder", systemImageName: "folder", kind: .plain) {
                        clickyRoster.revealWorkspaceInFinder(for: agent)
                    }
                }
                if madeFiles.isEmpty && hasLookedForFiles {
                    Text("Nothing yet. Files \(agent.name) makes show up here.")
                        .dottieTextStyle(.body)
                        .foregroundColor(DS.Colors.textSecondary)
                        .padding(.top, 8)
                }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 14, alignment: .top)], alignment: .leading, spacing: 14) {
                    ForEach(madeFiles, id: \.url) { madeFile in
                        Button(action: { NSWorkspace.shared.open(madeFile.url) }) {
                            VStack(alignment: .leading, spacing: 6) {
                                ZStack {
                                    RoundedRectangle(cornerRadius: DSRadius.medium, style: .continuous).fill(DS.Colors.surface1)
                                    if let thumbnail = thumbnailCache.thumbnail(for: madeFile) {
                                        Image(nsImage: thumbnail)
                                            .resizable()
                                            .aspectRatio(contentMode: .fit)
                                            .padding(6)
                                    }
                                }
                                .frame(height: 100)
                                .overlay(RoundedRectangle(cornerRadius: DSRadius.medium, style: .continuous).stroke(DS.Colors.borderSubtle, lineWidth: 1))
                                Text(madeFile.url.lastPathComponent)
                                    .dottieTextStyle(.bodyEmphasised)
                                    .foregroundColor(DS.Colors.textPrimary)
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                                Text(HomeDotsPlan.listTimeText(lastActivityAt: madeFile.modifiedAt, now: Date()))
                                    .dottieTextStyle(.caption)
                                    .foregroundColor(DS.Colors.textTertiary)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .pointerCursor()
                        .help("Open \(madeFile.url.lastPathComponent)")
                        .onDrag { NSItemProvider(contentsOf: madeFile.url) ?? NSItemProvider() }
                        .onAppear { thumbnailCache.loadThumbnailIfNeeded(for: madeFile, pointSize: Self.thumbnailSize) }
                    }
                }
            }
            .padding(.horizontal, 28)
            .padding(.bottom, 24)
        }
        .task(id: agent.id) { await loadMadeFiles() }
    }

    private func loadMadeFiles() async {
        let workspace = (agentID: agent.id, agentName: agent.name, workspaceURL: clickyRoster.workspaceURL(for: agent))
        let limit = Self.maximumShownFileCount
        let foundFiles = await Task.detached(priority: .userInitiated) {
            NotchPeekFileIndex.newestFiles(inWorkspaces: [workspace], limit: limit)
        }.value
        madeFiles = foundFiles
        hasLookedForFiles = true
    }
}

// MARK: - Routines

struct HomeDotRoutinesTab: View {
    @ObservedObject var clickyRoster: ClickyRoster
    @ObservedObject var routineStore: ClickyRoutineStore
    let agent: ClickyAgent
    let onNewRoutine: () -> Void
    @State private var routineToDelete: ClickyRoutine?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 8) {
                    Text("Jobs that repeat. Each run shows up in Activity.")
                        .dottieTextStyle(.body)
                        .foregroundColor(DS.Colors.textSecondary)
                    Spacer(minLength: 8)
                    DottieKitButton(title: "New routine", systemImageName: "plus", action: onNewRoutine)
                        .help("Tell \(agent.name) in Chat what to repeat and how often, like \u{201C}every Friday at 9, file my receipts\u{201D}")
                }
                let agentRoutines = routineStore.routines(for: agent.id)
                if agentRoutines.isEmpty {
                    Text("No routines yet. Tell \(agent.name) how often in Chat, like \u{201C}every Monday at 9\u{201D}.")
                        .dottieTextStyle(.body)
                        .foregroundColor(DS.Colors.textTertiary)
                }
                ForEach(agentRoutines) { routine in
                    routineRow(routine)
                }
            }
            .padding(.horizontal, 28)
            .padding(.bottom, 24)
        }
        .confirmationDialog(
            "Delete the routine \u{201C}\(routineToDelete?.title ?? "")\u{201D}?",
            isPresented: Binding(get: { routineToDelete != nil }, set: { if !$0 { routineToDelete = nil } }),
            titleVisibility: .visible
        ) {
            Button("Delete routine", role: .destructive) {
                if let routineToDelete { routineStore.deleteRoutine(routineID: routineToDelete.id) }
                routineToDelete = nil
            }
            Button("Cancel", role: .cancel) { routineToDelete = nil }
        } message: {
            Text("It stops repeating. What it already made stays.")
        }
    }

    private func routineRow(_ routine: ClickyRoutine) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "repeat")
                .font(.system(size: 14, weight: .medium))
                .foregroundColor(routine.isPaused ? DS.Colors.textTertiary : DS.Colors.accentText)
                .frame(width: 16)
            VStack(alignment: .leading, spacing: 2) {
                Text(routine.title)
                    .dottieTextStyle(.bodyEmphasised)
                    .foregroundColor(routine.isPaused ? DS.Colors.textSecondary : DS.Colors.textPrimary)
                    .lineLimit(1)
                Text(scheduleText(routine))
                    .dottieTextStyle(.caption)
                    .foregroundColor(DS.Colors.textTertiary)
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            DottieKitButton(title: routine.isPaused ? "Resume" : "Pause",
                            systemImageName: routine.isPaused ? "play.fill" : "pause.fill", kind: .plain) {
                routineStore.setPaused(!routine.isPaused, routineID: routine.id)
            }
            DottieKitButton(title: "Run now", kind: .plain) { clickyRoster.runRoutine(routine) }
                .disabled(clickyRoster.isRunning(agent))
            DottieIconButton(systemImageName: "trash", helpText: "Delete routine") { routineToDelete = routine }
        }
        .padding(.leading, 14)
        .padding(.trailing, 10)
        .padding(.vertical, 12)
        .background(RoundedRectangle(cornerRadius: DSRadius.large, style: .continuous).fill(DS.Colors.surface1))
        .overlay(RoundedRectangle(cornerRadius: DSRadius.large, style: .continuous).stroke(DS.Colors.borderSubtle, lineWidth: 1))
        .help(routine.task)
    }

    private func scheduleText(_ routine: ClickyRoutine) -> String {
        if routine.isPaused { return "\(routine.cadenceDescription) \u{00B7} paused" }
        if routine.nextRunAt <= Date() { return "\(routine.cadenceDescription) \u{00B7} next run soon" }
        let quietText = routine.isWaitingLonger ? " \u{00B7} quiet, waiting longer" : ""
        return "\(routine.cadenceDescription)\(quietText) \u{00B7} next \(routine.nextRunAt.formatted(.relative(presentation: .named)))"
    }
}

// MARK: - Settings

struct HomeDotSettingsTab: View {
    @ObservedObject var clickyRoster: ClickyRoster
    @ObservedObject var skillLibrary: ClickySkillLibrary
    let agent: ClickyAgent
    @State private var nameText = ""
    @State private var jobText = ""
    @State private var isShowingLogoPicker = false
    @State private var isConfirmingDelete = false
    @AppStorage(ClickyComputerUse.alwaysAllowDefaultsKey) private var isComputerUseAlwaysAllowed = false

    /// Automatic follows Settings and Dottie's own routing; the others pin it.
    private static let engineChoices: [(value: String?, title: String)] = [(nil, "Automatic"), ("claude", "Your plan"), ("glm", "Built in")]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                settingRow("Name") {
                    TextField("Name", text: $nameText, onCommit: saveNameAndJob)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 240)
                }
                settingRow("What\u{2019}s its job?") {
                    TextField("Files invoices in Xero every Friday", text: $jobText, onCommit: saveNameAndJob)
                        .textFieldStyle(.roundedBorder)
                }
                settingRow("Logo") {
                    HStack(spacing: 10) {
                        DottieDotLogo(identity: clickyRoster.dotIdentity(for: agent), size: 40)
                        DottieKitButton(title: "Change shape and colour") { isShowingLogoPicker = true }
                            .popover(isPresented: $isShowingLogoPicker, arrowEdge: .bottom) {
                                HomeDotLogoPicker(identity: Binding(
                                    get: { clickyRoster.dotIdentity(for: agent) },
                                    set: { newIdentity in
                                        clickyRoster.updateDot(agentID: agent.id, name: agent.name, purpose: agent.purpose, dotIdentity: newIdentity)
                                    }
                                ))
                                .padding(16)
                            }
                    }
                }
                settingRow("Runs on") {
                    let currentChoice = ["groq", "gemini"].contains(agent.engineChoice ?? "") ? "glm" : agent.engineChoice
                    DottieSegmentedControl(
                        segmentTitles: Self.engineChoices.map(\.title),
                        selectedSegmentIndex: Binding(
                            get: { Self.engineChoices.firstIndex { $0.value == currentChoice } ?? 0 },
                            set: { clickyRoster.setEngineChoice(Self.engineChoices[$0].value, forAgentID: agent.id) }
                        )
                    )
                }
                settingRow("Using your Mac") {
                    VStack(alignment: .leading, spacing: 4) {
                        DottieSegmentedControl(
                            segmentTitles: ["Ask", "Always"],
                            selectedSegmentIndex: Binding(
                                get: { isComputerUseAlwaysAllowed ? 1 : 0 },
                                set: { isComputerUseAlwaysAllowed = $0 == 1 }
                            )
                        )
                        Text("For every Dot: Always lets them click and type without asking.")
                            .dottieTextStyle(.caption)
                            .foregroundColor(DS.Colors.textTertiary)
                    }
                }
                DottieDivider().padding(.vertical, 4)
                Text("Skills")
                    .dottieTextStyle(.bodyEmphasised)
                    .foregroundColor(DS.Colors.textPrimary)
                if skillLibrary.skills.isEmpty {
                    Text("No skills yet. Add some on the Skills page.")
                        .dottieTextStyle(.body)
                        .foregroundColor(DS.Colors.textTertiary)
                }
                ForEach(skillLibrary.skills) { skill in
                    HStack(spacing: 10) {
                        Text(skill.name)
                            .dottieTextStyle(.body)
                            .foregroundColor(DS.Colors.textPrimary)
                        Spacer(minLength: 8)
                        DottieToggle(
                            isOn: Binding(
                                get: { clickyRoster.isSkill(skill.name, enabledFor: agent) },
                                set: { clickyRoster.setSkill(skill.name, enabled: $0, forAgentID: agent.id) }
                            ),
                            accessibilityTitle: skill.name
                        )
                    }
                }
                DottieDivider().padding(.vertical, 4)
                DottieKitButton(title: "Delete \(agent.name)", systemImageName: "trash", kind: .destructive) { isConfirmingDelete = true }
                    .disabled(agent.isBrain == true)
                    .help(agent.isBrain == true ? "Dottie\u{2019}s second brain can\u{2019}t be deleted" : "Delete this Dot")
            }
            .padding(.horizontal, 28)
            .padding(.bottom, 24)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .onAppear {
            nameText = agent.name
            jobText = agent.purpose
            skillLibrary.reload()
        }
        .onDisappear(perform: saveNameAndJob)
        .confirmationDialog("Delete \(agent.name)?", isPresented: $isConfirmingDelete) {
            Button("Move to Trash", role: .destructive) { clickyRoster.deleteAgent(agent) }
        } message: {
            Text("Its folder and everything it made go to the Trash. Its bot in MausBot stays until you remove it there.")
        }
    }

    private func saveNameAndJob() {
        guard nameText != agent.name || jobText != agent.purpose else { return }
        clickyRoster.updateDot(agentID: agent.id, name: nameText, purpose: jobText, dotIdentity: clickyRoster.dotIdentity(for: agent))
    }

    private func settingRow<Control: View>(_ label: String, @ViewBuilder control: () -> Control) -> some View {
        HStack(alignment: .center, spacing: 12) {
            Text(label)
                .dottieTextStyle(.body)
                .foregroundColor(DS.Colors.textPrimary)
                .frame(width: 170, alignment: .leading)
            control()
            Spacer(minLength: 0)
        }
        .padding(.vertical, 4)
    }
}
