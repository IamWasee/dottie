//
//  AppMapTests.swift
//  leanring-buddyTests
//
//  The shape of an app worked out from app memory's pages: pages with the
//  same controls become one kind, the app's own menu is told apart, one
//  page's private controls are left out of a kind, and clicks and mistakes
//  are added up.
//

import Foundation
import Testing
@testable import Dottie

@MainActor
struct AppMapTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private let menu = ["Inbox", "Sent", "Drafts", "Settings"]

    private func page(_ title: String, controls: [String], clicks: [DottieAppPage.Click] = [], minutesAgo: Double = 0) -> DottieAppPage {
        var page = DottieAppPage(key: "app||\(title)", title: title, elements: [], clicks: clicks,
                                 lastSeen: now.addingTimeInterval(-minutesAgo * 60), screenshotFileName: nil)
        page.controls = controls.map { DottieAppPage.Control(label: $0, kind: "button", centerX: 1, centerY: 1) }
        return page
    }

    private func click(_ label: String, opens title: String, times: Int = 1) -> DottieAppPage.Click {
        DottieAppPage.Click(label: label, centerX: 1, centerY: 1, resultPageKey: "app||\(title)", resultPageTitle: title, timesSeen: times, lastSeen: now)
    }

    private var mailPages: [DottieAppPage] {
        [
            page("Lunch on Friday", controls: menu + ["Reply", "Forward", "Archive", "Sam Lee"], minutesAgo: 1),
            page("Your invoice", controls: menu + ["Reply", "Forward", "Archive", "invoice.pdf"], minutesAgo: 2),
            page("Re: contract", controls: menu + ["Reply", "Forward", "Archive"], minutesAgo: 3),
            page("Settings", controls: menu + ["Signature", "Filters"], minutesAgo: 4)
        ]
    }

    @Test func messagesBecomeOneKindOfPage() throws {
        let map = DottieAppMapPlan.map(of: mailPages)
        #expect(map.kinds.count == 2)
        let message = try #require(map.kinds.first)
        #expect(message.pageCount == 3)
        #expect(message.exampleTitles == ["Lunch on Friday", "Your invoice"])
        #expect(message.controls.map(\.label) == ["Reply", "Forward", "Archive"])
        #expect(map.kinds[1].controls.map(\.label) == ["Signature", "Filters"])
    }

    @Test func theAppsOwnMenuIsToldApart() {
        let map = DottieAppMapPlan.map(of: mailPages)
        #expect(Set(map.alwaysThere.map(\.label)) == Set(menu))
        #expect(map.kinds.allSatisfy { kind in !kind.controls.contains { $0.label == "Inbox" } })
    }

    @Test func aFewPagesHaveNoAlwaysThere() {
        let map = DottieAppMapPlan.map(of: Array(mailPages.prefix(2)))
        #expect(map.alwaysThere.isEmpty)
        #expect(map.kinds.count == 1)
        #expect(map.kinds[0].controls.map(\.label) == menu + ["Reply", "Forward", "Archive"])
    }

    @Test func countsDontMakeAnotherControl() throws {
        let map = DottieAppMapPlan.map(of: [page("One", controls: ["Unread (3)", "Reply"]), page("Two", controls: ["Unread (5)", "Reply"])])
        #expect(try #require(map.kinds.first).controls.count == 2)
    }

    @Test func pagesWithNoControlsStayApart() {
        let map = DottieAppMapPlan.map(of: [page("One", controls: []), page("Two", controls: [])])
        #expect(map.kinds.count == 2)
        #expect(DottieAppMapPlan.map(of: []).kinds.isEmpty)
    }

    @Test func clicksAreAddedUpAcrossAKind() throws {
        let pages = [
            page("One", controls: ["Reply", "Archive"], clicks: [click("Reply", opens: "New message", times: 2), click("Archive", opens: "One")]),
            page("Two", controls: ["Reply", "Archive"], clicks: [click("reply", opens: "New message", times: 3), click("Archive", opens: "Inbox")], minutesAgo: 1)
        ]
        let leads = try #require(DottieAppMapPlan.map(of: pages).kinds.first).leads
        // "Archive" on the first page stayed on it, so it opened nothing there.
        #expect(leads == [DottieAppMap.Lead(label: "Reply", opensTitle: "New message", timesSeen: 5),
                          DottieAppMap.Lead(label: "Archive", opensTitle: "Inbox", timesSeen: 1)])
    }

    @Test func onlyMistakesWithAFixAreKept() throws {
        var form = page("Form", controls: ["Save"])
        form.misses = [
            DottieAppPage.Miss(label: "Done", centerX: 1, centerY: 1, timesMissed: 2, lastMissed: now, fixLabel: "Save"),
            DottieAppPage.Miss(label: "Logo", centerX: 1, centerY: 1, timesMissed: 1, lastMissed: now, fixLabel: nil)
        ]
        #expect(try #require(DottieAppMapPlan.map(of: [form]).kinds.first).mistakes == ["clicking \"Done\" did nothing, \"Save\" worked"])
    }

    @Test func aFullAppIsMappedQuickly() {
        let kindLetters = ["a", "b", "c", "d"]
        let pages = (0..<200).map { number -> DottieAppPage in
            let kindLetter = kindLetters[number % 4]
            let ownControls = (0..<60).map { length in "Control " + kindLetter + String(repeating: "x", count: length) }
            return page("Page \(number)", controls: menu + ownControls, minutesAgo: Double(number))
        }
        let startedAt = Date()
        let map = DottieAppMapPlan.map(of: pages)
        #expect(Date().timeIntervalSince(startedAt) < 3)
        #expect(map.kinds.count == 4)
    }
}
