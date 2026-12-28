//
//  BackgroundInputTests.swift
//  leanring-buddyTests
//
//  Screen jobs working without moving the user's pointer: which way each
//  click is done (the control's own press, a text box's focus, a click sent
//  to the app, or the real pointer), and the setting.
//

import Foundation
import Testing
@testable import Dottie

struct BackgroundInputTests {
    private typealias Plan = DottieBackgroundInputPlan

    private func situation(roles: [String], offersPress: [Bool]) -> Plan.ClickSituation {
        var clickSituation = Plan.ClickSituation()
        clickSituation.rolesFromSpotUpwards = roles
        clickSituation.offersPressFromSpotUpwards = offersPress
        return clickSituation
    }

    @Test func aButtonIsPressedThroughAccessibility() {
        #expect(Plan.way(for: situation(roles: ["AXButton"], offersPress: [true])) == .pressControl)
    }

    @Test func wordsInsideALinkPressTheLinkAbove() {
        let clickSituation = situation(roles: ["AXStaticText", "AXGroup", "AXLink"], offersPress: [false, false, true])
        #expect(Plan.way(for: clickSituation) == .pressControl)
        #expect(Plan.pressLevel(rolesFromSpotUpwards: clickSituation.rolesFromSpotUpwards,
                                offersPressFromSpotUpwards: clickSituation.offersPressFromSpotUpwards) == 2)
    }

    @Test func aControlTooFarUpIsNotPressed() {
        let roles = ["AXStaticText", "AXGroup", "AXGroup", "AXGroup", "AXButton"]
        let clickSituation = situation(roles: roles, offersPress: [false, false, false, false, true])
        #expect(Plan.way(for: clickSituation) == .sendToApp)
        #expect(Plan.pressLevel(rolesFromSpotUpwards: roles, offersPressFromSpotUpwards: [false, false, false, false, true]) == nil)
    }

    @Test func aButtonWithoutPressIsSentToTheApp() {
        #expect(Plan.way(for: situation(roles: ["AXButton"], offersPress: [false])) == .sendToApp)
    }

    @Test func missingPressAnswersCountAsNo() {
        #expect(Plan.way(for: situation(roles: ["AXButton"], offersPress: [])) == .sendToApp)
    }

    @Test func aTextBoxUnderTheSpotIsFocused() {
        #expect(Plan.way(for: situation(roles: ["AXTextField"], offersPress: [false])) == .focusTextBox)
        #expect(Plan.way(for: situation(roles: ["AXSearchField"], offersPress: [false])) == .focusTextBox)
        #expect(Plan.way(for: situation(roles: ["AXTextArea"], offersPress: [false])) == .focusTextBox)
    }

    @Test func aTextBoxAboveTheSpotIsNotFocused() {
        #expect(Plan.way(for: situation(roles: ["AXStaticText", "AXTextField"], offersPress: [false, false])) == .sendToApp)
    }

    @Test func doubleAndRightClicksAreSentToTheApp() {
        var doubleClick = situation(roles: ["AXButton"], offersPress: [true])
        doubleClick.clickCount = 2
        #expect(Plan.way(for: doubleClick) == .sendToApp)
        var rightClick = situation(roles: ["AXButton"], offersPress: [true])
        rightClick.isRightClick = true
        #expect(Plan.way(for: rightClick) == .sendToApp)
    }

    @Test func anAppThatIgnoredSentClicksGetsTheRealPointer() {
        var clickSituation = situation(roles: ["AXGroup"], offersPress: [false])
        clickSituation.appNeedsRealPointer = true
        #expect(Plan.way(for: clickSituation) == .realPointer)
        // A real control is still pressed there.
        var buttonSituation = situation(roles: ["AXButton"], offersPress: [true])
        buttonSituation.appNeedsRealPointer = true
        #expect(Plan.way(for: buttonSituation) == .pressControl)
    }

    @Test func theRealPointerWhenTheSettingIsOff() {
        var clickSituation = situation(roles: ["AXButton"], offersPress: [true])
        clickSituation.isSettingOn = false
        #expect(Plan.way(for: clickSituation) == .realPointer)
    }

    @Test func theRealPointerOutsideAScreenJob() {
        var clickSituation = situation(roles: ["AXButton"], offersPress: [true])
        clickSituation.isScreenJobRunning = false
        #expect(Plan.way(for: clickSituation) == .realPointer)
    }

    @Test func theRealPointerGlidesFromAHoverMenu() {
        var clickSituation = situation(roles: ["AXMenuItem"], offersPress: [true])
        clickSituation.pointerRestsOnHoverSpot = true
        #expect(Plan.way(for: clickSituation) == .realPointer)
    }

    @Test func dottiesOwnWindowsAndEmptySpotsUseTheRealPointer() {
        var ownWindow = situation(roles: ["AXButton"], offersPress: [true])
        ownWindow.isDottiesOwnWindow = true
        #expect(Plan.way(for: ownWindow) == .realPointer)
        var noApp = situation(roles: [], offersPress: [])
        noApp.hasAppUnderSpot = false
        #expect(Plan.way(for: noApp) == .realPointer)
    }

    @Test func unsetMeansOn() {
        #expect(Plan.isSettingOn(storedValue: nil))
        #expect(Plan.isSettingOn(storedValue: true))
        #expect(!Plan.isSettingOn(storedValue: false))
        #expect(Plan.isSettingOn(storedValue: "garbage"))
    }

    @Test func everyPressableRoleIsPressed() {
        for role in Plan.pressableRoles {
            #expect(Plan.way(for: situation(roles: [role], offersPress: [true])) == .pressControl)
        }
    }

    @Test func aPressThatDidNothingGivesWayToTheRealPointer() {
        var buttonSituation = situation(roles: ["AXStaticText", "AXButton"], offersPress: [false, true])
        #expect(Plan.way(for: buttonSituation) == .pressControl)
        buttonSituation.pressDidNothingInApp = true
        #expect(Plan.way(for: buttonSituation) == .realPointer)
    }

    @Test func aFileNameInFinderIsClickedNotFocused() {
        var fileName = situation(roles: ["AXTextField", "AXCell"], offersPress: [false, false])
        fileName.isInFinder = true
        #expect(Plan.way(for: fileName) == .sendToApp)
        // Finder's search box is a real text box.
        var searchBox = situation(roles: ["AXSearchField"], offersPress: [false])
        searchBox.isInFinder = true
        #expect(Plan.way(for: searchBox) == .focusTextBox)
    }

    @MainActor @Test func aClickThatDidNothingIsMadeOnceMoreUnlessItCouldSendOrSave() {
        for label in ["mods", "TLauncher.jar", "Libraries", "Next page"] {
            #expect(Plan.mayClickAgainWithRealPointer(label: label), "\(label)")
        }
        for label in ["Send", "Pay now", "Delete", "Create New Patient", "Save"] {
            #expect(!Plan.mayClickAgainWithRealPointer(label: label), "\(label)")
        }
    }
}
