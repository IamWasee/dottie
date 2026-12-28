//
//  NotchRootView.swift
//  leanring-buddy
//
//  The black island that grows out of the notch, and every surface inside
//  it: Clicky's eyes, the listening waveform, the live caption while it
//  speaks, a text box for typing, and the finished answer as a card.
//
//  It behaves like the iPhone's Dynamic Island: short states (listening,
//  thinking, a Dot working) grow sideways into the menu bar with something
//  on each side of the notch, longer ones drop down into a card, and the
//  top corners curve out into the menu bar so it reads as one piece with
//  the notch. Every change morphs with a spring.
//

import AppKit
import SwiftUI

struct NotchRootView: View {
    @ObservedObject var notchPresenter: NotchPresenter
    /// A screen job's few seconds before it sends, deletes or pays (DottieRiskyCountdown).
    @ObservedObject private var riskyCountdown = DottieRiskyCountdown.shared
    let notchWidth: CGFloat
    let notchHeight: CGFloat

    /// The Dynamic Island's own feel: quick, with a little overshoot.
    private static let islandSpring = Animation.spring(response: 0.42, dampingFraction: 0.74)

    /// Content fades in from a blur and a slight shrink as the island
    /// opens, and back out as it closes, instead of popping.
    private static let islandContentTransition = AnyTransition(.blurReplace)
        .combined(with: .scale(scale: 0.92, anchor: .top))

    private var presentation: NotchPresenter.IslandPresentation {
        notchPresenter.islandPresentation
    }

    private var isExpanded: Bool {
        presentation == .expanded
    }

    private var shoulderRadius: CGFloat {
        NotchWindowManager.shoulderRadius(for: presentation)
    }

    private var islandOutline: DottieIslandShape {
        DottieIslandShape(
            shoulderRadius: shoulderRadius,
            bottomCornerRadius: isExpanded ? 22 : 12
        )
    }

    var body: some View {
        // The panel is a fixed canvas; only the shape inside it changes size,
        // so the growth animates smoothly on the GPU with its content.
        ZStack(alignment: .top) {
            islandOutline
                .fill(Color.black)

            VStack(spacing: 0) {
                // The physical notch covers the middle of this strip; the
                // wings sit on either side of it.
                notchStrip
                    .frame(height: notchHeight)
                if isExpanded {
                    surfaceContent
                        .padding(.horizontal, 18)
                        .padding(.bottom, 12)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                        .transition(Self.islandContentTransition)
                }
            }
            // The shoulders are outside the black body; keep content off them.
            .padding(.horizontal, shoulderRadius)

            // Level-ups and unlocked notch effects (DottieLevels).
            DottieNotchEffectBorder(outline: islandOutline, isExpanded: isExpanded)
            DottieLevelUpConfetti()
        }
        .frame(width: notchPresenter.shapeSize.width, height: notchPresenter.shapeSize.height, alignment: .top)
        .clipShape(islandOutline)
        // A soft shadow so the open island lifts off dark wallpapers and
        // full-screen apps. Behind the clip, so it isn't cut off.
        .background(
            islandOutline
                .fill(Color.black)
                .shadow(color: Color.black.opacity(isExpanded ? 0.45 : 0), radius: 18, x: 0, y: 8)
        )
        .animation(Self.islandSpring, value: notchPresenter.shapeSize)
        .animation(Self.islandSpring, value: presentation)
        .animation(.easeOut(duration: 0.22), value: notchPresenter.surface)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        // The island is always black, so its colors are always the dark ones,
        // whatever the Mac's appearance.
        .environment(\.colorScheme, .dark)
    }

    @ViewBuilder
    private var surfaceContent: some View {
        switch notchPresenter.surface {
        case .compact:
            if notchPresenter.isHovering {
                compactHoverContent
            }
        case .listening:
            listeningContent
        case .thinking:
            thinkingContent
        case .speaking:
            speakingContent
        case .textInput:
            NotchTextInputSurface(notchPresenter: notchPresenter)
        case .textResponse:
            NotchTextResponseSurface(notchPresenter: notchPresenter)
        case .screenTask:
            screenTaskContent
        case .meetingHelp:
            meetingHelpContent
        case .ask:
            NotchAskSurface(notchPresenter: notchPresenter)
        }
    }

