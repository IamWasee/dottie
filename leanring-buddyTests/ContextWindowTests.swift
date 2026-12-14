//
//  ContextWindowTests.swift
//  leanring-buddyTests
//
//  Unit tests for Dottie's context window (DottieContextWindowPlan and
//  DottieContextWindow): measuring, which exchanges are live, filling the
//  window from the newest back, the contents Claude and the talker get
//  (summary first, time marks, what she did), when and what to compact,
//  the summary's tidying, starting fresh, Home's meter and line, saving
//  across launches, the talker and Claude bodies, the voice tool, a long
//  conversation from start to compaction, and speed checks.
//

import Foundation
import Testing
@testable import Dottie

private typealias Plan = DottieContextWindowPlan

private let startDate = Date(timeIntervalSince1970: 1_800_000_000)

private func exchange(_ number: Int, user: String? = nil, dottie: String? = nil, did: String = "",
                      minutesAfterStart: Double? = nil) -> DottieContextExchange {
    DottieContextExchange(
        id: UUID(),
        createdAt: startDate.addingTimeInterval((minutesAfterStart ?? Double(number)) * 60),
        userText: user ?? "question \(number)",
        dottieText: dottie ?? "answer \(number)",
        didText: did
    )
}

private func entry(_ number: Int, user: String? = nil, dottie: String? = nil, tags: [ConversationActionTag] = []) -> ConversationEntry {
    ConversationEntry(
        id: UUID(),
        createdAt: startDate.addingTimeInterval(Double(number) * 60),
        inputKind: .voice,
        userText: user ?? "question \(number)",
        clickyText: dottie ?? "answer \(number)",
        imageFileNames: nil,
        actionTags: tags.isEmpty ? nil : tags
    )
}

private func texts(_ contents: [[String: Any]]) -> [String] {
    contents.compactMap { (($0["parts"] as? [[String: Any]])?.first?["text"]) as? String }
}

private func roles(_ contents: [[String: Any]]) -> [String] {
    contents.compactMap { $0["role"] as? String }
}

/// About `tokenCount` tokens of words.
private func words(tokens tokenCount: Int) -> String {
    String(repeating: "word ", count: tokenCount * 4 / 5)
}

@MainActor
struct ContextWindowMeasuringTests {

    @Test func tokensAreAboutFourCharactersEach() {
        #expect(Plan.estimatedTokens("") == 0)
        #expect(Plan.estimatedTokens("abcd") == 1)
        #expect(Plan.estimatedTokens("abcde") == 2)
        #expect(Plan.estimatedTokens(String(repeating: "a", count: 4000)) == 1000)
    }

    @Test func anExchangeCountsBothLinesAndTheirMarkup() {
        let shortExchange = exchange(1, user: "hi", dottie: "hey")
        let expectedTokens: Int = 2 + 2 * Plan.tokensPerMessage
        #expect(Plan.tokens(of: shortExchange) == expectedTokens)
        #expect(Plan.summaryTokens("") == 0)
        #expect(Plan.summaryTokens("The user is Wasee.") > Plan.estimatedTokens("The user is Wasee."))
    }

    @Test func anEntryBecomesAnExchangeWithWhatDottieDid() {
        let openedEntry = entry(3, user: "open youtube", dottie: "done", tags: [
            ConversationActionTag(title: "Opened youtube.com", systemImageName: "safari"),
            ConversationActionTagPlan.screenJobTag
        ])
        let openedExchange = DottieContextExchange(conversationEntry: openedEntry)
        #expect(openedExchange.id == openedEntry.id)
        #expect(openedExchange.userText == "open youtube")
        #expect(openedExchange.didText == "Opened youtube.com, Screen job")
        #expect(DottieContextExchange(conversationEntry: entry(4)).didText.isEmpty)
    }
}

@MainActor
struct ContextWindowLiveExchangeTests {

    @Test func everythingIsLiveWithNoSummaryOrFreshStart() {
        let entries = (1...5).map { entry($0) }
        #expect(Plan.liveExchanges(from: entries, state: DottieContextWindowState()).map(\.id) == entries.map(\.id))
    }

