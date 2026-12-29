//
//  NotchPresenter.swift
//  leanring-buddy
//
//  What the notch is showing right now. Dottie's main surface lives around
//  the MacBook notch, and this holds its state. CompanionManager pushes voice state and
//  transcripts in; NotchRootView renders it; NotchWindowManager resizes the
//  window to fit.
//

import Combine
import CoreGraphics
import Foundation

/// One Dot as the notch shows it when you hover.
struct NotchDotSummary: Identifiable, Equatable {
    enum Status: Equatable {
        case working
        case hasNew
        case idle
    }

    let id: UUID
    let name: String
    let status: Status
    /// The last thing it said or did, on one line.
    let lastLine: String
}

/// A file a Dot made, shown in the hover peek so it can be opened or
/// dragged straight into another app.
struct NotchPeekFile: Identifiable, Equatable {
    let url: URL
    let agentID: UUID
    let agentName: String
    let modifiedAt: Date

    var id: String { url.path }
}

/// Something running in the background (a watch, focus mode), listed in
/// the hover peek with a stop button.
struct NotchStatusLine: Identifiable, Equatable {
    let id: String
    let symbolName: String
    let text: String
}

/// A question Dottie asks in the notch at a time the user picked, with a few
/// buttons and, for some, a box to type in. It stays until it's answered.
struct NotchAsk: Equatable {
    enum ButtonKind: Equatable {
        case primary
        case secondary
        case plain
    }

    struct Button: Equatable, Identifiable {
        let id: String
        let title: String
        let kind: ButtonKind
        /// Off until something is typed in the box.
        var needsText = false
    }

    let id: String
    let title: String
    let detail: String
    var lines: [String] = []
    var fieldPlaceholder: String?
    var showsFullProgressBar = false
    let buttons: [Button]

    /// Longer titles wrap to a second line in the card's width.
    private static let titleCharactersPerLine = 46

    /// How far the card reaches below the notch, so the island grows to
    /// just what this question needs.
    var cardHeight: CGFloat {
        var height: CGFloat = 8 + (title.count > Self.titleCharactersPerLine ? 36 : 18)
        if !detail.isEmpty { height += 16 }
        height += CGFloat(lines.count) * 20 + (lines.isEmpty ? 0 : 10)
        if fieldPlaceholder != nil { height += 46 }
        if showsFullProgressBar { height += 14 }
        return height + 10 + 28 + 14
    }
}

@MainActor
final class NotchPresenter: ObservableObject {
    enum Surface: Equatable {
        /// Just the notch (with Clicky's eyes peeking out on hover).
        case compact
        /// User is holding the hotkey and talking.
        case listening
        /// User let go; waiting for the answer to start.
        case thinking
        /// Clicky is speaking. Shows the live caption.
        case speaking
        /// A text box for typing to Clicky instead of talking.
        case textInput
        /// The last answer as text, auto-dismissing.
        case textResponse
        /// Dottie is doing a multi-step job on the screen; shows the
        /// current step and a stop button.
        case screenTask
        /// Live help during a meeting: suggested answers to what the other
        /// people just asked, and what's being discussed.
        case meetingHelp
        /// A question at a time the user picked ("Ready to add a new
        /// client?"), waiting for an answer.
        case ask
    }

    /// How the island shows the current surface, like the Dynamic Island:
    /// hidden behind the notch, grown sideways into the menu bar with a
    /// little status on each side of the notch, or dropped down into a card.
    enum IslandPresentation: Equatable {
        case closed
        case wings
        case expanded
    }

    private static let textResponseAutoDismissSeconds: TimeInterval = 8
    static let defaultListeningLabel = "listening"
    static let defaultThinkingLabel = "thinking"

