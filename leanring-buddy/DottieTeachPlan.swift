//
//  DottieTeachPlan.swift
//  leanring-buddy
//
//  The pure parts of teaching Dottie by pointing while talking (Wasee,
//  25 Dec): "this box is for the insurance number" with the mouse over the
//  box. When each word was said, where the pointer rested and what was
//  under it, which "this" or "here" means which thing, spoken private
//  details kept off the model's page, what she still has to ask, and the
//  lesson she reads back (DottieLesson). The mic and the pointer are in
//  DottieTeachListener and DottieSmartReplayRecorder. Kept apart so it can
//  be unit tested.
//

import Foundation

/// A word the user said and when, in seconds since the lesson started.
struct DottieSpokenWord: Equatable {
    let text: String
    let seconds: Double
}

/// Works out when each word was said from the recognizer's growing text:
/// a word was said shortly before it first showed up.
struct DottieSpokenWordClock {
    /// About how far the recognizer runs behind the voice.
    static let recognizerLagSeconds = 0.4
    /// Words that show up together were said about this far apart.
    static let secondsPerWord = 0.25

    private(set) var words: [DottieSpokenWord] = []

    mutating func note(partialText: String, at seconds: Double) {
        let heardWords = partialText.split(whereSeparator: \.isWhitespace).map(String.init)
        let knownCount = min(words.count, heardWords.count)
        // The recognizer corrects earlier words as it goes: the new word keeps the old time.
        var updatedWords = (0..<knownCount).map { DottieSpokenWord(text: heardWords[$0], seconds: words[$0].seconds) }
        let newWords = heardWords.dropFirst(knownCount)
        for (newIndex, newWord) in newWords.enumerated() {
            let saidAt = seconds - Self.recognizerLagSeconds - Double(newWords.count - 1 - newIndex) * Self.secondsPerWord
            updatedWords.append(DottieSpokenWord(text: newWord, seconds: max(saidAt, updatedWords.last?.seconds ?? 0, 0)))
        }
        words = updatedWords
    }

    /// The finished sentence's words; the next one starts empty.
    mutating func finish() -> [DottieSpokenWord] {
        defer { words = [] }
        return words
    }
}

/// Something the pointer rested on during a lesson.
struct DottiePointedSpot: Equatable {
    let label: String
    let role: String
    var centerX: Double?
    var centerY: Double?
    /// Where it is on the screen (AppKit coordinates), for the ring Dottie draws.
    var frame: CGRect?
    var pageTitle = ""
    var placeKey = ""
    var placeName = ""
    let startSeconds: Double
    var endSeconds: Double

    /// "the text box “Policy No.”", or the kind of thing when it has no name.
    var spokenName: String {
        label.isEmpty ? "an unnamed \(role)" : "the \(role) \u{201C}\(label)\u{201D}"
    }
}

/// The pointer's rests during a lesson. A hand that points while talking
/// never keeps quite still, so small moves stay the same rest.
struct DottiePointedSpotLog {
    static let sameSpotDistance = 14.0
    static let maximumSpots = 1_000

    private(set) var spots: [DottiePointedSpot] = []
    private var restX = 0.0
    private var restY = 0.0
    private var restSince: Double?
    private var restWasRead = false

    /// A pointer sample. True when the pointer has just come to rest, so
    /// what's under it should be read (then `add`).
    mutating func note(pointX: Double, pointY: Double, at seconds: Double) -> Bool {
        guard restSince != nil, hypot(pointX - restX, pointY - restY) <= Self.sameSpotDistance else {
            restX = pointX
            restY = pointY
            restSince = seconds
            restWasRead = false
            return false
        }
        if restWasRead {
            if let lastIndex = spots.indices.last { spots[lastIndex].endSeconds = seconds }
            return false
        }
        restWasRead = true
        return true
    }

    /// When the current rest began.
    var currentRestStart: Double { restSince ?? 0 }

