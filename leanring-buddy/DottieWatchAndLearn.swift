//
//  DottieWatchAndLearn.swift
//  leanring-buddy
//
//  Watch and learn: "watch me do this for 30 seconds", "watch me add a
//  patient", "let me show you around OpenEMR". While the user works, Dottie
//  keeps a frame of the screen every two seconds (in a temporary folder,
//  deleted once she's learned) and the clicks, typing, hovers and app
//  switches the smart-replay recorder notices (no passwords, and private
//  details like an SSN, birth date or phone number never reach the model).
//  Lines typed as "NOTE: …" are read as the person explaining the screen.
//  A tour runs until "done" (15 minutes at most) and is cut into parts at
//  each new page or note, with the screen's words read on the Mac, for at
//  most six text calls. At the end Claude (the Worker's model when Claude
//  isn't there) writes down, in words, what the user was doing and how: the
//  goal, the method, the app's pages and where things are. Each separate
//  task it saw (adding a record, booking something) becomes a named app
//  task (DottieAppTasks) Dottie can do again step by step with new values,
//  and the pages it read go to app memory (the watch me review, 27 Nov).
//
//  Each how-to is kept in Application Support/Dottie/Watched/howtos.json
//  with the sites and apps it was watched in, and saved as a skill in the
//  skills library (turned on for every Dot), so screen jobs in the same
//  place and helpers both use it.
//

import AppKit
import Combine
import Foundation

struct DottieWatchedHowTo: Codable, Identifiable, Equatable {
    var id = UUID()
    let learnedAt: Date
    var name: String
    var appName: String
    var summary: String
    var goal: String
    var method: [String]
    var interfaceNotes: [String]
    var worksFor: String
    var skillName: String?
    /// "tour" for a whole app shown page by page; nil for one job.
    var kind: String? = nil
    /// The sites and apps (task place keys) it was watched in.
    var places: [String]? = nil
    /// The app's pages, as a tour explained them.
    var pages: [DottieWatchedHowToPage]? = nil
    /// Requests a person would say for the tasks it showed.
    var exampleRequests: [String]? = nil

    var isTour: Bool { kind == "tour" }

    /// What a screen job or helper is told about it.
    var promptText: String {
        var lines = ["How the user does \"\(name)\" in \(appName) (Dottie watched them): \(summary)"]
        if !goal.isEmpty { lines.append("Goal: \(goal)") }
        if !method.isEmpty { lines.append("Their way: " + method.enumerated().map { "\($0.offset + 1). \($0.element)" }.joined(separator: " ")) }
        if !interfaceNotes.isEmpty { lines.append("Where things are: " + interfaceNotes.joined(separator: "; ")) }
        if !worksFor.isEmpty { lines.append("Use the same way for: \(worksFor)") }
        return lines.joined(separator: "\n")
    }
}

@MainActor
final class DottieWatchAndLearn: ObservableObject {
    static let shared = DottieWatchAndLearn()

    @Published private(set) var isWatching = false
    /// A lesson: Dottie listens too, and what she learned is read back.
    @Published private(set) var isTeaching = false
    @Published private(set) var howTos: [DottieWatchedHowTo] = []
    /// "Watching… 12 s" while it runs, "Learned …" after.
    @Published private(set) var statusLine = ""

    /// Shows progress and results in the notch (set by CompanionManager).
    var onStatus: ((_ title: String, _ text: String) -> Void)?
    /// Shows which thing a "this" was linked to (set by CompanionManager).
    var onPointedAt: ((CGRect) -> Void)?

    /// A frame kept on disk while watching.
    private struct KeptFrame {
        let fileURL: URL
        let secondsIntoWatch: Double
    }

    /// The screen's words, read on the Mac on a new page or after a note.
    private struct ScreenReading {
        let secondsIntoWatch: Double
        let texts: [String]
    }

    private var keptFrames: [KeptFrame] = []
    private var frameFolderURL: URL?
    private var frameNumber = 0
    private var screenReadings: [ScreenReading] = []
    private var frameTask: Task<Void, Never>?
    private let countdown = DottieWatchCountdown()
    private var startedAt: Date?
    private var userNote = ""
    private var isTour = false
    /// False when a smart replay was already being recorded, so stopping
    /// here doesn't end the user's recording.
    private var startedActionRecorder = false
    private let teachListener = DottieTeachListener()
    /// Whether Dottie is speaking (set by CompanionManager): her own words aren't the lesson.
    var isDottieSpeaking: () -> Bool = { false }
    private var remarks: [DottieTeachPlan.Remark] = []