    @Published private(set) var surface: Surface = .compact
    @Published var isHovering = false
    /// Size of the black shape. NotchWindowManager sets it for each surface;
    /// NotchRootView animates to it.
    @Published var shapeSize: CGSize = .zero
    /// The mic's loudness for the notch's waveform, in its own object: as a
    /// published value here it redrew the whole island (shadow, blur and
    /// all) about 40 times a second while the user talked or dictated.
    let audioLevelMeter = DottieAudioLevelMeter()
    var audioPowerLevel: CGFloat {
        get { audioLevelMeter.level }
        set { audioLevelMeter.update(to: newValue) }
    }
    /// Word next to the eyes while listening or thinking ("dictating" while
    /// hold-to-dictate is recording).
    @Published private(set) var activityLabel = "listening"
    /// What Clicky is saying, as it says it.
    @Published private(set) var liveCaptionText = ""
    /// The last finished answer, shown on the text response surface.
    @Published private(set) var lastResponseText = ""
    /// Who the card is from when it isn't Clicky itself (a background
    /// Clicky reporting back). Nil for normal answers.
    @Published private(set) var lastResponseTitle: String?
    /// Set when the card is a background Clicky asking to use the Mac; the
    /// card then shows Allow / Always / Not now.
    @Published private(set) var computerUseRequestAgentID: UUID?
    /// Set when the card says dictation learned a word; the card then
    /// offers to remove it again.
    @Published private(set) var learnedDictionaryWord: String?
    @Published var draftText = ""
    /// What the running screen task is doing right now ("clicking Sign in").
    @Published private(set) var screenTaskStepText = ""
    /// Small heading over the step: "on it" for a job, "showing you" for a guide.
    @Published private(set) var screenTaskTitle = "on it"
    /// True while a screen task runs; the notch comes back to it after a
    /// voice turn or a card.
    private(set) var isScreenTaskRunning = false
    /// A long screen job's plan and the step it's on (DottieTaskGoal).
    @Published private(set) var screenTaskPlanSteps: [String] = []
    @Published private(set) var screenTaskPlanStepIndex = 0
    /// 1 → 0 over the auto-dismiss window; drives the countdown ring.
    @Published private(set) var autoDismissProgress: Double = 1
    @Published private(set) var isAutoDismissPaused = false
    /// The Dots, most relevant first (working, then something new, then
    /// most recent). CompanionManager keeps this current.
    @Published var dotSummaries: [NotchDotSummary] = []

    /// How many Dots the hover peek lists.
    static let maximumPeekDotCount = 4

    var peekDotSummaries: [NotchDotSummary] {
        Array(dotSummaries.prefix(Self.maximumPeekDotCount))
    }

    /// The newest files the Dots made, newest first. CompanionManager
    /// refreshes this when the hover peek opens.
    @Published var peekFiles: [NotchPeekFile] = []
    nonisolated static let maximumPeekFileCount = 5

    var islandPresentation: IslandPresentation {
        switch surface {
        case .compact:
            if isHovering { return .expanded }
            return showsCompactDotIndicators ? .wings : .closed
        case .listening:
            // Dictation shows the words as they come, which needs the card.
            return liveCaptionText.isEmpty ? .wings : .expanded
        case .thinking:
            // A plain "thinking" fits beside the notch; a label like
            // "looking at your picture" needs the card to be read.
            return activityLabel == Self.defaultThinkingLabel ? .wings : .expanded
        case .speaking, .textInput, .textResponse, .screenTask, .meetingHelp, .ask:
            return .expanded
        }
    }

    /// Hold-to-dictate is recording rather than a voice turn.
    var isDictating: Bool {
        surface == .listening && activityLabel != Self.defaultListeningLabel
    }

    var unreadDotCount: Int {
        dotSummaries.filter { $0.status == .hasNew }.count
    }

    var isAnyDotWorking: Bool {
        dotSummaries.contains { $0.status == .working }
    }

    /// The closed notch grows a little on each side to show a working
    /// light and the count of Dots with something new.
    var showsCompactDotIndicators: Bool {
        unreadDotCount > 0 || isAnyDotWorking || isScreenJournalOn || isMeetingRecording || isKeepWorkingOn
            || !statusLines.isEmpty || compactBadgeText != nil
    }

    /// A 24/7 job is on (DottieKeepWorking): the closed notch shows a moon.
    @Published var isKeepWorkingOn = false
    /// Watches and focus mode, shown in the hover peek.
    @Published var statusLines: [NotchStatusLine] = []
    /// A few characters next to the closed notch, like focus mode's
    /// minutes left ("24m").
    @Published var compactBadgeText: String?
    /// The button on the current card (Undo, Stop…), if it has one.
    @Published private(set) var cardActionLabel: String?
    private var cardAction: (() -> Void)?

    /// Meeting mode is listening: the closed notch shows a red light.
    @Published var isMeetingRecording = false

    /// Live help is running (DottieMeetingLiveHelp). The notch comes back to
    /// its card after a voice turn or another card, unless the user hid it.
    private(set) var isMeetingHelpRunning = false
    private var isMeetingHelpHidden = false
    /// "they asked: how long would it take?", or "live help".
    @Published private(set) var meetingHelpHeading = "live help"
    @Published private(set) var meetingHelpLines: [String] = []
    @Published private(set) var meetingHelpTalkingPoints: String?
    @Published private(set) var isMeetingHelpThinking = false
    /// Set by CompanionManager.
    var onAskMeetingHelp: (() -> Void)?

