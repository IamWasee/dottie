//
//  ScriptCheckTests.swift
//  leanring-buddyTests
//
//  Safe runs of a saved task: what each step brought onto the screen is
//  kept and compared, pop-ups are only closed with a button that puts them
//  off, one step that doesn't fit is got past without losing the rest, and
//  the right person has to be on the screen before a final button. Plus
//  whole journeys through a saved "add a patient" task.
//

import Foundation
import Testing
@testable import Dottie

@MainActor
struct ScriptCheckTests {
    private typealias Plan = DottieScriptCheckPlan
    private typealias Record = DottieScriptRecordCheck
    private typealias Move = DottieJevDriverPlan.Move
    private typealias ScreenText = DottieJevDriverPlan.ScreenText
    private typealias ScreenControl = DottieJevDriverPlan.ScreenControl

    private func controls(_ labels: [String], kind: String = "button") -> [ScreenControl] {
        labels.enumerated().map { ScreenControl(label: $0.element, kind: kind, centerX: 200, centerY: 100 + Double($0.offset) * 50) }
    }

    private func texts(_ labels: [String]) -> [ScreenText] {
        labels.enumerated().map { ScreenText(text: $0.element, centerX: 200, centerY: 100 + Double($0.offset) * 100) }
    }

    private func names(_ labels: [String]) -> DottieScreenNames {
        DottieScreenNames(controls: controls(labels), texts: [])
    }

    private func step(_ kind: DottieAppTaskStep.Kind = .click, _ label: String, look: [String]? = nil, timesSeen: Int = 2) -> DottieAppTaskStep {
        DottieAppTaskStep(kind: kind, label: label, role: "button", centerX: 200, centerY: 100, text: nil, textCameFromRequest: false,
                          pressesReturn: false, pageTitle: "OpenEMR", look: look.map { DottieScriptLook(appeared: $0, timesSeen: timesSeen) })
    }

    private func savedTask(_ steps: [DottieAppTaskStep], request: String = "add a patient") -> DottieAppTask {
        var recording = DottieAppTaskRecording()
        for savedStep in steps {
            recording.note(savedStep, placeKey: "openemr.io", placeName: "openemr.io", bundleIdentifier: "com.google.chrome")
        }
        return DottieAppTaskPlan.taskAfterSuccess(nil, request: request, recording: recording, pathProblem: nil, now: Date())!
    }

    private let menuNames = ["Patient", "Calendar", "Fees", "Reports"]
    private let formNames = ["First Name", "Last Name", "DOB", "Create New Patient"]

    // MARK: What a step brought

    @Test func aLookKeepsOnlyWhatIsNew() {
        let look = Plan.look(before: names(menuNames), after: names(menuNames + formNames), requestText: "add a patient")
        #expect(look?.appeared == formNames)
        #expect(look?.timesSeen == 1)
    }

    @Test func aLookLeavesOutTheRequestsOwnWords() {
        let look = Plan.look(before: names(menuNames), after: names(formNames + ["Jane Doe"]), requestText: "add patient Jane Doe")
        #expect(look?.appeared.contains("Jane Doe") == false)
    }

    @Test func tooLittleNewIsNoLook() {
        #expect(Plan.look(before: names(menuNames), after: names(menuNames + ["Saved"]), requestText: "") == nil)
    }

    @Test func countsAndLongTextsDoNotMakeANameNew() {
        #expect(DottieScreenNames.key(of: "Inbox (3)") == DottieScreenNames.key(of: "Inbox (8)"))
        let longText = String(repeating: "long words ", count: 8)
        #expect(names([longText]).names.isEmpty)
    }

    @Test func aLookIsCapped() {
        let manyNames = ["red", "blue", "green", "grey", "pink"].flatMap { colour in ["box", "row", "tab", "pane"].map { colour + " " + $0 } }
        let look = Plan.look(before: .empty, after: names(manyNames), requestText: "")
        #expect(look?.appeared.count == Plan.maximumNames)
    }

    @Test func twoRunsKeepWhatTheyShare() {
        let earlier = DottieScriptLook(appeared: formNames + ["Jane Doe"], timesSeen: 1)
        let newest = DottieScriptLook(appeared: formNames + ["John Smith"], timesSeen: 1)
        #expect(Plan.merged(earlier: earlier, newest: newest) == DottieScriptLook(appeared: formNames, timesSeen: 2))
    }

