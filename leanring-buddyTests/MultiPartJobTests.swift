//
//  MultiPartJobTests.swift
//  leanring-buddyTests
//
//  Wasee's Minecraft job (27 Dec): five things asked in one breath, of
//  which one got done. The "do not" parts of a request, a job that leaves
//  parts out, limits nobody gave, TLauncher kept as a .jar on the Desktop,
//  the whole folder instead of what shows, Dottie's own window in the way,
//  clicks that did nothing, finishes the checks doubted, and the whole
//  conversation as a journey.
//

import CoreGraphics
import Foundation
import Testing
@testable import Dottie

/// What Wasee said, as Dottie heard it.
private let minecraftRequest = """
hey dottie, okay so on my desktop i have a tlauncher jar file, open that and then click on the file icon and then click on mods folder \
to see whether i have lithium or not, if i dont, for the latest fabric release can u download lithium and move it to that mods folder. \
if i do have that installed skip this step. after this can u find the mod iris a shader mod for this specific session too? \
then download a minecraft shaderpack that looks good too and tell me where it is
"""

@MainActor
struct AskedWordsTests {
    @Test func whatTheRequestRulesOutIsTakenOut() {
        for (request, ruledOutWord) in [
            ("Check for Lithium. Do not download anything yet.", "download"),
            ("Open the page but don\u{2019}t buy it", "buy"),
            ("Log in without saving the password, then open mail", "saving"),
            ("Report what's there, no downloads", "download"),
            ("I don't want you to send it, just write it", "send"),
            ("Do not buy, sell or delete anything", "delete")
        ] {
            #expect(!DottieAskedWords.withoutLimits(request).lowercased().contains(ruledOutWord), "\(request)")
            #expect(!DottieAskedWords.limits(in: request).isEmpty, "\(request)")
        }
    }

    @Test func whatIsAskedAfterALimitStays() {
        #expect(DottieAskedWords.withoutLimits("Log in without saving the password, then open mail").contains("then open mail"))
        #expect(DottieAskedWords.withoutLimits("Do not buy, sell or delete anything, then close the tab").contains("close the tab"))
    }

    @Test func wordsThatOnlyLookLikeALimitStay() {
        for request in ["if i dont have it, download it", "don't forget to send it", "why don't you send it", "open notes"] {
            #expect(DottieAskedWords.withoutLimits(request) == request)
            #expect(DottieAskedWords.limits(in: request).isEmpty)
        }
    }

    @Test func aLimitNobodyGaveIsDropped() {
        let task = "Open the mods folder and check for Lithium. Do not download anything yet. Do not click any purchase buttons."
        let keptTask = DottieAskedWords.droppingLimitsTheUserNeverSet(from: task, userWords: minecraftRequest)
        #expect(!keptTask.contains("Do not download"))
        #expect(keptTask.contains("check for Lithium."))
        // A limit on something risky always stays.
        #expect(keptTask.contains("Do not click any purchase buttons."))
    }

    @Test func aLimitTheUserGaveOrThatFitsStays() {
        let task = "Check for Lithium. Do not download anything."
        #expect(DottieAskedWords.droppingLimitsTheUserNeverSet(from: task, userWords: "check for lithium, don't download it") == task)
        #expect(DottieAskedWords.droppingLimitsTheUserNeverSet(from: task, userWords: "is lithium in my mods folder") == task)
        for limitWorthKeeping in ["Download it. Do not download or delete the old one.", "Download it. Do not download anything else."] {
            #expect(DottieAskedWords.droppingLimitsTheUserNeverSet(from: limitWorthKeeping, userWords: "download it") == limitWorthKeeping)
        }
    }

    @Test func aPlanThatRulesOutTheRequestDoesntFitIt() {
        #expect(DottieAskedWords.rulesOutWhatWasAsked("Stop if missing, no downloads", request: minecraftRequest))
        #expect(!DottieAskedWords.rulesOutWhatWasAsked("Open the mods folder", request: minecraftRequest))
        #expect(!DottieAskedWords.rulesOutWhatWasAsked("Stop if missing, no downloads", request: "is lithium in my mods folder"))
    }
}

