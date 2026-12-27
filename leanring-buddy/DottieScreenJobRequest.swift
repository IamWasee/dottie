//
//  DottieScreenJobRequest.swift
//  leanring-buddy
//
//  Checks that a screen job starts with everything the user asked for.
//  Wasee (27 Dec) asked for five things in one breath and the job was
//  handed only the first ("check for Lithium, do not download anything
//  yet"), so four of them were never done or mentioned. The parts of the
//  user's own words that the job's text leaves out are found here on the
//  Mac, and the job is sent back once to be asked for whole. Foundation
//  only, so it can be unit tested.
//

import Foundation

nonisolated enum DottieScreenJobRequest {
    /// Shorter asks don't have parts to lose.
    static let minimumWordsToCheck = 12
    /// A part with fewer of its words than this in the job is left out of it.
    private static let shareOfWordsThatMeansItsThere = 0.3

    private static let doingWords: Set<String> = [
        "open", "download", "find", "get", "install", "move", "send", "add", "create", "make", "search", "write", "check", "tell",
        "click", "put", "copy", "save", "delete", "remove", "rename", "upload", "play", "reply", "post", "book", "fill", "type", "close"
    ]
    /// Words people say around an ask that say nothing about it.
    private static let chatter: Set<String> = [
        "hey", "dottie", "okay", "too", "look", "looks", "good", "nice", "really", "want", "need", "like", "have", "whether", "not",
        "some", "one", "thing", "after", "tell", "check"
    ]

    /// The user's own words for each part of the ask the job leaves out.
    static func partsLeftOut(ofTask taskText: String, userWords: String) -> [String] {
        guard userWords.split(whereSeparator: \.isWhitespace).count >= minimumWordsToCheck else { return [] }
        let taskWords = DottieTaskMatching.contentWords(DottieAskedWords.withoutLimits(taskText))
        let separators = #"[.](?=\s|$)|[;,!?\n]+|\bthen\b|\bafter (?:this|that)\b|\balso\b|\band\b"#
        let parts = DottieAskedWords.withoutLimits(userWords)
            .replacingOccurrences(of: separators, with: "\u{1F}", options: [.regularExpression, .caseInsensitive])
            .components(separatedBy: "\u{1F}")
        return parts.compactMap { part in
            let trimmedPart = part.trimmingCharacters(in: .whitespacesAndNewlines)
            let spokenWords = trimmedPart.lowercased().components(separatedBy: CharacterSet.alphanumerics.inverted)
            guard spokenWords.contains(where: doingWords.contains) else { return nil }
            let partWords = DottieTaskMatching.contentWords(trimmedPart).subtracting(chatter)
            guard partWords.count >= 2 else { return nil }
            let shareInTask = Double(partWords.intersection(taskWords).count) / Double(partWords.count)
            return shareInTask < shareOfWordsThatMeansItsThere ? trimmedPart : nil
        }
    }

    /// What the model hears instead of a start when the job leaves parts
    /// out, or nil when it has them all.
    static func askAgainReply(forTask taskText: String, userWords: String) -> String? {
        let leftOutParts = partsLeftOut(ofTask: taskText, userWords: userWords)
        guard !leftOutParts.isEmpty else { return nil }
        let quotedParts = leftOutParts.map { "\"\($0)\"" }.joined(separator: ", ")
        return "not started yet: the task leaves out part of what the user asked: \(quotedParts). call do_task_on_screen again now with the whole request in their words, every step in order, keeping each \"if … then …\", and with no limits they didn't give. if you're doing those parts another way or as a separate job, send this same task again and then do them too. don't ask the user."
    }
}
