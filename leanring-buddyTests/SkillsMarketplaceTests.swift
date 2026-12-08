//
//  SkillsMarketplaceTests.swift
//  leanring-buddyTests
//
//  The revamp's Skills marketplace (design/README.md step 5): Dottie's
//  starter skills, the catalog items made from skills, connectors and
//  tools, the search, type and category filters, the sort, readable skill
//  names, and the lines in Installed and Made by me.
//

import Darwin
import Foundation
import Testing
@testable import Dottie

@MainActor
struct SkillsMarketplaceTests {
    // MARK: - Starter skills

    @Test func everyStarterSkillIsAUsableSkill() {
        let skillNames = DottieStarterSkills.all.map(\.skillName)
        #expect(Set(skillNames).count == skillNames.count)
        for starterSkill in DottieStarterSkills.all {
            #expect(!starterSkill.skillName.isEmpty)
            #expect(starterSkill.skillName.count <= 60)
            #expect(!starterSkill.whenToUse.contains("\n"))
            #expect(!starterSkill.whenToUse.contains("\""))
            #expect(starterSkill.instructions.contains("1."))
            #expect(!starterSkill.whatItCanDo.isEmpty)
            #expect(!starterSkill.exampleAsks.isEmpty)
            #expect(DottieStarterSkills.starterSkill(named: starterSkill.skillName) == starterSkill)
        }
        #expect(DottieStarterSkills.all.filter(\.isFeatured).count == 3)
        #expect(DottieStarterSkills.starterSkill(named: "no-such-skill") == nil)
    }

    /// Skills that touch the user's files or mail must say they never
    /// delete or send without asking.
    @Test func starterSkillsThatCouldDoHarmSayWhatTheyNeverDo() throws {
        let cleanUp = try #require(DottieStarterSkills.starterSkill(named: "clean-up-downloads"))
        #expect(cleanUp.instructions.contains("Never delete"))
        let emailReplies = try #require(DottieStarterSkills.starterSkill(named: "draft-email-replies"))
        #expect(emailReplies.instructions.contains("Never send"))
        let renamePhotos = try #require(DottieStarterSkills.starterSkill(named: "rename-photos-by-date"))
        #expect(renamePhotos.instructions.contains("dry run"))
    }

    // MARK: - Items

    @Test func librarySkillsReadAsWordsAndWatchedOnesAreMarked() {
        #expect(HomeSkillsPlan.displayName(fromSkillName: "weekly-report") == "Weekly report")
        #expect(HomeSkillsPlan.displayName(fromSkillName: "watched-add-a-patient-in-openemr") == "Add a patient in openemr")
        #expect(HomeSkillsPlan.displayName(fromSkillName: "watched") == "Watched")
        #expect(HomeSkillsPlan.displayName(fromSkillName: "") == "")
        #expect(HomeSkillsPlan.isLearnedByWatching(skillName: "watched-add-a-patient"))
        #expect(!HomeSkillsPlan.isLearnedByWatching(skillName: "weekly-report"))

        let watchedItem = HomeSkillsPlan.item(forLibrarySkillNamed: "watched-add-a-patient", description: "How the user adds a patient")
        #expect(watchedItem.maker == .you)
        #expect(watchedItem.badgeText == "Learned by watching")
        #expect(watchedItem.source == .librarySkill(skillName: "watched-add-a-patient"))
        let ownItem = HomeSkillsPlan.item(forLibrarySkillNamed: "weekly-report", description: "Write the weekly report")
        #expect(ownItem.badgeText == nil)
        #expect(ownItem.category == .writing)
        #expect(ownItem.makerLine == "by you")
    }

    @Test func connectorsAndToolsSayWhatTheyNeed() {
        let signIn = HomeSkillsPlan.item(forConnectorPresetID: "notion-connector", title: "Notion", summary: "Your pages.",
                                         symbolName: "doc", needsKey: false, signsInInTheBrowser: true, launcher: "npx")
        #expect(signIn.needs == ["Sign in once in your browser"])
        #expect(signIn.makerLine == "community \u{00B7} Connector")
        let keyed = HomeSkillsPlan.item(forConnectorPresetID: "fetch", title: "Web pages", summary: "Reads any web page as clean text.",
                                        symbolName: "globe", needsKey: true, signsInInTheBrowser: false, launcher: "uvx")
        #expect(keyed.needs == ["A key from the service", "uv"])
        #expect(keyed.category == .research)
        let tool = HomeSkillsPlan.item(forCommandLineToolID: "ffmpeg", title: "FFmpeg", summary: "Converts, trims and joins video and audio.")
        #expect(tool.kind == .tool)
        #expect(tool.needs == ["Homebrew"])
        #expect(tool.category == .fun)
        #expect(tool.id == "tool:ffmpeg")
    }

    @Test func categoriesComeFromTheWords() {
        #expect(HomeSkillsPlan.category(forWords: "Issues, pull requests and code on GitHub") == .coding)
        #expect(HomeSkillsPlan.category(forWords: "Merges, splits and unlocks PDFs") == .files)
        #expect(HomeSkillsPlan.category(forWords: "Your Figma designs") == .design)
        #expect(HomeSkillsPlan.category(forWords: "Calendar and meetings") == .workAndOffice)
        #expect(HomeSkillsPlan.category(forWords: "weekly-report Write the weekly report") == .writing, "report is not repo")
        #expect(HomeSkillsPlan.category(forWords: "Summarizes long articles") == .study)
    }

