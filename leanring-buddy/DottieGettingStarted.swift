//
//  DottieGettingStarted.swift
//  leanring-buddy
//
//  The getting started checklist at work (DottieGettingStartedPlan has the
//  rules): kept in Application Support, ticked by what really happens (an
//  answered ask, a finished lesson, a screen job that worked), and the timer
//  that asks in the notch at the time the user picked. Everything here
//  happens on the Mac; the only thing sent is the job itself, once the user
//  says so. The details they type for a job are never kept.
//

import AppKit
import Combine
import Foundation

@MainActor
final class DottieGettingStarted: ObservableObject {
    static let shared = DottieGettingStarted()

    /// What the checklist needs from the rest of Dottie, so its whole path
    /// can be tested without a notch, a screen or a calendar.
    struct Surroundings {
        /// False when the notch can't show the card right now.
        var showCard: (NotchAsk, @escaping (_ buttonID: String, _ typedText: String) -> Void) -> Bool
        var withdrawCard: () -> Void
        /// Talking, a running job, a meeting, a locked or unattended Mac.
        var isBadMoment: () -> Bool
        /// The user has the pointer on the card or is typing in it.
        var isCardInUse: () -> Bool
        /// Opens the job's app or site, then starts it. False when Dottie
        /// can't use the mouse and keyboard.
        var startJob: (_ requestText: String, _ placeKey: String?) async -> Bool
        var sayInHome: (_ text: String, _ tagTitle: String) -> Void
        var showHome: () -> Void
        /// A notification for when the card couldn't be shown; nil takes it back.
        var setReminder: (_ askName: String, _ title: String, _ date: Date?) -> Void
        var allowCalendar: () async -> Bool
        var eventsToday: () -> [DottieCalendarGlance]?
    }

    enum ScreenJobResult {
        case worked
        case failed
        case stopped
    }

    @Published private(set) var state: DottieGettingStartedState?
    /// Dottie couldn't use the mouse and keyboard for the job.
    @Published private(set) var needsAccessibility = false

    private struct StartedJob {
        let requestText: String
        let isBookedAsk: Bool
    }

    private let fileURL: URL
    private let currentDate: () -> Date
    private let calendar: Calendar
    private let locale: Locale
    private var surroundings: Surroundings?
    private var observers: Set<AnyCancellable> = []
    private var checkTimer: Timer?
    private var shownCard: (kind: DottieGettingStartedPlan.DueCard, shownAt: Date)?
    /// The job started from the checklist or a card, until it ends.
    private var startedJob: StartedJob?
    private var runningJob: (requestText: String, startedAt: Date)?
    /// The lesson was started from the checklist, so Home comes back after it.
    private var isTeachingFromChecklist = false

    private static let checkEverySeconds: TimeInterval = 5
    /// The notification comes this long after the time, if no card did.
    private static let reminderDelaySeconds: TimeInterval = 120

    init(fileURL: URL? = nil, calendar: Calendar = .autoupdatingCurrent, locale: Locale = .autoupdatingCurrent,
         currentDate: @escaping () -> Date = { Date() }) {
        let applicationSupportURL = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let stateFileURL = fileURL ?? applicationSupportURL.appendingPathComponent("Dottie/getting-started.json")
        self.fileURL = stateFileURL
        self.calendar = calendar
        self.locale = locale
        self.currentDate = currentDate
        state = DottieFileLoader.load(DottieGettingStartedState.self, from: stateFileURL)
    }

    /// First run just finished.
    func begin() {
        guard state == nil else { return }
        change { $0 = DottieGettingStartedState(startedAt: currentDate()) }
    }

    func use(_ surroundings: Surroundings) {
        self.surroundings = surroundings
        updateReminders()
        updateTimer()
    }

    // MARK: What the user did

    func noteConversation(_ entries: [ConversationEntry]) {
        guard let state, state.stepsDone < 2,
              entries.contains(where: { DottieGettingStartedPlan.isSmallAskDone(by: $0, startedAt: state.startedAt) }) else { return }
        change {
            $0?.stepsDone = 2
            $0?.smallAskDoneAt = currentDate()
        }
    }

    func noteLessons(_ lessons: [DottieLesson]) {
        guard let state, state.stepsDone < 4,
              let lesson = DottieGettingStartedPlan.newestLesson(in: lessons, after: state.startedAt),
              lesson.taughtAt != state.job?.taughtAt else { return }
        change {
            $0?.stepsDone = 3
            $0?.job = DottieGettingStartedPlan.job(from: lesson)
        }
        if isTeachingFromChecklist {
            isTeachingFromChecklist = false
            surroundings?.showHome()
        }
    }