@MainActor
struct ScreenJobRequestTests {
    @Test func aJobWithOnlyTheFirstPartIsAskedForWhole() throws {
        let firstPartOnly = "Open TLauncher on the desktop, click the file icon, open the mods folder and check whether Lithium is there. Do not download anything yet."
        let reply = try #require(DottieScreenJobRequest.askAgainReply(forTask: firstPartOnly, userWords: minecraftRequest))
        #expect(reply.contains("iris"))
        #expect(reply.contains("shaderpack"))
        #expect(reply.hasPrefix("not started yet"))
    }

    @Test func aJobWithEverythingStarts() {
        let wholeJob = """
        Open TLauncher on the desktop, click the file icon and open the mods folder. If Lithium isn't there, download Lithium for the latest \
        Fabric release and move it to the mods folder. Then find the Iris shader mod for this session, and download a good looking Minecraft \
        shaderpack and say where it is.
        """
        #expect(DottieScreenJobRequest.askAgainReply(forTask: wholeJob, userWords: minecraftRequest) == nil)
    }

    @Test func shortAsksAndTheUsersOwnLimitsAreLeftAlone() {
        #expect(DottieScreenJobRequest.partsLeftOut(ofTask: "Open mail", userWords: "open mail and download the invoice").isEmpty)
        let userWords = "open my mods folder and check whether lithium mod is there, but don't download the lithium fabric release today please"
        #expect(DottieScreenJobRequest.partsLeftOut(ofTask: "Open the mods folder and check for the Lithium mod", userWords: userWords).isEmpty)
    }
}

@MainActor
struct NamedItemPlanTests {
    private typealias Plan = DottieNamedItemPlan
    private let desktopItems = ["TLauncher.jar", "TLauncher notes.txt", "holiday.png", "OldTool.command"]

    @Test func aJarIsFoundByItsSpokenName() {
        for spokenName in ["tlauncher", "TLauncher.jar", "my tlauncher jar file", "the T Launcher app"] {
            #expect(Plan.bestItem(named: spokenName, among: desktopItems) == "TLauncher.jar", "\(spokenName)")
        }
    }

    @Test func versionsAndCopiesCountAsTheSameNameAndThePlainestWins() {
        #expect(Plan.bestItem(named: "tlauncher", among: ["TLauncher-2.895 (1).jar", "TLauncher.jar"]) == "TLauncher.jar")
        #expect(Plan.bestItem(named: "tlauncher", among: ["TLauncher-2.895 (1).jar"]) == "TLauncher-2.895 (1).jar")
    }

    @Test func documentsAndOtherNamesAreNeverOpened() {
        #expect(Plan.bestItem(named: "tlauncher notes", among: desktopItems) == nil)
        #expect(Plan.bestItem(named: "holiday", among: desktopItems) == nil)
        #expect(Plan.bestItem(named: "launch", among: desktopItems) == nil)
        #expect(Plan.bestItem(named: "the app", among: desktopItems) == nil)
    }

    @Test func aLongerRequestOffersWhatItNames() {
        #expect(Plan.items(namedIn: minecraftRequest, among: desktopItems) == ["TLauncher.jar"])
        #expect(Plan.items(namedIn: "open my desktop", among: desktopItems).isEmpty)
    }

    @Test func whatToOpenIsReadFromATip() {
        #expect(Plan.thingToOpen(in: "open tlauncher first") == "tlauncher")
        #expect(Plan.thingToOpen(in: "no open tlauncher first") == "tlauncher")
        #expect(Plan.thingToOpen(in: "use the search bar") == nil)
        #expect(Plan.thingToOpen(in: "don't open tlauncher") == nil)
    }

    @Test func onlyARequestThatStartsWithOpeningOpensItRightAway() {
        #expect(Plan.firstThingToOpen(in: "On my screen, open TLauncher from the desktop, then the mods folder") == "TLauncher")
        #expect(Plan.firstThingToOpen(in: "Check the mods folder, then open TLauncher") == nil)
    }

