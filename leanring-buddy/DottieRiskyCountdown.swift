//
//  DottieRiskyCountdown.swift
//  leanring-buddy
//
//  A few seconds' warning before a screen job sends, deletes, pays, posts
//  or quits something (Wasee, 19 Dec). The notch's screen job card counts
//  down ("Clicking “Send” in 4 s") with Cancel and Do it now; when the
//  time is up the move goes ahead, Cancel (or Escape) drops it and the job
//  is told the user said no. Away mode keeps asking the phone instead.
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

    /// Shortcuts that quit, close or delete something.
    nonisolated static let riskyKeyCombinations: Set<String> = [
        "cmd+q", "cmd+w", "cmd+shift+w", "cmd+option+w", "cmd+delete", "cmd+backspace",
        "cmd+shift+delete", "cmd+shift+backspace", "cmd+option+escape", "cmd+option+esc"
    ]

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

    /// Whether pressing these keys quits, closes or deletes something.
    nonisolated static func isRiskyKeys(_ keys: String) -> Bool {
        let normalized = normalizedKeys(keys)
        return riskyKeyCombinations.contains(normalized) || riskyKeyCombinations.contains(normalized.replacingOccurrences(of: "escape", with: "esc"))
    }

    /// Whether a click sends, posts, pays, buys or deletes: by the model's
    /// label or by the words on the real control under the click.
    static func isRiskyClick(modelLabel: String, controlText: String) -> Bool {
        DottieAwayMode.isRiskyLabel(modelLabel) || DottieAwayMode.isRiskyLabel(controlText)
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
        "not done: the user cancelled \"\(label)\" during the countdown. Don't do it, or anything that does the same. Finish now, saying what's done and that this step is waiting for them."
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

    /// The line the notch shows while counting down, or nil.
    @Published private(set) var countdownLine: String?
    /// Called when a countdown starts, so the notch opens its card.
    var onCountdownStarted: (() -> Void)?

    private var pendingContinuation: CheckedContinuation<DottieRiskyCountdownPlan.Ending, Never>?
    private var tickTask: Task<Void, Never>?

    var isCounting: Bool { pendingContinuation != nil }

    var isSettingOn: Bool {
        DottieRiskyCountdownPlan.isSettingOn(storedValue: UserDefaults.standard.object(forKey: DottieRiskyCountdownPlan.settingKey))
    }

    /// True when the click can go ahead: it isn't risky, the setting is
    /// off, away mode asks the phone instead, or the countdown ran out or
    /// the user pressed Do it now.
    func allowRiskyClick(modelLabel: String, at appKitPoint: CGPoint) async -> Bool {
        guard isSettingOn, !DottieAwayMode.shared.isAway else { return true }
        let controlText = DottieAX.controlText(atAppKitPoint: appKitPoint)
        guard DottieRiskyCountdownPlan.isRiskyClick(modelLabel: modelLabel, controlText: controlText) else { return true }
        let shownLabel = DottieRiskyCountdownPlan.shownLabel(modelLabel: modelLabel, controlText: controlText)
        return await countDown { secondsLeft in DottieRiskyCountdownPlan.countdownLine(label: shownLabel, secondsLeft: secondsLeft) }
    }

    /// True when the keys can be pressed (see allowRiskyClick).
    func allowRiskyKeys(_ keys: String) async -> Bool {
        guard isSettingOn, !DottieAwayMode.shared.isAway, DottieRiskyCountdownPlan.isRiskyKeys(keys) else { return true }
        return await countDown { secondsLeft in DottieRiskyCountdownPlan.keysCountdownLine(keys: keys, secondsLeft: secondsLeft) }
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
        let ending = await withTaskCancellationHandler {
            await withCheckedContinuation { (continuation: CheckedContinuation<DottieRiskyCountdownPlan.Ending, Never>) in
                pendingContinuation = continuation
                tickTask = Task { [weak self] in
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
        } onCancel: {
            Task { @MainActor in DottieRiskyCountdown.shared.finish(.cancelled) }
        }
        DottieLog.notice("⏳ The countdown ended: \(String(describing: ending))")
        return DottieRiskyCountdownPlan.goesAhead(after: ending)
    }

    private func finish(_ ending: DottieRiskyCountdownPlan.Ending) {
        tickTask?.cancel()
        tickTask = nil
        countdownLine = nil
        guard let continuation = pendingContinuation else { return }
        pendingContinuation = nil
        continuation.resume(returning: ending)
    }
}