    func noteScreenJobStarted(_ requestText: String) {
        guard state?.job != nil else { return }
        runningJob = (requestText, currentDate())
    }

    func noteScreenJobEnded(_ requestText: String, result: ScreenJobResult) {
        guard let state, let job = state.job else { return }
        // A second try while the user is away adds a note after the request.
        let endedStartedJob = startedJob.flatMap { requestText.hasPrefix($0.requestText) ? $0 : nil }
        guard endedStartedJob != nil || DottieGettingStartedPlan.isTheJob(requestText, job: job) else { return }
        let startedAt = runningJob?.requestText == requestText ? runningJob?.startedAt : nil
        runningJob = nil
        if endedStartedJob != nil { startedJob = nil }
        let isTry = endedStartedJob?.isBookedAsk == false
        switch result {
        case .worked:
            let now = currentDate()
            let seconds = startedAt.map { max(1, Int(now.timeIntervalSince($0).rounded())) }
            change {
                $0 = DottieGettingStartedPlan.state(state, afterJobWorked: requestText, seconds: seconds,
                                                    wasBookedAsk: endedStartedJob?.isBookedAsk == true, now: now, calendar: calendar)
            }
        case .failed:
            if isTry { change { $0?.job?.didLastTryFail = true } }
        case .stopped:
            break
        }
        if isTry { surroundings?.showHome() }
    }

    /// The app or site the job is in was forgotten; nil: everything was.
    func forgetJob(inPlace placeKey: String?) {
        guard let state, let job = state.job else { return }
        if let placeKey, !job.places.contains(where: { $0.caseInsensitiveCompare(placeKey) == .orderedSame }) { return }
        startedJob = nil
        change { $0 = DottieGettingStartedPlan.stateAfterForgettingTheJob(state) }
    }

    // MARK: The checklist's buttons

    func hide() { change { $0?.isHidden = true } }

    func showAgain() { change { $0?.isHidden = false } }

    /// "Show me again" and "Start showing": the lesson itself is started by
    /// the view, the way typing it would.
    func noteLessonStartedFromChecklist() { isTeachingFromChecklist = true }

    func tryJob(_ requestText: String) {
        let trimmedRequest = requestText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard state?.job != nil, !trimmedRequest.isEmpty else { return }
        change { $0?.job?.didLastTryFail = false }
        start(trimmedRequest, isBookedAsk: false)
    }

    /// Books tomorrow, or gives the booked ask another time.
    func bookJob(hour: Int, minute: Int) {
        guard let state, let job = state.job else { return }
        let now = currentDate()
        let bookedAsk = state.jobAsk.map { DottieGettingStartedPlan.rebooked($0, hour: hour, minute: minute, now: now, calendar: calendar) }
            ?? DottieGettingStartedPlan.booked(hour: hour, minute: minute, now: now, calendar: calendar)
        change {
            $0?.jobAsk = bookedAsk
            $0?.pickedHour = hour
            $0?.pickedMinute = minute
        }
        let whenText = DottieGettingStartedPlan.whenText(bookedAsk.nextAt, now: now, calendar: calendar, locale: locale)
        surroundings?.sayInHome("\(whenText), I\u{2019}ll ask you in the notch and we\u{2019}ll \(DottieGettingStartedPlan.inSentence(job.name)) together.",
                                "Saved for \(whenText.prefix(1).lowercased() + whenText.dropFirst())")
    }

    func bookJob(at time: Date) {
        bookJob(hour: calendar.component(.hour, from: time), minute: calendar.component(.minute, from: time))
    }

    func stopAskingAboutJob() { change { $0?.jobAsk = nil } }

    func askAboutJobEveryWeekday() {
        guard let state, state.job != nil else { return }
        change { $0?.jobAsk = DottieGettingStartedPlan.everyWeekdayAsk(state, now: currentDate(), calendar: calendar) }
    }

    func stopShowingCalendar() { change { $0?.calendarAsk = nil } }

    var isJobDue: Bool {
        guard let state, state.job != nil, let jobAsk = state.jobAsk else { return false }
        return jobAsk.nextAt <= currentDate()
    }

    /// "Do it", from the notch card or from Home when the card can't show.
    func doBookedJob(details: String) {
        guard let state, let job = state.job, let requestText = DottieGettingStartedPlan.request(for: job, details: details) else { return }
        change { $0 = DottieGettingStartedPlan.state(state, after: .doIt, on: .job, now: currentDate(), calendar: calendar) }
        start(requestText, isBookedAsk: true)
    }

