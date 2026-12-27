//
//  DottieScreenTaskRunner.swift
//  leanring-buddy
//
//  Multi-step jobs on the screen, done in one go: "open Opera, search
//  kaggle, go to my competitions, open the RSNA knee one and tell me my
//  rank". Voice Dottie hands the whole request here (do_task_on_screen) and
//  this runs the classic look-act loop until it's done:
//
//    1. Screenshot the display the user is working on (without Dottie's own
//       windows) and send it to Gemini Flash with the task, the steps so far
//       and a small set of actions as function declarations.
//    2. Gemini answers with the next action: open an app or page, click a
//       box on the screenshot, type, press keys, scroll, wait, or finish
//       with what to tell the user.
//    3. Do it (Dottie's cursor flies to every click first), wait for the
//       screen to settle, and go again.
//
//  Gemini Flash returns exact boxes for what it sees (verified 2026-10-16 on
//  the free tier: box_2d within a few pixels on a 1440px screenshot), so
//  clicks land on the thing itself. The loop stops on finish, after
//  maximumSteps, or when the user stops it (Escape, the notch, or by voice).
//
//  Long jobs work toward the user's real goal (DottieTaskGoal): "sign in
//  with this account" is done when the account shows as signed in, not when
//  its tile is clicked. The job gets a goal, a "done when" check and a short
//  plan (from common goals, a plan that worked before, or written by the
//  model with its first step, so no extra call), shown in the notch and
//  revised as screens change. A finish is checked against "done when" on a
//  fresh screen before it counts. When only the user can help (which
//  account, a code, okay to pay), the job asks once and carries on. Quick
//  asks ("scroll down") skip all of this and stay instant.
//

import AppKit
import ApplicationServices
import Foundation
import ScreenCaptureKit

@MainActor
final class DottieScreenTaskRunner {
    enum Outcome {
        /// Done; the answer is what to tell the user.
        case finished(answer: String)
        /// The user stopped it.
        case stopped
        /// Gave up: Gemini unreachable, too many steps, no screen access.
        case failed(reason: String)
    }

    static let maximumSteps = 30
    /// A planned job with many parts ("spread these 115 tasks over the
    /// free days") needs far more than 30 looks; 30 cut those off.
    static let maximumLongJobSteps = 120

    /// How many looks a job gets. A job can turn long after it starts
    /// (the model plans it), so this is asked again on every step.
    static func stepLimit(isLongJob: Bool) -> Int {
        return isLongJob ? maximumLongJobSteps : maximumSteps
    }
    /// Fast and on the free tier; the Worker falls back to other Flash
    /// models when it's busy.
    private static let taskModel = DottieModelPicker.normalModelName
    /// Older screenshots are dropped from the conversation to keep requests
    /// small; the action log still says what happened.
    /// One: each extra picture slows the step model (GLM) down more than
    /// the older view helps; the action log says what changed.
    static let keptScreenshotCount = 1
    private static let maximumScreenshotDimension = 1440
    /// The longest one step's answer may take before it's asked again on
    /// another model.
    private static let stepAnswerDeadlineSeconds: Double = 22

    /// A picture the user saved in Home → Conversation that the job needs
    /// ("grab the golden sword").
    struct ReferenceImage {
        let name: String
        let description: String
        let jpegData: Data
    }

    /// Progress for the notch: step number and what's happening.
    var onProgress: (@MainActor (_ stepNumber: Int, _ description: String) -> Void)?
    /// Saves a picture of something on screen to the picture library
    /// (save_picture): image data, name, description. Returns the result.
    var onSavePicture: (@MainActor (_ imageData: Data, _ name: String, _ description: String) -> String)?
    /// Called before each click with the global point and its display, so
    /// Dottie's cursor can fly there first.
    var onWillClick: (@MainActor (_ point: CGPoint, _ displayFrame: CGRect) async -> Void)?

    private(set) var currentTaskText: String?
    /// The lesson this job does for the first time, until the user says yes
    /// to its final button; and that button once they didn't.
    private var untriedLessonName: String?
    private var refusedFinalButton: String?
    private var runTask: Task<Void, Never>? {
        // The screen stays on (no screensaver, no idle lock) while a job runs.
        didSet { DottieKeepAwake.shared.hold(.screenJob, runTask != nil) }
    }
    /// Sent at the start of every request, so the pictures are never
    /// dropped with old screenshots.
    private var referenceImageParts: [[String: Any]] = []
    /// Extra pictures for the next turn: zoomed crops, look-around views.
    private var pendingExtraImageParts: [[String: Any]] = []
    /// The windows on screen just before the last click, to notice a link
    /// that opened a new tab or window, maybe in an app behind this one.
    private var windowsBeforeLastClick: WindowSnapshot?
    /// The front window's controls, numbered for the step model, kept so a
    /// picked one is checked again right before acting.
    private let screenElements = DottieScreenElements()
    /// The model for this job's steps (DottieModelPicker), and how hard
    /// the job looked: simple jobs use the quickest model.
    private var jobModel: String?
    private var jobTier: DottieModelPicker.Tier = .normal
    /// "⚡ done from memory in 2.1s" when the last job used a replay.
    private(set) var lastReplayReport: String?
    /// Every move and tool call of the job running now or that just ended,
    /// for what Dottie says about it afterwards (DottieLastScreenJob).
    private(set) var lastJobMoveSummaries: [String] = []
    /// What Jev did in the last job (moves, where it got stuck, why it
    /// handed over), for the job's record; nil when Jev didn't run.
    private(set) var lastJobJevStats: DottieJevRunStats?
    /// True while a replay plays (no Gemini calls, quicker cursor).
    private(set) var isReplaying = false
    /// A replay the user asked for by name, for the job with this wording.
    var requestedReplay: (id: UUID, taskText: String)?

    /// The plan was made or moved on: its steps and the one being done, for
    /// the notch.
    var onPlanChanged: (@MainActor (_ steps: [String], _ currentStepIndex: Int) -> Void)?
    /// The job needs something only the user knows (which account, a code,
    /// okay to pay). Says and shows the question; the answer comes back
    /// through DottieScreenJobQuestions.
    /// kind is ask_user's kind: missing_info, password, code, confirm or
    /// do_it_yourself (away mode asks a confirm with Allow / Deny buttons).
    var onAskUser: (@MainActor (_ question: String, _ kind: String) -> Void)?
    /// The job's goal, "done when" and plan. Nil for quick jobs.
    private(set) var currentGoal: DottieTaskGoal?
    /// A long job gets a plan and a done check before it may finish.
    private var isLongJob = false
    /// What this job did and cost, logged and kept when it ends (DottieJobReport).
    private var jobReport = DottieJobReport()
    /// How many times a finish was sent back because it wasn't done yet.
    private var finishRejectionCount = 0
    /// Jev's "not done yet" on a fresh screen held a finish back this job.
    private var jevHeldBackAFinish = false
    /// The job ended while a check still said it wasn't done: nothing of it
    /// is kept as a way that works (DottieFinishDoubt).
    private var lastFinishWasDoubted = false
    /// The job running now repeats a task (several rounds).
    private var isRepeatedJobRunning = false
    private static let maximumFinishRejections = 2
    /// Passwords and codes the user gave during this job, by placeholder
    /// ("{{code}}"). The model types the placeholder and Dottie fills in the
    /// real thing, so it's never sent to Gemini or saved in a replay.
    private var userSecrets: [String: String] = [:]
    /// The last type_text went into a password box (the user gave it), so
    /// the step isn't saved.
    private var lastTypedIntoSecureField = false
    /// How long a question waits for the user before the job stops.
    private static let answerWaitSeconds: Double = 180
    /// Risky buttons the user allowed from their phone during this job, so
    /// a second click on the same one doesn't ask again.
    private var approvedRiskyLabels: Set<String> = []

    /// The user's own words for this job and the conversation before it.
    private var jobContextForClaude = DottieBrainTalkPlan.JobContext.none

    var isRunning: Bool { runTask != nil }
    /// The running job's turn with the pointer (DottieScreenJobPointer).
    private var currentPointerJobNumber = 0

    /// A job this long gets a short memory of its own steps with each look.
    static let stepsBeforeJobMemoryNote = 8

    /// What the notch shows while a step's answer is slow.
    nonisolated static func slowStepNotice(secondsWaited: Int) -> String {
        "thinking… \(max(0, secondsWaited)) s"
    }

    func start(
        task taskText: String,
        referenceImages: [ReferenceImage] = [],
        context: DottieBrainTalkPlan.JobContext = .none,
        completion: @escaping @MainActor (Outcome) -> Void
    ) {
        stop()
        currentTaskText = taskText
        jobContextForClaude = context
        DottieScreenJobHints.shared.reset()
        DottieScreenJobHints.shared.jobIsRunning = true
        jobModel = nil
        jobTier = .normal
        lastReplayReport = nil
        currentGoal = nil
        isLongJob = false
        finishRejectionCount = 0
        jevHeldBackAFinish = false
        lastFinishWasDoubted = false
        userSecrets = [:]
        approvedRiskyLabels = []
        lastTypedIntoSecureField = false
        pendingExtraImageParts = []
        referenceImageParts = referenceImages.enumerated().flatMap { index, referenceImage -> [[String: Any]] in
            [
                ["text": "Reference picture \(index + 1), \"\(referenceImage.name)\", which the user shared earlier"
                    + (referenceImage.description.isEmpty ? "" : " (\(referenceImage.description))")
                    + ". When the task mentions it, it means the thing in this picture: find it on the screen by its look."],
                ["inlineData": ["mimeType": "image/jpeg", "data": referenceImage.jpegData.base64EncodedString()]]
            ]
        }
        jobReport = DottieJobReport()
        let jobStartedAt = Date()
        let dollarsBeforeJob = DottieAskUsageLog.dollarsSinceLaunch
        // The pointer stays where the job last acted until it ends (a hover
        // menu stays open), then goes back to where the user had it.
        let pointerJobNumber = DottieScreenJobPointer.beginJob()
        currentPointerJobNumber = pointerJobNumber
        // Clicks leave the user's pointer alone, and the job waits while the
        // user uses the mouse or keyboard (DottieBackgroundInput, DottieUserTakeover).
        DottieBackgroundInput.beginJob()
        DottieUserTakeover.shared.beginJob(jobNumber: pointerJobNumber)
        runTask = Task { [weak self] in
            guard let self else { return }
            let outcome = await self.run(taskText: taskText)
            self.finishJobReport(outcome: outcome, startedAt: jobStartedAt, dollarsBeforeJob: dollarsBeforeJob)
            DottieMouseHold.releaseNow(reason: "the job ended")
            DottieScreenJobPointer.endJob(pointerJobNumber)
            DottieUserTakeover.shared.endJob(pointerJobNumber)
            guard !Task.isCancelled else { return }
            DottieScreenJobHints.shared.jobIsRunning = false
            if case .finished = outcome, !self.lastFinishWasDoubted {
                DottieEarlierTries.shared.finished()
                DottieScriptRuns.shared.forget(request: taskText)
                DottieScreenJobHints.shared.keepWorkingHintsAsLessons(taskText: taskText, appName: NSWorkspace.shared.frontmostApplication?.localizedName)
            }
            DottieScreenJobHints.shared.reset()
            self.runTask = nil
            self.currentTaskText = nil
            completion(outcome)
        }
    }

    /// One report line per job, kept for the memory trial in Home → Admin.
    private func finishJobReport(outcome: Outcome, startedAt: Date, dollarsBeforeJob: Double) {
        var finishedReport = jobReport
        finishedReport.seconds = Date().timeIntervalSince(startedAt)
        finishedReport.dollars = max(0, DottieAskUsageLog.dollarsSinceLaunch - dollarsBeforeJob)
        switch outcome {
        case .finished: finishedReport.outcome = "finished"
        case .stopped: finishedReport.outcome = "stopped"
        case .failed: finishedReport.outcome = "failed"
        }
        finishedReport.finishedAt = Date()
        DottieJobReports.shared.add(finishedReport)
    }

    /// Stops after the current action. Returns true if a task was running.
    @discardableResult
    func stop() -> Bool {
        // Stop also ends a gameplay recording being played back.
        let stoppedPlayback = DottieGameplayPlayback.shared.stop()
        guard let runTask else { return stoppedPlayback }
        DottieScreenJobQuestions.shared.resolve(with: nil)
        DottieMouseHold.releaseNow(reason: "the job stopped")
        DottieScreenJobPointer.endJob(currentPointerJobNumber)
        DottieUserTakeover.shared.endJob(currentPointerJobNumber)
        DottieRiskyCountdown.shared.cancel()
        DottieScreenJobHints.shared.reset()
        DottieScreenJobHints.shared.jobIsRunning = false
        runTask.cancel()
        self.runTask = nil
        currentTaskText = nil
        return true
    }

    // MARK: - The loop