    // MARK: - Notch strip

    @ViewBuilder
    private var notchStrip: some View {
        if presentation == .wings {
            let wingWidth = NotchWindowManager.wingWidth(for: notchPresenter.surface)
            HStack(spacing: 0) {
                leadingWing
                    .frame(width: wingWidth)
                Spacer(minLength: notchWidth)
                trailingWing
                    .frame(width: wingWidth)
            }
            .transition(Self.islandContentTransition)
        } else {
            Color.clear
        }
    }

    /// Left of the notch: Dottie's eyes while she listens or thinks, else
    /// the Dot and status lights.
    @ViewBuilder
    private var leadingWing: some View {
        switch notchPresenter.surface {
        case .listening:
            HStack(spacing: 5) {
                NotchEyeView(mood: .listening)
                if notchPresenter.isDictating {
                    Image(systemName: "text.cursor")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundColor(.white.opacity(0.8))
                        .help("Dictating: let go to paste the text")
                }
            }
        case .thinking:
            NotchEyeView(mood: .thinking)
        default:
            compactStatusLight
        }
    }

    /// Right of the notch: the waveform or a spinner while Dottie listens or
    /// thinks, else how many Dots have something new.
    @ViewBuilder
    private var trailingWing: some View {
        switch notchPresenter.surface {
        case .listening:
            NotchWaveformView(audioLevelMeter: notchPresenter.audioLevelMeter, barCount: 6)
        case .thinking:
            NotchThinkingDots()
        default:
            unreadDotBadge
        }
    }

    // MARK: - Closed notch lights

    private var compactStatusLight: some View {
        // A pulsing light while any Dot is working.
        ZStack {
            if notchPresenter.isMeetingRecording {
                Circle()
                    .fill(Color.red.opacity(0.9))
                    .frame(width: 6, height: 6)
                    .help("Dottie is taking meeting notes. Stop them in Home → Meetings, or tell Dottie to stop.")
            } else if notchPresenter.isKeepWorkingOn {
                Image(systemName: "moon.stars.fill")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundColor(Color(red: 1, green: 0.84, blue: 0.4))
                    .help("A 24/7 job is running and your Mac is staying awake. Hover the notch to stop it.")
            } else if notchPresenter.isAnyDotWorking {
                NotchWorkingLight()
            } else if let compactBadgeText = notchPresenter.compactBadgeText {
                Text(compactBadgeText)
                    .font(.system(size: 10, weight: .bold, design: .rounded))
                    .foregroundColor(DS.Colors.warning)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            } else if !notchPresenter.statusLines.isEmpty {
                Image(systemName: "eye.fill")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundColor(.white.opacity(0.75))
                    .help("Dottie is watching something for you. Hover to see it.")
            } else if notchPresenter.isScreenJournalOn {
                Circle()
                    .fill(Color.green.opacity(0.85))
                    .frame(width: 5, height: 5)
                    .help("Dottie's brain is keeping a screen journal. Turn it off in Home → Brain.")
            }
        }
    }

    private var unreadDotBadge: some View {
        // How many Dots have something new.
        ZStack {
            if notchPresenter.unreadDotCount > 0 {
                Text("\(notchPresenter.unreadDotCount)")
                    .font(.system(size: 10, weight: .bold, design: .rounded))
                    .foregroundColor(.white)
                    .frame(minWidth: 16, minHeight: 16)
                    .background(Circle().fill(DS.Colors.overlayCursorAccent))
                    .help("\(notchPresenter.unreadDotCount) \(notchPresenter.unreadDotCount == 1 ? "Dot has" : "Dots have") something new")
            }
        }
    }

    // MARK: - Compact (hovered)