    @Test func summarizedAndPreFreshStartExchangesAreLeftOut() {
        let entries = (1...6).map { entry($0) }
        var state = DottieContextWindowState()
        state.summarizedThrough = entries[1].createdAt
        #expect(Plan.liveExchanges(from: entries, state: state).map(\.id) == entries[2...].map(\.id))
        state.startedFreshAt = entries[3].createdAt
        #expect(Plan.liveExchanges(from: entries, state: state).map(\.id) == entries[4...].map(\.id))
        // The later of the two counts, whichever it is.
        state.startedFreshAt = entries[0].createdAt
        #expect(Plan.liveExchanges(from: entries, state: state).map(\.id) == entries[2...].map(\.id))
    }

    @Test func theBoundarysMessageWinsOverItsTime() {
        // Two messages in one second: saved times can't tell them apart, the
        // message itself can.
        let sameSecond = Date(timeIntervalSince1970: 1_800_000_000)
        let first = ConversationEntry(id: UUID(), createdAt: sameSecond, inputKind: .voice, userText: "a", clickyText: "b")
        let second = ConversationEntry(id: UUID(), createdAt: sameSecond, inputKind: .voice, userText: "c", clickyText: "d")
        var state = DottieContextWindowState()
        state.summarizedThroughEntryID = first.id
        state.summarizedThrough = sameSecond
        #expect(Plan.liveExchanges(from: [first, second], state: state).map(\.id) == [second.id])
        // Once Home no longer has the message, its time is used.
        #expect(Plan.liveExchanges(from: [second], state: state).isEmpty)
        #expect(Plan.firstIndexAfter(entryID: nil, date: nil, in: [first, second]) == 0)
        #expect(Plan.firstIndexAfter(entryID: nil, date: sameSecond.addingTimeInterval(1), in: [first, second]) == 2)
    }

    @Test func aMessageDeletedInHomeLeavesTheContext() {
        var entries = (1...4).map { entry($0) }
        let deletedID = entries[2].id
        entries.remove(at: 2)
        #expect(!Plan.liveExchanges(from: entries, state: DottieContextWindowState()).map(\.id).contains(deletedID))
    }
}

@MainActor
struct ContextWindowFillingTests {

    @Test func everythingFitsWhenItIsSmall() {
        let exchanges = (1...10).map { exchange($0) }
        let window = Plan.window(liveExchanges: exchanges, summary: "", budgetTokens: Plan.requestTokenBudget)
        #expect(window.exchanges == exchanges)
        #expect(window.leftOutCount == 0)
        let allExchangeTokens: Int = exchanges.reduce(0) { $0 + Plan.tokens(of: $1) }
        #expect(window.usedTokens == allExchangeTokens)
        #expect(window.fillFraction < 0.1)
    }

    @Test func theNewestFillTheWindowAndTheOldestWait() {
        let exchanges = (1...20).map { exchange($0, user: words(tokens: 100)) }
        let window = Plan.window(liveExchanges: exchanges, summary: "", budgetTokens: 1_000)
        #expect(window.usedTokens <= 1_000)
        #expect(window.exchanges.last == exchanges.last)
        #expect(window.exchanges.count + window.leftOutCount == 20)
        #expect(window.leftOutCount > 0)
        #expect(Array(exchanges.suffix(window.exchanges.count)) == window.exchanges)
    }

    @Test func theSummaryTakesItsShareFirst() {
        let exchanges = (1...20).map { exchange($0, user: words(tokens: 100)) }
        let withoutSummary = Plan.window(liveExchanges: exchanges, summary: "", budgetTokens: 1_000)
        let withSummary = Plan.window(liveExchanges: exchanges, summary: words(tokens: 400), budgetTokens: 1_000)
        #expect(withSummary.exchanges.count < withoutSummary.exchanges.count)
        #expect(withSummary.usedTokens <= 1_000)
    }

    @Test func theNewestExchangeAlwaysGoesInEvenWhenHuge() {
        let hugeExchange = exchange(1, user: String(repeating: "x", count: 50_000))
        let window = Plan.window(liveExchanges: [hugeExchange], summary: "", budgetTokens: 100)
        #expect(window.exchanges == [hugeExchange])
        #expect(window.fillFraction == 1)
    }

    @Test func anEmptyWindowIsEmpty() {
        let window = Plan.window(liveExchanges: [], summary: "", budgetTokens: Plan.requestTokenBudget)
        #expect(window.exchanges.isEmpty)
        #expect(window.usedTokens == 0)
        #expect(window.fillFraction == 0)
        #expect(Plan.contents(of: window).isEmpty)
        #expect(Plan.window(liveExchanges: [], summary: "", budgetTokens: 0).fillFraction == 0)
    }
}