    private func start(_ requestText: String, isBookedAsk: Bool) {
        startedJob = StartedJob(requestText: requestText, isBookedAsk: isBookedAsk)
        needsAccessibility = false
        let placeKey = state?.job?.places.first
        Task { [weak self] in
            guard let surroundings = self?.surroundings, await !surroundings.startJob(requestText, placeKey) else { return }
            self?.startedJob = nil
            self?.needsAccessibility = true
            surroundings.showHome()
        }
    }

    // MARK: Asking at the picked time

    /// Shows the card that's due, or folds one nobody answered.
    func check() {
        guard let state, let surroundings else { return }
        let now = currentDate()
        if let shownCard {
            if DottieGettingStartedPlan.dueCard(state, now: now) != shownCard.kind {
                // Done from Home, or the app was forgotten meanwhile.
                self.shownCard = nil
                surroundings.withdrawCard()
            } else if now.timeIntervalSince(shownCard.shownAt) >= DottieGettingStartedPlan.cardStaysSeconds, !surroundings.isCardInUse() {
                self.shownCard = nil
                surroundings.withdrawCard()
                change { $0 = DottieGettingStartedPlan.state(state, afterIgnoring: shownCard.kind, now: now, calendar: calendar) }
            }
            return
        }
        guard let dueCard = DottieGettingStartedPlan.dueCard(state, now: now), !surroundings.isBadMoment() else { return }
        let events = dueCard == .calendar || dueCard == .calendarOffer ? surroundings.eventsToday() : nil
        guard let card = DottieGettingStartedPlan.card(dueCard, state: state, events: events, now: now, calendar: calendar, locale: locale) else {
            // The calendars aren't allowed any more, so there's no list to show.
            change { $0?.calendarAsk = nil }
            return
        }
        guard surroundings.showCard(card, { [weak self] buttonID, typedText in
            self?.answer(dueCard, buttonID: buttonID, typedText: typedText)
        }) else { return }
        shownCard = (dueCard, now)
        if dueCard == .job || dueCard == .calendar { surroundings.setReminder(dueCard.rawValue, "", nil) }
    }

    private func answer(_ dueCard: DottieGettingStartedPlan.DueCard, buttonID: String, typedText: String) {
        shownCard = nil
        guard let state, let cardButton = DottieGettingStartedPlan.CardButton(rawValue: buttonID) else { return }
        if dueCard == .job, cardButton == .doIt {
            doBookedJob(details: typedText)
            return
        }
        change { $0 = DottieGettingStartedPlan.state(state, after: cardButton, on: dueCard, now: currentDate(), calendar: calendar) }
        if cardButton == .bookCalendar {
            Task { [weak self] in await self?.bookCalendar() }
        }
    }

    private func bookCalendar() async {
        guard let surroundings else { return }
        guard await surroundings.allowCalendar() else {
            surroundings.sayInHome("I can\u{2019}t see your calendar. You can allow it in Settings, under Permissions.", "Calendar is off")
            return
        }
        change {
            guard let state = $0 else { return }
            $0?.calendarAsk = DottieGettingStartedPlan.booked(hour: state.pickedHour, minute: state.pickedMinute, now: currentDate(), calendar: calendar)
        }
    }

    // MARK: Keeping it

    private func change(_ makeChange: (inout DottieGettingStartedState?) -> Void) {
        var changedState = state
        makeChange(&changedState)
        guard changedState != state, let changedState else { return }
        state = changedState
        if let stateData = try? JSONEncoder().encode(changedState) {
            try? FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            DottieFileSaver.save(stateData, to: fileURL)
        }
        updateReminders()
        updateTimer()
    }

    private func updateReminders() {
        guard let state, let surroundings else { return }
        let jobTitle = state.job.map { "Ready to \(DottieGettingStartedPlan.inSentence($0.name))?" } ?? ""
        for (askName, title, bookedAsk) in [
            (DottieGettingStartedPlan.DueCard.job.rawValue, jobTitle, state.jobAsk),
            (DottieGettingStartedPlan.DueCard.calendar.rawValue, "Your day is ready", state.calendarAsk)
        ] {
            surroundings.setReminder(askName, title, bookedAsk?.nextAt.addingTimeInterval(Self.reminderDelaySeconds))
        }
    }

