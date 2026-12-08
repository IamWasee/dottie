//
//  SettingsAndSidebarTests.swift
//  leanring-buddyTests
//
//  The revamp's navigation (design/README.md step 2): which Settings page
//  holds each settings section, so Dottie can still open any of them by
//  voice, and the new Home sidebar's rows and where each one sits.
//

import Foundation
import Testing
@testable import Dottie

@MainActor
struct SettingsAndSidebarTests {
    private typealias Section = HomeSpaceRootView.HomeSection

    @Test func everySectionDottieCanOpenIsOnASettingsPage() {
        for groupTitle in DottieSelfKnowledge.settingsGroupTitles {
            #expect(DottieSettingsPage.page(containingGroupTitle: groupTitle) != nil, "no page holds \(groupTitle)")
        }
        #expect(DottieSettingsPage.page(containingGroupTitle: DottieSettingsPage.usageGroupTitle) == .usageAndPlan)
    }

    @Test func noSectionIsOnTwoPages() {
        var pageBySectionTitle: [String: DottieSettingsPage] = [:]
        for page in DottieSettingsPage.allCases {
            for groupTitle in page.settingsGroupTitles {
                #expect(pageBySectionTitle[groupTitle] == nil, "\(groupTitle) is on two pages")
                pageBySectionTitle[groupTitle] = page
            }
        }
    }

    @Test func sectionsLandOnTheirDesignedPages() {
        #expect(DottieSettingsPage.page(containingGroupTitle: "Voice") == .voice)
        #expect(DottieSettingsPage.page(containingGroupTitle: "Dictation") == .general)
        #expect(DottieSettingsPage.page(containingGroupTitle: "Helpers: Claude via MausBot") == .account)
        #expect(DottieSettingsPage.page(containingGroupTitle: "Using your Mac") == .workingOnItsOwn)
        #expect(DottieSettingsPage.page(containingGroupTitle: "Something else") == nil)
    }

    @Test func thereAreTenGroupsUnderTheAccount() {
        #expect(DottieSettingsPage.groupPages.count == 10)
        #expect(!DottieSettingsPage.groupPages.contains(.account))
        #expect(DottieSettingsPage.groupPages.first == .usageAndPlan)
    }

    @Test func groupIconTilesUseRealDotColours() {
        for page in DottieSettingsPage.allCases {
            #expect(DotPalette.all.indices.contains(page.iconTileColourFamilyIndex))
        }
    }

    @Test func theSidebarFollowsTheOwnersLayout() {
        let pageRows = HomeSpaceRootView.sidebarLayoutRows(showsMoreSections: false).compactMap { layoutRow -> Section? in
            if case .page(let section, _) = layoutRow { return section }
            return nil
        }
        #expect(pageRows == [.conversation, .appsSheKnows, .notesAndDrawings, .connections, .clickys, .skills])
    }

    @Test func onlyConversationsSectionsAreNested() {
        for layoutRow in HomeSpaceRootView.sidebarLayoutRows(showsMoreSections: true) {
            guard case .page(let section, let isNested) = layoutRow else { continue }
            let shouldBeNested = [Section.appsSheKnows, .notesAndDrawings, .connections].contains(section)
            #expect(isNested == shouldBeNested, "\(section.rawValue)")
        }
    }

    @Test func settingsIsNotASidebarRow() {
        #expect(HomeSpaceRootView.sidebarRowTopOffset(for: .settings) == nil)
        #expect(!HomeSpaceRootView.moreSections.contains(.settings))
    }

    @Test func toolsOpensConnections() {
        #expect(Section.tools.shownInSidebarAs == .connections)
        #expect(Section.skills.shownInSidebarAs == .skills)
        #expect(HomeSpaceRootView.sidebarRowTopOffset(for: .tools) == HomeSpaceRootView.sidebarRowTopOffset(for: .connections))
    }

    @Test func rowOffsetsMatchTheDesign() {
        // Conversation starts the list; each nested row is 28 pt, top rows 30, 2 pt apart.
        #expect(HomeSpaceRootView.sidebarRowTopOffset(for: .conversation) == 80)
        #expect(HomeSpaceRootView.sidebarRowTopOffset(for: .appsSheKnows) == 112)
        #expect(HomeSpaceRootView.sidebarRowTopOffset(for: .notesAndDrawings) == 142)
        #expect(HomeSpaceRootView.sidebarRowTopOffset(for: .connections) == 172)
        // The 8 pt gap after Connections.
        #expect(HomeSpaceRootView.sidebarRowTopOffset(for: .clickys) == 212)
        #expect(HomeSpaceRootView.sidebarRowTopOffset(for: .skills) == 244)
    }

    @Test func everyPageHasARowSomewhere() {
        for section in Section.allCases where section != .settings {
            #expect(HomeSpaceRootView.sidebarRowTopOffset(for: section) != nil, "\(section.rawValue) has no row")
        }
    }

    @Test func rowsGoDownTheSidebarInOrder() {
        let offsets = Section.allCases.compactMap { HomeSpaceRootView.sidebarRowTopOffset(for: $0) }
        #expect(offsets == offsets.sorted())
    }

}