    private func run(taskText: String) async -> Outcome {
        guard DottieScreenActionPerformer.canPostEvents else {
            return .failed(reason: "I need Accessibility permission to click and type for you: System Settings → Privacy & Security → Accessibility.")
        }
        // Teaching only learns: a job's own clicks would end up in the lesson.
        guard !DottieWatchAndLearn.shared.isTeaching else {
            return .failed(reason: "You're teaching me right now. Say \u{201C}done teaching\u{201D} first, then ask me again.")
        }
        // The plan's screen jobs for the month (Wasee, 19 Dec): counted once
        // here, on the job's first Worker request, not on each step.
        if let screenJobRefusal = DottieAccount.shared.startFeatureUse(.screenJobs) {
            return .failed(reason: screenJobRefusal)
        }

        var contents: [[String: Any]] = []
        var pendingFunctionResponseParts: [[String: Any]] = []
        var consecutiveRequestFailures = 0
        // Spotting a stuck loop: what the screen looked like before the last
        // actions, and the actions themselves.
        var previousScreenFingerprint: [UInt8]?
        var didActSinceLastLook = false
        var recentActionSignatures: [String] = []
        var actionLog: [String] = []
        // Every action and tool call, and which round of a repeated job this is.
        var jobMemory = DottieJobMemory(taskText: taskText)
        isRepeatedJobRunning = jobMemory.isRepeatedJob
        var earlyFinishRejectionCount = 0
        var unfinishedFinishRejectionCount = 0
        lastJobMoveSummaries = []
        lastJobJevStats = nil
        let lessonSelection = DottieScreenLessons.shared.select(forTask: taskText, frontmostAppName: NSWorkspace.shared.frontmostApplication?.localizedName)
        var lessonsText = lessonSelection.promptText
        // A form job gets the user's saved details up front, so it fills
        // them in without asking. Other jobs don't send them anywhere.
        if DottieFormDetails.taskLooksLikeForm(taskText) {
            let formDetailsText = DottieFormDetails.shared.promptTextForFormJob
            if !formDetailsText.isEmpty {
                lessonsText += "\n" + formDetailsText
            }
        }

        // Instant replay: the same job done before in this app or site
        // runs again from memory, and Gemini only steps in where the
        // screen doesn't match.
        let jobContext = DottieReplayContext.current()
        // The job was asked for in Home, which is still in front: it goes
        // behind the app the job is about.
        await DottieOwnWindowsAside.stepAside()
        if Task.isCancelled { return .stopped }
        // The same job asked again after a try that got stuck starts knowing
        // what did nothing.
        let earlierTry = DottieEarlierTries.shared.begin(taskText: taskText)
        var missedClicks = DottieJobMissedClicks()
        var clickLabelsSinceLastLook: [String] = []
        if let earlierTry { lessonsText = earlierTry.note + "\n" + lessonsText }
        // Understand the goal before acting. Quick asks skip this; long
        // ones get a goal and plan without a model call when one's known.
        let jobSize = DottieTaskGoals.size(of: taskText)
        if jobSize == .long {
            isLongJob = true
            setUpGoal(taskText: taskText, appName: jobContext.appName)
        }
        // App memory, looked up once as the job starts (the app memory
        // review): a task Dottie has done before here (its steps, done check
        // and problems) and the app's card. The memory trial in Home → Admin
        // can run a job without them, to compare.
        let usesAppMemory = DottieAppMemoryTrial.usesMemoryThisJob()
        var startKnowledge = DottieAppTasks.shared.knowledgeAtJobStart(forTask: taskText, context: jobContext)
        // The same job stopped halfway earlier, after it saved or sent
        // something: doing it from the top would do that twice.
        let earlierRun = await earlierRunToCarryOn(taskText: taskText, totalRounds: jobMemory.totalRounds)
        if Task.isCancelled { return .stopped }
        if let earlierRun {
            jobMemory = DottieScriptRunsPlan.memory(carryingOn: earlierRun, taskText: taskText)
            lessonsText = DottieScriptRunsPlan.note(carryingOn: earlierRun) + "\n" + lessonsText
            startKnowledge = startKnowledge.withoutReplay
        }
        let appKnowledgeText = usesAppMemory ? startKnowledge.fullText : ""
        untriedLessonName = startKnowledge.task.flatMap { $0.isUntriedLesson ? $0.name : nil }
        refusedFinalButton = nil
        let hasSavedTaskToReplay = usesAppMemory && startKnowledge.taskToReplay != nil
        jobReport.memoryArm = usesAppMemory ? "on" : "off"
        jobReport.appName = jobContext.siteHost ?? jobContext.appName ?? "unknown"
        var recordedSteps: [DottieReplay.Step] = []
        var unconfirmedStepIndices: [Int] = []
        var replayUsed: DottieReplay?
        var replayedStepCount = 0
        if referenceImageParts.isEmpty, earlierRun == nil {
            let requestedReplay = self.requestedReplay.flatMap { $0.taskText == taskText ? DottieReplayStore.shared.replay(withID: $0.id) : nil }
            self.requestedReplay = nil
            if let replay = requestedReplay ?? DottieReplayStore.shared.bestMatch(for: taskText, context: jobContext) {
                switch await playReplay(replay) {
                case .stopped:
                    return .stopped
                case .finished(let answer, let playedSteps):
                    if let answer { return .finished(answer: answer) }
                    replayUsed = replay
                    recordedSteps = playedSteps
                    replayedStepCount = playedSteps.count
                    lessonsText += "\nDottie already did every step of this job from memory: \(playedSteps.map(\.summary).joined(separator: "; ")). Check the screen: if the task is done, call finish with the answer, read fresh from the screen. If not, carry on from here."
                case .handedOver(let playedSteps, let note):
                    replayUsed = replay
                    recordedSteps = playedSteps
                    replayedStepCount = playedSteps.count
                    if !playedSteps.isEmpty { lessonsText += "\n" + note }
                }
            }
        }
        // What the user showed Dottie about this kind of job (watch and
        // learn) helps both the guess and the screenshot steps. It goes
        // first, before the general lessons, so Jev's cut never drops it.
        let watchedHowTo = DottieWatchAndLearn.shared.howToText(forTask: taskText, context: jobContext)
        if !watchedHowTo.isEmpty {
            lessonsText = watchedHowTo + "\n" + lessonsText
        }
        // The user's own words and the conversation before, for every model
        // that plans or drives this job.
        let contextText = DottieBrainTalkPlan.contextText(jobContextForClaude)
        // Guess first: most apps are laid out the way everyone knows, so
        // the steps are tried by name (menus, shortcuts, controls) before
        // any screenshot goes to a model. A miss hands over to the loop.
        // A job on a named website goes straight to Jev: the guess works
        // through Accessibility, which web pages mostly don't fill in, so
        // it only cost a model call before Jev started.
        let namesAWebsite = !DottieJevDriverPlan.siteAddresses(from: taskText).isEmpty
        // A task Dottie has done before here goes to Jev, which does its
        // saved steps again, so it skips the guess.
        var guessDidSteps = false
        if referenceImageParts.isEmpty, replayUsed == nil, earlierRun == nil, jobSize != .short, !namesAWebsite, !hasSavedTaskToReplay {
            let guessKnownHowTo = [lessonsText, appKnowledgeText, contextText].filter { !$0.isEmpty }.joined(separator: "\n")
            let guessOutcome = await DottieScreenJobGuesser.shared.guessAndRun(taskText: taskText, knownHowTo: guessKnownHowTo) { [weak self] progressLine in
                self?.onProgress?(0, progressLine)
            }
            if Task.isCancelled { return .stopped }
            switch guessOutcome {
            case .finished(let answer, let steps):
                DottieScreenLessons.shared.recordOutcome(lessonIDs: lessonSelection.lessonIDs, succeeded: true)
                lastReplayReport = "🔮 done from memory of the app in \(steps.count) step\(steps.count == 1 ? "" : "s"), no screenshots"
                return .finished(answer: answer)
            case .handedOver(let note, let guessedSteps, let didWholePlan):
                lessonsText += "\n" + note
                // What the guess did counts: the job goes on with the next item.
                jobMemory = DottieJobMemory.afterGuess(taskText: taskText, steps: guessedSteps, didWholePlan: didWholePlan)
                isRepeatedJobRunning = jobMemory.isRepeatedJob
                guessDidSteps = !guessedSteps.isEmpty
            case .notTried:
                break
            }
        }
        // What Jev recorded before handing over, so a job Claude finishes
        // is kept as a named task with Jev's moves and its own.
        var jevRecording = DottieAppTaskRecording()
        var jevPathProblem: DottieAppTaskProblem?
        // Steps the guess did aren't recorded, so what's left isn't the whole task.
        var taskKeptThisJob = guessDidSteps || earlierRun != nil
        // Jev drives: every step it picks the next move from everything
        // Dottie could do now (screen texts, the request's words, sites,
        // apps). The step model below only carries on where Jev got unsure.
        if referenceImageParts.isEmpty, replayUsed == nil {
            let jevActions = DottieJevDriver.Actions(
                progress: { [weak self] stepNumber, line in self?.onProgress?(stepNumber, line) },
                click: { [weak self] point, label, clickCount, isRightClick, screen, stepNumber in
                    guard let result = await self?.performClick(at: point, label: label, isDoubleClick: clickCount == 2, isRightClick: isRightClick, screen: screen, stepNumber: stepNumber) else { return false }
                    return DottieJevDriverPlan.clickWasMade(result)
                },
                hover: { [weak self] point, label, screen, stepNumber in
                    _ = await self?.performHover(at: point, label: label, screen: screen, stepNumber: stepNumber)
                },
                openSite: { [weak self] address, stepNumber, inSameTab in
                    if inSameTab {
                        _ = await self?.performOpenURLInFrontTab(address: address, stepNumber: stepNumber)
                    } else {
                        _ = await self?.performOpenURL(address: address, browserName: nil, stepNumber: stepNumber)
                    }
                },
                askUser: { [weak self] question, stepNumber in
                    await self?.waitForUserAnswer(question: question, kind: "missing_info", stepNumber: stepNumber)
                },
                mayGoOn: { [weak self] in self?.refusedFinalButton == nil }
            )
            let jevOutcome = await DottieJevDriver.run(taskText: taskText, knownHowTo: lessonsText, startKnowledge: startKnowledge,
                                                       usesAppMemory: usesAppMemory, startMemory: jobMemory,
                                                       earlierMissedClicks: Set((earlierTry?.missedClicks ?? [:]).keys),
                                                       context: jobContextForClaude, actions: jevActions)
            jobReport.addJevRun(DottieJevDriver.lastRunStats)
            lastJobJevStats = DottieJevDriver.lastRunStats
            jevRecording = DottieJevDriver.lastRecording
            jevPathProblem = DottieJevDriver.lastPathProblem
            missedClicks = DottieJevDriver.lastMissedClicks
            taskKeptThisJob = guessDidSteps || earlierRun != nil || DottieJevDriver.lastRunKeptItsTask
            if let refusedFinalButton { return Self.stoppedBefore(refusedFinalButton) }
            // The step model goes on from the round Jev got to.
            jobMemory = DottieJevDriver.lastJobMemory
            if Task.isCancelled { return .stopped }
            switch jevOutcome {
            case .finished(let stepCount):
                DottieScreenLessons.shared.recordOutcome(lessonIDs: lessonSelection.lessonIDs, succeeded: true)
                lastReplayReport = "🎯 done on her own in \(stepCount) step\(stepCount == 1 ? "" : "s")"
                return .finished(answer: "Done.")
            case .answered(let answer, let stepCount):
                DottieScreenLessons.shared.recordOutcome(lessonIDs: lessonSelection.lessonIDs, succeeded: true)
                lastReplayReport = "🎯 got there in \(stepCount) step\(stepCount == 1 ? "" : "s") and the answer was read off the screen"
                return .finished(answer: answer)
            case .handedOver(let note):
                if !note.isEmpty { lessonsText += "\n" + note }
            case .notTried:
                break
            }
        }
        // The step model gets the app's card and the saved task's notes too.
        if !appKnowledgeText.isEmpty {
            lessonsText += "\n" + appKnowledgeText
        }
        // And what the user said in their own words, like Jev's planner did.
        if !contextText.isEmpty {
            lessonsText += "\n" + contextText
        }
        // How hard the job is decides the model; asked while the first
        // screenshot is taken.
        let tierTask = Task { () -> DottieModelPicker.Tier in
            return await DottieModelPicker.isSimpleScreenJob(taskText) ? .tiny : .normal
        }

        var stepLimit = Self.stepLimit(isLongJob: isLongJob)
        for stepNumber in 1...Self.maximumLongJobSteps {
            if Task.isCancelled { return .stopped }
            if let refusedFinalButton { return Self.stoppedBefore(refusedFinalButton) }
            stepLimit = Self.stepLimit(isLongJob: isLongJob)
            if stepNumber > stepLimit { break }
            jobReport.stepModelSteps += 1

            // Before looking: if the last click opened something in an app
            // behind this one, bring it forward so the screenshot shows it.
            var windowChangeNote: String?
            if let windowsBefore = windowsBeforeLastClick {
                windowsBeforeLastClick = nil
                windowChangeNote = await Self.followWindowChanges(since: windowsBefore)
            }

            await DottieOwnWindowsAside.stepAside()
            if Task.isCancelled { return .stopped }
            let screenshotDimension = Self.maximumScreenshotDimension
            guard let screen = await DottieDisplayCapture.captureActiveDisplay(maximumDimension: screenshotDimension) else {
                return .failed(reason: "I couldn't see the screen. Dottie needs Screen Recording permission.")
            }
            var screenNote = "Step \(stepNumber). " + Self.describeFrontmostWindow()
            if let windowChangeNote {
                screenNote += "\n" + windowChangeNote
            }
            let screenFingerprint = Self.fingerprint(of: screen.image)
            // The window the moves of this answer are planned for: a later
            // move in the same answer isn't made once another page is in front.
            let frontWindowAtLook = Self.frontWindowKey()
            if didActSinceLastLook {
                let lastActionChangedNothing = previousScreenFingerprint.map { Self.isSameScreen($0, screenFingerprint) } ?? false
                DottieScreenJobHints.shared.noteMove(changedScreen: !lastActionChangedNothing)
            }
            // The user's hints, and a short memory of what this job did
            // (always for a repeated job, and once a job gets long).
            _ = DottieScreenJobHints.shared.takeNew()
            let hintsText = DottieScreenJobHints.shared.stateText
            if !hintsText.isEmpty {
                screenNote += "\n" + hintsText
            }
            if jobMemory.isRepeatedJob || stepNumber > Self.stepsBeforeJobMemoryNote {
                screenNote += "\n" + jobMemory.stateText()
            }
            let openFolderText = await DottieOpenFolderContents.textForFrontFolder()
            if !openFolderText.isEmpty {
                screenNote += "\n" + openFolderText
            }
            let controlListText = screenElements.readList(onDisplay: screen.displayFrame)
            if !controlListText.isEmpty {
                screenNote += "\n" + controlListText
            }
            if didActSinceLastLook,
               let previousScreenFingerprint, Self.isSameScreen(previousScreenFingerprint, screenFingerprint) {
                let missedWithoutThePointer = DottieBackgroundInput.noteLastMoveChangedNothing()
                let mayClickAgain = missedWithoutThePointer && !clickLabelsSinceLastLook.isEmpty
                    && clickLabelsSinceLastLook.allSatisfy { DottieBackgroundInputPlan.mayClickAgainWithRealPointer(label: $0) }
                screenNote += mayClickAgain
                    ? "\nThe screen looks exactly the same as before your last action: the click may not have reached the app. If it's still the right thing to click, click it once more (it now uses the real mouse); otherwise try a different way."
                    : "\nThe screen looks exactly the same as before your last action, so it probably didn't work (or it was already done). Don't repeat it: look at what's really on screen and try a different way, like pressing return, clicking a different spot or result, closing a popup, scrolling, or waiting."
                // Clicks that changed nothing aren't part of the replay, and
                // are remembered on their page so the next job skips them.
                let frontPageNow = DottieAppMemory.shared.frontPageForScreenJob(context: DottieReplayContext.current())
                for index in unconfirmedStepIndices.sorted(by: >) where index < recordedSteps.count {
                    let missedStep = recordedSteps[index]
                    if let frontPageNow, missedStep.action == "click",
                       let missedLabel = [missedStep.target?.title, missedStep.target?.nearbyText, missedStep.target?.descriptionText, missedStep.target?.label]
                           .compactMap({ $0?.trimmingCharacters(in: .whitespacesAndNewlines) }).first(where: { !$0.isEmpty }) {
                        DottieAppMemory.shared.noteMiss(bundleIdentifier: frontPageNow.bundleIdentifier, pageKey: frontPageNow.key,
                                                        label: missedLabel, centerX: 0, centerY: 0)
                    }
                    recordedSteps.remove(at: index)
                }
                for missedLabel in mayClickAgain ? [] : clickLabelsSinceLastLook
                where missedClicks.noteMiss("click:" + missedLabel.lowercased(), moveNumber: jobMemory.totalMovesNoted) {
                    DottieEarlierTries.shared.noteMiss(signature: "click:" + missedLabel.lowercased(), summary: "clicked \(missedLabel)")
                }
                escalateModelIfSimple()
            }
            clickLabelsSinceLastLook = []
            unconfirmedStepIndices = []
            if let repeatedAction = Self.repeatedAction(in: recentActionSignatures) {
                screenNote += "\nYou've done \(repeatedAction) several times and it isn't getting you further. Stop doing it. Check which steps of the task are already done on this screen and move to the next one, or try a completely different way."
                escalateModelIfSimple()
            } else if let actionCycle = Self.alternatingActions(in: recentActionSignatures) {
                // Back and forth (scroll up, scroll down…) or round in a
                // circle of three: on the OpenEMR demo (27 Nov) the job
                // scrolled up and down for 18 steps unnoticed.
                screenNote += "\nYou keep going round in a loop: \(actionCycle). It isn't getting you anywhere. Stop it: check what this screen shows is already done, then do the next part of the task a different way (another control, Tab to the next field, or finish if it's done)."
                escalateModelIfSimple()
            }
            previousScreenFingerprint = screenFingerprint
            didActSinceLastLook = false
            // Every function call needs its response in the next user turn,
            // so a failed request puts these back for the retry.
            let functionResponsesForThisTurn = pendingFunctionResponseParts
            var userParts = functionResponsesForThisTurn
            userParts.append(["inlineData": ["mimeType": "image/jpeg", "data": screen.jpegData.base64EncodedString()]])
            userParts.append(contentsOf: pendingExtraImageParts)
            pendingExtraImageParts = []
            if jobModel == nil {
                jobTier = await tierTask.value
                jobModel = DottieModelPicker.shared.pick(jobTier)
                // Words that didn't say, and a job that doesn't look simple.
                if jobSize == .unsure, jobTier == .normal {
                    isLongJob = true
                }
            }
            let planReminder = isLongJob ? (currentGoal.map { $0.promptText + "\n" } ?? "") : ""
            userParts.append(["text": contents.isEmpty
                ? "Task from the user: \(taskText)\n\(lessonsText)\n\(isLongJob ? longJobBriefing() : "")\(screenNote)\nThis is the screen now. Take the first step."
                : "\(screenNote)\n\(planReminder)This is the screen now. First check it against the task: which steps are already done? Then take the first step that isn't done yet."])
            contents.append(["role": "user", "parts": userParts])
            pendingFunctionResponseParts = []
            Self.dropOldScreenshots(from: &contents)
            // The answer streams in: each move runs as soon as it's written.
            var answerLines: AsyncLineSequence<URLSession.AsyncBytes>.AsyncIterator?
            var bufferedAnswerParts: [[String: Any]] = []
            // A slow answer shows in the notch, so a long think doesn't look
            // like Dottie being stuck. It doesn't name the model: people care
            // that she's working, not who answers.
            let waitingStartedAt = Date()
            let slowAnswerNotice = Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: 6_000_000_000)
                while !Task.isCancelled {
                    guard let self else { return }
                    self.onProgress?(stepNumber, Self.slowStepNotice(secondsWaited: Int(Date().timeIntervalSince(waitingStartedAt))))
                    try? await Task.sleep(nanoseconds: 3_000_000_000)
                }
            }
            do {
                var lineIterator = try await requestNextActions(contents: contents)
                bufferedAnswerParts = try await Self.firstAnswerParts(from: &lineIterator)
                answerLines = lineIterator
                slowAnswerNotice.cancel()
                consecutiveRequestFailures = 0
            } catch {
                slowAnswerNotice.cancel()
                if Task.isCancelled { return .stopped }
                consecutiveRequestFailures += 1
                DottieLog.warning("⚠️ Screen task step \(stepNumber) failed: \(error.localizedDescription)")
                let isRateLimited = (error as NSError).code == 429
                if consecutiveRequestFailures >= 3 {
                    let statusCode = (error as NSError).code
                    let wasBusy = [429, 500, 503, 504].contains(statusCode) || (error as? URLError)?.code == .timedOut
                    return .failed(reason: Self.stepModelFailureReason(statusCode: statusCode, wasBusy: wasBusy))
                }
                // Try the same step again with the same conversation, a
                // little later each time so a per-minute limit can reset.
                contents.removeLast()
                pendingFunctionResponseParts = functionResponsesForThisTurn
                // A busy or slow model is skipped for a while; after two
                // misses in a row the quickest model takes over the steps.
                let failedModel = jobModel ?? ""
                jobModel = DottieModelPicker.shared.pick(consecutiveRequestFailures >= 2 ? .tiny : jobTier, avoiding: [failedModel])
                onProgress?(stepNumber, "slow answer, asking again (\(consecutiveRequestFailures) of 2)")
                let backoffSeconds = UInt64(consecutiveRequestFailures) * (isRateLimited ? 5 : 1)
                try? await Task.sleep(nanoseconds: backoffSeconds * 1_000_000_000)
                continue
            }
            if Task.isCancelled { return .stopped }

