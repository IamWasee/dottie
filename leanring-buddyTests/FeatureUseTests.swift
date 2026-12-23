//
//  FeatureUseTests.swift
//  leanring-buddyTests
//
//  What each plan counts on the Mac (DottieFeatureUse, Wasee 19 Dec): the
//  header a start carries, the words when the month's are used up, meeting
//  minutes and the marks that wait for their first Worker request. The
//  Worker's side is tested in worker/test/accountJourneys.test.ts.
//

import Foundation
import Testing
@testable import Dottie

@Suite(.serialized)
struct FeatureUseTests {
    @Test func theNamesMatchTheWorkers() {
        #expect(DottieFeatureUse.Kind.allCases.map(\.rawValue) == ["voice_asks", "screen_jobs", "guides", "coding_builds", "meeting_minutes", "pictures"])
        #expect(DottieFeatureUse.headerName == "x-dottie-use")
    }

    @Test func aStartIsOneAndMinutesCarryTheirAmount() {
        #expect(DottieFeatureUse.headerValue(kind: .screenJobs, amount: 5) == "screen_jobs")
        #expect(DottieFeatureUse.headerValue(kind: .meetingMinutes, amount: 42) == "meeting_minutes=42")
        #expect(DottieFeatureUse.headerValue(kind: .meetingMinutes, amount: 0) == "meeting_minutes=1")
        #expect(DottieFeatureUse.headerValue(kind: .meetingMinutes, amount: 50_000) == "meeting_minutes=9999")
    }

    @Test func thereIsRoomUnderTheLimitOrWithNone() {
        #expect(DottieFeatureUse.refusalMessage(kind: .screenJobs, used: 24, limit: 25, planName: nil) == nil)
        #expect(DottieFeatureUse.refusalMessage(kind: .voiceAsks, used: 5_000, limit: nil, planName: "Pro") == nil)
    }

    @Test func theUsedUpMonthIsNamed() {
        #expect(DottieFeatureUse.refusalMessage(kind: .screenJobs, used: 25, limit: 25, planName: nil)
                == "That's all 25 of this month's screen jobs. Pick a plan for more, or it starts over next month.")
        #expect(DottieFeatureUse.refusalMessage(kind: .meetingMinutes, used: 61, limit: 60, planName: nil)
                == "That's all 1 hour of this month's meeting notes. Pick a plan for more, or it starts over next month.")
        #expect(DottieFeatureUse.refusalMessage(kind: .meetingMinutes, used: 90, limit: 90, planName: nil)?.contains("90 minutes") == true)
        #expect(DottieFeatureUse.refusalMessage(kind: .pictures, used: 10, limit: 10, planName: nil) == "Your picture library holds 10 pictures. Pick a plan for more room.")
    }

    @Test func aLimitOfNothingMeansABiggerPlan() {
        #expect(DottieFeatureUse.refusalMessage(kind: .guides, used: 0, limit: 0, planName: nil) == "Guides come with Pro, Max and Control.")
    }

    @Test func meetingMinutesAreCountedUp() {
        let start = Date(timeIntervalSince1970: 1_000)
        #expect(DottieFeatureUse.meetingMinutes(from: start, to: start.addingTimeInterval(10)) == 1)
        #expect(DottieFeatureUse.meetingMinutes(from: start, to: start.addingTimeInterval(60)) == 1)
        #expect(DottieFeatureUse.meetingMinutes(from: start, to: start.addingTimeInterval(61)) == 2)
        #expect(DottieFeatureUse.meetingMinutesLeft(used: 45, limit: 60) == 15)
        #expect(DottieFeatureUse.meetingMinutesLeft(used: 75, limit: 60) == 0)
        #expect(DottieFeatureUse.meetingMinutesLeft(used: 75, limit: nil) == nil)
    }

    @Test func aMarkGoesOnTheFirstRequestOfItsKindOnly() {
        DottieFeatureUse.forgetPendingMarks()
        DottieFeatureUse.markStart(.screenJobs)
        #expect(DottieFeatureUse.takeHeaderValue(forCostCategory: "voice") == nil)
        #expect(DottieFeatureUse.takeHeaderValue(forCostCategory: "jev") == "screen_jobs")
        #expect(DottieFeatureUse.takeHeaderValue(forCostCategory: "screen_job_steps") == nil)
    }

    @Test func aNewMarkReplacesAnUnusedOne() {
        DottieFeatureUse.forgetPendingMarks()
        DottieFeatureUse.markStart(.meetingMinutes, amount: 10)
        DottieFeatureUse.markStart(.meetingMinutes, amount: 12)
        DottieFeatureUse.markStart(.voiceAsks)
        #expect(DottieFeatureUse.takeHeaderValue(forCostCategory: "meetings") == "meeting_minutes=12")
        #expect(DottieFeatureUse.takeHeaderValue(forCostCategory: "meetings") == nil)
        #expect(DottieFeatureUse.takeHeaderValue(forCostCategory: "voice") == "voice_asks")
        DottieFeatureUse.forgetPendingMarks()
    }

    @Test func picturesNeverReachTheWorker() {
        #expect(DottieFeatureUse.Kind.pictures.costCategories.isEmpty)
        for kind in DottieFeatureUse.Kind.allCases where kind != .pictures {
            #expect(!kind.costCategories.isEmpty)
            for category in kind.costCategories {
                #expect(DottieCostCategory.filesByCategory[category] != nil)
            }
        }
    }

    @Test func theBudgetBarIsAPercentage() {
        #expect(DottieFeatureUse.budgetPercent(used: 0, limit: 13) == 0)
        #expect(DottieFeatureUse.budgetPercent(used: 6.5, limit: 13) == 50)
        #expect(DottieFeatureUse.budgetPercent(used: 0.999, limit: 1) == 99)
        #expect(DottieFeatureUse.budgetPercent(used: 2, limit: 1) == 100)
        #expect(DottieFeatureUse.budgetPercent(used: 0, limit: 0) == 100)
        #expect(DottieFeatureUse.budgetPercent(used: 5, limit: nil) == nil)
    }

    @Test func aSpentBudgetSaysSoWithoutDollars() {
        #expect(DottieFeatureUse.budgetRefusalMessage(used: 0.99, limit: 1, planName: nil) == nil)
        #expect(DottieFeatureUse.budgetRefusalMessage(used: 30, limit: nil, planName: "Max") == nil)
        let message = DottieFeatureUse.budgetRefusalMessage(used: 1, limit: 1, planName: nil)
        #expect(message == "You've used all of this month's Dottie. Pick a plan for more, or it starts over next month.")
        #expect(message?.contains("$") == false)
        #expect(DottieFeatureUse.budgetRefusalMessage(used: 13, limit: 13, planName: "Pro") == "You've used all of this month's Dottie on the Pro plan. Upgrade for more, or it starts over next month.")
        #expect(DottieFeatureUse.budgetRefusalMessage(used: 325, limit: 325, planName: "Control") == "You've used all of this month's Dottie on the Control plan. It starts over next month.")
        #expect(DottieFeatureUse.budgetName == "budget")
    }
}