    private var compactHoverContent: some View {
        VStack(alignment: .leading, spacing: 6) {
            compactHoverButtons
            if !notchPresenter.statusLines.isEmpty {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(notchPresenter.statusLines) { statusLine in
                        NotchStatusLineRow(statusLine: statusLine) {
                            notchPresenter.stopStatusLine(statusLine.id)
                        }
                    }
                }
            }
            if !notchPresenter.peekDotSummaries.isEmpty {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(notchPresenter.peekDotSummaries) { dotSummary in
                        NotchDotRow(dotSummary: dotSummary) {
                            notchPresenter.onOpenDot?(dotSummary.id)
                        }
                    }
                }
            }
            if !notchPresenter.peekFiles.isEmpty {
                NotchPeekFilePile(notchPresenter: notchPresenter)
                    .frame(height: NotchWindowManager.peekFilePileHeight)
            }
        }
    }

    private var compactHoverButtons: some View {
        HStack(spacing: 10) {
            NotchEyeView(mood: .idle)
            Button(action: { notchPresenter.openTextInput() }) {
                Text("type to dottie")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundColor(.white.opacity(0.75))
            }
            .buttonStyle(.plain)
            .pointerCursor()
            Spacer(minLength: 0)
            if notchPresenter.isKeepWorkingOn {
                Button(action: { DottieKeepWorking.shared.stopAll() }) {
                    HStack(spacing: 3) {
                        Image(systemName: "moon.stars.fill")
                            .font(.system(size: 9, weight: .semibold))
                        Text("stop 24/7")
                            .font(.system(size: 10, weight: .semibold))
                    }
                    .foregroundColor(Color(red: 1, green: 0.84, blue: 0.4))
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(Capsule().fill(Color.white.opacity(0.12)))
                }
                .buttonStyle(.plain)
                .pointerCursor()
                .help("Stop the 24/7 job and let your Mac sleep again")
            }
            Button(action: { notchPresenter.onOpenHome?() }) {
                Image(systemName: "house.fill")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(.white.opacity(0.75))
            }
            .buttonStyle(.plain)
            .pointerCursor()
            .help("Open Home")
        }
        .padding(.top, 4)
    }

    // MARK: - Voice surfaces

    private var listeningContent: some View {
        HStack(spacing: 12) {
            NotchEyeView(mood: .listening)
            // While dictating, the words heard so far replace the label; the
            // tail stays visible as the line fills up.
            if notchPresenter.liveCaptionText.isEmpty {
                Text(notchPresenter.activityLabel)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(.white.opacity(0.8))
            } else {
                Text(notchPresenter.liveCaptionText)
                    .font(.system(size: 12))
                    .foregroundColor(.white.opacity(0.92))
                    .lineLimit(1)
                    .truncationMode(.head)
            }
            Spacer(minLength: 0)
            NotchWaveformView(audioLevelMeter: notchPresenter.audioLevelMeter)
        }
        .padding(.top, 8)
    }

    private var thinkingContent: some View {
        HStack(spacing: 12) {
            NotchEyeView(mood: .thinking)
            Text(notchPresenter.activityLabel)
                .font(.system(size: 12, weight: .medium))
                .foregroundColor(.white.opacity(0.8))
            Spacer(minLength: 0)
            ProgressView()
                .controlSize(.small)
                .tint(.white)
        }
        .padding(.top, 8)
    }

    /// The plan step being worked on, then what's happening right now.
    private var screenTaskLineText: String {
        let stepText = notchPresenter.screenTaskStepText.isEmpty ? "starting" : notchPresenter.screenTaskStepText
        let planSteps = notchPresenter.screenTaskPlanSteps
        guard planSteps.indices.contains(notchPresenter.screenTaskPlanStepIndex),
              !stepText.hasPrefix("waiting for you") else { return stepText }
        return planSteps[notchPresenter.screenTaskPlanStepIndex] + " — " + stepText
    }

    /// "Working on your screen", keeping "· 2 more next" when jobs are waiting.
    private var screenTaskHeadingText: String {
        notchPresenter.screenTaskTitle.replacingOccurrences(of: "on it", with: "Working on your screen")
    }

    /// The screen job card (design step 6, 10-notch.js "Card · screen job
    /// running"): Dottie's eyes with the job and its progress, the step
    /// it's on, a progress bar when the plan is known, Add a hint and Stop.
    private var screenTaskContent: some View {
        let planSteps = notchPresenter.screenTaskPlanSteps
        let planStepIndex = notchPresenter.screenTaskPlanStepIndex
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                NotchEyeView(mood: .thinking)
                VStack(alignment: .leading, spacing: 1) {
                    Text(screenTaskHeadingText)
                        .dottieTextStyle(.bodyEmphasised)
                        .foregroundColor(DS.Colors.floatTextPrimary)
                        .lineLimit(1)
                    if let planProgressText = notchPresenter.screenTaskPlanProgressText {
                        Text(planProgressText.prefix(1).uppercased() + planProgressText.dropFirst())
                            .dottieTextStyle(.caption)
                            .foregroundColor(DS.Colors.floatTextTertiary)
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: 0)
            }
            Text(screenTaskLineText)
                .dottieTextStyle(.body)
                .foregroundColor(DS.Colors.floatTextSecondary)
                .lineLimit(2)
                .truncationMode(.tail)
                .fixedSize(horizontal: false, vertical: true)
                .help(notchPresenter.screenTaskPlanSummary)
            if planSteps.count > 1 {
                GeometryReader { geometryProxy in
                    ZStack(alignment: .leading) {
                        Capsule().fill(DS.Colors.floatHairline)
                        Capsule()
                            .fill(DS.Colors.floatProgress)
                            .frame(width: geometryProxy.size.width * CGFloat(min(planStepIndex + 1, planSteps.count)) / CGFloat(planSteps.count))
                    }
                }
                .frame(height: 4)
            }
            if let countdownLine = riskyCountdown.countdownLine {
                riskyCountdownRow(countdownLine)
            } else {
                HStack(spacing: 8) {
                    NotchCardButton(title: "Add a hint", kind: .secondary) { notchPresenter.openTextInput() }
                        .help("Type a tip for the job, like \u{201C}use the search bar\u{201D}")
                    NotchCardButton(title: "Stop", kind: .danger) { notchPresenter.stopScreenTask() }
                        .help("Stop (or press Escape twice)")
                }
            }
        }
        .padding(.top, 10)
    }

    /// The countdown before a risky move: what's about to happen and how
    /// long is left, Cancel and Do it now, on an amber pill.
    private func riskyCountdownRow(_ countdownLine: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: riskyCountdown.isQuestion ? "questionmark.circle" : "timer")
                    .foregroundColor(DS.Colors.floatNeedsYou)
                Text(countdownLine)
                    .dottieTextStyle(.bodyEmphasised)
                    .foregroundColor(DS.Colors.floatTextPrimary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .monospacedDigit()
            }
            HStack(spacing: 8) {
                NotchCardButton(title: riskyCountdown.isQuestion ? "Don\u{2019}t" : "Cancel", kind: .danger) { riskyCountdown.cancel() }
                    .help("Don't do it (or press Escape)")
                NotchCardButton(title: riskyCountdown.isQuestion ? "Do it" : "Do it now", kind: .primary) { riskyCountdown.doItNow() }
            }
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: DSRadius.medium, style: .continuous).fill(DS.Colors.floatNeedsYouTint))
        .overlay(RoundedRectangle(cornerRadius: DSRadius.medium, style: .continuous).stroke(DS.Colors.floatNeedsYouLine, lineWidth: 1))
    }

    /// Live help in a meeting: what they asked, the suggested answer as
    /// short lines, and what's being discussed. Never spoken out loud.
    private var meetingHelpContent: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Circle()
                    .fill(Color.red)
                    .frame(width: 6, height: 6)
                Text(notchPresenter.meetingHelpHeading)
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundColor(.white.opacity(0.55))
                    .lineLimit(1)
                    .truncationMode(.tail)
                Spacer(minLength: 0)
                if notchPresenter.isMeetingHelpThinking {
                    ProgressView()
                        .controlSize(.mini)
                        .tint(.white)
                }
                Button(action: { notchPresenter.askMeetingHelp() }) {
                    Text("help me")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(.white)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(Capsule().fill(Color.white.opacity(0.16)))
                }
                .buttonStyle(.plain)
                .pointerCursor()
                .help("Suggest what to say now (⌘⇧Return)")
                Button(action: { notchPresenter.hideMeetingHelp() }) {
                    Text("hide")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(.white.opacity(0.7))
                }
                .buttonStyle(.plain)
                .pointerCursor()
                .help("Fold away until the next suggestion")
            }
            if notchPresenter.meetingHelpLines.isEmpty {
                Text(notchPresenter.isMeetingHelpThinking ? "thinking…" : "listening. when they ask you something, an answer shows up here.")
                    .font(.system(size: 12))
                    .foregroundColor(.white.opacity(0.6))
                    .lineLimit(2)
            } else {
                ForEach(Array(notchPresenter.meetingHelpLines.enumerated()), id: \.offset) { lineIndex, suggestedLine in
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text("•")
                            .foregroundColor(.white.opacity(0.5))
                        // The first line is the answer to say; it stands out.
                        Text(suggestedLine)
                            .font(.system(size: 13, weight: lineIndex == 0 ? .semibold : .regular))
                            .foregroundColor(.white.opacity(lineIndex == 0 ? 0.95 : 0.8))
                            .lineLimit(2)
                            .fixedSize(horizontal: false, vertical: true)
                            .textSelection(.enabled)
                    }
                }
            }
            if let talkingPoints = notchPresenter.meetingHelpTalkingPoints {
                Text(talkingPoints)
                    .font(.system(size: 11))
                    .foregroundColor(.white.opacity(0.5))
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
        }
        .padding(.top, 8)
    }

    private var speakingContent: some View {
        HStack(alignment: .top, spacing: 12) {
            NotchEyeView(mood: .speaking)
                .padding(.top, 2)
            // Show the tail of the caption so the newest words stay visible.
            Text(notchPresenter.liveCaptionText.isEmpty ? "…" : notchPresenter.liveCaptionText)
                .font(.system(size: 13, weight: .regular))
                .foregroundColor(.white.opacity(0.92))
                .lineLimit(3)
                .truncationMode(.head)
                .frame(maxWidth: .infinity, alignment: .leading)
            // The speaking card has no timer of its own, so it always has a
            // way out: stop talking and fold back into the notch.
            Button(action: { notchPresenter.closeSpeakingCard() }) {
                Image(systemName: "xmark")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(.white.opacity(0.7))
                    .frame(width: 18, height: 18)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .pointerCursor()
            .help("Stop and close")
        }
        .padding(.top, 8)
    }
}

