//
//  FirstRunPlanTests.swift
//  leanring-buddyTests
//
//  The revamp's first run (design/README.md step 8, flow A): the pages in
//  order, the five must-have permissions and which the Allow button asks
//  for next, the reopen notice before Screen Recording, picking up after
//  macOS reopens Dottie, and the talk shortcut's key caps. Also the notes
//  board's page styles and saved status from step 7.
//

import Darwin
import Foundation
import Testing
@testable import Dottie

@MainActor
struct FirstRunPlanTests {
    private typealias Permission = DottieFirstRunPlan.MustHavePermission

    // MARK: - Pages

    @Test func thePagesGoInTheDesignsOrder() {
        #expect(DottieFirstRunPlan.page(after: .plans) == .welcome)
        #expect(DottieFirstRunPlan.page(after: .welcome) == .permissions)
        #expect(DottieFirstRunPlan.page(after: .permissions) == .voice)
        #expect(DottieFirstRunPlan.page(after: .reopenNotice) == .permissions)
        #expect(DottieFirstRunPlan.page(after: .voice) == .sayHi)
        #expect(DottieFirstRunPlan.page(after: .sayHi) == nil)
    }

    @Test func firstRunPicksUpWhereItWasButNeverOnTheReopenPage() {
        #expect(DottieFirstRunPlan.startPage(savedPageName: nil) == .plans)
        #expect(DottieFirstRunPlan.startPage(savedPageName: "not-a-page") == .plans)
        #expect(DottieFirstRunPlan.startPage(savedPageName: "welcome") == .welcome)
        #expect(!DottieFirstRunPlan.skipsPlansPage(plan: .free))
        #expect(DottieFirstRunPlan.skipsPlansPage(plan: .pro))
        #expect(DottieFirstRunPlan.skipsPlansPage(plan: .control))
        #expect(DottieFirstRunPlan.startPage(savedPageName: "voice") == .voice)
        #expect(DottieFirstRunPlan.startPage(savedPageName: "reopenNotice") == .permissions)
    }

    // MARK: - Permissions

    @Test func theFiveMustHavesEachSayWhyTheyreAsked() {
        #expect(Permission.allCases.map(\.title) == ["Accessibility", "Screen Recording", "Microphone", "Speech Recognition", "Input Monitoring"])
        for permission in Permission.allCases {
            #expect(permission.reason.hasPrefix("To ") || permission.reason.hasPrefix("For "))
        }
    }

    @Test func everyMustHaveIsOneDottiePermissionsKnows() {
        for permission in Permission.allCases {
            #expect(DottiePermissions.Kind(rawValue: permission.rawValue) != nil, "\(permission.rawValue) has no DottiePermissions kind")
        }
    }

    @Test func allowAsksForTheFirstOneStillOff() {
        #expect(DottieFirstRunPlan.nextPermissionToAsk(allowed: []) == .accessibility)
        #expect(DottieFirstRunPlan.nextPermissionToAsk(allowed: [.accessibility]) == .screenRecording)
        #expect(DottieFirstRunPlan.nextPermissionToAsk(allowed: [.accessibility, .screenRecording, .speechRecognition]) == .microphone)
        #expect(DottieFirstRunPlan.nextPermissionToAsk(allowed: Set(Permission.allCases)) == nil)
    }

    @Test func theAllowButtonSaysFirstThenNextThenGoesAway() {
        #expect(DottieFirstRunPlan.allowButtonTitle(allowed: []) == "Allow the first one")
        #expect(DottieFirstRunPlan.allowButtonTitle(allowed: [.accessibility]) == "Allow the next one")
        #expect(DottieFirstRunPlan.allowButtonTitle(allowed: Set(Permission.allCases)) == nil)
    }

    @Test func theReopenNoticeComesOnceRightBeforeScreenRecording() {
        #expect(DottieFirstRunPlan.pageForAllowing(allowed: [], hasSeenReopenNotice: false) == .permissions)
        #expect(DottieFirstRunPlan.pageForAllowing(allowed: [.accessibility], hasSeenReopenNotice: false) == .reopenNotice)
        #expect(DottieFirstRunPlan.pageForAllowing(allowed: [.accessibility], hasSeenReopenNotice: true) == .permissions)
        #expect(DottieFirstRunPlan.pageForAllowing(allowed: [.accessibility, .screenRecording], hasSeenReopenNotice: false) == .permissions)
    }

