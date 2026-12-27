//
//  DottieScriptCheck.swift
//  leanring-buddy
//
//  Keeps a saved task honest while it runs on the screen (safe runs, Wasee,
//  25 Dec). A saved task used to check only that the screen changed after a
//  step, so it could carry on in the wrong place without any error, and one
//  step that didn't fit threw the rest away. Here: what each step brought
//  onto the screen is kept and looked for the next time (DottieScriptLook),
//  a pop-up in the way is closed when its button only puts it off, and the
//  right person has to be on the screen before anything is saved, sent or
//  deleted for them (DottieScriptRecordCheck). Pure, so it can be unit
//  tested.
//

import Foundation

/// The names on the screen now: controls first, then the text read off it.
struct DottieScreenNames: Equatable {
    struct Name: Equatable {
        let label: String
        /// The label without counts, numbers and dates (DottieLooseLabels).
        let key: String
        let isControl: Bool
    }

    private(set) var names: [Name] = []
    private(set) var keys = Set<String>()

    static let empty = DottieScreenNames()
    /// Longer than this is a sentence or someone's data, not a name.
    static let longestName = 40

    init() {}

    init(controls: [DottieJevDriverPlan.ScreenControl], texts: [DottieJevDriverPlan.ScreenText]) {
        for control in controls { add(control.label, isControl: true) }
        for text in texts { add(text.text, isControl: false) }
    }

    private mutating func add(_ label: String, isControl: Bool) {
        guard label.count <= Self.longestName else { return }
        let key = Self.key(of: label)
        guard !key.isEmpty, keys.insert(key).inserted else { return }
        names.append(Name(label: label, key: key, isControl: isControl))
    }

    static func key(of label: String) -> String {
        DottieLooseLabels.coreWords(label).joined(separator: " ")
    }
}

/// What a step brought onto the screen: names that weren't there before it.
struct DottieScriptLook: Codable, Equatable {
    var appeared: [String]
    /// How many runs agreed on it. Seen once, some of it may be that run's
    /// own data, so it's trusted less.
    var timesSeen: Int
}

enum DottieScriptCheckPlan {
    static let minimumNames = 3
    static let maximumNames = 12
    /// From this share of the names on, the step led where it should.
    static let rightShare = 0.4
    /// Under this share, a look several runs agree on says it's another page.
    static let wrongShare = 0.2
    /// A repair is over once this much of a step's look is there.
    static let resumeShare = 0.6

    /// What the step brought, or nil when it brought too little to tell its
    /// page from another. The request's own words are left out: they're
    /// different next time.
    static func look(before: DottieScreenNames, after: DottieScreenNames, requestText: String) -> DottieScriptLook? {
        let newNames = after.names.filter { name in
            !before.keys.contains(name.key) && !DottieAppTaskPlan.textCameFromRequest(name.label, requestText: requestText)
        }
        let newControls = newNames.filter(\.isControl)
        // Text off the screen is noisier: only when controls don't say enough.
        let chosenNames = newControls.count >= minimumNames
            ? newControls
            : newControls + newNames.filter { !$0.isControl && $0.key.split(separator: " ").count <= 4 }
        guard chosenNames.count >= minimumNames else { return nil }
        return DottieScriptLook(appeared: chosenNames.prefix(maximumNames).map(\.label), timesSeen: 1)
    }

    /// The look kept after another run: what both runs saw, so one
    /// patient's own details drop out.
    static func merged(earlier: DottieScriptLook?, newest: DottieScriptLook?) -> DottieScriptLook? {
        guard let earlier else { return newest }
        guard let newest else { return earlier }
        let newestKeys = Set(newest.appeared.map(DottieScreenNames.key))
        let sharedNames = earlier.appeared.filter { newestKeys.contains(DottieScreenNames.key(of: $0)) }
        guard sharedNames.count >= minimumNames else { return newest }
        return DottieScriptLook(appeared: sharedNames, timesSeen: earlier.timesSeen + 1)
    }

    /// Whether a step of this kind can be judged by its page. What typing
    /// brings up is suggestions and results, different every time.
    static func leavesALook(_ kind: DottieAppTaskStep.Kind) -> Bool {
        switch kind {
        case .click, .doubleClick, .rightClick, .openSite, .openApp, .pressKeys, .quickMacAction, .goBack, .jevPicks: return true
        case .typeIntoField, .typeText, .searchWeb, .pressReturn, .hover, .scrollDown, .scrollUp, .scrollLeft, .scrollRight: return false
        }
    }

