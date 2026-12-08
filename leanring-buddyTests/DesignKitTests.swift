//
//  DesignKitTests.swift
//  leanring-buddyTests
//
//  The revamp's pure parts (design/README.md step 1): which logo a new Dot
//  wears and its default name, and how full the plan badge's usage meter is.
//

import Darwin
import Foundation
import Testing
@testable import Dottie

@MainActor
struct DesignKitTests {
    @Test func thereAreAThousandLogos() {
        #expect(DottieDotIdentity.uniqueIdentityCount == 1000)
        #expect(DottieDotIdentity.colourFamilyNames.count == 10)
    }

    @Test func outOfRangeShapesAndFamiliesWrapAround() {
        let wrappedIdentity = DottieDotIdentity(shapeIndex: 23, colourFamilyIndex: -1)
        #expect(wrappedIdentity.shapeIndex == 3)
        #expect(wrappedIdentity.colourFamilyIndex == 9)
    }

    @Test func tonesStayBetweenOneAndFive() {
        #expect(DottieDotIdentity(shapeIndex: 0, colourFamilyIndex: 0, tone: 0).tone == 1)
        #expect(DottieDotIdentity(shapeIndex: 0, colourFamilyIndex: 0, tone: 9).tone == 5)
        #expect(DottieDotIdentity(shapeIndex: 0, colourFamilyIndex: 0).tone == DottieDotIdentity.defaultTone)
    }

    @Test func defaultNamesSayTheShapeNumberColourAndTone() {
        #expect(DottieDotIdentity(shapeIndex: 2, colourFamilyIndex: 4).defaultName == "Bouba-03 Mint 3")
        #expect(DottieDotIdentity(shapeIndex: 16, colourFamilyIndex: 0).defaultName == "Kiki-07 Coral 3")
        #expect(DottieDotIdentity(shapeIndex: 19, colourFamilyIndex: 9, tone: 5).defaultName == "Kiki-10 Pink 5")
    }

    @Test func roundShapesComeFirst() {
        #expect(DottieDotIdentity(shapeIndex: 9, colourFamilyIndex: 0).isRoundShape)
        #expect(!DottieDotIdentity(shapeIndex: 10, colourFamilyIndex: 0).isRoundShape)
    }

    @Test func theFirstDotGetsTheFirstShapeAndColour() {
        #expect(DottieDotIdentity.forNewDot(runningIdentities: []) == DottieDotIdentity(shapeIndex: 0, colourFamilyIndex: 0))
    }

    @Test func aNewDotGetsTheLeastUsedShapeAndFamily() {
        let runningIdentities = [
            DottieDotIdentity(shapeIndex: 0, colourFamilyIndex: 0),
            DottieDotIdentity(shapeIndex: 1, colourFamilyIndex: 1),
        ]
        let newIdentity = DottieDotIdentity.forNewDot(runningIdentities: runningIdentities)
        #expect(newIdentity.shapeIndex == 2)
        #expect(newIdentity.colourFamilyIndex == 2)
    }

    @Test func noTwoRunningDotsShareALogoUntilAllThousandRun() {
        var runningIdentities: [DottieDotIdentity] = []
        for _ in 0..<DottieDotIdentity.uniqueIdentityCount {
            runningIdentities.append(DottieDotIdentity.forNewDot(runningIdentities: runningIdentities))
        }
        #expect(Set(runningIdentities).count == DottieDotIdentity.uniqueIdentityCount)
    }

    @Test func neighboursLookDifferentForTheFirstTen() {
        var runningIdentities: [DottieDotIdentity] = []
        for _ in 0..<10 {
            runningIdentities.append(DottieDotIdentity.forNewDot(runningIdentities: runningIdentities))
        }
        #expect(Set(runningIdentities.map(\.shapeIndex)).count == 10)
        #expect(Set(runningIdentities.map(\.colourFamilyIndex)).count == 10)
    }

    @Test func withAllThousandRunningALogoIsReused() {
        var allIdentities: [DottieDotIdentity] = []
        for shapeIndex in 0..<DottieDotIdentity.shapeCount {
            for colourFamilyIndex in 0..<DottieDotIdentity.colourFamilyNames.count {
                for tone in 1...DottieDotIdentity.toneCount {
                    allIdentities.append(DottieDotIdentity(shapeIndex: shapeIndex, colourFamilyIndex: colourFamilyIndex, tone: tone))
                }
            }
        }
        let reusedIdentity = DottieDotIdentity.forNewDot(runningIdentities: allIdentities)
        #expect(reusedIdentity == DottieDotIdentity(shapeIndex: 0, colourFamilyIndex: 0))
    }

    @Test func anIdentitySurvivesSavingAndLoading() throws {
        let originalIdentity = DottieDotIdentity(shapeIndex: 14, colourFamilyIndex: 7, tone: 2)
        let encodedIdentity = try JSONEncoder().encode(originalIdentity)
        let decodedIdentity = try JSONDecoder().decode(DottieDotIdentity.self, from: encodedIdentity)
        #expect(decodedIdentity == originalIdentity)
    }

    @Test func theMeterTurnsAmberAtEightyPercentAndRedAtTheLimit() {
        #expect(DottieUsageMeterLevel.level(usedCount: 0, allowedCount: 200) == .comfortable)
        #expect(DottieUsageMeterLevel.level(usedCount: 159, allowedCount: 200) == .comfortable)
        #expect(DottieUsageMeterLevel.level(usedCount: 160, allowedCount: 200) == .nearLimit)
        #expect(DottieUsageMeterLevel.level(usedCount: 200, allowedCount: 200) == .atLimit)
        #expect(DottieUsageMeterLevel.level(usedCount: 250, allowedCount: 200) == .atLimit)
        #expect(DottieUsageMeterLevel.level(usedCount: 0, allowedCount: 0) == .atLimit)
    }

    @Test func theMeterFillsBetweenEmptyAndFull() {
        #expect(DottieUsageMeterLevel.filledFraction(usedCount: 50, allowedCount: 200) == 0.25)
        #expect(DottieUsageMeterLevel.filledFraction(usedCount: 300, allowedCount: 200) == 1)
        #expect(DottieUsageMeterLevel.filledFraction(usedCount: -5, allowedCount: 200) == 0)
        #expect(DottieUsageMeterLevel.filledFraction(usedCount: 3, allowedCount: 0) == 1)
    }

    /// Picking a logo runs when a Dot is made, on the main thread; with 100
    /// Dots running it must stay well under a frame. Timed in this thread's
    /// CPU time so a busy CI machine doesn't fail it.
    @Test func pickingALogoIsQuick() {
        var runningIdentities: [DottieDotIdentity] = []
        for _ in 0..<100 {
            runningIdentities.append(DottieDotIdentity.forNewDot(runningIdentities: runningIdentities))
        }
        var roundNanoseconds: [UInt64] = []
        for _ in 0..<7 {
            let startNanoseconds = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
            for _ in 0..<100 {
                _ = DottieDotIdentity.forNewDot(runningIdentities: runningIdentities)
            }
            roundNanoseconds.append(clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) - startNanoseconds)
        }
        let medianRoundNanoseconds = roundNanoseconds.sorted()[roundNanoseconds.count / 2]
        let millisecondsPerPick = Double(medianRoundNanoseconds) / 100 / 1_000_000
        #expect(millisecondsPerPick < 5)
    }
}
