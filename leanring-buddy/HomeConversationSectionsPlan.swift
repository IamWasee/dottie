//
//  HomeConversationSectionsPlan.swift
//  leanring-buddy
//
//  The pure parts of the three pages nested under Conversation (design
//  step 3, 90-apps-she-knows.js and 91-notes-connections.js): the lines
//  under each app and task in Apps she knows, the titles, previews and
//  groups of the cards in Notes and drawings, and what each connected app
//  says in Connections. Kept apart from the views so they can be tested.
//

import Foundation

enum HomeConversationSectionsPlan {
    // MARK: - Apps she knows

    /// A colour family for a site's tile (an app shows its own icon), the
    /// same every time for the same name. `hashValue` changes per launch,
    /// so the letters are added up instead.
    static func tileColourFamilyIndex(forName name: String, familyCount: Int = 10) -> Int {
        guard familyCount > 0 else { return 0 }
        let letterTotal = name.lowercased().unicodeScalars.reduce(0) { total, scalar in total + Int(scalar.value) }
        return letterTotal % familyCount
    }

    /// "Today", "Yesterday", else the day and month ("2 Dec"), with the year
    /// when it isn't this year.
    static func lastUsedText(_ lastUsedDate: Date?, now: Date, calendar: Calendar = .current, locale: Locale = .current) -> String {
        guard let lastUsedDate else { return "Not used yet" }
        if calendar.isDate(lastUsedDate, inSameDayAs: now) { return "Today" }
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: now), calendar.isDate(lastUsedDate, inSameDayAs: yesterday) {
            return "Yesterday"
        }
        return shortDateText(lastUsedDate, now: now, calendar: calendar, locale: locale)
    }

    /// "4 tasks · Website · Today" under an app's name in the list.
    static func appRowSubtitle(taskCount: Int, isWebsite: Bool, lastUsedText: String) -> String {
        let taskText = taskCount == 1 ? "1 task" : "\(taskCount) tasks"
        return [taskText, isWebsite ? "Website" : "Mac app", lastUsedText].joined(separator: " \u{00B7} ")
    }

    /// "9 steps · done 46 times · 96% right" beside a task.
    static func taskMetaLine(stepCount: Int, timesRun: Int, timesSucceeded: Int) -> String {
        let stepText = stepCount == 1 ? "1 step" : "\(stepCount) steps"
        guard timesRun > 0 else { return stepText + " \u{00B7} not done yet" }
        let doneText = timesRun == 1 ? "done once" : "done \(timesRun) times"
        let rightPercent = Int((Double(min(timesSucceeded, timesRun)) / Double(timesRun) * 100).rounded())
        return [stepText, doneText, "\(rightPercent)% right"].joined(separator: " \u{00B7} ")
    }

    /// The places whose name or address holds every word searched for.
    static func places(_ knownPlaces: [DottieKnownPlace], matching searchText: String) -> [DottieKnownPlace] {
        let searchWords = searchText.lowercased().split(whereSeparator: \.isWhitespace).map(String.init)
        guard !searchWords.isEmpty else { return knownPlaces }
        return knownPlaces.filter { place in
            let placeText = (place.appName + " " + place.placeKey).lowercased()
            return searchWords.allSatisfy { placeText.contains($0) }
        }
    }

    /// Most recently used first; places never used go last, by name.
    static func placesInListOrder(_ knownPlaces: [DottieKnownPlace]) -> [DottieKnownPlace] {
        knownPlaces.sorted { firstPlace, secondPlace in
            switch (firstPlace.lastSeen, secondPlace.lastSeen) {
            case let (firstDate?, secondDate?) where firstDate != secondDate: return firstDate > secondDate
            case (.some, nil): return true
            case (nil, .some): return false
            default: return firstPlace.appName.localizedCaseInsensitiveCompare(secondPlace.appName) == .orderedAscending
            }
        }
    }

    // MARK: - Notes and drawings

    /// "2026-12-03 10.42 Saturday shopping.md" → "Saturday shopping": the
    /// notes board puts the date and time first so the files sort.
    static func notesPageTitle(fromFileName fileName: String) -> String {
        var title = fileName
        if title.lowercased().hasSuffix(".md") { title = String(title.dropLast(3)) }
        let datePrefixPattern = #"^\d{4}-\d{2}-\d{2} \d{2}\.\d{2} "#
        if let datePrefixRange = title.range(of: datePrefixPattern, options: .regularExpression) {
            title.removeSubrange(datePrefixRange)
        }
        let trimmedTitle = title.trimmingCharacters(in: .whitespaces)
        return trimmedTitle.isEmpty ? "Notes" : trimmedTitle
    }

    /// The first few lines of a notes page as plain words for its card:
    /// Markdown marks, pictures, dividers and a heading that only repeats
    /// the title are left out.
    static func previewLines(fromMarkdown markdownText: String, title: String, maximumLineCount: Int = 4) -> [String] {
        var previewLines: [String] = []
        for rawLine in markdownText.components(separatedBy: .newlines) {
            var line = rawLine.trimmingCharacters(in: .whitespaces)
            if line.isEmpty || line.hasPrefix("![") || line.hasPrefix("---") || line.hasPrefix("***") { continue }
            line = line.replacingOccurrences(of: #"^(#{1,6}|[-*+]|\d+[.)])\s+"#, with: "", options: .regularExpression)
            line = line.replacingOccurrences(of: "**", with: "").replacingOccurrences(of: "`", with: "")
            line = line.trimmingCharacters(in: .whitespaces)
            if line.isEmpty { continue }
            if previewLines.isEmpty && line.caseInsensitiveCompare(title) == .orderedSame { continue }
            previewLines.append(line)
            if previewLines.count == maximumLineCount { break }
        }
        return previewLines
    }

    /// Cards are grouped as "Today" and "Earlier", as the design draws them.
    static func notesGroupTitle(writtenAt: Date, now: Date, calendar: Calendar = .current) -> String {
        calendar.isDate(writtenAt, inSameDayAs: now) ? "Today" : "Earlier"
    }

    /// "Note · 10:42" today, "Note · Yesterday" or "Note · 2 Dec" before.
    static func notesMetaLine(writtenAt: Date, timeText: String, now: Date, calendar: Calendar = .current, locale: Locale = .current) -> String {
        let whenText = calendar.isDate(writtenAt, inSameDayAs: now)
            ? timeText
            : lastUsedText(writtenAt, now: now, calendar: calendar, locale: locale)
        return "Note \u{00B7} " + whenText
    }

    // MARK: - Connections

    /// What a connected app's row says under its name, and whether its
    /// status light is green.
    static func connectionStatus(_ status: DottieToolsStore.Status, toolCount: Int) -> (text: String, isConnected: Bool) {
        switch status {
        case .connected:
            return (toolCount == 1 ? "Connected \u{00B7} 1 tool" : "Connected \u{00B7} \(toolCount) tools", true)
        case .ready:
            return ("Connected \u{00B7} starts when needed", true)
        case .starting:
            return ("Starting\u{2026}", true)
        case .off:
            return ("Not connected", false)
        case .needsKey:
            return ("Needs a key before it can connect", false)
        case .needsProgram(let programName):
            return ("Needs \(programName) to run", false)
        case .failed:
            return ("Couldn\u{2019}t connect", false)
        }
    }

    // MARK: - Shared

    private static func shortDateText(_ date: Date, now: Date, calendar: Calendar, locale: Locale) -> String {
        let dateFormatter = DateFormatter()
        dateFormatter.locale = locale
        dateFormatter.calendar = calendar
        dateFormatter.timeZone = calendar.timeZone
        let isThisYear = calendar.component(.year, from: date) == calendar.component(.year, from: now)
        dateFormatter.setLocalizedDateFormatFromTemplate(isThisYear ? "dMMM" : "dMMMyyyy")
        return dateFormatter.string(from: date)
    }
}
