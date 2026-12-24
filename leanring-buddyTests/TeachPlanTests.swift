//
//  TeachPlanTests.swift
//  leanring-buddyTests
//
//  Teaching Dottie by pointing while talking (25 Dec): when each word was
//  said, what the pointer rested on, which "this" means which thing,
//  private details kept off the model's page, the questions a lesson ends
//  with, lessons waiting to be checked, taught steps that doing the task
//  never overwrites, and whole journeys from a spoken lesson to a task.
//

import Foundation
import Testing
@testable import Dottie

@MainActor
struct TeachPlanTests {
    private typealias Plan = DottieTeachPlan

    /// Words said a third of a second apart.
    private func words(_ sentence: String, from startSeconds: Double = 10) -> [DottieSpokenWord] {
        sentence.split(separator: " ").enumerated().map { wordNumber, word in
            DottieSpokenWord(text: String(word), seconds: startSeconds + Double(wordNumber) * 0.33)
        }
    }

    private func spot(_ label: String, role: String = "text field", from startSeconds: Double, to endSeconds: Double) -> DottiePointedSpot {
        DottiePointedSpot(label: label, role: role, pageTitle: "New patient", placeKey: "openemr.io", placeName: "openemr.io",
                          startSeconds: startSeconds, endSeconds: endSeconds)
    }

    private func action(_ kind: DottieWatchedAction.Kind, _ label: String, role: String? = "button", text: String? = nil,
                        field: String? = nil, seconds: Double) -> DottieWatchedAction {
        DottieWatchedAction(kind: kind, label: label, role: role, centerX: 500, centerY: 300, text: text, fieldLabel: field,
                            pageTitle: "New patient", placeKey: "openemr.io", placeName: "openemr.io", secondsIntoWatch: seconds)
    }

    // MARK: When each word was said

    @Test func wordsThatShowUpTogetherAreSpreadBackInTime() {
        var clock = DottieSpokenWordClock()
        clock.note(partialText: "this box is", at: 10)
        let heardWords = clock.words
        #expect(heardWords.map(\.text) == ["this", "box", "is"])
        #expect(abs(heardWords[2].seconds - 9.6) < 0.001)
        #expect(abs(heardWords[0].seconds - 9.1) < 0.001)
    }

    @Test func aCorrectedWordKeepsTheTimeItWasSaid() {
        var clock = DottieSpokenWordClock()
        clock.note(partialText: "this socks", at: 10)
        clock.note(partialText: "this box is for", at: 11)
        let heardWords = clock.words
        #expect(heardWords.map(\.text) == ["this", "box", "is", "for"])
        #expect(abs(heardWords[1].seconds - 9.6) < 0.001)
        #expect(heardWords[2].seconds > heardWords[1].seconds)
    }

    @Test func aFinishedSentenceLeavesTheClockEmpty() {
        var clock = DottieSpokenWordClock()
        clock.note(partialText: "click here", at: 5)
        let finishedWords = clock.finish()
        #expect(finishedWords.count == 2)
        #expect(clock.words.isEmpty)
    }

    @Test func timesNeverGoBackOrBelowZero() {
        var clock = DottieSpokenWordClock()
        clock.note(partialText: "one two three four", at: 0.2)
        clock.note(partialText: "one two three four five six seven", at: 0.4)
        let times = clock.words.map(\.seconds)
        #expect(times.allSatisfy { $0 >= 0 })
        #expect(times == times.sorted())
    }

    // MARK: Where the pointer rested

    @Test func aRestIsReadOnceAndLastsUntilThePointerLeaves() {
        var log = DottiePointedSpotLog()
        let firstSampleReads = log.note(pointX: 100, pointY: 100, at: 1)
        let restReads = log.note(pointX: 103, pointY: 101, at: 1.3)
        #expect(!firstSampleReads)
        #expect(restReads)
        #expect(log.currentRestStart == 1)
        log.add(spot("First Name", from: 1, to: 1.3))
        let staysPut = log.note(pointX: 98, pointY: 104, at: 1.6)
        #expect(!staysPut)
        #expect(log.spots[0].endSeconds == 1.6)
        let movedAway = log.note(pointX: 400, pointY: 400, at: 1.9)
        #expect(!movedAway)
        #expect(log.spots[0].endSeconds == 1.6)
    }