    @Test func aWindowIsTheItemsByItsAppOrTitle() {
        #expect(Plan.windowBelongs(toItemNamed: "TLauncher.jar", ownerName: "java", windowTitle: "TLauncher 2.9"))
        #expect(Plan.windowBelongs(toItemNamed: "TLauncher.jar", ownerName: "TLauncher", windowTitle: ""))
        #expect(!Plan.windowBelongs(toItemNamed: "TLauncher.jar", ownerName: "Brave Browser", windowTitle: "New Tab"))
    }

    @Test func theItemIsFoundInTheFoldersInOrder() throws {
        let homeURL = FileManager.default.temporaryDirectory.appendingPathComponent("NamedItem-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: homeURL) }
        let folderURLs = ["Desktop", "Downloads"].map { homeURL.appendingPathComponent($0, isDirectory: true) }
        for folderURL in folderURLs {
            try FileManager.default.createDirectory(at: folderURL, withIntermediateDirectories: true)
            try Data("x".utf8).write(to: folderURL.appendingPathComponent("TLauncher.jar"))
        }
        let foundURL = try #require(DottieNamedItemOpener.itemURL(named: "tlauncher", inFolders: folderURLs))
        #expect(foundURL.deletingLastPathComponent().lastPathComponent == "Desktop")
        #expect(DottieNamedItemOpener.itemURL(named: "photoshop", inFolders: folderURLs) == nil)
    }
}

@MainActor
struct OpenFolderAndOwnWindowTests {
    @Test func theWholeFolderIsListedNotOnlyWhatShows() {
        let modNames = ["Xaeros_WorldMap.jar", "bmcmod.jar", "fabric-api.jar", "iris-1.12.4.jar", "sodium.jar", ".DS_Store"]
        let text = DottieOpenFolderPlan.text(folderName: "mods", itemNames: modNames)
        #expect(text.contains("holds 5 items"))
        #expect(text.contains("iris-1.12.4.jar"))
        #expect(!text.contains(".DS_Store"))
        #expect(DottieOpenFolderPlan.text(folderName: "mods", itemNames: [".DS_Store"]).contains("empty"))
    }

    @Test func aHugeFolderIsCutAndSaysSo() {
        let itemNames = (0..<(DottieOpenFolderPlan.maximumNamesListed + 7)).map { "file\($0)" }
        #expect(DottieOpenFolderPlan.text(folderName: "logs", itemNames: itemNames).hasSuffix("and 7 more."))
    }

    @Test func theFolderIsTheOneTheWindowIsNamedAfter() {
        let itemPaths = ["/Users/w/Desktop", "/Users/w/minecraft/mods/sodium.jar"]
        #expect(DottieOpenFolderPlan.folderPath(windowTitle: "mods", itemPaths: itemPaths) { $0 } == "/Users/w/minecraft/mods")
        #expect(DottieOpenFolderPlan.folderPath(windowTitle: "Recents", itemPaths: itemPaths) { $0 } == nil)
    }

    @Test func theAnswerIsReadWithTheWholeFolder() {
        let folderText = DottieOpenFolderPlan.text(folderName: "mods", itemNames: ["iris.jar"])
        let prompt = DottieJevBossPlan.screenAnswerPrompt(taskText: "do i have iris", screenLines: [(text: "bmcmod.jar", centerX: 0.5, centerY: 0.5)],
                                                          openFolderText: folderText)
        #expect(prompt.contains(folderText))
    }