    /// The timer runs only while there is something to ask or offer.
    private func updateTimer() {
        let hasSomethingToAsk = state.map { state in
            state.jobAsk != nil || state.calendarAsk != nil || state.isFinishCardDue
                || (state.isChecklistShown && state.stepsDone == 2 && !state.wasCalendarOffered)
        } ?? false
        guard hasSomethingToAsk || shownCard != nil, surroundings != nil else {
            checkTimer?.invalidate()
            checkTimer = nil
            return
        }
        guard checkTimer == nil else { return }
        let timer = Timer(timeInterval: Self.checkEverySeconds, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.check() }
        }
        timer.tolerance = 2
        RunLoop.main.add(timer, forMode: .common)
        checkTimer = timer
    }
}

// MARK: - In the running app

extension DottieGettingStarted {
    /// The user counts as away from the Mac after this long without the
    /// mouse or keyboard, so a card waits until they're back to see it.
    private static let unattendedSeconds: TimeInterval = 120

    func attach(to companion: CompanionManager) {
        use(Surroundings(
            showCard: { [weak companion] ask, onAnswer in companion?.notchPresenter.showAsk(ask, onAnswer: onAnswer) ?? false },
            withdrawCard: { [weak companion] in companion?.notchPresenter.withdrawAsk() },
            isBadMoment: { [weak companion] in companion.map(Self.isBadMoment) ?? true },
            isCardInUse: { [weak companion] in
                companion.map { $0.notchPresenter.isHovering || !$0.notchPresenter.askDraftText.isEmpty } ?? false
            },
            startJob: { [weak companion] requestText, placeKey in
                guard let companion, DottieScreenActionPerformer.canPostEvents else { return false }
                if let placeKey { await Self.bringForward(placeKey: placeKey) }
                _ = companion.startScreenTask(CompanionManager.ScreenJob(text: requestText))
                return true
            },
            sayInHome: { [weak companion] text, tagTitle in
                companion?.conversationStore.append(userText: "", clickyText: text, inputKind: .typed,
                                                    actionTags: [ConversationActionTag(title: tagTitle, systemImageName: "calendar")])
            },
            showHome: { [weak companion] in companion?.openHomeWindow() },
            setReminder: { [weak companion] askName, title, date in
                if let date {
                    companion?.dotNotifications.remindOfBookedAsk(named: askName, title: title, at: date)
                } else {
                    companion?.dotNotifications.cancelBookedAskReminder(named: askName)
                }
            },
            allowCalendar: { [weak companion] in await companion?.macTools.personalData.allowCalendar() ?? false },
            eventsToday: { [weak companion] in companion?.macTools.personalData.eventsTodayIfAllowed() }
        ))
        companion.conversationStore.$entries
            .sink { [weak self] entries in self?.noteConversation(entries) }
            .store(in: &observers)
        DottieLessons.shared.$lessons
            .sink { [weak self] lessons in self?.noteLessons(lessons) }
            .store(in: &observers)
    }

    private static func isBadMoment(for companion: CompanionManager) -> Bool {
        let secondsSinceInput = [CGEventType.mouseMoved, .keyDown, .leftMouseDown, .scrollWheel]
            .map { CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: $0) }
            .min() ?? .infinity
        return !companion.isNotchEnabled || companion.voiceState != .idle || companion.screenTaskRunner.isRunning
            || companion.guide.isActive || companion.meetingRecorder.isRecording || DottieWatchAndLearn.shared.isWatching
            || DottieScreenLock.shared.isLocked || DottieAwayMode.shared.isAway || secondsSinceInput > unattendedSeconds
    }

    /// Puts the job's app or site in front, so the saved task for it is
    /// found and its steps start in the right place.
    private static func bringForward(placeKey: String) async {
        let appURL = HomeKnownPlaceTile.installedAppURL(forPlaceKey: placeKey)
        if let appURL {
            _ = try? await NSWorkspace.shared.openApplication(at: appURL, configuration: NSWorkspace.OpenConfiguration())
        } else if let siteURL = URL(string: "https://" + placeKey), await !DottieBrowser.bringOpenTabForward(address: placeKey) {
            NSWorkspace.shared.open(siteURL)
        }
        for _ in 0..<20 {
            let frontBundleIdentifier = NSWorkspace.shared.frontmostApplication?.bundleIdentifier?.lowercased() ?? ""
            let isInFront = appURL == nil
                ? DottieBrowser.knownBrowserIdentifiers.contains(frontBundleIdentifier)
                : frontBundleIdentifier == placeKey.lowercased()
            if isInFront { return }
            try? await Task.sleep(nanoseconds: 250_000_000)
        }
    }
}
