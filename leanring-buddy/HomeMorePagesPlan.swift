//
//  HomeMorePagesPlan.swift
//  leanring-buddy
//
//  The pure parts of the pages under More in Home's sidebar
//  (design/figma-builder/src/92-more.js, 93-more-work.js, 94-more-home.js,
//  94b-more-you.js): which pages live under More and when it's open, a
//  project's PROJECT.md checklist and the lines under each project, the
//  line under each replay and meeting, short day labels, hidden keys and
//  counts. Kept apart from the views so they can be tested. Foundation only.
//

import Foundation

enum HomeMorePagesPlan {

    // MARK: - Sidebar

    /// The pages under More, top to bottom (`MORE_PAGES` in 35-home-kit.js).
    /// Admin is last and only once the secret phrase unlocked it.
    /// Pages of the extra features are left out while those are hidden.
    static func morePageTitles(adminIsUnlocked: Bool, hiddenPageTitles: Set<String> = []) -> [String] {
        let pageTitles = ["Projects", "Code", "Pictures", "Smart Replays", "Smart Home", "Brain", "Meetings", "Phone", "Profile"]
            .filter { !hiddenPageTitles.contains($0) }
        return adminIsUnlocked ? pageTitles + ["Admin"] : pageTitles
    }

    /// More is open while one of its pages is showing, or while the user
    /// opened it themselves; it closes again when they go back to a page
    /// above it (design/README.md: "closed unless one of those pages is
    /// showing").
    static func moreIsOpen(selectedPageIsUnderMore: Bool, userOpenedMore: Bool) -> Bool {
        selectedPageIsUnderMore || userOpenedMore
    }

    // MARK: - Projects

    struct ChecklistItem: Equatable {
        let text: String
        let isDone: Bool
    }

