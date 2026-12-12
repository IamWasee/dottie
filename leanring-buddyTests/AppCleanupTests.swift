//
//  AppCleanupTests.swift
//  leanring-buddyTests
//
//  Unit tests for the clean-up pass: Dottie's answers drawn with their
//  markdown in Home → Conversation, the focus minutes you can click or
//  type, and reading a model's JSON reply now that it has one helper.
//

import Foundation
import Testing
@testable import Dottie

@MainActor
struct ConversationMarkdownTests {

    @Test func boldStarsAreDrawnNotShown() {
        let attributedText = ConversationMarkdown.attributedText(from: "**Standing waves** explained")
        #expect(String(attributedText.characters) == "Standing waves explained")
        let boldRun = attributedText.runs.first { $0.inlinePresentationIntent?.contains(.stronglyEmphasized) == true }
        #expect(boldRun != nil)
    }

    @Test func lineBreaksStay() {
        let attributedText = ConversationMarkdown.attributedText(from: "First line\n\nSecond line")
        #expect(String(attributedText.characters) == "First line\n\nSecond line")
    }

    @Test func listDashesBecomeBullets() {
        let prepared = ConversationMarkdown.textWithBulletsAndHeadings("Quick rules:\n- Nodes stay still\n  * Antinodes swing")
        #expect(prepared == "Quick rules:\n• Nodes stay still\n  • Antinodes swing")
    }

    @Test func headingsBecomeBold() {
        #expect(ConversationMarkdown.textWithBulletsAndHeadings("## Waves") == "**Waves**")
        #expect(ConversationMarkdown.textWithBulletsAndHeadings("#hashtag") == "#hashtag", "not a heading without a space")
    }

    @Test func boldInsideABulletIsDrawn() {
        let attributedText = ConversationMarkdown.attributedText(from: "- **Node:** never moves")
        #expect(String(attributedText.characters) == "• Node: never moves")
    }

    @Test func plainTextComesBackAsWritten() {
        let messageText = "got it, let me know if you need more"
        #expect(String(ConversationMarkdown.attributedText(from: messageText).characters) == messageText)
    }

    @Test func unfinishedMarkdownDoesNotLoseWords() {
        let attributedText = ConversationMarkdown.attributedText(from: "**In f = (1/2L)")
        #expect(String(attributedText.characters).contains("In f = (1/2L)"))
    }

    @Test func drawingALongAnswerIsQuick() {
        let longAnswer = String(repeating: "- **Node:** a point that never moves. `code` and *more*\n", count: 40)
        let startedAt = Date()
        for _ in 0..<200 {
            _ = ConversationMarkdown.attributedText(from: longAnswer)
        }
        #expect(Date().timeIntervalSince(startedAt) < 3.0)
    }
}

@MainActor
struct FocusMinutesChoiceTests {

    @Test func theUsualLengthsAreOffered() {
        #expect(DottieFocusMinutesChoice.presetMinutes == [15, 25, 45, 60, 90])
        #expect(DottieFocusMinutesChoice.presetMinutes.contains(25), "the default length is one click")
    }

    @Test func typedMinutesStayInRange() {
        #expect(DottieFocusMinutesChoice.clamped(40) == 40)
        #expect(DottieFocusMinutesChoice.clamped(0) == 1)
        #expect(DottieFocusMinutesChoice.clamped(-5) == 1)
        #expect(DottieFocusMinutesChoice.clamped(10_000) == 480)
    }
}

@MainActor
struct ReplyJSONTests {

    @Test func findsTheObjectInsideWords() {
        let reply = DottieReplyJSON.object(in: "Here you go:\n```json\n{\"steps\": [\"open Notes\"], \"done\": true}\n```")
        #expect(reply?["done"] as? Bool == true)
        #expect((reply?["steps"] as? [String])?.first == "open Notes")
    }

    @Test func noObjectGivesNil() {
        #expect(DottieReplyJSON.object(in: "no json here") == nil)
        #expect(DottieReplyJSON.object(in: "} backwards {") == nil)
        #expect(DottieReplyJSON.object(in: "{not: valid}") == nil)
    }
}