// MARK: - Status lines

/// A watch or focus mode in the hover peek, with a stop button.
private struct NotchStatusLineRow: View {
    let statusLine: NotchStatusLine
    let onStop: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: statusLine.symbolName)
                .font(.system(size: 9, weight: .semibold))
                .foregroundColor(DS.Colors.warning)
                .frame(width: 10)
            Text(statusLine.text)
                .font(.system(size: 11))
                .foregroundColor(.white.opacity(0.8))
                .lineLimit(1)
                .truncationMode(.tail)
            Spacer(minLength: 0)
            Button(action: onStop) {
                Text("stop")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundColor(.white.opacity(0.7))
            }
            .buttonStyle(.plain)
            .pointerCursor()
        }
        .frame(height: 20)
    }
}

// MARK: - Dots

/// One Dot in the hover peek: its status light, name and last line.
private struct NotchDotRow: View {
    let dotSummary: NotchDotSummary
    let onOpen: () -> Void

    var body: some View {
        Button(action: onOpen) {
            HStack(spacing: 8) {
                statusLight
                    .frame(width: 8)
                Text(dotSummary.name)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(.white.opacity(0.85))
                    .lineLimit(1)
                    .fixedSize()
                Text(dotSummary.lastLine)
                    .font(.system(size: 11))
                    .foregroundColor(.white.opacity(0.5))
                    .lineLimit(1)
                    .truncationMode(.tail)
                Spacer(minLength: 0)
            }
            .frame(height: 20)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .pointerCursor()
        .help("Open \(dotSummary.name) in Home")
    }

    @ViewBuilder
    private var statusLight: some View {
        switch dotSummary.status {
        case .working:
            NotchWorkingLight()
        case .hasNew:
            Circle()
                .fill(DS.Colors.overlayCursorAccent)
                .frame(width: 6, height: 6)
        case .idle:
            Circle()
                .fill(Color.white.opacity(0.25))
                .frame(width: 6, height: 6)
        }
    }
}

/// A small blue light that pulses while a Dot works.
private struct NotchWorkingLight: View {
    @State private var isDimmed = false