    // MARK: - Say hi

    @Test func shortcutKeysReadAsTheDesignsKeyCaps() {
        #expect(DottieFirstRunPlan.keyCapTitle(forLabel: "ctrl") == "\u{2303} control")
        #expect(DottieFirstRunPlan.keyCapTitle(forLabel: "option") == "\u{2325} option")
        #expect(DottieFirstRunPlan.keyCapTitle(forLabel: "right option") == "\u{2325} right option")
        #expect(DottieFirstRunPlan.keyCapTitle(forLabel: "cmd") == "\u{2318} command")
        #expect(DottieFirstRunPlan.keyCapTitle(forLabel: "fn") == "fn")
        #expect(DottieFirstRunPlan.keyCapTitle(forLabel: "Space") == "Space")
    }

    @Test func theDefaultTalkShortcutShowsTwoKeyCaps() {
        let keyCapTitles = ClickyHotkey.defaultTalk.keyCapsuleLabels.map(DottieFirstRunPlan.keyCapTitle(forLabel:))
        #expect(keyCapTitles == ["\u{2303} control", "\u{2325} option"])
    }

    // MARK: - Notes board page (step 7)

    @Test func theNotesPageStaysDarkUntilAStyleIsPicked() throws {
        let defaults = try #require(UserDefaults(suiteName: "FirstRunPlanTests.notesPage"))
        defaults.removePersistentDomain(forName: "FirstRunPlanTests.notesPage")
        #expect(DottieNotesPagePlan.pageStyle(in: defaults) == .dark)
        DottieNotesPagePlan.choosePageStyle(.white, in: defaults)
        #expect(DottieNotesPagePlan.pageStyle(in: defaults) == .white)
        defaults.set("sepia", forKey: DottieNotesPagePlan.pageStyleDefaultsKey)
        #expect(DottieNotesPagePlan.pageStyle(in: defaults) == .dark)
    }

    @Test func eachPageStyleReadsOnItsOwnPaper() {
        #expect(DottieNotesPagePlan.PageStyle.white.backgroundHex == 0xFFFFFF)
        #expect(DottieNotesPagePlan.PageStyle.white.primaryTextHex == 0x1D1D1F)
        #expect(DottieNotesPagePlan.PageStyle.dark.primaryTextHex != DottieNotesPagePlan.PageStyle.dark.backgroundHex)
        #expect(DottieNotesPagePlan.PageStyle.allCases.map(\.title) == ["Dark page", "White page"])
    }

    @Test func theTitleBarSaysWritingThenSaved() {
        #expect(DottieNotesPagePlan.savedStatusText(hasSavedFile: false, isWriting: false) == nil)
        #expect(DottieNotesPagePlan.savedStatusText(hasSavedFile: false, isWriting: true) == "Writing\u{2026}")
        #expect(DottieNotesPagePlan.savedStatusText(hasSavedFile: true, isWriting: true) == "Writing\u{2026}")
        #expect(DottieNotesPagePlan.savedStatusText(hasSavedFile: true, isWriting: false) == "Saved to Notes")
    }

    // MARK: - Speed

    /// The permissions page works out its rows and button every second
    /// while it's up. Timed in this thread's CPU time.
    @Test func workingOutThePermissionsPageIsQuick() {
        let allowedSets: [Set<Permission>] = [[], [.accessibility], [.accessibility, .screenRecording], Set(Permission.allCases)]
        var roundNanoseconds: [UInt64] = []
        for _ in 0..<5 {
            let startNanoseconds = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
            for index in 0..<5_000 {
                let allowed = allowedSets[index % allowedSets.count]
                _ = DottieFirstRunPlan.allowButtonTitle(allowed: allowed)
                _ = DottieFirstRunPlan.pageForAllowing(allowed: allowed, hasSeenReopenNotice: index % 2 == 0)
            }
            roundNanoseconds.append(clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) - startNanoseconds)
        }
        let medianMilliseconds = Double(roundNanoseconds.sorted()[roundNanoseconds.count / 2]) / 1_000_000
        #expect(medianMilliseconds < 100)
    }
}