    static let defaultSeconds = DottieWatchPlan.defaultSeconds
    static let maximumSeconds = DottieWatchPlan.maximumSeconds
    private static let frameIntervalSeconds: Double = 2

    /// The switch on Home → Smart Replays: off keeps typed text off the model's page.
    static var sendsTypedText: Bool {
        UserDefaults.standard.object(forKey: DottieWatchPlan.sendsTypedTextDefaultsKey) as? Bool ?? true
    }

    private static var storeURL: URL {
        let applicationSupportURL = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let folderURL = applicationSupportURL.appendingPathComponent("Dottie/Watched", isDirectory: true)
        try? FileManager.default.createDirectory(at: folderURL, withIntermediateDirectories: true)
        return folderURL.appendingPathComponent("howtos.json")
    }

    private init() {
        load()
    }

    // MARK: - Watching

    /// Starts watching for `seconds` (a tour: until "done"), then learns.
    /// Returns a line to say.
    func start(seconds requestedSeconds: Int?, note: String?, isTour requestedTour: Bool = false, isLesson: Bool = false) -> String {
        guard !isWatching else { return "already watching. say \"stop watching\" when done." }
        guard CGPreflightScreenCaptureAccess() else { return "Dottie needs Screen Recording permission to watch." }
        // A lesson only learns: Dottie's own clicks would end up in it.
        guard !isLesson || !DottieScreenJobHints.shared.jobIsRunning else {
            return "Dottie is in the middle of a screen job: stop it or let it finish, then teach her."
        }
        let trimmedNote = note?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        isTour = requestedTour || (isLesson && DottieLearningPhrase.soundsLikeATour(trimmedNote))
        let length = DottieWatchPlan.watchLength(requestedSeconds: requestedSeconds, isTour: isTour || isLesson)
        // The actions recorder is shared with smart replays; while one is
        // being recorded, only frames are kept, and the user is told.
        let recorder = DottieSmartReplayRecorder.shared
        let recorderWasBusy = recorder.isRecording
        startedActionRecorder = recorder.start(kind: .smart, isTour: isTour || isLesson, keepsPointedSpots: isLesson)
        let onlyFramesReason: String? = startedActionRecorder ? nil
            : (recorderWasBusy ? "a smart replay is being recorded" : "Dottie needs Accessibility access in System Settings, Privacy & Security")
        isWatching = true
        isTeaching = isLesson
        remarks = []
        keptFrames = []
        screenReadings = []
        frameNumber = 0
        frameFolderURL = Self.makeFrameFolder()
        startedAt = Date()
        userNote = trimmedNote
        statusLine = "Watching…"
        let context = DottieReplayContext.current()
        let looksMedical = DottieWatchPlan.looksMedical([trimmedNote, context.appName ?? "", context.siteHost ?? "", context.windowTitle ?? ""])
        let cannotHearReason = isLesson ? DottieTeachListener.whyItCannotListen : nil
        if isLesson, let startedAt { listenToTheLesson(startedAt: startedAt) }
        let howToStopText = isLesson ? "Say \u{201C}done teaching\u{201D} when you\u{2019}re finished." : isTour ? "Say \u{201C}done\u{201D} when the tour is over." : "I'll stop in \(DottieWatchPlan.spokenDuration(length.seconds)), or say \u{201C}stop watching\u{201D}."
        onStatus?(isLesson ? "Teach me" : isTour ? "Watching your tour" : "Watching you",
                  (isLesson ? "Point at things and tell me what they\u{2019}re for. " : "Do it as you normally would. ") + howToStopText)
        frameTask = Task { [weak self] in
            await self?.keepTakingFrames()
        }
        countdown.start(seconds: Double(length.seconds)) { [weak self] in
            await self?.learnWhenTimeIsUp()
        }
        DottieLog.notice("🎓 Watching started (\(public: isTour ? "tour" : "one job"), \(public: length.seconds) s, actions \(public: startedActionRecorder ? "on" : "off"))")
        return DottieWatchPlan.startLine(length: length, isTour: isTour, onlyFramesReason: onlyFramesReason, looksMedical: looksMedical,
                                         isLesson: isLesson, cannotHearReason: cannotHearReason)
    }

    // MARK: - A lesson