    mutating func add(_ spot: DottiePointedSpot) {
        spots.append(spot)
        if spots.count > Self.maximumSpots { spots.removeFirst() }
    }
}

enum DottieTeachPlan {
    /// One sentence the user said, with what they pointed at.
    struct Remark: Equatable {
        /// The words, each "this" followed by what it meant.
        let text: String
        let seconds: Double
        let spots: [DottiePointedSpot]
        /// What to ask at the end, when "this" couldn't be linked.
        let question: String?
    }

    static let maximumQuestions = 3

    // MARK: "This" and "here"

    private static let pointingWords: Set<String> = ["this", "here", "these", "those"]
    /// "That" and "there" mostly don't point ("make sure that…", "there is").
    private static let sometimesPointingWords: Set<String> = ["that", "there"]
    private static let thingWords: Set<String> = [
        "button", "box", "field", "menu", "tab", "link", "icon", "list", "column", "row", "one", "page", "section", "dropdown",
        "checkbox", "arrow", "part", "area", "table", "form", "number"
    ]
    private static let wordsBeforePointing: Set<String> = ["click", "press", "open", "pick", "choose", "select", "hit", "over", "up", "down", "use"]
    /// "This way", "this week", "this is how": nothing is pointed at.
    private static let notPointedAt: Set<String> = [
        "way", "how", "time", "week", "month", "year", "morning", "afternoon", "evening", "point", "case", "kind", "task", "job", "app", "video"
    ]

    private static func bareWord(_ word: String) -> String {
        word.lowercased().trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
    }

    /// Whether the word at `index` points at something on the screen.
    static func isPointing(at index: Int, in words: [String]) -> Bool {
        let bareWords = words.map(bareWord)
        let word = bareWords[index]
        let nextWord = index + 1 < bareWords.count ? bareWords[index + 1] : ""
        let wordAfterNext = index + 2 < bareWords.count ? bareWords[index + 2] : ""
        if notPointedAt.contains(nextWord) || (nextWord == "is" && ["how", "why"].contains(wordAfterNext)) { return false }
        if pointingWords.contains(word) { return true }
        guard sometimesPointingWords.contains(word) else { return false }
        let previousWord = index > 0 ? bareWords[index - 1] : ""
        return thingWords.contains(nextWord) || wordsBeforePointing.contains(previousWord)
    }

    /// Whether not knowing what "this" meant would leave a hole in the lesson.
    private static func needsItsThing(at index: Int, in words: [String]) -> Bool {
        let nextWord = index + 1 < words.count ? bareWord(words[index + 1]) : ""
        let previousWord = index > 0 ? bareWord(words[index - 1]) : ""
        return thingWords.contains(nextWord) || wordsBeforePointing.contains(previousWord)
    }

    private static let secondsBeforeWord = 1.2
    private static let secondsAfterWord = 0.9
    /// A click just after "click this" is what was meant.
    private static let clickAfterWordSeconds = 1.8

    /// What was under the pointer around a word: the rest that overlaps it
    /// longest, else the thing clicked right then.
    static func thingPointedAt(saidAt seconds: Double, spots: [DottiePointedSpot], actions: [DottieWatchedAction]) -> DottiePointedSpot? {
        let windowStart = seconds - secondsBeforeWord
        let windowEnd = seconds + secondsAfterWord
        var best: (spot: DottiePointedSpot, overlap: Double)?
        for spot in spots.reversed() {
            if spot.endSeconds < windowStart - 5 { break }
            let overlap = min(spot.endSeconds, windowEnd) - max(spot.startSeconds, windowStart)
            guard overlap >= 0, overlap > (best?.overlap ?? -1) else { continue }
            best = (spot, overlap)
        }
        if let best { return best.spot }
        let click = actions.last { action in
            [.click, .rightClick].contains(action.kind) && action.secondsIntoWatch >= windowStart
                && action.secondsIntoWatch <= seconds + clickAfterWordSeconds
        }
        return click.map { action in
            DottiePointedSpot(label: action.label, role: action.role ?? "thing", centerX: action.centerX, centerY: action.centerY,
                              pageTitle: action.pageTitle, placeKey: action.placeKey, placeName: action.placeName,
                              startSeconds: action.secondsIntoWatch, endSeconds: action.secondsIntoWatch)
        }
    }

