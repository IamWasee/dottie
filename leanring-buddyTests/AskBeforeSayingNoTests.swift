//
//  AskBeforeSayingNoTests.swift
//  leanring-buddyTests
//
//  Tests for the rule that Dottie offers to do an ask on the user's screen,
//  and asks first, instead of saying she can't when no connected app or key
//  covers it ("check my emails" with no Google connection): what it must
//  never lose (refusing harm, asking before risky steps), and that it's in
//  the prompt Claude is really sent.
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

    @Test func theRequestPromptThatIsSentCarriesTheRule() {
        let prompt = DottieTalkerProtocol.requestSystemPrompt(
            personalityLine: "", profile: "", knowHowSection: DottieRequestKnowHow.section(DottieRequestKnowHow.Facts())
        )
        #expect(prompt.contains(rule))
    }

    @Test func helpersStillAskBeforePayingSendingOrDeleting() {
        #expect(DottieWorkRoutes.helperInstructions.contains("Before anything that pays, sends or posts for the user"))
    }
}
