//
//  ScreenJobDoneSummaryTests.swift
//  leanring-buddyTests
//
//  What Dottie says when Jev finishes alone (Denise's test, 27 Dec: "Done."
//  was all she got for a patient's record), and the progress card's rounds.
//

import Foundation
import Testing
@testable import Dottie

@MainActor
struct ScreenJobDoneSummaryTests {
    private let oneJob = DottieJobMemory(totalRounds: 1)

    private func step(_ kind: DottieAppTaskStep.Kind, _ label: String, text: String? = nil) -> DottieAppTaskStep {
        DottieAppTaskStep(kind: kind, label: label, role: nil, centerX: nil, centerY: nil, text: text,
                          textCameFromRequest: true, pressesReturn: false, pageTitle: "")
    }

    private func line(_ steps: [DottieAppTaskStep]) -> String {
        DottieScreenJobDoneSummary.line(recordedSteps: steps, jobMemory: oneJob)
    }

    @Test func aFilledInRecordSaysWhoAndWhichButton() {
        #expect(line([
            step(.click, "New patient"), step(.typeIntoField, "First Name:", text: "Walter"), step(.typeIntoField, "Last Name *", text: "Pimlico"),
            step(.typeIntoField, "Date of birth", text: "03/09/1952"), step(.click, "Save patient")
        ]) == "Done. I filled in First Name, Last Name and Date of birth for Walter Pimlico, then clicked \"Save patient\".")
    }

    @Test func aBoxTypedTwiceCountsOnceWithItsLastWords() {
        #expect(line([step(.typeIntoField, "Name", text: "Walt"), step(.typeIntoField, "Name", text: "Walter")]) == "Done. I filled in Name for Walter.")
    }

    @Test func secretsAreNeverMentioned() {
        let signIn = line([step(.typeIntoField, "User name", text: "wpimlico"), step(.typeIntoField, "Password", text: "hunter2"), step(.click, "Sign in")])
        #expect(signIn == "Done. I filled in User name, then clicked \"Sign in\".")
        #expect(line([step(.typeIntoField, "Card number", text: "4242"), step(.click, "Pay")]) == "Done.")
    }

    @Test func aJobWithNothingFilledInIsJustDone() {
        #expect(line([]) == "Done.")
        #expect(line([step(.click, "Play")]) == "Done.")
        #expect(line([step(.typeIntoField, "", text: "hi")]) == "Done.")
    }

    @Test func aLongFormIsCutToAFewBoxes() {
        let boxes = (1...8).map { step(.typeIntoField, "Box \($0)", text: "x") }
        #expect(line(boxes) == "Done. I filled in Box 1, Box 2, Box 3, Box 4, Box 5, Box 6 and 2 more.")
    }

    @Test func aRepeatedJobNamesEachRound() {
        var memory = DottieJobMemory(taskText: "add these patients: (1) Maria Lopez, 03/04/1980 (2) David Kim, 05/06/1971 (3) Sara Ali, 07/08/1990")
        memory.noteMove("clicked Save")
        // Rounds are left, so nothing is said about all of them.
        #expect(DottieScreenJobDoneSummary.line(recordedSteps: [], jobMemory: memory) == "Done.")
        while memory.hasRoundsLeft {
            memory.finishRound()
            memory.noteMove("clicked Save")
        }
        #expect(DottieScreenJobDoneSummary.line(recordedSteps: [], jobMemory: memory) == "Done, all 3: Maria Lopez, David Kim and Sara Ali.")
    }

    @Test func roundsWithoutNamesAreCounted() {
        var memory = DottieJobMemory(totalRounds: 2)
        memory.noteMove("clicked Next")
        memory.finishRound()
        #expect(DottieScreenJobDoneSummary.line(recordedSteps: [], jobMemory: memory) == "Done, all 2.")
    }

    @Test func theProgressCardCountsRoundsOnlyWhenTheyFit() {
        #expect(DottieScreenJobRoundProgress.steps(totalRounds: 1).isEmpty)
        #expect(DottieScreenJobRoundProgress.steps(totalRounds: 3) == ["Round 1 of 3", "Round 2 of 3", "Round 3 of 3"])
        #expect(DottieScreenJobRoundProgress.steps(totalRounds: 12).count == 12)
        #expect(DottieScreenJobRoundProgress.steps(totalRounds: 1_000).isEmpty)
    }
}