    /// A finished sentence with each "this" linked to what was pointed at.
    static func remark(words: [DottieSpokenWord], spots: [DottiePointedSpot], actions: [DottieWatchedAction]) -> Remark? {
        guard let firstWord = words.first else { return nil }
        let wordTexts = words.map(\.text)
        var spokenParts: [String] = []
        var linkedSpots: [DottiePointedSpot] = []
        var missesItsThing = false
        for (index, word) in words.enumerated() {
            spokenParts.append(word.text)
            guard isPointing(at: index, in: wordTexts) else { continue }
            guard let spot = thingPointedAt(saidAt: word.seconds, spots: spots, actions: actions) else {
                if needsItsThing(at: index, in: wordTexts) { missesItsThing = true }
                continue
            }
            guard linkedSpots.last != spot else { continue }
            linkedSpots.append(spot)
            spokenParts.append("[pointing at \(spot.spokenName)]")
        }
        let plainText = withoutPrivateDetails(wordTexts.joined(separator: " "))
        let question = missesItsThing ? "You said \u{201C}\(String(plainText.prefix(120)))\u{201D}. What were you pointing at?" : nil
        return Remark(text: withoutPrivateDetails(spokenParts.joined(separator: " ")), seconds: firstWord.seconds,
                      spots: linkedSpots, question: question)
    }

    // MARK: Private details

