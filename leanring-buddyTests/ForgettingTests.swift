//
//  ForgettingTests.swift
//  leanring-buddyTests
//
//  What belongs to an app or site when the user asks Dottie to forget it.
//

import Foundation
import Testing
@testable import Dottie

@MainActor
struct ForgettingTests {
    private let site = DottieForgottenPlace(placeKey: "Demo.OpenEMR.io", appName: "OpenEMR")
    private let app = DottieForgottenPlace(placeKey: "com.apple.Notes", appName: "Notes")

    @Test func aSiteTakesWhatHappenedOnItInAnyBrowser() {
        #expect(site.isWhere(address: "https://demo.openemr.io/patients/1", bundleIdentifier: "com.google.Chrome"))
        #expect(site.isWhere(address: "www.demo.openemr.io", bundleIdentifier: nil))
        #expect(!site.isWhere(address: "https://kaggle.com", bundleIdentifier: "com.google.Chrome"))
        #expect(!site.isWhere(address: nil, bundleIdentifier: "com.google.Chrome"))
        #expect(!site.isWhere(address: nil, bundleIdentifier: nil))
    }

    @Test func anAppTakesItsOwnAndABrowserKeepsItsSites() {
        #expect(app.isWhere(address: nil, bundleIdentifier: "com.apple.Notes"))
        #expect(app.isWhere(address: "", bundleIdentifier: "com.apple.Notes"))
        let browser = DottieForgottenPlace(placeKey: "com.google.chrome", appName: "Google Chrome")
        #expect(!browser.isWhere(address: "https://kaggle.com", bundleIdentifier: "com.google.Chrome"))
    }

    @Test func aTipIsFoundByItsAppOrByTheAddressInIt() {
        #expect(app.isAbout(recordedAppName: "notes", text: "press cmd+N"))
        #expect(!app.isAbout(recordedAppName: "Safari", text: "take notes first"))
        #expect(site.isAbout(recordedAppName: "Safari", text: "on demo.openemr.io, Save is at the bottom."))
        #expect(!site.isAbout(recordedAppName: "Safari", text: "on mydemo.openemr.io.example.com"))
        #expect(!site.isAbout(recordedAppName: nil, text: "scroll down first"))
    }

    @Test func forgettingASiteLeavesTheBrowserItWasSeenInAlone() {
        let siteUnderTheBrowsersName = DottieForgottenPlace(placeKey: "kaggle.com", appName: "Google Chrome")
        #expect(!siteUnderTheBrowsersName.isAbout(recordedAppName: "Google Chrome", text: "press cmd+T for a new tab"))
        #expect(siteUnderTheBrowsersName.isAbout(recordedAppName: "Google Chrome", text: "on kaggle.com the rank is on the right"))
        let theBrowser = DottieForgottenPlace(placeKey: "com.google.Chrome", appName: "Google Chrome")
        #expect(theBrowser.isAbout(recordedAppName: "Google Chrome", text: "press cmd+T for a new tab"))
    }

    @Test func aLearnedShortcutThatOpensThePlaceGoesWithIt() {
        #expect(site.isOpened(byStepWithArguments: ["url": "https://demo.openemr.io/login"]))
        #expect(app.isOpened(byStepWithArguments: ["text": "open notes"]))
        #expect(app.isOpened(byStepWithArguments: ["script": "tell application \"Notes\" to activate"]))
        #expect(!app.isOpened(byStepWithArguments: ["text": "search youtube for study notes"]))
        #expect(!app.isOpened(byStepWithArguments: [:]))
    }
}
