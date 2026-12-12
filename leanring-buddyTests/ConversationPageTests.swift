//
//  ConversationPageTests.swift
//  leanring-buddyTests
//
//  The revamp's Conversation page and its three sections (design/README.md
//  step 3): the tags under Dottie's messages, day dividers, meta lines and
//  search; the lines in Apps she knows; the notes cards; and what each
//  connection says.
//

import Darwin
import Foundation
import Testing
@testable import Dottie

@MainActor
struct ConversationPageTests {
    private static let utcCalendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }()
    private static let englishLocale = Locale(identifier: "en_GB")
    /// 3 Dec 2026, 12:00 UTC.
    private static let now = Date(timeIntervalSince1970: 1_796_299_200)

    private static func entry(_ userText: String, _ dottieText: String, hoursAgo: Double, inputKind: ConversationEntry.InputKind = .voice) -> ConversationEntry {
        ConversationEntry(id: UUID(), createdAt: now.addingTimeInterval(-hoursAgo * 3600), inputKind: inputKind,
                          userText: userText, clickyText: dottieText)
    }

    // MARK: Action tags

    @Test func aScreenJobGetsItsTag() {
        let record = ConversationActionTagPlan.toolCallRecord(functionName: "do_task_on_screen", arguments: ["task": "add a patient"], response: ["result": "started"])
        #expect(ConversationActionTagPlan.tags(for: [record].compactMap { $0 }) == [ConversationActionTagPlan.screenJobTag])
    }

    @Test func openingAPageNamesTheSiteWithoutWWW() {
        let record = ConversationActionTagPlan.toolCallRecord(functionName: "open_url", arguments: ["url": "https://www.youtube.com/watch?v=1"], response: ["result": "ok"])
        #expect(record?.detail == "youtube.com")
        #expect(ConversationActionTagPlan.tags(for: [record!]).first?.title == "Opened youtube.com")
    }

    @Test func anAddressWithoutAScheme() {
        let record = ConversationActionTagPlan.toolCallRecord(functionName: "open_url", arguments: ["url": "kaggle.com/competitions"], response: [:])
        #expect(record?.detail == "kaggle.com")
    }

    @Test func aFailedToolShowsNoTag() {
        #expect(ConversationActionTagPlan.toolCallRecord(functionName: "open_url", arguments: ["url": "https://a.com"], response: ["error": "no"]) == nil)
    }

    @Test func lookingThingsUpShowsNoTag() {
        for functionName in ["find_tool", "list_helpers", "recall_memory", "read_closely", "apps_and_tools", "get_schedule"] {
            #expect(ConversationActionTagPlan.toolCallRecord(functionName: functionName, arguments: [:], response: ["result": "x"]) == nil, "\(functionName)")
        }
    }

    @Test func useToolIsRecordedAsTheToolItRan() {
        let record = ConversationActionTagPlan.toolCallRecord(
            functionName: "use_tool",
            arguments: ["name": "add_calendar_event", "arguments_json": "{\"title\": \"Dentist\"}"],
            response: ["result": "added"]
        )
        #expect(record?.functionName == "add_calendar_event")
        #expect(ConversationActionTagPlan.tags(for: [record!]).first?.title == "Added to Calendar")
    }

    @Test func useToolArgumentsCanBeAnObject() {
        let record = ConversationActionTagPlan.toolCallRecord(
            functionName: "use_tool",
            arguments: ["name": "open_url", "arguments_json": ["url": "https://notion.so"]],
            response: [:]
        )
        #expect(record?.detail == "notion.so")
    }

    @Test func aConnectedAppIsNamed() {
        let record = ConversationActionTagPlan.toolCallRecord(functionName: "use_app_tool", arguments: ["app": "Notion", "tool": "search"], response: [:])
        #expect(ConversationActionTagPlan.tags(for: [record!]).first?.title == "Used Notion")
    }

    @Test func tagsShowOnceEachAndAtMostThree() {
        let records = ["press_keys", "press_keys", "type_text", "click_on_screen", "copy_to_clipboard"].map {
            ConversationToolCallRecord(functionName: $0, detail: nil)
        }
        let tags = ConversationActionTagPlan.tags(for: records)
        #expect(tags.map(\.title) == ["Pressed keys", "Typed", "Clicked"])
    }

    @Test func tagsSurviveSavingAndLoading() throws {
        var savedEntry = Self.entry("open notes", "done", hoursAgo: 1)
        savedEntry.actionTags = [ConversationActionTagPlan.doneOnTheMacTag]
        let decodedEntry = try JSONDecoder().decode(ConversationEntry.self, from: JSONEncoder().encode(savedEntry))
        #expect(decodedEntry.actionTags == [ConversationActionTagPlan.doneOnTheMacTag])
    }

    @Test func oldEntriesWithoutTagsStillLoad() throws {
        let oldEntryJSON = #"{"id":"6F1B3C3E-6A0E-4B65-9B0C-3E1C1F7A9D10","createdAt":0,"inputKind":"typed","userText":"hi","clickyText":"hello"}"#
        let decodedEntry = try JSONDecoder().decode(ConversationEntry.self, from: Data(oldEntryJSON.utf8))
        #expect(decodedEntry.actionTags == nil)
        #expect(decodedEntry.clickyText == "hello")
    }

    // MARK: Page layout

    @Test func entriesAreGroupedByDayOldestFirst() {
        let entries = [Self.entry("a", "1", hoursAgo: 30), Self.entry("b", "2", hoursAgo: 26), Self.entry("c", "3", hoursAgo: 1)]
        let days = ConversationPageLayout.entriesGroupedByDay(entries, calendar: Self.utcCalendar)
        #expect(days.count == 2)
        #expect(days[0].entries.map(\.userText) == ["a", "b"])
        #expect(days[1].entries.map(\.userText) == ["c"])
    }

    @Test func dayDividersSayTodayYesterdayOrTheDate() {
        let calendar = Self.utcCalendar
        #expect(ConversationPageLayout.dayDividerTitle(for: Self.now, now: Self.now, calendar: calendar) == "Today")
        #expect(ConversationPageLayout.dayDividerTitle(for: Self.now.addingTimeInterval(-86_400), now: Self.now, calendar: calendar) == "Yesterday")
        let olderTitle = ConversationPageLayout.dayDividerTitle(for: Self.now.addingTimeInterval(-2 * 86_400), now: Self.now,
                                                                calendar: calendar, locale: Self.englishLocale)
        #expect(olderTitle.contains("Tuesday") && olderTitle.contains("December"))
        let lastYearTitle = ConversationPageLayout.dayDividerTitle(for: Self.now.addingTimeInterval(-400 * 86_400), now: Self.now,
                                                                   calendar: calendar, locale: Self.englishLocale)
        #expect(lastYearTitle.contains("2025"))
    }

    @Test func metaLinesSayHowItWasAsked() {
        #expect(ConversationPageLayout.metaLine(inputKind: .voice, timeText: "10:42") == "Voice · 10:42")
        #expect(ConversationPageLayout.metaLine(inputKind: .typed, timeText: "10:44") == "Typed · 10:44")
    }

    @Test func searchNeedsEveryWordInAnyOrder() {
        let entries = [Self.entry("Add three patients in OpenEMR", "All in", hoursAgo: 2), Self.entry("open notes", "Done", hoursAgo: 1)]
        #expect(ConversationPageLayout.entries(entries, matching: "openemr PATIENTS").map(\.userText) == ["Add three patients in OpenEMR"])
        #expect(ConversationPageLayout.entries(entries, matching: "done").map(\.userText) == ["open notes"])
        #expect(ConversationPageLayout.entries(entries, matching: "  ").count == 2)
        #expect(ConversationPageLayout.entries(entries, matching: "xero").isEmpty)
    }

    @Test func suggestedAsksOnTheEmptyPageAreTheDesignsThree() {
        #expect(HomeConversationView.suggestedAsks.count == 3)
        #expect(HomeConversationView.messageColumnWidth == 820)
    }

    // MARK: Apps she knows

    @Test func siteTilesKeepTheirColour() {
        let firstIndex = HomeConversationSectionsPlan.tileColourFamilyIndex(forName: "clinic.example.org")
        #expect(firstIndex == HomeConversationSectionsPlan.tileColourFamilyIndex(forName: "CLINIC.example.org"))
        #expect((0..<10).contains(firstIndex))
        #expect(HomeConversationSectionsPlan.tileColourFamilyIndex(forName: "x", familyCount: 0) == 0)
    }

    @Test func lastUsedSaysTodayYesterdayOrTheDay() {
        let calendar = Self.utcCalendar
        #expect(HomeConversationSectionsPlan.lastUsedText(Self.now, now: Self.now, calendar: calendar) == "Today")
        #expect(HomeConversationSectionsPlan.lastUsedText(Self.now.addingTimeInterval(-86_400), now: Self.now, calendar: calendar) == "Yesterday")
        #expect(HomeConversationSectionsPlan.lastUsedText(Self.now.addingTimeInterval(-86_400 * 5), now: Self.now,
                                                          calendar: calendar, locale: Self.englishLocale).contains("Nov"))
        #expect(HomeConversationSectionsPlan.lastUsedText(nil, now: Self.now) == "Not used yet")
    }

    @Test func appRowsSayTasksKindAndWhen() {
        #expect(HomeConversationSectionsPlan.appRowSubtitle(taskCount: 4, isWebsite: true, lastUsedText: "Today") == "4 tasks · Website · Today")
        #expect(HomeConversationSectionsPlan.appRowSubtitle(taskCount: 1, isWebsite: false, lastUsedText: "2 Dec") == "1 task · Mac app · 2 Dec")
    }

    @Test func taskLinesSayStepsTimesAndHowOftenRight() {
        #expect(HomeConversationSectionsPlan.taskMetaLine(stepCount: 9, timesRun: 46, timesSucceeded: 44) == "9 steps · done 46 times · 96% right")
        #expect(HomeConversationSectionsPlan.taskMetaLine(stepCount: 1, timesRun: 1, timesSucceeded: 1) == "1 step · done once · 100% right")
        #expect(HomeConversationSectionsPlan.taskMetaLine(stepCount: 3, timesRun: 0, timesSucceeded: 0) == "3 steps · not done yet")
        #expect(HomeConversationSectionsPlan.taskMetaLine(stepCount: 3, timesRun: 2, timesSucceeded: 5).hasSuffix("100% right"))
    }

    private static func place(_ appName: String, _ placeKey: String, lastSeenHoursAgo: Double?) -> DottieKnownPlace {
        DottieKnownPlace(placeKey: placeKey, appName: appName, pagesSeen: 1, taskCount: 0, howToCount: 0, noteCount: 0,
                         hasCard: false, lastSeen: lastSeenHoursAgo.map { now.addingTimeInterval(-$0 * 3600) })
    }

    @Test func placesAreNewestFirstThenByName() {
        let places = [Self.place("Zed", "zed.dev", lastSeenHoursAgo: nil), Self.place("Xero", "xero.com", lastSeenHoursAgo: 30),
                      Self.place("Apple Notes", "com.apple.Notes", lastSeenHoursAgo: nil), Self.place("OpenEMR", "clinic.example.org", lastSeenHoursAgo: 1)]
        #expect(HomeConversationSectionsPlan.placesInListOrder(places).map(\.appName) == ["OpenEMR", "Xero", "Apple Notes", "Zed"])
    }

    @Test func placeSearchLooksAtNameAndAddress() {
        let places = [Self.place("OpenEMR", "clinic.example.org", lastSeenHoursAgo: 1), Self.place("Notes", "com.apple.Notes", lastSeenHoursAgo: 2)]
        #expect(HomeConversationSectionsPlan.places(places, matching: "clinic").map(\.appName) == ["OpenEMR"])
        #expect(HomeConversationSectionsPlan.places(places, matching: "apple notes").map(\.appName) == ["Notes"])
        #expect(HomeConversationSectionsPlan.places(places, matching: "").count == 2)
    }

    // MARK: Notes and drawings

    @Test func notesTitlesLoseTheirDate() {
        #expect(HomeConversationSectionsPlan.notesPageTitle(fromFileName: "2026-12-03 10.42 Saturday shopping.md") == "Saturday shopping")
        #expect(HomeConversationSectionsPlan.notesPageTitle(fromFileName: "Compound interest.md") == "Compound interest")
        #expect(HomeConversationSectionsPlan.notesPageTitle(fromFileName: "2026-12-03 10.42 .md") == "Notes")
    }

    @Test func previewsAreTheFirstPlainLines() {
        let markdownText = """
        # Saturday shopping

        ![picture](a.png)
        - **milk**
        - eggs
        ---
        1. bread
        2. `jam`
        5. tea
        """
        #expect(HomeConversationSectionsPlan.previewLines(fromMarkdown: markdownText, title: "Saturday shopping") == ["milk", "eggs", "bread", "jam"])
        #expect(HomeConversationSectionsPlan.previewLines(fromMarkdown: "", title: "x").isEmpty)
    }

    @Test func notesAreTodayOrEarlier() {
        let calendar = Self.utcCalendar
        #expect(HomeConversationSectionsPlan.notesGroupTitle(writtenAt: Self.now, now: Self.now, calendar: calendar) == "Today")
        #expect(HomeConversationSectionsPlan.notesGroupTitle(writtenAt: Self.now.addingTimeInterval(-86_400), now: Self.now, calendar: calendar) == "Earlier")
        #expect(HomeConversationSectionsPlan.notesMetaLine(writtenAt: Self.now, timeText: "10:42", now: Self.now, calendar: calendar) == "Note · 10:42")
        #expect(HomeConversationSectionsPlan.notesMetaLine(writtenAt: Self.now.addingTimeInterval(-86_400), timeText: "9:00",
                                                           now: Self.now, calendar: calendar) == "Note · Yesterday")
    }

    // MARK: Connections

    @Test func connectionLinesSayWhereEachAppIs() {
        #expect(HomeConversationSectionsPlan.connectionStatus(.connected, toolCount: 12) == ("Connected · 12 tools", true))
        #expect(HomeConversationSectionsPlan.connectionStatus(.connected, toolCount: 1).text == "Connected · 1 tool")
        #expect(HomeConversationSectionsPlan.connectionStatus(.ready, toolCount: 0).isConnected)
        #expect(HomeConversationSectionsPlan.connectionStatus(.off, toolCount: 3) == ("Not connected", false))
        #expect(!HomeConversationSectionsPlan.connectionStatus(.needsKey(["NOTION_TOKEN"]), toolCount: 0).isConnected)
        #expect(HomeConversationSectionsPlan.connectionStatus(.needsProgram("uv"), toolCount: 0).text == "Needs uv to run")
        #expect(!HomeConversationSectionsPlan.connectionStatus(.failed("timeout"), toolCount: 0).isConnected)
    }

    // MARK: Speed

    /// The page groups, searches and previews on the main thread each time
    /// it draws; with the 200 entries the store keeps and a long notes page,
    /// that must stay well under a frame. Timed in this thread's CPU time.
    @Test func layingOutThePageIsQuick() {
        let entries = (0..<200).map { Self.entry("ask number \($0) about openemr patients", "answer \($0)", hoursAgo: Double($0) * 2) }
        let longMarkdownText = (0..<2000).map { "- line \($0) of the notes" }.joined(separator: "\n")
        var roundNanoseconds: [UInt64] = []
        for _ in 0..<5 {
            let startNanoseconds = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
            _ = ConversationPageLayout.entriesGroupedByDay(ConversationPageLayout.entries(entries, matching: "openemr answer"))
            _ = HomeConversationSectionsPlan.previewLines(fromMarkdown: longMarkdownText, title: "Notes")
            roundNanoseconds.append(clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) - startNanoseconds)
        }
        let medianMilliseconds = Double(roundNanoseconds.sorted()[roundNanoseconds.count / 2]) / 1_000_000
        #expect(medianMilliseconds < 8)
    }
}