    private func listenToTheLesson(startedAt: Date) {
        teachListener.onSentence = { [weak self] words in
            self?.noteSentence(words)
        }
        teachListener.isDottieSpeaking = isDottieSpeaking
        teachListener.start(lessonStartedAt: startedAt)
    }

    /// A sentence the user said: "this" and "here" are linked to what the
    /// pointer was on, and a box shows which thing that was.
    private func noteSentence(_ words: [DottieSpokenWord]) {
        guard isTeaching else { return }
        if DottieTeachPlan.endsTheLesson(words.map(\.text).joined(separator: " ")) {
            // Said out loud, so nobody is waiting for an answer to speak.
            Task { [weak self] in await self?.learnWhenTimeIsUp() }
            return
        }
        let recorder = DottieSmartReplayRecorder.shared
        guard let remark = DottieTeachPlan.remark(words: words, spots: recorder.pointedSpotLog.spots, actions: recorder.watchedActions) else { return }
        remarks.append(remark)
        if let pointedFrame = remark.spots.last?.frame, isWatching { onPointedAt?(pointedFrame) }
    }

    /// What the lesson taught, kept to be checked in Home → Apps she knows.
    private func keepLesson(_ understanding: DottieWatchPlan.Understanding, remarks: [DottieTeachPlan.Remark], howTo: DottieWatchedHowTo,
                            taughtTasks: [DottieAppTask]) -> DottieLesson {
        let questions = DottieTeachPlan.questions(remarks: remarks, fromModel: understanding.questions)
        let lesson = DottieLesson(
            taughtAt: Date(), name: howTo.name, appName: howTo.appName, places: howTo.places ?? [], summary: howTo.summary,
            taskNames: taughtTasks.map(\.name), questions: questions.map { DottieLesson.Question(text: $0) },
            testRequest: taughtTasks.first?.exampleRequests.first ?? ""
        )
        DottieLessons.shared.add(lesson)
        return lesson
    }

    /// A frame every two seconds while watching, kept when the screen
    /// changed or a note was just typed, and the screen's words read on a
    /// new page.
    private func keepTakingFrames() async {
        var lastFingerprint: [UInt8]?
        var lastPageKey: String?
        var lastNarrationCount = 0
        while !Task.isCancelled, isWatching {
            if let screen = await DottieDisplayCapture.captureActiveDisplay(maximumDimension: 1280) {
                let fingerprint = Self.fingerprint(of: screen.image)
                let narrationCount = DottieSmartReplayRecorder.shared.narrationCount
                let wroteANote = narrationCount != lastNarrationCount
                lastNarrationCount = narrationCount
                if wroteANote || lastFingerprint.map({ !DottieWatchPlan.isSameScreen($0, fingerprint) }) ?? true {
                    keepFrame(screen.jpegData)
                }
                lastFingerprint = fingerprint
                lastPageKey = await readScreenIfNew(screen, wroteANote: wroteANote, lastPageKey: lastPageKey)
            }
            if let startedAt {
                statusLine = "Watching… \(Int(Date().timeIntervalSince(startedAt))) s"
            }
            try? await Task.sleep(nanoseconds: UInt64(Self.frameIntervalSeconds * 1_000_000_000))
        }
    }

    private func keepFrame(_ jpegData: Data) {
        guard let frameFolderURL, let startedAt else { return }
        frameNumber += 1
        let fileURL = frameFolderURL.appendingPathComponent("frame-\(frameNumber).jpg")
        guard (try? jpegData.write(to: fileURL, options: .atomic)) != nil else { return }
        keptFrames.append(KeptFrame(fileURL: fileURL, secondsIntoWatch: Date().timeIntervalSince(startedAt)))
        guard keptFrames.count > DottieWatchPlan.maximumFramesKept else { return }
        // Past the cap, frames are thinned over the whole watch, not just its start.
        let keptIndices = Set(DottieWatchPlan.evenlySpacedIndices(count: keptFrames.count, keeping: DottieWatchPlan.maximumFramesKept * 2 / 3))
        for (index, frame) in keptFrames.enumerated() where !keptIndices.contains(index) {
            try? FileManager.default.removeItem(at: frame.fileURL)
        }
        keptFrames = keptFrames.enumerated().filter { keptIndices.contains($0.offset) }.map(\.element)
    }

