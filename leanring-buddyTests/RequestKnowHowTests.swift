//
//  RequestKnowHowTests.swift
//  leanring-buddyTests
//
//  Tests for what Claude is told and offered on a request: every tool it
//  isn't given can be found in plain words, hidden features stay hidden,
//  the facts about this Mac are kept short, and a turn's tool calls are
//  unwrapped so a shortcut can be learned from them.
//

import Foundation
import Testing
@testable import Dottie

@MainActor
struct RequestKnowHowTests {
    // MARK: Every tool can be reached

    private var offeredNames: Set<String> {
        DottieTalkerProtocol.requestToolNames.union(DottieVoiceTools.findableFunctionDeclarations.compactMap { $0["name"] as? String })
    }

    @Test func everyToolIsGivenFindableOrLeftOutOnPurpose() {
        let leftOut = DottieVoiceToolCatalog.notOfferedToolNames(shownExtras: DottieExtraFeatures.shownNow)
        for declaration in DottieVoiceTools.everyFunctionDeclaration {
            guard let toolName = declaration["name"] as? String else { continue }
            #expect(offeredNames.contains(toolName) != leftOut.contains(toolName), "\(toolName) is neither offered nor left out on purpose")
        }
    }

    @Test(arguments: [
        ("show me how to add a sound effect", "guide_user"),
        ("give me a tour of this app", "guide_user"),
        ("remember that my dog is called Rex", "remember"),
        ("recall what i was working on yesterday", "recall_memory"),
        ("what's on my schedule today", "get_schedule"),
        ("check on a helper's progress", "check_helper"),
        ("list my helpers", "list_helpers"),
        ("stop the helper", "stop_helper"),
        ("type this into the text field", "type_text"),
        ("dig through my files for my resume", "ask_brain"),
        ("add a meeting to my calendar", "add_calendar_event"),
        ("take a screenshot", "take_screenshot"),
        ("read the small print closely", "read_closely")
    ])
    func plainWordsFindTheTool(ask: String, toolName: String) {
        let foundNames = DottieVoiceToolCatalog.toolsMatching(ask, in: DottieVoiceTools.findableFunctionDeclarations)
            .compactMap { $0["name"] as? String }
        #expect(foundNames.contains(toolName), "\(ask) found \(foundNames)")
    }

    /// The argument names Claude is told are the ones the tools take.
    @Test func theArgumentsClaudeIsToldFitTheTools() {
        for (toolName, argumentsJSON) in DottieRequestKnowHow.argumentsByToolName {
            let toolCall = DottieToolCallCheck.ToolCall(name: DottieVoiceToolCatalog.useToolFunctionName,
                                                        arguments: ["name": toolName, "arguments_json": argumentsJSON])
            #expect(DottieToolCallCheck.problems(with: toolCall, everyDeclaration: DottieVoiceTools.everyFunctionDeclaration).isEmpty)
            // Fields the schema doesn't name pass that check, so hold the names too.
            let declaration = DottieVoiceTools.everyFunctionDeclaration.first { $0["name"] as? String == toolName }
            let knownNames = Set(((declaration?["parameters"] as? [String: Any])?["properties"] as? [String: Any] ?? [:]).keys)
            let toldNames = Set((DottieVoiceToolCatalog.parsedToolArguments(from: argumentsJSON) ?? [:]).keys)
            #expect(!toldNames.isEmpty && toldNames.isSubset(of: knownNames), "\(toolName) doesn't take \(toldNames.subtracting(knownNames))")
        }
    }