    private static let privatePatterns: [(pattern: String, replacement: String)] = [
        (#"\b\d[\d\-/. ]{4,}\d\b"#, "(private number)"),
        (#"(?i)\b(?:january|february|march|april|may|june|july|august|september|october|november|december)\s+\d{1,2}(?:st|nd|rd|th)?,?\s+\d{4}\b"#, "(private date)"),
        (#"(?i)\b(password|passcode|pin)\s+(?:is|:)\s+.*$"#, "$1 is (not kept)")
    ]

    /// Spoken numbers, birth dates and passwords never reach the model.
    static func withoutPrivateDetails(_ text: String) -> String {
        privatePatterns.reduce(text) { cleanedText, rule in
            cleanedText.replacingOccurrences(of: rule.pattern, with: rule.replacement, options: .regularExpression)
        }
    }

    // MARK: Remarks beside the actions

    /// The watched actions with each remark put in where it was said. A rest
    /// on something being talked about isn't a step, only pointing, unless
    /// it's a menu (those open while the mouse is over them).
    static func actions(_ actions: [DottieWatchedAction], adding remarks: [Remark]) -> [DottieWatchedAction] {
        let pointedLabels = Set(remarks.flatMap(\.spots).map(\.label).filter { !$0.isEmpty })
        var merged = actions.filter { action in
            action.kind != .hover || !pointedLabels.contains(action.label) || (action.role ?? "").lowercased().contains("menu")
        }
        for remark in remarks {
            let position = merged.firstIndex { $0.secondsIntoWatch > remark.seconds } ?? merged.count
            let nearestAction = position > 0 ? merged[position - 1] : merged.first
            var narration = DottieWatchedAction(kind: .narration, label: "", text: remark.text)
            if let spot = remark.spots.first(where: { !$0.placeKey.isEmpty }) {
                narration.pageTitle = spot.pageTitle
                narration.placeKey = spot.placeKey
                narration.placeName = spot.placeName
            } else if let nearestAction {
                narration.pageTitle = nearestAction.pageTitle
                narration.placeKey = nearestAction.placeKey
                narration.placeName = nearestAction.placeName
            }
            narration.secondsIntoWatch = remark.seconds
            merged.insert(narration, at: position)
        }
        return merged
    }

    private static let spokenStops: Set<String> = [
        "done", "i'm done", "im done", "i am done", "we're done", "all done", "done teaching", "i'm done teaching", "im done teaching",
        "stop watching", "that's it", "thats it", "that's all", "thats all", "end of lesson", "end of the lesson", "the lesson is over"
    ]

    /// "Done teaching" said out loud, with no shortcut held. Only a whole
    /// sentence counts: "that's the end date" is part of the lesson.
    static func endsTheLesson(_ spokenText: String) -> Bool {
        var text = spokenText.lowercased().replacingOccurrences(of: "\u{2019}", with: "'")
            .trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        for opening in ["okay ", "ok ", "alright ", "and ", "okay, ", "ok, "] where text.hasPrefix(opening) {
            text = String(text.dropFirst(opening.count))
        }
        for closing in [" dottie", ", dottie"] where text.hasSuffix(closing) {
            text = String(text.dropLast(closing.count)).trimmingCharacters(in: CharacterSet(charactersIn: " ,"))
        }
        return spokenStops.contains(text)
    }

    // MARK: What to ask

    /// The few questions a lesson ends with: what "this" was, then what
    /// the model couldn't work out.
    static func questions(remarks: [Remark], fromModel modelQuestions: [String]) -> [String] {
        var seenQuestions = Set<String>()
        return Array((remarks.compactMap(\.question) + modelQuestions)
            .filter { !$0.isEmpty && seenQuestions.insert($0.lowercased()).inserted }
            .prefix(maximumQuestions))
    }

    /// Added to the watcher's instructions for a lesson.
    static let lessonInstructions = """
    This was a lesson: the user explained out loud while pointing, so the NOTE lines are their spoken words, and "[pointing at the button “Save”]" says what the mouse was on at that word. Trust what they said about a control over your own guess, and put it in key_controls, interface_notes or the task's done_when. Speech recognition mishears names: when a spoken name and a name on the screen sound alike, use the one on the screen.
    Also add "questions": up to 3 short questions for the user, only about something the task can't be done right without and that the lesson left unclear (which of two buttons, what to do when a box is empty). An empty list is fine.
    """
}

/// A lesson the user gave, read back in Home → Apps she knows until they
/// say it's right.
struct DottieLesson: Codable, Identifiable, Equatable {
    struct Question: Codable, Identifiable, Equatable {
        var id = UUID()
        let text: String
    }

    var id = UUID()
    let taughtAt: Date
    let name: String
    let appName: String
    /// The sites and apps it was taught in.
    let places: [String]
    let summary: String
    let taskNames: [String]
    var questions: [Question]
    /// A request to try it with, from the lesson's own example.
    let testRequest: String
}

enum DottieLessonPlan {
    static let maximumLessons = 12

    /// The newest lesson replaces an older one of the same name and app.
    static func lessons(_ lessons: [DottieLesson], adding lesson: DottieLesson) -> [DottieLesson] {
        let otherLessons = lessons.filter {
            $0.name.caseInsensitiveCompare(lesson.name) != .orderedSame || $0.appName.caseInsensitiveCompare(lesson.appName) != .orderedSame
        }
        return Array((otherLessons + [lesson]).suffix(maximumLessons))
    }

    /// What Dottie says when a lesson ends.
    static func recap(_ lesson: DottieLesson) -> String {
        var text = lesson.summary
        switch lesson.questions.count {
        case 0: break
        case 1: text += " One question: \(lesson.questions[0].text)"
        default: text += " I have \(lesson.questions.count) questions."
        }
        return text + " Check it in Home, under Apps she knows, and let me try it once while you watch."
    }

    /// An answered question as a tip for the lesson's tasks.
    static func tip(question: String, answer: String) -> String {
        String("\(question) The user says: \(answer)".prefix(240))
    }
}
