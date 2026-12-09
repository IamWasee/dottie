//
//  HomeDotsPlanTests.swift
//  leanring-buddyTests
//
//  The revamp's Dots page (design/README.md step 4): which state a Dot is
//  in and which filter shows it, the time beside it in the list, its
//  Activity tab built from its chat, the status line, and the logo picker.
//

import Darwin
import Foundation
import Testing
@testable import Dottie

@MainActor
struct HomeDotsPlanTests {
    private static let utcCalendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }()
    private static let englishLocale = Locale(identifier: "en_US")
    /// Thursday 3 December 2026, 15:00 UTC.
    private static let now = Date(timeIntervalSince1970: 1_796_310_000)

    private static func item(_ kind: ClickyAgentTranscriptItem.Kind, _ text: String, succeeded: Bool? = nil, minutesAgo: Double = 0) -> ClickyAgentTranscriptItem {
        ClickyAgentTranscriptItem(id: UUID(), kind: kind, text: text, createdAt: now.addingTimeInterval(-minutesAgo * 60),
                                  toolID: kind == .tool ? UUID().uuidString : nil, toolSucceeded: succeeded)
    }

    // MARK: - State and filters

    @Test func workingBeatsEverythingThenWaitingThenHowTheTurnEnded() {
        #expect(HomeDotsPlan.dotState(isRunning: true, isWaitingForTheUser: true, latestMessageKind: .error) == .working)
        #expect(HomeDotsPlan.dotState(isRunning: false, isWaitingForTheUser: true, latestMessageKind: .assistant) == .needsYou)
        #expect(HomeDotsPlan.dotState(isRunning: false, isWaitingForTheUser: false, latestMessageKind: .error) == .failed)
        #expect(HomeDotsPlan.dotState(isRunning: false, isWaitingForTheUser: false, latestMessageKind: .assistant) == .done)
        #expect(HomeDotsPlan.dotState(isRunning: false, isWaitingForTheUser: false, latestMessageKind: .user) == .idle)
        #expect(HomeDotsPlan.dotState(isRunning: false, isWaitingForTheUser: false, latestMessageKind: nil) == .idle)
    }

    @Test func theLatestMessageKindSkipsToolStepsAndStatusLines() {
        let transcript = [
            Self.item(.user, "file my receipts"),
            Self.item(.assistant, "Filed 4 receipts."),
            Self.item(.tool, "Read Mail", succeeded: true),
            Self.item(.status, "Turn finished"),
            Self.item(.routineRun, "Friday receipts"),
        ]
        #expect(HomeDotsPlan.latestMessageKind(in: transcript) == .assistant)
        #expect(HomeDotsPlan.latestMessageKind(in: []) == nil)
        #expect(HomeDotsPlan.latestMessageKind(in: [Self.item(.tool, "x")]) == nil)
    }

    @Test func eachChipShowsItsDotsAndAFailedDotNeedsTheUser() {
        let allStates: [HomeDotsPlan.DotState] = [.working, .needsYou, .done, .failed, .idle]
        #expect(allStates.filter(HomeDotsPlan.ListFilter.all.shows) == allStates)
        #expect(allStates.filter(HomeDotsPlan.ListFilter.working.shows) == [.working])
        #expect(allStates.filter(HomeDotsPlan.ListFilter.needsMe.shows) == [.needsYou, .failed])
        #expect(allStates.filter(HomeDotsPlan.ListFilter.done.shows) == [.done])
        #expect(HomeDotsPlan.ListFilter.allCases.map(\.title) == ["All", "Working", "Needs me", "Done"])
    }

    // MARK: - Time beside each Dot

    @Test func theListTimeIsShortAndGetsCoarserWithAge() {
        func timeText(secondsAgo: TimeInterval) -> String {
            HomeDotsPlan.listTimeText(lastActivityAt: Self.now.addingTimeInterval(-secondsAgo), now: Self.now,
                                      calendar: Self.utcCalendar, locale: Self.englishLocale)
        }
        #expect(timeText(secondsAgo: 20) == "now")
        #expect(timeText(secondsAgo: 6 * 60 + 10) == "6 min")
        #expect(timeText(secondsAgo: 59 * 60) == "59 min")
        #expect(timeText(secondsAgo: 3 * 3600).contains("12:00"))
        #expect(timeText(secondsAgo: 20 * 3600) == "Yesterday")
        #expect(timeText(secondsAgo: 3 * 86_400) == "Mon")
        #expect(timeText(secondsAgo: 29 * 86_400) == "Nov 4")
    }

    // MARK: - Activity

    @Test func activityIsEverythingAfterTheLatestTask() {
        let transcript = [
            Self.item(.user, "first ask", minutesAgo: 90),
            Self.item(.tool, "Old step", succeeded: true, minutesAgo: 89),
            Self.item(.assistant, "Old answer", minutesAgo: 88),
            Self.item(.routineRun, "Friday receipts", minutesAgo: 60),
            Self.item(.assistant, "Routine answer", minutesAgo: 59),
            Self.item(.user, "file this week's receipts", minutesAgo: 10),
            Self.item(.tool, "Read Mail", succeeded: true, minutesAgo: 9),
            Self.item(.tool, "Open Xero", succeeded: false, minutesAgo: 8),
            Self.item(.tool, "Upload receipts", minutesAgo: 7),
        ]
        let runningActivity = HomeDotsPlan.activity(from: transcript, isRunning: true)
        #expect(runningActivity.taskText == "file this week's receipts")
        #expect(runningActivity.steps.map(\.text) == ["Read Mail", "Open Xero", "Upload receipts"])
        #expect(runningActivity.steps.map(\.state) == [.done, .failed, .inProgress])
        #expect(runningActivity.latestReply == nil)
        #expect(runningActivity.earlierTasks.map(\.text) == ["Friday receipts", "first ask"])
        #expect(runningActivity.earlierTasks.map(\.isRoutineRun) == [true, false])

        let finishedActivity = HomeDotsPlan.activity(from: transcript + [Self.item(.assistant, "Filed 4 receipts.")], isRunning: false)
        #expect(finishedActivity.steps.last?.state == .done)
        #expect(finishedActivity.latestReply == "Filed 4 receipts.")
    }

    @Test func activityOfAnEmptyChatIsEmpty() {
        let activity = HomeDotsPlan.activity(from: [Self.item(.status, "Ready")], isRunning: false)
        #expect(activity == HomeDotsPlan.Activity(taskText: nil, steps: [], latestReply: nil, earlierTasks: []))
    }

    @Test func aLongJobCountsItsEarlyStepsAndListsEarlierTasksUpToFive() {
        let manyTasks = (0..<8).map { Self.item(.user, "task \($0)", minutesAgo: Double(100 - $0)) }
        let manySteps = (0..<20).map { Self.item(.tool, "step \($0)", succeeded: true) }
        let activity = HomeDotsPlan.activity(from: manyTasks + manySteps, isRunning: false)
        #expect(activity.steps.count == HomeDotsPlan.maximumListedStepCount + 1)
        #expect(activity.steps.first?.text == "8 earlier steps")
        #expect(activity.steps.last?.text == "step 19")
        #expect(activity.earlierTasks.count == HomeDotsPlan.maximumEarlierTaskCount)
        #expect(activity.earlierTasks.first?.text == "task 6")

        let thirteenSteps = (0..<13).map { Self.item(.tool, "step \($0)", succeeded: true) }
        let oneOver = HomeDotsPlan.activity(from: [Self.item(.user, "go")] + thirteenSteps, isRunning: false)
        #expect(oneOver.steps.first?.text == "1 earlier step")
    }

    @Test func theStatusLineSaysTheStateStepsDoneAndTime() {
        #expect(HomeDotsPlan.statusLine(dotState: .working, doneStepCount: 3, timeText: "6 min") == "Working \u{00B7} 3 steps done \u{00B7} 6 min")
        #expect(HomeDotsPlan.statusLine(dotState: .done, doneStepCount: 1, timeText: "Yesterday") == "Done \u{00B7} 1 step done \u{00B7} Yesterday")
        #expect(HomeDotsPlan.statusLine(dotState: .needsYou, doneStepCount: 0, timeText: "now") == "Needs you \u{00B7} now")
        #expect(HomeDotsPlan.statusLine(dotState: .failed, doneStepCount: 0, timeText: "2 min") == "Stopped with a problem \u{00B7} 2 min")
        #expect(HomeDotsPlan.statusLine(dotState: .idle, doneStepCount: 4, timeText: "now") == "Ready for a task")
    }

    // MARK: - Logo

    @Test func aRandomLogoIsAlwaysARealOne() {
        for _ in 0..<200 {
            let randomIdentity = HomeDotLogoPicker.randomIdentity()
            #expect((0..<DottieDotIdentity.shapeCount).contains(randomIdentity.shapeIndex))
            #expect((0..<DottieDotIdentity.colourFamilyNames.count).contains(randomIdentity.colourFamilyIndex))
            #expect(randomIdentity.tone == DottieDotIdentity.defaultTone)
        }
    }

    @Test func aDotSavedBeforeLogosLoadsWithoutOne() throws {
        let oldDotJSON = """
        {"id":"\(UUID().uuidString)","name":"Research","purpose":"","createdAt":0,"sessionID":"\(UUID().uuidString)",
         "workspaceFolderName":"research","model":"auto","hasStartedSession":false,"lastActivityAt":0}
        """
        let decodedDot = try JSONDecoder().decode(ClickyAgent.self, from: Data(oldDotJSON.utf8))
        #expect(decodedDot.dotIdentity == nil)
        #expect(decodedDot.name == "Research")
    }

    // MARK: - Speed

    /// The list sorts, filters and builds each Dot's Activity on the main
    /// thread each time it draws. With 50 Dots and a long chat each, that
    /// must stay well under a frame. Timed in this thread's CPU time.
    @Test func buildingTheListAndActivityIsQuick() {
        let longTranscript = [Self.item(.user, "go")] + (0..<400).map { Self.item($0 % 2 == 0 ? .tool : .assistant, "line \($0)", succeeded: true) }
        var roundNanoseconds: [UInt64] = []
        for _ in 0..<15 {
            let startNanoseconds = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
            for _ in 0..<50 {
                let latestKind = HomeDotsPlan.latestMessageKind(in: longTranscript)
                _ = HomeDotsPlan.dotState(isRunning: false, isWaitingForTheUser: false, latestMessageKind: latestKind)
                _ = HomeDotsPlan.activity(from: longTranscript, isRunning: false)
            }
            roundNanoseconds.append(clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) - startNanoseconds)
        }
        // The fastest round counts: in CI's virtual Macs even thread CPU time
        // grows when the other tests crowd the cores, so it takes 15 rounds
        // for one to run uncrowded.
        let fastestRoundMilliseconds = Double(roundNanoseconds.min() ?? .max) / 1_000_000
        #expect(fastestRoundMilliseconds < 16, "50 lists took \(fastestRoundMilliseconds) ms")
    }
}