    // MARK: "This" and "here"

    @Test func thisMeansWhatThePointerWasOn() throws {
        let remark = try #require(Plan.remark(
            words: words("this box is for the insurance number"),
            spots: [spot("First Name", from: 2, to: 6), spot("Policy No.", from: 9, to: 13)], actions: []
        ))
        #expect(remark.text == "this [pointing at the text field \u{201C}Policy No.\u{201D}] box is for the insurance number")
        #expect(remark.spots.map(\.label) == ["Policy No."])
        #expect(remark.question == nil)
    }

    @Test func twoThingsInOneSentenceAreToldApart() throws {
        let sentence = words("this is the first name and then this is the last name")
        let secondThis = sentence[7].seconds
        let remark = try #require(Plan.remark(
            words: sentence,
            spots: [spot("First Name", from: 9, to: secondThis - 1), spot("Last Name", from: secondThis - 0.4, to: secondThis + 2)], actions: []
        ))
        #expect(remark.spots.map(\.label) == ["First Name", "Last Name"])
    }

    @Test func aClickRightAfterTheWordIsWhatWasMeant() throws {
        let remark = try #require(Plan.remark(words: words("then click here"), spots: [], actions: [action(.click, "Save", seconds: 11.8)]))
        #expect(remark.text.contains("here [pointing at the button \u{201C}Save\u{201D}]"))
    }

    @Test func anUnlinkedThisBecomesAQuestion() throws {
        let remark = try #require(Plan.remark(words: words("this button sends it to the lab"), spots: [], actions: []))
        #expect(remark.spots.isEmpty)
        #expect(remark.question?.contains("What were you pointing at?") == true)
        let casualRemark = try #require(Plan.remark(words: words("this is really easy"), spots: [], actions: []))
        #expect(casualRemark.question == nil)
    }

    @Test func wordsThatPointAtNothingAreLeftAlone() {
        for sentence in ["this is how I do it", "do it this way", "this week we add patients", "make sure that it saved", "there is a list"] {
            let sentenceWords = sentence.split(separator: " ").map(String.init)
            let pointsSomewhere = sentenceWords.indices.contains { Plan.isPointing(at: $0, in: sentenceWords) }
            #expect(!pointsSomewhere, "\(sentence)")
        }
        #expect(Plan.isPointing(at: 1, in: ["press", "that"]))
        #expect(Plan.isPointing(at: 1, in: ["use", "that", "menu"]))
    }

    @Test func aThingWithNoNameIsStillSaid() throws {
        let remark = try #require(Plan.remark(words: words("click this icon"), spots: [spot("", role: "image", from: 9, to: 12)], actions: []))
        #expect(remark.text.contains("[pointing at an unnamed image]"))
    }

    // MARK: Private details

    @Test func spokenPrivateDetailsNeverReachTheModel() {
        #expect(!Plan.withoutPrivateDetails("her number is 555 123 4567 okay").contains("4567"))
        #expect(!Plan.withoutPrivateDetails("born March 4th, 1985 in Dhaka").contains("1985"))
        #expect(Plan.withoutPrivateDetails("the password is blue elephant") == "the password is (not kept)")
        #expect(Plan.withoutPrivateDetails("add 3 patients in room 12") == "add 3 patients in room 12")
    }

    // MARK: Ending a lesson

    @Test func onlyAWholeSentenceEndsTheLesson() {
        for ending in ["Done teaching.", "Okay, that's it.", "I'm done", "I\u{2019}m done, Dottie", "All done!"] {
            #expect(Plan.endsTheLesson(ending), "\(ending)")
        }
        for lessonSentence in ["that's the end date", "when it's done click save", "press done", "say done teaching when you're finished", ""] {
            #expect(!Plan.endsTheLesson(lessonSentence), "\(lessonSentence)")
        }
    }

    // MARK: Remarks beside the actions

    @Test func remarksGoWhereTheyWereSaid() {
        let remark = Plan.Remark(text: "this is the menu", seconds: 5, spots: [], question: nil)
        let merged = Plan.actions([action(.click, "Patient", seconds: 2), action(.click, "Save", seconds: 9)], adding: [remark])
        #expect(merged.map(\.kind) == [.click, .narration, .click])
        #expect(merged[1].placeKey == "openemr.io")
        #expect(merged[1].line(sendsTypedText: true).contains("this is the menu"))
    }

    @Test func pointingAtSomethingTalkedAboutIsNotAStepUnlessItIsAMenu() {
        let remark = Plan.Remark(text: "this is the policy number", seconds: 5,
                                 spots: [spot("Policy No.", from: 4, to: 6), spot("Patient", from: 6, to: 7)], question: nil)
        let merged = Plan.actions([action(.hover, "Policy No.", role: "text field", seconds: 6), action(.hover, "Patient", role: "menu item", seconds: 7)],
                                  adding: [remark])
        #expect(merged.filter { $0.kind == .hover }.map(\.label) == ["Patient"])
    }

    @Test func aRemarkBeforeAnyClickStillFits() {
        let remark = Plan.Remark(text: "hello", seconds: 1, spots: [], question: nil)
        #expect(Plan.actions([], adding: [remark]).count == 1)
        #expect(Plan.actions([], adding: []).isEmpty)
    }

    // MARK: Questions and lessons

    @Test func atMostThreeQuestionsAndNoneTwice() {
        let remarks = [Plan.Remark(text: "", seconds: 0, spots: [], question: "Which box?"), Plan.Remark(text: "", seconds: 1, spots: [], question: nil)]
        let questions = Plan.questions(remarks: remarks, fromModel: ["which box?", "What if it's empty?", "", "Which menu?", "Which day?"])
        #expect(questions == ["Which box?", "What if it's empty?", "Which menu?"])
    }

    @Test func theModelsQuestionsAreRead() throws {
        let olderReply: [String: Any] = ["name": "Add a patient", "app": "OpenEMR", "summary": "s", "method": ["m"]]
        var reply = olderReply
        reply["questions"] = ["Which provider?"]
        let understanding = try #require(DottieWatchPlan.understanding(from: reply))
        #expect(understanding.questions == ["Which provider?"])
        let olderUnderstanding = try #require(DottieWatchPlan.understanding(from: olderReply))
        #expect(olderUnderstanding.questions.isEmpty)
    }

    private func lesson(_ name: String, questions: [String] = []) -> DottieLesson {
        DottieLesson(taughtAt: Date(timeIntervalSince1970: 0), name: name, appName: "OpenEMR", places: ["openemr.io"], summary: "You showed me \(name).",
                     taskNames: [name], questions: questions.map { DottieLesson.Question(text: $0) }, testRequest: "add a patient named Jane Doe")
    }

    @Test func teachingAgainReplacesTheOldLessonAndOnlyTheNewestStay() {
        let taughtTwice = DottieLessonPlan.lessons([lesson("Add a patient"), lesson("Book a visit")], adding: lesson("add a patient", questions: ["Why?"]))
        #expect(taughtTwice.count == 2)
        #expect(taughtTwice.last?.questions.count == 1)
        var manyLessons: [DottieLesson] = []
        for lessonNumber in 0..<20 { manyLessons = DottieLessonPlan.lessons(manyLessons, adding: lesson("Lesson \(lessonNumber)")) }
        #expect(manyLessons.count == DottieLessonPlan.maximumLessons)
        #expect(manyLessons.last?.name == "Lesson 19")
    }

    @Test func theRecapAsksItsQuestion() {
        #expect(DottieLessonPlan.recap(lesson("Add a patient", questions: ["Which provider?"])).contains("One question: Which provider?"))
        #expect(DottieLessonPlan.recap(lesson("Add a patient", questions: ["A?", "B?"])).contains("I have 2 questions."))
        #expect(!DottieLessonPlan.recap(lesson("Add a patient")).contains("question"))
    }

    @Test func aLessonIsReadBackTheWayItWasSaved() throws {
        let savedLesson = lesson("Add a patient", questions: ["Which provider?"])
        let savedData = try JSONEncoder().encode([savedLesson])
        #expect(try JSONDecoder().decode([DottieLesson].self, from: savedData) == [savedLesson])
    }

    // MARK: What was taught stays

    private func step(_ label: String, look: [String]? = nil) -> DottieAppTaskStep {
        DottieAppTaskStep(kind: .click, label: label, role: "button", centerX: 200, centerY: 100, text: nil, textCameFromRequest: false,
                          pressesReturn: false, pageTitle: "OpenEMR", look: look.map { DottieScriptLook(appeared: $0, timesSeen: 1) })
    }

    private func recording(_ steps: [DottieAppTaskStep]) -> DottieAppTaskRecording {
        var recording = DottieAppTaskRecording()
        for recordedStep in steps {
            recording.note(recordedStep, placeKey: "openemr.io", placeName: "openemr.io", bundleIdentifier: "com.google.chrome")
        }
        return recording
    }

    private func taughtTask(_ labels: [String]) throws -> DottieAppTask {
        var task = try #require(DottieAppTaskPlan.taskAfterSuccess(nil, request: "add a patient", recording: recording(labels.map { step($0) }),
                                                                   pathProblem: nil, now: Date()))
        task.isNamed = true
        task.name = "Add a patient"
        task.learnedByWatching = true
        task.timesRun = 0
        task.timesSucceeded = 0
        return DottieAppTaskPlan.taughtByUser(task)
    }

    private func problem(atStep stepNumber: Int) -> DottieAppTaskProblem {
        DottieAppTaskProblem(stepNumber: stepNumber, expected: "click New", whatHappened: "it wasn't on screen", fix: nil, seenAt: Date())
    }

    @Test func aRunThatWorkedOnlyAddsWhatEachStepLedTo() throws {
        let task = try taughtTask(["Patient", "New", "Save"])
        #expect(task.isUntriedLesson)
        let afterRun = try #require(DottieAppTaskPlan.taskAfterSuccess(
            task, request: "add a patient named Bob", recording: recording([step("Patient", look: ["New"]), step("Something else"), step("Save", look: ["Saved"])]),
            pathProblem: nil, now: Date()
        ))
        #expect(afterRun.steps.map(\.label) == ["Patient", "New", "Save"])
        #expect(afterRun.steps[0].look?.appeared == ["New"])
        #expect(afterRun.steps[2].look?.appeared == ["Saved"])
        #expect(afterRun.taughtSteps == task.taughtSteps)
        #expect(!afterRun.isUntriedLesson)
    }

    @Test func aRepairedRunIsUsedUntilItFailsThenTheLessonComesBack() throws {
        let task = try taughtTask(["Patient", "New", "Save"])
        let repaired = try #require(DottieAppTaskPlan.taskAfterSuccess(
            task, request: "add a patient", recording: recording([step("Patient"), step("New/Search"), step("Save")]), pathProblem: problem(atStep: 2), now: Date()
        ))
        #expect(repaired.steps.map(\.label) == ["Patient", "New/Search", "Save"])
        #expect(repaired.taughtSteps?.map(\.label) == ["Patient", "New", "Save"])
        let afterFailure = DottieAppTaskPlan.taskAfterFailure(repaired, request: "add a patient", problem: problem(atStep: 2), now: Date())
        #expect(afterFailure.steps.map(\.label) == ["Patient", "New", "Save"])
    }

    @Test func aRunThatRecordedAlmostNothingNeverReplacesTheLesson() throws {
        let task = try taughtTask(["Patient", "New", "First Name", "Save"])
        let afterRun = try #require(DottieAppTaskPlan.taskAfterSuccess(
            task, request: "add a patient", recording: recording([step("Save")]), pathProblem: problem(atStep: 1), now: Date()
        ))
        #expect(afterRun.steps.count == 4)
        #expect(afterRun.problems.count == 1)
    }

    @Test func aNewLessonWinsAndHasToWorkOnceAgain() throws {
        var workingTask = try taughtTask(["Patient", "New", "Save"])
        workingTask.timesRun = 5
        workingTask.timesSucceeded = 5
        let merged = DottieWatchPlan.tasksAfterWatching([workingTask], adding: [try taughtTask(["Patient", "Quick add", "Save"])])
        #expect(merged.count == 1)
        #expect(merged[0].steps.map(\.label) == ["Patient", "Quick add", "Save"])
        #expect(merged[0].isUntriedLesson)
    }

    @Test func aLessonIsTriedThreeTimesBeforeItIsGivenUp() throws {
        var task = try taughtTask(["Patient", "Save"])
        #expect(DottieAppTaskPlan.isWorthReplaying(task))
        task.timesRun = 2
        #expect(DottieAppTaskPlan.isWorthReplaying(task))
        task.timesRun = 3
        #expect(!DottieAppTaskPlan.isWorthReplaying(task))
    }

    @Test func tasksSavedBeforeLessonsStillOpen() throws {
        var olderTask = try taughtTask(["Patient"])
        olderTask.taughtSteps = nil
        olderTask.taughtFor = nil
        let reopenedTask = try JSONDecoder().decode(DottieAppTask.self, from: JSONEncoder().encode(olderTask))
        #expect(reopenedTask.taughtSteps == nil)
        #expect(!reopenedTask.isUntriedLesson)
    }

    @Test func theFirstTryAsksOnlyBeforeAFinalButton() {
        let question = DottieScriptRecordCheck.questionBeforeFirstTry(taskName: "Add a patient", buttonLabel: "Create New Patient")
        #expect(question?.contains("Create New Patient") == true)
        #expect(DottieScriptRecordCheck.questionBeforeFirstTry(taskName: "Add a patient", buttonLabel: "First Name") == nil)
    }

    // MARK: A whole lesson

    /// The user points at two boxes while talking, saves, and says they're
    /// done; what the model answers becomes a taught task and a lesson.
    @Test func aSpokenLessonBecomesATaskToTry() throws {
        var clock = DottieSpokenWordClock()
        clock.note(partialText: "this box is the first name", at: 6)
        let firstSentence = clock.finish()
        let firstRemark = try #require(Plan.remark(words: firstSentence, spots: [spot("First Name", from: 3, to: 7)], actions: []))
        clock.note(partialText: "then this button makes the record", at: 16)
        let secondSentence = clock.finish()
        let secondRemark = try #require(Plan.remark(words: secondSentence, spots: [spot("First Name", from: 3, to: 7)], actions: []))
        let watchedActions = [
            action(.click, "First Name", role: "text field", seconds: 7.5),
            action(.typed, "First Name", role: nil, text: "Jane", field: "First Name", seconds: 9),
            action(.click, "Create New Patient", seconds: 20)
        ]
        let lessonActions = Plan.actions(watchedActions, adding: [firstRemark, secondRemark])
        #expect(lessonActions.map(\.kind) == [.narration, .click, .typed, .narration, .click])

        let understanding = DottieWatchPlan.Understanding(
            name: "Add a patient", app: "OpenEMR", summary: "You showed me how to add a patient.", goal: "", method: ["Fill in the name"],
            interfaceNotes: [], worksFor: "", pages: [],
            tasks: [DottieWatchPlan.WatchedTask(name: "Add a patient", purpose: "", doneWhen: "the chart opens",
                                                exampleRequest: "add a patient named Jane", actionNumbers: [1, 2, 3, 4, 5])]
        )
        let taughtTasks = DottieWatchPlan.appTasks(from: understanding, actions: lessonActions, now: Date()).map(DottieAppTaskPlan.taughtByUser)
        let task = try #require(taughtTasks.first)
        #expect(task.isUntriedLesson)
        #expect(task.steps.last?.label == "Create New Patient")
        #expect(DottieAppTaskPlan.isWorthReplaying(task))
        #expect(Plan.questions(remarks: [firstRemark, secondRemark], fromModel: understanding.questions).count == 1)
    }
}