    static func shownShare(of look: DottieScriptLook, on screenNames: DottieScreenNames) -> Double {
        shownShare(of: look, keysOnScreen: screenNames.keys)
    }

    static func shownShare(of look: DottieScriptLook, keysOnScreen: Set<String>) -> Double {
        guard !look.appeared.isEmpty else { return 0 }
        let shownCount = look.appeared.filter { keysOnScreen.contains(DottieScreenNames.key(of: $0)) }.count
        return Double(shownCount) / Double(look.appeared.count)
    }

    enum Verdict: Equatable {
        /// Nothing to compare with (an older task, or a step that stays on its page).
        case unknown
        case right
        /// Not clearly one or the other: the run goes on as long as the next step fits.
        case unsure
        case wrong
    }

    static func verdict(expected: DottieScriptLook?, screenNames: DottieScreenNames, nextTargetIsShown: Bool) -> Verdict {
        guard let expected, expected.appeared.count >= minimumNames else { return .unknown }
        let share = shownShare(of: expected, on: screenNames)
        if share >= rightShare { return .right }
        // Seen in one run only: never stops a run whose next step is right there.
        if expected.timesSeen < 2 { return share == 0 && !nextTargetIsShown ? .wrong : .unsure }
        return share < wrongShare ? .wrong : .unsure
    }

    /// Another page is in front: most of what was there is gone. A menu that
    /// opened or a suggestion list leaves the page's own names in place.
    static func isAnotherPage(before: DottieScreenNames, after: DottieScreenNames) -> Bool {
        guard before.keys.count >= minimumNames else { return false }
        return before.keys.intersection(after.keys).count * 2 < before.keys.count
    }

    // MARK: Pop-ups

    /// Buttons that only put a pop-up off. "OK", "Dismiss", "Close" and
    /// "Skip" aren't here: they can accept a warning, close the page being
    /// worked on or skip a step, so those are left to Jev.
    static let putOffButtons: Set<String> = [
        "not now", "maybe later", "remind me later", "ask me later", "no thanks", "no thank you", "got it",
        "close popup", "close pop up", "close ad", "close banner", "close dialog", "reject all", "only necessary cookies",
        "continue without accepting"
    ]

    /// The button that puts away a pop-up on this screen, when there is one
    /// the task itself never presses.
    static func popUpButton(
        controls: [DottieJevDriverPlan.ScreenControl], texts: [DottieJevDriverPlan.ScreenText],
        taskSteps: [DottieAppTaskStep], alreadyPressed: Set<String>
    ) -> DottieJevDriverPlan.Move? {
        let ownLabels = Set(taskSteps.map { DottieAppMemoryPlan.comparableWords($0.label) })
        func putsOff(_ label: String) -> Bool {
            let words = DottieAppMemoryPlan.comparableWords(label)
            return putOffButtons.contains(words) && !ownLabels.contains(words) && !alreadyPressed.contains(words)
        }
        if let control = controls.first(where: { $0.kind != "text box" && putsOff($0.label) }) {
            return .clickControl(label: control.label, kind: control.kind, centerX: control.centerX, centerY: control.centerY)
        }
        guard let text = texts.first(where: { putsOff($0.text) }) else { return nil }
        return .click(label: text.text, centerX: text.centerX, centerY: text.centerY)
    }
}

/// The right person is on the screen before a saved task saves, sends or
/// deletes something for them: two patients can share a name, and a saved
/// task can fill in the wrong one's page perfectly.
enum DottieScriptRecordCheck {
    // MARK: Buttons that make it final

    private static let finalWords: Set<String> = [
        "save", "submit", "send", "create", "delete", "remove", "confirm", "pay", "post", "publish", "approve", "book"
    ]

    /// "Save", "Create New Patient", "Send message": pressing it twice does
    /// the thing twice, or does it to the wrong record.
    static func isFinalButton(_ label: String) -> Bool {
        let words = DottieAppMemoryPlan.comparableWords(label).split(separator: " ").map(String.init)
        guard let firstWord = words.first, words.count <= 5 else { return false }
        return finalWords.contains(firstWord) || (words.count <= 3 && words.contains { finalWords.contains($0) })
    }

    // MARK: Who the request is about

