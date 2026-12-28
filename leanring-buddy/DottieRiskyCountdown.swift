//
//  DottieRiskyCountdown.swift
//  leanring-buddy
//
//  A few seconds' warning before a screen job sends, deletes, pays, posts
//  or quits something (Wasee, 19 Dec). The notch's screen job card counts
//  down ("Clicking “Send” in 4 s") with Cancel and Do it now; when the
//  time is up the move goes ahead, Cancel (or Escape) drops it and the job
//  is told the user said no. Paying, deleting and anything the user didn't
//  ask for wait for a yes instead (said, typed or clicked in the notch),
//  and away mode asks the phone. Every path goes through here: the step
//  model, Jev, saved tasks, instant replays and the voice's own clicks.
//  Which move needs what is in DottieRiskPlan.
//

import AppKit
import Combine
import Foundation

/// The pure parts, so they can be tested.
@MainActor
enum DottieRiskyCountdownPlan {
    /// UserDefaults key for Settings' "Count down before sending, deleting or paying" (on by default).
    static let settingKey = "dottieCountdownBeforeRiskyMoves"
    /// How long the countdown runs.
    static let countdownSeconds = 5

    /// "Command + Shift + W" → "cmd+shift+w", modifiers in a fixed order.
    nonisolated static func normalizedKeys(_ keys: String) -> String {
        let parts = keys.lowercased()
            .replacingOccurrences(of: " ", with: "")
            .split(separator: "+")
            .map { part -> String in
                switch part {
                case "command", "⌘": return "cmd"
                case "control", "⌃": return "ctrl"
                case "opt", "alt", "⌥": return "option"
                case "⇧": return "shift"
                case "esc": return "escape"
                default: return String(part)
                }
            }
        let modifierOrder = ["cmd", "ctrl", "option", "shift"]
        let modifiers = modifierOrder.filter(parts.contains)
        let keysWithoutModifiers = parts.filter { !modifierOrder.contains($0) }
        return (modifiers + keysWithoutModifiers).joined(separator: "+")
    }

    /// Whether pressing these keys quits, closes, deletes or sends something.
    nonisolated static func isRiskyKeys(_ keys: String) -> Bool {
        DottieRiskPlan.kind(ofNormalizedKeys: normalizedKeys(keys)) != nil
    }

    /// The name the notch shows: the control's own words when they're the risky ones.
    static func shownLabel(modelLabel: String, controlText: String) -> String {
        let trimmedControlText = controlText.trimmingCharacters(in: .whitespacesAndNewlines)
        if !DottieAwayMode.isRiskyLabel(modelLabel), DottieAwayMode.isRiskyLabel(trimmedControlText) {
            return String(trimmedControlText.prefix(40))
        }
        let trimmedModelLabel = modelLabel.trimmingCharacters(in: .whitespacesAndNewlines)
        return String((trimmedModelLabel.isEmpty ? trimmedControlText : trimmedModelLabel).prefix(40))
    }

    /// The countdown's line in the notch.
    static func countdownLine(label: String, secondsLeft: Int) -> String {
        "Clicking \u{201C}\(label)\u{201D} in \(max(0, secondsLeft)) s"
    }

    /// The countdown's line for keys.
    static func keysCountdownLine(keys: String, secondsLeft: Int) -> String {
        "Pressing \(keys) in \(max(0, secondsLeft)) s"
    }

    /// What the job hears when the user cancelled.
    static func cancelledResult(label: String) -> String {
        "not done: the user said no to \"\(label)\", or didn't answer. Don't do it, or anything that does the same. Finish now, saying what's done and that this step is waiting for them."
    }

    /// How the countdown ended.
    enum Ending: Equatable {
        case timeUp
        case doItNow
        case cancelled
    }

    static func goesAhead(after ending: Ending) -> Bool {
        ending != .cancelled
    }

    /// Whether the setting is on: unset means on.
    static func isSettingOn(storedValue: Any?) -> Bool {
        (storedValue as? Bool) ?? true
    }
}

/// The countdown the notch shows. One at a time.
@MainActor
final class DottieRiskyCountdown: ObservableObject {
    static let shared = DottieRiskyCountdown()

    /// The line the notch shows while counting down or asking, or nil.
    @Published private(set) var countdownLine: String?
    /// The line is a question that waits for a yes, not a countdown.
    @Published private(set) var isQuestion = false
    /// Says a question out loud.
    var onQuestion: ((String) -> Void)?
    /// Called when a countdown starts, so the notch opens its card.
    var onCountdownStarted: (() -> Void)?

