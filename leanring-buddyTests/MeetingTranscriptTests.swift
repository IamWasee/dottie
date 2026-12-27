//
//  MeetingTranscriptTests.swift
//  leanring-buddyTests
//
//  The meeting's transcript made on the Mac: who said what in order, one
//  line per turn, and no second copy of the other side when the mic hears
//  the speakers.
//

import Foundation
import Testing
@testable import Dottie

struct MeetingTranscriptTests {

    private let start = Date(timeIntervalSince1970: 1_800_000_000) // 08:00 UTC
    private let utc = TimeZone(identifier: "UTC") ?? .current

    @Test func aTurnIsOneLineAndASwitchOfSpeakerStartsANewOne() {
        var transcript = DottieMeetingTranscript()
        #expect(transcript.isEmpty)
        transcript.heard("Can you send the contract?", from: "Them", at: start)
        transcript.heard("By Friday, please.", from: "Them", at: start.addingTimeInterval(4))
        transcript.heard("Sure, I'll send it tomorrow.", from: "You", at: start.addingTimeInterval(9))
        transcript.heard("Anything else?", from: "You", at: start.addingTimeInterval(90))
        #expect(transcript.lines(timeZone: utc) == [
            "[08:00] Them: Can you send the contract? By Friday, please.",
            "[08:00] You: Sure, I'll send it tomorrow.",
            "[08:01] You: Anything else?",
        ])
    }

    @Test func theOtherSideHeardThroughTheMicIsLeftOutWhicheverComesFirst() {
        var transcript = DottieMeetingTranscript()
        transcript.heard("We need the numbers by Monday morning", from: "Them", at: start)
        let wasEchoKept = transcript.heard("we need the numbers by monday morning", from: "You", at: start.addingTimeInterval(1))
        #expect(!wasEchoKept)
        transcript.heard("Who is going to call the bank", from: "You", at: start.addingTimeInterval(40))
        transcript.heard("Who's going to call the bank?", from: "Them", at: start.addingTimeInterval(41))
        #expect(transcript.lines(timeZone: utc).allSatisfy { $0.contains("Them:") })
        #expect(transcript.lines(timeZone: utc).count == 2)
    }

    @Test func shortAnswersAndLaterRepeatsAreKept() {
        var transcript = DottieMeetingTranscript()
        transcript.heard("Sounds good, thank you", from: "Them", at: start)
        let wasShortAnswerKept = transcript.heard("Sounds good", from: "You", at: start.addingTimeInterval(1))
        let wasLaterRepeatKept = transcript.heard("Sounds good, thank you", from: "You", at: start.addingTimeInterval(30))
        let wasSilenceKept = transcript.heard("   ", from: "You", at: start)
        #expect(wasShortAnswerKept)
        #expect(wasLaterRepeatKept)
        #expect(!wasSilenceKept)
        #expect(transcript.lines(timeZone: utc).count == 3)
    }
}
