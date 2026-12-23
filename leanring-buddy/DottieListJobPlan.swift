//
//  DottieListJobPlan.swift
//  leanring-buddy
//
//  Keeping a screen job's place in a list ("enter these 4 deals"). On
//  Wasee's Mac (23 Dec) the steps guessed from memory were cut off after 25,
//  which was halfway through the third deal's form. Jev then started with no
//  idea of what was typed, filled the half-done form with the first deal
//  again and got stuck. Now a list is found also when it doesn't start at 1
//  ("(2) … (3) …") or is written "Deal 1: …", a plan too long to finish is
//  never started, and what the guess did says which item comes next.
//  Foundation only, so it can be unit tested.
//

import Foundation

enum DottieListJobPlan {
    // MARK: Finding the list

    /// A list's marker in the request: "(2) " or "Deal 2: ".
    struct Marker: Equatable {
        let range: Range<String.Index>
        let number: Int
    }

    /// Numbered words that are parts of one job, not things done one by one.
    private static let wordsThatArentItems: Set<String> = ["step", "part", "phase", "page", "option", "section", "chapter", "version", "level"]

    private static let bracketMarkerExpression = try? NSRegularExpression(pattern: #"(?:^|[\s:;,])\(?(\d{1,2})\)\s"#)
    private static let namedMarkerExpression = try? NSRegularExpression(pattern: #"\b([A-Za-z]{3,})\s+#?(\d{1,2}):\s"#)

    /// The request's list markers in order, or none when there's no list of two or more.
    static func markers(in taskText: String) -> [Marker] {
        let bracketMarkers = consecutiveRun(of: markers(matching: bracketMarkerExpression, numberGroup: 1, in: taskText).map(\.marker))
        if bracketMarkers.count >= 2 { return bracketMarkers }
        let namedMarkers = markers(matching: namedMarkerExpression, numberGroup: 2, in: taskText)
        guard let firstName = namedMarkers.map(\.name).first(where: { name in
            !wordsThatArentItems.contains(name) && namedMarkers.filter { $0.name == name }.count >= 2
        }) else { return [] }
        let run = consecutiveRun(of: namedMarkers.filter { $0.name == firstName }.map(\.marker))
        return run.count >= 2 ? run : []
    }

    private static func markers(matching expression: NSRegularExpression?, numberGroup: Int, in taskText: String) -> [(name: String, marker: Marker)] {
        guard let expression else { return [] }
        return expression.matches(in: taskText, range: NSRange(taskText.startIndex..., in: taskText)).compactMap { match in
            guard let markerRange = Range(match.range, in: taskText),
                  let numberRange = Range(match.range(at: numberGroup), in: taskText),
                  let number = Int(taskText[numberRange]) else { return nil }
            let name = numberGroup > 1 ? Range(match.range(at: 1), in: taskText).map { taskText[$0].lowercased() } ?? "" : ""
            return (name: name, marker: Marker(range: markerRange, number: number))
        }
    }

    /// The markers that count up one by one, from 1 when there is a 1, else
    /// from the first marker with a next one. A stray "(5) " is left out.
    private static func consecutiveRun(of allMarkers: [Marker]) -> [Marker] {
        let startIndex = allMarkers.firstIndex { $0.number == 1 }
            ?? allMarkers.indices.first { index in
                allMarkers[(index + 1)...].contains { $0.number == allMarkers[index].number + 1 }
            }
        guard let startIndex else { return [] }
        var run = [allMarkers[startIndex]]
        for marker in allMarkers[(startIndex + 1)...] where marker.number == run[run.count - 1].number + 1 {
            run.append(marker)
        }
        return run
    }

    /// The last item without what the request says after the list ("Closing
    /// Jan 23. Work only in this window"): cut at the first sentence end
    /// that leaves it with as many comma pieces as the first item.
    static func lastItemWithoutTrailingText(_ lastItem: String, firstItem: String) -> String {
        let wantedPieceCount = firstItem.components(separatedBy: ",").count
        guard let sentenceEndExpression = try? NSRegularExpression(pattern: #"(?:\d|["”)]|[A-Za-z]{4})(\.["”]?|["”]\.)\s+(?=[A-Z])"#) else { return lastItem }
        for match in sentenceEndExpression.matches(in: lastItem, range: NSRange(lastItem.startIndex..., in: lastItem)) {
            guard let endRange = Range(match.range(at: 1), in: lastItem) else { continue }
            let shortenedItem = String(lastItem[..<endRange.lowerBound])
            if shortenedItem.components(separatedBy: ",").count == wantedPieceCount { return shortenedItem }
        }
        return lastItem
    }

    /// The request for one item alone, its details first so a cut never drops them.
    static func taskText(forItem item: String, sharedText: String) -> String {
        "This time only for: \(item). The whole job, one item at a time: \(sharedText)"
    }

    // MARK: Steps guessed from memory

    static let guessedStepsPerItem = 25
    static let maximumGuessedSteps = 250

    /// The most steps a guessed plan may have. A longer one isn't started:
    /// stopping partway leaves a half-filled form behind.
    static func guessedStepLimit(rounds: Int) -> Int {
        min(guessedStepsPerItem * max(rounds, 1), maximumGuessedSteps)
    }

    /// One step the guess did.
    struct GuessedStep: Equatable {
        enum Kind: Equatable {
            case type(String)
            case click(String)
            case keys(String)
            case wait
            case other
        }
        let kind: Kind
        let summary: String

        var isTyping: Bool {
            if case .type = kind { return true }
            return false
        }
    }

    /// Where a list job stands after the guessed steps.
    struct Progress: Equatable {
        /// Items before this one are done (1-based).
        var currentRound: Int
        var finishedRounds: [[String]]
        var movesThisRound: [String]
        /// Every item was entered: only checking is left.
        var isEverythingDone: Bool
    }

    private static let submitWords: Set<String> = ["save", "add", "submit", "create", "done", "enter", "register", "book", "send", "post"]

    static func progress(after steps: [GuessedStep], didWholePlan: Bool, items: [String]) -> Progress {
        var rounds: [[String]] = [[]]
        var hasTypedThisRound = false
        var hasSubmittedThisRound = false
        func startRound(_ round: Int) {
            while rounds.count < round { rounds.append([]) }
            hasTypedThisRound = false
            hasSubmittedThisRound = false
        }
        let comparableItems = items.map(comparableText)
        for step in steps {
            // Anything but a wait after the save belongs to the next item.
            if hasSubmittedThisRound, step.kind != .wait, rounds.count < items.count { startRound(rounds.count + 1) }
            if case .type(let typedText) = step.kind {
                let comparableTyped = comparableText(typedText)
                let matchingRounds = comparableItems.indices.filter { comparableItems[$0].contains(comparableTyped) }
                if matchingRounds.count == 1, matchingRounds[0] + 1 > rounds.count { startRound(matchingRounds[0] + 1) }
                hasTypedThisRound = true
            } else if hasTypedThisRound, submits(step) {
                hasSubmittedThisRound = true
            }
            rounds[rounds.count - 1].append(step.summary)
        }
        guard steps.contains(where: \.isTyping) else {
            return Progress(currentRound: 1, finishedRounds: [], movesThisRound: [], isEverythingDone: false)
        }
        let isLastItemOver = hasSubmittedThisRound || (didWholePlan && hasTypedThisRound)
        if isLastItemOver, rounds.count >= items.count {
            return Progress(currentRound: rounds.count, finishedRounds: Array(rounds.dropLast()), movesThisRound: rounds[rounds.count - 1], isEverythingDone: true)
        }
        if isLastItemOver { rounds.append([]) }
        return Progress(currentRound: rounds.count, finishedRounds: Array(rounds.dropLast()), movesThisRound: rounds[rounds.count - 1], isEverythingDone: false)
    }

    private static func submits(_ step: GuessedStep) -> Bool {
        switch step.kind {
        case .click(let label):
            return comparableText(label).split(separator: " ").first.map { submitWords.contains(String($0)) } ?? false
        case .keys(let keys):
            return ["return", "enter", "cmd+return", "cmd+enter", "cmd+s"].contains(keys.lowercased().replacingOccurrences(of: " ", with: ""))
        case .type, .wait, .other:
            return false
        }
    }

    /// Words and numbers only, with "$655,000" the same as "655000", and a
    /// space at both ends so only whole words match.
    static func comparableText(_ text: String) -> String {
        let withoutThousandsCommas = text.lowercased().replacingOccurrences(of: #"(?<=\d),(?=\d{3})"#, with: "", options: .regularExpression)
        let words = withoutThousandsCommas.components(separatedBy: CharacterSet.alphanumerics.inverted).filter { !$0.isEmpty }
        return " " + words.joined(separator: " ") + " "
    }

    // MARK: A job's own count

    private static let savedCountExpression = try? NSRegularExpression(
        pattern: #"\b(\d{1,4})\s*(?:of|out of|/)\s*(\d{1,4})\s+(?:[a-z]+\s+)?(?:saved|done|added|entered|created|completed?|sent|submitted|uploaded|imported)\b"#
    )

    /// Whether an answer's own count says items are missing ("1 of 4
    /// saved"). The last count in the answer is the one that stands.
    static func countSaysItemsAreMissing(in answer: String) -> Bool {
        let lowercasedAnswer = answer.lowercased()
        guard let match = savedCountExpression?.matches(in: lowercasedAnswer, range: NSRange(lowercasedAnswer.startIndex..., in: lowercasedAnswer)).last,
              let doneRange = Range(match.range(at: 1), in: lowercasedAnswer), let totalRange = Range(match.range(at: 2), in: lowercasedAnswer),
              let doneCount = Int(lowercasedAnswer[doneRange]), let totalCount = Int(lowercasedAnswer[totalRange]) else { return false }
        return doneCount < totalCount
    }
}

extension DottieJobMemory {
    /// The job's memory after the steps guessed from memory, so Jev and the
    /// step model carry on with the next item instead of starting over.
    static func afterGuess(taskText: String, steps: [DottieListJobPlan.GuessedStep], didWholePlan: Bool) -> DottieJobMemory {
        let freshMemory = DottieJobMemory(taskText: taskText)
        guard !steps.isEmpty else { return freshMemory }
        func memoryOfOneRound() -> DottieJobMemory {
            var memory = DottieJobMemory(totalRounds: 1)
            for step in steps { memory.noteMove(step.summary) }
            return memory
        }
        guard freshMemory.isRepeatedJob else { return memoryOfOneRound() }
        // "Do it 3 times" names no items, so which round it got to can't be told.
        guard let roundItems = DottieRoundReplayPlan.roundItems(in: taskText, totalRounds: freshMemory.totalRounds) else { return freshMemory }
        let progress = DottieListJobPlan.progress(after: steps, didWholePlan: didWholePlan, items: roundItems.items)
        if progress.isEverythingDone { return memoryOfOneRound() }
        var memory = freshMemory
        for finishedRound in progress.finishedRounds {
            // An item the guess skipped still counts as a round.
            for moveSummary in finishedRound.isEmpty ? ["skipped this one"] : finishedRound { memory.noteMove(moveSummary) }
            memory.finishRound()
        }
        for moveSummary in progress.movesThisRound { memory.noteMove(moveSummary) }
        return memory
    }
}