    /// On a new page, or after a typed note, the screen's words are read on
    /// the Mac (no model): for a tour's parts, and for app memory's pages
    /// (Wasee: app memory is on while Dottie watches). Returns the page.
    private func readScreenIfNew(_ screen: DottieDisplayCapture.Screenshot, wroteANote: Bool, lastPageKey: String?) async -> String? {
        let context = DottieReplayContext.current()
        let pageKey = [context.appBundleIdentifier ?? "", context.siteHost ?? "", DottieAppMemoryPlan.cleanedTitle(context.windowTitle ?? "")]
            .joined(separator: "|")
        guard wroteANote || pageKey != lastPageKey, let startedAt else { return pageKey }
        let elements = await DottieAppMemory.readElements(on: screen.image)
        let shownTexts = elements.map(\.label).filter { !DottieWatchPlan.looksPrivate(fieldLabel: nil, value: $0) }
        screenReadings.append(ScreenReading(secondsIntoWatch: Date().timeIntervalSince(startedAt), texts: shownTexts))
        if screenReadings.count > 200 { screenReadings.removeFirst() }
        if let page = DottieAppMemory.shared.frontPageWhileWatched(context: context) {
            DottieAppMemory.shared.notePageFromScreenJob(on: page, elements: elements)
        }
        return pageKey
    }

    private static func makeFrameFolder() -> URL? {
        let folderURL = FileManager.default.temporaryDirectory.appendingPathComponent("DottieWatch-\(UUID().uuidString)", isDirectory: true)
        guard (try? FileManager.default.createDirectory(at: folderURL, withIntermediateDirectories: true)) != nil else { return nil }
        return folderURL
    }

    /// The watch ran out its time, so nobody is waiting for an answer:
    /// what was learned shows in the notch, and so does learning nothing.
    private func learnWhenTimeIsUp() async {
        guard isWatching else { return }
        DottieLog.notice("🎓 Watching stopped: its time was up")
        let outcome = await stopAndWorkOut()
        guard !outcome.learnedSomething else { return }
        onStatus?("I didn't learn that one", outcome.problemForUser)
    }

    /// Stops watching and works out what the user did. Returns a line to say.
    func stopAndLearn() async -> String {
        guard isWatching else { return "not watching right now." }
        DottieLog.notice("🎓 Watching stopped by the user")
        return await stopAndWorkOut().line
    }

    private struct LearningOutcome {
        /// What the voice is told.
        let line: String
        /// Why nothing was learned, in the user's words; "" when something was.
        var problemForUser = ""
        var learnedSomething: Bool { problemForUser.isEmpty }
    }

    private func stopAndWorkOut() async -> LearningOutcome {
        // The last sentence is handed over before the lesson closes.
        teachListener.stop()
        let wasTeaching = isTeaching
        let lessonRemarks = remarks
        isTeaching = false
        remarks = []
        isWatching = false
        frameTask?.cancel()
        countdown.cancel()
        var actions: [DottieWatchedAction] = []
        var droppedActionCount = 0
        if startedActionRecorder {
            let recorder = DottieSmartReplayRecorder.shared
            _ = recorder.stop()
            actions = recorder.watchedActions
            droppedActionCount = recorder.droppedActionCount
        }
        actions = DottieTeachPlan.actions(actions, adding: lessonRemarks)
        startedActionRecorder = false
        let watchedFrames = keptFrames
        let readings = screenReadings
        // The frames are deleted once learned, whatever happens: screenshots
        // of the user's screen don't stay on disk.
        let folderToDelete = frameFolderURL
        frameFolderURL = nil
        keptFrames = []
        screenReadings = []
        defer {
            if let folderToDelete { try? FileManager.default.removeItem(at: folderToDelete) }
        }
        guard !watchedFrames.isEmpty else {
            statusLine = ""
            DottieLog.warning("🎓 Nothing learned: no screen frames were kept")
            return LearningOutcome(line: "nothing was seen (no screen frames). say so.",
                                   problemForUser: "I couldn't see your screen while I was watching. Check Screen Recording in Settings → Permissions, then show me again.")
        }
        statusLine = "Working out what you did…"
        onStatus?("Got it", isTour ? "Working out what your tour showed…" : "Working out what you were doing…")
        let frontContext = DottieReplayContext.current()
        guard let understanding = await understand(frames: watchedFrames, readings: readings, actions: actions,
                                                   droppedActionCount: droppedActionCount, isLesson: wasTeaching) else {
            statusLine = ""
            DottieLog.warning("🎓 Nothing learned: no usable answer (\(public: watchedFrames.count) frame(s), \(public: actions.count) action(s))")
            return LearningOutcome(line: "couldn't work out what the user was doing (the AI models didn't answer). say so and offer to watch again.",
                                   problemForUser: "I watched, but couldn't work out what you did, so nothing was saved. Say “watch me” to show me again.")
        }
        return LearningOutcome(line: keepWhatWasLearned(understanding, actions: actions, frontContext: frontContext,
                                                        lessonRemarks: wasTeaching ? lessonRemarks : nil))
    }