    /// The question waiting in the notch, and what's typed in its box.
    @Published private(set) var currentAsk: NotchAsk?
    @Published var askDraftText = ""
    private var onAnswerAsk: ((_ buttonID: String, _ typedText: String) -> Void)?

    /// The brain's screen journal is on: the closed notch shows a small
    /// light so the user always knows.
    @Published var isScreenJournalOn = false

    /// Set by CompanionManager.
    var onSubmitTypedMessage: ((String) -> Void)?
    var onOpenHome: (() -> Void)?
    var onOpenDot: ((UUID) -> Void)?
    var onOpenPeekFile: ((NotchPeekFile) -> Void)?
    var onRevealPeekFile: ((NotchPeekFile) -> Void)?
    var onAnswerComputerUseRequest: ((_ agentID: UUID, _ isAllowed: Bool, _ alwaysAllow: Bool) -> Void)?
    var onRemoveLearnedDictionaryWord: ((String) -> Void)?
    var onStopScreenTask: (() -> Void)?
    var onStopSpeaking: (() -> Void)?
    var onStopStatusLine: ((String) -> Void)?

    private var autoDismissTask: Task<Void, Never>?
    /// Agent reports that arrived while the notch was busy with a voice turn.
    private var pendingAgentUpdates: [(title: String, text: String, computerUseRequestAgentID: UUID?, learnedDictionaryWord: String?, action: (label: String, run: () -> Void)?)] = []

    // MARK: - Inputs from the companion

    func showListening(label: String = defaultListeningLabel) {
        cancelAutoDismiss()
        liveCaptionText = ""
        activityLabel = label
        surface = .listening
    }

    func showThinking(label: String = defaultThinkingLabel) {
        guard surface != .textInput else { return }
        activityLabel = label
        surface = .thinking
    }

    func showSpeaking() {
        guard surface != .textInput else { return }
        surface = .speaking
    }

    func updateLiveCaption(_ captionText: String) {
        liveCaptionText = captionText
    }

    /// The answer finished. Leave it on screen briefly as text, then fold
    /// back into the notch.
    func showFinishedResponse(_ responseText: String) {
        guard surface != .textInput else { return }
        // A job Dottie just started on the screen matters more than "on it":
        // its card (with Stop) stays up instead of the answer card.
        if isScreenTaskRunning {
            cancelAutoDismiss()
            surface = .screenTask
            return
        }
        let trimmedResponseText = responseText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedResponseText.isEmpty else {
            collapse()
            return
        }
        lastResponseText = trimmedResponseText
        lastResponseTitle = nil
        computerUseRequestAgentID = nil
        learnedDictionaryWord = nil
        cardActionLabel = nil
        cardAction = nil
        surface = .textResponse
        startAutoDismiss()
    }

    func collapse() {
        cancelAutoDismiss()
        surface = .compact
        showNextPendingAgentUpdateIfIdle()
        if surface == .compact && isScreenTaskRunning {
            surface = .screenTask
        }
        if surface == .compact && isMeetingHelpRunning && !isMeetingHelpHidden {
            surface = .meetingHelp
        }
        if surface == .compact && currentAsk != nil {
            surface = .ask
        }
    }

    // MARK: - Asking at a time the user picked

    /// Shows the question if the notch is free. False when it isn't, so the
    /// caller tries again later.
    func showAsk(_ ask: NotchAsk, onAnswer: @escaping (_ buttonID: String, _ typedText: String) -> Void) -> Bool {
        guard surface == .compact, currentAsk == nil else { return false }
        currentAsk = ask
        askDraftText = ""
        onAnswerAsk = onAnswer
        surface = .ask
        return true
    }

