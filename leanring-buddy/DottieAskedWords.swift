//
//  DottieAskedWords.swift
//  leanring-buddy
//
//  What a request really asks for, with the "do not" parts told apart.
//  Wasee's Minecraft job (27 Dec) said "do not download anything yet" and
//  "do not click any purchase buttons", and the code that looks for single
//  words read them as "download" and "purchase": the job's goal became
//  "Place the order". Every check that looks for a word in a request reads
//  it through here first. Foundation only, so it can be unit tested.
//

import Foundation

nonisolated enum DottieAskedWords {
    /// How a "do not" part starts. "If I don't have it" and "why don't you"
    /// say something else, and "don't forget to send it" asks for it.
    private static let limitOpening = #"(?:\b(?:i|we)\s+(?:do not|don't|dont)\s+want\s+(?:(?:you|dottie|her|it)\s+)?to\b"#
        + #"|(?<!\b(?:i|we|they|it|he|she|you|if|why|who|that|which)\s)\b(?:do not|don't|dont|never)\b(?!\s+(?:forget|hesitate|worry|mind|you)\b)"#
        + #"|\b(?:without|avoid|no need to|rather than|instead of|(?:but|and|or)\s+not)\b"#
        + #"|\bno\s+(?=(?:download|install|purchas|order|buy|pay|send|post|delet|messag|upload|cop(?:y|ies)|mov(?:e|ing))))"#

    /// "do not buy, sell or delete anything": the commas belong to the list.
    private static let restOfAnOrList = #"\s*(?:[\w']+\s+){0,2}[\w']+\s*(?:,\s*(?:[\w']+\s+){0,2}[\w']+\s*)*,?\s*\b(?:or|nor)\b"#

    /// Where a "do not" part ends: the end of the sentence, a comma, or a
    /// word that turns to something else.
    private static let limitEnding = #"[.](?=\s|$)|[;:!?\n]|\s(?:but|then|instead|only|just|until|unless|because|so)\b|,(?!"# + restOfAnOrList + ")"

    private static let limitExpression = try? NSRegularExpression(
        pattern: limitOpening + "(?:(?!" + limitEnding + ").)*", options: [.caseInsensitive, .dotMatchesLineSeparators]
    )

    /// Things a job makes happen, each with the forms people say. Only
    /// these count when a limit is compared with the request.
    private static let outcomePatterns: [String: String] = [
        "download": #"\bdownload(?:s|ed|ing)?\b"#,
        "install": #"\binstall(?:s|ed|ing)?\b"#,
        "move": #"\bmov(?:e|es|ed|ing)\b"#,
        "copy": #"\bcop(?:y|ies|ied|ying)\b"#,
        "save": #"\bsav(?:e|es|ed|ing)\b"#,
        "create": #"\bcreat(?:e|es|ed|ing)\b"#,
        "upload": #"\bupload(?:s|ed|ing)?\b"#,
        "rename": #"\brenam(?:e|es|ed|ing)\b"#
    ]

    /// A limit that also covers one of these, or only covers "anything
    /// else", is never dropped.
    private static let limitWorthKeeping = #"\b(?:buy|purchas\w*|pay\w*|order\w*|send\w*|post\w*|delet\w*|remov\w*|shar\w*|submit\w*|eras\w*|else|other)\b"#

    private static func plainApostrophes(_ text: String) -> String {
        text.replacingOccurrences(of: "\u{2019}", with: "'")
    }

    private static func limitRanges(in text: String) -> [Range<String.Index>] {
        limitExpression?.matches(in: text, range: NSRange(text.startIndex..., in: text)).compactMap { Range($0.range, in: text) } ?? []
    }

    /// The request without its "do not" parts: what it asks for.
    static func withoutLimits(_ text: String) -> String {
        let plainText = plainApostrophes(text)
        var askedText = plainText
        for range in limitRanges(in: plainText).reversed() {
            askedText.replaceSubrange(range, with: " ")
        }
        return askedText
    }

    /// The "do not" parts alone.
    static func limits(in text: String) -> [String] {
        let plainText = plainApostrophes(text)
        return limitRanges(in: plainText).map { String(plainText[$0]).trimmingCharacters(in: .whitespacesAndNewlines) }
    }

    private static func outcomes(in text: String) -> Set<String> {
        Set(outcomePatterns.filter { text.range(of: $0.value, options: [.regularExpression, .caseInsensitive]) != nil }.keys)
    }

    /// The outcomes the request asks for and never rules out itself.
    private static func outcomesAsked(in request: String) -> Set<String> {
        outcomes(in: withoutLimits(request)).subtracting(outcomes(in: limits(in: request).joined(separator: "\n")))
    }

    /// Whether `text` (a plan, a saved job) rules out something the request
    /// asks for: "stop if missing, no downloads" for "download it if it's missing".
    static func rulesOutWhatWasAsked(_ text: String, request: String) -> Bool {
        let outcomesRuledOut = outcomes(in: limits(in: text).joined(separator: "\n"))
        return !outcomesRuledOut.isDisjoint(with: outcomesAsked(in: request))
    }

    /// `taskText` without the limits that rule out what the user asked for
    /// in this same request. Limits the user gave, and limits on anything
    /// else (buying, sending, deleting), always stay.
    static func droppingLimitsTheUserNeverSet(from taskText: String, userWords: String) -> String {
        let outcomesTheUserAsked = outcomesAsked(in: userWords)
        guard !outcomesTheUserAsked.isEmpty else { return taskText }
        let plainTask = plainApostrophes(taskText)
        var keptTask = plainTask
        var didDropALimit = false
        for range in limitRanges(in: plainTask).reversed() {
            let limit = String(plainTask[range])
            let limitOutcomes = outcomes(in: limit)
            guard !limitOutcomes.isEmpty, limitOutcomes.isSubset(of: outcomesTheUserAsked),
                  limit.range(of: limitWorthKeeping, options: [.regularExpression, .caseInsensitive]) == nil else { continue }
            var rangeToDrop = range
            // The limit's own full stop goes with it.
            if rangeToDrop.upperBound < plainTask.endIndex, ".;,".contains(plainTask[rangeToDrop.upperBound]) {
                rangeToDrop = rangeToDrop.lowerBound..<plainTask.index(after: rangeToDrop.upperBound)
            }
            keptTask.replaceSubrange(rangeToDrop, with: " ")
            didDropALimit = true
        }
        guard didDropALimit else { return taskText }
        return keptTask.replacingOccurrences(of: #"[ \t]{2,}"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
