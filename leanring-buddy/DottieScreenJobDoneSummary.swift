//
//  DottieScreenJobDoneSummary.swift
//  leanring-buddy
//
//  What Dottie says when Jev finishes a screen job alone. It was always
//  "Done.", too little when the job was a patient's record (Denise's test,
//  27 Dec). The line is made on the Mac from the steps that worked, with no
//  model call: which boxes were filled in, for whom, and the button pressed
//  at the end, or whose rounds were done. What went into a box is only said
//  for a name; a password, card or code box is never mentioned.
//

import Foundation

/// The progress card's steps while Jev does a repeated job.
enum DottieScreenJobRoundProgress {
    /// Past this many the card's bar has no room for a part per round.
    static let maximumRoundsShown = 12

    static func steps(totalRounds: Int) -> [String] {
        guard (2...maximumRoundsShown).contains(totalRounds) else { return [] }
        return (1...totalRounds).map { "Round \($0) of \(totalRounds)" }
    }
}

enum DottieScreenJobDoneSummary {
    static let plainLine = "Done."
    static let maximumLabelsSaid = 6
    static let maximumRoundsNamed = 5
    static let maximumLabelCharacters = 40

    static func line(recordedSteps: [DottieAppTaskStep], jobMemory: DottieJobMemory) -> String {
        jobMemory.isRepeatedJob ? roundsLine(jobMemory) : formLine(recordedSteps)
    }

    // MARK: One job

    private static func formLine(_ steps: [DottieAppTaskStep]) -> String {
        guard let lastFilledIndex = steps.lastIndex(where: { $0.kind == .typeIntoField }) else { return plainLine }
        let filledSteps = steps.filter { $0.kind == .typeIntoField && !isSensitive($0.label) }
        var labels: [String] = []
        for step in filledSteps {
            let label = cleaned(step.label)
            if !label.isEmpty, !labels.contains(label) { labels.append(label) }
        }
        guard !labels.isEmpty else { return plainLine }
        var line = "Done. I filled in " + listText(labels, maximumCount: maximumLabelsSaid, restNoun: "more")
        let name = nameTyped(in: filledSteps)
        if !name.isEmpty { line += " for \(name)" }
        if let lastStep = steps.last, steps.count - 1 > lastFilledIndex, lastStep.kind == .click {
            let button = cleaned(lastStep.label)
            if !button.isEmpty { line += ", then clicked \"\(button)\"" }
        }
        return line + "."
    }

    /// "Walter Pimlico" from the First Name and Last Name boxes. A box typed
    /// into twice counts once, with what went in last.
    private static func nameTyped(in steps: [DottieAppTaskStep]) -> String {
        var labelsInOrder: [String] = []
        var textByLabel: [String: String] = [:]
        for step in steps where isNameLabel(step.label) {
            let label = cleaned(step.label)
            let text = (step.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { continue }
            if textByLabel[label] == nil { labelsInOrder.append(label) }
            textByLabel[label] = text
        }
        let name = labelsInOrder.compactMap { textByLabel[$0] }.joined(separator: " ")
        return name.count <= maximumLabelCharacters * 2 ? name : ""
    }

    private static func isNameLabel(_ label: String) -> Bool {
        let words = Set(label.lowercased().split { !$0.isLetter }.map(String.init))
        return words.contains("name") && words.isDisjoint(with: ["user", "file", "login"])
    }

    static func isSensitive(_ label: String) -> Bool {
        label.range(of: #"\b(password|passcode|passphrase|pin|code|cvv|cvc|card|ssn|social security|secret|token|key)\b"#,
                    options: [.regularExpression, .caseInsensitive]) != nil
    }

    // MARK: A repeated job

    private static func roundsLine(_ jobMemory: DottieJobMemory) -> String {
        guard !jobMemory.hasRoundsLeft else { return plainLine }
        let countLine = "Done, all \(jobMemory.totalRounds)"
        let names = jobMemory.roundItems.map(startOfItem)
        guard names.count == jobMemory.totalRounds, !names.contains(where: \.isEmpty) else { return countLine + "." }
        return "\(countLine): " + listText(names, maximumCount: maximumRoundsNamed, restNoun: "more") + "."
    }

    /// "Maria Lopez" from "Maria Lopez, born 3/4/1980, Aetna"; empty when
    /// the item's start is too long to be a name or is a secret.
    private static func startOfItem(_ item: String) -> String {
        let start = item.components(separatedBy: CharacterSet(charactersIn: ",;\n")).first ?? ""
        let trimmedStart = start.trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: ".:")))
        return trimmedStart.count <= maximumLabelCharacters && !isSensitive(trimmedStart) ? trimmedStart : ""
    }

    // MARK: Words

    private static func cleaned(_ label: String) -> String {
        let trimmedLabel = label.trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: ":*")))
        return trimmedLabel.count <= maximumLabelCharacters ? trimmedLabel : ""
    }

    private static func listText(_ items: [String], maximumCount: Int, restNoun: String) -> String {
        var shownItems = Array(items.prefix(maximumCount))
        if items.count > maximumCount { shownItems.append("\(items.count - maximumCount) \(restNoun)") }
        guard shownItems.count > 1, let lastItem = shownItems.last else { return shownItems.first ?? "" }
        return shownItems.dropLast().joined(separator: ", ") + " and " + lastItem
    }
}