    @Test func aRedesignedPageReplacesTheOldLook() {
        let newest = DottieScriptLook(appeared: ["Given name", "Surname", "Birthday"], timesSeen: 1)
        #expect(Plan.merged(earlier: DottieScriptLook(appeared: formNames, timesSeen: 5), newest: newest) == newest)
        #expect(Plan.merged(earlier: nil, newest: newest) == newest)
        #expect(Plan.merged(earlier: newest, newest: nil) == newest)
    }

    // MARK: Right page or not

    @Test func theSamePageIsRight() {
        let look = DottieScriptLook(appeared: formNames, timesSeen: 2)
        #expect(Plan.verdict(expected: look, screenNames: names(formNames + menuNames), nextTargetIsShown: true) == .right)
    }

    @Test func anotherPageIsWrongOnceRunsAgree() {
        let look = DottieScriptLook(appeared: formNames, timesSeen: 2)
        #expect(Plan.verdict(expected: look, screenNames: names(["Sign in", "Password"]), nextTargetIsShown: true) == .wrong)
    }

    @Test func oneRunsLookNeverStopsAStepThatFits() {
        let look = DottieScriptLook(appeared: formNames, timesSeen: 1)
        let otherPage = names(["Sign in", "Password"])
        #expect(Plan.verdict(expected: look, screenNames: otherPage, nextTargetIsShown: true) == .unsure)
        #expect(Plan.verdict(expected: look, screenNames: otherPage, nextTargetIsShown: false) == .wrong)
    }

    @Test func noLookSaysNothing() {
        #expect(Plan.verdict(expected: nil, screenNames: names(menuNames), nextTargetIsShown: false) == .unknown)
    }

    @Test func aMenuIsNotAnotherPage() {
        #expect(!Plan.isAnotherPage(before: names(menuNames), after: names(menuNames + formNames)))
        #expect(Plan.isAnotherPage(before: names(menuNames), after: names(formNames)))
        #expect(!Plan.isAnotherPage(before: .empty, after: names(formNames)))
    }

    // MARK: Pop-ups

    @Test func aPopUpIsPutOff() {
        let move = Plan.popUpButton(controls: controls(["Rate us now", "Not now"]), texts: [], taskSteps: [], alreadyPressed: [])
        #expect(move == .clickControl(label: "Not now", kind: "button", centerX: 200, centerY: 150))
        let textMove = Plan.popUpButton(controls: [], texts: texts(["Maybe later"]), taskSteps: [], alreadyPressed: [])
        #expect(textMove == .click(label: "Maybe later", centerX: 200, centerY: 100))
    }

    @Test(arguments: ["OK", "Allow", "Dismiss", "Close", "Cancel", "Delete", "Skip", "Yes", "Accept all"])
    func buttonsThatDecideSomethingAreLeftAlone(label: String) {
        #expect(Plan.popUpButton(controls: controls([label]), texts: texts([label]), taskSteps: [], alreadyPressed: []) == nil)
    }

    @Test func aPopUpButtonIsNotPressedTwiceOrTakenFromTheTask() {
        #expect(Plan.popUpButton(controls: controls(["Got it"]), texts: [], taskSteps: [], alreadyPressed: ["got it"]) == nil)
        #expect(Plan.popUpButton(controls: controls(["Got it"]), texts: [], taskSteps: [step(.click, "Got it")], alreadyPressed: []) == nil)
    }

    // MARK: Getting past one step

    @Test func theNextStepWaitsForThePageCheck() {
        var replay = DottieAppTaskPathReplay(task: savedTask([step(.click, "Patient", look: formNames), step(.click, "Save")]))
        #expect(!replay.pageIsWrong(on: names(menuNames)))
        replay.advance(leavesPageToCheck: true)
        #expect(replay.pageIsWrong(on: names(["Sign in", "Password"])))
        #expect(!replay.pageIsWrong(on: names(formNames)))
        replay.pageWasChecked()
        #expect(!replay.pageIsWrong(on: names(["Sign in", "Password"])))
    }

