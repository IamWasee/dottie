//
//  DottieGettingStartedPlan.swift
//  leanring-buddy
//
//  The pure parts of the getting started checklist (Wasee, 27 Dec: "a
//  reason to come back tomorrow"): say hi, ask one small thing, show Dottie
//  a job, let her try it while the user watches, and tomorrow she does it
//  with them at a time they picked. What ticks each step, when the next ask
//  is due, the words of each notch card and what each button changes. Kept
//  apart from DottieGettingStarted so it can be unit tested.
//

import Foundation

/// Everything the checklist remembers. No file means a user from before the
/// checklist, who never sees it.
struct DottieGettingStartedState: Codable, Equatable {
    /// The job the user showed Dottie.
    struct Job: Codable, Equatable {
        var name: String
        var appName: String
        /// The apps (bundle identifiers) and sites it was shown in.
        var places: [String]
        /// A request to try it with, from the lesson's own example.
        var exampleRequest: String
        var taughtAt: Date
        /// The words the next request starts with ("Add a new client"). The
        /// details typed after them are never kept.
        var requestStart: String?
        var triedAt: Date?
        var lastTrySeconds: Int?
        var didLastTryFail = false
    }

    /// A time Dottie asks at, once or every weekday.
    struct BookedAsk: Codable, Equatable {
        var nextAt: Date
        var hour: Int
        var minute: Int
        var repeatsOnWeekdays = false
        /// Cards left unanswered in a row; the second waits for the next weekday.
        var timesIgnored = 0
    }

    var startedAt: Date
    var stepsDone = 1
    var isHidden = false
    var smallAskDoneAt: Date?
    var job: Job?
    var jobAsk: BookedAsk?
    var calendarAsk: BookedAsk?
    var wasCalendarOffered = false
    /// The last step is done and the "same time every weekday?" card waits.
    var isFinishCardDue = false
    var finishingRunSeconds: Int?
    /// The time the user picked last, offered again.
    var pickedHour = 9
    var pickedMinute = 0

    var isFinished: Bool { stepsDone >= DottieGettingStartedPlan.stepCount }
    var isChecklistShown: Bool { !isHidden && !isFinished }
    /// The checklist folds into one line once only tomorrow's ask is left.
    var isStripShown: Bool { isChecklistShown && stepsDone == 4 && jobAsk != nil }
}

/// One of today's events, as the calendar card needs it.
struct DottieCalendarGlance: Equatable {
    let title: String
    let startsAt: Date
    let isAllDay: Bool
}

enum DottieGettingStartedPlan {
    static let stepCount = 5
    static let offeredAsks: [(systemImageName: String, askText: String)] = [
        ("calendar", "What\u{2019}s on my calendar today?"),
        ("square.and.pencil", "Open Notes and start a shopping list"),
        ("rectangle.lefthalf.filled", "Move this window to the left half")
    ]
    static let jobChoices = ["Add a new client", "Fill in a form", "Update a sheet"]
    /// How long after the first small ask the calendar is offered to someone
    /// who hasn't started showing Dottie a job.
    static let calendarOfferDelaySeconds: TimeInterval = 90
    /// A card nobody answers folds away after this long.
    static let cardStaysSeconds: TimeInterval = 15 * 60
    static let laterSeconds: TimeInterval = 60 * 60
    static let maximumCalendarLines = 3

    // MARK: Ticking the steps

    /// Dottie did something for the user, or answered one of the offered
    /// asks (reading the calendar leaves no tag).
    static func isSmallAskDone(by entry: ConversationEntry, startedAt: Date) -> Bool {
        guard entry.createdAt >= startedAt, !entry.userText.isEmpty, !entry.clickyText.isEmpty else { return false }
        if entry.actionTags?.isEmpty == false { return true }
        return offeredAsks.contains { $0.askText.caseInsensitiveCompare(entry.userText) == .orderedSame }
    }

    static func newestLesson(in lessons: [DottieLesson], after startedAt: Date) -> DottieLesson? {
        lessons.filter { $0.taughtAt >= startedAt }.max { $0.taughtAt < $1.taughtAt }
    }

    static func job(from lesson: DottieLesson) -> DottieGettingStartedState.Job {
        DottieGettingStartedState.Job(name: lesson.name, appName: lesson.appName, places: lesson.places,
                                      exampleRequest: lesson.testRequest, taughtAt: lesson.taughtAt)
    }

    static func lessonRequest(forJobChoice jobChoice: String?) -> String {
        jobChoice.map { "let me teach you how to \(inSentence($0))" } ?? "let me teach you"
    }

