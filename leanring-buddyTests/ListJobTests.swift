//
//  ListJobTests.swift
//  leanring-buddyTests
//
//  A screen job keeping its place in a list, with the exact asks from
//  Wasee's DealDesk test (23 Dec): finding the list, guessed steps that are
//  never cut off halfway, carrying on with the right item after them, boxes
//  filled per round, and a finish that says "1 of 4 saved" sent back.
//

import Foundation
import Testing
@testable import Dottie

struct ListJobTests {
    private typealias Plan = DottieListJobPlan
    private typealias Step = DottieListJobPlan.GuessedStep

    private let fourDealsRequest = #"In the DealDesk window on screen, add each of these 4 deals using the "Add deal record" form and click "Save deal" after each one, then confirm the counter reads "4 of 4 saved". Deals: (1) Address 12 Alder Lane, Buyer Nina Brooks, Price $412,000, Closing Jan 14. (2) Address 88 Harbor St, Buyer Omar Reyes, Price $655,000, Closing Jan 16. (3) Address 5 Quarry Rd, Buyer Tess Lindqvist, Price $298,500, Closing Jan 21. (4) Address 301 Mill Ave, Buyer Jon Park, Price $527,000, Closing Jan 23. Work only in the current DealDesk window and don't open new pages. Report back when all 4 are saved."#
    private let remainingDealsRequest = #"In the DealDesk window on screen, the table shows deal 1 (12 Alder Lane) as saved already, and deals 2-4 as "To enter" but unsaved. The counter reads "0 of 4 saved" in this view, so first confirm the counter and the table. Then add each remaining deal using the "Add deal record" form: fill Address, Buyer, Price, Closing, then click "Save deal", one at a time, in this order: (2) Address "88 Harbor St", Buyer "Omar Reyes", Price "655000", Closing "Jan 16"; (3) Address "5 Quarry Rd", Buyer "Tess Lindqvist", Price "298500", Closing "Jan 21"; (4) Address "301 Mill Ave", Buyer "Jon Park", Price "527000", Closing "Jan 23". After each save, check the form is cleared. Finally confirm the counter reads "4 of 4 saved". Do not open any new pages. Report back the final counter and which deals are saved."#
    private let twoNamedDealsRequest = #"In the DealDesk window on screen, enter both deals in the table using the "Add deal record" form. One at a time: fill Address, Buyer, Price and Closing, click "Save deal", then do the next one. Deal 1: Address "47 Cedar Court", Buyer "Maya Torres", Price "489000", Closing "Jan 9". Deal 2: Address "9 Birch Lane", Buyer "Leo Hart", Price "362000", Closing "Jan 12". Stop when the counter reads "2 of 2 saved" and report back."#

    private let remainingDeals = [
        ["88 Harbor St", "Omar Reyes", "655000", "Jan 16"],
        ["5 Quarry Rd", "Tess Lindqvist", "298500", "Jan 21"],
        ["301 Mill Ave", "Jon Park", "527000", "Jan 23"]
    ]

    private func typing(_ text: String) -> Step { Step(kind: .type(text), summary: "type \"\(text)\"") }
    private func click(_ label: String) -> Step { Step(kind: .click(label), summary: "click \"\(label)\"") }
    private let wait = Step(kind: .wait, summary: "wait")

    /// The ten steps the guess took per deal: four boxes, save and a wait.
    private func steps(for deals: [[String]]) -> [Step] {
        var allSteps: [Step] = []
        for deal in deals {
            for (boxName, value) in zip(["Address", "Buyer", "Price", "Closing"], deal) {
                allSteps.append(click(boxName))
                allSteps.append(typing(value))
            }
            allSteps.append(click("Save deal"))
            allSteps.append(wait)
        }
        return allSteps
    }

    private func items(in request: String) -> [String] {
        DottieRoundReplayPlan.roundItems(in: request, totalRounds: DottieJobMemory.roundCount(in: request))?.items ?? []
    }

    // MARK: Finding the list