    @Test func savedStepsGoOnOnceTheScreenIsWhereTheStepLed() {
        var replay = DottieAppTaskPathReplay(task: savedTask([step(.click, "Patient", look: formNames), step(.click, "Save"), step(.click, "Done")]))
        let menu = names(menuNames)
        let began = replay.beginRepair(namesOnScreen: menu)
        #expect(began)
        let resumedWithoutAMove = replay.resumeIfBack(on: names(formNames), lastMoveWorked: true)
        #expect(!resumedWithoutAMove)
        replay.noteRepairMove(wasTheStep: false)
        let resumedOnTheSamePage = replay.resumeIfBack(on: menu, lastMoveWorked: true)
        #expect(!resumedOnTheSamePage)
        let resumed = replay.resumeIfBack(on: names(formNames), lastMoveWorked: true)
        #expect(resumed)
        #expect(replay.nextStepIndex == 1)
        #expect(!replay.isRepairing)
    }

    @Test func jevDoingTheStepItselfIsEnough() {
        var replay = DottieAppTaskPathReplay(task: savedTask([step(.click, "Patient"), step(.click, "Save")]))
        let began = replay.beginRepair(namesOnScreen: names(menuNames))
        #expect(began)
        replay.noteRepairMove(wasTheStep: true)
        let resumedAfterNothingHappened = replay.resumeIfBack(on: names(menuNames), lastMoveWorked: false)
        #expect(!resumedAfterNothingHappened)
        let resumed = replay.resumeIfBack(on: names(menuNames), lastMoveWorked: true)
        #expect(resumed)
        #expect(replay.nextStepIndex == 1)
    }

    @Test func theNextTargetShowingUpEndsARepair() {
        var replay = DottieAppTaskPathReplay(task: savedTask([step(.click, "Patient"), step(.click, "Create New Patient")]))
        let began = replay.beginRepair(namesOnScreen: names(menuNames))
        #expect(began)
        replay.noteRepairMove(wasTheStep: false)
        let resumed = replay.resumeIfBack(on: names(formNames), lastMoveWorked: true)
        #expect(resumed)
        #expect(replay.currentStep?.label == "Create New Patient")
    }

    @Test func repairsRunOut() {
        var replay = DottieAppTaskPathReplay(task: savedTask([step(.click, "Patient"), step(.click, "Save")]))
        for _ in 0..<DottieAppTaskPathReplay.maximumRepairs {
            let began = replay.beginRepair(namesOnScreen: .empty)
            #expect(began)
        }
        let beganOnceMore = replay.beginRepair(namesOnScreen: .empty)
        #expect(!beganOnceMore)
        for _ in 0..<DottieAppTaskPathReplay.maximumMovesPerRepair { replay.noteRepairMove(wasTheStep: false) }
        #expect(replay.repairIsSpent)
    }

    @Test func aStepThatDidNothingIsNextAgain() {
        var replay = DottieAppTaskPathReplay(task: savedTask([step(.click, "Patient"), step(.click, "Save")]))
        replay.advance(leavesPageToCheck: true)
        #expect(replay.stepJustDone?.label == "Patient")
        replay.stepBack()
        #expect(replay.nextStepIndex == 0)
        #expect(replay.stepJustDone == nil)
        replay.stepBack()
        #expect(replay.nextStepIndex == 0)
    }

    // MARK: Final buttons and people

    @Test(arguments: ["Save", "Create New Patient", "Send message", "Delete", "Submit", "Yes, delete"])
    func finalButtonsAreKnown(label: String) {
        #expect(Record.isFinalButton(label))
    }

    @Test(arguments: ["Patient", "New/Search", "Calendar", "", "Everything you need to know before you save a file"])
    func otherButtonsAreNotFinal(label: String) {
        #expect(!Record.isFinalButton(label))
    }

    @Test func peopleAreReadFromTheRequest() {
        #expect(Record.people(in: "add a new patient Jane Doe, born 02/03/1985") == ["Jane Doe"])
        #expect(Record.people(in: "Open Jane Doe's chart and add a note") == ["Jane Doe"])
        #expect(Record.people(in: "create a contact called bob smith with phone 555") == ["bob smith"])
        #expect(Record.people(in: "Add patient: John O'Neil") == ["John O'Neil"])
    }

    @Test func requestsWithoutAPersonNameNobody() {
        #expect(Record.people(in: "search YouTube for cats").isEmpty)
        #expect(Record.people(in: "open the patient list").isEmpty)
        #expect(Record.people(in: "rename the Total column").isEmpty)
    }