    /// Words a person's name comes right after.
    private static let personCues: Set<String> = ["patient", "client", "customer", "contact", "member", "employee", "student", "tenant"]
    /// Words any name comes right after, written with capitals or not
    /// (spoken requests often have none).
    private static let namedCues: Set<String> = ["named", "called"]
    private static let peopleWords: Set<String> = ["patients", "clients", "customers", "contacts", "members", "employees", "students", "tenants", "people"]
    private static let wordsAfterAName: Set<String> = [
        "with", "and", "in", "on", "to", "for", "from", "who", "whose", "born", "dob", "then", "at", "of", "as", "is", "the", "a", "an", "phone", "email"
    ]
    private static let edgePunctuation = CharacterSet(charactersIn: ",;:.!?()[]{}\"“”‘")

    /// The people a request names, as written. For a round of a list, the
    /// round's own item says who it is.
    static func people(in requestText: String, listItem: String? = nil) -> [String] {
        if let listItem {
            let firstPart = listItem.components(separatedBy: CharacterSet(charactersIn: ",;\n")).first ?? ""
            let nameWords = firstPart.split(whereSeparator: \.isWhitespace).map { $0.trimmingCharacters(in: edgePunctuation) }
            let isAboutPeople = requestText.lowercased().split { !$0.isLetter }.contains { peopleWords.contains(String($0)) }
            if isAboutPeople, (2...3).contains(nameWords.count), nameWords.allSatisfy(startsLikeAName) {
                return [nameWords.joined(separator: " ")]
            }
        }
        let rawWords = (listItem ?? requestText).split(whereSeparator: \.isWhitespace).map(String.init)
        var foundPeople: [String] = []
        for (wordIndex, rawWord) in rawWords.enumerated() {
            let word = rawWord.trimmingCharacters(in: edgePunctuation)
            let isNamedCue = namedCues.contains(word.lowercased())
            if isNamedCue || personCues.contains(word.lowercased()), rawWord.hasSuffix(":") || !endsAClause(rawWord) {
                let name = nameWords(in: rawWords, from: wordIndex + 1, allowsLowercase: isNamedCue)
                if name.count >= (isNamedCue ? 1 : 2) { foundPeople.append(name.joined(separator: " ")) }
            } else if let ownerName = possessiveName(endingAt: wordIndex, in: rawWords) {
                foundPeople.append(ownerName)
            }
        }
        var seenNames = Set<String>()
        return foundPeople.filter { seenNames.insert(DottieAppMemoryPlan.comparableWords($0)).inserted }
    }

    private static func startsLikeAName(_ word: String) -> Bool {
        guard let firstLetter = word.first, firstLetter.isUppercase else { return false }
        return word.allSatisfy { $0.isLetter || $0 == "-" || $0 == "'" || $0 == "’" || $0 == "." }
    }

    private static func endsAClause(_ rawWord: String) -> Bool {
        rawWord.last.map { ",;:!?).".contains($0) } ?? true
    }

    private static func nameWords(in rawWords: [String], from startIndex: Int, allowsLowercase: Bool) -> [String] {
        func collect(limit: Int, isNameWord: (String) -> Bool) -> [String] {
            var collected: [String] = []
            for rawWord in rawWords.dropFirst(startIndex).prefix(limit) {
                let word = withoutPossessive(rawWord.trimmingCharacters(in: edgePunctuation))
                guard isNameWord(word) else { break }
                collected.append(word)
                if endsAClause(rawWord) { break }
            }
            return collected
        }
        let capitalisedWords = collect(limit: 3, isNameWord: startsLikeAName)
        if !capitalisedWords.isEmpty || !allowsLowercase { return capitalisedWords }
        return collect(limit: 2) { word in
            word.count >= 2 && word.allSatisfy { $0.isLetter || $0 == "-" || $0 == "'" } && !wordsAfterAName.contains(word.lowercased())
        }
    }

    /// "Jane Doe's" in "add a note to Jane Doe's chart".
    private static func possessiveName(endingAt wordIndex: Int, in rawWords: [String]) -> String? {
        let lastWord = rawWords[wordIndex].trimmingCharacters(in: edgePunctuation)
        let lastName = withoutPossessive(lastWord)
        guard lastName != lastWord, startsLikeAName(lastName) else { return nil }
        // The first word of the request has a capital anyway ("Open Jane Doe's").
        var name = [lastName]
        for rawWord in rawWords[..<wordIndex].enumerated().reversed().prefix(2) {
            guard rawWord.offset > 0, !endsAClause(rawWord.element), startsLikeAName(rawWord.element),
                  !personCues.contains(rawWord.element.lowercased()) else { break }
            name.insert(rawWord.element, at: 0)
        }
        return name.count >= 2 ? name.joined(separator: " ") : nil
    }