@MainActor
struct ContextWindowContentsTests {

    @Test func theSummaryComesFirstThenEachExchangeInTurn() {
        let exchanges = [exchange(1), exchange(2)]
        let window = Plan.window(liveExchanges: exchanges, summary: "The user is Wasee.", budgetTokens: Plan.requestTokenBudget)
        let contents = Plan.contents(of: window, timeZone: TimeZone(identifier: "Asia/Dhaka")!)
        #expect(roles(contents) == ["user", "model", "user", "model", "user", "model"])
        let lines = texts(contents)
        #expect(lines[0] == Plan.summaryTurnHeading + "\nThe user is Wasee.")
        #expect(lines[1] == Plan.summaryTurnAnswer)
        #expect(lines[3] == "answer 1")
        #expect(lines[4] == "question 2")
    }

    @Test func theFirstExchangeAndOnesAfterAQuietCarryTheirTime() {
        let dhaka = TimeZone(identifier: "Asia/Dhaka")!
        let exchanges = [exchange(1, minutesAfterStart: 0), exchange(2, minutesAfterStart: 5), exchange(3, minutesAfterStart: 125)]
        let lines = texts(Plan.contents(of: Plan.window(liveExchanges: exchanges, summary: "", budgetTokens: 8_000), timeZone: dhaka))
        // 1,800,000,000 seconds is Fri 15 Jan 2027, 08:00 UTC, 2:00 PM in Dhaka.
        #expect(lines[0] == "[Fri 15 Jan, 2:00 PM] question 1")
        #expect(lines[2] == "question 2")
        #expect(lines[4] == "[Fri 15 Jan, 4:05 PM] question 3")
    }

    @Test func dottieSayingWhatSheDidIsKept() {
        let openedExchange = exchange(1, user: "open youtube", dottie: "it's open", did: "Opened youtube.com")
        #expect(Plan.dottieLine(of: openedExchange) == "it's open\n[did: Opened youtube.com]")
        #expect(Plan.dottieLine(of: exchange(2, dottie: "", did: "Screen job")) == "[did: Screen job]")
        #expect(Plan.dottieLine(of: exchange(3, dottie: "  ")) == "(no answer)")
    }

    @Test func aTurnDottieStartedHerselfIsMarked() {
        #expect(Plan.userLine(of: exchange(1, user: "")) == Plan.dottieSpokeFirstLine)
        #expect(Plan.userLine(of: exchange(2, user: "(the on-screen job asks you something)")) == "(the on-screen job asks you something)")
    }

    @Test func aVeryLongLineIsCut() {
        let longLine = Plan.userLine(of: exchange(1, user: String(repeating: "a", count: 10_000)))
        #expect(longLine.count == Plan.lineCharacterLimit + 1)
        #expect(longLine.hasSuffix("…"))
        #expect(Plan.cut("short") == "short")
    }

    @Test func aTimeMarkNeedsAQuietOfHalfAnHour() {
        #expect(Plan.needsTimeMark(exchangeDate: startDate, previousExchangeDate: nil))
        let twentyNineMinutesLater = startDate.addingTimeInterval(1_740)
        let thirtyMinutesLater = startDate.addingTimeInterval(1_800)
        #expect(!Plan.needsTimeMark(exchangeDate: twentyNineMinutesLater, previousExchangeDate: startDate))
        #expect(Plan.needsTimeMark(exchangeDate: thirtyMinutesLater, previousExchangeDate: startDate))
    }
}

@MainActor
struct ContextWindowCompactingTests {

    @Test func aSmallConversationIsNeverCompacted() {
        #expect(!Plan.needsCompacting(liveExchanges: (1...10).map { exchange($0) }, summary: ""))
        // Two huge exchanges are the newest, which are never folded.
        let twoHuge = (1...2).map { exchange($0, user: words(tokens: 5_000)) }
        #expect(!Plan.needsCompacting(liveExchanges: twoHuge, summary: ""))
    }

    @Test func aNearlyFullWindowIsCompacted() {
        let exchanges = (1...30).map { exchange($0, user: words(tokens: 250)) }
        #expect(Plan.needsCompacting(liveExchanges: exchanges, summary: ""))
    }