    @Test func aRoundsItemSaysWhoItIs() {
        let request = "add 2 patients: Jane Doe, 02/03/1985; John Smith, 04/05/1990"
        #expect(Record.people(in: request, listItem: "John Smith, 04/05/1990") == ["John Smith"])
        #expect(Record.people(in: "add 2 deals: Harbor Street, 400k; Elm Road, 300k", listItem: "Harbor Street, 400k").isEmpty)
    }

    @Test func aNameIsShownInOneTextOrTwoBoxes() {
        #expect(Record.isShown("Jane Doe", texts: texts(["Doe, Jane (1234)"])))
        let boxes = [ScreenText(text: "Jane", centerX: 100, centerY: 200), ScreenText(text: "Doe", centerX: 400, centerY: 230)]
        #expect(Record.isShown("Jane Doe", texts: boxes))
        #expect(!Record.isShown("Jane Doe", texts: texts(["Jane Miller", "Bill", "John Doe"])))
    }

    @Test func datesReadTheSameHoweverTheyAreWritten() {
        let expectedDate = Record.DateKey(yearInCentury: 85, dayAndMonth: [2, 3])
        for writtenDate in ["02/03/1985", "1985-02-03", "2/3/85", "Feb 3, 1985", "3 February 1985", "3.2.1985"] {
            #expect(Record.dates(in: writtenDate) == [expectedDate], "\(writtenDate)")
        }
        #expect(Record.dates(in: "no date, 12 beds").isEmpty)
    }

    private func pressCheck(_ request: String, button: String = "Save", texts screenTexts: [ScreenText], typed: [String] = [],
                            moves: [String] = [], coming: [String] = []) -> Record.PressCheck {
        Record.pressCheck(.click(label: button, centerX: 500, centerY: 900), people: Record.people(in: request), requestText: request,
                          texts: screenTexts, typedOnThisPage: typed, movesSoFar: moves, comingTexts: coming)
    }

    private let saveClick = Record.PressCheck.goAhead(.click(label: "Save", centerX: 500, centerY: 900))

    @Test func savingOnTheRightPageGoesAhead() {
        #expect(pressCheck("add a note to Jane Doe's chart", texts: texts(["Jane Doe", "Notes"])) == saveClick)
        #expect(pressCheck("add patient Jane Doe", texts: texts(["First Name"]), typed: ["Jane", "Doe"]) == saveClick)
        #expect(pressCheck("save the file", texts: texts(["John Smith"])) == saveClick)
    }

    @Test func savingOnSomeoneElsesPageAsksFirst() {
        guard case .askFirst(let question, let person) = pressCheck("add a note to Jane Doe's chart", texts: texts(["John Smith", "Notes"])) else {
            Issue.record("it should ask")
            return
        }
        #expect(person == "Jane Doe")
        #expect(question.contains("Jane Doe") && question.contains("Save"))
    }

    @Test func anotherBirthDateAsksFirst() {
        let request = "add a note to Jane Doe's chart, dob 02/03/1985"
        #expect(pressCheck(request, texts: texts(["Jane Doe", "DOB: 1985-02-03"])) == saveClick)
        guard case .askFirst(let question, _) = pressCheck(request, texts: texts(["Jane Doe", "DOB: 1990-07-09"])) else {
            Issue.record("it should ask")
            return
        }
        #expect(question.contains("birth date"))
    }

    @Test func aButtonBeforeTheNameIsTypedGoesAhead() {
        let createClick = Record.PressCheck.goAhead(.click(label: "Create", centerX: 500, centerY: 900))
        #expect(pressCheck("add patient Jane Doe", button: "Create", texts: texts(["Patients"]), coming: ["First Name", "Jane"]) == createClick)
    }