    // MARK: - Filters and sort

    private static var catalog: [HomeSkillsPlan.Item] {
        DottieStarterSkills.all.map(HomeSkillsPlan.item(for:)) + [
            HomeSkillsPlan.item(forConnectorPresetID: "github", title: "GitHub", summary: "Issues, pull requests and code on GitHub.",
                                symbolName: "chevron.left.forwardslash.chevron.right", needsKey: true, signsInInTheBrowser: false, launcher: nil),
            HomeSkillsPlan.item(forCommandLineToolID: "ffmpeg", title: "FFmpeg", summary: "Converts, trims and joins video and audio.")
        ]
    }

    @Test func theTypeChipCategoryAndSearchNarrowTheList() {
        let catalog = Self.catalog
        #expect(HomeSkillsPlan.items(catalog, kindFilter: .all, category: nil, searchText: "").count == catalog.count)
        #expect(HomeSkillsPlan.items(catalog, kindFilter: .skills, category: nil, searchText: "").count == DottieStarterSkills.all.count)
        #expect(HomeSkillsPlan.items(catalog, kindFilter: .connectors, category: nil, searchText: "").map(\.name) == ["GitHub"])
        #expect(HomeSkillsPlan.items(catalog, kindFilter: .tools, category: nil, searchText: "").map(\.name) == ["FFmpeg"])
        #expect(HomeSkillsPlan.items(catalog, kindFilter: .all, category: .files, searchText: "").map(\.name) == ["Clean up Downloads", "Rename photos by date"])
        #expect(HomeSkillsPlan.items(catalog, kindFilter: .all, category: nil, searchText: "keynote DECK").map(\.name) == ["Make a slide deck"])
        #expect(HomeSkillsPlan.items(catalog, kindFilter: .all, category: nil, searchText: "community").count == 2)
        #expect(HomeSkillsPlan.items(catalog, kindFilter: .all, category: nil, searchText: "pitch karaoke").isEmpty)
        #expect(HomeSkillsPlan.KindFilter.allCases.map(\.title) == ["All", "Skills", "Connectors", "Tools"])
        #expect(HomeSkillsPlan.Category.allCases.count == 9)
    }

    @Test func popularKeepsTheCatalogOrderAndAToZSortsByName() {
        let catalog = Self.catalog
        #expect(HomeSkillsPlan.sorted(catalog, by: .popular) == catalog)
        let alphabeticalNames = HomeSkillsPlan.sorted(catalog, by: .alphabetical).map(\.name)
        #expect(alphabeticalNames.first == "Clean up Downloads")
        #expect(alphabeticalNames == alphabeticalNames.sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending })
        #expect(HomeSkillsPlan.featuredItems(catalog).map(\.name) == ["Make a slide deck", "Weekly research digest", "Clean up Downloads"])
    }

    // MARK: - Lines

    @Test func installedAndMadeByMeLinesReadNaturally() {
        #expect(HomeSkillsPlan.installedSummary(addedCount: 1) == "1 added")
        #expect(HomeSkillsPlan.installedSummary(addedCount: 5) == "5 added")
        #expect(HomeSkillsPlan.usageLine(usingDotCount: 0, totalDotCount: 0) == "No Dots yet")
        #expect(HomeSkillsPlan.usageLine(usingDotCount: 0, totalDotCount: 3) == "No Dot uses it")
        #expect(HomeSkillsPlan.usageLine(usingDotCount: 2, totalDotCount: 3) == "2 of 3 Dots use it")
        #expect(HomeSkillsPlan.usageLine(usingDotCount: 3, totalDotCount: 3) == "All 3 Dots use it")
        #expect(HomeSkillsPlan.usageLine(usingDotCount: 1, totalDotCount: 1) == "Your Dot uses it")
        let taskText = HomeSkillsPlan.writeSkillTaskText(describing: "  rename invoices by client  ")
        #expect(taskText.contains("rename invoices by client\n"))
        #expect(taskText.contains("SKILL.md"))
        #expect(taskText.contains("Never include passwords"))
    }

    // MARK: - Speed

    /// Discover filters and sorts the whole catalog on every keystroke in
    /// the search field. Timed in this thread's CPU time.
    @Test func filteringTheCatalogIsQuick() {
        let bigCatalog = (0..<20).flatMap { _ in Self.catalog }
        var roundNanoseconds: [UInt64] = []
        for _ in 0..<5 {
            let startNanoseconds = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
            for searchText in ["", "d", "de", "dec", "deck"] {
                _ = HomeSkillsPlan.sorted(HomeSkillsPlan.items(bigCatalog, kindFilter: .all, category: nil, searchText: searchText), by: .alphabetical)
            }
            roundNanoseconds.append(clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) - startNanoseconds)
        }
        let medianMilliseconds = Double(roundNanoseconds.sorted()[roundNanoseconds.count / 2]) / 1_000_000
        #expect(medianMilliseconds < 16)
    }
}
