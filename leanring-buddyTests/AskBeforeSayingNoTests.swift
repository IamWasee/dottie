//
//  AskBeforeSayingNoTests.swift
//  leanring-buddyTests
//
//  Tests for the rule that Dottie offers to do an ask on the user's screen,
//  and asks first, instead of saying she can't when no connected app or key
//  covers it ("check my emails" with no Google connection). Covers what the
//  rule must never lose (refusing harm, asking before risky steps) and that
//  it reaches the voice prompt with every personality and the helpers.
//

import Foundation
import Testing
@testable import Dottie

@MainActor
struct AskBeforeSayingNoTests {
    private let rule = DottieWorkRoutes.voiceAskBeforeSayingNo

    @Test func theRuleStillRefusesHarmAndKeepsTheConfirmationsForRiskySteps() {
        #expect(rule.contains("refuse only what's harmful or illegal"))
        #expect(rule.contains("paying, sending, posting or deleting still waits for their yes"))
    }

    @Test func everyPersonalitysVoicePromptCarriesTheRule() {
        for personality in DottiePersonality.allCases {
            let prompt = CompanionManager.liveVoiceSystemPrompt(personality: personality)
            #expect(prompt.contains(rule), "\(personality.rawValue) should carry the ask-first rule")
        }
    }

    @Test func theRuleComesAfterTheToolLinesSoItIsReadAsTheLastWordOnSayingNo() throws {
        let prompt = CompanionManager.liveVoiceSystemPrompt(personality: .cheekyFriend)
        let toolsLineRange = try #require(prompt.range(of: "more tools: find_tool"))
        let ruleRange = try #require(prompt.range(of: rule))
        #expect(toolsLineRange.lowerBound < ruleRange.lowerBound)
    }

    @Test func helpersStillAskBeforePayingSendingOrDeleting() {
        #expect(DottieWorkRoutes.helperInstructions.contains("Before anything that pays, sends or posts for the user"))
    }
}