    /// Whether a screen job the user asked for in their own words is the job
    /// they showed: all the words of its name are in the request.
    static func isTheJob(_ requestText: String, job: DottieGettingStartedState.Job) -> Bool {
        let nameWords = DottieTaskMatching.contentWords(job.name)
        return !nameWords.isEmpty && nameWords.isSubset(of: DottieTaskMatching.contentWords(requestText))
    }

    // MARK: The next request

    /// The words the example and the tried request both start with, so the
    /// next request reads like the ones the saved task knows. Names both
    /// happen to share are dropped.
    static func requestStart(for job: DottieGettingStartedState.Job, triedRequest: String) -> String? {
        let exampleWords = words(job.exampleRequest)
        let isUnchangedExample = exampleWords.map(comparable) == words(triedRequest).map(comparable)
        let otherWords = words(isUnchangedExample ? job.name : triedRequest)
        var sharedWords = zip(exampleWords, otherWords)
            .prefix(while: { exampleWord, otherWord in comparable(exampleWord) == comparable(otherWord) })
            .map { exampleWord, _ in exampleWord }
        let wordsOfTheJob = Set(words(job.name + " " + job.appName).map(comparable))
        while let lastWord = sharedWords.last, let firstCharacter = lastWord.first,
              firstCharacter.isUppercase || firstCharacter.isNumber, !wordsOfTheJob.contains(comparable(lastWord)) {
            sharedWords.removeLast()
        }
        return sharedWords.count >= 2 ? sharedWords.joined(separator: " ") : nil
    }

    /// A job whose example names someone or something needs new details each
    /// time; without them Dottie would do yesterday's one again.
    static func needsDetails(_ job: DottieGettingStartedState.Job) -> Bool {
        let wordsOfTheJob = DottieTaskMatching.contentWords(job.name + " " + job.appName)
        return !DottieTaskMatching.contentWords(job.exampleRequest).subtracting(wordsOfTheJob).isEmpty
    }

    /// Nil when the job needs details and none were typed.
    static func request(for job: DottieGettingStartedState.Job, details: String) -> String? {
        let trimmedDetails = details.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedDetails.isEmpty else {
            return needsDetails(job) ? nil : job.exampleRequest
        }
        if isTheJob(trimmedDetails, job: job) { return trimmedDetails }
        return job.requestStart.map { "\($0) \(trimmedDetails)" } ?? "\(job.name): \(trimmedDetails)"
    }

    // MARK: Times

    static func tomorrow(hour: Int, minute: Int, after now: Date, calendar: Calendar) -> Date {
        day(1, after: now, hour: hour, minute: minute, calendar: calendar)
    }

    /// The next day that isn't a weekend where the user lives.
    static func nextWeekday(hour: Int, minute: Int, after now: Date, calendar: Calendar) -> Date {
        for dayCount in 1...7 {
            let candidate = day(dayCount, after: now, hour: hour, minute: minute, calendar: calendar)
            if !calendar.isDateInWeekend(candidate) { return candidate }
        }
        return tomorrow(hour: hour, minute: minute, after: now, calendar: calendar)
    }

    private static func day(_ dayCount: Int, after now: Date, hour: Int, minute: Int, calendar: Calendar) -> Date {
        let startOfDay = calendar.date(byAdding: .day, value: dayCount, to: calendar.startOfDay(for: now)) ?? now.addingTimeInterval(86_400)
        return calendar.date(bySettingHour: hour, minute: minute, second: 0, of: startOfDay) ?? startOfDay
    }

    static func booked(hour: Int, minute: Int, now: Date, calendar: Calendar) -> DottieGettingStartedState.BookedAsk {
        DottieGettingStartedState.BookedAsk(nextAt: tomorrow(hour: hour, minute: minute, after: now, calendar: calendar), hour: hour, minute: minute)
    }

    /// A new time keeps the day that was booked, unless that has passed.
    static func rebooked(_ ask: DottieGettingStartedState.BookedAsk, hour: Int, minute: Int,
                         now: Date, calendar: Calendar) -> DottieGettingStartedState.BookedAsk {
        var changedAsk = ask
        changedAsk.hour = hour
        changedAsk.minute = minute
        changedAsk.timesIgnored = 0
        let sameDay = calendar.date(bySettingHour: hour, minute: minute, second: 0, of: ask.nextAt)
        changedAsk.nextAt = sameDay.flatMap { $0 > now ? $0 : nil } ?? tomorrow(hour: hour, minute: minute, after: now, calendar: calendar)
        return changedAsk
    }