    @Test func theDealAsksAreOneRoundPerDeal() {
        #expect(DottieJobMemory.roundCount(in: fourDealsRequest) == 4)
        #expect(DottieJobMemory.roundCount(in: remainingDealsRequest) == 3)
        #expect(DottieJobMemory.roundCount(in: twoNamedDealsRequest) == 2)
    }

    @Test func eachItemHasOnlyItsOwnDetails() {
        #expect(items(in: fourDealsRequest) == [
            "Address 12 Alder Lane, Buyer Nina Brooks, Price $412,000, Closing Jan 14",
            "Address 88 Harbor St, Buyer Omar Reyes, Price $655,000, Closing Jan 16",
            "Address 5 Quarry Rd, Buyer Tess Lindqvist, Price $298,500, Closing Jan 21",
            "Address 301 Mill Ave, Buyer Jon Park, Price $527,000, Closing Jan 23"
        ])
        #expect(items(in: remainingDealsRequest).last == #"Address "301 Mill Ave", Buyer "Jon Park", Price "527000", Closing "Jan 23""#)
        #expect(items(in: twoNamedDealsRequest).last == #"Address "9 Birch Lane", Buyer "Leo Hart", Price "362000", Closing "Jan 12""#)
    }

    @Test func otherNumbersArentLists() {
        #expect(Plan.markers(in: "step 1: open the form step 2: fill it in").isEmpty)
        #expect(Plan.markers(in: "Deal 1: Jane Doe").isEmpty)
        #expect(Plan.markers(in: "step (2) only").isEmpty)
        #expect(Plan.markers(in: "use (3) and then (7) here").isEmpty)
        #expect(Plan.markers(in: "").isEmpty)
    }

    @Test func aShortWordBeforeADotDoesntEndTheLastItem() {
        #expect(Plan.lastItemWithoutTrailingText("Jane, St. Louis", firstItem: "Bob, Boston") == "Jane, St. Louis")
        #expect(Plan.lastItemWithoutTrailingText("John Smith. Then tell me", firstItem: "Jane Doe") == "John Smith")
        #expect(Plan.lastItemWithoutTrailingText("John Smith", firstItem: "Jane Doe, 1990") == "John Smith")
    }

    // MARK: Guessed plans

    @Test func aListGetsRoomForEveryItem() {
        #expect(Plan.guessedStepLimit(rounds: 1) == 25)
        #expect(Plan.guessedStepLimit(rounds: 0) == 25)
        // The 30 steps of the job that was cut off at 25.
        #expect(Plan.guessedStepLimit(rounds: 3) >= steps(for: remainingDeals).count)
        #expect(Plan.guessedStepLimit(rounds: 1_000) == Plan.maximumGuessedSteps)
    }

    @Test func threeDealsEnteredLeavesOnlyChecking() {
        let progress = Plan.progress(after: steps(for: remainingDeals), didWholePlan: true, items: items(in: remainingDealsRequest))
        #expect(progress.isEverythingDone)
        let memory = DottieJobMemory.afterGuess(taskText: remainingDealsRequest, steps: steps(for: remainingDeals), didWholePlan: true)
        #expect(!memory.isRepeatedJob)
        #expect(memory.totalMovesNoted == 30)
    }

    @Test func stoppingHalfwayThroughTheThirdDealCarriesOnThere() {
        // Exactly the 25 steps from the log, ending on "click Price".
        let doneSteps = Array(steps(for: remainingDeals).prefix(25))
        let memory = DottieJobMemory.afterGuess(taskText: remainingDealsRequest, steps: doneSteps, didWholePlan: false)
        #expect(memory.currentRound == 3)
        #expect(memory.totalRounds == 3)
        #expect(memory.recipe.count == 10)
        #expect(memory.movesThisRound == ["click \"Address\"", "type \"301 Mill Ave\"", "click \"Buyer\"", "type \"Jon Park\"", "click \"Price\""])
        #expect(memory.stateText().contains("This round is only for: Address \"301 Mill Ave\""))
    }

    @Test func aSavedDealIsntEnteredAgain() {
        // The guess missed right after a save, before the next deal's first box.
        let doneSteps = steps(for: [remainingDeals[0]])
        let memory = DottieJobMemory.afterGuess(taskText: remainingDealsRequest, steps: doneSteps, didWholePlan: false)
        #expect(memory.currentRound == 2)
        #expect(memory.movesThisRound.isEmpty)
        // The last deal's save went through, only the wait after it didn't.
        let allButTheLastWait = Array(steps(for: remainingDeals).dropLast())
        #expect(Plan.progress(after: allButTheLastWait, didWholePlan: false, items: items(in: remainingDealsRequest)).isEverythingDone)
    }

    @Test func aPlanThatLeftItemsOutGoesOnWithTheNext() {
        let progress = Plan.progress(after: steps(for: Array(remainingDeals.prefix(2))), didWholePlan: true, items: items(in: remainingDealsRequest))
        #expect(!progress.isEverythingDone)
        #expect(progress.currentRound == 3)
        #expect(progress.finishedRounds.count == 2)
    }

    @Test func typedWordsSayWhichItemEvenWithNoSaveStep() {
        let doneSteps = [typing("88 Harbor St"), Step(kind: .other, summary: "menu Deal → New"), typing("5 Quarry Rd")]
        let progress = Plan.progress(after: doneSteps, didWholePlan: false, items: items(in: remainingDealsRequest))
        #expect(progress.currentRound == 2)
        #expect(!progress.isEverythingDone)
    }

    @Test func aReturnKeySavesToo() {
        let doneSteps = [typing("88 Harbor St"), Step(kind: .keys("cmd + Return"), summary: "press cmd+return")]
        #expect(Plan.progress(after: doneSteps, didWholePlan: false, items: items(in: remainingDealsRequest)).currentRound == 2)
        let otherKey = [typing("88 Harbor St"), Step(kind: .keys("tab"), summary: "press tab")]
        #expect(Plan.progress(after: otherKey, didWholePlan: false, items: items(in: remainingDealsRequest)).currentRound == 1)
    }

    @Test func openingTheFormIsntAnItem() {
        // "Add deal" before any typing opens the form, it saves nothing.
        let progress = Plan.progress(after: [click("Add deal")], didWholePlan: true, items: items(in: remainingDealsRequest))
        #expect(progress.currentRound == 1)
        #expect(!progress.isEverythingDone)
    }

    @Test func jobsWithoutAListKeepTheirSteps() {
        let noSteps = DottieJobMemory.afterGuess(taskText: remainingDealsRequest, steps: [], didWholePlan: false)
        #expect(noSteps == DottieJobMemory(taskText: remainingDealsRequest))
        let singleJob = DottieJobMemory.afterGuess(taskText: "make a new note", steps: [click("New Note")], didWholePlan: true)
        #expect(singleJob.allMoves == ["click \"New Note\""])
        let repeatedWithoutItems = DottieJobMemory.afterGuess(taskText: "like it 3 times", steps: [click("Like")], didWholePlan: true)
        #expect(repeatedWithoutItems.currentRound == 1)
        #expect(repeatedWithoutItems.totalMovesNoted == 0)
    }

    @Test func pricesMatchHoweverTheyreWritten() {
        #expect(Plan.comparableText("Price $655,000, Closing") == " price 655000 closing ")
        #expect(Plan.comparableText("Buyer, 12") == " buyer 12 ")
    }

    // MARK: Each round's own boxes

    @Test func aRoundsRequestIsThatItemFirst() {
        let taskText = Plan.taskText(forItem: "Jane Doe", sharedText: "add these patients")
        #expect(taskText.hasPrefix("This time only for: Jane Doe."))
        #expect(taskText.contains("add these patients"))
    }

    @Test func boxesWhoseWordsCouldntBePlacedAreFilledByName() throws {
        // Round 1 typed "412000"; the ask says "$412,000", so round 2's price has no words.
        let moves: [DottieJevDriverPlan.Move] = [
            .typeIntoField(fieldLabel: "Address", centerX: 300, centerY: 200, text: "12 Alder Lane", pressesReturn: false),
            .typeIntoField(fieldLabel: "Price", centerX: 300, centerY: 300, text: "412000", pressesReturn: false),
            .clickControl(label: "Save deal", kind: "button", centerX: 400, centerY: 600)
        ]
        let roundOneSteps = moves.compactMap { DottieAppTaskPlan.step(from: $0, pageTitle: "DealDesk", requestText: fourDealsRequest) }
        let roundTask = try #require(DottieRoundReplayPlan.roundTask(
            roundOneSteps: roundOneSteps, round: 4, totalRounds: 4, taskText: fourDealsRequest, appName: "DealDesk", places: [], now: Date()
        ))
        var replay = DottieAppTaskPathReplay(task: roundTask)
        #expect(replay.task.steps[0].text == "301 Mill Ave")
        #expect(replay.hasTypingWithoutWords)
        replay.fillBoxesWithoutWords(from: [.init(label: "Address", value: "wrong"), .init(label: "Price", value: "527000")])
        #expect(replay.task.steps.map(\.text) == ["301 Mill Ave", "527000", nil])
        #expect(!replay.hasTypingWithoutWords)
        #expect(replay.nextStepIndex == 0)
    }

    @Test func aBoxNobodyWroteForStaysJevs() throws {
        let roundOneSteps = [DottieJevDriverPlan.Move.typeIntoField(fieldLabel: "Price", centerX: 1, centerY: 1, text: "412000", pressesReturn: false),
                             .clickControl(label: "Save deal", kind: "button", centerX: 4, centerY: 6)]
            .compactMap { DottieAppTaskPlan.step(from: $0, pageTitle: "", requestText: fourDealsRequest) }
        let roundTask = try #require(DottieRoundReplayPlan.roundTask(
            roundOneSteps: roundOneSteps, round: 2, totalRounds: 4, taskText: fourDealsRequest, appName: "", places: [], now: Date()
        ))
        var replay = DottieAppTaskPathReplay(task: roundTask)
        replay.fillBoxesWithoutWords(from: [.init(label: "Buyer", value: "Omar Reyes")])
        #expect(replay.hasTypingWithoutWords)
    }

    // MARK: Finishing

    @Test func aCountThatIsShortCarriesOn() {
        #expect(DottieLastScreenJob.finishShouldCarryOn(answer: #"The DealDesk window shows only "1 of 4 saved". The form is now empty, so I stopped here."#))
        #expect(Plan.countSaysItemsAreMissing(in: "2 of 4 deals saved"))
        #expect(!Plan.countSaysItemsAreMissing(in: "The counter reads \"4 of 4 saved\"."))
        #expect(!Plan.countSaysItemsAreMissing(in: "It went from 1 of 4 saved to 4 of 4 saved."))
        #expect(!Plan.countSaysItemsAreMissing(in: "You're on page 1 of 4."))
    }

    @Test func theAdvisorHasRoomForAWholeAnswer() {
        // The boss's answer was cut off at 200 tokens and the plan at 500.
        #expect(DottieJevAdvisorPlan.adviceAnswerTokenLimit >= 600)
        #expect(DottieJevAdvisorPlan.briefAnswerTokenLimit >= 1000)
    }

    // MARK: Speed

    @Test func aLongListStaysQuick() {
        let people = (1...60).map { "(\($0)) Person\($0) Family\($0), 0\($0)" }
        let request = "add these: " + people.joined(separator: " ")
        let doneSteps: [Step] = (1...60).flatMap { [typing("Person\($0)"), click("Save"), wait] }
        let started = Date()
        let memory = DottieJobMemory.afterGuess(taskText: request, steps: doneSteps, didWholePlan: false)
        #expect(memory.totalMovesNoted == 180)
        #expect(Date().timeIntervalSince(started) < 1)
    }
}
