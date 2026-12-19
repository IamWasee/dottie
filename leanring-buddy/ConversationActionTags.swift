//
//  ConversationActionTags.swift
//  leanring-buddy
//
//  The small tags under Dottie's messages in Home → Conversation that say
//  what she did ("Opened youtube.com", "Screen job", "Started a Dot"),
//  made from the tools her answer called, plus the page's day dividers and
//  the "Voice · 10:42" line under each message (design step 3,
//  40-conversation.js). Foundation only, so it can be unit tested.
//

import Foundation

/// One tag under Dottie's message: a few words and an SF Symbol.
struct ConversationActionTag: Codable, Equatable, Hashable {
    let title: String
    let systemImageName: String
}

/// A tool call that worked while Dottie answered, kept until the exchange
/// is saved. `detail` is the one thing its tag names, like a site's address.
struct ConversationToolCallRecord: Equatable {
    let functionName: String
    let detail: String?
}

enum ConversationActionTagPlan {
    /// More than three tags under one message reads as a log, not a summary.
    static let maximumTagsPerMessage = 3

    static let screenJobTag = ConversationActionTag(title: "Screen job", systemImageName: "cursorarrow.click.2")
    static let doneOnTheMacTag = ConversationActionTag(title: "Done on your Mac", systemImageName: "bolt")