    @Test func manyShortExchangesAreCompactedBeforeHomeDropsThem() {
        let exchanges = (1...(Plan.maximumLiveExchanges + 1)).map { exchange($0, user: "hi", dottie: "hey") }
        #expect(Plan.needsCompacting(liveExchanges: exchanges, summary: ""))
        let folded = Plan.exchangesToFold(liveExchanges: exchanges)
        #expect(exchanges.count - folded.count <= Plan.maximumLiveExchanges / 2)
    }

    @Test func theOldestAreFoldedUntilTheRestFillAboutTwoFifths() {
        let exchanges = (1...40).map { exchange($0, user: words(tokens: 200)) }
        let folded = Plan.exchangesToFold(liveExchanges: exchanges)
        #expect(!folded.isEmpty)
        #expect(Array(exchanges.prefix(folded.count)) == folded)
        let kept = exchanges.suffix(exchanges.count - folded.count)
        let keptTokens = kept.reduce(0) { $0 + Plan.tokens(of: $1) }
        let keepTokens = Int(Double(Plan.requestTokenBudget) * Plan.keepAfterCompactingFraction)
        #expect(keptTokens <= keepTokens)
        #expect(kept.count >= Plan.newestExchangesNeverFolded)
    }

    @Test func compactNowFoldsAllButTheNewest() {
        let exchanges = (1...6).map { exchange($0) }
        #expect(Plan.exchangesToFold(liveExchanges: exchanges, everything: true) == Array(exchanges.prefix(4)))
        #expect(Plan.exchangesToFold(liveExchanges: Array(exchanges.prefix(2)), everything: true).isEmpty)
        #expect(Plan.exchangesToFold(liveExchanges: [], everything: false).isEmpty)
    }

    @Test func exchangesAsLongAsTheyGetAreFoldedUntilTheRestFit() {
        // Each line is cut to 2,000 characters, so each of these is about
        // 1,000 tokens: three fit the 3,200 tokens kept, two are folded.
        let exchanges = (1...5).map { exchange($0, user: words(tokens: 3_000), dottie: words(tokens: 3_000)) }
        let folded = Plan.exchangesToFold(liveExchanges: exchanges)
        #expect(folded == Array(exchanges.prefix(2)))
    }

    @Test func theCompactionPromptHasTheOldSummaryAndTheExchanges() {
        let prompt = Plan.compactionPrompt(previousSummary: "", exchangesToFold: [exchange(1, user: "I'm Wasee", dottie: "hi Wasee", did: "Saved a memory")])
        #expect(prompt.contains("(none yet)"))
        #expect(prompt.contains("User: I'm Wasee"))
        #expect(prompt.contains("Dottie: hi Wasee\n[did: Saved a memory]"))
        #expect(Plan.compactionPrompt(previousSummary: "Likes tea.", exchangesToFold: []).contains("Likes tea."))
        #expect(Plan.compactionSystemInstruction.contains("summary only"))
    }

    @Test func theSummaryIsTidiedAndKeptToItsSize() {
        #expect(Plan.cleanedSummary(nil) == nil)
        #expect(Plan.cleanedSummary("  \n ") == nil)
        #expect(Plan.cleanedSummary("```\nThe user is Wasee.\n```") == "The user is Wasee.")
        let longSummary = (1...400).map { "Line \($0) about the user." }.joined(separator: "\n")
        let cleaned = Plan.cleanedSummary(longSummary)
        #expect((cleaned?.count ?? 0) <= Plan.summaryCharacterLimit)
        #expect(cleaned?.hasSuffix("about the user.") == true)
        let oneLongLine = String(repeating: "a", count: 5_000)
        #expect(Plan.cleanedSummary(oneLongLine)?.count == Plan.summaryCharacterLimit)
    }

    @Test func compactingMovesTheSummaryLineAndCountsWhatItFolded() {
        let folded = [exchange(1), exchange(2), exchange(3)]
        let state = Plan.stateAfterCompacting(DottieContextWindowState(), newSummary: "New.", foldedExchanges: folded)
        #expect(state.summary == "New.")
        #expect(state.summarizedThrough == folded[2].createdAt)
        #expect(state.summarizedThroughEntryID == folded[2].id)
        #expect(state.summarizedExchangeCount == 3)
        let again = Plan.stateAfterCompacting(state, newSummary: "Newer.", foldedExchanges: [exchange(5)])
        #expect(again.summarizedExchangeCount == 4)
        #expect(again.summarizedThrough == exchange(5).createdAt)
        #expect(Plan.stateAfterCompacting(state, newSummary: "x", foldedExchanges: []) == state)
    }

