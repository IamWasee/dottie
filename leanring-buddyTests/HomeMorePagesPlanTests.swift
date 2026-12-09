//
//  HomeMorePagesPlanTests.swift
//  leanring-buddyTests
//
//  The pure parts of the pages under More (HomeMorePagesPlan): which pages
//  live there and when More is open, a project's PROJECT.md checklist and
//  lines, day labels, the lines under replays, meetings and the paired
//  phone, the Brain's fact cards and hidden tool keys, and counts. Plus a
//  journey through a project's notes and a speed check on a big profile.
//

import Foundation
import Testing
@testable import Dottie

struct HomeMorePagesPlanTests {
    private typealias Plan = HomeMorePagesPlan

    /// A fixed calendar and "now" so day labels don't depend on the Mac.
    private static var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC") ?? .current
        return calendar
    }

    /// Wednesday 9 Dec 2026, 12:00 UTC.
    private static let now = Date(timeIntervalSince1970: 1_796_817_600)

    private static func date(daysAgo: Int, hour: Int = 12, minute: Int = 0) -> Date {
        let startOfToday = calendar.startOfDay(for: now)
        let day = calendar.date(byAdding: .day, value: -daysAgo, to: startOfToday) ?? startOfToday
        return calendar.date(bySettingHour: hour, minute: minute, second: 0, of: day) ?? day
    }

    // MARK: - Sidebar

    @Test func morePagesAreTheTenInOrderWithAdminOnlyWhenUnlocked() {
        #expect(Plan.morePageTitles(adminIsUnlocked: false) == ["Projects", "Code", "Pictures", "Smart Replays", "Smart Home", "Brain", "Meetings", "Phone", "Profile"])
        #expect(Plan.morePageTitles(adminIsUnlocked: true).last == "Admin")
        #expect(Plan.morePageTitles(adminIsUnlocked: true).count == 10)
    }

    @Test func everyMorePageTitleIsAHomeSection() {
        for pageTitle in Plan.morePageTitles(adminIsUnlocked: true) {
            #expect(HomeSpaceRootView.HomeSection(rawValue: pageTitle) != nil, "\(pageTitle)")
        }
    }

    @Test func moreIsOpenWhileItsPageShowsOrTheUserOpenedIt() {
        #expect(Plan.moreIsOpen(selectedPageIsUnderMore: true, userOpenedMore: false))
        #expect(Plan.moreIsOpen(selectedPageIsUnderMore: false, userOpenedMore: true))
        #expect(Plan.moreIsOpen(selectedPageIsUnderMore: true, userOpenedMore: true))
        #expect(!Plan.moreIsOpen(selectedPageIsUnderMore: false, userOpenedMore: false))
    }

    // MARK: - Projects

    @Test func checklistReadsDoneAndLeftTasks() {
        let notes = """
        # Perfect Brew website

        ## What's here
        - [x] Page layout and menu
        - [X] Photos of the cats
        * [ ] Booking form
        - [ ] Put it online
        """
        let items = Plan.projectChecklist(fromNotes: notes)
        #expect(items == [
            .init(text: "Page layout and menu", isDone: true),
            .init(text: "Photos of the cats", isDone: true),
            .init(text: "Booking form", isDone: false),
            .init(text: "Put it online", isDone: false)
        ])
    }

    @Test func checklistSkipsPlainBulletsBrokenBoxesAndEmptyTasks() {
        let notes = "- plain bullet\n- [?] odd box\n- [x]\n- [ ]   \n-[x] no space\n- [x Missing bracket\n  - [x] Indented one"
        let items = Plan.projectChecklist(fromNotes: notes)
        #expect(items == [.init(text: "Indented one", isDone: true)])
    }

    @Test func checklistOfEmptyNotesIsEmpty() {
        #expect(Plan.projectChecklist(fromNotes: "").isEmpty)
        #expect(Plan.checklistSummary([]) == nil)
    }

    @Test func checklistSummarySaysDoneAndLeft() {
        let items: [Plan.ChecklistItem] = [.init(text: "a", isDone: true), .init(text: "b", isDone: false), .init(text: "c", isDone: true)]
        #expect(Plan.checklistSummary(items) == "2 done · 1 left")
        #expect(Plan.checklistSummary([.init(text: "a", isDone: true)]) == "All 1 done")
        #expect(Plan.checklistSummary([.init(text: "a", isDone: false)]) == "0 done · 1 left")
    }

    @Test func fileCountsAreSingularOrPlural() {
        #expect(Plan.fileCountText(0) == "0 files")
        #expect(Plan.fileCountText(1) == "1 file")
        #expect(Plan.fileCountText(41) == "41 files")
    }

    @Test func projectSubtitleJoinsSummaryAndFiles() {
        #expect(Plan.projectSubtitle(summary: "One-page site", fileCount: 6) == "One-page site · 6 files")
        #expect(Plan.projectSubtitle(summary: "  ", fileCount: 1) == "1 file")
    }

    @Test func workedOnLineNamesTheDotAndWhen() {
        let today = Self.date(daysAgo: 0, hour: 21, minute: 22)
        #expect(Plan.workedOnLine(helperName: "Tester", updatedAt: today, now: Self.now, calendar: Self.calendar) == "Tester · Today, 21:22")
        #expect(Plan.workedOnLine(helperName: nil, updatedAt: Self.date(daysAgo: 1), now: Self.now, calendar: Self.calendar) == "Yesterday")
        #expect(Plan.workedOnLine(helperName: "", updatedAt: Self.date(daysAgo: 1), now: Self.now, calendar: Self.calendar) == "Yesterday")
    }

    // MARK: - Days

    @Test func shortDayLabelsGoFromTodayToAFullDate() {
        #expect(Plan.shortDayLabel(for: Self.date(daysAgo: 0, hour: 9, minute: 5), now: Self.now, calendar: Self.calendar) == "Today")
        #expect(Plan.shortDayLabel(for: Self.date(daysAgo: 0, hour: 9, minute: 5), now: Self.now, calendar: Self.calendar, includesTimeToday: true) == "Today, 09:05")
        #expect(Plan.shortDayLabel(for: Self.date(daysAgo: 1), now: Self.now, calendar: Self.calendar) == "Yesterday")
        #expect(Plan.shortDayLabel(for: Self.date(daysAgo: 2), now: Self.now, calendar: Self.calendar) == "Monday")
        #expect(Plan.shortDayLabel(for: Self.date(daysAgo: 34), now: Self.now, calendar: Self.calendar) == "5 Nov")
        #expect(Plan.shortDayLabel(for: Self.date(daysAgo: 400), now: Self.now, calendar: Self.calendar) == "4 Nov 2025")
    }

    @Test func timelineHeadingsNameTheDay() {
        #expect(Plan.timelineDayHeading(for: Self.date(daysAgo: 0), now: Self.now, calendar: Self.calendar) == "Today")
        #expect(Plan.timelineDayHeading(for: Self.date(daysAgo: 1), now: Self.now, calendar: Self.calendar) == "Yesterday")
        #expect(Plan.timelineDayHeading(for: Self.date(daysAgo: 2), now: Self.now, calendar: Self.calendar) == "Monday, 7 Dec")
        #expect(Plan.timelineDayHeading(for: Self.date(daysAgo: 400), now: Self.now, calendar: Self.calendar) == "Tuesday, 4 Nov 2025")
    }

    @Test func relativeAgoCountsMinutesHoursDaysAndWeeks() {
        #expect(Plan.relativeAgo(from: Self.now.addingTimeInterval(-20), now: Self.now, calendar: Self.calendar) == "just now")
        #expect(Plan.relativeAgo(from: Self.now.addingTimeInterval(-60), now: Self.now, calendar: Self.calendar) == "1 minute ago")
        #expect(Plan.relativeAgo(from: Self.now.addingTimeInterval(-5 * 60), now: Self.now, calendar: Self.calendar) == "5 minutes ago")
        #expect(Plan.relativeAgo(from: Self.now.addingTimeInterval(-3600), now: Self.now, calendar: Self.calendar) == "1 hour ago")
        #expect(Plan.relativeAgo(from: Self.now.addingTimeInterval(-3 * 3600), now: Self.now, calendar: Self.calendar) == "3 hours ago")
        #expect(Plan.relativeAgo(from: Self.date(daysAgo: 1), now: Self.now, calendar: Self.calendar) == "yesterday")
        #expect(Plan.relativeAgo(from: Self.date(daysAgo: 3), now: Self.now, calendar: Self.calendar) == "3 days ago")
        #expect(Plan.relativeAgo(from: Self.date(daysAgo: 7), now: Self.now, calendar: Self.calendar) == "1 week ago")
        #expect(Plan.relativeAgo(from: Self.date(daysAgo: 14), now: Self.now, calendar: Self.calendar) == "2 weeks ago")
        #expect(Plan.relativeAgo(from: Self.date(daysAgo: 60), now: Self.now, calendar: Self.calendar) == "10 Oct")
    }

    // MARK: - Smart Replays

    @Test func replaySubtitleSaysStepsRunsAndWhen() {
        #expect(Plan.replaySubtitle(stepCount: 1, runCount: 0, lastRunAt: nil, now: Self.now, calendar: Self.calendar) == "1 step · Never run")
        #expect(Plan.replaySubtitle(stepCount: 4, runCount: 2, lastRunAt: Self.date(daysAgo: 3), now: Self.now, calendar: Self.calendar) == "4 steps · 2 runs · 3 days ago")
        #expect(Plan.replaySubtitle(stepCount: 4, runCount: 1, lastRunAt: nil, now: Self.now, calendar: Self.calendar) == "4 steps · 1 run")
    }

    // MARK: - Keys

    @Test func keysAreNeverShownOnlyWhetherSet() {
        #expect(Plan.hiddenSecretText(isSet: true) == "set ••••")
        #expect(Plan.hiddenSecretText(isSet: false) == "not set")
    }

    // MARK: - Meetings

    @Test func meetingSubtitleSaysWhenHowLongAndActionItems() {
        let started = Self.date(daysAgo: 0, hour: 10)
        #expect(Plan.meetingSubtitle(startedAt: started, durationSeconds: 42 * 60, actionItemCount: 3, now: Self.now, calendar: Self.calendar) == "Today, 10:00 · 42 min · 3 action items")
        #expect(Plan.meetingSubtitle(startedAt: Self.date(daysAgo: 1), durationSeconds: 20, actionItemCount: 1, now: Self.now, calendar: Self.calendar) == "Yesterday · 1 min · 1 action item")
        #expect(Plan.meetingSubtitle(startedAt: Self.date(daysAgo: 1), durationSeconds: nil, actionItemCount: 0, now: Self.now, calendar: Self.calendar) == "Yesterday")
    }

    @Test func actionItemsAreCountedUnderTheirHeadingAndAsTasks() {
        let notes = """
        # Weekly design sync
        ## Decisions
        - Launch on Friday
        ## Action items
        - Sam: booking form
        * Alex: prices
        ## Notes
        - [ ] Check the menu
        - talked about cats
        """
        #expect(Plan.actionItemCount(inMeetingNotes: notes) == 3)
        #expect(Plan.actionItemCount(inMeetingNotes: "") == 0)
    }

    @Test func meetingTimerShowsMinutesAndHours() {
        #expect(Plan.meetingTimerText(elapsedSeconds: 0) == "0:00")
        #expect(Plan.meetingTimerText(elapsedSeconds: 768) == "12:48")
        #expect(Plan.meetingTimerText(elapsedSeconds: 3725) == "1:02:05")
        #expect(Plan.meetingTimerText(elapsedSeconds: -5) == "0:00")
    }

    // MARK: - Profile and Admin

    @Test func experienceLineGroupsThousands() {
        #expect(Plan.experienceLine(totalExperience: 37_030, experienceToNextLevel: 770, nextLevel: 36) == "37,030 XP · 770 to level 36")
        #expect(Plan.experienceLine(totalExperience: 0, experienceToNextLevel: -4, nextLevel: 2) == "0 XP · 0 to level 2")
    }

    @Test func characterCountIsSingularOrPlural() {
        #expect(Plan.characterCountText(0) == "0 characters")
        #expect(Plan.characterCountText(1) == "1 character")
        #expect(Plan.characterCountText(1204) == "1,204 characters")
    }

    // MARK: - Phone

    @Test func pairedPhoneSaysWhenTheLastMessageCame() {
        #expect(Plan.pairedPhoneSubtitle(lastMessageAt: nil, now: Self.now) == "Telegram · paired")
        #expect(Plan.pairedPhoneSubtitle(lastMessageAt: Self.now.addingTimeInterval(-10), now: Self.now) == "Telegram · paired · last message just now")
        #expect(Plan.pairedPhoneSubtitle(lastMessageAt: Self.now.addingTimeInterval(-120), now: Self.now) == "Telegram · paired · last message 2 min ago")
        #expect(Plan.pairedPhoneSubtitle(lastMessageAt: Self.now.addingTimeInterval(-3 * 3600), now: Self.now) == "Telegram · paired · last message 3 h ago")
        #expect(Plan.pairedPhoneSubtitle(lastMessageAt: Self.now.addingTimeInterval(-2 * 86_400), now: Self.now) == "Telegram · paired · last message 2 d ago")
    }

    // MARK: - Brain

    @Test func profileBecomesCardsByHeading() {
        let profile = """
        Goes by Sam
        # How you like answers
        - Short and direct
        * Step by step for study topics
        ## Goals
        • Reach Spanish B1 by June
        #
        - loose note
        """
        let cards = Plan.factCards(fromProfile: profile)
        #expect(cards == [
            .init(title: "About you", lines: ["Goes by Sam"]),
            .init(title: "How you like answers", lines: ["Short and direct", "Step by step for study topics"]),
            .init(title: "Goals", lines: ["Reach Spanish B1 by June"]),
            .init(title: "Notes", lines: ["loose note"])
        ])
    }

    @Test func headingsWithNothingUnderThemMakeNoCard() {
        #expect(Plan.factCards(fromProfile: "# Empty\n\n# Also empty").isEmpty)
        #expect(Plan.factCards(fromProfile: "").isEmpty)
    }

    @Test func forgettingACardRemovesItsHeadingAndFacts() {
        let profile = "Goes by Sam\n# Goals\n- B1 Spanish\n# People\n- Alex"
        #expect(Plan.profileRemovingCard(titled: "Goals", from: profile) == "Goes by Sam\n# People\n- Alex")
        #expect(Plan.profileRemovingCard(titled: "About you", from: profile) == "# Goals\n- B1 Spanish\n# People\n- Alex")
        #expect(Plan.profileRemovingCard(titled: "Nothing like it", from: profile) == profile)
    }

    @Test func toolSummariesNeverHoldTheKey() {
        let json = """
        {"mcpServers": {
          "kaggle": {"command": "/usr/local/bin/npx", "args": ["-y", "mcp-remote", "https://kaggle.com/mcp"], "env": {"KAGGLE_KEY": "abc123secret"}},
          "github": {"url": "https://api.githubcopilot.com/mcp/", "headers": {"Authorization": "Bearer ghp_secret"}},
          "files": {"command": "uvx", "args": ["--api-key", "sk-live-zzz", "files-server"]},
          "plain": {"command": "node", "args": ["server.js"]}
        }}
        """
        let summaries = Plan.toolServerSummaries(fromJSON: json)
        #expect(summaries.map(\.name) == ["files", "github", "kaggle", "plain"])
        let everyLine = summaries.map(Plan.toolServerSubtitle).joined(separator: "\n")
        for secret in ["abc123secret", "ghp_secret", "sk-live-zzz", "Bearer"] {
            #expect(!everyLine.contains(secret), "\(secret) leaked")
        }
        #expect(Plan.toolServerSubtitle(summaries[2]) == "npx mcp-remote · key set ••••")
        #expect(Plan.toolServerSubtitle(summaries[1]) == "api.githubcopilot.com · key set ••••")
        #expect(Plan.toolServerSubtitle(summaries[0]) == "uvx files-server · key set ••••")
        #expect(Plan.toolServerSubtitle(summaries[3]) == "node server.js")
    }

    @Test func brokenOrEmptyToolJSONGivesNoTools() {
        #expect(Plan.toolServerSummaries(fromJSON: "").isEmpty)
        #expect(Plan.toolServerSummaries(fromJSON: "{not json").isEmpty)
        #expect(Plan.toolServerSummaries(fromJSON: "{\"mcpServers\": {}}").isEmpty)
        #expect(Plan.toolServerSummaries(fromJSON: "{\"servers\": {\"a\": {\"command\": \"npx\"}}}").map(\.name) == ["a"])
        #expect(Plan.toolServerSummaries(fromJSON: "{\"mcpServers\": {\"bad\": 3}}").isEmpty)
    }

    // MARK: - Journey and speed

    /// A project's notes as a Dot writes them over a job: the row's line
    /// and the open checklist follow each change.
    @Test func journeyAProjectFillsInAsTheDotWorks() {
        var notes = "# Café site\n\n## What's left\n- [ ] Page layout\n- [ ] Booking form"
        #expect(Plan.checklistSummary(Plan.projectChecklist(fromNotes: notes)) == "0 done · 2 left")
        notes = notes.replacingOccurrences(of: "- [ ] Page layout", with: "- [x] Page layout")
        #expect(Plan.checklistSummary(Plan.projectChecklist(fromNotes: notes)) == "1 done · 1 left")
        notes = notes.replacingOccurrences(of: "- [ ] Booking form", with: "- [x] Booking form")
        #expect(Plan.checklistSummary(Plan.projectChecklist(fromNotes: notes)) == "All 2 done")
        #expect(Plan.projectSubtitle(summary: "Cat café", fileCount: 3) == "Cat café · 3 files")
    }

    @Test func speedABigProfileAndChecklistReadQuickly() {
        let bigProfile = (0..<400).map { "# Card \($0)\n- fact one\n- fact two" }.joined(separator: "\n")
        let bigNotes = (0..<2000).map { "- [\($0 % 2 == 0 ? "x" : " ")] Task \($0)" }.joined(separator: "\n")
        let clock = ContinuousClock()
        let elapsed = clock.measure {
            for _ in 0..<5 {
                _ = Plan.factCards(fromProfile: bigProfile)
                _ = Plan.projectChecklist(fromNotes: bigNotes)
            }
        }
        #expect(Plan.factCards(fromProfile: bigProfile).count == 400)
        #expect(Plan.projectChecklist(fromNotes: bigNotes).count == 2000)
        #expect(elapsed < .seconds(2), "took \(elapsed)")
    }
}