    @Test func theAppBehindDottieIsTheFirstRealWindow() {
        typealias Window = DottieOwnWindowsPlan.Window
        let windows = [
            Window(processIdentifier: 1, layer: 0, width: 900, height: 700),
            Window(processIdentifier: 2, layer: 25, width: 900, height: 30),
            Window(processIdentifier: 3, layer: 0, width: 40, height: 40),
            Window(processIdentifier: 4, layer: 0, width: 800, height: 600)
        ]
        #expect(DottieOwnWindowsPlan.processBehind(ownProcessIdentifier: 1, windowsFrontToBack: windows) == 4)
        #expect(DottieOwnWindowsPlan.processBehind(ownProcessIdentifier: 1, windowsFrontToBack: [windows[0]]) == nil)
    }
}

@MainActor
struct ScreenJobMissesTests {
    @Test func aClickThatDidNothingTwiceIsStruckOffForTheJob() {
        var missedClicks = DottieJobMissedClicks()
        missedClicks.noteMiss("click:search box", moveNumber: 1)
        #expect(missedClicks.struckOff.isEmpty)
        // The screen check and Jev's check of one move count once.
        missedClicks.noteMiss("click:search box", moveNumber: 1)
        #expect(missedClicks.struckOff.isEmpty)
        missedClicks.noteMiss("click:search box", moveNumber: 4)
        #expect(missedClicks.struckOff == ["click:search box"])
    }

    @Test func scrollsAndKeysAreNeverStruckOffAndWorkingForgives() {
        var missedClicks = DottieJobMissedClicks()
        for moveNumber in 1...5 { missedClicks.noteMiss("scroll down", moveNumber: moveNumber) }
        #expect(missedClicks.struckOff.isEmpty)
        missedClicks.noteMiss("click:next", moveNumber: 6)
        missedClicks.noteWorked("click:next")
        missedClicks.noteMiss("click:next", moveNumber: 7)
        #expect(missedClicks.struckOff.isEmpty)
    }

    @Test func aRetryOfTheSameJobKnowsWhatDidNothing() throws {
        let tries = DottieEarlierTries()
        let startedAt = Date(timeIntervalSince1970: 1_000_000)
        #expect(tries.begin(taskText: "check the mods folder for lithium", now: startedAt) == nil)
        tries.noteMiss(signature: "click:search box", summary: "clicked search box", now: startedAt)
        let earlierTry = try #require(tries.begin(taskText: "open the mods folder, check for lithium", now: startedAt.addingTimeInterval(60)))
        #expect(earlierTry.note.contains("clicked search box"))
        var missedClicks = DottieJobMissedClicks(earlierSignatures: Set(earlierTry.missedClicks.keys))
        #expect(missedClicks.struckOff.isEmpty)
        missedClicks.noteMiss("click:search box", moveNumber: 1)
        #expect(missedClicks.struckOff == ["click:search box"])
    }

    @Test func anotherJobAnOldOneOrAFinishedOneStartsFresh() {
        let startedAt = Date(timeIntervalSince1970: 1_000_000)
        func triesWithAMiss() -> DottieEarlierTries {
            let tries = DottieEarlierTries()
            _ = tries.begin(taskText: "check the mods folder for lithium", now: startedAt)
            tries.noteMiss(signature: "click:search box", summary: "clicked search box", now: startedAt)
            return tries
        }
        #expect(triesWithAMiss().begin(taskText: "reply to sam's email", now: startedAt) == nil)
        let muchLater = startedAt.addingTimeInterval(DottieEarlierTry.rememberedForSeconds + 1)
        #expect(triesWithAMiss().begin(taskText: "check the mods folder for lithium", now: muchLater) == nil)
        let finishedTries = triesWithAMiss()
        finishedTries.finished()
        #expect(finishedTries.begin(taskText: "check the mods folder for lithium", now: startedAt) == nil)
        let workedTries = triesWithAMiss()
        workedTries.noteWorked(signature: "click:search box")
        #expect(workedTries.begin(taskText: "check the mods folder for lithium", now: startedAt) == nil)
    }