    private var pendingContinuation: CheckedContinuation<DottieRiskyCountdownPlan.Ending, Never>?
    private var tickTask: Task<Void, Never>?

    var isCounting: Bool { pendingContinuation != nil }

    var isSettingOn: Bool {
        DottieRiskyCountdownPlan.isSettingOn(storedValue: UserDefaults.standard.object(forKey: DottieRiskyCountdownPlan.settingKey))
    }

    // MARK: The job it's for

    /// Whether the user is away, and asking their phone; swapped in tests.
    var isAway: @MainActor () -> Bool = { DottieAwayMode.shared.isAway }
    var askPhone: @MainActor (String) async -> Bool = { question in await DottieRiskyCountdown.askThePhone(question) }

    /// The words of the job making the moves, so what the user asked for
    /// can be told from what a model came up with.
    private var taskText = ""
    /// Moves the user said yes or no to during this job.
    private var approvedMoves: Set<String> = []
    private var refusedMoves: Set<String> = []
    /// The first move of this job the user said no to; the job ends there.
    private(set) var refusedMove: String?

    func beginJob(taskText: String) {
        self.taskText = taskText
        approvedMoves = []
        refusedMoves = []
        refusedMove = nil
    }

    // MARK: Asking

    /// True when the click can go ahead.
    func allowRiskyClick(modelLabel: String, at appKitPoint: CGPoint) async -> Bool {
        let control = DottieAX.controlTextAndRole(atAppKitPoint: appKitPoint)
        let isTextBox = ["AXTextField", "AXTextArea", "AXComboBox", "AXSearchField"].contains(control.role)
        // A list row's words are its content (an email called "Pay now"), not a button.
        let controlText = control.role == "AXRow" ? "" : control.text
        let kind = DottieRiskPlan.kind(ofClickOn: modelLabel, controlText: controlText, isTextBox: isTextBox)
        let shownLabel = DottieRiskyCountdownPlan.shownLabel(modelLabel: modelLabel, controlText: controlText)
        return await allow(kind, name: shownLabel, moveText: "click \u{201C}\(shownLabel)\u{201D}") { secondsLeft in
            DottieRiskyCountdownPlan.countdownLine(label: shownLabel, secondsLeft: secondsLeft)
        }
    }

    /// True when the keys can be pressed. Return is judged by the box it's
    /// pressed in: it sends a chat message, but only starts a new line in a document.
    func allowRiskyKeys(_ keys: String) async -> Bool {
        let normalizedKeys = DottieRiskyCountdownPlan.normalizedKeys(keys)
        let kind = DottieRiskPlan.isPlainReturn(normalizedKeys)
            ? DottieRiskPlan.kindOfReturn(in: DottieAX.focusedFieldForReturn())
            : DottieRiskPlan.kind(ofNormalizedKeys: normalizedKeys)
        let moveText = kind == .sends ? "send this" : "press \(keys)"
        return await allow(kind, name: keys, moveText: moveText) { secondsLeft in
            kind == .sends
                ? "Sending in \(max(0, secondsLeft)) s"
                : DottieRiskyCountdownPlan.keysCountdownLine(keys: keys, secondsLeft: secondsLeft)
        }
    }

    /// Does whatever the move needs (DottieRiskPlan.check) and says whether
    /// it can be made.
    func allow(_ kind: DottieRiskPlan.Kind?, name: String, moveText: String, countdownLine: @escaping @MainActor (Int) -> String) async -> Bool {
        let moveKey = "\(kind?.rawValue ?? "") \(name.lowercased())"
        // Asking again after a no would only wear the user down.
        if refusedMoves.contains(moveKey) { return false }
        let isAllowed: Bool
        switch DottieRiskPlan.check(for: kind, taskText: taskText, isAway: isAway(), isCountdownOn: isSettingOn,
                                    wasApproved: approvedMoves.contains(moveKey)) {
        case .none:
            return true
        case .countdown:
            isAllowed = await countDown(line: countdownLine)
        case .askAtTheMac:
            isAllowed = await ask(DottieRiskPlan.question(moveText: moveText))
        case .askOnPhone:
            isAllowed = await askPhone(DottieRiskPlan.phoneQuestion(moveText: moveText, taskText: taskText))
        }
        if isAllowed {
            approvedMoves.insert(moveKey)
        } else if !Task.isCancelled {
            refusedMoves.insert(moveKey)
            refusedMove = refusedMove ?? name
        }
        return isAllowed && !Task.isCancelled
    }

