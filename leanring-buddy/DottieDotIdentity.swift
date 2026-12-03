//
//  DottieDotIdentity.swift
//  leanring-buddy
//
//  Which logo a Dot wears in the revamp (design/brief.md §5): one of 20
//  shapes (10 round "bouba", 10 sharp "kiki") and one of 50 colours (10
//  families × 5 tones), 1,000 logos in all, which is also how many Dots
//  can run at once. Its default name is the shape, its number and the
//  colour ("Kiki-07 Coral 3"). A new Dot gets the shape and colour family
//  least used among the running ones, so neighbours in the dock look
//  different. Foundation only, so it can be unit tested.
//

import Foundation

struct DottieDotIdentity: Codable, Equatable, Hashable, Sendable {
    static let shapeCount = 20
    static let roundShapeCount = 10
    static let colourFamilyNames = ["Coral", "Amber", "Lemon", "Lime", "Mint", "Teal", "Sky", "Indigo", "Violet", "Pink"]
    static let toneCount = 5
    /// Glyphs on the dark tile use tone 3 unless a Dot picks another.
    static let defaultTone = 3
    static let uniqueIdentityCount = shapeCount * colourFamilyNames.count * toneCount

    /// 0-19: 0-9 are the round (bouba) shapes, 10-19 the sharp (kiki) ones.
    let shapeIndex: Int
    /// 0-9, an index into `colourFamilyNames` (and `DotPalette.all`).
    let colourFamilyIndex: Int
    /// 1 (lightest) to 5 (deepest).
    let tone: Int

    init(shapeIndex: Int, colourFamilyIndex: Int, tone: Int = DottieDotIdentity.defaultTone) {
        self.shapeIndex = Self.wrapped(shapeIndex, count: Self.shapeCount)
        self.colourFamilyIndex = Self.wrapped(colourFamilyIndex, count: Self.colourFamilyNames.count)
        self.tone = min(max(tone, 1), Self.toneCount)
    }

    var isRoundShape: Bool { shapeIndex < Self.roundShapeCount }

    /// 1-10 within its group: B1 is the circle, K1 the star.
    var numberWithinShapeGroup: Int { shapeIndex % Self.roundShapeCount + 1 }

    var colourFamilyName: String { Self.colourFamilyNames[colourFamilyIndex] }

    /// "Bouba-03 Mint 3", "Kiki-07 Coral 3". Users can rename a Dot; this is the default.
    var defaultName: String {
        let shapeGroupName = isRoundShape ? "Bouba" : "Kiki"
        let paddedNumber = numberWithinShapeGroup < 10 ? "0\(numberWithinShapeGroup)" : "\(numberWithinShapeGroup)"
        return "\(shapeGroupName)-\(paddedNumber) \(colourFamilyName) \(tone)"
    }

    /// The logo for a new Dot: the shape least used among the running Dots,
    /// then the colour family least used, then the tone least used with
    /// that shape and family, so no two running Dots share a logo while
    /// fewer than 1,000 run. Ties go to the lowest index.
    static func forNewDot(runningIdentities: [DottieDotIdentity]) -> DottieDotIdentity {
        var shapeUseCounts = [Int](repeating: 0, count: shapeCount)
        var familyUseCounts = [Int](repeating: 0, count: colourFamilyNames.count)
        for runningIdentity in runningIdentities {
            shapeUseCounts[runningIdentity.shapeIndex] += 1
            familyUseCounts[runningIdentity.colourFamilyIndex] += 1
        }
        let takenIdentities = Set(runningIdentities)
        let shapesLeastUsedFirst = indicesLeastUsedFirst(shapeUseCounts)
        let familiesLeastUsedFirst = indicesLeastUsedFirst(familyUseCounts)
        let tonesDefaultFirst = [defaultTone] + (1...toneCount).filter { $0 != defaultTone }
        for shapeIndex in shapesLeastUsedFirst {
            for colourFamilyIndex in familiesLeastUsedFirst {
                for tone in tonesDefaultFirst {
                    let candidateIdentity = DottieDotIdentity(shapeIndex: shapeIndex, colourFamilyIndex: colourFamilyIndex, tone: tone)
                    if !takenIdentities.contains(candidateIdentity) { return candidateIdentity }
                }
            }
        }
        // All 1,000 are running: reuse the least used shape and family.
        return DottieDotIdentity(shapeIndex: shapesLeastUsedFirst[0], colourFamilyIndex: familiesLeastUsedFirst[0])
    }

    private static func indicesLeastUsedFirst(_ useCounts: [Int]) -> [Int] {
        useCounts.indices.sorted { firstIndex, secondIndex in
            if useCounts[firstIndex] != useCounts[secondIndex] { return useCounts[firstIndex] < useCounts[secondIndex] }
            return firstIndex < secondIndex
        }
    }

    private static func wrapped(_ index: Int, count: Int) -> Int {
        ((index % count) + count) % count
    }
}

/// What the usage meter on the plan badge shows (design/figma-builder/src/98c-components.js).
enum DottieUsageMeterLevel: Equatable, Sendable {
    case comfortable
    case nearLimit
    case atLimit

    /// Near the limit from 80% used, at it once everything is used.
    static func level(usedCount: Int, allowedCount: Int) -> DottieUsageMeterLevel {
        guard allowedCount > 0 else { return .atLimit }
        if usedCount >= allowedCount { return .atLimit }
        if Double(usedCount) / Double(allowedCount) >= 0.8 { return .nearLimit }
        return .comfortable
    }

    /// How much of the meter is filled, 0 to 1.
    static func filledFraction(usedCount: Int, allowedCount: Int) -> Double {
        guard allowedCount > 0 else { return 1 }
        return min(max(Double(usedCount) / Double(allowedCount), 0), 1)
    }
}