    static func movedToNextWeekday(_ ask: DottieGettingStartedState.BookedAsk, now: Date, calendar: Calendar) -> DottieGettingStartedState.BookedAsk {
        var movedAsk = ask
        movedAsk.nextAt = nextWeekday(hour: ask.hour, minute: ask.minute, after: now, calendar: calendar)
        movedAsk.timesIgnored = 0
        return movedAsk
    }

    /// Nobody answered: once more in an hour, then not until the next weekday.
    static func afterBeingIgnored(_ ask: DottieGettingStartedState.BookedAsk, now: Date, calendar: Calendar) -> DottieGettingStartedState.BookedAsk {
        guard ask.timesIgnored == 0 else { return movedToNextWeekday(ask, now: now, calendar: calendar) }
        var laterAsk = ask
        laterAsk.nextAt = now.addingTimeInterval(laterSeconds)
        laterAsk.timesIgnored = 1
        return laterAsk
    }

    // MARK: Which card is due

    enum DueCard: String {
        case finish
        case job
        case calendar
        case calendarOffer
    }

    static func dueCard(_ state: DottieGettingStartedState, now: Date) -> DueCard? {
        if state.isFinishCardDue { return .finish }
        if state.job != nil, let jobAsk = state.jobAsk, jobAsk.nextAt <= now { return .job }
        if let calendarAsk = state.calendarAsk, calendarAsk.nextAt <= now { return .calendar }
        if let smallAskDoneAt = state.smallAskDoneAt, state.isChecklistShown, state.stepsDone == 2, state.job == nil,
           !state.wasCalendarOffered, now >= smallAskDoneAt.addingTimeInterval(calendarOfferDelaySeconds) {
            return .calendarOffer
        }
        return nil
    }

    // MARK: The cards

    enum CardButton: String {
        case doIt
        case inAnHour
        case notToday
        case stopAsking
        case everyWeekday
        case noThanks
        case bookCalendar
    }

    /// Nil when there is nothing to show for it (the job was forgotten, or
    /// the calendar can't be read any more).
    static func card(_ dueCard: DueCard, state: DottieGettingStartedState, events: [DottieCalendarGlance]?,
                     now: Date, calendar: Calendar, locale: Locale) -> NotchAsk? {
        switch dueCard {
        case .finish:
            let duration = state.finishingRunSeconds.map { " That took \(durationText(seconds: $0))." } ?? ""
            return NotchAsk(
                id: dueCard.rawValue,
                title: "Done.\(duration)",
                detail: "Getting started is done. Ask you every weekday at \(timeText(hour: state.pickedHour, minute: state.pickedMinute, calendar: calendar, locale: locale))?",
                showsFullProgressBar: true,
                buttons: [button(.everyWeekday, "Every weekday", .primary), button(.noThanks, "No, I\u{2019}ll ask you", .plain)]
            )
        case .job:
            guard let job = state.job, let jobAsk = state.jobAsk else { return nil }
            var buttons = [
                NotchAsk.Button(id: CardButton.doIt.rawValue, title: "Do it", kind: .primary, needsText: needsDetails(job)),
                button(.inAnHour, "In an hour", .secondary),
                button(.notToday, "Not today", .plain)
            ]
            if jobAsk.repeatsOnWeekdays { buttons.append(button(.stopAsking, "Stop asking", .plain)) }
            return NotchAsk(
                id: dueCard.rawValue,
                title: "\(greeting(at: now, calendar: calendar)). Ready to \(inSentence(job.name))?",
                detail: jobAsk.repeatsOnWeekdays ? job.appName : "\(taughtDayText(job.taughtAt, now: now, calendar: calendar, locale: locale)) you showed me how.",
                fieldPlaceholder: needsDetails(job) ? "Details for this one" : nil,
                buttons: buttons
            )
        case .calendar:
            guard let events, let calendarAsk = state.calendarAsk else { return nil }
            return NotchAsk(
                id: dueCard.rawValue,
                title: "\(greeting(at: now, calendar: calendar)). \(eventCountText(events.count)) today.",
                detail: "",
                lines: eventLines(events, calendar: calendar, locale: locale),
                buttons: calendarAsk.repeatsOnWeekdays
                    ? [button(.noThanks, "Thanks", .primary), button(.stopAsking, "Stop asking", .plain)]
                    : [button(.everyWeekday, "Every weekday", .primary), button(.noThanks, "Thanks", .plain)]
            )
        case .calendarOffer:
            return NotchAsk(
                id: dueCard.rawValue,
                title: events.map { todayAtAGlance($0, now: now, calendar: calendar, locale: locale) } ?? "Your day at a glance",
                detail: "Want tomorrow\u{2019}s list when you sit down?",
                buttons: [
                    button(.bookCalendar, "Tomorrow at \(timeText(hour: state.pickedHour, minute: state.pickedMinute, calendar: calendar, locale: locale))", .primary),
                    button(.noThanks, "No thanks", .plain)
                ]
            )
        }
    }

