//
//  HomeGettingStartedView.swift
//  leanring-buddy
//
//  The getting started checklist in Home → Conversation (Wasee, 27 Dec):
//  five steps with the current one open, and one line under the page's
//  header once only tomorrow's ask is left. The rules are in
//  DottieGettingStartedPlan, what happens in DottieGettingStarted.
//

import AppKit
import SwiftUI

struct HomeGettingStartedChecklist: View {
    @ObservedObject var gettingStarted: DottieGettingStarted
    let companionManager: CompanionManager
    @State private var chosenJob: String? = DottieGettingStartedPlan.jobChoices.first
    /// What the user changed the example request to; nil until they do.
    @State private var editedTryRequest: String?
    @State private var pickedTime: Date?

    private static let columnWidth: CGFloat = 540
    private static let stepTitles = [
        "Say hi",
        "Ask me for one small thing",
        "Show me a job you do most days",
        "Let me try it while you watch",
        "Tomorrow, I do it with you"
    ]

    var body: some View {
        if let state = gettingStarted.state {
            VStack(alignment: .leading, spacing: 16) {
                header(stepsDone: state.stepsDone)
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(Array(Self.stepTitles.enumerated()), id: \.offset) { stepIndex, stepTitle in
                        stepRow(stepIndex: stepIndex, stepTitle: stepTitle, state: state)
                            .dottieAppear(order: stepIndex)
                    }
                }
            }
            .frame(maxWidth: Self.columnWidth)
            .animation(DottieMotion.page, value: state)
        }
    }

    // MARK: Header

    private func header(stepsDone: Int) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 14) {
                DottieEyesBadge(size: 48, cornerRadius: 14)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Getting started")
                        .dottieTextStyle(.title3)
                        .foregroundColor(DS.Colors.textPrimary)
                    Text("\(stepsDone) of \(DottieGettingStartedPlan.stepCount)")
                        .dottieTextStyle(.caption)
                        .foregroundColor(DS.Colors.textTertiary)
                }
                Spacer(minLength: 0)
                DottieIconButton(systemImageName: "xmark", helpText: "Hide getting started") {
                    withAnimation(DottieMotion.page) { gettingStarted.hide() }
                }
            }
            HStack(spacing: 4) {
                ForEach(0..<DottieGettingStartedPlan.stepCount, id: \.self) { stepIndex in
                    Capsule()
                        .fill(stepIndex < stepsDone ? DS.Colors.success : DS.Colors.surface3)
                        .frame(height: 4)
                }
            }
            .accessibilityHidden(true)
        }
    }

    // MARK: Steps

    private func stepRow(stepIndex: Int, stepTitle: String, state: DottieGettingStartedState) -> some View {
        let isDone = stepIndex < state.stepsDone
        let isCurrent = stepIndex == state.stepsDone
        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                stepMark(isDone: isDone, isCurrent: isCurrent)
                Text(stepTitle)
                    .font(.system(size: isCurrent ? 15 : 13, weight: isCurrent ? .semibold : .regular, design: .rounded))
                    .foregroundColor(isCurrent ? DS.Colors.textPrimary : (isDone ? DS.Colors.textTertiary : DS.Colors.textSecondary))
                Spacer(minLength: 0)
                if stepIndex == DottieGettingStartedPlan.stepCount - 1 && !isCurrent {
                    Image(systemName: "calendar")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundColor(DS.Colors.textTertiary)
                }
            }
            .accessibilityElement(children: .combine)
            .accessibilityValue(isDone ? "Done" : (isCurrent ? "Current step" : "Not done"))
            if isCurrent {
                stepContent(stepIndex: stepIndex, state: state)
                    .padding(.leading, 32)
                    .transition(.opacity)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, isCurrent ? 14 : 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: DSRadius.large, style: .continuous)
                .fill(isCurrent ? DS.Colors.surface1 : Color.clear)
        )
    }

    private func stepMark(isDone: Bool, isCurrent: Bool) -> some View {
        ZStack {
            if isDone {
                Circle().fill(DS.Colors.success)
                Image(systemName: "checkmark")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundColor(.white)
            } else {
                Circle().stroke(isCurrent ? DS.Colors.accent : DS.Colors.borderStrong, lineWidth: isCurrent ? 2 : 1)
            }
        }
        .frame(width: 20, height: 20)
    }

    @ViewBuilder
    private func stepContent(stepIndex: Int, state: DottieGettingStartedState) -> some View {
        switch stepIndex {
        case 1: smallAsks
        case 2: jobToShow
        case 3: jobToTry(state)
        default: tomorrow(state)
        }
    }

    private var smallAsks: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(DottieGettingStartedPlan.offeredAsks, id: \.askText) { offeredAsk in
                HomeGettingStartedAskButton(systemImageName: offeredAsk.systemImageName, askText: offeredAsk.askText) {
                    companionManager.sendTypedMessage(offeredAsk.askText)
                }
            }
        }
    }

    private var jobToShow: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 6) {
                ForEach(DottieGettingStartedPlan.jobChoices, id: \.self) { jobChoice in
                    DottieChip(title: jobChoice, isSelected: chosenJob == jobChoice) { chosenJob = jobChoice }
                }
                DottieChip(title: "Other", isSelected: chosenJob == nil) { chosenJob = nil }
            }
            Text("I watch your screen and listen until you say \u{201C}done\u{201D}.")
                .dottieTextStyle(.body)
                .foregroundColor(DS.Colors.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            DottieKitButton(title: "Start showing", systemImageName: "record.circle", kind: .primary) {
                startLesson(jobChoice: chosenJob)
            }
        }
    }

    private func jobToTry(_ state: DottieGettingStartedState) -> some View {
        let tryRequest = Binding(
            get: { editedTryRequest ?? state.job?.exampleRequest ?? "" },
            set: { editedTryRequest = $0 }
        )
        return VStack(alignment: .leading, spacing: 12) {
            if gettingStarted.needsAccessibility {
                HStack(spacing: 8) {
                    Text("I need Accessibility to use your mouse and keyboard.")
                        .dottieTextStyle(.body)
                        .foregroundColor(DS.Colors.textPrimary)
                    DottieKitButton(title: "Open permissions") { companionManager.openSettingsWindow(showingGroup: "Permissions") }
                }
            } else if state.job?.didLastTryFail == true {
                Text("That one didn\u{2019}t finish.")
                    .dottieTextStyle(.body)
                    .foregroundColor(DS.Colors.textPrimary)
            }
            HStack(spacing: 8) {
                TextField("Put in the next one", text: tryRequest)
                    .textFieldStyle(.plain)
                    .dottieTextStyle(.body)
                    .padding(.horizontal, 10)
                    .frame(height: 28)
                    .background(RoundedRectangle(cornerRadius: DSRadius.small, style: .continuous).fill(DS.Colors.background))
                    .overlay(RoundedRectangle(cornerRadius: DSRadius.small, style: .continuous).stroke(DS.Colors.borderStrong, lineWidth: 1))
                    .onSubmit { tryJob(tryRequest.wrappedValue) }
                DottieKitButton(title: "Try it", systemImageName: "play", kind: .primary) { tryJob(tryRequest.wrappedValue) }
                    .disabled(tryRequest.wrappedValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            DottieKitButton(title: "Show me again", kind: .plain) { startLesson(jobChoice: state.job?.name) }
        }
    }

    private func tomorrow(_ state: DottieGettingStartedState) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            if let lastTrySeconds = state.job?.lastTrySeconds {
                Text("That took me \(DottieGettingStartedPlan.durationText(seconds: lastTrySeconds)). When do you do the next one?")
                    .dottieTextStyle(.body)
                    .foregroundColor(DS.Colors.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: 8) {
                Text("Tomorrow at")
                    .dottieTextStyle(.body)
                    .foregroundColor(DS.Colors.textPrimary)
                HomeGettingStartedTimePicker(state: state, pickedTime: $pickedTime)
                DottieKitButton(title: "See you then", kind: .primary) {
                    gettingStarted.bookJob(at: pickedTime ?? HomeGettingStartedTimePicker.startingTime(for: state))
                }
            }
        }
    }

    // MARK: Actions

    private func startLesson(jobChoice: String?) {
        gettingStarted.noteLessonStartedFromChecklist()
        companionManager.sendTypedMessage(DottieGettingStartedPlan.lessonRequest(forJobChoice: jobChoice))
        NSApp.keyWindow?.miniaturize(nil)
    }

    private func tryJob(_ requestText: String) {
        guard !requestText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        gettingStarted.tryJob(requestText)
        NSApp.keyWindow?.miniaturize(nil)
    }
}