    @Test func aFinishAnyCheckDoubtsIsntKept() {
        #expect(!DottieFinishDoubt.isDoubted(saidItSucceeded: true, checkStillSaysNotDone: false, answerSaysPartIsLeft: false, hasRoundsLeft: false))
        #expect(DottieFinishDoubt.isDoubted(saidItSucceeded: false, checkStillSaysNotDone: false, answerSaysPartIsLeft: false, hasRoundsLeft: false))
        #expect(DottieFinishDoubt.isDoubted(saidItSucceeded: true, checkStillSaysNotDone: true, answerSaysPartIsLeft: false, hasRoundsLeft: false))
        #expect(DottieFinishDoubt.isDoubted(saidItSucceeded: true, checkStillSaysNotDone: false, answerSaysPartIsLeft: true, hasRoundsLeft: false))
        #expect(DottieFinishDoubt.isDoubted(saidItSucceeded: true, checkStillSaysNotDone: false, answerSaysPartIsLeft: false, hasRoundsLeft: true))
    }

    @Test func theUserHearsWhenItWasntConfirmed() {
        func answer(succeeded: Bool, notDone: Bool, partIsLeft: Bool) -> String {
            DottieFinishDoubt.answer("Lithium is missing.", saidItSucceeded: succeeded, checkStillSaysNotDone: notDone, answerSaysPartIsLeft: partIsLeft)
        }
        #expect(answer(succeeded: true, notDone: true, partIsLeft: false).contains("couldn't confirm"))
        #expect(answer(succeeded: true, notDone: false, partIsLeft: false) == "Lithium is missing.")
        #expect(answer(succeeded: false, notDone: true, partIsLeft: false) == "Lithium is missing.")
        #expect(answer(succeeded: true, notDone: true, partIsLeft: true) == "Lithium is missing.")
    }
}

/// Wasee's four minutes on 27 Dec, turn by turn.
@MainActor
struct MinecraftJobJourneyTests {
    @Test func theWholeConversationGoesTheWayItShouldHave() throws {
        // 1. The first job is handed over with only its first part: sent back once, whole.
        let narrowedJob = "Open TLauncher, open the mods folder and check for Lithium. Do not download anything yet. Do not click any purchase buttons."
        #expect(DottieScreenJobRequest.askAgainReply(forTask: narrowedJob, userWords: minecraftRequest) != nil)

        // 2. Sent again unchanged, the limit nobody gave is gone, and it has no wrong goal.
        let startedJob = DottieAskedWords.droppingLimitsTheUserNeverSet(from: narrowedJob, userWords: minecraftRequest)
        #expect(!startedJob.contains("download"))
        #expect(DottieTaskGoals.template(for: startedJob) == nil)
        #expect(DottieTaskGoals.template(for: minecraftRequest) == nil)
        #expect(DottieTaskGoals.size(of: minecraftRequest) == .long)

        // 3. TLauncher is on the Desktop as a .jar and is the first thing to open.
        let firstName = try #require(DottieNamedItemPlan.firstThingToOpen(in: startedJob))
        #expect(DottieNamedItemPlan.bestItem(named: firstName, among: ["TLauncher.jar", "notes.txt"]) == "TLauncher.jar")

        // 4. "Open tlauncher first" goes to the running job, which opens it.
        #expect(DottieScreenJobHintPlan.isGuidance("open tlauncher first"))
        #expect(!DottieScreenJobHintPlan.isStopRequest("open tlauncher first"))
        #expect(DottieNamedItemPlan.thingToOpen(in: "open tlauncher first") == "tlauncher")

        // 5. "Stop any job rn" is done on the Mac.
        #expect(DottieScreenJobHintPlan.isStopRequest("stop any job rn"))

        // 6. Minimizing the window isn't even offered.
        let offeredKeys = DottieJevQuickCommands.commands(forTask: startedJob, isBrowserInFront: true, frontSiteHost: nil, frontAppBundleIdentifier: nil).map(\.keys)
        #expect(!offeredKeys.contains("cmd+m"))

        // 7. The plan that said "no downloads" isn't used for the next try.
        #expect(DottieAskedWords.rulesOutWhatWasAsked(narrowedJob, request: minecraftRequest))
    }
}

/// Finding and opening things on the Mac, and only calling a move done when
/// it happened (Wasee, 27 Dec: "it couldn't open a folder", "it doesn't
/// click when it's saying it's clicking").
struct OpeningThingsOnTheMacTests {
    private typealias Plan = DottieNamedItemPlan