    // MARK: - Understanding

    /// One text call for a job; a tour's parts get one each (six at most),
    /// with a few of their frames and the words read on screen.
    private func understand(frames watchedFrames: [KeptFrame], readings: [ScreenReading], actions: [DottieWatchedAction],
                            droppedActionCount: Int, isLesson: Bool) async -> DottieWatchPlan.Understanding? {
        let sendsTypedText = Self.sendsTypedText
        let frameSeconds = watchedFrames.map(\.secondsIntoWatch)
        // A long lesson is cut into parts like a tour, so none of it is lost.
        let isCutIntoParts = isTour || (isLesson && actions.count > DottieWatchPlan.longLessonActions)
        let parts = isCutIntoParts && !actions.isEmpty
            ? DottieWatchPlan.tourParts(of: actions)
            : [DottieWatchPlan.WatchPart(actionRange: 0..<actions.count, startSeconds: 0, endSeconds: frameSeconds.last ?? 0)]
        var understandings: [DottieWatchPlan.Understanding] = []
        for (partIndex, part) in parts.enumerated() {
            let pickedIndices = parts.count == 1
                ? DottieWatchPlan.evenlySpacedIndices(count: watchedFrames.count, keeping: DottieWatchPlan.framesSentForOneJob)
                : DottieWatchPlan.frameIndices(frameSeconds: frameSeconds, from: part.startSeconds, to: part.endSeconds,
                                               picking: DottieWatchPlan.framesSentPerTourPart)
            let pickedFrames = pickedIndices.compactMap { try? Data(contentsOf: watchedFrames[$0].fileURL) }
            let screenTexts = isTour ? Self.screenTexts(in: readings, from: part.startSeconds, to: part.endSeconds) : []
            let prompt = DottieWatchPlan.partPrompt(actions: actions, part: part, partNumber: partIndex + 1, partCount: parts.count,
                                                    screenTexts: screenTexts, note: userNote, sendsTypedText: sendsTypedText,
                                                    droppedActionCount: droppedActionCount)
                + (isLesson ? "\n\n" + DottieTeachPlan.lessonInstructions : "")
            if parts.count > 1 { statusLine = "Working out part \(partIndex + 1) of \(parts.count)…" }
            if let reply = await askForUnderstanding(frames: pickedFrames, prompt: prompt),
               let understanding = DottieWatchPlan.understanding(from: reply) {
                understandings.append(understanding)
            }
        }
        DottieLog.notice("🎓 Watch understood in \(public: understandings.count) of \(public: parts.count) part(s)")
        return DottieWatchPlan.mergedUnderstanding(understandings)
    }

    /// The words read on screen during a part, each once.
    private static func screenTexts(in readings: [ScreenReading], from startSeconds: Double, to endSeconds: Double) -> [String] {
        var seenTexts = Set<String>()
        var texts: [String] = []
        for reading in readings where reading.secondsIntoWatch >= startSeconds - 1 && reading.secondsIntoWatch <= endSeconds + 2.5 {
            for text in reading.texts where seenTexts.insert(text.lowercased()).inserted {
                texts.append(text)
            }
        }
        return texts
    }

    /// Asked once more when the first try fails for a passing reason: the
    /// frames are deleted after this, so a miss loses the whole watch.
    private func askForUnderstanding(frames pickedFrames: [Data], prompt: String) async -> [String: Any]? {
        let firstAnswer = await askWorker(frames: pickedFrames, prompt: prompt)
        if case .understood(let reply) = firstAnswer { return reply }
        guard DottieWatchPlan.isWorthAskingAgain(after: firstAnswer) else { return nil }
        try? await Task.sleep(nanoseconds: 2_000_000_000)
        guard case .understood(let reply) = await askWorker(frames: pickedFrames, prompt: prompt) else { return nil }
        return reply
    }

