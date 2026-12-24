//
//  DottieLearningPhrases.swift
//  leanring-buddy
//
//  "Watch me for 30 seconds", "create a smart replay of me doing this" and
//  "done" / "stop watching", caught on the Mac before any model. Teaching
//  Dottie by showing her is the main thing she's for, and in round 1079
//  these asks went to the talker and Claude, which answered as if it were
//  watching without ever starting watch_and_learn or smart_replays.
//  Foundation only, so the matching can be unit tested.
//

import Foundation

enum DottieLearningPhrase: Equatable {
    /// `note` is what the user said the job is ("add a patient"); a tour
    /// ("let me show you around OpenEMR") watches until "done".
    case startWatching(seconds: Int?, note: String? = nil, isTour: Bool = false)
    /// "Let me teach you how to add a patient": Dottie watches and listens until "done".
    case startTeaching(note: String?)
    case stopWatching
    case startReplay(kind: String)
    case stopReplay

    /// The tool call the phrase stands for (run through the voice tools).
    var toolName: String {
        switch self {
        case .startWatching, .startTeaching, .stopWatching: return "watch_and_learn"
        case .startReplay, .stopReplay: return "smart_replays"
        }
    }

    var toolArguments: [String: Any] {
        switch self {
        case .startWatching(let seconds, let note, let isTour):
            var arguments: [String: Any] = ["action": "start"]
            if let seconds { arguments["seconds"] = seconds }
            if let note, !note.isEmpty { arguments["note"] = note }
            if isTour { arguments["mode"] = "tour" }
            return arguments
        case .startTeaching(let note):
            var arguments: [String: Any] = ["action": "start", "mode": "teach"]
            if let note, !note.isEmpty { arguments["note"] = note }
            return arguments
        case .stopWatching, .stopReplay:
            return ["action": "stop"]
        case .startReplay(let kind):
            return ["action": "start", "kind": kind]
        }
    }

    /// " for 30 seconds", " for five minutes", " for half an hour".
    private static let durationPattern = #"(?: for (\d+|half an|half a|a couple of|a few|twenty|nineteen|eighteen|seventeen|sixteen|fifteen|fourteen|thirteen|twelve|eleven|ten|nine|eight|seven|six|five|four|three|two|one|thirty|forty|fifty|sixty|ninety|a|an) (seconds?|secs?|minutes?|mins?|hours?))?"#
    private static let watchPattern = #"^(?:watch|observe|look at|see) (?:me|what i do|how i do (?:this|it)|this)(?: (?:do|doing) (?:this|it|something))?"#
        + durationPattern + #"(?: and (?:learn|remember)(?: (?:it|this|how))?)?$"#
    /// "watch me add a patient", "watch me give you a tour of openemr".
    private static let watchWithJobPattern = #"^(?:watch|observe) me(?: while i| as i| i'll| i will)? ((?:show you|give you a tour|tour|walk you through|go through|add|create|book|make|fill in|fill out|enter|edit|update|set up|schedule|register|rename|export|search for|sort|filter|organize|clean up|do)(?: .+?)?)"#
        + durationPattern + "$"
    /// "let me show you how to book an appointment", "I'll show you around".
    private static let showYouPattern = #"^(?:i'm going to|i am going to|i'm gonna|let me|i'll|i will|i want to|i wanna) show you ((?:how to|how i|around|a tour of|the|my|what i do|everything)(?: .+?)?)"#
        + durationPattern + "$"
    /// "let me teach you how to add a patient", "I'll teach you a task in Notion".
    private static let teachPattern = #"^(?:i'm going to|i am going to|i'm gonna|let me|i'll|i will|i want to|i wanna|i'd like to) teach you(?: ((?:how to|how i|how|to|this|something|around|everything|a task|a job|my)(?: .+?)?))?$"#
    private static let startWatchingPattern = #"^start watching(?: me)?"# + durationPattern + "$"
    private static let replayPattern = #"^(?:create|make|record|start|do) (?:a |an )?(smart|commercial) replay(?: of (?:me doing )?(?:this|it|what i do))?$"#
    private static let stopWords: Set<String> = [
        "done", "i'm done", "im done", "i am done", "finished", "i'm finished", "all done", "that's it", "thats it",
        "stop watching", "stop recording", "you can stop", "ok done", "okay done", "stop", "that's all", "thats all",
        "we're done", "end of the tour", "end of tour", "that's the end of the tour", "that's the end", "the tour is over",
        "done teaching", "i'm done teaching", "im done teaching", "end of the lesson", "the lesson is over", "stop teaching",
        "tour's over", "the tour's over", "tour over", "that was the tour", "you can stop watching"
    ]
    /// Openings that end a watch however the rest came out. On Wasee's Mac
    /// (27 Nov) "done, that's the end of the tour" was heard as "done does
    /// the end of the door", matched no stop phrase, went to Claude, which
    /// said it stopped watching without stopping anything.
    private static let stopOpenings: [[String]] = [
        ["done"], ["all", "done"], ["ok", "done"], ["okay", "done"], ["i'm", "done"], ["im", "done"], ["i", "am", "done"],
        ["we're", "done"], ["were", "done"], ["stop", "watching"], ["stop", "recording"], ["you", "can", "stop"],
        ["that's", "the", "end"], ["thats", "the", "end"], ["that", "was", "the", "tour"]
    ]
    /// Words anywhere in the ask that mean the tour is over.
    private static let stopInsidePhrases = ["end of the tour", "end of tour", "tour is over", "tour's over", "tours over"]