    private static func withoutPossessive(_ word: String) -> String {
        for ending in ["'s", "’s"] where word.hasSuffix(ending) { return String(word.dropLast(ending.count)) }
        return word
    }

    // MARK: Who is on the screen

    /// How far apart (0-1000 down the screen) the parts of one name sit in a form.
    private static let sameBlockDistance = 60.0
    private static let sameRowDistance = 12.0

    static func isShown(_ person: String, texts: [DottieJevDriverPlan.ScreenText]) -> Bool {
        let nameWords = words(in: person)
        guard let firstNameWord = nameWords.first else { return true }
        let wordsByText = texts.map { (words: Set(words(in: $0.text)), centerY: $0.centerY) }
        if wordsByText.contains(where: { text in nameWords.allSatisfy { text.words.contains($0) } }) { return true }
        // First and last name in two boxes near each other.
        return wordsByText.contains { text in
            text.words.contains(firstNameWord) && nameWords.dropFirst().allSatisfy { nameWord in
                wordsByText.contains { $0.words.contains(nameWord) && abs($0.centerY - text.centerY) <= sameBlockDistance }
            }
        }
    }

    private static func words(in text: String) -> [String] {
        DottieAppMemoryPlan.comparableWords(text).split(separator: " ").map(String.init)
    }

    /// Whether these texts (what was typed, or the moves so far) hold the whole name.
    static func holdsName(_ person: String, in texts: [String]) -> Bool {
        let allWords = Set(texts.flatMap(words))
        return words(in: person).allSatisfy { allWords.contains($0) }
    }

    enum Verdict: Equatable {
        case fine
        /// The page doesn't show this person anywhere.
        case notShown(person: String)
        /// The name is there with another birth date.
        case otherBirthDate(person: String)
    }

    /// Whether a final button may be pressed for the people this request
    /// names. `movesSoFar` and `comingTexts` tell a page that isn't about
    /// them yet ("Create" opens an empty form) from the wrong page.
    static func verdict(
        people: [String], requestText: String, texts: [DottieJevDriverPlan.ScreenText],
        typedOnThisPage: [String], movesSoFar: [String], comingTexts: [String]
    ) -> Verdict {
        for person in people {
            let isOnThisPage = isShown(person, texts: texts) || holdsName(person, in: typedOnThisPage)
            if !isOnThisPage {
                let comesLater = !holdsName(person, in: movesSoFar) && words(in: person).contains { nameWord in
                    comingTexts.contains { words(in: $0).contains(nameWord) }
                }
                if comesLater { continue }
                return .notShown(person: person)
            }
        }
        // Two people can share a name: the birth date has to match too when both sides give one.
        if people.count == 1, let person = people.first, let askedBirthDate = birthDate(inRequest: requestText) {
            let shownBirthDates = birthDates(on: texts)
            if !shownBirthDates.isEmpty, !shownBirthDates.contains(askedBirthDate) { return .otherBirthDate(person: person) }
        }
        return .fine
    }

    // MARK: Several rows with one name

    enum RowChoice: Equatable {
        /// One row, or not a person's row at all.
        case asItIs
        /// Several rows, and one has the request's date or number beside it.
        case row(centerX: Double, centerY: Double)
        case unclear(rowCount: Int)
    }

    static func rowChoice(forLabel label: String, people: [String], requestText: String, texts: [DottieJevDriverPlan.ScreenText]) -> RowChoice {
        guard people.contains(where: { holdsName($0, in: [label]) }) else { return .asItIs }
        let labelWords = words(in: label)
        var rows: [DottieJevDriverPlan.ScreenText] = []
        for text in texts.sorted(by: { $0.centerY < $1.centerY }) {
            let textWords = Set(words(in: text.text))
            guard labelWords.allSatisfy({ textWords.contains($0) }) else { continue }
            if let lastRow = rows.last, text.centerY - lastRow.centerY <= sameRowDistance { continue }
            rows.append(text)
        }
        // A heading with the same name isn't a row: rows sit under each other.
        let columnRows = rows.filter { row in rows.contains { $0 != row && abs($0.centerX - row.centerX) <= 30 } }
        guard columnRows.count >= 2 else { return .asItIs }
        let askedDates = Set(dates(in: requestText))
        let askedNumbers = longNumbers(in: requestText)
        let rowsWithDetail = columnRows.filter { row in
            texts.contains { text in
                abs(text.centerY - row.centerY) <= sameRowDistance
                    && (!askedDates.isDisjoint(with: dates(in: text.text)) || !askedNumbers.isDisjoint(with: longNumbers(in: text.text)))
            }
        }
        if rowsWithDetail.count == 1, let row = rowsWithDetail.first { return .row(centerX: row.centerX, centerY: row.centerY) }
        return .unclear(rowCount: columnRows.count)
    }