    var body: some View {
        Circle()
            .fill(DS.Colors.overlayCursorAccent)
            .frame(width: 6, height: 6)
            .opacity(isDimmed ? 0.3 : 1)
            .onAppear {
                withAnimation(.easeInOut(duration: 0.7).repeatForever(autoreverses: true)) {
                    isDimmed = true
                }
            }
    }
}

// MARK: - Eyes

/// Clicky's face in the notch: two little eyes that blink, look up while
/// thinking, and bounce while talking.
struct NotchEyeView: View {
    enum Mood {
        case idle
        case listening
        case thinking
        case speaking
    }

    let mood: Mood
    @State private var isBlinking = false
    @State private var speakingBounce = false

    var body: some View {
        HStack(spacing: 4) {
            eye
            eye
        }
        .offset(y: mood == .thinking ? -2 : 0)
        .offset(y: speakingBounce ? -1.5 : 0)
        // Blinks only while on screen. The old repeating dispatch never
        // stopped, so every eyes view the notch ever showed kept a blink
        // loop running.
        .task { await blinkUntilCancelled() }
        .onAppear {
            if mood == .speaking {
                withAnimation(.easeInOut(duration: 0.28).repeatForever(autoreverses: true)) {
                    speakingBounce = true
                }
            }
        }
    }

