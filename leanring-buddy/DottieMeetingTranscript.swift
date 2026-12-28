//
//  DottieMeetingTranscript.swift
//  leanring-buddy
//
//  What was said in a meeting, put together from the two speech
//  recognitions that run on the Mac ("You" is the mic, "Them" is the Mac's
//  own audio): one line per turn with its time, with the other side's words
//  left out of "You" when the mic picked them up from the speakers.
//  Foundation only, so it can be unit tested.
//

import Foundation

nonisolated struct DottieMeetingTranscript {
    static let youSpeakerName = "You"
    static let themSpeakerName = "Them"

    private struct Utterance {
        let speakerName: String
        let text: String
        let spokenAt: Date
    }

    /// The same speaker going on within this long stays on the same line.
    private static let sameTurnSeconds: TimeInterval = 20
    /// The speakers' sound reaches the mic at about the same time.
    private static let echoSeconds: TimeInterval = 8
    /// "yes", "okay" and "thank you" are often said by both sides.
    private static let fewestWordsOfAnEcho = 4

    private var utterances: [Utterance] = []

    var isEmpty: Bool { utterances.isEmpty }

    /// Adds what someone finished saying. False when it was only the other
    /// side heard through the mic.
    @discardableResult
    mutating func heard(_ spokenText: String, from speakerName: String, at spokenAt: Date) -> Bool {
        let trimmedText = spokenText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedText.isEmpty else { return false }
        let recentUtterances = utterances.filter { spokenAt.timeIntervalSince($0.spokenAt) <= Self.echoSeconds }
        if speakerName == Self.youSpeakerName {
            let recentWordsOfThem = recentUtterances.filter { $0.speakerName == Self.themSpeakerName }.map(\.text).joined(separator: " ")
            guard !Self.isEcho(trimmedText, of: recentWordsOfThem) else { return false }
        } else {
            // The mic's copy can come first.
            utterances.removeAll { utterance in
                utterance.speakerName == Self.youSpeakerName
                    && spokenAt.timeIntervalSince(utterance.spokenAt) <= Self.echoSeconds
                    && Self.isEcho(utterance.text, of: trimmedText)
            }
        }
        utterances.append(Utterance(speakerName: speakerName, text: trimmedText, spokenAt: spokenAt))
        return true
    }

    /// One line per turn: "[10:42] Them: can you send the file?".
    func lines(timeZone: TimeZone = .current) -> [String] {
        let timeFormatter = DateFormatter()
        timeFormatter.locale = Locale(identifier: "en_US_POSIX")
        timeFormatter.timeZone = timeZone
        timeFormatter.dateFormat = "HH:mm"
        var lines: [String] = []
        var previousUtterance: Utterance?
        for utterance in utterances {
            if let previousUtterance, previousUtterance.speakerName == utterance.speakerName,
               utterance.spokenAt.timeIntervalSince(previousUtterance.spokenAt) <= Self.sameTurnSeconds {
                lines[lines.count - 1] += " " + utterance.text
            } else {
                lines.append("[\(timeFormatter.string(from: utterance.spokenAt))] \(utterance.speakerName): \(utterance.text)")
            }
            previousUtterance = utterance
        }
        return lines
    }

    /// Nearly all of the words are in what the other side just said.
    private static func isEcho(_ micText: String, of otherSideText: String) -> Bool {
        let micWords = words(in: micText)
        guard micWords.count >= fewestWordsOfAnEcho else { return false }
        let otherSideWords = Set(words(in: otherSideText))
        let sharedWordCount = micWords.filter { otherSideWords.contains($0) }.count
        return Double(sharedWordCount) >= Double(micWords.count) * 0.8
    }

    private static func words(in text: String) -> [String] {
        text.lowercased().components(separatedBy: CharacterSet.alphanumerics.inverted).filter { !$0.isEmpty }
    }
}