    /// Record numbers: four digits or more, not part of a date.
    private static func longNumbers(in text: String) -> Set<String> {
        Set(text.split { !($0.isNumber || $0 == "/" || $0 == "-" || $0 == ".") }
            .map { $0.trimmingCharacters(in: CharacterSet(charactersIn: "/-.")) }
            .filter { $0.count >= 4 && $0.allSatisfy(\.isNumber) })
    }

    // MARK: Dates

    /// A date whatever way it's written: "02/03/1985", "1985-02-03" and
    /// "Feb 3, 1985" are the same one. Day and month aren't told apart, as
    /// a page can write them either way round.
    struct DateKey: Hashable {
        let yearInCentury: Int
        let dayAndMonth: Set<Int>
    }

    private static let monthNumbers: [String: Int] = [
        "jan": 1, "feb": 2, "mar": 3, "apr": 4, "may": 5, "jun": 6, "jul": 7, "aug": 8, "sep": 9, "oct": 10, "nov": 11, "dec": 12
    ]
    private static let numericDate = try? NSRegularExpression(pattern: #"\b(\d{1,4})[/.\-](\d{1,2})[/.\-](\d{1,4})\b"#)
    private static let monthFirstDate = try? NSRegularExpression(
        pattern: #"\b(jan|feb|mar|apr|may|jun|jul|aug|sep|oct|nov|dec)[a-z]*\.?\s+(\d{1,2})(?:st|nd|rd|th)?,?\s+(\d{4})\b"#)
    private static let dayFirstDate = try? NSRegularExpression(
        pattern: #"\b(\d{1,2})(?:st|nd|rd|th)?\s+(jan|feb|mar|apr|may|jun|jul|aug|sep|oct|nov|dec)[a-z]*\.?,?\s+(\d{4})\b"#)

    static func dates(in text: String) -> [DateKey] {
        // Most texts on a screen have no digit at all.
        guard text.contains(where: \.isNumber) else { return [] }
        let lowercasedText = text.lowercased()
        var foundDates: [DateKey] = []
        for parts in groups(of: numericDate, in: lowercasedText) {
            guard let first = Int(parts[0]), let middle = Int(parts[1]), let last = Int(parts[2]) else { continue }
            let (year, otherPart) = parts[0].count == 4 ? (first, last) : (last, first)
            guard (1...31).contains(middle), (1...31).contains(otherPart) else { continue }
            foundDates.append(DateKey(yearInCentury: year % 100, dayAndMonth: [middle, otherPart]))
        }
        for parts in groups(of: monthFirstDate, in: lowercasedText) {
            guard let month = monthNumbers[parts[0]], let day = Int(parts[1]), let year = Int(parts[2]) else { continue }
            foundDates.append(DateKey(yearInCentury: year % 100, dayAndMonth: [month, day]))
        }
        for parts in groups(of: dayFirstDate, in: lowercasedText) {
            guard let day = Int(parts[0]), let month = monthNumbers[parts[1]], let year = Int(parts[2]) else { continue }
            foundDates.append(DateKey(yearInCentury: year % 100, dayAndMonth: [month, day]))
        }
        return foundDates
    }

    private static func groups(of expression: NSRegularExpression?, in text: String) -> [[String]] {
        guard let expression else { return [] }
        return expression.matches(in: text, range: NSRange(text.startIndex..., in: text)).compactMap { match in
            let parts = (1..<match.numberOfRanges).compactMap { Range(match.range(at: $0), in: text).map { String(text[$0]) } }
            return parts.count == 3 ? parts : nil
        }
    }

    private static func saysBirth(_ text: String) -> Bool {
        let textWords = words(in: text)
        return textWords.contains { ["dob", "born", "birth", "birthdate", "birthday"].contains($0) }
    }

    static func birthDate(inRequest requestText: String) -> DateKey? {
        guard saysBirth(requestText) else { return nil }
        let requestDates = Set(dates(in: requestText))
        return requestDates.count == 1 ? requestDates.first : nil
    }

    private static func birthDates(on texts: [DottieJevDriverPlan.ScreenText]) -> Set<DateKey> {
        var shownDates = Set<DateKey>()
        for text in texts where saysBirth(text.text) {
            let ownDates = dates(in: text.text)
            shownDates.formUnion(ownDates.isEmpty
                ? texts.filter { abs($0.centerY - text.centerY) <= sameRowDistance }.flatMap { dates(in: $0.text) }
                : ownDates)
        }
        return shownDates
    }

    // MARK: Asking

    enum PressCheck: Equatable {
        case goAhead(DottieJevDriverPlan.Move)
        /// Pressed only when the user says yes.
        case askFirst(question: String, person: String)
        /// The user says which row, and Jev finds it.
        case askWhichRow(question: String, person: String)
    }

    /// What to do about a saved click before it's made: go ahead, on the
    /// row that is this person's, or ask first.
    static func pressCheck(
        _ move: DottieJevDriverPlan.Move, people: [String], requestText: String, texts: [DottieJevDriverPlan.ScreenText],
        typedOnThisPage: [String], movesSoFar: [String], comingTexts: [String]
    ) -> PressCheck {
        guard !people.isEmpty else { return .goAhead(move) }
        let label: String
        let clickedY: Double
        switch move {
        case .click(let clickLabel, _, let centerY), .clickControl(let clickLabel, _, _, let centerY), .doubleClick(let clickLabel, _, let centerY):
            label = clickLabel
            clickedY = centerY
        default:
            return .goAhead(move)
        }
        switch rowChoice(forLabel: label, people: people, requestText: requestText, texts: texts) {
        case .asItIs:
            break
        case .row(let centerX, let centerY):
            guard abs(centerY - clickedY) > sameRowDistance else { return .goAhead(move) }
            if case .doubleClick = move { return .goAhead(.doubleClick(label: label, centerX: centerX, centerY: centerY)) }
            return .goAhead(.click(label: label, centerX: centerX, centerY: centerY))
        case .unclear(let rowCount):
            return .askWhichRow(question: "I see \(rowCount) rows for \(label). Which one do you mean?", person: label)
        }
        guard isFinalButton(label) else { return .goAhead(move) }
        let recordVerdict = verdict(people: people, requestText: requestText, texts: texts, typedOnThisPage: typedOnThisPage,
                                    movesSoFar: movesSoFar, comingTexts: comingTexts)
        switch recordVerdict {
        case .fine: return .goAhead(move)
        case .notShown(let person), .otherBirthDate(let person):
            guard let pressQuestion = question(for: recordVerdict, buttonLabel: label) else { return .goAhead(move) }
            return .askFirst(question: pressQuestion, person: person)
        }
    }

    static func question(for verdict: Verdict, buttonLabel: String) -> String? {
        switch verdict {
        case .fine: return nil
        case .notShown(let person):
            return "I'm about to press “\(buttonLabel)”, but I can't see \(person) on this page. Should I press it?"
        case .otherBirthDate(let person):
            return "I'm about to press “\(buttonLabel)”. This page says \(person), but with another birth date than you gave me. Should I press it?"
        }
    }

    /// The first time Dottie does a lesson herself, she asks before the
    /// button that makes it final. Nil for any other button.
    static func questionBeforeFirstTry(taskName: String, buttonLabel: String) -> String? {
        guard isFinalButton(buttonLabel) else { return nil }
        return "This is my first time doing \u{201C}\(taskName)\u{201D} on my own. Does everything look right? Should I press \u{201C}\(buttonLabel)\u{201D}?"
    }

    static func saysYes(_ answer: String) -> Bool {
        let answerWords = words(in: answer)
        let noWords: Set<String> = ["no", "nope", "don", "dont", "not", "wrong", "stop", "wait", "deny", "cancel"]
        guard !answerWords.contains(where: noWords.contains) else { return false }
        let yesWords: Set<String> = ["yes", "yeah", "yep", "yup", "sure", "ok", "okay", "right", "correct", "go", "press", "do", "allow"]
        return answerWords.contains(where: yesWords.contains)
    }
}