    @Test func startingFreshDropsTheSummaryAndEverythingSaid() {
        let newestEntry = entry(7)
        let state = Plan.stateAfterStartingFresh(newestEntry: newestEntry, now: startDate.addingTimeInterval(99_999))
        #expect(state.summary.isEmpty)
        #expect(state.summarizedExchangeCount == 0)
        #expect(state.summarizedThrough == nil)
        #expect(state.startedFreshAfterEntryID == newestEntry.id)
        #expect(state.startedFreshAt == newestEntry.createdAt)
        let emptyState = Plan.stateAfterStartingFresh(newestEntry: nil, now: startDate)
        #expect(emptyState.startedFreshAt == startDate)
        #expect(emptyState.startedFreshAfterEntryID == nil)
    }
}

@MainActor
struct ContextWindowHomeTests {

    @Test func theMeterSaysHowFull() {
        let window = Plan.Window(summary: "", exchanges: [], leftOutCount: 0, usedTokens: 1_840, budgetTokens: 8_000)
        #expect(Plan.percentText(window) == "23%")
        #expect(Plan.tokensText(window) == "1,840 of 8,000 tokens")
    }

    @Test func theLineGoesAboveTheOldestMessageHeldWordForWord() {
        let entries = (1...5).map { entry($0) }
        var state = DottieContextWindowState()
        let wholeWindow = Plan.window(liveExchanges: Plan.liveExchanges(from: entries, state: state), summary: "", budgetTokens: 8_000)
        #expect(Plan.firstRememberedEntryID(window: wholeWindow, entries: entries) == nil)
        state.summarizedThrough = entries[1].createdAt
        let laterWindow = Plan.window(liveExchanges: Plan.liveExchanges(from: entries, state: state), summary: "s", budgetTokens: 8_000)
        #expect(Plan.firstRememberedEntryID(window: laterWindow, entries: entries) == entries[2].id)
        let emptyWindow = Plan.window(liveExchanges: [], summary: "", budgetTokens: 8_000)
        #expect(Plan.firstRememberedEntryID(window: emptyWindow, entries: entries) == nil)
    }

    @Test func theStatusReadsTheSummary() {
        let window = Plan.window(liveExchanges: [exchange(1)], summary: "The user is Wasee.", budgetTokens: 8_000)
        let status = Plan.statusText(window: window, summarizedExchangeCount: 12)
        #expect(status.contains("1 recent exchange word for word"))
        #expect(status.contains("12 earlier exchanges"))
        #expect(status.contains("The user is Wasee."))
        let plainStatus = Plan.statusText(window: Plan.window(liveExchanges: [], summary: "", budgetTokens: 8_000), summarizedExchangeCount: 0)
        #expect(!plainStatus.contains("summary"))
    }
}

@MainActor
struct ContextWindowStoreTests {

    private func temporaryStateFileURL() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("context-window-test-\(UUID().uuidString).json")
    }

    @Test func startingFreshIsSavedAndReadBackAfterARelaunch() throws {
        let stateFileURL = temporaryStateFileURL()
        defer { try? FileManager.default.removeItem(at: stateFileURL) }
        let conversationStore = ConversationStore()
        let contextWindow = DottieContextWindow(conversationStore: conversationStore, stateFileURL: stateFileURL)
        contextWindow.startFresh()
        #expect(contextWindow.requestWindow.exchanges.isEmpty)
        #expect(FileManager.default.fileExists(atPath: stateFileURL.path))
        let relaunchedWindow = DottieContextWindow(conversationStore: conversationStore, stateFileURL: stateFileURL)
        #expect(relaunchedWindow.state == contextWindow.state)
        #expect(relaunchedWindow.contentsForRequest().isEmpty)
        #expect(relaunchedWindow.contentsForTalker().isEmpty)
        relaunchedWindow.clearEverything()
        #expect(relaunchedWindow.state == DottieContextWindowState())
    }
}

@MainActor
struct ContextWindowPlaceTests {

    @Test func theTalkerGetsTheWindowsShareWhenGiven() throws {
        let window = Plan.window(liveExchanges: (1...8).map { exchange($0) }, summary: "The user is Wasee.", budgetTokens: Plan.talkerTokenBudget)
        let body = DottieTalkerProtocol.talkerRequestBody(transcript: "what's my name?", exchanges: [], personalityLine: "",
                                                          historyContents: Plan.contents(of: window))
        let contents = try #require(body["contents"] as? [[String: Any]])
        // The summary's two turns, eight exchanges of two turns, and the new ask.
        let expectedContentCount = 19
        #expect(contents.count == expectedContentCount)
        #expect(texts(contents).first?.contains("The user is Wasee.") == true)
        #expect(texts(contents).last == "what's my name?")
    }