    /// Whether an ask said while watching ends it, though it isn't one of the
    /// exact stop phrases. Only checked while watching or recording, so
    /// "done" never means anything otherwise.
    static func soundsLikeStopping(_ normalizedText: String) -> Bool {
        let words = normalizedText.split(separator: " ").map(String.init)
        if stopOpenings.contains(where: { words.starts(with: $0) }) { return true }
        let paddedText = " " + normalizedText + " "
        return stopInsidePhrases.contains { paddedText.contains(" " + $0 + " ") }
    }

    /// Words that make a watch a tour of a whole app.
    private static let tourWords = ["tour", "around", "walk you through", "go through", "everything"]

    static func soundsLikeATour(_ note: String) -> Bool {
        tourWords.contains { (" " + note.lowercased() + " ").contains(" " + $0 + " ") }
    }

    /// What an already-normalized ask means, or nil when it isn't one of
    /// these. "done" only counts while watching or recording.
    static func phrase(in normalizedText: String, isWatching: Bool, isRecordingReplay: Bool) -> DottieLearningPhrase? {
        if isWatching || isRecordingReplay, stopWords.contains(normalizedText) || soundsLikeStopping(normalizedText) {
            return isWatching ? .stopWatching : .stopReplay
        }
        if let replayMatch = firstMatch(of: replayPattern, in: normalizedText) {
            return .startReplay(kind: replayMatch[1] ?? "smart")
        }
        if let teachMatch = firstMatch(of: teachPattern, in: normalizedText) {
            let note = teachMatch[1]?.trimmingCharacters(in: .whitespaces)
            return .startTeaching(note: note.flatMap { ["this", "something"].contains($0) ? nil : $0 })
        }
        if let watchMatch = firstMatch(of: watchPattern, in: normalizedText) {
            return .startWatching(seconds: seconds(amount: watchMatch[1], unit: watchMatch[2]))
        }
        for pattern in [watchWithJobPattern, showYouPattern] {
            guard let jobMatch = firstMatch(of: pattern, in: normalizedText), let jobText = jobMatch[1] else { continue }
            let note = jobText.trimmingCharacters(in: .whitespaces)
            return .startWatching(seconds: seconds(amount: jobMatch[2], unit: jobMatch[3]), note: note, isTour: soundsLikeATour(note))
        }
        if let startMatch = firstMatch(of: startWatchingPattern, in: normalizedText) {
            return .startWatching(seconds: seconds(amount: startMatch[1], unit: startMatch[2]))
        }
        return nil
    }