    private var eye: some View {
        Capsule()
            .fill(mood == .listening ? DS.Colors.overlayCursorAccent : Color.white)
            .frame(width: 6, height: isBlinking ? 1.5 : 10)
            .animation(.easeInOut(duration: 0.08), value: isBlinking)
    }

    private func blinkUntilCancelled() async {
        while !Task.isCancelled {
            let secondsUntilBlink = Double.random(in: 2.5...5.0)
            try? await Task.sleep(nanoseconds: UInt64(secondsUntilBlink * 1_000_000_000))
            guard !Task.isCancelled else { return }
            isBlinking = true
            try? await Task.sleep(nanoseconds: 120_000_000)
            isBlinking = false
        }
    }
}

// MARK: - Waveform

private struct NotchWaveformView: View {
    /// Watched here alone, so only the bars redraw as the level moves.
    @ObservedObject var audioLevelMeter: DottieAudioLevelMeter
    var barCount = 7

    private var audioPowerLevel: CGFloat { audioLevelMeter.level }

    var body: some View {
        HStack(spacing: 3) {
            ForEach(0..<barCount, id: \.self) { barIndex in
                Capsule()
                    .fill(DS.Colors.overlayCursorAccent)
                    .frame(width: 3, height: barHeight(forBarIndex: barIndex))
            }
        }
        .frame(height: 22)
        .animation(.easeOut(duration: 0.08), value: audioPowerLevel)
    }

    /// Middle bars move most, edges least, so it reads as a voice shape.
    private func barHeight(forBarIndex barIndex: Int) -> CGFloat {
        let distanceFromCenter = abs(CGFloat(barIndex) - CGFloat(barCount - 1) / 2)
        let centerWeight = 1 - distanceFromCenter / CGFloat(barCount)
        let clampedPowerLevel = min(1, max(0, audioPowerLevel))
        return 4 + 18 * clampedPowerLevel * centerWeight
    }
}

// MARK: - Thinking

/// Three dots that light up in turn while Dottie thinks. Reads at a glance
/// in the small space beside the notch.
private struct NotchThinkingDots: View {
    private static let cycleSeconds = 0.9

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 20.0)) { timeline in
            let cycleProgress = timeline.date.timeIntervalSinceReferenceDate
                .truncatingRemainder(dividingBy: Self.cycleSeconds) / Self.cycleSeconds
            let litDotIndex = Int(cycleProgress * 3)
            HStack(spacing: 4) {
                ForEach(0..<3, id: \.self) { dotIndex in
                    Circle()
                        .fill(Color.white.opacity(dotIndex == litDotIndex ? 0.95 : 0.3))
                        .frame(width: 5, height: 5)
                }
            }
        }
    }
}

// MARK: - Text input

private struct NotchTextInputSurface: View {
    @ObservedObject var notchPresenter: NotchPresenter
    @FocusState private var isTextFieldFocused: Bool