    func canPressAskButton(_ button: NotchAsk.Button) -> Bool {
        !button.needsText || !askDraftText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    func answerAsk(_ button: NotchAsk.Button) {
        guard currentAsk != nil, canPressAskButton(button) else { return }
        let typedText = askDraftText.trimmingCharacters(in: .whitespacesAndNewlines)
        let answerHandler = onAnswerAsk
        withdrawAsk()
        answerHandler?(button.id, typedText)
    }

    /// Takes the question away without an answer.
    func withdrawAsk() {
        currentAsk = nil
        askDraftText = ""
        onAnswerAsk = nil
        if surface == .ask {
            collapse()
        }
    }

    // MARK: - Meeting live help

    /// Live help has something new (or started thinking). A new suggestion
    /// brings back a card the user hid; while Dottie is talking or another
    /// card is up, it shows once they close.
    func showMeetingHelp(heading: String, lines: [String], talkingPoints: String?, isThinking: Bool, hasNewSuggestion: Bool) {
        isMeetingHelpRunning = true
        meetingHelpHeading = heading
        meetingHelpLines = lines
        meetingHelpTalkingPoints = talkingPoints
        isMeetingHelpThinking = isThinking
        if hasNewSuggestion {
            isMeetingHelpHidden = false
        }
        if surface == .compact && !isScreenTaskRunning && !isMeetingHelpHidden {
            surface = .meetingHelp
        }
    }

    func endMeetingHelp() {
        isMeetingHelpRunning = false
        isMeetingHelpHidden = false
        meetingHelpLines = []
        meetingHelpTalkingPoints = nil
        isMeetingHelpThinking = false
        if surface == .meetingHelp {
            collapse()
        }
    }

    /// Folds the card away until the next suggestion.
    func hideMeetingHelp() {
        isMeetingHelpHidden = true
        if surface == .meetingHelp {
            collapse()
        }
    }

    func askMeetingHelp() {
        onAskMeetingHelp?()
    }

    /// A screen task started or moved on to its next step. Takes over from
    /// "thinking" and an answer card, so the job and its Stop button show
    /// right away; doesn't cover the user typing, talking or Dottie speaking.
    func showScreenTaskStep(_ stepText: String, title: String = "on it") {
        isScreenTaskRunning = true
        screenTaskStepText = stepText
        screenTaskTitle = title
        if Self.screenTaskTakesOver(from: surface) {
            cancelAutoDismiss()
            surface = .screenTask
        }
    }

    /// The countdown before a risky move: the screen job card shows
    /// whatever else is open, so Cancel is always in reach.
    func showRiskyCountdown() {
        isScreenTaskRunning = true
        cancelAutoDismiss()
        surface = .screenTask
    }

    static func screenTaskTakesOver(from currentSurface: Surface) -> Bool {
        [.compact, .thinking, .textResponse, .ask].contains(currentSurface)
    }

    /// A long screen job made or moved on in its plan.
    func showScreenTaskPlan(_ steps: [String], currentStepIndex: Int) {
        screenTaskPlanSteps = steps
        screenTaskPlanStepIndex = min(max(currentStepIndex, 0), max(steps.count - 1, 0))
    }

    /// "step 2 of 4" while a long job has a plan, else nil.
    var screenTaskPlanProgressText: String? {
        guard screenTaskPlanSteps.count > 1 else { return nil }
        return "step \(screenTaskPlanStepIndex + 1) of \(screenTaskPlanSteps.count)"
    }

    /// The whole plan, one step per line, for the notch's tooltip.
    var screenTaskPlanSummary: String {
        screenTaskPlanSteps.enumerated().map { index, step in
            (index < screenTaskPlanStepIndex ? "✓ " : (index == screenTaskPlanStepIndex ? "→ " : "   ")) + step
        }.joined(separator: "\n")
    }

    func endScreenTask() {
        isScreenTaskRunning = false
        screenTaskStepText = ""
        screenTaskPlanSteps = []
        screenTaskPlanStepIndex = 0
        if surface == .screenTask {
            collapse()
        }
    }

    func stopScreenTask() {
        onStopScreenTask?()
    }

    /// A background Clicky finished. Shown as a card right away if the notch
    /// is free, otherwise after the current voice turn.
    func showAgentUpdate(title: String, text: String, computerUseRequestAgentID: UUID? = nil) {
        let trimmedText = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedText.isEmpty else { return }
        pendingAgentUpdates.append((title: title, text: trimmedText, computerUseRequestAgentID: computerUseRequestAgentID, learnedDictionaryWord: nil, action: nil))
        showNextPendingAgentUpdateIfIdle()
    }

    /// A card with an optional button (Undo, Stop…). Shown right away if
    /// the notch is free, otherwise after the current voice turn.
    func showCard(title: String, text: String, actionLabel: String? = nil, action: (() -> Void)? = nil) {
        let trimmedText = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedText.isEmpty else { return }
        let cardButton = actionLabel.flatMap { label in action.map { (label: label, run: $0) } }
        pendingAgentUpdates.append((title: title, text: trimmedText, computerUseRequestAgentID: nil, learnedDictionaryWord: nil, action: cardButton))
        showNextPendingAgentUpdateIfIdle()
    }

    func runCardAction() {
        let action = cardAction
        cardAction = nil
        cardActionLabel = nil
        collapse()
        action?()
    }

    func stopStatusLine(_ statusLineID: String) {
        onStopStatusLine?(statusLineID)
    }

    /// Dictation learned a word from a fix the user made. Shows an "Added to
    /// your dictionary" card with a Remove button.
    func showLearnedDictionaryWord(_ word: String, replacing originalText: String) {
        // A newer word replaces one that hasn't been shown yet.
        pendingAgentUpdates.removeAll { $0.learnedDictionaryWord != nil }
        pendingAgentUpdates.append((
            title: "Added to your dictionary",
            text: "\u{201C}\(word)\u{201D}. Dictation will write it this way instead of \u{201C}\(originalText)\u{201D}.",
            computerUseRequestAgentID: nil,
            learnedDictionaryWord: word,
            action: nil
        ))
        showNextPendingAgentUpdateIfIdle()
    }

    func removeLearnedDictionaryWord() {
        guard let word = learnedDictionaryWord else { return }
        learnedDictionaryWord = nil
        onRemoveLearnedDictionaryWord?(word)
        collapse()
    }

    func answerComputerUseRequest(isAllowed: Bool, alwaysAllow: Bool = false) {
        guard let agentID = computerUseRequestAgentID else { return }
        computerUseRequestAgentID = nil
        onAnswerComputerUseRequest?(agentID, isAllowed, alwaysAllow)
        collapse()
    }

    /// The question was answered somewhere else (a notification button), so
    /// stop asking it here.
    func dropComputerUseRequest(forAgentID agentID: UUID) {
        pendingAgentUpdates.removeAll { $0.computerUseRequestAgentID == agentID }
        guard computerUseRequestAgentID == agentID else { return }
        computerUseRequestAgentID = nil
        collapse()
    }

    private func showNextPendingAgentUpdateIfIdle() {
        // Cards also show over live help's card and a waiting question,
        // which come back after, but never while the user types an answer.
        let isAskFreeToCover = surface == .ask && askDraftText.isEmpty
        guard surface == .compact || surface == .meetingHelp || isAskFreeToCover, !pendingAgentUpdates.isEmpty else { return }
        let nextUpdate = pendingAgentUpdates.removeFirst()
        lastResponseText = nextUpdate.text
        lastResponseTitle = nextUpdate.title
        computerUseRequestAgentID = nextUpdate.computerUseRequestAgentID
        learnedDictionaryWord = nextUpdate.learnedDictionaryWord
        cardActionLabel = nextUpdate.action?.label
        cardAction = nextUpdate.action?.run
        surface = .textResponse
        startAutoDismiss()
        // A permission question waits for an answer instead of timing out.
        if nextUpdate.computerUseRequestAgentID != nil {
            isAutoDismissPaused = true
        }
    }

    // MARK: - User actions

    func openTextInput() {
        cancelAutoDismiss()
        surface = .textInput
    }

    func submitDraft() {
        let messageText = draftText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !messageText.isEmpty else { return }
        draftText = ""
        liveCaptionText = ""
        surface = .thinking
        onSubmitTypedMessage?(messageText)
    }

    func cancelTextInput() {
        draftText = ""
        collapse()
    }

    /// The speaking card's close button: stops the voice and folds the card.
    func closeSpeakingCard() {
        onStopSpeaking?()
        collapse()
    }

    func toggleAutoDismissPause() {
        isAutoDismissPaused.toggle()
    }

    // MARK: - Auto-dismiss

    private func startAutoDismiss() {
        cancelAutoDismiss()
        autoDismissProgress = 1
        isAutoDismissPaused = false

        autoDismissTask = Task { [weak self] in
            let tickSeconds = 0.05
            var elapsedSeconds = 0.0
            while elapsedSeconds < Self.textResponseAutoDismissSeconds {
                try? await Task.sleep(nanoseconds: UInt64(tickSeconds * 1_000_000_000))
                guard !Task.isCancelled, let self else { return }
                // Hovering or pausing holds the card open.
                if self.isAutoDismissPaused || self.isHovering { continue }
                elapsedSeconds += tickSeconds
                self.autoDismissProgress = max(0, 1 - elapsedSeconds / Self.textResponseAutoDismissSeconds)
            }
            guard !Task.isCancelled, let self, self.surface == .textResponse else { return }
            // Back to the next card, a running screen task or live help.
            self.collapse()
        }
    }

    private func cancelAutoDismiss() {
        autoDismissTask?.cancel()
        autoDismissTask = nil
    }
}