    private func askWorker(frames pickedFrames: [Data], prompt: String) async -> DottieWatchPlan.WorkerAnswer {
        var parts: [[String: Any]] = pickedFrames.map { frameData in
            ["inlineData": ["mimeType": "image/jpeg", "data": frameData.base64EncodedString()]]
        }
        parts.append(["text": "Those are frames of the user's screen, in order.\n\n" + prompt])
        var request = URLRequest(url: ClickyWorkerConfiguration.url(forRoute: "/chat"))
        request.httpMethod = "POST"
        request.timeoutInterval = 60
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        ClickyWorkerConfiguration.applyAuthenticationHeaders(to: &request)
        let model = DottieModelPicker.normalModelName
        let requestBody: [String: Any] = [
            "model": model,
            "systemInstruction": ["parts": [["text": DottieWatchPlan.watcherInstructions]]],
            "contents": [["role": "user", "parts": parts]],
            "generationConfig": ["responseMimeType": "application/json"]
        ]
        guard let requestData = try? JSONSerialization.data(withJSONObject: requestBody) else { return .refused(statusCode: 0) }
        request.httpBody = requestData
        let responseData: Data
        do {
            let (answerData, response) = try await DottieModelPicker.shared.data(for: request, model: model, totalSeconds: 75)
            let statusCode = (response as? HTTPURLResponse)?.statusCode ?? 0
            guard statusCode == 200 else {
                DottieLog.warning("🎓 The Worker answered a watch with \(public: statusCode)")
                return .refused(statusCode: statusCode)
            }
            responseData = answerData
        } catch {
            DottieLog.warning("🎓 A watch's request failed (code \(public: (error as NSError).code))")
            return .noConnection
        }
        let replyText = GeminiServerSentEvents.text(from: responseData)
        guard let reply = DottieReplyJSON.object(in: replyText), DottieWatchPlan.understanding(from: reply) != nil else {
            DottieLog.warning("🎓 A watch's answer couldn't be read (\(public: replyText.count) characters)")
            return .unreadable
        }
        return .understood(reply)
    }

    /// Saves the how-to (and its skill) and the tasks it showed. Returns
    /// the line to say.
    private func keepWhatWasLearned(_ understanding: DottieWatchPlan.Understanding, actions: [DottieWatchedAction],
                                    frontContext: DottieReplayContext, lessonRemarks: [DottieTeachPlan.Remark]?) -> String {
        let actionPlaces = Array(Set(actions.map(\.placeKey).filter { !$0.isEmpty })).sorted()
        let frontPlace = frontContext.appBundleIdentifier.map { DottieAppTaskPlan.placeKey(siteHost: frontContext.siteHost, bundleIdentifier: $0) }
        let places = actionPlaces.isEmpty ? (frontPlace.map { [$0] } ?? []) : actionPlaces
        let exampleRequests = understanding.tasks.map(\.exampleRequest).filter { !$0.isEmpty }
        var howTo = DottieWatchedHowTo(
            learnedAt: Date(), name: understanding.name,
            appName: understanding.app.isEmpty ? (frontContext.siteHost ?? frontContext.appName ?? "") : understanding.app,
            summary: understanding.summary, goal: understanding.goal, method: understanding.method,
            interfaceNotes: understanding.interfaceNotes, worksFor: understanding.worksFor, skillName: nil,
            kind: isTour ? "tour" : nil, places: places, pages: understanding.pages.isEmpty ? nil : understanding.pages,
            exampleRequests: exampleRequests.isEmpty ? nil : exampleRequests
        )
        howTo.skillName = saveAsSkill(howTo)
        // The same job, or a tour of the same app, watched again replaces the old notes.
        howTos.removeAll { $0.name.lowercased() == howTo.name.lowercased() && $0.appName == howTo.appName && $0.isTour == howTo.isTour }
        howTos.append(howTo)
        save()
        var watchedTasks = DottieWatchPlan.appTasks(from: understanding, actions: actions, now: Date())
        if lessonRemarks != nil { watchedTasks = watchedTasks.map(DottieAppTaskPlan.taughtByUser) }
        let keptTaskCount = DottieAppTasks.shared.noteWatchedTasks(watchedTasks)
        // The place most of it happened in gets its guide studied again.
        let actionCounts = Dictionary(grouping: actions.filter { !$0.placeKey.isEmpty }, by: \.placeKey).mapValues(\.count)
        if let mainPlace = actionCounts.max(by: { ($0.value, $1.key) < ($1.value, $0.key) })?.key ?? frontPlace {
            DottieAppGuides.shared.studyIfDue(placeKey: mainPlace, appName: howTo.appName)
        }
        statusLine = "Learned \(howTo.name)"
        if let lessonRemarks {
            let lesson = keepLesson(understanding, remarks: lessonRemarks, howTo: howTo, taughtTasks: watchedTasks)
            let recap = DottieLessonPlan.recap(lesson)
            onStatus?("Learned: \(howTo.name)", recap)
            DottieLog.notice("🎓 Learned a lesson: \(public: keptTaskCount) task(s), \(public: lessonRemarks.count) remark(s), \(public: lesson.questions.count) question(s)")
            return "learned it. what you understood: \(recap) tell the user this in your own words, in two or three short lines."
        }
        onStatus?("Learned: \(howTo.name)", howTo.summary)
        DottieLog.notice("🎓 Learned by watching: \(public: understanding.pages.count) page(s), \(public: keptTaskCount) task(s) to do again")
        var line = "learned it. what you understood: \(howTo.summary)"
        if keptTaskCount > 0 {
            line += " Dottie can now do these by herself: " + watchedTasks.map(\.name).joined(separator: ", ") + "."
        }
        return line + " tell the user in one or two short lines what you understood, and that you can now do it, or similar jobs, by yourself."
    }

