//
//  AppMemoryWindowTests.swift
//  leanring-buddyTests
//
//  Apps missing from Home → Admin (Wasee, 2 Dec): app memory only read
//  windows that filled 85% of the screen, so most apps never got a page.
//  Now any window covering a fifth of its display is read, only the text
//  inside the window is kept, the window's box is kept with the page so a
//  later click lines up after the window moved, old pages still load, and
//  an app read from a small window shows up as a place in Admin.
//

import CoreGraphics
import Foundation
import Testing
@testable import Dottie

@MainActor
struct AppMemoryWindowTests {
    private typealias Plan = DottieAppMemoryPlan
    private let display = CGRect(x: 0, y: 0, width: 1512, height: 982)

    // MARK: Which windows are read

    @Test func aHalfScreenAppWindowIsReadNow() {
        let halfWindow = CGRect(x: 0, y: 0, width: 756, height: 982)
        #expect(Plan.isReadable(windowFrame: halfWindow, displayFrame: display))
        #expect(!Plan.isFullView(windowFrame: halfWindow, displayFrame: display))
    }

    @Test func aSmallPopupWindowIsStillNotRead() {
        let popup = CGRect(x: 600, y: 400, width: 300, height: 200)
        #expect(!Plan.isReadable(windowFrame: popup, displayFrame: display))
    }

    @Test func aWindowOnAnotherDisplayOrADisplayWithNoSizeIsNotRead() {
        #expect(!Plan.isReadable(windowFrame: CGRect(x: 2000, y: 0, width: 1512, height: 982), displayFrame: display))
        #expect(!Plan.isReadable(windowFrame: display, displayFrame: .zero))
        #expect(Plan.coveredShare(windowFrame: display, displayFrame: .zero) == 0)
    }

    @Test func theCoveredShareCountsOnlyThePartOnTheDisplay() {
        let halfOff = CGRect(x: 756, y: 0, width: 1512, height: 982)
        #expect(abs(Plan.coveredShare(windowFrame: halfOff, displayFrame: display) - 0.5) < 0.001)
    }

    // MARK: The window's box

    @Test func theWindowBoxIsInThousandthsFromTheTopLeft() {
        // AppKit's origin is bottom-left: a window in the top-right quarter.
        let topRightQuarter = CGRect(x: 756, y: 491, width: 756, height: 491)
        let box = Plan.windowBox(windowFrame: topRightQuarter, displayFrame: display)
        #expect(box.count == 4)
        #expect(abs(box[0] - 500) < 0.5)
        #expect(abs(box[1] - 0) < 0.5)
        #expect(abs(box[2] - 1000) < 0.5)
        #expect(abs(box[3] - 500) < 0.5)
    }

    @Test func aWindowOffTheDisplayGetsTheWholeDisplayAsItsBox() {
        #expect(Plan.windowBox(windowFrame: CGRect(x: 5000, y: 0, width: 10, height: 10), displayFrame: display) == [0, 0, 1000, 1000])
        #expect(Plan.windowBox(windowFrame: display, displayFrame: .zero) == [0, 0, 1000, 1000])
    }

    @Test func onlyTextInsideTheWindowIsKept() {
        let elements = [
            DottieAppPage.Element(label: "Compose", centerX: 100, centerY: 200),
            DottieAppPage.Element(label: "Another app's menu", centerX: 800, centerY: 200)
        ]
        let kept = Plan.elements(elements, insideWindowBox: [0, 0, 500, 1000])
        #expect(kept.map(\.label) == ["Compose"])
        // A box that isn't four numbers keeps everything.
        #expect(Plan.elements(elements, insideWindowBox: [0, 0]).count == 2)
    }

    @Test func aClickLinesUpWithThePageAfterTheWindowMoved() {
        // Read with the window on the left half; now it's on the right half.
        let spot = Plan.positionOnRememberedPage(centerX: 750, centerY: 300,
                                                 currentWindowBox: [500, 0, 1000, 1000], rememberedWindowBox: [0, 0, 500, 1000])
        #expect(abs(spot.centerX - 250) < 0.001)
        #expect(abs(spot.centerY - 300) < 0.001)
    }

    @Test func aClickStaysWhereItIsWhenABoxIsUnknownOrEmpty() {
        let noRemembered = Plan.positionOnRememberedPage(centerX: 750, centerY: 300, currentWindowBox: [500, 0, 1000, 1000], rememberedWindowBox: nil)
        #expect(noRemembered.centerX == 750 && noRemembered.centerY == 300)
        let emptyCurrent = Plan.positionOnRememberedPage(centerX: 750, centerY: 300, currentWindowBox: [500, 0, 500, 1000], rememberedWindowBox: [0, 0, 500, 1000])
        #expect(emptyCurrent.centerX == 750)
    }

    // MARK: Saved pages

    @Test func pagesSavedBeforeStillLoadWithNoBox() throws {
        let oldPage = DottieAppPage(key: "com.apple.mail||inbox", title: "Inbox", elements: [], clicks: [], lastSeen: Date(), screenshotFileName: nil)
        let oldData = try JSONEncoder().encode(oldPage)
        let oldText = String(decoding: oldData, as: UTF8.self)
        #expect(!oldText.contains("windowBox"))
        let loadedPage = try JSONDecoder().decode(DottieAppPage.self, from: oldData)
        #expect(loadedPage.windowBox == nil)
        var newPage = oldPage
        newPage.windowBox = [0, 0, 500, 1000]
        let loadedNewPage = try JSONDecoder().decode(DottieAppPage.self, from: JSONEncoder().encode(newPage))
        #expect(loadedNewPage.windowBox == [0, 0, 500, 1000])
    }

    // MARK: Admin lists apps (integration with DottieAppNotesPlan)

    @Test func anAppReadFromAHalfScreenWindowShowsUpInAdmin() {
        let mailPage = DottieAppPage(key: "com.apple.mail||inbox", title: "Inbox", elements: [], clicks: [], lastSeen: Date(), screenshotFileName: nil)
        let memoryPlaces = DottieAppNotesPlan.memoryPlaces(bundleIdentifier: "com.apple.mail", appName: "Mail", pages: [mailPage])
        let places = DottieAppNotesPlan.knownPlaces(tasks: [], howTos: [], memoryPlaces: memoryPlaces, notes: [], cardPlaceKeys: [])
        #expect(places.map(\.appName) == ["Mail"])
        #expect(places.first?.placeKey == "com.apple.mail")
        #expect(places.first?.pagesSeen == 1)
    }

    // MARK: Speed

    @Test func filteringAPageOfTextToTheWindowIsQuick() {
        let elements = (0..<400).map { DottieAppPage.Element(label: "text \($0)", centerX: Double($0 % 1000), centerY: Double(($0 * 7) % 1000)) }
        let startedAt = Date()
        for _ in 0..<500 {
            _ = Plan.elements(elements, insideWindowBox: [0, 0, 500, 1000])
            _ = Plan.windowBox(windowFrame: CGRect(x: 0, y: 0, width: 756, height: 982), displayFrame: display)
        }
        // Runs once per page look (every 3 s at most): 500 looks well under a second.
        #expect(Date().timeIntervalSince(startedAt) < 2)
    }
}