    private let foldersOnTheMac: Set<String> = ["/Users/w/Games/tlauncher", "/Users/w/work/Tax Return", "/Users/w/work/old/Tax Return"]
    private func isFolder(_ path: String) -> Bool { foldersOnTheMac.contains(path) }

    @Test func theJarFolderAskFindsTheJar() {
        #expect(Plan.bestItem(named: "tlauncher.jar folder", among: ["TLauncher.jar", "notes.txt"]) == "TLauncher.jar")
        #expect(Plan.firstThingToOpen(in: "open the tlauncher.jar folder from my computer") == "tlauncher.jar")
    }

    @Test func somethingDeepInTheHomeFolderIsFound() {
        let paths = ["/Users/w/Games/tlauncher", "/Users/w/Games/old/TLauncher-2.9.jar", "/Users/w/Library/TLauncher.jar"]
        // What runs goes before a folder, and Library is never opened.
        #expect(Plan.bestPath(named: "tlauncher", among: paths, isFolder: isFolder) == "/Users/w/Games/old/TLauncher-2.9.jar")
        #expect(Plan.bestPath(named: "tlauncher", among: [paths[0], paths[2]], isFolder: isFolder) == "/Users/w/Games/tlauncher")
        #expect(Plan.bestPath(named: "tlauncher", among: ["/Users/w/tlauncher notes.txt"], isFolder: isFolder) == nil)
        #expect(Plan.bestPath(named: "the", among: paths, isFolder: isFolder) == nil)
    }

    @Test func theLeastDeepFolderWins() {
        let paths = ["/Users/w/work/old/Tax Return", "/Users/w/work/Tax Return"]
        #expect(Plan.searchChoice(named: "my tax return folder", among: paths, isFolder: isFolder) == .open(path: "/Users/w/work/Tax Return"))
    }

    @Test func oneDocumentWithTheNameIsOpenedAndSeveralAreAskedAbout() {
        let oneResume = ["/Users/w/a/Resume.pdf", "/Users/w/a/Resume old draft.pdf"]
        #expect(Plan.searchChoice(named: "my resume", among: oneResume, isFolder: isFolder) == .open(path: "/Users/w/a/Resume.pdf"))
        let twoResumes = ["/Users/w/a/Resume.pdf", "/Users/w/b/c/Resume.docx"]
        #expect(Plan.searchChoice(named: "resume", among: twoResumes, isFolder: isFolder) == .pick(paths: twoResumes))
        #expect(Plan.searchChoice(named: "resume.docx", among: twoResumes, isFolder: isFolder) == .open(path: "/Users/w/b/c/Resume.docx"))
        #expect(Plan.searchChoice(named: "resume", among: ["/Users/w/a/Resume old draft.pdf"], isFolder: isFolder) == .pick(paths: ["/Users/w/a/Resume old draft.pdf"]))
        #expect(Plan.searchChoice(named: "resume", among: [], isFolder: isFolder) == .nothingFound)
    }

    @Test func aNameCantChangeTheSpotlightQuestion() {
        #expect(Plan.spotlightQuery(for: "my tax return") == #"kMDItemFSName == "*tax*"cd && kMDItemFSName == "*return*"cd"#)
        #expect(Plan.spotlightQuery(for: #"x" || kMDItemFSName == "*"#)?.contains("||") == false)
        #expect(Plan.spotlightQuery(for: "my file") == nil)
    }

    @Test func onlyAnOpenAskIsSearchedFor() {
        #expect(Plan.onlyThingToOpen(in: "open my tax return.") == "my tax return")
        #expect(Plan.onlyThingToOpen(in: "open bull and shit folder") == "bull and shit folder")
        #expect(Plan.onlyThingToOpen(in: "volume 30") == nil)
    }