    /// The line shown in the notch for the tool's answer (written for a
    /// model, so it's reworded here).
    func doneText(forToolResult toolResult: String) -> String {
        let lowercasedResult = toolResult.lowercased()
        switch self {
        case .startWatching, .startTeaching:
            guard lowercasedResult.hasPrefix("watching for") else { return Self.sentenceCased(Self.firstSentence(of: toolResult)) }
            let secondsText = toolResult.components(separatedBy: ".").first ?? toolResult
            // A cut ask, a missing permission or the demo data notice is shown as written.
            let noteText = Self.text(in: toolResult, after: "note for the user: ", before: " tell the user").map { " " + $0 } ?? ""
            if case .startTeaching = self { return "Watching and listening." + noteText }
            return Self.sentenceCased(secondsText) + "." + noteText + " Go ahead and do it the way you normally would."
        case .stopWatching:
            if let summary = Self.text(in: toolResult, after: "what you understood: ", before: " tell the user") {
                return "Learned it: \(summary)"
            }
            return Self.sentenceCased(Self.firstSentence(of: toolResult))
        case .startReplay:
            guard lowercasedResult.hasPrefix("watching now") else { return Self.sentenceCased(Self.firstSentence(of: toolResult)) }
            return "Watching. Do the job, then say \u{201C}done\u{201D}."
        case .stopReplay:
            if let saved = Self.text(in: toolResult, after: "saved the ", before: ". read the steps back") {
                return "Saved the " + saved + "."
            }
            return Self.sentenceCased(Self.firstSentence(of: toolResult))
        }
    }

    // MARK: - Helpers

    private static let wordAmounts: [String: Double] = [
        "a": 1, "an": 1, "one": 1, "two": 2, "three": 3, "four": 4, "five": 5, "six": 6, "seven": 7, "eight": 8, "nine": 9,
        "ten": 10, "eleven": 11, "twelve": 12, "thirteen": 13, "fourteen": 14, "fifteen": 15, "sixteen": 16, "seventeen": 17,
        "eighteen": 18, "nineteen": 19, "twenty": 20, "thirty": 30, "forty": 40, "fifty": 50, "sixty": 60, "ninety": 90,
        "half a": 0.5, "half an": 0.5, "a couple of": 2, "a few": 3
    ]

    private static func seconds(amount amountText: String?, unit: String?) -> Int? {
        guard let amountText, let unit else { return nil }
        guard let amount = Double(amountText) ?? wordAmounts[amountText] else { return nil }
        if unit.hasPrefix("hour") { return Int(amount * 3600) }
        return Int(unit.hasPrefix("min") ? amount * 60 : amount)
    }

    /// The whole match's capture groups, index 0 being the whole match.
    private static func firstMatch(of pattern: String, in text: String) -> [String?]? {
        guard let regularExpression = try? NSRegularExpression(pattern: pattern),
              let match = regularExpression.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) else { return nil }
        return (0..<match.numberOfRanges).map { groupIndex in
            Range(match.range(at: groupIndex), in: text).map { String(text[$0]) }
        }
    }

    private static func text(in fullText: String, after openingText: String, before closingText: String) -> String? {
        guard let openingRange = fullText.range(of: openingText) else { return nil }
        let rest = fullText[openingRange.upperBound...]
        let extracted = rest.range(of: closingText).map { String(rest[..<$0.lowerBound]) } ?? String(rest)
        let trimmed = extracted.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    private static func firstSentence(of text: String) -> String {
        let trimmedText = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let sentenceEnd = trimmedText.firstIndex(where: { ".!?".contains($0) }) else { return trimmedText }
        return String(trimmedText[...sentenceEnd])
    }

    private static func sentenceCased(_ text: String) -> String {
        text.prefix(1).uppercased() + text.dropFirst()
    }
}