    var body: some View {
        HStack(spacing: 10) {
            NotchEyeView(mood: .idle)
            TextField("ask dottie", text: $notchPresenter.draftText)
                .textFieldStyle(.plain)
                .font(.system(size: 13))
                .foregroundColor(.white)
                .focused($isTextFieldFocused)
                .onSubmit { notchPresenter.submitDraft() }
                .onExitCommand { notchPresenter.cancelTextInput() }
            Button(action: { notchPresenter.submitDraft() }) {
                Image(systemName: "arrow.up.circle.fill")
                    .font(.system(size: 18))
                    .foregroundColor(notchPresenter.draftText.isEmpty ? .white.opacity(0.3) : DS.Colors.overlayCursorAccent)
            }
            .buttonStyle(.plain)
            .pointerCursor()
            .disabled(notchPresenter.draftText.isEmpty)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color.white.opacity(0.08))
        )
        .padding(.top, 8)
        .onAppear {
            // The panel becomes key a moment after resizing; focus after it.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                isTextFieldFocused = true
            }
        }
    }
}

// MARK: - Text response

private struct NotchTextResponseSurface: View {
    @ObservedObject var notchPresenter: NotchPresenter
    @State private var didJustCopy = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let responseTitle = notchPresenter.lastResponseTitle {
                HStack(spacing: 6) {
                    Image(systemName: notchPresenter.learnedDictionaryWord != nil ? "text.book.closed.fill" : "checkmark.circle.fill")
                        .font(.system(size: 11))
                        .foregroundColor(DS.Colors.overlayCursorAccent)
                    Text(responseTitle)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(.white.opacity(0.8))
                    Spacer(minLength: 0)
                    Button(action: { notchPresenter.onOpenHome?() }) {
                        Text("open")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundColor(.white.opacity(0.6))
                    }
                    .buttonStyle(.plain)
                    .pointerCursor()
                }
            }
            ScrollView(.vertical, showsIndicators: false) {
                Text(notchPresenter.lastResponseText)
                    .font(.system(size: 13))
                    .foregroundColor(.white.opacity(0.92))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            if notchPresenter.computerUseRequestAgentID != nil {
                computerUseRequestButtons
            } else if notchPresenter.learnedDictionaryWord != nil {
                learnedWordButtons
            } else {
                responseButtons
            }
        }
        .padding(.top, 8)
    }

    private var computerUseRequestButtons: some View {
        HStack(spacing: 8) {
            NotchCardButton(title: "Allow", kind: .primary) { notchPresenter.answerComputerUseRequest(isAllowed: true) }
            NotchCardButton(title: "Always allow", kind: .secondary) {
                notchPresenter.answerComputerUseRequest(isAllowed: true, alwaysAllow: true)
            }
            .help("Let Dots use your Mac without asking")
            NotchCardButton(title: "Not now", kind: .plain) { notchPresenter.answerComputerUseRequest(isAllowed: false) }
            Spacer(minLength: 0)
        }
    }

    private var learnedWordButtons: some View {
        HStack(spacing: 14) {
            NotchCardButton(title: "Remove", kind: .plain) { notchPresenter.removeLearnedDictionaryWord() }
                .help("Remove this word from your dictionary")

            Spacer(minLength: 0)

            Button(action: { notchPresenter.collapse() }) {
                Image(systemName: "chevron.up")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(.white.opacity(0.7))
            }
            .buttonStyle(.plain)
            .pointerCursor()
            .help("Dismiss now")
        }
    }

    private var responseButtons: some View {
        HStack(spacing: 8) {
            if let cardActionLabel = notchPresenter.cardActionLabel {
                NotchCardButton(title: cardActionLabel, kind: .primary) { notchPresenter.runCardAction() }
            }
            NotchCardButton(title: didJustCopy ? "Copied" : "Copy", kind: notchPresenter.cardActionLabel == nil ? .secondary : .plain, action: copyResponse)
            NotchCardButton(title: "Follow up", kind: .plain) { notchPresenter.openTextInput() }

            Spacer(minLength: 0)

            Button(action: { notchPresenter.toggleAutoDismissPause() }) {
                ZStack {
                    Circle()
                        .stroke(Color.white.opacity(0.15), lineWidth: 2)
                    Circle()
                        .trim(from: 0, to: notchPresenter.autoDismissProgress)
                        .stroke(Color.white.opacity(0.7), style: StrokeStyle(lineWidth: 2, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                    if notchPresenter.isAutoDismissPaused {
                        Image(systemName: "pause.fill")
                            .font(.system(size: 6))
                            .foregroundColor(.white.opacity(0.7))
                    }
                }
                .frame(width: 14, height: 14)
            }
            .buttonStyle(.plain)
            .pointerCursor()
            .help(notchPresenter.isAutoDismissPaused ? "Resume auto-dismiss" : "Pause auto-dismiss")

            Button(action: { notchPresenter.collapse() }) {
                Image(systemName: "chevron.up")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(.white.opacity(0.7))
            }
            .buttonStyle(.plain)
            .pointerCursor()
            .help("Dismiss now")
        }
    }

    private func copyResponse() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(notchPresenter.lastResponseText, forType: .string)
        didJustCopy = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
            didJustCopy = false
        }
    }
}

