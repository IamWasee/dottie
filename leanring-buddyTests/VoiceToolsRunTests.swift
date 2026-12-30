//
//  VoiceToolsRunTests.swift
//  leanring-buddyTests
//
//  Running voice Dottie's tools by name (DottieVoiceTools.runTool), the way
//  the talker's Claude requests do now that Gemini Live is gone.
//

import Foundation
import Testing
@testable import Dottie

@MainActor
struct VoiceToolsRunTests {

    @Test func aToolThatDoesNotExistAnswersWithAnError() async {
        let response = await DottieVoiceTools().runTool(functionName: "make_coffee", arguments: [:])
        #expect((response["error"] as? String)?.contains("make_coffee") == true)
    }

    @Test func pointingSaysToUseAPointTag() async {
        let response = await DottieVoiceTools().runTool(functionName: "point_at_element", arguments: ["x": 500, "y": 300, "label": "Sign in"])
        #expect((response["result"] as? String)?.contains("[POINT:") == true)
    }

    @Test func pointingWithoutAPlaceIsAnError() async {
        let response = await DottieVoiceTools().runTool(functionName: "point_at_element", arguments: [:])
        #expect(response["error"] as? String == "x and y are required")
    }

    @Test func useToolNeedsAName() async {
        let response = await DottieVoiceTools().runTool(functionName: DottieVoiceToolCatalog.useToolFunctionName, arguments: [:])
        #expect((response["error"] as? String)?.contains("name was empty") == true)
    }

    @Test func useToolRefusesBadArgumentsJSON() async {
        let response = await DottieVoiceTools().runTool(
            functionName: DottieVoiceToolCatalog.useToolFunctionName,
            arguments: ["name": "search_web", "arguments_json": "{not json"]
        )
        #expect((response["error"] as? String)?.contains("arguments_json") == true)
    }

    /// Claude guessed "text" for remember's "fact" and the ask was lost.
    @Test func useToolWithAGuessedArgumentNameSaysWhatTheToolNeeds() async {
        let voiceTools = DottieVoiceTools()
        var reachedTheBrain = false
        voiceTools.onBrainTool = { _, _ in
            reachedTheBrain = true
            return "saved to memory."
        }
        let response = await voiceTools.runTool(
            functionName: DottieVoiceToolCatalog.useToolFunctionName,
            arguments: ["name": "remember", "arguments_json": #"{"text": "the clinic closes at 4"}"#]
        )
        let errorText = response["error"] as? String ?? ""
        #expect(errorText.contains("remember needs fact"))
        #expect(errorText.contains("arguments schema"))
        #expect(!reachedTheBrain)
    }

    @Test func useToolWithTheRightArgumentsRunsTheTool() async {
        let voiceTools = DottieVoiceTools()
        var rememberedFact: String?
        voiceTools.onBrainTool = { _, fact in
            rememberedFact = fact
            return "saved to memory."
        }
        let response = await voiceTools.runTool(
            functionName: DottieVoiceToolCatalog.useToolFunctionName,
            arguments: ["name": "remember", "arguments_json": #"{"fact": "the clinic closes at 4"}"#]
        )
        #expect(rememberedFact == "the clinic closes at 4")
        #expect(response["result"] as? String == "saved to memory.")
    }

    @Test func onlyMissingRequiredArgumentsStopATool() {
        let declarations = DottieVoiceTools.everyFunctionDeclaration
        func answer(_ toolName: String, _ arguments: [String: Any]) -> String? {
            DottieVoiceToolCatalog.missingArgumentsAnswer(toolName: toolName, arguments: arguments, among: declarations)
        }
        #expect(answer("guide_user", [:])?.contains("guide_user needs goal, mode") == true)
        #expect(answer("guide_user", ["goal": NSNull(), "mode": "steps"])?.contains("guide_user needs goal.") == true)
        #expect(answer("guide_user", ["goal": "add a sound effect", "mode": "steps"]) == nil)
        // Nothing required, no arguments at all, and a tool that isn't there.
        #expect(answer("check_helper", [:]) == nil)
        #expect(answer("list_helpers", [:]) == nil)
        #expect(answer("make_coffee", [:]) == nil)
    }

    @Test func aToolWithNoHandlerSetSaysItCannotRunNow() async {
        let response = await DottieVoiceTools().runTool(functionName: "guide_next", arguments: [:])
        #expect(response["result"] as? String == "no guide is running.")
    }

    @Test func aSetCallbackGetsTheCallAndItsAnswerComesBack() async {
        let voiceTools = DottieVoiceTools()
        var startedGoal: String?
        voiceTools.onStartGuide = { goal, _ in
            startedGoal = goal
            return "guide started"
        }
        let response = await voiceTools.runTool(functionName: "guide_user", arguments: ["goal": "add a sound effect"])
        #expect(startedGoal == "add a sound effect")
        #expect(response["result"] as? String == "guide started")
    }
}