    @Test func aSiteNameIsntSearchedForOnTheDisk() {
        #expect(!Plan.isCalledAFileOrFolder("youtube", in: "open youtube and check my folder"))
        #expect(Plan.isCalledAFileOrFolder("coffee site", in: "open the coffee site folder and rename the logo"))
        #expect(Plan.isCalledAFileOrFolder("tlauncher.jar", in: "open tlauncher.jar"))
    }

    @MainActor @Test func aFileNameIsNotAWebAddress() {
        for fileAsk in ["open tlauncher.jar", "open report.pdf"] {
            if case .openWebsite = DottieInstantCommands.parse(fileAsk) { Issue.record("\(fileAsk) became a website") }
        }
        guard case .openWebsite = DottieInstantCommands.parse("open kaggle.com") else {
            Issue.record("a real address is still a website")
            return
        }
    }

    @Test func aDoubleClickLabelNamesTheItemInTheFolder() {
        let itemNames = [".DS_Store", "mods", "TLauncher-2.895.jar", "Notes.txt", "Notes.pdf", "saves"]
        #expect(DottieOpenFolderPlan.itemName(labeled: "mods", among: itemNames) == "mods")
        #expect(DottieOpenFolderPlan.itemName(labeled: "the \u{201C}mods\u{201D} folder", among: itemNames) == "mods")
        #expect(DottieOpenFolderPlan.itemName(labeled: "the mods folder", among: itemNames) == "mods")
        #expect(DottieOpenFolderPlan.itemName(labeled: "TLauncher-2.895", among: itemNames) == "TLauncher-2.895.jar")
        // Cut short by Finder.
        #expect(DottieOpenFolderPlan.itemName(labeled: "TLaun\u{2026}95.jar", among: itemNames) == "TLauncher-2.895.jar")
        // Two files fit, or none: the click is made instead.
        #expect(DottieOpenFolderPlan.itemName(labeled: "Notes", among: itemNames) == nil)
        #expect(DottieOpenFolderPlan.itemName(labeled: "Downloads", among: itemNames) == nil)
        #expect(DottieOpenFolderPlan.itemName(labeled: "", among: itemNames) == nil)
    }

    @MainActor @Test func onlyAClickThatWasMadeCountsAsDone() {
        #expect(DottieJevDriverPlan.clickWasMade("clicked mods"))
        #expect(DottieJevDriverPlan.clickWasMade("opened mods"))
        #expect(!DottieJevDriverPlan.clickWasMade("not clicked: the user didn't say yes. Do nothing else."))
        #expect(!DottieJevDriverPlan.clickWasMade("stopped"))
        #expect(!DottieJevDriverPlan.clickWasMade("error: box_2d must be [ymin, xmin, ymax, xmax] from 0 to 1000"))
    }

    /// A file selected in the middle of the screen: too small to change the
    /// whole screen's thumbnail, but the spot itself clearly changed.
    @MainActor @Test func aSmallChangeAtTheClickedSpotIsSeen() throws {
        let before = try #require(greyPicture(selectedBox: nil))
        let after = try #require(greyPicture(selectedBox: CGRect(x: 480, y: 280, width: 40, height: 40)))
        func changed(atX centerX: Double, _ centerY: Double) -> Bool {
            DottieScreenSettle.targetRegionChanged(
                pickedOn: DottieJevDriver.regionThumbnail(of: before, centerX: centerX, centerY: centerY),
                now: DottieJevDriver.regionThumbnail(of: after, centerX: centerX, centerY: centerY)
            )
        }
        #expect(changed(atX: 500, 500))
        #expect(!changed(atX: 100, 100))
        #expect(!changed(atX: 990, 990))
    }

    private func greyPicture(selectedBox: CGRect?) -> CGImage? {
        guard let context = CGContext(data: nil, width: 1000, height: 600, bitsPerComponent: 8, bytesPerRow: 1000,
                                      space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return nil }
        context.setFillColor(gray: 1, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: 1000, height: 600))
        if let selectedBox {
            context.setFillColor(gray: 0.2, alpha: 1)
            context.fill(selectedBox)
        }
        return context.makeImage()
    }
}