// MARK: - Card buttons

/// The notch cards' buttons (design step 6, 10-notch.js): primary is white
/// with dark words, secondary a faint fill, plain and danger just words.
struct NotchCardButton: View {
    enum Kind {
        case primary
        case secondary
        case plain
        case danger
    }

    let title: String
    var kind: Kind = .secondary
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            Text(title)
                .dottieTextStyle(kind == .primary || kind == .secondary ? .captionEmphasised : .caption)
                .foregroundColor(textColour)
                .lineLimit(1)
                .padding(.horizontal, kind == .plain || kind == .danger ? 6 : 12)
                .frame(height: 28)
                .background(RoundedRectangle(cornerRadius: DSRadius.medium, style: .continuous).fill(fillColour))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .pointerCursor()
    }

    private var textColour: Color {
        switch kind {
        case .primary: return DS.Colors.floatPanel
        case .secondary: return DS.Colors.floatTextPrimary
        case .plain: return isHovered ? DS.Colors.floatTextPrimary : DS.Colors.floatTextSecondary
        case .danger: return DS.Colors.floatFailed
        }
    }

    private var fillColour: Color {
        switch kind {
        case .primary: return isHovered ? DS.Colors.floatTextSecondary : DS.Colors.floatTextPrimary
        case .secondary: return isHovered ? Color.white.opacity(0.18) : DS.Colors.floatHairline
        case .plain, .danger: return isHovered ? Color.white.opacity(0.06) : Color.clear
        }
    }
}

// MARK: - Island shape

/// The island's outline: a body hanging from the top of the screen with
/// rounded bottom corners, and two small inward curves ("shoulders") at the
/// top that blend it into the menu bar the way the Dynamic Island blends
/// into the screen edge. The shoulders sit outside the body, so the shape
/// is 2 × shoulderRadius wider than its black body.
struct DottieIslandShape: Shape {
    var shoulderRadius: CGFloat
    var bottomCornerRadius: CGFloat

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(shoulderRadius, bottomCornerRadius) }
        set {
            shoulderRadius = newValue.first
            bottomCornerRadius = newValue.second
        }
    }

    func path(in rect: CGRect) -> Path {
        let clampedShoulderRadius = max(0, min(shoulderRadius, rect.width / 4, rect.height / 2))
        let bodyMinX = rect.minX + clampedShoulderRadius
        let bodyMaxX = rect.maxX - clampedShoulderRadius
        let clampedBottomCornerRadius = max(0, min(bottomCornerRadius, (bodyMaxX - bodyMinX) / 2, rect.height - clampedShoulderRadius))

        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.minY))
        // Left shoulder: curves from the menu bar down into the body.
        path.addQuadCurve(
            to: CGPoint(x: bodyMinX, y: rect.minY + clampedShoulderRadius),
            control: CGPoint(x: bodyMinX, y: rect.minY)
        )
        // Down the left side, around the bottom-left corner, across.
        path.addArc(
            tangent1End: CGPoint(x: bodyMinX, y: rect.maxY),
            tangent2End: CGPoint(x: bodyMaxX, y: rect.maxY),
            radius: clampedBottomCornerRadius
        )
        // Around the bottom-right corner and up the right side.
        path.addArc(
            tangent1End: CGPoint(x: bodyMaxX, y: rect.maxY),
            tangent2End: CGPoint(x: bodyMaxX, y: rect.minY),
            radius: clampedBottomCornerRadius
        )
        path.addLine(to: CGPoint(x: bodyMaxX, y: rect.minY + clampedShoulderRadius))
        // Right shoulder: back out into the menu bar.
        path.addQuadCurve(
            to: CGPoint(x: rect.maxX, y: rect.minY),
            control: CGPoint(x: bodyMaxX, y: rect.minY)
        )
        path.closeSubpath()
        return path
    }
}