/// "Tomorrow at 9:00: add a new client", under the page's header until the
/// booked ask is done. Once it's due it takes the details here too, for when
/// the notch is off.
struct HomeGettingStartedStrip: View {
    @ObservedObject var gettingStarted: DottieGettingStarted
    let companionManager: CompanionManager
    @State private var isChangingTime = false
    @State private var pickedTime: Date?
    @State private var detailsText = ""

    var body: some View {
        if let state = gettingStarted.state, let job = state.job, let jobAsk = state.jobAsk {
            // Looks at the clock now and then, so the box shows once it's time.
            TimelineView(.periodic(from: .now, by: 30)) { _ in
                HStack(spacing: 10) {
                    Image(systemName: "calendar")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundColor(DS.Colors.accentText)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(title(job: job, jobAsk: jobAsk))
                            .dottieTextStyle(.bodyEmphasised)
                            .foregroundColor(DS.Colors.textPrimary)
                            .lineLimit(1)
                        Text("Last step, \(state.stepsDone) of \(DottieGettingStartedPlan.stepCount) done")
                            .dottieTextStyle(.caption)
                            .foregroundColor(DS.Colors.textTertiary)
                    }
                    Spacer(minLength: 8)
                    if gettingStarted.isJobDue {
                        dueControls(job: job)
                    }
                    DottieKitButton(title: "Change") {
                        pickedTime = nil
                        isChangingTime = true
                    }
                    .popover(isPresented: $isChangingTime, arrowEdge: .bottom) { timeChooser(state) }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(RoundedRectangle(cornerRadius: DSRadius.large, style: .continuous).fill(DS.Colors.accentSubtle))
            }
            .padding(.horizontal, 24)
            .padding(.top, 14)
        }
    }

