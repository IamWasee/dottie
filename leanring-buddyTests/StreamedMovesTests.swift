//
//  StreamedMovesTests.swift
//  leanring-buddyTests
//
//  A screen step whose answer streams in move by move: reading each
//  streamed line, telling one front window from another, the answer to a
//  move held back after the page changed, and a whole streamed answer as
//  the Worker sends it, read the way the runner reads it.
//

import Foundation
import Testing
@testable import Dottie

struct StreamedMovesTests {
    private typealias Plan = DottieStreamedMovesPlan

    private func parts(ofLine line: String) -> [[String: Any]] {
        guard let eventData = Plan.eventData(fromLine: line) else { return [] }
        return GeminiServerSentEvents.parts(from: eventData)
    }

    @Test func aDataLineBecomesItsEvent() throws {
        let eventData = try #require(Plan.eventData(fromLine: #"data: {"candidates":[]}"#))
        #expect(String(decoding: eventData, as: UTF8.self) == #"data: {"candidates":[]}"#)
    }

    @Test func spacingAndLineEndsDoNotMatter() throws {
        let eventData = try #require(Plan.eventData(fromLine: "data:{\"a\":1}\r"))
        #expect(String(decoding: eventData, as: UTF8.self) == #"data: {"a":1}"#)
    }

    @Test func linesWithoutAnEventAreSkipped() {
        #expect(Plan.eventData(fromLine: "") == nil)
        #expect(Plan.eventData(fromLine: "event: message") == nil)
        #expect(Plan.eventData(fromLine: ": keep-alive") == nil)
        #expect(Plan.eventData(fromLine: "data: [DONE]") == nil)
    }

    @Test func windowsDifferByAppAndTitle() {
        #expect(Plan.windowKey(processID: 12, title: "Inbox") == Plan.windowKey(processID: 12, title: " Inbox "))
        #expect(Plan.windowKey(processID: 12, title: "Inbox") != Plan.windowKey(processID: 12, title: "Compose"))
        #expect(Plan.windowKey(processID: 12, title: "Inbox") != Plan.windowKey(processID: 13, title: "Inbox"))
    }

    @Test func aHeldBackMoveIsToldToLookAgain() {
        #expect(Plan.notDoneAfterPageChangedResult.hasPrefix("not done"))
        #expect(Plan.notDoneAfterPageChangedResult.contains("new screen"))
    }

    @Test func aStreamedAnswerArrivesMoveByMoveInOrder() {
        // What the Worker sends for "click the search box, type cats, press Return".
        let streamedLines = [
            #"data: {"candidates":[{"content":{"role":"model","parts":[{"text":"Searching."}]}}]}"#,
            "",
            #"data: {"candidates":[{"content":{"role":"model","parts":[{"functionCall":{"id":"call_1","name":"click","args":{"label":"Search","element":3}},"thoughtSignature":"skip_thought_signature_validator"}]}}]}"#,
            "",
            #"data: {"candidates":[{"content":{"role":"model","parts":[{"functionCall":{"id":"call_2","name":"type_text","args":{"text":"cats"}},"thoughtSignature":"skip_thought_signature_validator"}]}}]}"#,
            "",
            #"data: {"candidates":[{"content":{"role":"model","parts":[{"functionCall":{"id":"call_3","name":"press_keys","args":{"keys":"return"}},"thoughtSignature":"skip_thought_signature_validator"}]}}]}"#,
            "",
            #"data: {"candidates":[{"content":{"role":"model","parts":[]},"finishReason":"STOP"}],"usageMetadata":{"promptTokenCount":900,"candidatesTokenCount":60,"totalTokenCount":960}}"#
        ]
        var answerParts: [[String: Any]] = []
        for line in streamedLines {
            answerParts.append(contentsOf: parts(ofLine: line))
        }
        let functionCalls = answerParts.compactMap { $0["functionCall"] as? [String: Any] }
        #expect(functionCalls.compactMap { $0["name"] as? String } == ["click", "type_text", "press_keys"])
        #expect(functionCalls.compactMap { $0["id"] as? String } == ["call_1", "call_2", "call_3"])
        #expect(answerParts.first?["text"] as? String == "Searching.")
        let clickArguments = functionCalls.first?["args"] as? [String: Any] ?? [:]
        #expect(DottieScreenElementsPlan.requestedNumber(in: clickArguments) == 3)
    }

    @Test func aBrokenLineInTheMiddleDoesNotLoseTheOthers() {
        let goodLine = #"data: {"candidates":[{"content":{"parts":[{"functionCall":{"name":"scroll","args":{}}}]}}]}"#
        #expect(parts(ofLine: "data: {not json").isEmpty)
        #expect(parts(ofLine: goodLine).count == 1)
    }
}
