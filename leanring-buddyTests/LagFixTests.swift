//
//  LagFixTests.swift
//  leanring-buddyTests
//
//  Wasee (18 Dec): Dottie got very laggy. Home → Conversation drew all 200
//  saved exchanges up front, the mic level redrew every window watching
//  the companion 40 times a second, and app memory walked the browser's
//  window on the main thread every 3 seconds. These check the pure parts of
//  the fixes.
//

import Combine
import Foundation
import Testing
@testable import Dottie

@MainActor
struct LagFixTests {
    private static let now = Date(timeIntervalSince1970: 1_797_000_000)

    private static func entries(count: Int) -> [ConversationEntry] {
        (0..<count).map { index in
            ConversationEntry(id: UUID(), createdAt: now.addingTimeInterval(Double(index) * 60), inputKind: .typed,
                              userText: "ask \(index)", clickyText: "answer \(index)")
        }
    }

    // MARK: Conversation draws the newest messages

    @Test func theThreadDrawsOnlyTheNewestMessagesAtFirst() {
        let savedEntries = Self.entries(count: 200)
        let drawn = ConversationPageLayout.entriesToDraw(savedEntries, matching: "",
                                                         shownCount: ConversationPageLayout.newestEntriesShownAtFirst)
        #expect(drawn.entries.count == ConversationPageLayout.newestEntriesShownAtFirst)
        #expect(drawn.entries.last?.userText == "ask 199")
        #expect(drawn.entries.first?.userText == "ask 160")
        #expect(drawn.hiddenEarlierCount == 160)
    }

    @Test func showingEarlierMessagesAddsOlderOnesInOrder() {
        let savedEntries = Self.entries(count: 100)
        let shownCount = ConversationPageLayout.newestEntriesShownAtFirst + ConversationPageLayout.earlierEntriesShownPerClick
        let drawn = ConversationPageLayout.entriesToDraw(savedEntries, matching: "", shownCount: shownCount)
        #expect(drawn.entries.map(\.userText) == savedEntries.suffix(shownCount).map(\.userText))
        #expect(drawn.hiddenEarlierCount == 100 - shownCount)
    }

    @Test func aShortConversationIsDrawnWhole() {
        let savedEntries = Self.entries(count: 5)
        let drawn = ConversationPageLayout.entriesToDraw(savedEntries, matching: "", shownCount: 40)
        #expect(drawn.entries.count == 5)
        #expect(drawn.hiddenEarlierCount == 0)
    }

    @Test func anEmptyConversationDrawsNothing() {
        let drawn = ConversationPageLayout.entriesToDraw([], matching: "", shownCount: 40)
        #expect(drawn.entries.isEmpty)
        #expect(drawn.hiddenEarlierCount == 0)
    }

    @Test func aNegativeCountDrawsNothingAndHidesEverything() {
        let drawn = ConversationPageLayout.entriesToDraw(Self.entries(count: 3), matching: "", shownCount: -4)
        #expect(drawn.entries.isEmpty)
        #expect(drawn.hiddenEarlierCount == 3)
    }

    @Test func searchingShowsEveryMatchEvenOldOnes() {
        var savedEntries = Self.entries(count: 200)
        // Three old messages talk about zebras; the newest 40 don't.
        for zebraIndex in [3, 50, 120] {
            let oldEntry = savedEntries[zebraIndex]
            savedEntries[zebraIndex] = ConversationEntry(id: oldEntry.id, createdAt: oldEntry.createdAt, inputKind: .typed,
                                                         userText: "tell me about zebras", clickyText: "stripes")
        }
        let drawn = ConversationPageLayout.entriesToDraw(savedEntries, matching: "zebras", shownCount: 40)
        let drawnIDs = drawn.entries.map(\.id)
        let zebraIDs = [savedEntries[3].id, savedEntries[50].id, savedEntries[120].id]
        #expect(drawnIDs == zebraIDs)
        #expect(drawn.hiddenEarlierCount == 0)
    }

    @Test func spacesAloneAreNotASearch() {
        let drawn = ConversationPageLayout.entriesToDraw(Self.entries(count: 100), matching: "   ", shownCount: 40)
        #expect(drawn.entries.count == 40)
        #expect(drawn.hiddenEarlierCount == 60)
    }

    // MARK: The mic level has its own small object

    @Test func theMeterTellsWatchersOnlyWhenTheLevelChanges() {
        let meter = DottieAudioLevelMeter()
        var changeCount = 0
        let subscription = meter.objectWillChange.sink { changeCount += 1 }
        meter.update(to: 0)
        meter.update(to: 0.4)
        meter.update(to: 0.4)
        meter.update(to: 0.1)
        #expect(changeCount == 2)
        #expect(meter.level == 0.1)
        subscription.cancel()
    }