    /// The record for one tool call, or nil when it shows no tag: it failed,
    /// it only looked something up, or it isn't a tool Dottie names. A
    /// use_tool call is recorded as the tool it ran.
    static func toolCallRecord(functionName: String, arguments: [String: Any], response: [String: Any]) -> ConversationToolCallRecord? {
        guard response["error"] == nil else { return nil }
        var resolvedFunctionName = functionName
        var resolvedArguments = arguments
        if functionName == "use_tool" {
            guard let innerFunctionName = (arguments["name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !innerFunctionName.isEmpty else { return nil }
            resolvedFunctionName = innerFunctionName
            resolvedArguments = innerArguments(from: arguments["arguments_json"])
        }
        let detail = detailForTag(functionName: resolvedFunctionName, arguments: resolvedArguments)
        guard tag(forFunctionName: resolvedFunctionName, detail: detail) != nil else { return nil }
        return ConversationToolCallRecord(functionName: resolvedFunctionName, detail: detail)
    }

    /// The tags for one answer, in the order its tools ran, each once, at most three.
    static func tags(for toolCallRecords: [ConversationToolCallRecord]) -> [ConversationActionTag] {
        var tagsInOrder: [ConversationActionTag] = []
        for toolCallRecord in toolCallRecords {
            guard let actionTag = tag(forFunctionName: toolCallRecord.functionName, detail: toolCallRecord.detail),
                  !tagsInOrder.contains(actionTag) else { continue }
            tagsInOrder.append(actionTag)
            if tagsInOrder.count == maximumTagsPerMessage { break }
        }
        return tagsInOrder
    }

    /// What each tool that does something shows. Tools that only look
    /// things up (find_tool, list_helpers, recall_memory, read_closely…)
    /// show nothing: the answer itself says what was found.
    static func tag(forFunctionName functionName: String, detail: String?) -> ConversationActionTag? {
        switch functionName {
        case "do_task_on_screen":
            return screenJobTag
        case "start_helper", "start_team":
            return ConversationActionTag(title: "Started a Dot", systemImageName: "circle.hexagongrid")
        case "open_url":
            if let detail { return ConversationActionTag(title: "Opened \(detail)", systemImageName: "safari") }
            return ConversationActionTag(title: "Opened a page", systemImageName: "safari")
        case "quick_mac_action":
            return doneOnTheMacTag
        case "run_applescript", "run_shortcut":
            return ConversationActionTag(title: "Ran a script", systemImageName: "applescript")
        case "browser":
            return ConversationActionTag(title: "Used your browser", systemImageName: "globe")
        case "use_app_tool":
            if let detail { return ConversationActionTag(title: "Used \(detail)", systemImageName: "puzzlepiece.extension") }
            return ConversationActionTag(title: "Used a connected app", systemImageName: "puzzlepiece.extension")
        case "click_on_screen":
            return ConversationActionTag(title: "Clicked", systemImageName: "cursorarrow.click")
        case "type_text":
            return ConversationActionTag(title: "Typed", systemImageName: "character.cursor.ibeam")
        case "press_keys":
            return ConversationActionTag(title: "Pressed keys", systemImageName: "keyboard")
        case "add_reminder":
            return ConversationActionTag(title: "Added a reminder", systemImageName: "checklist")
        case "add_calendar_event":
            return ConversationActionTag(title: "Added to Calendar", systemImageName: "calendar.badge.plus")
        case "copy_to_clipboard":
            return ConversationActionTag(title: "Copied", systemImageName: "doc.on.clipboard")
        case "copy_page_to_sheet":
            return ConversationActionTag(title: "Made a sheet", systemImageName: "tablecells")
        case "explain_on_screen", "draw_on_screen":
            return ConversationActionTag(title: "Drew it out", systemImageName: "scribble")
        case "write_notes":
            return ConversationActionTag(title: "Wrote notes", systemImageName: "note.text")
        case "search_web":
            return ConversationActionTag(title: "Searched the web", systemImageName: "magnifyingglass")
        case "guide_user":
            return ConversationActionTag(title: "Showed you the way", systemImageName: "hand.point.up.left")
        case "save_app_lesson", "remember":
            return ConversationActionTag(title: "Learned that", systemImageName: "lightbulb")
        case "control_device":
            return ConversationActionTag(title: "Smart home", systemImageName: "house")
        case "take_screenshot":
            return ConversationActionTag(title: "Took a screenshot", systemImageName: "camera.viewfinder")
        case "watch_and_learn", "smart_replays":
            return ConversationActionTag(title: "Watching you", systemImageName: "record.circle")
        default:
            return nil
        }
    }

    /// A site's address without "www." for open_url, the app's name for
    /// use_app_tool; nothing for other tools.
    private static func detailForTag(functionName: String, arguments: [String: Any]) -> String? {
        switch functionName {
        case "open_url":
            guard let urlText = (arguments["url"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
                  let host = URL(string: urlText)?.host ?? URL(string: "https://" + urlText)?.host,
                  !host.isEmpty else { return nil }
            return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
        case "use_app_tool":
            guard let appName = (arguments["app"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !appName.isEmpty else { return nil }
            return appName
        default:
            return nil
        }
    }

    /// use_tool's arguments come as a JSON string or, from some models, as an object.
    private static func innerArguments(from argumentsValue: Any?) -> [String: Any] {
        if let argumentsDictionary = argumentsValue as? [String: Any] { return argumentsDictionary }
        guard let argumentsJSONText = argumentsValue as? String,
              let argumentsJSONData = argumentsJSONText.data(using: .utf8),
              let parsedArguments = try? JSONSerialization.jsonObject(with: argumentsJSONData) as? [String: Any] else { return [:] }
        return parsedArguments
    }
}

/// How Home → Conversation lays out the saved exchanges: one divider per
/// day ("Today", "Yesterday", "Tuesday 1 December") and a short line under
/// each message saying how it was asked and when.
enum ConversationPageLayout {
    struct DayOfEntries: Identifiable {
        let dayStart: Date
        let entries: [ConversationEntry]
        var id: Date { dayStart }
    }

    /// The entries split by the day they were made, oldest day first.
    static func entriesGroupedByDay(_ entries: [ConversationEntry], calendar: Calendar = .current) -> [DayOfEntries] {
        var days: [DayOfEntries] = []
        for entry in entries {
            let dayStart = calendar.startOfDay(for: entry.createdAt)
            if let lastDay = days.last, lastDay.dayStart == dayStart {
                days[days.count - 1] = DayOfEntries(dayStart: dayStart, entries: lastDay.entries + [entry])
            } else {
                days.append(DayOfEntries(dayStart: dayStart, entries: [entry]))
            }
        }
        return days
    }

    static func dayDividerTitle(for dayStart: Date, now: Date, calendar: Calendar = .current, locale: Locale = .current) -> String {
        if calendar.isDate(dayStart, inSameDayAs: now) { return "Today" }
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: now), calendar.isDate(dayStart, inSameDayAs: yesterday) {
            return "Yesterday"
        }
        let dateFormatter = DateFormatter()
        dateFormatter.locale = locale
        dateFormatter.calendar = calendar
        dateFormatter.timeZone = calendar.timeZone
        let isThisYear = calendar.component(.year, from: dayStart) == calendar.component(.year, from: now)
        dateFormatter.setLocalizedDateFormatFromTemplate(isThisYear ? "EEEEdMMMM" : "dMMMMyyyy")
        return dateFormatter.string(from: dayStart)
    }

    /// "Voice · 10:42" or "Typed · 10:44" under the user's message.
    static func metaLine(inputKind: ConversationEntry.InputKind, timeText: String) -> String {
        (inputKind == .voice ? "Voice" : "Typed") + " · " + timeText
    }

    /// The entries whose words (the user's or Dottie's) hold every word
    /// searched for, in any order and case. Empty search words keep them all.
    static func entries(_ entries: [ConversationEntry], matching searchText: String) -> [ConversationEntry] {
        let searchWords = searchText.lowercased().split(whereSeparator: \.isWhitespace).map(String.init)
        guard !searchWords.isEmpty else { return entries }
        return entries.filter { entry in
            let entryText = (entry.userText + " " + entry.clickyText).lowercased()
            return searchWords.allSatisfy { entryText.contains($0) }
        }
    }

    /// How many of the newest messages the page draws when it opens, and
    /// how many more each "Show earlier messages" adds. The thread draws
    /// every message it shows up front (so scrolling to the end lands on
    /// the end), and drawing all 200 saved exchanges made Home lag
    /// (Wasee, 18 Dec).
    static let newestEntriesShownAtFirst = 40
    static let earlierEntriesShownPerClick = 40

    /// The messages the thread draws: every match while searching,
    /// otherwise the newest `shownCount`, with how many older ones wait
    /// behind "Show earlier messages".
    static func entriesToDraw(_ entries: [ConversationEntry], matching searchText: String,
                              shownCount: Int) -> (entries: [ConversationEntry], hiddenEarlierCount: Int) {
        let matchingEntries = self.entries(entries, matching: searchText)
        let isSearching = !searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        guard !isSearching else { return (matchingEntries, 0) }
        let drawnCount = min(max(shownCount, 0), matchingEntries.count)
        return (Array(matchingEntries.suffix(drawnCount)), matchingEntries.count - drawnCount)
    }
}