    /// Allow or Deny on the user's phone, with what's on the screen now.
    /// No phone paired or reachable means no, noted for when they're back.
    private static func askThePhone(_ question: String) async -> Bool {
        let screenshotJPEG = await DottieDisplayCapture.captureActiveDisplay(maximumDimension: 1280)?.jpegData
        guard DottieAwayMode.shared.questionsGoToPhone else {
            DottieAwayMode.shared.record(.asked, title: "Waiting for you at the Mac", detail: question + " Not done: no phone could be asked.", screenshotJPEG: screenshotJPEG)
            return false
        }
        return await DottieAwayMode.shared.confirmOnPhone(question, screenshotJPEG: screenshotJPEG)
    }

    /// How long a question waits before it counts as a no.
    private static let questionWaitSeconds: Double = 180

    /// Waits for the user's yes: Do it or Don't in the notch, or their next
    /// words, said or typed. No answer is a no.
    private func ask(_ question: String) async -> Bool {
        finish(.cancelled)
        isQuestion = true
        countdownLine = question
        DottieLog.notice("🙋 Asking before a risky move")
        onCountdownStarted?()
        let answerTask = Task { [weak self] in
            let answer = await DottieScreenJobQuestions.shared.waitForAnswer(to: question, timeoutSeconds: Self.questionWaitSeconds)
            // A button in the notch already ended it.
            guard !Task.isCancelled else { return }
            self?.finish(answer.map(DottieScriptRecordCheck.saysYes) == true ? .doItNow : .cancelled)
        }
        let speakTask = Task { [weak self] in
            // The question has to be waiting before it's said.
            for _ in 0..<50 where !DottieScreenJobQuestions.shared.isWaitingForAnswer {
                try? await Task.sleep(nanoseconds: 10_000_000)
            }
            guard !Task.isCancelled else { return }
            self?.onQuestion?(question)
        }
        let ending = await waitForEnding { }
        speakTask.cancel()
        answerTask.cancel()
        DottieLog.notice("🙋 The question ended: \(String(describing: ending))")
        return ending == .doItNow
    }

    /// The notch's Do it now.
    func doItNow() {
        finish(.doItNow)
    }

    /// The notch's Cancel, Escape, or the job stopping.
    func cancel() {
        finish(.cancelled)
    }

    private func countDown(line: @escaping @MainActor (Int) -> String) async -> Bool {
        // A countdown already showing (another job's) is cancelled first.
        finish(.cancelled)
        countdownLine = line(DottieRiskyCountdownPlan.countdownSeconds)
        DottieLog.notice("⏳ Counting down before a risky move")
        onCountdownStarted?()
        let ending = await waitForEnding { [weak self] in
            self?.tickTask = Task { [weak self] in
                var secondsLeft = DottieRiskyCountdownPlan.countdownSeconds
                while secondsLeft > 0 {
                    try? await Task.sleep(nanoseconds: 1_000_000_000)
                    guard !Task.isCancelled, let self else { return }
                    secondsLeft -= 1
                    self.countdownLine = line(secondsLeft)
                }
                self?.finish(.timeUp)
            }
        }
        DottieLog.notice("⏳ The countdown ended: \(String(describing: ending))")
        return DottieRiskyCountdownPlan.goesAhead(after: ending)
    }

    /// Waits until finish is called; the job being stopped counts as cancelled.
    private func waitForEnding(whenWaiting startWaiting: () -> Void) async -> DottieRiskyCountdownPlan.Ending {
        guard !Task.isCancelled else {
            finish(.cancelled)
            return .cancelled
        }
        return await withTaskCancellationHandler {
            await withCheckedContinuation { (continuation: CheckedContinuation<DottieRiskyCountdownPlan.Ending, Never>) in
                pendingContinuation = continuation
                startWaiting()
            }
        } onCancel: {
            Task { @MainActor [weak self] in self?.finish(.cancelled) }
        }
    }

    private func finish(_ ending: DottieRiskyCountdownPlan.Ending) {
        tickTask?.cancel()
        tickTask = nil
        countdownLine = nil
        isQuestion = false
        guard let continuation = pendingContinuation else { return }
        pendingContinuation = nil
        continuation.resume(returning: ending)
    }
}