    @Test func theRowWithTheRequestsBirthDateIsPicked() {
        let request = "open patient Jane Doe, born 02/03/1985"
        let rows = [
            ScreenText(text: "Jane Doe", centerX: 100, centerY: 300), ScreenText(text: "07/09/1990", centerX: 400, centerY: 302),
            ScreenText(text: "Jane Doe", centerX: 100, centerY: 350), ScreenText(text: "02/03/1985", centerX: 400, centerY: 352)
        ]
        let rowClick = Move.click(label: "Jane Doe", centerX: 100, centerY: 300)
        let check = Record.pressCheck(rowClick, people: ["Jane Doe"], requestText: request, texts: rows,
                                      typedOnThisPage: [], movesSoFar: [], comingTexts: [])
        #expect(check == .goAhead(.click(label: "Jane Doe", centerX: 100, centerY: 350)))
    }

    @Test func rowsThatCannotBeToldApartAreAskedAbout() {
        let rows = [ScreenText(text: "Jane Doe", centerX: 100, centerY: 300), ScreenText(text: "Jane Doe", centerX: 100, centerY: 350)]
        #expect(Record.rowChoice(forLabel: "Jane Doe", people: ["Jane Doe"], requestText: "open patient Jane Doe", texts: rows) == .unclear(rowCount: 2))
        // A heading beside one row isn't a second row.
        let headingAndRow = [ScreenText(text: "Jane Doe", centerX: 700, centerY: 80), ScreenText(text: "Jane Doe", centerX: 100, centerY: 350)]
        #expect(Record.rowChoice(forLabel: "Jane Doe", people: ["Jane Doe"], requestText: "open patient Jane Doe", texts: headingAndRow) == .asItIs)
        #expect(Record.rowChoice(forLabel: "Save", people: ["Jane Doe"], requestText: "", texts: rows) == .asItIs)
    }

    @Test func onlyAClearYesPresses() {
        #expect(Record.saysYes("yes go ahead"))
        #expect(Record.saysYes("ok"))
        #expect(!Record.saysYes("no, don't press it"))
        #expect(!Record.saysYes("that's not right"))
        #expect(!Record.saysYes("Jane is on the other tab"))
    }

    // MARK: A saved click on a person

    @Test func aSavedClickOnAPersonGoesToTheNewOne() {
        let savedClick = step(.click, "Jane Doe")
        #expect(DottieAppTaskPlan.labelToFind(for: savedClick, recordedForRequest: "open Jane Doe's chart", newRequest: "open John Smith's chart") == "John Smith")
        #expect(DottieAppTaskPlan.labelToFind(for: savedClick, recordedForRequest: "open patient Jane Doe", newRequest: "show me the chart of John Smith please").isEmpty)
        #expect(DottieAppTaskPlan.labelToFind(for: step(.click, "Patient"), recordedForRequest: "add a patient today", newRequest: "register someone new") == "Patient")
    }

    // MARK: Keeping it

    @Test func looksAreSavedAndOldTasksStillLoad() throws {
        let savedStep = step(.click, "Patient", look: formNames)
        let savedData = try JSONEncoder().encode(savedStep)
        #expect(try JSONDecoder().decode(DottieAppTaskStep.self, from: savedData) == savedStep)
        var fields = try #require(JSONSerialization.jsonObject(with: savedData) as? [String: Any])
        fields["look"] = nil
        let oldStep = try JSONDecoder().decode(DottieAppTaskStep.self, from: JSONSerialization.data(withJSONObject: fields))
        #expect(oldStep.look == nil)
        #expect(oldStep.label == "Patient")
    }

    // MARK: Journeys

    @Test func journeyAMovedMenuIsRepairedAndTheRestRunsFromMemory() {
        var replay = DottieAppTaskPathReplay(task: savedTask([
            step(.click, "Patient", look: ["New/Search", "Summary", "Visits"]),
            step(.click, "New/Search", look: formNames),
            step(.click, "Create New Patient")
        ]))
        replay.advance(leavesPageToCheck: true)
        #expect(!replay.pageIsWrong(on: names(["New/Search", "Summary", "Visits"] + menuNames)))
        replay.pageWasChecked()
        // "New/Search" is gone; Jev gets to the form another way.
        let began = replay.beginRepair(namesOnScreen: names(menuNames))
        #expect(began)
        replay.noteRepairMove(wasTheStep: false)
        let resumed = replay.resumeIfBack(on: names(formNames + menuNames), lastMoveWorked: true)
        #expect(resumed)
        #expect(replay.currentStep?.label == "Create New Patient")
        #expect(replay.repairsLeft == DottieAppTaskPathReplay.maximumRepairs - 1)
    }
}