    /// A tool named in the rules without its required arguments gets them guessed.
    @Test func everyToolTheRulesNameComesWithItsArguments() {
        let toldNames = Set(DottieRequestKnowHow.argumentsByToolName.map(\.toolName))
        let wordsInRules = Set(DottieRequestKnowHow.rules.components(separatedBy: CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "_")).inverted))
        for declaration in DottieVoiceTools.findableFunctionDeclarations {
            let toolName = declaration["name"] as? String ?? ""
            let requiredNames = (declaration["parameters"] as? [String: Any])?["required"] as? [String] ?? []
            // A plain word ("watch") may be in the rules without meaning the tool.
            guard toolName.contains("_"), wordsInRules.contains(toolName), !requiredNames.isEmpty else { continue }
            #expect(toldNames.contains(toolName), "the rules name \(toolName) without its arguments")
        }
    }

    // MARK: Hidden features

    @Test func hiddenFeaturesAreNotOffered() {
        let leftOut = DottieVoiceToolCatalog.notOfferedToolNames(shownExtras: [])
        for toolName in ["game", "tv_task", "control_device", "code_editor", "auto_type", "gameplay_recording"] {
            #expect(leftOut.contains(toolName))
        }
        #expect(!DottieVoiceToolCatalog.notOfferedToolNames(shownExtras: Set(DottieExtraFeatures.Feature.allCases)).contains("game"))
    }

    @Test func theSwitchBringsBackFeaturesButOnlyTheOwnerGetsTheTwoAdminOnes() {
        #expect(DottieExtraFeatures.shownFeatures(switchIsOn: false, adminIsUnlocked: false, smartHomeIsSetUp: false).isEmpty)
        #expect(DottieExtraFeatures.shownFeatures(switchIsOn: true, adminIsUnlocked: false, smartHomeIsSetUp: false)
            == [.smartHome, .gamesAndLevels, .codeEditor])
        #expect(DottieExtraFeatures.shownFeatures(switchIsOn: false, adminIsUnlocked: true, smartHomeIsSetUp: false)
            == [.gameplayRecording, .autoTyper])
    }

    @Test func aSmartHomeAlreadySetUpStaysReachable() {
        #expect(DottieExtraFeatures.shownFeatures(switchIsOn: false, adminIsUnlocked: false, smartHomeIsSetUp: true) == [.smartHome])
        #expect(DottieExtraFeatures.holdsASetUpDevice(Data(#"{"tvs":[{"name":"Living room"}]}"#.utf8)))
        #expect(DottieExtraFeatures.holdsASetUpDevice(Data(#"{"tvs":[],"hueBridgeAddress":"10.0.0.2"}"#.utf8)))
        #expect(!DottieExtraFeatures.holdsASetUpDevice(Data(#"{"tvs":[]}"#.utf8)))
        #expect(!DottieExtraFeatures.holdsASetUpDevice(Data("broken".utf8)))
    }

    @Test func hiddenPagesLeaveTheSidebar() {
        let hiddenTitles = DottieExtraFeatures.hiddenHomePageTitles(shown: [])
        let shownTitles = HomeMorePagesPlan.morePageTitles(adminIsUnlocked: false, hiddenPageTitles: hiddenTitles)
        #expect(!shownTitles.contains("Code"))
        #expect(!shownTitles.contains("Smart Home"))
        #expect(shownTitles.contains("Meetings"))
    }

    @Test func onlyTheOwnerOrADevelopmentBuildUnlocksAdmin() {
        #expect(DottieAdminMode.mayUnlock(isOwner: true, isDevelopmentBuild: false))
        #expect(DottieAdminMode.mayUnlock(isOwner: false, isDevelopmentBuild: true))
        #expect(!DottieAdminMode.mayUnlock(isOwner: false, isDevelopmentBuild: false))
    }

    // MARK: What's on this Mac

    @Test func nothingSetUpAddsOnlyTheRules() {
        #expect(DottieRequestKnowHow.section(DottieRequestKnowHow.Facts()) == DottieRequestKnowHow.rules)
    }

    @Test func connectedAppsAndWatchedJobsReachClaude() {
        var facts = DottieRequestKnowHow.Facts()
        facts.connectedApps = [(name: "Notion", toolNames: ["search_pages"]), (name: "GitHub", toolNames: [])]
        facts.watchedJobs = ["\"Add a patient\" (OpenEMR)"]
        let section = DottieRequestKnowHow.section(facts)
        #expect(section.contains("Notion (search_pages); GitHub"))
        #expect(section.contains("\"Add a patient\" (OpenEMR)"))
    }

    @Test func aLongListNeverGrowsThePromptPastItsLimit() {
        var facts = DottieRequestKnowHow.Facts()
        facts.connectedApps = [(name: "Notion", toolNames: ["search_pages"])]
        facts.brainAnswers = String(repeating: "a long answer ", count: 2_000)
        let factsText = DottieRequestKnowHow.factsText(facts)
        #expect(factsText.count <= DottieRequestKnowHow.longestFactsText)
        #expect(factsText.contains("Notion"))
    }

    // MARK: Learning a shortcut from a turn

    @Test func aToolRunThroughUseToolIsLearnedAsItself() throws {
        let finishedCall = try #require(DottieInstantLane.finishedToolCall(
            functionName: "use_tool",
            arguments: ["name": "run_shortcut", "arguments_json": #"{"name": "Morning"}"#],
            response: ["result": "ran it"]
        ))
        #expect(finishedCall.functionName == "run_shortcut")
        #expect(finishedCall.arguments["name"] as? String == "Morning")
        #expect(finishedCall.result == "ran it")
    }

    @Test func aFailedOrUnreadableCallIsMarkedOrDropped() throws {
        let failedCall = try #require(DottieInstantLane.finishedToolCall(functionName: "open_url", arguments: ["url": "x"], response: ["error": "bad address"]))
        #expect(failedCall.result.hasPrefix("error"))
        #expect(DottieInstantLane.finishedToolCall(functionName: "use_tool", arguments: ["arguments_json": "{}"], response: [:]) == nil)
    }

    // MARK: Hearing without Speech Recognition

    @Test func whistleHandsOverTheWordsOfAShortTurn() async {
        let heardWords: String = await withCheckedContinuation { continuation in
            let session = DottieWhistleTranscriptionSession(
                hearWords: { _ in "open notes" },
                onFinalTranscriptReady: { continuation.resume(returning: $0) },
                onError: { _ in continuation.resume(returning: "error") }
            )
            // Nothing recorded: the turn ends with no words, not with a hang.
            session.requestFinalTranscript()
        }
        #expect(heardWords.isEmpty)
    }
}
