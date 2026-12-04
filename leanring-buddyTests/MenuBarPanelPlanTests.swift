//
//  MenuBarPanelPlanTests.swift
//  leanring-buddyTests
//
//  The revamp's menu bar panel (design/README.md step 6): the status under
//  Dottie's name, which permission the banner names first, and the Dots
//  row's line.
//

import Darwin
import Foundation
import Testing
@testable import Dottie

@MainActor
struct MenuBarPanelPlanTests {
    // MARK: - Status

    @Test func settingUpComesBeforeEverythingElse() {
        let status = MenuBarPanelPlan.status(hasCompletedOnboarding: false, allPermissionsGranted: false, isOnline: false, voiceActivity: .listening)
        #expect(status == MenuBarPanelPlan.Status(text: "Getting set up", light: .needsYou))
    }

    @Test func aMissingPermissionComesBeforeOfflineAndTalking() {
        let status = MenuBarPanelPlan.status(hasCompletedOnboarding: true, allPermissionsGranted: false, isOnline: false, voiceActivity: .speaking)
        #expect(status.text == "Ready, with one thing off")
        #expect(status.light == .needsYou)
    }

    @Test func whatSheIsDoingShowsEvenWhenOffline() {
        #expect(MenuBarPanelPlan.status(hasCompletedOnboarding: true, allPermissionsGranted: true, isOnline: false, voiceActivity: .listening).text == "Listening\u{2026}")
        #expect(MenuBarPanelPlan.status(hasCompletedOnboarding: true, allPermissionsGranted: true, isOnline: true, voiceActivity: .thinking).text == "Thinking\u{2026}")
        let speaking = MenuBarPanelPlan.status(hasCompletedOnboarding: true, allPermissionsGranted: true, isOnline: true, voiceActivity: .speaking)
        #expect(speaking == MenuBarPanelPlan.Status(text: "Talking", light: .busy))
    }

    @Test func idleIsReadyOnlineAndOfflineWithoutInternet() {
        #expect(MenuBarPanelPlan.status(hasCompletedOnboarding: true, allPermissionsGranted: true, isOnline: true, voiceActivity: .idle)
                == MenuBarPanelPlan.Status(text: "Ready", light: .ready))
        #expect(MenuBarPanelPlan.status(hasCompletedOnboarding: true, allPermissionsGranted: true, isOnline: false, voiceActivity: .idle)
                == MenuBarPanelPlan.Status(text: "Offline", light: .off))
        #expect(MenuBarPanelPlan.offlineBannerText.hasPrefix("Offline."))
    }

    // MARK: - Missing permission

    @Test func theBannerNamesTheMostNeededPermissionFirst() {
        let noneGranted = MenuBarPanelPlan.firstMissingPermission(hasMicrophone: false, hasScreenRecording: false, hasScreenContent: false, hasAccessibility: false)
        #expect(noneGranted?.title == "The microphone is off")
        let onlyMicrophone = MenuBarPanelPlan.firstMissingPermission(hasMicrophone: true, hasScreenRecording: false, hasScreenContent: false, hasAccessibility: false)
        #expect(onlyMicrophone?.title == "Screen Recording is off")
        let noAccessibility = MenuBarPanelPlan.firstMissingPermission(hasMicrophone: true, hasScreenRecording: true, hasScreenContent: false, hasAccessibility: false)
        #expect(noAccessibility?.title == "Accessibility is off")
        let noScreenContent = MenuBarPanelPlan.firstMissingPermission(hasMicrophone: true, hasScreenRecording: true, hasScreenContent: false, hasAccessibility: true)
        #expect(noScreenContent?.title == "Screen sharing is off")
        #expect(MenuBarPanelPlan.firstMissingPermission(hasMicrophone: true, hasScreenRecording: true, hasScreenContent: true, hasAccessibility: true) == nil)
    }

    @Test func everyBannerSaysWhatSheCantDo() {
        let flagCombinations: [(Bool, Bool, Bool, Bool)] = [(false, true, true, true), (true, false, true, true), (true, true, true, false), (true, true, false, true)]
        for (hasMicrophone, hasScreenRecording, hasScreenContent, hasAccessibility) in flagCombinations {
            let missingPermission = MenuBarPanelPlan.firstMissingPermission(hasMicrophone: hasMicrophone, hasScreenRecording: hasScreenRecording,
                                                                            hasScreenContent: hasScreenContent, hasAccessibility: hasAccessibility)
            #expect(missingPermission?.explanation.hasPrefix("I can\u{2019}t") == true)
        }
    }

    // MARK: - Dots line

    @Test func theDotsLineReadsNaturally() {
        #expect(MenuBarPanelPlan.dotsLine(workingCount: 0, needingYouCount: 0) == "No Dots working")
        #expect(MenuBarPanelPlan.dotsLine(workingCount: 1, needingYouCount: 0) == "1 Dot working")
        #expect(MenuBarPanelPlan.dotsLine(workingCount: 3, needingYouCount: 0) == "3 Dots working")
        #expect(MenuBarPanelPlan.dotsLine(workingCount: 3, needingYouCount: 1) == "1 Dot needs you")
        #expect(MenuBarPanelPlan.dotsLine(workingCount: 0, needingYouCount: 2) == "2 Dots need you")
    }

    // MARK: - Speed

    /// The panel works out its status on every redraw while Dottie listens.
    /// Timed in this thread's CPU time.
    @Test func workingOutThePanelIsQuick() {
        var roundNanoseconds: [UInt64] = []
        for _ in 0..<5 {
            let startNanoseconds = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
            for index in 0..<10_000 {
                _ = MenuBarPanelPlan.status(hasCompletedOnboarding: true, allPermissionsGranted: index % 7 != 0,
                                            isOnline: index % 3 != 0, voiceActivity: .idle)
                _ = MenuBarPanelPlan.firstMissingPermission(hasMicrophone: true, hasScreenRecording: index % 2 == 0,
                                                            hasScreenContent: true, hasAccessibility: true)
                _ = MenuBarPanelPlan.dotsLine(workingCount: index % 5, needingYouCount: index % 4 == 0 ? 1 : 0)
            }
            roundNanoseconds.append(clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) - startNanoseconds)
        }
        let medianMilliseconds = Double(roundNanoseconds.sorted()[roundNanoseconds.count / 2]) / 1_000_000
        #expect(medianMilliseconds < 100)
    }
}
