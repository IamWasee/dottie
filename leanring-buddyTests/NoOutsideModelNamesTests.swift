//
//  NoOutsideModelNamesTests.swift
//  leanring-buddyTests
//
//  Wasee (9 Dec): no outside model or company names anywhere the user
//  looks. Usage, the daily report and the usage areas show Dottie's own
//  parts ("Thinking", "Talking", "Hands") instead of providers.
//

import Foundation
import Testing
@testable import Dottie

@MainActor
struct NoOutsideModelNamesTests {
    private static let outsideNames = [
        "claude", "anthropic", "glm", "groq", "gemini", "nim", "nvidia", "jev", "typesafe",
        "haiku", "sonnet", "opus", "kokoro", "needle", "whistle", "cactus", "gpt", "openai"
    ]

    private static func namesAnOutsideModel(_ text: String) -> Bool {
        let words = text.lowercased().split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init)
        return words.contains { outsideNames.contains($0) }
    }

    @Test func everyProviderShowsAsAPartOfDottie() {
        #expect(DottieAskUsage.partName(forProvider: "claude") == "Thinking")
        #expect(DottieAskUsage.partName(forProvider: "glm") == "Helpers")
        #expect(DottieAskUsage.partName(forProvider: "groq") == "Talking")
        #expect(DottieAskUsage.partName(forProvider: "nim") == "Backup")
        #expect(DottieAskUsage.partName(forProvider: "jev") == "Hands")
        #expect(DottieAskUsage.partName(forProvider: "Claude") == "Thinking")
    }

    @Test func anUnknownProviderIsOtherNotItsName() {
        #expect(DottieAskUsage.partName(forProvider: "somenewlab") == "Other")
        #expect(DottieAskUsage.partName(forProvider: "") == "Other")
    }

    @Test func noPartNameOrUsageAreaNamesAnOutsideModel() {
        for provider in ["claude", "glm", "groq", "nim", "jev", "unknown"] {
            #expect(!Self.namesAnOutsideModel(DottieAskUsage.partName(forProvider: provider)))
        }
        for area in DottieUsage.Area.allCases {
            #expect(!Self.namesAnOutsideModel(area.displayName), "\(area.displayName)")
        }
    }

    @Test func usageAreasKeepTheirSavedKeys() {
        #expect(DottieUsage.Area.geminiHelpers.rawValue == "Helpers on GLM")
        #expect(DottieUsage.Area.claudeHelpers.rawValue == "Helpers on Claude")
        #expect(DottieUsage.Area.geminiHelpers.displayName == "Helpers (built in)")
        #expect(DottieUsage.Area.claudeHelpers.displayName == "Helpers (your plan)")
        #expect(DottieUsage.Area.voice.displayName == DottieUsage.Area.voice.rawValue)
    }

    @Test func theDayRowNamesPartsNotProviders() {
        let daySpend = DottieSpendMeter.daySpend(dayKey: "2026-12-09", providers: [
            "claude": DottieUsage.ProviderTotals(answers: 3, inputTokens: 100, outputTokens: 10, dollars: 0.05, answersWithoutPrice: 0),
            "groq": DottieUsage.ProviderTotals(answers: 2, inputTokens: 50, outputTokens: 5, dollars: 0.01, answersWithoutPrice: 0)
        ])
        let row = DottieSpendMeter.providerBreakdownText(daySpend)
        #expect(row.contains("Thinking") && row.contains("Talking"))
        #expect(!Self.namesAnOutsideModel(row))
    }

    @Test func theJobTotalsNameNoOutsideModel() {
        let text = DottieJevBossPlan.totalsText(DottieJevBossPlan.totals(of: []))
        #expect(!Self.namesAnOutsideModel(text))
    }

    @Test func checkingIsQuick() {
        let startTime = Date()
        for _ in 0..<5_000 {
            _ = DottieAskUsage.partName(forProvider: "claude")
            _ = Self.namesAnOutsideModel("Thinking $0.05, Hands $0.00300")
        }
        #expect(Date().timeIntervalSince(startTime) < 2.0)
    }
}