    // MARK: - Using what was learned

    /// The how-tos that fit a job, for its instructions, each trimmed (a
    /// tour sends only the pages that matter). "" when none.
    func howToText(forTask taskText: String, context: DottieReplayContext) -> String {
        let frontPlaceKey = context.appBundleIdentifier.map { DottieAppTaskPlan.placeKey(siteHost: context.siteHost, bundleIdentifier: $0) }
        let matchingHowTos = howTos.filter { howTo in
            DottieWatchPlan.howToFits(howTo, taskText: taskText, frontmostAppName: context.appName, frontPlaceKey: frontPlaceKey)
        }
        if !matchingHowTos.isEmpty {
            DottieLog.notice("🎓 Using \(public: matchingHowTos.count) learned how-to(s): \(public: matchingHowTos.map(\.name).joined(separator: ", "))")
        }
        return matchingHowTos.suffix(3)
            .map { DottieWatchPlan.promptText(for: $0, taskText: taskText, frontPageTitle: context.windowTitle) }
            .joined(separator: "\n\n")
    }

    /// Forgets the how-tos watched only in one place (Home → Admin's Forget).
    func forget(placeKey: String) {
        let keptHowTos = DottieAppNotesPlan.howTosAfterForgetting(howTos, placeKey: placeKey)
        guard keptHowTos != howTos else { return }
        howTos = keptHowTos
        save()
    }

    func forget(named spokenName: String) -> Bool {
        let wantedName = spokenName.lowercased()
        guard let howTo = howTos.first(where: { $0.name.lowercased().contains(wantedName) || wantedName.contains($0.name.lowercased()) }) else { return false }
        howTos.removeAll { $0.id == howTo.id }
        save()
        return true
    }

    /// Saves the how-to as a library skill, on for every Dot. Returns its
    /// name, or nil when the library isn't reachable.
    private func saveAsSkill(_ howTo: DottieWatchedHowTo) -> String? {
        guard let clickyRoster = DottieSelfKnowledge.companionManager?.clickyRoster else { return nil }
        let displayName = "Watched: \(howTo.name)"
        let skillName = ClickySkillLibrary.skillName(from: displayName)
        // Watching the same job again replaces the old notes.
        let existingFolderURL = clickyRoster.skillLibrary.libraryURL.appendingPathComponent(skillName, isDirectory: true)
        try? FileManager.default.removeItem(at: existingFolderURL)
        let pagesText = (howTo.pages ?? []).isEmpty ? "" : "\nPages:\n" + (howTo.pages ?? []).map { "- " + $0.line }.joined(separator: "\n")
        let instructions = """
        Learned by watching the user. Use this way for this job and similar ones (\(howTo.worksFor.isEmpty ? "the same kind of task" : howTo.worksFor)), adapting names and values to the new task.

        \(howTo.promptText)\(pagesText)
        """
        guard let skill = try? clickyRoster.skillLibrary.createSkill(
            displayName: displayName,
            description: "How the user does \(howTo.name) in \(howTo.appName); use for that and similar tasks.",
            instructions: instructions
        ) else { return nil }
        clickyRoster.enableSkillForAllAgents(skill.name)
        return skill.name
    }