    private func title(job: DottieGettingStartedState.Job, jobAsk: DottieGettingStartedState.BookedAsk) -> String {
        let jobInSentence = DottieGettingStartedPlan.inSentence(job.name)
        if gettingStarted.isJobDue { return "Ready to \(jobInSentence)?" }
        let whenText = DottieGettingStartedPlan.whenText(jobAsk.nextAt, now: Date(), calendar: .autoupdatingCurrent, locale: .autoupdatingCurrent)
        return "\(whenText): \(jobInSentence)"
    }

    @ViewBuilder
    private func dueControls(job: DottieGettingStartedState.Job) -> some View {
        if DottieGettingStartedPlan.needsDetails(job) {
            TextField("Details for this one", text: $detailsText)
                .textFieldStyle(.plain)
                .dottieTextStyle(.body)
                .padding(.horizontal, 10)
                .frame(minWidth: 140, maxWidth: 220, minHeight: 28, maxHeight: 28)
                .background(RoundedRectangle(cornerRadius: DSRadius.small, style: .continuous).fill(DS.Colors.background))
                .onSubmit { doJob(job) }
        }
        DottieKitButton(title: "Do it", kind: .primary) { doJob(job) }
            .disabled(DottieGettingStartedPlan.request(for: job, details: detailsText) == nil)
    }

    private func doJob(_ job: DottieGettingStartedState.Job) {
        guard DottieGettingStartedPlan.request(for: job, details: detailsText) != nil else { return }
        gettingStarted.doBookedJob(details: detailsText)
        detailsText = ""
        NSApp.keyWindow?.miniaturize(nil)
    }

    private func timeChooser(_ state: DottieGettingStartedState) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HomeGettingStartedTimePicker(state: state, pickedTime: $pickedTime)
            HStack(spacing: 8) {
                DottieKitButton(title: "Save", kind: .primary) {
                    gettingStarted.bookJob(at: pickedTime ?? HomeGettingStartedTimePicker.startingTime(for: state))
                    isChangingTime = false
                }
                DottieKitButton(title: "Don\u{2019}t ask me", kind: .plain) {
                    isChangingTime = false
                    gettingStarted.stopAskingAboutJob()
                }
            }
        }
        .padding(14)
    }
}

/// The time Dottie asks at; the day isn't picked here.
private struct HomeGettingStartedTimePicker: View {
    let state: DottieGettingStartedState
    @Binding var pickedTime: Date?

    static func startingTime(for state: DottieGettingStartedState) -> Date {
        Calendar.autoupdatingCurrent.date(bySettingHour: state.pickedHour, minute: state.pickedMinute, second: 0, of: Date()) ?? Date()
    }

    var body: some View {
        DatePicker("Time", selection: Binding(
            get: { pickedTime ?? Self.startingTime(for: state) },
            set: { pickedTime = $0 }
        ), displayedComponents: .hourAndMinute)
        .labelsHidden()
        .fixedSize()
    }
}

private struct HomeGettingStartedAskButton: View {
    let systemImageName: String
    let askText: String
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: systemImageName)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundColor(DS.Colors.accentText)
                    .frame(width: 16, height: 16)
                Text(askText)
                    .dottieTextStyle(.body)
                    .foregroundColor(DS.Colors.textPrimary)
            }
            .padding(.horizontal, 12)
            .frame(height: 34)
            .background(
                RoundedRectangle(cornerRadius: DSRadius.large, style: .continuous)
                    .fill(isHovered ? DS.Colors.surface2 : DS.Colors.background)
            )
            .overlay(
                RoundedRectangle(cornerRadius: DSRadius.large, style: .continuous)
                    .stroke(DS.Colors.borderSubtle, lineWidth: 1)
            )
            .contentShape(RoundedRectangle(cornerRadius: DSRadius.large, style: .continuous))
        }
        .buttonStyle(DottiePressableStyle())
        .onHover { hovering in isHovered = hovering }
        .pointerCursor()
    }
}