    @Test func claudesBodyAsksForTheConversationToBeCached() {
        let body = DottieTalkerProtocol.requestBody(systemPrompt: "rules", conversation: [], toolDeclarations: [])
        #expect(body["cacheConversation"] as? Bool == true)
    }

    @Test func claudeIsToldHowToReadTheConversation() {
        let prompt = DottieTalkerProtocol.requestSystemPrompt(personalityLine: "", profile: "")
        #expect(prompt.contains("[did: …]"))
        #expect(prompt.contains("don't remember"))
    }

    @Test func theVoiceToolIsThereAndCountedApart() {
        #expect(DottieToolRegistry.handles("context_window", for: .voice))
        #expect(DottieCostCategory.category(forCallerFile: "Dottie/DottieContextWindow.swift") == "context_window")
    }

    @Test func theTalkersShareFitsItsSmallRoute() {
        // The talker's route takes about 7,000 tokens on the free plan; its
        // prompt and tool are about 400, so the window's share leaves room.
        #expect(Plan.talkerTokenBudget + Plan.estimatedTokens(DottieTalkerProtocol.talkerSystemPrompt(personalityLine: "")) < 3_000)
        #expect(Plan.summaryCharacterLimit / 4 < Plan.talkerTokenBudget)
    }
}

@MainActor
struct ContextWindowJourneyTests {

    /// A long afternoon: 60 exchanges of about 150 tokens each overflow the
    /// window, compacting folds the oldest into a summary, and the window
    /// after it holds the summary first and the newest word for word.
    @Test func aLongConversationIsCompactedAndStillKnown() {
        let entries = (1...60).map { entry($0, user: "question \($0) " + words(tokens: 70), dottie: "answer \($0) " + words(tokens: 70)) }
        var state = DottieContextWindowState()
        var liveExchanges = Plan.liveExchanges(from: entries, state: state)
        #expect(Plan.needsCompacting(liveExchanges: liveExchanges, summary: state.summary))
        let folded = Plan.exchangesToFold(liveExchanges: liveExchanges)
        let modelReply = "```\n- The user is Wasee.\n- Dottie opened youtube.com.\n```"
        let newSummary = Plan.cleanedSummary(modelReply)
        #expect(newSummary == "- The user is Wasee.\n- Dottie opened youtube.com.")
        state = Plan.stateAfterCompacting(state, newSummary: newSummary ?? "", foldedExchanges: folded)
        liveExchanges = Plan.liveExchanges(from: entries, state: state)
        #expect(!Plan.needsCompacting(liveExchanges: liveExchanges, summary: state.summary))
        let window = Plan.window(liveExchanges: liveExchanges, summary: state.summary, budgetTokens: Plan.requestTokenBudget)
        #expect(window.leftOutCount == 0)
        #expect(window.exchanges.last?.id == entries.last?.id)
        #expect(window.fillFraction < Plan.compactWhenFullFraction)
        let lines = texts(Plan.contents(of: window))
        #expect(lines.first?.contains("The user is Wasee.") == true)
        #expect(lines.contains { $0.hasPrefix("answer 60") })
        #expect(!lines.contains { $0.contains("question 1 ") })
    }
}

@MainActor
struct ContextWindowSpeedTests {

    /// Filling the window for every ask with Home's 200 messages is far
    /// under a frame's work, so it never slows an answer.
    @Test func fillingTheWindowIsQuick() {
        let entries = (1...200).map { entry($0, user: words(tokens: 60), dottie: words(tokens: 60)) }
        let startedAt = Date()
        for _ in 0..<50 {
            let liveExchanges = Plan.liveExchanges(from: entries, state: DottieContextWindowState())
            let window = Plan.window(liveExchanges: liveExchanges, summary: words(tokens: 500), budgetTokens: Plan.requestTokenBudget)
            _ = Plan.contents(of: window)
            _ = Plan.needsCompacting(liveExchanges: liveExchanges, summary: "")
            _ = Plan.exchangesToFold(liveExchanges: liveExchanges)
        }
        #expect(Date().timeIntervalSince(startedAt) < 2)
    }
}