            /// The answer's next part: what's already here, then the next
            /// event as it streams in; nil once the answer is over.
            func nextAnswerPart() async -> [String: Any]? {
                while bufferedAnswerParts.isEmpty {
                    do {
                        guard let eventLine = try await answerLines?.next() ?? nil else { return nil }
                        bufferedAnswerParts = Self.answerParts(fromEventLine: eventLine)
                    } catch {
                        if !Task.isCancelled {
                            DottieLog.warning("⚠️ Screen task step \(stepNumber): the answer broke off: \(error.localizedDescription)")
                        }
                        return nil
                    }
                }
                return bufferedAnswerParts.removeFirst()
            }

            var modelParts: [[String: Any]] = []
            var functionCallCount = 0
            var actedThisTurn = false
            while let modelPart = await nextAnswerPart() {
                if Task.isCancelled { return .stopped }
                modelParts.append(modelPart)
                guard let functionCall = modelPart["functionCall"] as? [String: Any] else { continue }
                functionCallCount += 1
                let functionName = functionCall["name"] as? String ?? ""
                let arguments = functionCall["args"] as? [String: Any] ?? [:]
                func respond(_ result: String) {
                    var functionResponse: [String: Any] = ["name": functionName, "response": ["result": result]]
                    if let functionCallID = functionCall["id"] as? String {
                        functionResponse["id"] = functionCallID
                    }
                    pendingFunctionResponseParts.append(["functionResponse": functionResponse])
                }

                // Writing down or moving on in the plan doesn't touch the screen.
                if functionName == "plan" {
                    respond(applyPlan(arguments, taskText: taskText))
                    continue
                }

                // One round of a repeated job is done: the next one starts
                // fresh, so doing the same clicks again isn't "repeating".
                if functionName == "round_done" {
                    if jobMemory.finishRound() {
                        DottieScriptRuns.shared.noteRound(jobMemory.currentRound, request: taskText)
                        // Round 1 worked: kept as the task now, so a long job
                        // that stops later still teaches Dottie the task.
                        if jobMemory.currentRound == 2, !taskKeptThisJob, referenceImageParts.isEmpty {
                            taskKeptThisJob = keepJobAsTask(taskText: taskText, jevRecording: jevRecording, stepModelSteps: recordedSteps,
                                                            matchedTaskID: startKnowledge.task?.id, pathProblem: jevPathProblem)
                        }
                        recentActionSignatures = []
                        missedClicks = DottieJobMissedClicks()
                        onProgress?(stepNumber, "round \(jobMemory.currentRound) of \(jobMemory.totalRounds)")
                        respond("round \(jobMemory.currentRound - 1) done. Now round \(jobMemory.currentRound) of \(jobMemory.totalRounds): do the same steps as round 1 for the next one.")
                    } else {
                        respond(jobMemory.isRepeatedJob && jobMemory.hasRoundsLeft
                            ? "not yet: this round hasn't done anything. Do this round's steps first."
                            : "there's no next round: this job isn't repeated or this is its last round. Call finish when it's done.")
                    }
                    continue
                }

                if functionName == "ask_user" {
                    guard let reply = await askUser(arguments, stepNumber: stepNumber) else {
                        if Task.isCancelled { return .stopped }
                        let question = arguments.dottieString("question") ?? "one thing"
                        return .failed(reason: "I needed you for one thing (\(question)) and didn't hear back, so I stopped there.")
                    }
                    respond(reply)
                    // The user may have changed the screen meanwhile (typed a
                    // code, used Touch ID), so it's not a stuck screen.
                    previousScreenFingerprint = nil
                    continue
                }

                if functionName == "finish" {
                    let answer = (arguments["answer"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                    let didSucceed = (arguments["succeeded"] as? Bool) ?? true
                    // A repeated job isn't finished after its first round.
                    if didSucceed, jobMemory.hasRoundsLeft, earlyFinishRejectionCount < jobMemory.totalRounds {
                        earlyFinishRejectionCount += 1
                        respond("not finished: this is round \(jobMemory.currentRound) of \(jobMemory.totalRounds). If this round is done, call round_done, then do the next round the same way.")
                        continue
                    }
                    // "Only the first move went through, so I stopped": its
                    // own words say there's more to do and nothing needs the
                    // user, so it carries on instead of ending half done.
                    if unfinishedFinishRejectionCount < Self.maximumFinishRejections,
                       DottieLastScreenJob.finishShouldCarryOn(answer: answer) {
                        unfinishedFinishRejectionCount += 1
                        DottieLog.notice("🧭 The finish said the job isn't done, carrying on")
                        onProgress?(stepNumber, "doing the rest")
                        respond(DottieLastScreenJob.carryOnReply)
                        continue
                    }
                    // Don't finish early: a long job is done only when its
                    // "done when" shows on a fresh screen.
                    if didSucceed, isLongJob, finishRejectionCount < Self.maximumFinishRejections,
                       let problem = await doneCheckProblem(actedThisTurn: actedThisTurn, doneCheck: arguments.dottieString("done_check")) {
                        if Task.isCancelled { return .stopped }
                        finishRejectionCount += 1
                        DottieLog.notice("🧭 Not finished yet: \(problem)")
                        onProgress?(stepNumber, "making sure it's really done")
                        respond("not finished: \(problem)")
                        continue
                    }
                    // It ended while its own checks still said no: the user
                    // hears that, and none of it is kept as a way that works.
                    let checkStillSaysNotDone = didSucceed
                        ? await finishCheckStillSaysNo(actedThisTurn: actedThisTurn, doneCheck: arguments.dottieString("done_check")) : false
                    if Task.isCancelled { return .stopped }
                    let answerSaysPartIsLeft = DottieLastScreenJob.finishShouldCarryOn(answer: answer)
                    let isDoubted = DottieFinishDoubt.isDoubted(saidItSucceeded: didSucceed, checkStillSaysNotDone: checkStillSaysNotDone,
                                                                answerSaysPartIsLeft: answerSaysPartIsLeft, hasRoundsLeft: jobMemory.hasRoundsLeft)
                    lastFinishWasDoubted = isDoubted
                    if isDoubted { DottieLog.notice("🧭 The job ended without its checks agreeing, so it isn't kept as a way that works") }
                    // The reward for the tips (and plan) this job was given.
                    DottieScreenLessons.shared.recordOutcome(lessonIDs: lessonSelection.lessonIDs + learnedPlanLessonIDs, succeeded: !isDoubted)
                    // A long job that got done keeps its plan for next time.
                    if !isDoubted, isLongJob, let currentGoal, !currentGoal.steps.isEmpty {
                        DottieScreenLessons.shared.addPlan(currentGoal, task: taskText, appName: jobContext.appName)
                    }
                    if let lesson = (arguments["lesson"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !lesson.isEmpty {
                        DottieScreenLessons.shared.add(lesson, task: taskText, appName: NSWorkspace.shared.frontmostApplication?.localizedName, cameFromSuccess: !isDoubted)
                    }
                    let finalAnswer = DottieFinishDoubt.answer(answer.isEmpty ? "All done." : answer, saidItSucceeded: didSucceed,
                                                               checkStillSaysNotDone: checkStillSaysNotDone, answerSaysPartIsLeft: answerSaysPartIsLeft)
                    if !isDoubted, referenceImageParts.isEmpty, !taskKeptThisJob {
                        taskKeptThisJob = keepJobAsTask(taskText: taskText, jevRecording: jevRecording, stepModelSteps: recordedSteps,
                                                        matchedTaskID: startKnowledge.task?.id, pathProblem: jevPathProblem)
                    }
                    if !isDoubted, referenceImageParts.isEmpty, !recordedSteps.isEmpty, !guessDidSteps {
                        saveReplay(taskText: taskText, context: jobContext, steps: recordedSteps, answer: finalAnswer, replacing: replayUsed)
                        if replayedStepCount > 0 {
                            lastReplayReport = "⚡ \(replayedStepCount) of \(recordedSteps.count) steps from memory"
                        }
                    }
                    return .finished(answer: finalAnswer)
                }

                // A later move of this answer was planned on the screen as it
                // was: once an earlier move brought another page or window to
                // the front, it waits for a fresh look.
                if actedThisTurn, Self.frontWindowKey() != frontWindowAtLook {
                    respond(DottieStreamedMovesPlan.notDoneAfterPageChangedResult)
                    continue
                }

                let actionSignature = Self.signature(functionName: functionName, arguments: arguments)
                recentActionSignatures.append(actionSignature)
                if recentActionSignatures.count > 6 { recentActionSignatures.removeFirst() }
                actionLog.append(actionSignature)
                jobMemory.noteMove(actionSignature)
                lastJobMoveSummaries = jobMemory.allMoves
                let result: String
                // Clicking the same thing over and over (a link that opens a
                // new tab each time) piles up tabs, so the third click in a
                // row is refused.
                let modelClickLabel = arguments.dottieString("label") ?? ""
                // While away, the words on the real control (read on the Mac)
                // count too, so an empty or vague label can't hide a Send.
                var clickLabel = modelClickLabel
                if functionName == "click", DottieAwayMode.shared.isAway,
                   let awayClickPoint = Self.clickPoint(arguments: arguments, screen: screen) {
                    let controlText = DottieAX.controlText(atAppKitPoint: awayClickPoint)
                    if DottieAwayMode.isRiskyLabel(controlText), !DottieAwayMode.isRiskyLabel(modelClickLabel) {
                        clickLabel = modelClickLabel.isEmpty ? controlText : "\(modelClickLabel) (\(controlText))"
                    }
                }
                if functionName == "click",
                   recentActionSignatures.suffix(4).filter({ $0 == actionSignature }).count >= 3 {
                    result = "not clicked: you've already clicked this 3 times. It probably worked and opened somewhere else (a new tab, a new window or another app), or it doesn't do what you think. Look at the window title and the tab bar, switch to the tab or app it opened, or try a different way. Don't click it again."
                } else if functionName == "click", missedClicks.struckOff.contains("click:" + modelClickLabel.lowercased()) {
                    result = "not clicked: clicking \"\(modelClickLabel)\" already did nothing twice in this job. Check the right app is in front (open_app brings it there), then take another way."
                } else if functionName == "click", DottieAwayMode.shared.isAway,
                          DottieAwayMode.isRiskyLabel(clickLabel), !approvedRiskyLabels.contains(clickLabel.lowercased()),
                          !(await confirmRiskyClickWhileAway(label: clickLabel, taskText: taskText, screen: screen, stepNumber: stepNumber)) {
                    // Away, nothing that pays, sends, posts or deletes is
                    // clicked without a yes from the user's phone. With no
                    // phone to ask, it waits for the user at the Mac.
                    if Task.isCancelled { return .stopped }
                    result = "not clicked: the user said no, didn't answer, or can't be asked right now about clicking \"\(clickLabel)\". Don't click it or anything that does the same. Finish now, saying what's done and that this step is waiting for them."
                } else {
                    // What it takes to do this step again without Gemini.
                    // Passwords and codes the user gave are never saved.
                    let typesUserSecret = functionName == "type_text" && ((arguments["text"] as? String) ?? "").contains("{{")
                    let replayStep = typesUserSecret ? nil : await replayStep(functionName: functionName, arguments: arguments, screen: screen)
                    result = await perform(functionName: functionName, arguments: arguments, screen: screen, stepNumber: stepNumber)
                    if functionName == "click", !modelClickLabel.isEmpty { clickLabelsSinceLastLook.append(modelClickLabel) }
                    let typedIntoPasswordBox = functionName == "type_text" && lastTypedIntoSecureField
                    if let replayStep, Self.resultLooksDone(result), !typedIntoPasswordBox {
                        if replayStep.action == "click" || replayStep.action == "scroll" {
                            unconfirmedStepIndices.append(recordedSteps.count)
                        }
                        recordedSteps.append(replayStep)
                    }
                }
                respond(result)
                didActSinceLastLook = true
                actedThisTurn = true
            }
            if Task.isCancelled { return .stopped }
            contents.append(["role": "model", "parts": modelParts])

            guard functionCallCount > 0 else {
                // Plain text instead of an action: treat it as the answer.
                let answerText = modelParts
                    .filter { ($0["thought"] as? Bool) != true }
                    .compactMap { $0["text"] as? String }
                    .joined()
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                return .finished(answer: answerText.isEmpty ? "All done." : answerText)
            }

            // Let pages load and animations finish before the next look. A
            // turn that only planned has nothing to wait for.
            if actedThisTurn {
                try? await Task.sleep(nanoseconds: 900_000_000)
            }
        }

        DottieScreenLessons.shared.recordOutcome(lessonIDs: lessonSelection.lessonIDs + learnedPlanLessonIDs, succeeded: false)
        // Next time, the job starts knowing this path didn't work.
        DottieScreenLessons.shared.add(
            "This didn't finish in \(stepLimit) steps. Ended up repeating: \(actionLog.suffix(4).joined(separator: "; ")). Try a different route next time.",
            task: taskText,
            appName: NSWorkspace.shared.frontmostApplication?.localizedName
        )
        return .failed(reason: "That took more than \(stepLimit) steps, so I stopped.")
    }

    // MARK: - Instant replays

    private enum ReplayResult {
        /// All steps done. With an answer the job is finished; without one
        /// (it reads something off the screen) Gemini takes one look.
        case finished(answer: String?, playedSteps: [DottieReplay.Step])
        case handedOver(playedSteps: [DottieReplay.Step], note: String)
        case stopped
    }

    private func playReplay(_ replay: DottieReplay) async -> ReplayResult {
        DottieLog.notice("⚡ Replaying \"\(replay.name)\" (\(replay.steps.count) steps)")
        let startedAt = Date()
        let player = DottieReplayPlayer()
        player.onProgress = { [weak self] text in self?.onProgress?(0, text) }
        player.onWillClick = { [weak self] point, displayFrame in await self?.onWillClick?(point, displayFrame) }
        if let planSteps = replay.planSteps, !planSteps.isEmpty {
            onPlanChanged?(planSteps, 0)
        }
        isReplaying = true
        let result = await player.play(replay)
        isReplaying = false
        switch result {
        case .stopped:
            return .stopped
        case .completed(let playedSteps):
            // A sign-in that needs a code this time isn't done, however
            // much the window looks like last time.
            let stillNotDone = await Self.screenShowsNotDoneSign(forTask: replay.taskText)
            if !replay.needsFreshAnswer, !stillNotDone, await Self.screenLooksFinished(like: replay) {
                let seconds = Date().timeIntervalSince(startedAt)
                DottieReplayStore.shared.noteUsed(replay.id, seconds: seconds)
                lastReplayReport = "⚡ done from memory in " + String(format: "%.1fs", seconds)
                DottieLog.notice("⚡ Replay done in \(String(format: "%.1f", seconds))s")
                return .finished(answer: replay.answer, playedSteps: playedSteps)
            }
            return .finished(answer: nil, playedSteps: playedSteps)
        case .handedOver(let playedSteps, let stepIndex, let reason):
            let doneText = playedSteps.map(\.summary).joined(separator: "; ")
            let note = "Dottie already did these steps of this job from memory: \(doneText). The next saved step (\(replay.steps[stepIndex].summary)) didn't match the screen (\(reason)). Check the screen and carry on from here."
            return .handedOver(playedSteps: playedSteps, note: note)
        }
    }

    /// The window ends up where the first run ended (by its title), so a
    /// replay that went somewhere else gets a look from Gemini.
    private static func screenLooksFinished(like replay: DottieReplay) async -> Bool {
        guard let finalWindowTitle = replay.finalWindowTitle else {
            try? await Task.sleep(nanoseconds: 400_000_000)
            return true
        }
        let deadline = Date().addingTimeInterval(2.5)
        repeat {
            if let windowTitle = DottieReplayContext.current().windowTitle,
               windowTitle == finalWindowTitle || DottieReplayStore.wordOverlap(windowTitle, finalWindowTitle) >= 0.5 {
                return true
            }
            try? await Task.sleep(nanoseconds: 200_000_000)
        } while Date() < deadline
        return false
    }

    /// A step as it can be done again: its arguments, and for clicks and
    /// fields, everything that finds the target again.
    private func replayStep(functionName: String, arguments: [String: Any], screen: DottieDisplayCapture.Screenshot) async -> DottieReplay.Step? {
        let replayableActions: Set<String> = ["open_app", "open_url", "click", "hover", "type_text", "press_keys", "scroll", "wait", "wait_for_video_end"]
        guard replayableActions.contains(functionName) else { return nil }
        var storedArguments: [String: String] = [:]
        for key in ["double_click", "right_click", "select_all_first", "press_enter"] {
            if let value = (arguments[key] as? Bool) ?? (arguments[key] as? NSNumber)?.boolValue, value {
                storedArguments[key] = "true"
            }
        }
        for key in ["amount", "seconds", "max_seconds"] {
            if let value = (arguments[key] as? NSNumber)?.doubleValue {
                storedArguments[key] = key == "amount" ? String(Int(value)) : String(value)
            }
        }
        for key in ["name", "url", "browser", "text", "keys", "direction"] {
            if let value = arguments[key] as? String, !value.isEmpty {
                storedArguments[key] = key == "direction" ? value.lowercased() : value
            }
        }
        var target: DottieReplay.Target?
        if ["click", "hover", "type_text", "scroll"].contains(functionName), let point = Self.clickPoint(arguments: arguments, screen: screen) {
            target = await DottieReplayTargets.capture(at: point, label: arguments["label"] as? String, screen: screen)
        }
        if ["click", "hover"].contains(functionName), target == nil { return nil }
        return DottieReplay.Step(action: functionName, arguments: storedArguments, target: target)
    }

    /// The action did what it said ("clicked", "typed it"), not an error
    /// or a refusal.
    static func resultLooksDone(_ result: String) -> Bool {
        let lowercasedResult = result.lowercased()
        return !["error", "couldn't", "unknown", "refused", "not clicked", "stopped"].contains { lowercasedResult.hasPrefix($0) }
    }

    /// Keeps a job the step model finished (or a repeated job's first
    /// round) as a named task: Jev's moves first, then the step model's,
    /// on the app or site in front now (never Dottie's own window).
    /// Returns whether there was anything to keep.
    @discardableResult
    private func keepJobAsTask(taskText: String, jevRecording: DottieAppTaskRecording, stepModelSteps: [DottieReplay.Step],
                               matchedTaskID: UUID?, pathProblem: DottieAppTaskProblem?) -> Bool {
        var recording = jevRecording
        let frontContext = DottieReplayContext.current()
        if let bundleIdentifier = frontContext.appBundleIdentifier, bundleIdentifier != Bundle.main.bundleIdentifier {
            let placeKey = DottieAppTaskPlan.placeKey(siteHost: frontContext.siteHost, bundleIdentifier: bundleIdentifier)
            let placeName = frontContext.siteHost ?? frontContext.appName ?? bundleIdentifier
            for replayStep in stepModelSteps {
                guard let step = DottieAppTaskPlan.step(fromReplayStep: replayStep, requestText: taskText) else { continue }
                recording.note(step, placeKey: placeKey, placeName: placeName, bundleIdentifier: bundleIdentifier)
            }
        }
        guard !recording.steps.isEmpty else {
            DottieLog.notice("🗂️ A finished job had no steps to keep as a task")
            return false
        }
        recording.finalPageTitle = frontContext.windowTitle
        DottieAppTasks.shared.noteJobFinished(request: taskText, matchedTaskID: matchedTaskID, recording: recording, pathProblem: pathProblem)
        return true
    }

    private func saveReplay(taskText: String, context: DottieReplayContext, steps: [DottieReplay.Step], answer: String, replacing earlierReplay: DottieReplay?) {
        let firstAction = steps.first?.action ?? ""
        let name = taskText.trimmingCharacters(in: .whitespacesAndNewlines)
        DottieReplayStore.shared.save(DottieReplay(
            id: earlierReplay?.id ?? UUID(),
            name: String(name.prefix(1).uppercased() + name.dropFirst().prefix(69)),
            taskText: taskText,
            appBundleIdentifier: context.appBundleIdentifier,
            appName: context.appName,
            siteHost: context.siteHost,
            startsOnItsOwn: firstAction == "open_app" || firstAction == "open_url",
            steps: steps,
            answer: answer,
            needsFreshAnswer: DottieReplayStore.needsFreshAnswer(task: taskText, answer: answer),
            finalWindowTitle: DottieReplayContext.current().windowTitle,
            createdAt: earlierReplay?.createdAt ?? Date(),
            lastUsedAt: Date(),
            useCount: earlierReplay?.useCount ?? 0,
            lastReplaySeconds: earlierReplay?.lastReplaySeconds,
            planSteps: isLongJob ? currentGoal?.steps : nil
        ))
    }

    /// A job that looked simple but isn't going well moves to the normal
    /// model.
    private func escalateModelIfSimple() {
        guard jobTier == .tiny else { return }
        jobTier = .normal
        jobModel = DottieModelPicker.shared.pick(.normal)
        DottieLog.notice("🧭 Screen task: moving to \(jobModel ?? "the normal model")")
    }

    // MARK: - Goals and plans (DottieTaskGoal)

    /// The goal and plan a long job starts with: a plan that worked before
    /// for a similar job, else a common goal's ready plan. Neither costs a
    /// model call. Without either, the model writes one with its first step.
    private func setUpGoal(taskText: String, appName: String?) {
        let commonGoal = DottieTaskGoals.template(for: taskText)
        if var learnedGoal = DottieScreenLessons.shared.learnedPlan(forTask: taskText, appName: appName) {
            learnedGoal.notDoneSigns = commonGoal?.notDoneSigns ?? []
            if learnedGoal.doneWhen.isEmpty { learnedGoal.doneWhen = commonGoal?.doneWhen ?? "" }
            currentGoal = learnedGoal
        } else {
            currentGoal = commonGoal
        }
        if let currentGoal {
            DottieLog.notice("🎯 Goal (\(currentGoal.source.rawValue)): \(currentGoal.goal). Done when: \(currentGoal.doneWhen)")
            onPlanChanged?(currentGoal.steps, currentGoal.currentStepIndex)
        }
    }

    /// The lesson a learned plan came from, to score it with the outcome.
    private var learnedPlanLessonIDs: [UUID] {
        currentGoal?.learnedLessonID.map { [$0] } ?? []
    }

    /// What the first request of a long job adds to the task.
    private func longJobBriefing() -> String {
        guard let currentGoal else {
            return "This is a longer job: work out what the user really wants done, not just the first click (\"sign in with this account\" means signed in, not the account clicked). Call plan with the goal, done_when (what the screen shows once it's really done) and 3-6 short steps, together with your first action.\n"
        }
        let planOrigin = currentGoal.source == .learned
            ? "This plan worked before for a job like this; follow it unless the screen says otherwise, and call plan only to change it or move current_step."
            : "Call plan with your own goal, done_when and steps for this screen (keep or fix the ones above), together with your first action."
        return "This is a longer job: keep going until the goal is really done, not just the first click.\n\(currentGoal.promptText)\n\(planOrigin)\n"
    }

    /// Takes the model's plan, or its move to the next step.
    private func applyPlan(_ arguments: [String: Any], taskText: String) -> String {
        var taskGoal = currentGoal ?? DottieTaskGoal(
            goal: taskText,
            doneWhen: "",
            steps: [],
            notDoneSigns: DottieTaskGoals.notDoneSigns(for: taskText),
            source: .model
        )
        if let goalText = arguments.dottieString("goal") { taskGoal.goal = String(goalText.prefix(200)) }
        if let doneWhen = arguments.dottieString("done_when") { taskGoal.doneWhen = String(doneWhen.prefix(300)) }
        let newSteps = ((arguments["steps"] as? [Any]) ?? [])
            .compactMap { ($0 as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .prefix(8)
            .map { String($0.prefix(120)) }
        if !newSteps.isEmpty {
            taskGoal.steps = Array(newSteps)
            taskGoal.currentStepIndex = 0
        }
        if let currentStepNumber = arguments.dottieNumber("current_step"), !taskGoal.steps.isEmpty {
            taskGoal.currentStepIndex = min(max(Int(currentStepNumber) - 1, 0), taskGoal.steps.count - 1)
        }
        currentGoal = taskGoal
        // The model saw a job worth planning, so it gets the done check.
        isLongJob = true
        onPlanChanged?(taskGoal.steps, taskGoal.currentStepIndex)
        return "plan noted. keep going; call plan again with current_step as you move on, or with new steps when the screen changes the plan."
    }

    /// The earlier run of this job to carry on from, or nil to start at the
    /// top. No answer means carry on: that never does a thing twice.
    private func earlierRunToCarryOn(taskText: String, totalRounds: Int) async -> DottieUnfinishedRun? {
        guard let earlierRun = DottieScriptRuns.shared.unfinishedRun(forRequest: taskText) else { return nil }
        let question = DottieScriptRunsPlan.question(about: earlierRun, totalRounds: totalRounds)
        let answer = await waitForUserAnswer(question: question, kind: "missing_info", stepNumber: 0)
        if Task.isCancelled { return nil }
        if let answer, DottieScriptRunsPlan.saysStartOver(answer) {
            DottieScriptRuns.shared.forget(request: taskText)
            return nil
        }
        DottieLog.notice("🗂️ Carrying on a screen job that stopped halfway earlier")
        DottieScriptRuns.shared.noteRound(earlierRun.round, request: taskText)
        return earlierRun
    }

    /// Puts the question to the user (notch, or phone while away) and
    /// waits for their answer; nil when none came in time.
    private func waitForUserAnswer(question: String, kind: String, stepNumber: Int) async -> String? {
        DottieLog.notice("🙋 Screen job asks: \(question)")
        onProgress?(stepNumber, "waiting for you: \(question)")
        onAskUser?(question, kind)
        // Away, the question is on the user's phone and may take a while.
        let answerWaitSeconds = DottieAwayMode.shared.questionsGoToPhone ? DottieAwayMode.phoneAnswerWaitSeconds : Self.answerWaitSeconds
        guard let answer = await DottieScreenJobQuestions.shared.waitForAnswer(to: question, timeoutSeconds: answerWaitSeconds),
              !Task.isCancelled else { return nil }
        onProgress?(stepNumber, "got it, carrying on")
        return answer
    }

    /// Asks the user once and waits for the answer. Returns what to tell
    /// the model, or nil when no answer came (or the job was stopped).
    private func askUser(_ arguments: [String: Any], stepNumber: Int) async -> String? {
        let question = arguments.dottieString("question") ?? "What should I do next?"
        let kind = arguments.dottieString("kind")?.lowercased() ?? "missing_info"
        // A form detail the user already gave on an earlier form is
        // answered from memory, without asking again.
        let formField = kind == "missing_info" ? arguments.dottieString("field") : nil
        if let formField, let savedValue = DottieFormDetails.shared.value(forField: formField) {
            DottieLog.notice("🙋 Screen job asked for \(formField); answered from saved form details")
            onProgress?(stepNumber, "using your saved \(DottieFormDetails.fieldKey(formField).replacingOccurrences(of: "_", with: " "))")
            return "from the user's saved form details, \(DottieFormDetails.fieldKey(formField)): \(savedValue). Use it; don't ask the user."
        }
        guard let answer = await waitForUserAnswer(question: question, kind: kind, stepNumber: stepNumber) else { return nil }
        switch kind {
        case "password", "code":
            let placeholder = "{{\(kind)}}"
            userSecrets[placeholder] = answer
            return "the user gave the \(kind). It isn't shown to you: to type it, call type_text with text exactly \(placeholder) on the right field and Dottie fills in the real one."
        case "do_it_yourself":
            return "the user says: \(answer). Look at the new screenshot and carry on from there."
        default:
            if let formField {
                switch DottieFormDetails.shared.save(field: formField, value: answer) {
                case .saved:
                    return "the user answered: \(answer). Carry on with that; don't ask again. (Saved as their \(DottieFormDetails.fieldKey(formField)) for future forms.)"
                case .refusedSensitive, .refusedEmpty, .rememberingOff:
                    break
                }
            }
            return "the user answered: \(answer). Carry on with that; don't ask again."
        }
    }

    /// Away mode: asks the phone, with the screenshot, before clicking a
    /// button that pays, sends, posts or deletes. True when allowed. False
    /// when no phone is paired or it can't be reached, so the click waits
    /// for the user at the Mac instead of going ahead.
    private func confirmRiskyClickWhileAway(label: String, taskText: String, screen: DottieDisplayCapture.Screenshot, stepNumber: Int) async -> Bool {
        guard DottieAwayMode.shared.questionsGoToPhone else {
            onProgress?(stepNumber, "leaving \"\(label)\" for you: no phone to ask")
            DottieAwayMode.shared.record(.asked, title: "Waiting for you at the Mac", detail: "For \"\(taskText.prefix(160))\", didn't click \"\(label)\" because no phone could be asked.", screenshotJPEG: screen.jpegData)
            return false
        }
        onProgress?(stepNumber, "asking your phone before \"\(label)\"")
        let isAllowed = await DottieAwayMode.shared.confirmOnPhone(
            "For \"\(taskText.prefix(160))\", I'm about to click \"\(label)\". Go ahead?",
            screenshotJPEG: screen.jpegData
        )
        if isAllowed {
            approvedRiskyLabels.insert(label.lowercased())
        }
        return isAllowed
    }

    /// Why a finish can't count yet, or nil when it can: the done-when has
    /// to show on a screen taken after the last action. Text recognition on
    /// the Mac catches "still on the password page" without a model call.
    private func doneCheckProblem(actedThisTurn: Bool, doneCheck: String?) async -> String? {
        let doneWhen = (currentGoal?.doneWhen).flatMap { $0.isEmpty ? nil : $0 } ?? "every part of the task is done on screen"
        if let notDoneSigns = currentGoal?.notDoneSigns, !notDoneSigns.isEmpty {
            if actedThisTurn {
                try? await Task.sleep(nanoseconds: 700_000_000)
            }
            if let freshScreen = await DottieDisplayCapture.captureActiveDisplay(maximumDimension: Self.maximumScreenshotDimension),
               let visibleSign = await DottieTaskGoals.visibleNotDoneSign(in: freshScreen.image, signs: notDoneSigns) {
                return "the screen still shows \"\(visibleSign)\", so it isn't done (done when: \(doneWhen)). Keep going on the next screenshot: pick the account, use the password the browser offers, or ask_user for what's missing."
            }
        }
        if let unfinishedPlanProblem = currentGoal?.unfinishedPlanProblem {
            return unfinishedPlanProblem
        }
        if actedThisTurn {
            return "you acted and finished in the same turn, so you haven't seen the result yet. Look at the next screenshot and finish only if it shows the job is done (done when: \(doneWhen)); otherwise keep going."
        }
        if (doneCheck ?? "").isEmpty {
            return "check the done-when on this screenshot first (done when: \(doneWhen)). If it's met, call finish again with done_check saying what on screen shows it. If not, keep going."
        }
        // A second opinion from Jev on a fresh screen: only a clear "no" holds
        // the finish back, so a slow or unsure Jev never stops a done job.
        // It holds back once at most, and never on a repeated job, whose
        // done-when (every new patient added) can't show on one screen.
        if !jevHeldBackAFinish, !isRepeatedJobRunning, await jevClearlySaysNotDone() {
            DottieLog.notice("🎯 Jev says the job isn't done yet")
            jevHeldBackAFinish = true
            return "a check of the screen says it isn't done yet (done when: \(doneWhen)). Look at the next screenshot and keep going; finish only once it shows."
        }
        return nil
    }

    /// Jev on a fresh screen: true only for a clear "no".
    private func jevClearlySaysNotDone() async -> Bool {
        guard let specificDoneWhen = currentGoal?.doneWhen, !specificDoneWhen.isEmpty,
              let freshScreen = await DottieDisplayCapture.captureActiveDisplay(maximumDimension: Self.maximumScreenshotDimension),
              let doneProbability = await DottieJev.probability(of: specificDoneWhen, in: freshScreen.image) else { return false }
        return DottieJevProtocol.clearlyNotDone(probability: doneProbability)
    }

    /// A long job that finishes after its checks held it back: whether they
    /// still say it isn't done. A job never held back was checked just now.
    private func finishCheckStillSaysNo(actedThisTurn: Bool, doneCheck: String?) async -> Bool {
        guard isLongJob, !isRepeatedJobRunning else { return false }
        if finishRejectionCount >= Self.maximumFinishRejections,
           await doneCheckProblem(actedThisTurn: actedThisTurn, doneCheck: doneCheck) != nil { return true }
        return jevHeldBackAFinish ? await jevClearlySaysNotDone() : false
    }

    /// True when a common goal's "not done yet" words are on screen now.
    private static func screenShowsNotDoneSign(forTask taskText: String) async -> Bool {
        let notDoneSigns = DottieTaskGoals.notDoneSigns(for: taskText)
        guard !notDoneSigns.isEmpty,
              let screen = await DottieDisplayCapture.captureActiveDisplay(maximumDimension: maximumScreenshotDimension) else { return false }
        return await DottieTaskGoals.visibleNotDoneSign(in: screen.image, signs: notDoneSigns) != nil
    }

    // MARK: - Spotting a stuck loop

    /// A tiny grayscale copy of the screen, to tell whether an action
    /// changed anything.
    static func fingerprint(of image: CGImage) -> [UInt8] {
        let width = 64, height = 40
        var pixels = [UInt8](repeating: 0, count: width * height)
        pixels.withUnsafeMutableBytes { buffer in
            guard let context = CGContext(
                data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width,
                space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue
            ) else { return }
            context.interpolationQuality = .medium
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        }
        return pixels
    }

    /// Nearly no pixel moved (a blinking caret or clock doesn't count).
    static func isSameScreen(_ first: [UInt8], _ second: [UInt8]) -> Bool {
        guard first.count == second.count, !first.isEmpty else { return false }
        let changedPixels = zip(first, second).filter { abs(Int($0) - Int($1)) > 12 }.count
        return Double(changedPixels) / Double(first.count) < 0.003
    }

    static func signature(functionName: String, arguments: [String: Any]) -> String {
        let label = (arguments["label"] as? String) ?? (arguments["text"] as? String) ?? (arguments["keys"] as? String)
            ?? (arguments["url"] as? String) ?? (arguments["name"] as? String) ?? (arguments["direction"] as? String) ?? ""
        return label.isEmpty ? functionName : "\(functionName) \"\(label.prefix(60))\""
    }

    /// The newest moves going round in a loop: two moves taking turns
    /// (scroll up, scroll down, scroll up, scroll down) or a circle of three
    /// done twice. Nil when the moves aren't a loop.
    static func alternatingActions(in signatures: [String]) -> String? {
        for loopLength in [2, 3] {
            let movesNeeded = loopLength * 2
            guard signatures.count >= movesNeeded else { continue }
            let newestMoves = Array(signatures.suffix(movesNeeded))
            let firstPass = Array(newestMoves.prefix(loopLength))
            let secondPass = Array(newestMoves.suffix(loopLength))
            guard firstPass == secondPass, Set(firstPass).count == loopLength else { continue }
            return firstPass.joined(separator: ", then ")
        }
        return nil
    }

    /// An action done three times in the last four (scrolling and waiting
    /// repeat legitimately, so they need more).
    static func repeatedAction(in signatures: [String]) -> String? {
        guard let lastSignature = signatures.last else { return nil }
        let isNaturallyRepeated = lastSignature.hasPrefix("scroll") || lastSignature.hasPrefix("wait")
        let repeatCount = signatures.suffix(isNaturallyRepeated ? 6 : 4).filter { $0 == lastSignature }.count
        return repeatCount >= (isNaturallyRepeated ? 5 : 3) ? lastSignature : nil
    }

    // MARK: - Actions

    private func perform(functionName: String, arguments: [String: Any], screen: DottieDisplayCapture.Screenshot, stepNumber: Int) async -> String {
        func text(_ key: String) -> String? {
            let value = (arguments[key] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
            return value?.isEmpty == false ? value : nil
        }
        func flag(_ key: String) -> Bool { (arguments[key] as? Bool) ?? ((arguments[key] as? NSNumber)?.boolValue ?? false) }
        func boxCenter() -> CGPoint? {
            guard let box = arguments["box_2d"] as? [Any] else { return nil }
            let numbers = box.compactMap { ($0 as? NSNumber)?.doubleValue }
            guard numbers.count == 4 else { return nil }
            let (ymin, xmin, ymax, xmax) = (numbers[0], numbers[1], numbers[2], numbers[3])
            guard ymax >= ymin, xmax >= xmin else { return nil }
            return screen.globalPoint(normalizedX: (xmin + xmax) / 2, normalizedY: (ymin + ymax) / 2)
        }
        /// The box's middle, moved to the middle of the real control under
        /// it when there is one, so a box a few pixels off still hits.
        func clickPoint() -> CGPoint? {
            Self.clickPoint(arguments: arguments, screen: screen)
        }

        switch functionName {
        case "open_app":
            guard let appName = text("name") else { return "error: no app name" }
            onProgress?(stepNumber, "opening \(appName)")
            let didOpen = await Self.openApplication(named: appName)
            try? await Task.sleep(nanoseconds: 1_200_000_000)
            return didOpen ? "opened \(appName); it's in front now" : "couldn't find an app called \(appName)"

        case DottieQuickMacAction.functionName:
            onProgress?(stepNumber, "doing it on the Mac: \(text("action") ?? "a quick action")")
            let quickActionResult = await DottieQuickMacAction.perform(arguments: arguments)
            try? await Task.sleep(nanoseconds: 400_000_000)
            return quickActionResult

        case "open_url":
            return await performOpenURL(address: text("url"), browserName: text("browser"), stepNumber: stepNumber)

        case "click" where DottieScreenElementsPlan.requestedNumber(in: arguments) != nil,
             "hover" where DottieScreenElementsPlan.requestedNumber(in: arguments) != nil,
             "type_text" where DottieScreenElementsPlan.requestedNumber(in: arguments) != nil:
            return await performOnListedElement(functionName: functionName, arguments: arguments, screen: screen, stepNumber: stepNumber)

        case "click":
            let modelBoxCenter = boxCenter()
            let snappedModelPoint = clickPoint()
            let jevClickPoint = await Self.jevClickPoint(label: text("label"), screen: screen)
            let finalClickPoint = jevClickPoint ?? snappedModelPoint
            // Click check: where the model pointed vs. where Dottie clicks,
            // logged and kept as a picture, so a miss shows its cause.
            if let modelBoxCenter, let finalClickPoint {
                let finalPointSource: DottieClickCheck.FinalPointSource = jevClickPoint != nil
                    ? .jev
                    : (finalClickPoint == modelBoxCenter ? .modelBox : .accessibilitySnap)
                DottieClickCheck.record(stepNumber: stepNumber, label: text("label") ?? "it", screenshot: screen.image, displayFrame: screen.displayFrame,
                                        modelPoint: modelBoxCenter, finalPoint: finalClickPoint, source: finalPointSource)
            }
            return await performClick(at: finalClickPoint, label: text("label") ?? "it", isDoubleClick: flag("double_click"), isRightClick: flag("right_click"), screen: screen, stepNumber: stepNumber)

        case "hover":
            return await performHover(at: clickPoint(), label: text("label") ?? "it", screen: screen, stepNumber: stepNumber)

        case "type_text":
            return await performTypeText(arguments: arguments, fieldPoint: clickPoint(), selectsAllFirst: flag("select_all_first"), pressesEnter: flag("press_enter"), screen: screen, stepNumber: stepNumber)

        case "press_keys":
            guard let keys = text("keys") else { return "error: no keys" }
            await waitWhileUserIsBusy(stepNumber: stepNumber)
            if !(await DottieRiskyCountdown.shared.allowRiskyKeys(keys)) {
                return Task.isCancelled ? "stopped" : DottieRiskyCountdownPlan.cancelledResult(label: keys)
            }
            onProgress?(stepNumber, "pressing \(keys)")
            return DottieScreenActionPerformer.press(keyCombination: keys)
                ? "pressed \(keys)"
                : "unknown key \(keys); use names like cmd+l, enter, escape, tab, up, down"

        case "drag":
            guard let dragStart = boxCenter(),
                  let dragEnd = Self.centerOfBox(arguments["to_box_2d"], screen: screen) else {
                return "error: give box_2d (what to grab) and to_box_2d (where to drop it), each [ymin, xmin, ymax, xmax] 0-1000"
            }
            let dragLabel = text("label") ?? "it"
            await waitWhileUserIsBusy(stepNumber: stepNumber)
            onProgress?(stepNumber, "dragging \(dragLabel)")
            await DottieScreenActionPerformer.drag(from: dragStart, to: dragEnd)
            try? await Task.sleep(nanoseconds: 500_000_000)
            return "dragged \(dragLabel). Check on the next screenshot that it landed where you meant; if it snapped back, try grabbing its drag handle or the item's title."

        case "scroll":
            return await performScroll(arguments: arguments, directionName: text("direction"), boxCenter: boxCenter(), screen: screen, stepNumber: stepNumber)

        case "search_web":
            let query = ((arguments["query"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !query.isEmpty else { return "error: search_web needs a query" }
            onProgress?(stepNumber, "looking up \(query)")
            let results = await DottieWebSearch.search(query)
            // Keep the conversation small; the start of the page has the answer.
            return String(results.prefix(4000))

        case "wait":
            let seconds = min(max((arguments["seconds"] as? NSNumber)?.doubleValue ?? 2, 0.5), 120)
            onProgress?(stepNumber, seconds > 10 ? "waiting \(Int(seconds)) seconds" : "waiting for it to load")
            try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
            return "waited \(Int(seconds.rounded())) seconds"

        case "app_memory":
            onProgress?(stepNumber, "remembering how this app works")
            let rememberedText = await DottieAppMemory.shared.recall(forTask: currentTaskText ?? "", readsPageClosely: flag("read_page_closely"))
            return rememberedText.isEmpty ? "Dottie doesn't remember anything about this app yet (or app memory is off)." : rememberedText

        case "zoom":
            return await performZoom(arguments: arguments, screen: screen, stepNumber: stepNumber)

        case "save_picture":
            return await performSavePicture(arguments: arguments, name: text("name") ?? "picture", description: text("description") ?? "", screen: screen, stepNumber: stepNumber)

        case "wait_for_video_end":
            let maximumSeconds = (arguments["max_seconds"] as? NSNumber)?.doubleValue ?? 600
            onProgress?(stepNumber, "watching the video to the end")
            return await DottieBrowser.waitForVideoToEnd(maximumSeconds: maximumSeconds)

        default:
            return "error: unknown action \(functionName)"
        }
    }

    /// Opens a web address in the browser the model named, or the user's own.
    private func performOpenURL(address givenAddress: String?, browserName: String?, stepNumber: Int) async -> String {
        guard var address = givenAddress else { return "error: no url" }
        if !address.contains("://") { address = "https://" + address }
        guard let url = URL(string: address), ["http", "https"].contains(url.scheme?.lowercased() ?? "") else {
            return "error: not a web address"
        }
        onProgress?(stepNumber, "opening \(url.host ?? address)")
        // The page already open in a tab (in any browser) is used as it is.
        if await DottieBrowser.bringOpenTabForward(address: address) {
            try? await Task.sleep(nanoseconds: 500_000_000)
            return "\(address) was already open in a tab, so switched to that tab; it's in front now"
        }
        let didOpen: Bool
        if let browserName {
            didOpen = await Self.open(url, inApplicationNamed: browserName)
        } else {
            didOpen = await DottieBrowser.openInUsersBrowser(url)
        }
        try? await Task.sleep(nanoseconds: 1_500_000_000)
        return didOpen ? "opened \(address)" : "couldn't open \(address)"
    }

    /// What the user hears when the step model stops answering: what went
    /// wrong and when to try again (about a minute, once the busy model and
    /// Jev's one-minute rest are over), so a stopped job never just ends.
    static func stepModelFailureReason(statusCode: Int, wasBusy: Bool) -> String {
        if wasBusy {
            return "The AI models are too busy right now, so I stopped. Wait about a minute and ask me again."
        }
        if statusCode == 401 {
            return "My sign-in ran out, so I stopped. Ask me again, and if it happens twice, sign in to Dottie again."
        }
        let whatWentWrong = statusCode == -2 ? "an empty answer" : "error \(statusCode)"
        return "The step model stopped giving me steps (\(whatWentWrong)), so I stopped. Wait a few seconds and try again."
    }

    /// Opens a page in the browser tab in front, the way a person would
    /// (cmd+L, the address, Return), so a job that already opened the site
    /// doesn't pile up tabs. Works in every browser, Opera included, since
    /// it needs no scripting.
    private func performOpenURLInFrontTab(address: String, stepNumber: Int) async -> String {
        let fullAddress = address.contains("://") ? address : "https://" + address
        onProgress?(stepNumber, "opening \(URL(string: fullAddress)?.host ?? address)")
        guard DottieScreenActionPerformer.press(keyCombination: "cmd+l") else {
            return await performOpenURL(address: address, browserName: nil, stepNumber: stepNumber)
        }
        try? await Task.sleep(nanoseconds: 250_000_000)
        guard await DottieTypingCheck.type(fullAddress) != .didNotLand else {
            return await performOpenURL(address: address, browserName: nil, stepNumber: stepNumber)
        }
        _ = DottieScreenActionPerformer.press(keyCombination: "return")
        try? await Task.sleep(nanoseconds: 1_500_000_000)
        return "opened \(fullAddress) in the same tab"
    }

    /// A click, hover or typing aimed at a control from the numbered list:
    /// the control is read again first, and a changed one is refused.
    private func performOnListedElement(functionName: String, arguments: [String: Any], screen: DottieDisplayCapture.Screenshot, stepNumber: Int) async -> String {
        guard let number = DottieScreenElementsPlan.requestedNumber(in: arguments) else { return "error: element must be a number from the list" }
        let listedElement: DottieScreenElementsPlan.Element
        switch screenElements.recheck(number: number) {
        case .success(let elementNow):
            listedElement = elementNow
        case .failure(let failure):
            DottieLog.notice("🔢 A listed control changed before the move, so it wasn't done")
            return failure.text
        }
        let point = screen.globalPoint(normalizedX: listedElement.centerX, normalizedY: listedElement.centerY)
        let label = arguments.dottieString("label") ?? listedElement.label
        let flag = { (key: String) -> Bool in (arguments[key] as? Bool) ?? ((arguments[key] as? NSNumber)?.boolValue ?? false) }
        switch functionName {
        case "hover":
            return await performHover(at: point, label: label, screen: screen, stepNumber: stepNumber)
        case "type_text":
            return await performTypeText(arguments: arguments, fieldPoint: point, selectsAllFirst: flag("select_all_first"),
                                         pressesEnter: flag("press_enter"), screen: screen, stepNumber: stepNumber)
        default:
            return await performClick(at: point, label: label, isDoubleClick: flag("double_click"), isRightClick: flag("right_click"),
                                      screen: screen, stepNumber: stepNumber)
        }
    }

    /// Holds the next move while the user is using the mouse or keyboard.
    private func waitWhileUserIsBusy(stepNumber: Int) async {
        await DottieUserTakeover.shared.waitWhileUserIsBusy { [weak self] stepText in
            self?.onProgress?(stepNumber, stepText)
        }
    }

    /// Clicks a point, showing the cursor fly there first.
    private func performClick(at clickPoint: CGPoint?, label: String, isDoubleClick: Bool, isRightClick: Bool, screen: DottieDisplayCapture.Screenshot, stepNumber: Int) async -> String {
        guard let point = clickPoint else { return "error: box_2d must be [ymin, xmin, ymax, xmax] from 0 to 1000" }
        await waitWhileUserIsBusy(stepNumber: stepNumber)
        if Task.isCancelled { return "stopped" }
        if !isRightClick, !(await userAllowsFirstTry(of: label, stepNumber: stepNumber)) {
            return "not clicked: the user didn't say yes. Do nothing else."
        }
        // Sending, deleting, paying or quitting waits a few seconds with
        // Cancel and Do it now in the notch (DottieRiskyCountdown).
        if !(await DottieRiskyCountdown.shared.allowRiskyClick(modelLabel: label, at: point)) {
            return Task.isCancelled ? "stopped" : DottieRiskyCountdownPlan.cancelledResult(label: label)
        }
        onProgress?(stepNumber, "clicking \(label)")
        // From a hover menu, glide to the item so the menu stays open on the way.
        if DottieScreenJobPointer.restsOnHoverSpot {
            await DottieScreenActionPerformer.glidePointer(to: point, isHover: false)
        }
        await onWillClick?(point, screen.displayFrame)
        if Task.isCancelled { return "stopped" }
        windowsBeforeLastClick = Self.windowSnapshot()
        // A double-click on something in Finder opens it by its path: Finder
        // often ignores clicks that don't come from the real mouse.
        if isDoubleClick, !isRightClick, let openedName = await DottieOpenFolderContents.openItem(labeled: label) {
            return "opened \(openedName)"
        }
        DottieScreenActionPerformer.click(at: point, clickCount: isDoubleClick ? 2 : 1, isRightClick: isRightClick)
        if !isRightClick { DottieScriptRuns.shared.noteClick(label: label, request: currentTaskText) }
        return "clicked \(label)"
    }

    /// A lesson Dottie never did herself before: she asks once before the
    /// button that makes it final. No answer counts as no, and ends the job.
    private func userAllowsFirstTry(of label: String, stepNumber: Int) async -> Bool {
        guard let untriedLessonName,
              let question = DottieScriptRecordCheck.questionBeforeFirstTry(taskName: untriedLessonName, buttonLabel: label) else { return true }
        let answer = await waitForUserAnswer(question: question, kind: "missing_info", stepNumber: stepNumber)
        if let answer, DottieScriptRecordCheck.saysYes(answer) {
            self.untriedLessonName = nil
            return true
        }
        DottieLog.notice("🗂️ A lesson's first try stopped before its final button: the user didn't say yes")
        refusedFinalButton = label
        return false
    }

    private static func stoppedBefore(_ buttonLabel: String) -> Outcome {
        .failed(reason: "you didn't say yes to \u{201C}\(buttonLabel)\u{201D}, so I stopped before pressing it. What I filled in is still on the screen.")
    }

    /// Points the mouse at something without clicking, for menus and
    /// controls that only show while the mouse is over them. The pointer
    /// stays there until the next move.
    private func performHover(at hoverPoint: CGPoint?, label: String, screen: DottieDisplayCapture.Screenshot, stepNumber: Int) async -> String {
        guard let point = hoverPoint else { return "error: box_2d must be [ymin, xmin, ymax, xmax] from 0 to 1000" }
        await waitWhileUserIsBusy(stepNumber: stepNumber)
        onProgress?(stepNumber, "pointing at \(label)")
        await DottieScreenActionPerformer.glidePointer(to: point, isHover: true)
        await onWillClick?(point, screen.displayFrame)
        if Task.isCancelled { return "stopped" }
        try? await Task.sleep(nanoseconds: UInt64(DottieScreenJobPointerPlan.hoverRestSeconds * 1_000_000_000))
        return "the mouse is over \(label) now and stays there. If a menu or controls opened, they're on the next screenshot: click the one you need."
    }

    /// Types text, after clicking the field when a box came with it. Passwords are typed only when the user gave them.
    private func performTypeText(arguments: [String: Any], fieldPoint: CGPoint?, selectsAllFirst: Bool, pressesEnter: Bool, screen: DottieDisplayCapture.Screenshot, stepNumber: Int) async -> String {
        guard var typedText = arguments["text"] as? String, !typedText.isEmpty else { return "error: no text" }
        // "{{code}}" is a code or password the user gave (ask_user).
        var isUserSecret = false
        for (placeholder, secret) in userSecrets where typedText.contains(placeholder) {
            typedText = typedText.replacingOccurrences(of: placeholder, with: secret)
            isUserSecret = true
        }
        if typedText.contains("{{") && typedText.contains("}}") {
            return "error: the user hasn't given that yet. ask_user for it first."
        }
        lastTypedIntoSecureField = false
        await waitWhileUserIsBusy(stepNumber: stepNumber)
        if Task.isCancelled { return "stopped" }
        if let point = fieldPoint {
            await onWillClick?(point, screen.displayFrame)
            if Task.isCancelled { return "stopped" }
            DottieScreenActionPerformer.click(at: point, clickCount: 1, isRightClick: false)
            try? await Task.sleep(nanoseconds: 350_000_000)
        }
        if DottieScreenActionPerformer.isFocusedFieldSecure {
            // Only a password the user gave; never a guess.
            let userGaveIt = isUserSecret || (typedText.count >= 4 && (currentTaskText ?? "").contains(typedText))
            guard userGaveIt else {
                return "refused: that's a password box and the user hasn't given you this password. If the browser or keychain offers a saved one (a list under the field, a key icon, or the field fills itself), click that. Otherwise ask_user: kind password to get it, or kind do_it_yourself to have them type it."
            }
            lastTypedIntoSecureField = true
        }
        onProgress?(stepNumber, isUserSecret || lastTypedIntoSecureField ? "typing what you gave me" : "typing \"\(typedText.prefix(40))\"")
        guard await DottieTypingCheck.type(typedText, selectsAllFirst: selectsAllFirst) != .didNotLand else {
            return "error: typed it twice and the text box still holds what it did before\(pressesEnter ? ", so return wasn't pressed" : ""). click the box again or use another way."
        }
        if pressesEnter {
            try? await Task.sleep(nanoseconds: 150_000_000)
            DottieScreenActionPerformer.press(keyCombination: "enter")
        }
        return pressesEnter ? "typed it and pressed return" : "typed it"
    }

    /// Scrolls where the content is.
    private func performScroll(arguments: [String: Any], directionName: String?, boxCenter: CGPoint?, screen: DottieDisplayCapture.Screenshot, stepNumber: Int) async -> String {
        guard let direction = directionName.flatMap({ DottieScreenAction.ScrollDirection(rawValue: $0.lowercased()) }) else {
            return "error: direction must be up, down, left or right"
        }
        await waitWhileUserIsBusy(stepNumber: stepNumber)
        onProgress?(stepNumber, "scrolling \(direction.rawValue)")
        let amount = Int((arguments["amount"] as? NSNumber)?.doubleValue ?? 5)
        // Scroll where the content is, not wherever the user's pointer is.
        let scrollPoint = boxCenter ?? screen.globalPoint(normalizedX: 500, normalizedY: 550)
        DottieScreenActionPerformer.scroll(direction: direction, amount: amount, at: scrollPoint)
        return "scrolled \(direction.rawValue)"
    }

    /// Sends the model a sharp close-up of one part of the screen with its next screenshot.
    private func performZoom(arguments: [String: Any], screen: DottieDisplayCapture.Screenshot, stepNumber: Int) async -> String {
        guard let box = arguments["box_2d"] as? [Any] else { return "error: zoom needs box_2d" }
        let numbers = box.compactMap { ($0 as? NSNumber)?.doubleValue }
        guard numbers.count == 4, numbers[2] > numbers[0], numbers[3] > numbers[1],
              let sharpImage = await DottieDisplayCapture.captureImage(displayFrame: screen.displayFrame, maximumDimension: 2880) else {
            return "error: box_2d must be [ymin, xmin, ymax, xmax]"
        }
        let imageWidth = Double(sharpImage.width), imageHeight = Double(sharpImage.height)
        let cropRect = CGRect(
            x: numbers[1] / 1000 * imageWidth, y: numbers[0] / 1000 * imageHeight,
            width: (numbers[3] - numbers[1]) / 1000 * imageWidth, height: (numbers[2] - numbers[0]) / 1000 * imageHeight
        ).integral
        guard let croppedImage = sharpImage.cropping(to: cropRect),
              let croppedJPEG = NSBitmapImageRep(cgImage: croppedImage).representation(using: .jpeg, properties: [.compressionFactor: 0.85]) else {
            return "couldn't zoom there."
        }
        onProgress?(stepNumber, "taking a closer look")
        pendingExtraImageParts.append(["text": "Zoomed-in view of box \(numbers.map { Int($0) }) on the screenshot before this one (sharper; boxes for actions still go on the full screenshot):"])
        pendingExtraImageParts.append(["inlineData": ["mimeType": "image/jpeg", "data": croppedJPEG.base64EncodedString()]])
        return "zoomed in; the close-up comes with the next screenshot."
    }

    /// Saves the screen, or one boxed part of it, to the picture library.
    private func performSavePicture(arguments: [String: Any], name: String, description: String, screen: DottieDisplayCapture.Screenshot, stepNumber: Int) async -> String {
        var pictureImage = screen.image
        if let box = arguments["box_2d"] as? [Any] {
            let numbers = box.compactMap { ($0 as? NSNumber)?.doubleValue }
            if numbers.count == 4, numbers[2] > numbers[0], numbers[3] > numbers[1] {
                let imageWidth = Double(screen.image.width), imageHeight = Double(screen.image.height)
                // A little of the surroundings helps recognize it later.
                let padding = 0.15
                let boxWidth = numbers[3] - numbers[1], boxHeight = numbers[2] - numbers[0]
                let cropRect = CGRect(
                    x: max(0, (numbers[1] - boxWidth * padding) / 1000 * imageWidth),
                    y: max(0, (numbers[0] - boxHeight * padding) / 1000 * imageHeight),
                    width: boxWidth * (1 + 2 * padding) / 1000 * imageWidth,
                    height: boxHeight * (1 + 2 * padding) / 1000 * imageHeight
                ).integral
                if let croppedImage = screen.image.cropping(to: cropRect) { pictureImage = croppedImage }
            }
        }
        guard let pngData = NSBitmapImageRep(cgImage: pictureImage).representation(using: .png, properties: [:]) else {
            return "couldn't save the picture."
        }
        onProgress?(stepNumber, "remembering \(name)")
        return onSavePicture?(pngData, name, description) ?? "pictures can't be saved right now."
    }

    /// The box's middle, moved to the middle of the real control under it
    /// when there is one, so a box a few pixels off still hits.
    /// The middle of a 0-1000 box on the screenshot, in global AppKit
    /// points, or nil when it isn't four numbers in order.
    static func centerOfBox(_ boxValue: Any?, screen: DottieDisplayCapture.Screenshot) -> CGPoint? {
        guard let numbers = normalizedBoxCenter(boxValue) else { return nil }
        return screen.globalPoint(normalizedX: numbers.x, normalizedY: numbers.y)
    }

    /// The middle of a [ymin, xmin, ymax, xmax] box in its own 0-1000
    /// space, or nil. Pure, so it can be tested.
    nonisolated static func normalizedBoxCenter(_ boxValue: Any?) -> (x: Double, y: Double)? {
        guard let box = boxValue as? [Any] else { return nil }
        let numbers = box.compactMap { ($0 as? NSNumber)?.doubleValue }
        guard numbers.count == 4, numbers[2] >= numbers[0], numbers[3] >= numbers[1] else { return nil }
        return (x: (numbers[1] + numbers[3]) / 2, y: (numbers[0] + numbers[2]) / 2)
    }

    /// Where Jev finds what the step model named, snapped to the real control
    /// under it, or nil (no useful label, Jev unsure or not set up) so the
    /// model's own box is used. The model says what to click; Jev says
    /// exactly where.
    private static func jevClickPoint(label: String?, screen: DottieDisplayCapture.Screenshot) async -> CGPoint? {
        guard let label, DottieJevProtocol.isUsefulTargetLabel(label),
              let jevBox = await DottieJev.findPreciseBox(target: label, on: screen) else { return nil }
        let normalizedBox = jevBox.normalizedBox
        let topLeft = screen.globalPoint(normalizedX: normalizedBox.xmin, normalizedY: normalizedBox.ymin)
        let bottomRight = screen.globalPoint(normalizedX: normalizedBox.xmax, normalizedY: normalizedBox.ymax)
        let boxFrame = CGRect(x: topLeft.x, y: bottomRight.y, width: bottomRight.x - topLeft.x, height: topLeft.y - bottomRight.y)
        let snappedFrame = AccessibilitySnap.refinedFrame(boxFrame)
        DottieLog.notice("🎯 Jev found the click target")
        return CGPoint(x: snappedFrame.midX, y: snappedFrame.midY)
    }

    private static func clickPoint(arguments: [String: Any], screen: DottieDisplayCapture.Screenshot) -> CGPoint? {
        guard let box = arguments["box_2d"] as? [Any] else { return nil }
        let numbers = box.compactMap { ($0 as? NSNumber)?.doubleValue }
        guard numbers.count == 4, numbers[2] >= numbers[0], numbers[3] >= numbers[1] else { return nil }
        let topLeft = screen.globalPoint(normalizedX: numbers[1], normalizedY: numbers[0])
        let bottomRight = screen.globalPoint(normalizedX: numbers[3], normalizedY: numbers[2])
        let boxFrame = CGRect(x: topLeft.x, y: bottomRight.y, width: bottomRight.x - topLeft.x, height: topLeft.y - bottomRight.y)
        let snappedFrame = AccessibilitySnap.refinedFrame(boxFrame)
        return CGPoint(x: snappedFrame.midX, y: snappedFrame.midY)
    }

    /// Brings a running app forward, else launches it by name.
    /// Opens (or brings to the front) an app by name. Always through
    /// NSWorkspace.openApplication, also for a running app: since macOS 14
    /// NSRunningApplication.activate from an app that isn't in front (Dottie
    /// almost never is) often does nothing and returns false, which is why
    /// "open Notes" failed with Notes already running in round 2 of 1.0.80.
    static func openApplication(named appName: String) async -> Bool {
        let wantedName = comparableApplicationName(appName)
        let runningApplication = NSWorkspace.shared.runningApplications.first(where: {
            $0.activationPolicy == .regular && comparableApplicationName($0.localizedName ?? "") == wantedName
        })
        let installedApplicationURL = applicationURL(named: appName)
            ?? DottieInstalledApps.shared.installedApp(matchingSpokenName: appName)?.url
        // An app kept as a file (TLauncher.jar on the Desktop): a running one
        // shows as Java, so its file is what's opened or brought forward.
        let isRunningFromItsOwnApp = runningApplication?.bundleURL
            .map { comparableApplicationName($0.lastPathComponent) == wantedName } ?? false
        if installedApplicationURL == nil, !isRunningFromItsOwnApp, let itemURL = DottieNamedItemOpener.itemURL(named: appName) {
            return await DottieNamedItemOpener.open(itemURL)
        }
        // Not an app and not in the usual folders: anywhere in the home folder.
        if installedApplicationURL == nil, runningApplication == nil, let foundURL = await DottieNamedItemOpener.itemAnywhere(named: appName) {
            return await DottieNamedItemOpener.open(foundURL)
        }
        let applicationURL = runningApplication?.bundleURL ?? installedApplicationURL
        if let applicationURL {
            let configuration = NSWorkspace.OpenConfiguration()
            configuration.activates = true
            do {
                _ = try await NSWorkspace.shared.openApplication(at: applicationURL, configuration: configuration)
                return true
            } catch {
                DottieLog.warning("⚠️ Couldn't open \(appName) through Launch Services: \(error.localizedDescription)")
            }
        } else {
            DottieLog.warning("⚠️ No installed app is called \(appName)")
        }
        guard let runningApplication else { return false }
        runningApplication.unhide()
        return runningApplication.activate(options: [.activateAllWindows])
    }

    /// An app name the way it's compared: lowercased, without ".app" or
    /// spaces around it.
    nonisolated static func comparableApplicationName(_ appName: String) -> String {
        appName.lowercased().replacingOccurrences(of: ".app", with: "").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// The best of `candidateNames` (app names without ".app") for an asked
    /// name: an exact match first, else the first that starts with it
    /// ("opera" finds "Opera GX"). nil when none fits.
    nonisolated static func bestApplicationName(for appName: String, among candidateNames: [String]) -> String? {
        let wantedName = comparableApplicationName(appName)
        guard !wantedName.isEmpty else { return nil }
        if let exactName = candidateNames.first(where: { comparableApplicationName($0) == wantedName }) { return exactName }
        return candidateNames.first { comparableApplicationName($0).hasPrefix(wantedName) }
    }

    static func open(_ url: URL, inApplicationNamed appName: String) async -> Bool {
        guard let applicationURL = applicationURL(named: appName) else {
            // A browser that isn't installed ("in Chrome" on a Mac with
            // Brave) opens the page in the browser the user uses, not the
            // system default (Wasee, 14 Dec: Safari opened on a blank page).
            if ["http", "https"].contains(url.scheme?.lowercased() ?? "") {
                return await DottieBrowser.openInUsersBrowser(url)
            }
            return NSWorkspace.shared.open(url)
        }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        return (try? await NSWorkspace.shared.open([url], withApplicationAt: applicationURL, configuration: configuration)) != nil
    }

    /// Finds an installed app by name in the usual folders ("opera" finds
    /// Opera GX.app too).
    private static func applicationURL(named appName: String) -> URL? {
        let searchFolders = [
            URL(fileURLWithPath: "/Applications"),
            URL(fileURLWithPath: "/Applications/Utilities"),
            URL(fileURLWithPath: "/System/Applications"),
            URL(fileURLWithPath: "/System/Applications/Utilities"),
            FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Applications")
        ]
        var appURLsByName: [String: URL] = [:]
        var appNamesInOrder: [String] = []
        for folder in searchFolders {
            guard let folderItems = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil) else { continue }
            for itemURL in folderItems where itemURL.pathExtension == "app" {
                let itemName = itemURL.deletingPathExtension().lastPathComponent
                guard appURLsByName[itemName] == nil else { continue }
                appURLsByName[itemName] = itemURL
                appNamesInOrder.append(itemName)
            }
        }
        return bestApplicationName(for: appName, among: appNamesInOrder).flatMap { appURLsByName[$0] }
    }

    // MARK: - New tabs and windows

    struct WindowSnapshot {
        struct Window {
            let processID: pid_t
            let appName: String
            let title: String
        }
        let frontmostProcessID: pid_t?
        let windows: [CGWindowID: Window]
    }

    /// Every normal window on screen with its title (titles need the
    /// Screen Recording permission Dottie already has).
    static func windowSnapshot() -> WindowSnapshot {
        let ownProcessID = ProcessInfo.processInfo.processIdentifier
        var windows: [CGWindowID: WindowSnapshot.Window] = [:]
        if let windowList = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] {
            for windowInfo in windowList {
                guard (windowInfo[kCGWindowLayer as String] as? Int) == 0,
                      let windowNumber = windowInfo[kCGWindowNumber as String] as? Int,
                      let processID = windowInfo[kCGWindowOwnerPID as String] as? Int32,
                      processID != ownProcessID else { continue }
                windows[CGWindowID(windowNumber)] = WindowSnapshot.Window(
                    processID: processID,
                    appName: windowInfo[kCGWindowOwnerName as String] as? String ?? "an app",
                    title: windowInfo[kCGWindowName as String] as? String ?? ""
                )
            }
        }
        return WindowSnapshot(frontmostProcessID: NSWorkspace.shared.frontmostApplication?.processIdentifier, windows: windows)
    }

    /// What the last click opened, for the model. A link opened in an app
    /// behind the front one (a browser getting a link from Mail or Slack)
    /// is brought to the front so the next screenshot shows it.
    private static func followWindowChanges(since before: WindowSnapshot) async -> String? {
        let after = windowSnapshot()
        var changedWindows: [WindowSnapshot.Window] = []
        for (windowID, window) in after.windows {
            let earlierWindow = before.windows[windowID]
            if earlierWindow == nil || (earlierWindow?.title != window.title && !window.title.isEmpty) {
                changedWindows.append(window)
            }
        }
        guard !changedWindows.isEmpty else { return nil }

        let frontmostProcessID = after.frontmostProcessID
        if frontmostProcessID != before.frontmostProcessID {
            let frontWindow = changedWindows.first { $0.processID == frontmostProcessID } ?? changedWindows[0]
            return "Your last click brought \(frontWindow.appName) to the front\(frontWindow.title.isEmpty ? "" : " (\"\(frontWindow.title.prefix(100))\")"). Carry on there."
        }
        // Only a browser: other apps behind (music, chat) retitle their
        // windows on their own all the time.
        if let backgroundWindow = changedWindows.first(where: { window in
            window.processID != frontmostProcessID
                && DottieBrowser.isBrowser(bundleIdentifier: NSRunningApplication(processIdentifier: window.processID)?.bundleIdentifier)
        }) {
            NSRunningApplication(processIdentifier: backgroundWindow.processID)?.activate()
            try? await Task.sleep(nanoseconds: 500_000_000)
            return "Your last click opened \(backgroundWindow.title.isEmpty ? "something" : "\"\(backgroundWindow.title.prefix(100))\"") in \(backgroundWindow.appName) behind the app you were in, so Dottie brought \(backgroundWindow.appName) to the front. It's on this screenshot now. Don't click that link again."
        }
        guard let frontWindow = changedWindows.first(where: { $0.processID == frontmostProcessID }) else { return nil }
        return "Your last click changed the window to \"\(frontWindow.title.prefix(100))\" (a new page or tab). That's what this screenshot shows."
    }

    private static func describeFrontmostWindow() -> String {
        guard let frontmostApplication = NSWorkspace.shared.frontmostApplication else { return "" }
        var description = "Frontmost app: \(frontmostApplication.localizedName ?? "unknown")"
        let applicationElement = AXUIElementCreateApplication(frontmostApplication.processIdentifier)
        var focusedWindowValue: CFTypeRef?
        if AXUIElementCopyAttributeValue(applicationElement, kAXFocusedWindowAttribute as CFString, &focusedWindowValue) == .success,
           let focusedWindowValue, CFGetTypeID(focusedWindowValue) == AXUIElementGetTypeID() {
            var titleValue: CFTypeRef?
            if let focusedWindowElement = DottieAccessibilityCast.element(focusedWindowValue), AXUIElementCopyAttributeValue(focusedWindowElement, kAXTitleAttribute as CFString, &titleValue) == .success,
               let title = titleValue as? String, !title.isEmpty {
                description += ", window: \(title.prefix(120))"
            }
        }
        return description + "."
    }

    // MARK: - Gemini

    private static let systemInstruction = """
    You operate the user's Mac to finish a task they asked for, one or a few actions at a time. Each turn you get a fresh screenshot of the screen they're working on; reply only with function calls.

    How to work:
    - Work toward what the user really wants done, not just the first click. "Sign in with this account" is done when they're signed in (the account's picture or name shows and the sign-in page is gone), not when the account is clicked. "Send it to sam" is done when it shows as sent.
    - For a longer job, call plan (goal, done_when, 3-6 short steps) together with your first action. As you go, call plan again with current_step, or with new steps when the screen changes things. Expect detours and go through them: "choose an account", "continue as", consent and "allow access" screens, "stay signed in?", cookie banners, a code or 2-step check, a saved password the browser or keychain offers (click it).
    - Look at the screenshot carefully before acting. Each screenshot comes with a numbered list of the front window's controls read from the app itself: when what you want is in that list, act on it by its number (element), which never misses. Otherwise click things by their box on the screenshot (box_2d: [ymin, xmin, ymax, xmax], 0-1000 across the image).
    - When you're sure of the next few moves on this screen (click a box, type, press return), give them all in one answer, in order: each runs as soon as you've written it. Stop after a move that opens another page or window, since the rest would be planned on a screen that's gone.
    - To use an app, call open_app with its name (it comes to the front). To visit a site in a browser that's already open, press cmd+t for a new tab first (never type over the tab the user has open: it may be their video, document or form), then type the address or search and press return. Stay in that new tab for the rest of the job. If the user named a browser, use that browser.
    - To type into a field, pass the field's box_2d to type_text so it's clicked first; use press_enter to submit.
    - Prefer keyboard shortcuts when one exists, they never miss: close tab cmd+w, new tab cmd+t, reopen closed tab cmd+shift+t, next/previous tab ctrl+tab / ctrl+shift+tab, address bar cmd+l, reload cmd+r, back cmd+[, find cmd+f, close window cmd+shift+w.
    - After an action that loads something, the next screenshot shows the result; use wait if it's still loading.
    - A window shows only part of a long list. Before saying what a folder or list holds, or that something is missing, scroll through all of it, or use the folder's full list when the screen note gives one.
    - Do every part the task asks for, "if it's missing, download it" included. Finishing after the first part isn't done; if one part truly can't be done, do the others and say which one wasn't.
    - Scroll to find things that aren't visible. Prefer obvious, direct paths: menus, tabs, search boxes, profile pages.
    - When the task names several things ("merge PR 36 and 37", "reply to sam, then anna"), do them one at a time in exactly the order the user gave, even when a later one is listed first on screen or is easier to reach. Finish one completely before starting the next.
    - Every turn, check the new screenshot against the task before acting: what's already done? If the step you were on already happened (the chat is open, the text is typed, the page loaded), move on to the next step instead of doing it again.
    - To watch a video or reel once (\"watch it, then like it\"), start it, call wait_for_video_end, and go on when it returns.
    - Expect hiccups: popups and cookie banners (close them or press escape), slow pages (wait once, then reload or go another way), search results that don't show (press return, or click the result that's there), things not where you expected (scroll, use the app's search, or its menu bar). If an action didn't change the screen, never repeat it as is: try something else.
    - Don't give up when something isn't where you expected. It's usually a click or two away: another tab, a menu or the menu bar, a sidebar, further down, the site's or app's own search, or another page. When you don't know where something lives or how a site or app does it, call search_web (like "where are releases on a github repo" or "how to turn on subtitles in vlc") and follow what it says. Try at least three different ways before deciding it can't be done.
    - Before finish, check the done_when on the latest screenshot (one taken after your last action) and say what shows it in done_check. If it isn't met, don't finish: keep going.
    - When the task is done, call finish with the answer for the user: one or two short, plain sentences with the actual result (like "you're ranked 312th in the RSNA knee competition"). Also call finish if you truly can't go on (a captcha, or you've tried several ways), saying what you tried and why it stopped.
    - Ask only when you must, with ask_user, once, in one short line: something only the user knows (which account when several fit and the task doesn't say, a password nobody saved, a code sent to their phone), something only they can do (Touch ID, their Mac password), or before a risky step the task didn't clearly ask for (paying, sending, posting, deleting, changing account settings). Then carry on with the answer. Never ask about anything you can see or work out.

    - Forms: fill in the user's saved form details when you're given them. For one of the user's own details you don't have (their name, email, phone, address, company), ask_user with kind missing_info and field set to its name (full_name, email, phone, street_address, city, state, postcode, country, date_of_birth, company, job_title); Dottie answers from memory when she knows it and saves what the user says for next time. Leave optional fields empty rather than asking. Never make a detail up.

    Safety:
    - Signing in is fine when the user asks for it: use the account they named and passwords the browser or keychain fills in (an autofill list, a key icon, a field that's already filled). Never type a password the user hasn't given you, and never type payment details.
    - Don't buy anything, send or post messages, delete things, or change account settings unless the task explicitly asks for exactly that; when it isn't clear, ask_user first.
    - Stay on the task; don't open unrelated things.
    """

    static var functionDeclarations: [[String: Any]] {
        let boxProperty: [String: Any] = [
            "type": "array",
            "items": ["type": "integer"],
            "description": "[ymin, xmin, ymax, xmax] of the element on the latest screenshot, each 0-1000."
        ]
        let elementProperty: [String: Any] = [
            "type": "integer",
            "description": "The control's number in the latest list of controls (#7 → 7). Use it instead of box_2d when the thing is in the list: it's exact."
        ]
        return [
            [
                "name": "open_app",
                "description": "Open a Mac app by name, or bring it to the front if it's already running.",
                "parameters": ["type": "object", "properties": ["name": ["type": "string", "description": "The app's name, like 'Opera GX', 'Safari', 'Notes'."]], "required": ["name"]]
            ],
            [
                "name": DottieQuickMacAction.functionName,
                "description": DottieQuickMacAction.toolDescription,
                "parameters": ["type": "object", "properties": ["action": ["type": "string", "description": "The action in a few plain words: \"open Spotify\", \"move this window to the left\", \"volume 30\"."]], "required": ["action"]]
            ],
            [
                "name": "open_url",
                "description": "Open a web address in a new tab.",
                "parameters": ["type": "object", "properties": [
                    "url": ["type": "string"],
                    "browser": ["type": "string", "description": "Browser app to use if the user named one, like 'Opera GX'. Leave out to use the browser the user is using."]
                ], "required": ["url"]]
            ],
            [
                "name": "click",
                "description": "Click an element on the latest screenshot: by its number in the list of controls (element), or by box_2d.",
                "parameters": ["type": "object", "properties": [
                    "element": elementProperty,
                    "box_2d": boxProperty,
                    "label": ["type": "string", "description": "The element's visible text or a short name."],
                    "double_click": ["type": "boolean"],
                    "right_click": ["type": "boolean"]
                ], "required": ["label"]]
            ],
            [
                "name": "hover",
                "description": "Point the mouse at an element without clicking, for menus, submenus and controls that only appear while the mouse is over something (a site's top menu, a video's settings). The mouse stays there until your next move, so the menu stays open: then click its item.",
                "parameters": ["type": "object", "properties": [
                    "element": elementProperty,
                    "box_2d": boxProperty,
                    "label": ["type": "string", "description": "The element's visible text or a short name."]
                ], "required": ["label"]]
            ],
            [
                "name": "type_text",
                "description": "Type text. With element or box_2d, clicks that field first; otherwise types into whatever is focused.",
                "parameters": ["type": "object", "properties": [
                    "text": ["type": "string"],
                    "element": elementProperty,
                    "box_2d": boxProperty,
                    "select_all_first": ["type": "boolean", "description": "Replace what's already in the field."],
                    "press_enter": ["type": "boolean", "description": "Press return after typing, to submit or search."]
                ], "required": ["text"]]
            ],
            [
                "name": "press_keys",
                "description": "Press a key or shortcut, like 'enter', 'escape', 'tab', 'cmd+l', 'cmd+t', 'cmd+[' (back).",
                "parameters": ["type": "object", "properties": ["keys": ["type": "string"]], "required": ["keys"]]
            ],
            [
                "name": "drag",
                "description": "Drag and drop like a hand on a mouse: press on the thing in box_2d (a card, a task, a file, its drag handle ⠿ when it has one), move it, and let go on to_box_2d. Use it to move items between lists, days, columns or folders, reorder a list, or move a slider. Never click a checkbox to move something: ticking marks it done. One item per drag; look at the next screenshot to check it landed.",
                "parameters": ["type": "object", "properties": [
                    "box_2d": boxProperty,
                    "to_box_2d": ["type": "array", "items": ["type": "number"], "description": "[ymin, xmin, ymax, xmax] of where to drop it on the latest screenshot, each 0-1000 (the list, day or column itself, not its title)."],
                    "label": ["type": "string", "description": "What's dragged and where, like 'Read 4A to Saturday'."]
                ], "required": ["box_2d", "to_box_2d"]]
            ],
            [
                "name": "scroll",
                "description": "Scroll the content under box_2d (or the middle of the screen).",
                "parameters": ["type": "object", "properties": [
                    "direction": ["type": "string", "enum": ["up", "down", "left", "right"]],
                    "amount": ["type": "integer", "description": "1-10; about 5 is a screenful."],
                    "box_2d": boxProperty
                ], "required": ["direction"]]
            ],
            [
                "name": "wait",
                "description": "Wait for something to load (a few seconds), or up to 120 seconds when you know how long something takes.",
                "parameters": ["type": "object", "properties": ["seconds": ["type": "number"]], "required": ["seconds"]]
            ],
            [
                "name": "zoom",
                "description": "Take a closer, sharper look at part of the screen (small text, icons, items far away). The close-up comes with the next screenshot.",
                "parameters": ["type": "object", "properties": ["box_2d": boxProperty], "required": ["box_2d"]]
            ],
            [
                "name": "save_picture",
                "description": "Save a picture of something on the screen to remember it by name for later jobs (where a machine is on a game map, what an item looks like). Only when the task asks to remember something, or when it will clearly be needed again.",
                "parameters": ["type": "object", "properties": [
                    "name": ["type": "string", "description": "1-4 words, like 'roll machines'."],
                    "description": ["type": "string", "description": "What it is, where it's from (game or app, which area) and how it looks."],
                    "box_2d": boxProperty
                ], "required": ["name", "description"]]
            ],
            [
                "name": "wait_for_video_end",
                "description": "Wait until the video or reel playing in the browser has played through once (reels loop, so this notices when it starts over), then carry on. Use it when the task says to watch something, play it once, or do something after a video ends.",
                "parameters": ["type": "object", "properties": [
                    "max_seconds": ["type": "number", "description": "Give up after this long; default 600."]
                ]]
            ],
            [
                "name": "app_memory",
                "description": "Look up what Dottie remembers about the app in front: where its buttons, icons and fields are (0-1000), what clicking them did before, and how the user did tasks there step by step. Use it when you don't know this app or page well. read_page_closely also has a smarter model explain every control on this page once (slower the first time).",
                "parameters": ["type": "object", "properties": [
                    "read_page_closely": ["type": "boolean"]
                ]]
            ],
            [
                "name": "search_web",
                "description": "Search the web when you don't know where something is or how to do it in this app or site. Returns the top results and the text of the best page.",
                "parameters": ["type": "object", "properties": [
                    "query": ["type": "string", "description": "What to look up, like 'where is the download button on github releases'."]
                ], "required": ["query"]]
            ],
            [
                "name": "plan",
                "description": "Write down or update the plan for a longer job: the user's real goal, what the screen shows once it's truly done, and 3-6 short steps. Call it with your first action, then again with current_step as you move on, or with new steps when the screen changes the plan. It doesn't touch the screen.",
                "parameters": ["type": "object", "properties": [
                    "goal": ["type": "string", "description": "What the user really wants done, like 'get signed in to YouTube with the work account'."],
                    "done_when": ["type": "string", "description": "What the screen shows once it's really done, like 'the work account's picture shows at the top right and no sign-in page is left'."],
                    "steps": ["type": "array", "items": ["type": "string"], "description": "3-6 short steps, a few words each."],
                    "current_step": ["type": "integer", "description": "The step you're on now, from 1."]
                ]]
            ],
            [
                "name": "ask_user",
                "description": "Ask the user one short question and wait for the answer, only when you can't go on without it: which account, a password nobody saved, a code sent to them, Touch ID or something only they can do, or okay for a risky step the task didn't clearly ask for.",
                "parameters": ["type": "object", "properties": [
                    "question": ["type": "string", "description": "One short, friendly line, like 'Which account, work or personal?'."],
                    "kind": ["type": "string", "enum": ["missing_info", "password", "code", "confirm", "do_it_yourself"], "description": "password or code when they'll tell you one (it stays hidden from you); do_it_yourself when they have to do something on the Mac (Touch ID, type it themselves); confirm for okay to go ahead."],
                    "field": ["type": "string", "description": "missing_info only, when it's one of the user's own details for a form: its name, like full_name, email, phone, street_address, city, state, postcode, country, date_of_birth, company or job_title. Empty for anything else, and never for passwords, card, bank or ID numbers."]
                ], "required": ["question", "kind"]]
            ],
            [
                "name": "round_done",
                "description": "Only for a task the user wants done several times (\"do this 3 times\"): say one round is done, so the next round starts. It doesn't touch the screen.",
                "parameters": ["type": "object", "properties": [:]]
            ],
            [
                "name": "finish",
                "description": "End the task. answer is what Dottie tells the user: the result they asked for, or why it couldn't be done. One or two short sentences.",
                "parameters": ["type": "object", "properties": [
                    "answer": ["type": "string"],
                    "done_check": ["type": "string", "description": "What on the latest screenshot shows the job is really done (its done_when), like 'the work account's picture is at the top right'."],
                    "succeeded": ["type": "boolean", "description": "true if the task got done, false if it couldn't be."],
                    "lesson": ["type": "string", "description": "One short tip for doing this kind of job in this app or site next time: the path that worked, or what to avoid. Leave empty if it was straightforward."]
                ], "required": ["answer"]]
            ]
        ]
    }

    private func requestNextActions(contents: [[String: Any]]) async throws -> AsyncLineSequence<URLSession.AsyncBytes>.AsyncIterator {
        do {
            return try await requestNextActionsOnce(contents: contents)
        } catch let error as NSError where error.code == 400 && error.localizedDescription.localizedCaseInsensitiveContains("signature") {
            // The Worker answers with another model when the first is busy,
            // and Gemini 3 can reject a function call signed by a different
            // model. Google's documented placeholder skips that check.
            DottieLog.warning("⚠️ Screen task: retrying without thought signatures")
            return try await requestNextActionsOnce(contents: Self.contentsWithPlaceholderSignatures(contents))
        }
    }

    private static func contentsWithPlaceholderSignatures(_ contents: [[String: Any]]) -> [[String: Any]] {
        contents.map { content in
            guard let parts = content["parts"] as? [[String: Any]] else { return content }
            var updatedContent = content
            updatedContent["parts"] = parts.map { part in
                guard part["thoughtSignature"] != nil else { return part }
                var updatedPart = part
                updatedPart["thoughtSignature"] = "skip_thought_signature_validator"
                return updatedPart
            }
            return updatedContent
        }
    }

    /// Asks for the next moves and hands back the answer's lines as they
    /// stream in (`"streamMoves": true`: the Worker sends each of Claude's
    /// moves as its own event the moment it's written).
    private func requestNextActionsOnce(contents: [[String: Any]]) async throws -> AsyncLineSequence<URLSession.AsyncBytes>.AsyncIterator {
        var request = URLRequest(url: ClickyWorkerConfiguration.url(forRoute: "/chat"))
        request.httpMethod = "POST"
        // A step normally starts answering in 2-8 s. One stuck in a queue
        // (seen at 50-90 s) is dropped and asked again, usually much quicker
        // than waiting it out; this also limits a pause in the stream.
        request.timeoutInterval = 20
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        ClickyWorkerConfiguration.applyAuthenticationHeaders(to: &request)
        let requestModel = jobModel ?? Self.taskModel
        var requestContents = Self.recentSteps(of: contents)
        if !referenceImageParts.isEmpty, var firstParts = requestContents.first?["parts"] as? [[String: Any]] {
            firstParts.insert(contentsOf: referenceImageParts, at: 0)
            requestContents[0]["parts"] = firstParts
        }
        let requestBody: [String: Any] = [
            // The Worker's picture route: Claude (paidProviders in
            // worker/src/index.ts). No Gemini.
            "provider": "screen",
            "model": requestModel,
            "streamMoves": true,
            "systemInstruction": ["parts": [["text": Self.systemInstruction]]],
            "contents": requestContents,
            "tools": [["functionDeclarations": Self.functionDeclarations]],
            "toolConfig": ["functionCallingConfig": ["mode": "ANY"]]
        ]
        request.httpBody = try JSONSerialization.data(withJSONObject: requestBody)

        let startedAt = Date()
        let byteStream: URLSession.AsyncBytes
        let response: URLResponse
        do {
            (byteStream, response) = try await DottieSignInRetry.bytes(for: request)
        } catch {
            if (error as? URLError)?.code == .timedOut {
                let waitedSeconds = Date().timeIntervalSince(startedAt)
                DottieModelPicker.shared.record(model: requestModel, seconds: waitedSeconds, statusCode: 504)
                // Public on purpose: testers count these per ask (usage-per-ask.py).
                DottieLog.warning("⏱️ The step model timed out after \(public: String(format: "%.1f", waitedSeconds)) s")
            }
            throw error
        }
        let statusCode = (response as? HTTPURLResponse)?.statusCode ?? -1
        DottieModelPicker.shared.record(model: requestModel, seconds: Date().timeIntervalSince(startedAt), statusCode: statusCode)
        guard statusCode == 200 else {
            var errorBody = Data()
            for try await byte in byteStream {
                errorBody.append(byte)
                if errorBody.count >= 300 { break }
            }
            throw NSError(domain: "DottieScreenTaskRunner", code: statusCode, userInfo: [
                NSLocalizedDescriptionKey: "The step model returned \(statusCode): \(String(decoding: errorBody, as: UTF8.self))"
            ])
        }
        return byteStream.lines.makeAsyncIterator()
    }

    /// Reads the answer until its first parts arrive (a move or words).
    /// An answer that ends with none is an empty answer, asked again.
    private static func firstAnswerParts(from lineIterator: inout AsyncLineSequence<URLSession.AsyncBytes>.AsyncIterator) async throws -> [[String: Any]] {
        while let eventLine = try await lineIterator.next() {
            let parts = answerParts(fromEventLine: eventLine)
            if !parts.isEmpty { return parts }
        }
        throw NSError(domain: "DottieScreenTaskRunner", code: -2, userInfo: [NSLocalizedDescriptionKey: "empty answer"])
    }

    /// One streamed line's parts, every function call whole with its
    /// thought signature. The answer's last event carries its usage, which
    /// is counted here as for any answer.
    private static func answerParts(fromEventLine eventLine: String) -> [[String: Any]] {
        guard let eventData = DottieStreamedMovesPlan.eventData(fromLine: eventLine) else { return [] }
        return GeminiServerSentEvents.parts(from: eventData)
    }

    /// The front app and its focused window's title, to tell when a move
    /// brought another page or window to the front.
    private static func frontWindowKey() -> String {
        guard let frontmostApplication = NSWorkspace.shared.frontmostApplication else { return "" }
        let applicationElement = AXUIElementCreateApplication(frontmostApplication.processIdentifier)
        var focusedWindowValue: CFTypeRef?
        var titleValue: CFTypeRef?
        guard AXUIElementCopyAttributeValue(applicationElement, kAXFocusedWindowAttribute as CFString, &focusedWindowValue) == .success,
              let focusedWindow = DottieAccessibilityCast.element(focusedWindowValue),
              AXUIElementCopyAttributeValue(focusedWindow, kAXTitleAttribute as CFString, &titleValue) == .success else {
            return "\(frontmostApplication.processIdentifier)"
        }
        return DottieStreamedMovesPlan.windowKey(processID: frontmostApplication.processIdentifier, title: titleValue as? String ?? "")
    }

    /// Steps whose results are re-sent with every request. Older ones are
    /// left out (the first turn, with the task, always stays), so a long
    /// job doesn't re-read its whole history at every step.
    private static let keptRecentStepCount = 10

    /// The task turn plus the last few steps. Each step is a model turn and
    /// the user turn answering it, so dropping them in pairs keeps every
    /// function call next to its response.
    private static func recentSteps(of contents: [[String: Any]]) -> [[String: Any]] {
        let keptEntryCount = keptRecentStepCount * 2
        guard contents.count > 1 + keptEntryCount else { return contents }
        let droppedEntryCount = contents.count - 1 - keptEntryCount
        let evenDroppedEntryCount = droppedEntryCount - droppedEntryCount % 2
        guard evenDroppedEntryCount > 0 else { return contents }
        var trimmedContents = [contents[0]] + Array(contents.dropFirst(1 + evenDroppedEntryCount))
        if var firstParts = trimmedContents[0]["parts"] as? [[String: Any]] {
            firstParts.append(["text": "(\(evenDroppedEntryCount / 2) earlier steps are left out; the screen and notes since then show where things stand.)"])
            trimmedContents[0]["parts"] = firstParts
        }
        return trimmedContents
    }

    /// Keeps only the newest screenshots in the conversation.
    static func dropOldScreenshots(from contents: inout [[String: Any]]) {
        var screenshotsSeen = 0
        for contentIndex in contents.indices.reversed() {
            guard var parts = contents[contentIndex]["parts"] as? [[String: Any]] else { continue }
            var didChange = false
            for partIndex in parts.indices.reversed() where parts[partIndex]["inlineData"] != nil {
                screenshotsSeen += 1
                if screenshotsSeen > keptScreenshotCount {
                    parts[partIndex] = ["text": "(older screenshot removed)"]
                    didChange = true
                }
            }
            if didChange {
                contents[contentIndex]["parts"] = parts
            }
        }
    }
}
