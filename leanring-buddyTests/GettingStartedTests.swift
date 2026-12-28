//
//  GettingStartedTests.swift
//  leanring-buddyTests
//
//  The getting started checklist (27 Dec): what ticks each step, the next
//  day's request, when a card is due and what each button changes, the
//  notch card itself, and the whole way from first run to the second day.
//

import Foundation
import Testing
@testable import Dottie

@MainActor
struct GettingStartedTests {
    private typealias Plan = DottieGettingStartedPlan
    private typealias State = DottieGettingStartedState

    private let locale = Locale(identifier: "en_GB")
    private let calendar: Calendar = {
        var londonCalendar = Calendar(identifier: .gregorian)
        londonCalendar.locale = Locale(identifier: "en_GB")
        londonCalendar.timeZone = TimeZone(identifier: "UTC") ?? .current
        return londonCalendar
    }()

    /// 4 January 2027 is a Monday.
    private func date(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2027, month: 1, day: day, hour: hour, minute: minute)) ?? .distantPast
    }

    private func job(name: String = "Add a new client", example: String = "Add a new client Maria Lopez") -> State.Job {
        State.Job(name: name, appName: "DealDesk", places: ["dealdesk.app"], exampleRequest: example, taughtAt: date(4, 10))
    }

    private func lesson(name: String = "Add a new client", taughtAt: Date) -> DottieLesson {
        DottieLesson(taughtAt: taughtAt, name: name, appName: "DealDesk", places: ["dealdesk.app"], summary: "", taskNames: [name],
                     questions: [], testRequest: "\(name) Maria Lopez")
    }

    private func entry(_ userText: String, answer: String = "done", tags: [String] = [], at createdAt: Date) -> ConversationEntry {
        ConversationEntry(id: UUID(), createdAt: createdAt, inputKind: .typed, userText: userText, clickyText: answer,
                          actionTags: tags.map { ConversationActionTag(title: $0, systemImageName: "bolt") })
    }

    // MARK: Ticking the steps

    @Test func aSmallAskCountsWhenDottieDidSomethingOrAnsweredAnOfferedAsk() {
        let startedAt = date(4, 9)
        #expect(Plan.isSmallAskDone(by: entry("open notes", tags: ["Opened Notes"], at: date(4, 10)), startedAt: startedAt))
        #expect(Plan.isSmallAskDone(by: entry(Plan.offeredAsks[0].askText, at: date(4, 10)), startedAt: startedAt))
        // Small talk, an answer that never came, Dottie's own line and older messages don't.
        #expect(!Plan.isSmallAskDone(by: entry("how are you", at: date(4, 10)), startedAt: startedAt))
        #expect(!Plan.isSmallAskDone(by: entry("open notes", answer: "", tags: ["Opened Notes"], at: date(4, 10)), startedAt: startedAt))
        #expect(!Plan.isSmallAskDone(by: entry("", tags: ["Saved for tomorrow"], at: date(4, 10)), startedAt: startedAt))
        #expect(!Plan.isSmallAskDone(by: entry("open notes", tags: ["Opened Notes"], at: date(4, 8)), startedAt: startedAt))
    }

    @Test func theNewestLessonSinceTheStartIsTheJob() {
        let lessons = [lesson(name: "Old job", taughtAt: date(3, 9)), lesson(name: "Second", taughtAt: date(4, 12)), lesson(name: "First", taughtAt: date(4, 11))]
        #expect(Plan.newestLesson(in: lessons, after: date(4, 9))?.name == "Second")
        #expect(Plan.newestLesson(in: lessons, after: date(5, 9)) == nil)
    }

    @Test func theLessonStartsWithWordsDottieCatchesAsTeaching() {
        for jobChoice in Plan.jobChoices.map(Optional.some) + [nil] {
            guard case .startTeaching = DottieLearningPhrase.phrase(in: Plan.lessonRequest(forJobChoice: jobChoice), isWatching: false, isRecordingReplay: false) else {
                Issue.record("not caught as a lesson: \(jobChoice ?? "other")")
                continue
            }
        }
    }

    @Test func aJobInTheUsersOwnWordsIsRecognised() {
        #expect(Plan.isTheJob("add the client Priya Shah in DealDesk", job: job()))
        #expect(!Plan.isTheJob("find the client Priya Shah", job: job()))
        #expect(!Plan.isTheJob("anything", job: job(name: "")))
    }

    // MARK: The next request

    @Test func theNextRequestStartsLikeTheOnesThatWorked() {
        var taughtJob = job()
        #expect(Plan.request(for: taughtJob, details: "Priya Shah") == "Add a new client: Priya Shah")
        taughtJob.requestStart = Plan.requestStart(for: taughtJob, triedRequest: "add a new client Sam Cho")
        #expect(Plan.request(for: taughtJob, details: " Priya Shah ") == "Add a new client Priya Shah")
        // The whole request typed out is used as it is.
        #expect(Plan.request(for: taughtJob, details: "add client Priya Shah") == "add client Priya Shah")
    }

    @Test func namesTheTwoRequestsShareAreLeftOut() {
        #expect(Plan.requestStart(for: job(example: "Add a new client Sam Lee"), triedRequest: "Add a new client Sam Cho") == "Add a new client")
        // Tried without changing the example: only the job's own words count.
        #expect(Plan.requestStart(for: job(), triedRequest: "Add a new client Maria Lopez") == "Add a new client")
        #expect(Plan.requestStart(for: job(), triedRequest: "Put Sam Cho in") == nil)
    }

    @Test func aJobWithNewDetailsEachTimeNeverRunsWithoutThem() {
        #expect(Plan.needsDetails(job()))
        #expect(Plan.request(for: job(), details: "  ") == nil)
        let sameEveryDay = job(name: "Export the daily report", example: "Export the daily report in DealDesk")
        #expect(!Plan.needsDetails(sameEveryDay))
        #expect(Plan.request(for: sameEveryDay, details: "") == "Export the daily report in DealDesk")
    }

    // MARK: Times

    @Test func weekdaysSkipTheWeekendWhereTheUserLives() {
        // Friday 8 January to Monday 11 January.
        #expect(Plan.nextWeekday(hour: 9, minute: 0, after: date(8, 10), calendar: calendar) == date(11, 9))
        #expect(Plan.tomorrow(hour: 9, minute: 0, after: date(8, 10), calendar: calendar) == date(9, 9))
        // In Egypt the weekend is Friday and Saturday.
        var cairoCalendar = calendar
        cairoCalendar.locale = Locale(identifier: "ar_EG")
        #expect(Plan.nextWeekday(hour: 9, minute: 0, after: date(7, 10), calendar: cairoCalendar) == date(10, 9))
    }

    @Test func aNewTimeKeepsTheBookedDayUnlessItHasPassed() {
        let bookedAsk = Plan.booked(hour: 9, minute: 0, now: date(4, 12), calendar: calendar)
        #expect(Plan.rebooked(bookedAsk, hour: 14, minute: 30, now: date(4, 13), calendar: calendar).nextAt == date(5, 14, 30))
        #expect(Plan.rebooked(bookedAsk, hour: 14, minute: 30, now: date(5, 10), calendar: calendar).nextAt == date(5, 14, 30))
        #expect(Plan.rebooked(bookedAsk, hour: 8, minute: 0, now: date(5, 10), calendar: calendar).nextAt == date(6, 8))
    }

    @Test func anIgnoredCardComesBackOnceThatDay() {
        let bookedAsk = Plan.booked(hour: 9, minute: 0, now: date(4, 12), calendar: calendar)
        let secondTry = Plan.afterBeingIgnored(bookedAsk, now: date(5, 9, 15), calendar: calendar)
        #expect(secondTry.nextAt == date(5, 10, 15))
        let nextDay = Plan.afterBeingIgnored(secondTry, now: date(5, 10, 30), calendar: calendar)
        #expect(nextDay.nextAt == date(6, 9))
        #expect(nextDay.timesIgnored == 0)
    }

    // MARK: Which card, and its words

    @Test func theCalendarIsOfferedOnlyToSomeoneWhoStoppedAfterTheSmallAsk() {
        var state = State(startedAt: date(4, 9), stepsDone: 2, smallAskDoneAt: date(4, 10))
        #expect(Plan.dueCard(state, now: date(4, 10, 1)) == nil)
        #expect(Plan.dueCard(state, now: date(4, 10, 2)) == .calendarOffer)
        state.isHidden = true
        #expect(Plan.dueCard(state, now: date(4, 11)) == nil)
        state.isHidden = false
        state.wasCalendarOffered = true
        #expect(Plan.dueCard(state, now: date(4, 11)) == nil)
        state.wasCalendarOffered = false
        state.job = job()
        #expect(Plan.dueCard(state, now: date(4, 11)) == nil)
    }

    @Test func theJobGoesBeforeTheCalendarAndTheFinishBeforeBoth() {
        var state = State(startedAt: date(4, 9), stepsDone: 4, job: job(),
                          jobAsk: Plan.booked(hour: 9, minute: 0, now: date(4, 12), calendar: calendar),
                          calendarAsk: Plan.booked(hour: 9, minute: 0, now: date(4, 12), calendar: calendar))
        #expect(Plan.dueCard(state, now: date(5, 8, 59)) == nil)
        #expect(Plan.dueCard(state, now: date(5, 9)) == .job)
        state.jobAsk = nil
        #expect(Plan.dueCard(state, now: date(5, 9)) == .calendar)
        state.isFinishCardDue = true
        #expect(Plan.dueCard(state, now: date(5, 9)) == .finish)
    }

    private func card(_ dueCard: Plan.DueCard, _ state: State, events: [DottieCalendarGlance]? = nil, at now: Date) -> NotchAsk? {
        Plan.card(dueCard, state: state, events: events, now: now, calendar: calendar, locale: locale)
    }

    @Test func theMorningCardAsksForTheJobByName() {
        var state = State(startedAt: date(4, 9), stepsDone: 4, job: job(),
                          jobAsk: Plan.booked(hour: 9, minute: 0, now: date(4, 12), calendar: calendar))
        let morningCard = card(.job, state, at: date(5, 9))
        #expect(morningCard?.title == "Good morning. Ready to add a new client?")
        #expect(morningCard?.detail == "Yesterday you showed me how.")
        #expect(morningCard?.buttons.map(\.title) == ["Do it", "In an hour", "Not today"])
        #expect(morningCard?.buttons.first?.needsText == true)
        #expect(card(.job, state, at: date(6, 14))?.detail == "On Monday you showed me how.")
        // Once it repeats, it can be stopped from the card.
        state.jobAsk?.repeatsOnWeekdays = true
        #expect(card(.job, state, at: date(5, 9))?.buttons.last?.title == "Stop asking")
        state.job = nil
        #expect(card(.job, state, at: date(5, 9)) == nil)
    }

    @Test func theCalendarCardListsTodayAndNeedsTheCalendar() {
        let state = State(startedAt: date(4, 9), stepsDone: 2, calendarAsk: Plan.booked(hour: 9, minute: 0, now: date(4, 12), calendar: calendar))
        let events = [DottieCalendarGlance(title: "Holiday", startsAt: date(5, 0), isAllDay: true)]
            + (10...13).map { DottieCalendarGlance(title: "Call \($0)", startsAt: date(5, $0), isAllDay: false) }
        let calendarCard = card(.calendar, state, events: events, at: date(5, 9))
        #expect(calendarCard?.title == "Good morning. Five things today.")
        #expect(calendarCard?.lines == ["All day  Holiday", "10:00  Call 10", "11:00  Call 11", "and 2 more"])
        #expect(card(.calendar, state, events: [], at: date(5, 9))?.title == "Good morning. Nothing today.")
        #expect(card(.calendar, state, events: nil, at: date(5, 9)) == nil)
        #expect(card(.calendarOffer, state, events: events, at: date(5, 10, 30))?.title == "Five things today, Call 11 at 11:00")
    }

    @Test func aRunWithNoMeasuredTimeClaimsNone() {
        var state = State(startedAt: date(4, 9), stepsDone: 5, job: job(), isFinishCardDue: true)
        #expect(card(.finish, state, at: date(5, 9))?.title == "Done.")
        state.finishingRunSeconds = 38
        #expect(card(.finish, state, at: date(5, 9))?.title == "Done. That took 38 seconds.")
        state.finishingRunSeconds = 150
        #expect(card(.finish, state, at: date(5, 9))?.title == "Done. That took 3 minutes.")
    }

    @Test func eachButtonOfTheJobCardMovesTheAsk() {
        let state = State(startedAt: date(4, 9), stepsDone: 4, job: job(),
                          jobAsk: Plan.booked(hour: 9, minute: 0, now: date(7, 12), calendar: calendar))
        func nextAsk(after cardButton: Plan.CardButton) -> Date? {
            Plan.state(state, after: cardButton, on: .job, now: date(8, 9, 5), calendar: calendar).jobAsk?.nextAt
        }
        #expect(nextAsk(after: .inAnHour) == date(8, 10, 5))
        #expect(nextAsk(after: .notToday) == date(11, 9))
        #expect(nextAsk(after: .doIt) == date(11, 9))
        #expect(nextAsk(after: .stopAsking) == nil)
    }

    @Test func theCalendarCardRepeatsOnlyWhenAsked() {
        let state = State(startedAt: date(4, 9), stepsDone: 2, calendarAsk: Plan.booked(hour: 9, minute: 0, now: date(4, 12), calendar: calendar))
        #expect(Plan.state(state, after: .noThanks, on: .calendar, now: date(5, 9), calendar: calendar).calendarAsk == nil)
        let repeating = Plan.state(state, after: .everyWeekday, on: .calendar, now: date(5, 9), calendar: calendar)
        #expect(repeating.calendarAsk?.nextAt == date(6, 9))
        #expect(Plan.state(repeating, after: .noThanks, on: .calendar, now: date(6, 9), calendar: calendar).calendarAsk?.nextAt == date(7, 9))
        #expect(Plan.state(repeating, after: .stopAsking, on: .calendar, now: date(6, 9), calendar: calendar).calendarAsk == nil)
    }

    @Test func theLastStepNeedsAnotherDay() {
        let taught = State(startedAt: date(4, 9), stepsDone: 3, job: job())
        let tried = Plan.state(taught, afterJobWorked: "Add a new client Sam Cho", seconds: 41, wasBookedAsk: false, now: date(4, 11), calendar: calendar)
        #expect(tried.stepsDone == 4)
        let sameDay = Plan.state(tried, afterJobWorked: "Add a new client Ann Ray", seconds: 30, wasBookedAsk: false, now: date(4, 15), calendar: calendar)
        #expect(sameDay.stepsDone == 4)
        let nextDay = Plan.state(tried, afterJobWorked: "Add a new client Ann Ray", seconds: 30, wasBookedAsk: false, now: date(5, 8), calendar: calendar)
        #expect(nextDay.isFinished && nextDay.isFinishCardDue)
        #expect(Plan.state(nextDay, afterJobWorked: "Add a new client Bo Li", seconds: 9, wasBookedAsk: true, now: date(6, 9), calendar: calendar) == nextDay)
    }

    @Test func jobNamesReadWellInsideASentence() {
        #expect(Plan.inSentence("Add a new client") == "add a new client")
        #expect(Plan.inSentence("PDF export") == "PDF export")
        #expect(Plan.inSentence("") == "")
    }

    // MARK: The notch card

    private let detailsAsk = NotchAsk(id: "job", title: "Ready?", detail: "", fieldPlaceholder: "Details", buttons: [
        NotchAsk.Button(id: "doIt", title: "Do it", kind: .primary, needsText: true),
        NotchAsk.Button(id: "notToday", title: "Not today", kind: .plain)
    ])

    @Test func theCardWaitsForItsDetailsAndAnswersOnce() {
        let notchPresenter = NotchPresenter()
        var answers: [String] = []
        #expect(notchPresenter.showAsk(detailsAsk) { answers.append("\($0): \($1)") })
        #expect(notchPresenter.islandPresentation == .expanded)
        notchPresenter.answerAsk(detailsAsk.buttons[0])
        #expect(answers.isEmpty && notchPresenter.surface == .ask)
        notchPresenter.askDraftText = " Priya Shah "
        notchPresenter.answerAsk(detailsAsk.buttons[0])
        notchPresenter.answerAsk(detailsAsk.buttons[1])
        #expect(answers == ["doIt: Priya Shah"])
        #expect(notchPresenter.surface == .compact && notchPresenter.askDraftText.isEmpty)
    }

    @Test func theCardNeverCoversSomethingElseAndComesBackAfterIt() {
        let notchPresenter = NotchPresenter()
        notchPresenter.showListening()
        #expect(!notchPresenter.showAsk(detailsAsk) { _, _ in })
        notchPresenter.collapse()
        #expect(notchPresenter.showAsk(detailsAsk) { _, _ in })
        notchPresenter.showListening()
        notchPresenter.collapse()
        #expect(notchPresenter.surface == .ask)
        notchPresenter.showScreenTaskStep("opening gmail")
        #expect(notchPresenter.surface == .screenTask)
        notchPresenter.endScreenTask()
        #expect(notchPresenter.surface == .ask)
    }

    @Test func anotherCardDoesNotCoverAnAnswerBeingTyped() {
        let notchPresenter = NotchPresenter()
        _ = notchPresenter.showAsk(detailsAsk) { _, _ in }
        notchPresenter.askDraftText = "Priya"
        notchPresenter.showCard(title: "Download", text: "It finished.")
        #expect(notchPresenter.surface == .ask)
        notchPresenter.withdrawAsk()
        #expect(notchPresenter.surface == .textResponse)
    }

    @Test func aCardThatShowsUpNeverTakesTheKeyboard() {
        #expect(NotchWindowManager.keyboardFocusChange(from: .compact, to: .ask) == .giveBack)
        #expect(NotchWindowManager.keyboardFocusChange(from: .ask, to: .ask) == .leave)
        #expect(NotchWindowManager.keyboardFocusChange(from: .ask, to: .compact) == .giveBack)
        #expect(NotchWindowManager.keyboardFocusChange(from: .compact, to: .textInput) == .take)
    }

    // MARK: The whole way

    /// Stands in for the notch, the screen and the calendar.
    @MainActor
    private final class PretendMac {
        var now: Date
        var shownCard: NotchAsk?
        var pressButton: ((String, String) -> Void)?
        var isBadMoment = false
        var canUseMouse = true
        var isCalendarAllowed = true
        var events: [DottieCalendarGlance]?
        var startedJobs: [String] = []
        var openedPlaces: [String?] = []
        var homeLines: [String] = []
        var timesHomeOpened = 0
        var reminders: [String: Date] = [:]
        let fileURL = FileManager.default.temporaryDirectory.appendingPathComponent("getting-started-\(UUID().uuidString).json")

        init(now: Date) { self.now = now }

        func open(calendar: Calendar, locale: Locale) -> DottieGettingStarted {
            let gettingStarted = DottieGettingStarted(fileURL: fileURL, calendar: calendar, locale: locale) { [unowned self] in now }
            gettingStarted.use(DottieGettingStarted.Surroundings(
                showCard: { [unowned self] ask, onAnswer in
                    shownCard = ask
                    pressButton = onAnswer
                    return true
                },
                withdrawCard: { [unowned self] in shownCard = nil },
                isBadMoment: { [unowned self] in isBadMoment },
                isCardInUse: { false },
                startJob: { [unowned self] requestText, placeKey in
                    guard canUseMouse else { return false }
                    startedJobs.append(requestText)
                    openedPlaces.append(placeKey)
                    return true
                },
                sayInHome: { [unowned self] text, _ in homeLines.append(text) },
                showHome: { [unowned self] in timesHomeOpened += 1 },
                setReminder: { [unowned self] askName, _, date in reminders[askName] = date },
                allowCalendar: { [unowned self] in isCalendarAllowed },
                eventsToday: { [unowned self] in events }
            ))
            return gettingStarted
        }

        func press(_ cardButton: DottieGettingStartedPlan.CardButton, typing typedText: String = "") {
            shownCard = nil
            pressButton?(cardButton.rawValue, typedText)
        }
    }

    /// Lets the tasks the checklist started get their turn, until `condition`.
    private func waitUntil(_ condition: () -> Bool) async {
        for _ in 0..<1_000 where !condition() { await Task.yield() }
    }

    @Test func fromFirstRunToTheSecondDay() async {
        let mac = PretendMac(now: date(4, 9))
        defer { try? FileManager.default.removeItem(at: mac.fileURL) }
        var gettingStarted = mac.open(calendar: calendar, locale: locale)
        #expect(gettingStarted.state == nil)
        gettingStarted.begin()
        #expect(gettingStarted.state?.stepsDone == 1)

        gettingStarted.noteConversation([entry("open notes", tags: ["Opened Notes"], at: date(4, 9, 5))])
        #expect(gettingStarted.state?.stepsDone == 2)

        gettingStarted.noteLessonStartedFromChecklist()
        gettingStarted.noteLessons([lesson(taughtAt: date(4, 10))])
        #expect(gettingStarted.state?.stepsDone == 3)
        #expect(mac.timesHomeOpened == 1)

        // The first try fails, the second works in 41 seconds.
        gettingStarted.tryJob("Add a new client Sam Cho")
        await waitUntil { mac.startedJobs.count == 1 }
        gettingStarted.noteScreenJobEnded("Add a new client Sam Cho", result: .failed)
        #expect(gettingStarted.state?.job?.didLastTryFail == true)
        gettingStarted.tryJob("Add a new client Sam Cho")
        await waitUntil { mac.startedJobs.count == 2 }
        gettingStarted.noteScreenJobStarted("Add a new client Sam Cho")
        mac.now = mac.now.addingTimeInterval(41)
        gettingStarted.noteScreenJobEnded("Add a new client Sam Cho", result: .worked)
        #expect(gettingStarted.state?.stepsDone == 4)
        #expect(gettingStarted.state?.job?.lastTrySeconds == 41)
        #expect(mac.openedPlaces.last == "dealdesk.app")

        gettingStarted.bookJob(hour: 9, minute: 0)
        #expect(gettingStarted.state?.isStripShown == true)
        #expect(mac.homeLines == ["Tomorrow at 09:00, I\u{2019}ll ask you in the notch and we\u{2019}ll add a new client together."])
        #expect(mac.reminders["job"] == date(5, 9, 2))
        gettingStarted.check()
        #expect(mac.shownCard == nil)

        // The next morning, after a restart: busy first, then the card.
        mac.now = date(5, 9)
        gettingStarted = mac.open(calendar: calendar, locale: locale)
        mac.isBadMoment = true
        gettingStarted.check()
        #expect(mac.shownCard == nil)
        mac.isBadMoment = false
        gettingStarted.check()
        #expect(mac.shownCard?.title == "Good morning. Ready to add a new client?")
        #expect(mac.reminders["job"] == nil)
        mac.press(.doIt, typing: "Priya Shah")
        await waitUntil { mac.startedJobs.count == 3 }
        #expect(mac.startedJobs.last == "Add a new client Priya Shah")
        gettingStarted.noteScreenJobStarted("Add a new client Priya Shah")
        mac.now = mac.now.addingTimeInterval(38)
        gettingStarted.noteScreenJobEnded("Add a new client Priya Shah", result: .worked)

        gettingStarted.check()
        #expect(mac.shownCard?.title == "Done. That took 38 seconds.")
        mac.press(.everyWeekday)
        #expect(gettingStarted.state?.isChecklistShown == false)
        #expect(gettingStarted.state?.jobAsk?.nextAt == date(6, 9))
        // The client's name was only ever in the request, never in the file.
        let savedText = (try? String(contentsOf: mac.fileURL, encoding: .utf8)) ?? ""
        #expect(!savedText.isEmpty && !savedText.contains("Priya") && !savedText.contains("Sam Cho"))
    }

    @Test func someoneWhoStopsEarlyGetsTheirCalendarTheNextDay() async {
        let mac = PretendMac(now: date(4, 9))
        defer { try? FileManager.default.removeItem(at: mac.fileURL) }
        let gettingStarted = mac.open(calendar: calendar, locale: locale)
        gettingStarted.begin()
        gettingStarted.noteConversation([entry(Plan.offeredAsks[0].askText, at: date(4, 9))])
        mac.now = date(4, 9, 2)
        gettingStarted.check()
        #expect(mac.shownCard?.title == "Your day at a glance")
        mac.press(.bookCalendar)
        await waitUntil { gettingStarted.state?.calendarAsk != nil }
        mac.now = date(5, 9)
        mac.events = [DottieCalendarGlance(title: "Dentist", startsAt: date(5, 11, 30), isAllDay: false)]
        gettingStarted.check()
        #expect(mac.shownCard?.lines == ["11:30  Dentist"])
        mac.press(.noThanks)
        #expect(gettingStarted.state?.calendarAsk == nil)
    }

    @Test func aCalendarThatIsNotAllowedIsSaidAndNotBooked() async {
        let mac = PretendMac(now: date(4, 9))
        defer { try? FileManager.default.removeItem(at: mac.fileURL) }
        mac.isCalendarAllowed = false
        let gettingStarted = mac.open(calendar: calendar, locale: locale)
        gettingStarted.begin()
        gettingStarted.noteConversation([entry(Plan.offeredAsks[0].askText, at: date(4, 9))])
        mac.now = date(4, 9, 2)
        gettingStarted.check()
        mac.press(.bookCalendar)
        await waitUntil { !mac.homeLines.isEmpty }
        #expect(mac.homeLines.count == 1)
        #expect(gettingStarted.state?.calendarAsk == nil)
    }

    /// A checklist at step 4 with the job booked for the 5th at 9:00.
    private func bookedChecklist(on mac: PretendMac) -> DottieGettingStarted {
        let gettingStarted = mac.open(calendar: calendar, locale: locale)
        gettingStarted.begin()
        gettingStarted.noteLessons([lesson(taughtAt: date(4, 10))])
        gettingStarted.noteScreenJobEnded("add a new client Sam Cho", result: .worked)
        gettingStarted.bookJob(hour: 9, minute: 0)
        return gettingStarted
    }

    @Test func aCardNobodyAnswersFoldsAwayAndComesBackInAnHour() {
        let mac = PretendMac(now: date(4, 9))
        defer { try? FileManager.default.removeItem(at: mac.fileURL) }
        let gettingStarted = bookedChecklist(on: mac)
        mac.now = date(5, 9)
        gettingStarted.check()
        mac.now = date(5, 9, 14)
        gettingStarted.check()
        #expect(mac.shownCard != nil)
        mac.now = date(5, 9, 15)
        gettingStarted.check()
        #expect(mac.shownCard == nil)
        #expect(gettingStarted.state?.jobAsk?.nextAt == date(5, 10, 15))
    }

    @Test func aFailedMorningAsksAgainTheNextWeekday() async {
        let mac = PretendMac(now: date(4, 9))
        defer { try? FileManager.default.removeItem(at: mac.fileURL) }
        let gettingStarted = bookedChecklist(on: mac)
        mac.now = date(5, 9)
        #expect(gettingStarted.isJobDue)
        gettingStarted.doBookedJob(details: "")
        #expect(gettingStarted.isJobDue)
        gettingStarted.doBookedJob(details: "Priya Shah")
        await waitUntil { mac.startedJobs.count == 1 }
        gettingStarted.noteScreenJobEnded("Add a new client Priya Shah", result: .failed)
        #expect(gettingStarted.state?.stepsDone == 4)
        #expect(gettingStarted.state?.jobAsk?.nextAt == date(6, 9))
    }

    @Test func withoutAccessibilityTheTrySaysSo() async {
        let mac = PretendMac(now: date(4, 9))
        defer { try? FileManager.default.removeItem(at: mac.fileURL) }
        mac.canUseMouse = false
        let gettingStarted = mac.open(calendar: calendar, locale: locale)
        gettingStarted.begin()
        gettingStarted.noteLessons([lesson(taughtAt: date(4, 10))])
        gettingStarted.tryJob("Add a new client Sam Cho")
        await waitUntil { gettingStarted.needsAccessibility }
        #expect(gettingStarted.needsAccessibility)
        #expect(mac.timesHomeOpened == 1)
        #expect(gettingStarted.state?.stepsDone == 3)
    }

    @Test func forgettingTheAppTakesItsJobAndItsAsk() {
        let mac = PretendMac(now: date(4, 9))
        defer { try? FileManager.default.removeItem(at: mac.fileURL) }
        let gettingStarted = bookedChecklist(on: mac)
        gettingStarted.forgetJob(inPlace: "kaggle.com")
        #expect(gettingStarted.state?.job != nil)
        gettingStarted.forgetJob(inPlace: "DealDesk.app")
        #expect(gettingStarted.state?.job == nil && gettingStarted.state?.jobAsk == nil)
        #expect(gettingStarted.state?.stepsDone == 2)
        #expect(mac.reminders["job"] == nil)
    }

    @Test func aHiddenChecklistComesBackWhereItWas() {
        let mac = PretendMac(now: date(4, 9))
        defer { try? FileManager.default.removeItem(at: mac.fileURL) }
        let gettingStarted = mac.open(calendar: calendar, locale: locale)
        gettingStarted.begin()
        gettingStarted.hide()
        #expect(gettingStarted.state?.isChecklistShown == false)
        let afterRestart = mac.open(calendar: calendar, locale: locale)
        // A second first run doesn't start over.
        afterRestart.begin()
        #expect(afterRestart.state?.isChecklistShown == false)
        afterRestart.showAgain()
        #expect(afterRestart.state?.isChecklistShown == true)
    }
}