    private static func button(_ cardButton: CardButton, _ title: String, _ kind: NotchAsk.ButtonKind) -> NotchAsk.Button {
        NotchAsk.Button(id: cardButton.rawValue, title: title, kind: kind)
    }

    // MARK: What a button changes

    /// The state after a card's button. Doing the job and booking the
    /// calendar also need the Mac, which DottieGettingStarted takes care of.
    static func state(_ state: DottieGettingStartedState, after cardButton: CardButton, on dueCard: DueCard,
                      now: Date, calendar: Calendar) -> DottieGettingStartedState {
        var changedState = state
        switch dueCard {
        case .finish:
            changedState.isFinishCardDue = false
            if cardButton == .everyWeekday { changedState.jobAsk = everyWeekdayAsk(state, now: now, calendar: calendar) }
        case .job:
            switch cardButton {
            case .inAnHour:
                changedState.jobAsk?.nextAt = now.addingTimeInterval(laterSeconds)
                changedState.jobAsk?.timesIgnored = 0
            case .stopAsking:
                changedState.jobAsk = nil
            default:
                // Also for "Do it": if the job fails she asks again, and one
                // that works takes the ask away.
                changedState.jobAsk = state.jobAsk.map { movedToNextWeekday($0, now: now, calendar: calendar) }
            }
        case .calendar:
            if cardButton == .everyWeekday { changedState.calendarAsk?.repeatsOnWeekdays = true }
            changedState.calendarAsk = changedState.calendarAsk.flatMap { ask in
                ask.repeatsOnWeekdays && cardButton != .stopAsking ? movedToNextWeekday(ask, now: now, calendar: calendar) : nil
            }
        case .calendarOffer:
            changedState.wasCalendarOffered = true
        }
        return changedState
    }

    static func everyWeekdayAsk(_ state: DottieGettingStartedState, now: Date, calendar: Calendar) -> DottieGettingStartedState.BookedAsk {
        DottieGettingStartedState.BookedAsk(
            nextAt: nextWeekday(hour: state.pickedHour, minute: state.pickedMinute, after: now, calendar: calendar),
            hour: state.pickedHour, minute: state.pickedMinute, repeatsOnWeekdays: true
        )
    }

    /// The state after a card was left unanswered.
    static func state(_ state: DottieGettingStartedState, afterIgnoring dueCard: DueCard, now: Date, calendar: Calendar) -> DottieGettingStartedState {
        var changedState = state
        switch dueCard {
        case .finish: changedState.isFinishCardDue = false
        case .job: changedState.jobAsk = state.jobAsk.map { afterBeingIgnored($0, now: now, calendar: calendar) }
        case .calendar: changedState.calendarAsk = state.calendarAsk.map { afterBeingIgnored($0, now: now, calendar: calendar) }
        case .calendarOffer: changedState.wasCalendarOffered = true
        }
        return changedState
    }

    /// The state after the job the user showed worked on the screen.
    /// `wasBookedAsk`: it was started from the booked ask, not by voice.
    static func state(_ state: DottieGettingStartedState, afterJobWorked requestText: String, seconds: Int?, wasBookedAsk: Bool,
                      now: Date, calendar: Calendar) -> DottieGettingStartedState {
        guard var job = state.job, !state.isFinished else { return state }
        var changedState = state
        if state.stepsDone < 4 {
            job.requestStart = requestStart(for: job, triedRequest: requestText)
            job.triedAt = now
            job.lastTrySeconds = seconds
            job.didLastTryFail = false
            changedState.job = job
            changedState.stepsDone = 4
        } else if wasBookedAsk || job.triedAt.map({ !calendar.isDate($0, inSameDayAs: now) }) ?? false {
            changedState.stepsDone = stepCount
            changedState.jobAsk = nil
            changedState.finishingRunSeconds = seconds
            changedState.isFinishCardDue = true
        }
        return changedState
    }