    @Test func theMicLevelNoLongerRedrawsTheWholeNotch() {
        let notchPresenter = NotchPresenter()
        var islandChangeCount = 0
        var meterChangeCount = 0
        let islandSubscription = notchPresenter.objectWillChange.sink { islandChangeCount += 1 }
        let meterSubscription = notchPresenter.audioLevelMeter.objectWillChange.sink { meterChangeCount += 1 }
        for step in 1...40 { notchPresenter.audioPowerLevel = CGFloat(step) / 40 }
        #expect(islandChangeCount == 0)
        #expect(meterChangeCount == 40)
        #expect(notchPresenter.audioPowerLevel == 1)
        islandSubscription.cancel()
        meterSubscription.cancel()
    }

    // MARK: App memory reuses its last read of the front site

    @Test func sameAppAndTitleSoonAfterReusesTheRead() {
        #expect(DottieAppMemoryPlan.canReuseFrontSiteRead(
            previousProcessIdentifier: 42, previousWindowTitle: "Inbox - Gmail", previousReadAt: Self.now,
            processIdentifier: 42, windowTitle: "Inbox - Gmail", now: Self.now.addingTimeInterval(3)))
    }

    @Test func aNewTitleReadsAgain() {
        #expect(!DottieAppMemoryPlan.canReuseFrontSiteRead(
            previousProcessIdentifier: 42, previousWindowTitle: "Inbox - Gmail", previousReadAt: Self.now,
            processIdentifier: 42, windowTitle: "YouTube", now: Self.now.addingTimeInterval(3)))
    }

    @Test func anotherAppReadsAgain() {
        #expect(!DottieAppMemoryPlan.canReuseFrontSiteRead(
            previousProcessIdentifier: 42, previousWindowTitle: "Untitled", previousReadAt: Self.now,
            processIdentifier: 43, windowTitle: "Untitled", now: Self.now.addingTimeInterval(1)))
    }

    @Test func anOldReadIsDoneAgain() {
        let justTooLate = Self.now.addingTimeInterval(DottieAppMemoryPlan.frontSiteReuseSeconds)
        #expect(!DottieAppMemoryPlan.canReuseFrontSiteRead(
            previousProcessIdentifier: 42, previousWindowTitle: "Inbox", previousReadAt: Self.now,
            processIdentifier: 42, windowTitle: "Inbox", now: justTooLate))
    }

    @Test func noEarlierReadOrAClockThatWentBackReadsAgain() {
        #expect(!DottieAppMemoryPlan.canReuseFrontSiteRead(
            previousProcessIdentifier: nil, previousWindowTitle: nil, previousReadAt: nil,
            processIdentifier: 42, windowTitle: nil, now: Self.now))
        #expect(!DottieAppMemoryPlan.canReuseFrontSiteRead(
            previousProcessIdentifier: 42, previousWindowTitle: "Inbox", previousReadAt: Self.now,
            processIdentifier: 42, windowTitle: "Inbox", now: Self.now.addingTimeInterval(-5)))
    }

    @Test func aWindowWithNoTitleStillReusesWhileItHasNone() {
        #expect(DottieAppMemoryPlan.canReuseFrontSiteRead(
            previousProcessIdentifier: 7, previousWindowTitle: nil, previousReadAt: Self.now,
            processIdentifier: 7, windowTitle: nil, now: Self.now.addingTimeInterval(10)))
    }

    // MARK: Speed

    private func fastestMilliseconds(runCount: Int = 15, work: () -> Void) -> Double {
        let clock = ContinuousClock()
        var fastest = Double.greatestFiniteMagnitude
        for _ in 0..<runCount {
            let duration = clock.measure(work)
            let milliseconds = Double(duration.components.seconds) * 1000 + Double(duration.components.attoseconds) / 1e15
            fastest = min(fastest, milliseconds)
        }
        return fastest
    }

    @Test func pickingTheMessagesToDrawStaysQuick() {
        let savedEntries = Self.entries(count: 200)
        let milliseconds = fastestMilliseconds {
            for _ in 0..<100 {
                _ = ConversationPageLayout.entriesToDraw(savedEntries, matching: "", shownCount: 40)
            }
        }
        #expect(milliseconds < 20)
    }

    @Test func checkingTheFrontSiteReadAThousandTimesStaysQuick() {
        let milliseconds = fastestMilliseconds {
            for step in 0..<1000 {
                _ = DottieAppMemoryPlan.canReuseFrontSiteRead(
                    previousProcessIdentifier: 42, previousWindowTitle: "Inbox", previousReadAt: Self.now,
                    processIdentifier: 42, windowTitle: step.isMultiple(of: 2) ? "Inbox" : "Sent", now: Self.now)
            }
        }
        #expect(milliseconds < 5)
    }
}