    /// The to-do list in a project's PROJECT.md: Markdown task lines
    /// ("- [x] Page layout", "* [ ] Booking form"), in order.
    static func projectChecklist(fromNotes notesText: String) -> [ChecklistItem] {
        var checklistItems: [ChecklistItem] = []
        for rawLine in notesText.split(whereSeparator: \.isNewline) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            guard line.hasPrefix("- [") || line.hasPrefix("* [") else { continue }
            let afterBullet = line.dropFirst(2)
            guard afterBullet.count >= 3 else { continue }
            let boxMark = afterBullet[afterBullet.index(after: afterBullet.startIndex)]
            let closingBracket = afterBullet[afterBullet.index(afterBullet.startIndex, offsetBy: 2)]
            guard closingBracket == "]" else { continue }
            let itemText = afterBullet.dropFirst(3).trimmingCharacters(in: .whitespaces)
            guard !itemText.isEmpty else { continue }
            switch boxMark {
            case "x", "X": checklistItems.append(ChecklistItem(text: itemText, isDone: true))
            case " ": checklistItems.append(ChecklistItem(text: itemText, isDone: false))
            default: continue
            }
        }
        return checklistItems
    }

    /// "4 done · 2 left", "All 6 done", or nil for no checklist.
    static func checklistSummary(_ checklistItems: [ChecklistItem]) -> String? {
        guard !checklistItems.isEmpty else { return nil }
        let doneCount = checklistItems.filter(\.isDone).count
        let leftCount = checklistItems.count - doneCount
        if leftCount == 0 { return "All \(doneCount) done" }
        return "\(doneCount) done · \(leftCount) left"
    }

    /// "1 file", "6 files".
    static func fileCountText(_ fileCount: Int) -> String {
        fileCount == 1 ? "1 file" : "\(fileCount) files"
    }

    /// The line under a project's name: what it is and how many files
    /// ("One-page site for a cat café · 6 files").
    static func projectSubtitle(summary: String, fileCount: Int) -> String {
        let trimmedSummary = summary.trimmingCharacters(in: .whitespacesAndNewlines)
        let filesText = fileCountText(fileCount)
        return trimmedSummary.isEmpty ? filesText : "\(trimmedSummary) · \(filesText)"
    }

    /// Who last worked on a project and when ("Tester · Today, 21:22"),
    /// or just when, when no Dot has.
    static func workedOnLine(helperName: String?, updatedAt: Date, now: Date, calendar: Calendar = .current) -> String {
        let whenText = shortDayLabel(for: updatedAt, now: now, calendar: calendar, includesTimeToday: true)
        guard let helperName, !helperName.isEmpty else { return whenText }
        return "\(helperName) · \(whenText)"
    }

    // MARK: - Days and times

    /// "Today, 21:22" (or "Today"), "Yesterday", "Monday" within the week,
    /// "5 Nov" this year, "5 Nov 2025" before.
    static func shortDayLabel(for date: Date, now: Date, calendar: Calendar = .current, includesTimeToday: Bool = false) -> String {
        let timeFormatter = DateFormatter()
        timeFormatter.calendar = calendar
        timeFormatter.timeZone = calendar.timeZone
        timeFormatter.dateFormat = "HH:mm"
        if calendar.isDate(date, inSameDayAs: now) {
            return includesTimeToday ? "Today, \(timeFormatter.string(from: date))" : "Today"
        }
        let startOfToday = calendar.startOfDay(for: now)
        let startOfThatDay = calendar.startOfDay(for: date)
        let daysAgo = calendar.dateComponents([.day], from: startOfThatDay, to: startOfToday).day ?? 0
        let dayFormatter = DateFormatter()
        dayFormatter.calendar = calendar
        dayFormatter.timeZone = calendar.timeZone
        dayFormatter.locale = Locale(identifier: "en_GB")
        if daysAgo == 1 { return "Yesterday" }
        if daysAgo > 1 && daysAgo < 7 {
            dayFormatter.dateFormat = "EEEE"
            return dayFormatter.string(from: date)
        }
        let sameYear = calendar.component(.year, from: date) == calendar.component(.year, from: now)
        dayFormatter.dateFormat = sameYear ? "d MMM" : "d MMM yyyy"
        return dayFormatter.string(from: date)
    }

    /// A timeline day heading: "Today", "Yesterday", or "Monday, 7 Dec".
    static func timelineDayHeading(for date: Date, now: Date, calendar: Calendar = .current) -> String {
        if calendar.isDate(date, inSameDayAs: now) { return "Today" }
        let daysAgo = calendar.dateComponents([.day], from: calendar.startOfDay(for: date), to: calendar.startOfDay(for: now)).day ?? 0
        if daysAgo == 1 { return "Yesterday" }
        let dayFormatter = DateFormatter()
        dayFormatter.calendar = calendar
        dayFormatter.timeZone = calendar.timeZone
        dayFormatter.locale = Locale(identifier: "en_GB")
        let sameYear = calendar.component(.year, from: date) == calendar.component(.year, from: now)
        dayFormatter.dateFormat = sameYear ? "EEEE, d MMM" : "EEEE, d MMM yyyy"
        return dayFormatter.string(from: date)
    }

    // MARK: - Smart Replays

    /// The line under a replay in the list: "4 steps · 2 runs · 3 days ago",
    /// "1 step · Never run".
    static func replaySubtitle(stepCount: Int, runCount: Int, lastRunAt: Date?, now: Date, calendar: Calendar = .current) -> String {
        let stepsText = stepCount == 1 ? "1 step" : "\(stepCount) steps"
        guard runCount > 0 else { return "\(stepsText) · Never run" }
        let runsText = runCount == 1 ? "1 run" : "\(runCount) runs"
        guard let lastRunAt else { return "\(stepsText) · \(runsText)" }
        return "\(stepsText) · \(runsText) · \(relativeAgo(from: lastRunAt, now: now, calendar: calendar))"
    }

    /// "just now", "5 minutes ago", "3 hours ago", "yesterday", "3 days ago", "2 weeks ago", "5 Nov".
    static func relativeAgo(from date: Date, now: Date, calendar: Calendar = .current) -> String {
        let secondsAgo = now.timeIntervalSince(date)
        if secondsAgo < 60 { return "just now" }
        if secondsAgo < 3600 {
            let minutes = Int(secondsAgo / 60)
            return minutes == 1 ? "1 minute ago" : "\(minutes) minutes ago"
        }
        if calendar.isDate(date, inSameDayAs: now) {
            let hours = Int(secondsAgo / 3600)
            return hours == 1 ? "1 hour ago" : "\(hours) hours ago"
        }
        let daysAgo = calendar.dateComponents([.day], from: calendar.startOfDay(for: date), to: calendar.startOfDay(for: now)).day ?? 0
        if daysAgo <= 1 { return "yesterday" }
        if daysAgo < 7 { return "\(daysAgo) days ago" }
        if daysAgo < 35 {
            let weeks = daysAgo / 7
            return weeks == 1 ? "1 week ago" : "\(weeks) weeks ago"
        }
        return shortDayLabel(for: date, now: now, calendar: calendar)
    }

    // MARK: - Keys and tokens

    /// How a key or token shows on a page: never the key itself, only
    /// whether one is set (design/README.md: "Keys are never shown").
    static func hiddenSecretText(isSet: Bool) -> String {
        isSet ? "set ••••" : "not set"
    }

    // MARK: - Meetings

    /// The line under a saved meeting: "Today, 10:00 · 42 min · 3 action items".
    static func meetingSubtitle(startedAt: Date, durationSeconds: TimeInterval?, actionItemCount: Int?, now: Date, calendar: Calendar = .current) -> String {
        var parts = [shortDayLabel(for: startedAt, now: now, calendar: calendar, includesTimeToday: true)]
        if let durationSeconds, durationSeconds > 0 {
            parts.append("\(max(1, Int((durationSeconds / 60).rounded()))) min")
        }
        if let actionItemCount, actionItemCount > 0 {
            parts.append(actionItemCount == 1 ? "1 action item" : "\(actionItemCount) action items")
        }
        return parts.joined(separator: " · ")
    }

    /// Action items in saved meeting notes: the task lines and the bullets
    /// under an "Action items" heading.
    static func actionItemCount(inMeetingNotes notesText: String) -> Int {
        var count = 0
        var isInsideActionItems = false
        for rawLine in notesText.split(whereSeparator: \.isNewline) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("#") {
                isInsideActionItems = line.lowercased().contains("action item")
                continue
            }
            let isBullet = line.hasPrefix("- ") || line.hasPrefix("* ")
            if isBullet && (isInsideActionItems || line.hasPrefix("- [ ]") || line.hasPrefix("- [x]")) {
                count += 1
            }
        }
        return count
    }

    /// "Taking notes · 12:48" from the seconds since the meeting started.
    static func meetingTimerText(elapsedSeconds: TimeInterval) -> String {
        let totalSeconds = max(0, Int(elapsedSeconds))
        let hours = totalSeconds / 3600
        let minutes = (totalSeconds % 3600) / 60
        let seconds = totalSeconds % 60
        if hours > 0 { return String(format: "%d:%02d:%02d", hours, minutes, seconds) }
        return String(format: "%d:%02d", minutes, seconds)
    }

    // MARK: - Profile and Admin

    /// "37,030 XP · 770 to level 36".
    static func experienceLine(totalExperience: Int, experienceToNextLevel: Int, nextLevel: Int) -> String {
        let numberFormatter = NumberFormatter()
        numberFormatter.numberStyle = .decimal
        numberFormatter.locale = Locale(identifier: "en_US")
        let totalText = numberFormatter.string(from: NSNumber(value: totalExperience)) ?? "\(totalExperience)"
        let remainingText = numberFormatter.string(from: NSNumber(value: max(0, experienceToNextLevel))) ?? "\(experienceToNextLevel)"
        return "\(totalText) XP · \(remainingText) to level \(nextLevel)"
    }

    /// "0 characters", "1 character", "1,204 characters".
    static func characterCountText(_ characterCount: Int) -> String {
        let numberFormatter = NumberFormatter()
        numberFormatter.numberStyle = .decimal
        numberFormatter.locale = Locale(identifier: "en_US")
        let countText = numberFormatter.string(from: NSNumber(value: characterCount)) ?? "\(characterCount)"
        return characterCount == 1 ? "1 character" : "\(countText) characters"
    }

    // MARK: - Brain

    struct FactCard: Equatable {
        let title: String
        let lines: [String]
    }

    /// The notes about the user as cards (brainKnowsPage): each Markdown
    /// heading starts a card, its bullets and lines are the card's facts.
    /// Lines before any heading go on an "About you" card.
    static func factCards(fromProfile profileText: String) -> [FactCard] {
        var cards: [FactCard] = []
        var currentTitle = "About you"
        var currentLines: [String] = []
        func closeCurrentCard() {
            if !currentLines.isEmpty { cards.append(FactCard(title: currentTitle, lines: currentLines)) }
            currentLines = []
        }
        for rawLine in profileText.split(whereSeparator: \.isNewline) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if line.isEmpty { continue }
            if line.hasPrefix("#") {
                closeCurrentCard()
                let headingText = line.drop { $0 == "#" }.trimmingCharacters(in: .whitespaces)
                currentTitle = headingText.isEmpty ? "Notes" : headingText
                continue
            }
            var factText = line
            for bulletPrefix in ["- ", "* ", "• "] where factText.hasPrefix(bulletPrefix) {
                factText = String(factText.dropFirst(bulletPrefix.count))
            }
            factText = factText.trimmingCharacters(in: .whitespaces)
            if !factText.isEmpty { currentLines.append(factText) }
        }
        closeCurrentCard()
        return cards
    }

    /// The notes without one card's heading and its facts ("Forget" on a
    /// card). The "About you" card made from lines before any heading takes
    /// those lines away.
    static func profileRemovingCard(titled cardTitle: String, from profileText: String) -> String {
        var keptLines: [String] = []
        var currentTitle = "About you"
        for rawLine in profileText.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("#") {
                let headingText = line.drop { $0 == "#" }.trimmingCharacters(in: .whitespaces)
                currentTitle = headingText.isEmpty ? "Notes" : headingText
            }
            if currentTitle != cardTitle { keptLines.append(rawLine) }
        }
        return keptLines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    struct ToolServerSummary: Equatable {
        let name: String
        /// What runs it, never a key: the command and its package, or the
        /// address's host.
        let runsText: String
        /// Whether a key, token or header is set for it.
        let hasSecret: Bool
    }

    /// The MCP servers in the brain's JSON as rows (brainToolsPage): name,
    /// what runs it and whether a key is set. Keys, tokens, headers and
    /// environment values are never part of the text.
    static func toolServerSummaries(fromJSON jsonText: String) -> [ToolServerSummary] {
        guard let jsonData = jsonText.data(using: .utf8),
              let rootObject = try? JSONSerialization.jsonObject(with: jsonData) as? [String: Any] else { return [] }
        let serversObject = (rootObject["mcpServers"] as? [String: Any]) ?? (rootObject["servers"] as? [String: Any]) ?? [:]
        return serversObject.keys.sorted().compactMap { serverName in
            guard let serverSettings = serversObject[serverName] as? [String: Any] else { return nil }
            let environmentValues = serverSettings["env"] as? [String: Any] ?? [:]
            let headerValues = serverSettings["headers"] as? [String: Any] ?? [:]
            let argumentList = (serverSettings["args"] as? [Any])?.compactMap { $0 as? String } ?? []
            let secretWords = ["key", "token", "secret", "password", "bearer", "auth"]
            let argumentsMentionSecret = argumentList.contains { argument in
                secretWords.contains { argument.lowercased().contains($0) }
            }
            let hasSecret = !environmentValues.isEmpty || !headerValues.isEmpty || argumentsMentionSecret
            var runsText = ""
            if let addressText = (serverSettings["url"] as? String) ?? (serverSettings["serverUrl"] as? String),
               let address = URL(string: addressText), let host = address.host {
                runsText = host
            } else if let commandText = serverSettings["command"] as? String {
                let commandName = (commandText as NSString).lastPathComponent
                runsText = [commandName, packageArgument(in: argumentList, secretWords: secretWords)].compactMap { $0 }.joined(separator: " ")
            }
            return ToolServerSummary(name: serverName, runsText: runsText, hasSecret: hasSecret)
        }
    }

    /// The first argument that names what runs ("-y mcp-remote" →
    /// mcp-remote). Flags are skipped, the value after a flag that talks
    /// about a key is skipped, and anything that looks like a key itself
    /// (sk-…, ghp_…, a long run with no dots or slashes) is never picked.
    private static func packageArgument(in argumentList: [String], secretWords: [String]) -> String? {
        var skipsNextArgument = false
        for argument in argumentList {
            if skipsNextArgument {
                skipsNextArgument = false
                continue
            }
            let lowercasedArgument = argument.lowercased()
            if argument.hasPrefix("-") {
                if secretWords.contains(where: lowercasedArgument.contains) && !argument.contains("=") {
                    skipsNextArgument = true
                }
                continue
            }
            if secretWords.contains(where: lowercasedArgument.contains) { continue }
            let looksLikeKey = ["sk-", "ghp_", "gho_", "xox", "pk_", "rk_"].contains(where: lowercasedArgument.hasPrefix)
                || (argument.count >= 20 && !argument.contains(".") && !argument.contains("/") && !argument.contains("@"))
            if looksLikeKey { continue }
            return argument
        }
        return nil
    }

    /// The line under a tool's name: "npx mcp-remote · key set ••••".
    static func toolServerSubtitle(_ summary: ToolServerSummary) -> String {
        let parts = [summary.runsText, summary.hasSecret ? "key \(hiddenSecretText(isSet: true))" : nil]
        return parts.compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
    }

    // MARK: - Phone

    /// "Telegram · paired · last message 2 min ago", or without the last
    /// message when none came yet.
    static func pairedPhoneSubtitle(lastMessageAt: Date?, now: Date) -> String {
        guard let lastMessageAt else { return "Telegram · paired" }
        let minutesAgo = Int(now.timeIntervalSince(lastMessageAt) / 60)
        let agoText: String
        if minutesAgo < 1 {
            agoText = "just now"
        } else if minutesAgo < 60 {
            agoText = "\(minutesAgo) min ago"
        } else if minutesAgo < 60 * 24 {
            agoText = "\(minutesAgo / 60) h ago"
        } else {
            agoText = "\(minutesAgo / (60 * 24)) d ago"
        }
        return "Telegram · paired · last message \(agoText)"
    }
}