    // MARK: - Helpers

    private static func fingerprint(of image: CGImage) -> [UInt8] {
        let width = DottieWatchPlan.fingerprintWidth, height = DottieWatchPlan.fingerprintHeight
        var pixels = [UInt8](repeating: 0, count: width * height)
        guard let context = CGContext(data: &pixels, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width,
                                      space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return pixels }
        context.interpolationQuality = .low
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        return pixels
    }

    private func load() {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let savedHowTos = DottieFileLoader.load([DottieWatchedHowTo].self, from: Self.storeURL, decoder: decoder) else { return }
        howTos = savedHowTos
    }

    private func save() {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        guard let storeData = try? encoder.encode(howTos) else { return }
        DottieFileSaver.save(storeData, to: Self.storeURL)
    }
}

// MARK: - The voice tool

@MainActor
enum DottieWatchAndLearnTools: DottieToolModule {
    static var tools: [DottieTool] {
        [
            DottieTool(
                name: "watch_and_learn",
                description: "Watch the user do a job on their Mac for a while (default 30 seconds, up to 15 minutes; you watch, they do) and understand it in words, so Dottie can later do that job, or similar ones, by herself: 'watch me do this', 'watch me add a patient', 'learn how I do my spreadsheet'. For a tour of a whole app ('let me show you around OpenEMR') use mode tour: it watches until they say done and learns every page and task it shows. When they want to teach you while talking ('let me teach you how to add a patient', 'I'll teach you OpenEMR') use mode teach: it listens too, links 'this' and 'here' to what the mouse points at, and reads the lesson back for checking. start begins watching (seconds, note: what they said the job is, mode); stop ends early and learns; list says what was learned; forget removes one by name. After learning, similar screen jobs and helpers use it on their own.",
                parameters: [
                    "type": "OBJECT",
                    "properties": [
                        "action": ["type": "STRING", "enum": ["start", "stop", "list", "forget"]],
                        "seconds": ["type": "NUMBER", "description": "For start: how long to watch, if they said (5 to 900)."],
                        "note": ["type": "STRING", "description": "For start: what they said the job is. For forget: its name."],
                        "mode": ["type": "STRING", "enum": ["job", "tour", "teach"], "description": "For start: tour for showing a whole app until done, teach for a spoken lesson until done."]
                    ],
                    "required": ["action"]
                ],
                audiences: [.voice]
            ) { arguments in
                let watcher = DottieWatchAndLearn.shared
                switch arguments.dottieString("action") ?? "list" {
                case "start":
                    let seconds = arguments.dottieNumber("seconds").map { Int($0) }
                    return watcher.start(seconds: seconds, note: arguments.dottieString("note"), isTour: arguments.dottieString("mode") == "tour",
                                         isLesson: arguments.dottieString("mode") == "teach")
                case "stop":
                    return await watcher.stopAndLearn()
                case "forget":
                    let name = arguments.dottieString("note") ?? ""
                    return watcher.forget(named: name) ? "forgot it." : "no learned job called that."
                default:
                    guard !watcher.howTos.isEmpty else { return "nothing learned by watching yet." }
                    return "learned by watching: " + watcher.howTos.map { "\($0.name) (\($0.appName))" }.joined(separator: ", ")
                }
            }
        ]
    }

    /// Voice Dottie hears what she learned by watching, and that doing it
    /// again is a screen job. Before, only screen jobs and helpers knew, so
    /// "do the same for the other one" went to a helper with no screen,
    /// which answered that it had no access.
    static var voicePromptSection: String {
        var section = "when the user wants you to watch them do something and learn it, use watch_and_learn."
        let learnedNames = DottieWatchAndLearn.shared.howTos.suffix(12).map { "\"\($0.name)\" (\($0.appName))" }
        if !learnedNames.isEmpty {
            section += " you learned these by watching the user: \(learnedNames.joined(separator: ", ")). when they ask for one of them or something like it (\"do it again\", \"do the same for march\", \"move the other one too\"), call do_task_on_screen with their words: you do it on their screen with the how-to you learned. never hand it to a helper or ask_brain, and never say you don't have access."
        } else {
            section += " right after you learn something, \"do it again\" or \"do the same for…\" is a do_task_on_screen job, never a helper's."
        }
        return section
    }
}