    /// The user forgot the app the job is in: the steps that were about the
    /// job are open again, unless everything was finished.
    static func stateAfterForgettingTheJob(_ state: DottieGettingStartedState) -> DottieGettingStartedState {
        var changedState = state
        changedState.job = nil
        changedState.jobAsk = nil
        if !state.isFinished { changedState.stepsDone = min(state.stepsDone, 2) }
        return changedState
    }

    // MARK: Words

    /// "Add a new client" inside a sentence; "PDF export" keeps its capitals.
    static func inSentence(_ jobName: String) -> String {
        guard let firstCharacter = jobName.first, jobName.dropFirst().first?.isUppercase != true else { return jobName }
        return firstCharacter.lowercased() + jobName.dropFirst()
    }

    static func durationText(seconds: Int) -> String {
        if seconds < 90 { return seconds == 1 ? "1 second" : "\(seconds) seconds" }
        return "\(Int((Double(seconds) / 60).rounded())) minutes"
    }

    static func greeting(at now: Date, calendar: Calendar) -> String {
        switch calendar.component(.hour, from: now) {
        case 4..<12: return "Good morning"
        case 12..<18: return "Good afternoon"
        default: return "Good evening"
        }
    }

    static func timeText(_ date: Date, calendar: Calendar, locale: Locale) -> String {
        let timeFormatter = DateFormatter()
        timeFormatter.locale = locale
        timeFormatter.calendar = calendar
        timeFormatter.timeZone = calendar.timeZone
        timeFormatter.dateStyle = .none
        timeFormatter.timeStyle = .short
        return timeFormatter.string(from: date)
    }

    static func timeText(hour: Int, minute: Int, calendar: Calendar, locale: Locale) -> String {
        timeText(calendar.date(from: DateComponents(year: 2026, month: 1, day: 5, hour: hour, minute: minute)) ?? Date(), calendar: calendar, locale: locale)
    }

    /// "Tomorrow at 9:00", "Today at 10:12", "Monday at 9:00".
    static func whenText(_ date: Date, now: Date, calendar: Calendar, locale: Locale) -> String {
        "\(dayText(date, now: now, calendar: calendar, locale: locale)) at \(timeText(date, calendar: calendar, locale: locale))"
    }

    private static func dayText(_ date: Date, now: Date, calendar: Calendar, locale: Locale) -> String {
        let daysAway = calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: date)).day ?? 0
        switch daysAway {
        case 0: return "Today"
        case 1: return "Tomorrow"
        case -1: return "Yesterday"
        default:
            let dayFormatter = DateFormatter()
            dayFormatter.locale = locale
            dayFormatter.calendar = calendar
            dayFormatter.timeZone = calendar.timeZone
            dayFormatter.setLocalizedDateFormatFromTemplate(abs(daysAway) < 7 ? "EEEE" : "d MMM")
            return dayFormatter.string(from: date)
        }
    }

    private static func taughtDayText(_ taughtAt: Date, now: Date, calendar: Calendar, locale: Locale) -> String {
        let taughtDay = dayText(taughtAt, now: now, calendar: calendar, locale: locale)
        return taughtDay == "Today" || taughtDay == "Yesterday" ? taughtDay : "On \(taughtDay)"
    }

    static func eventCountText(_ eventCount: Int) -> String {
        let smallNumbers = ["Nothing", "One thing", "Two things", "Three things", "Four things", "Five things"]
        return eventCount < smallNumbers.count ? smallNumbers[eventCount] : "\(eventCount) things"
    }

    /// "Two things today, dentist at 11:30": the next one with a time.
    static func todayAtAGlance(_ events: [DottieCalendarGlance], now: Date, calendar: Calendar, locale: Locale) -> String {
        let countText = "\(eventCountText(events.count)) today"
        guard let nextEvent = events.first(where: { !$0.isAllDay && $0.startsAt > now }) else { return countText }
        return "\(countText), \(nextEvent.title) at \(timeText(nextEvent.startsAt, calendar: calendar, locale: locale))"
    }

    static func eventLines(_ events: [DottieCalendarGlance], calendar: Calendar, locale: Locale) -> [String] {
        var lines = events.prefix(maximumCalendarLines).map { event in
            event.isAllDay ? "All day  \(event.title)" : "\(timeText(event.startsAt, calendar: calendar, locale: locale))  \(event.title)"
        }
        if events.count > maximumCalendarLines { lines.append("and \(events.count - maximumCalendarLines) more") }
        return lines
    }

    private static func words(_ text: String) -> [String] {
        text.split(whereSeparator: \.isWhitespace).map(String.init)
    }

    private static func comparable(_ word: String) -> String {
        word.lowercased().trimmingCharacters(in: .punctuationCharacters)
    }
}
