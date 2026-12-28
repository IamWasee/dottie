//
//  DottieContextWindowPlan.swift
//  leanring-buddy
//
//  The pure parts of Dottie's context window (Wasee, 14 Dec: "a context
//  window, like an actual visible one, that she doesn't forget in between
//  prompts"). It works the way Claude's does: every exchange stays word for
//  word, with what Dottie did, until the window is nearly full; then the
//  oldest part is folded into a running summary that stays at the top, so
//  she still knows it. It is measured in tokens, survives relaunches, and
//  Home shows how full it is, what's in it, and Compact and Start fresh.
//  Before, the talker saw the last 3 exchanges and Claude the last 4, each
//  line cut to 300 characters, so anything older was simply gone. Foundation
//  only, so it can be unit tested.
//

import Foundation

/// One exchange as the context window holds it, read from Home's saved
/// conversation.
struct DottieContextExchange: Equatable, Identifiable {
    let id: UUID
    let createdAt: Date
    let userText: String
    let dottieText: String
    /// What Dottie did while answering ("Opened youtube.com, Screen job").
    let didText: String

    init(id: UUID, createdAt: Date, userText: String, dottieText: String, didText: String = "") {
        self.id = id
        self.createdAt = createdAt
        self.userText = userText
        self.dottieText = dottieText
        self.didText = didText
    }

    init(conversationEntry: ConversationEntry) {
        self.init(
            id: conversationEntry.id,
            createdAt: conversationEntry.createdAt,
            userText: conversationEntry.userText,
            dottieText: conversationEntry.clickyText,
            didText: (conversationEntry.actionTags ?? []).map(\.title).joined(separator: ", ")
        )
    }
}

/// What's saved between launches: the summary and where it, and a fresh
/// start, end. The exchanges themselves are Home's saved conversation, so
/// deleting a message in Home takes it out of the context too.
struct DottieContextWindowState: Codable, Equatable {
    var summary: String = ""
    /// The newest exchange in the summary. Its time is kept too, for when
    /// the message itself is gone from Home.
    var summarizedThroughEntryID: UUID?
    var summarizedThrough: Date?
    /// "Start fresh": this exchange and every one before it are left out.
    var startedFreshAfterEntryID: UUID?
    var startedFreshAt: Date?
    /// How many exchanges the summary covers, for Home.
    var summarizedExchangeCount: Int = 0
}

enum DottieContextWindowPlan {
    /// Claude's window for the conversation (her prompt and tools come on
    /// top, cached). Claude Haiku reads 8,000 tokens for well under a tenth
    /// of a cent, and the conversation is cached between asks too.
    static let requestTokenBudget = 8_000
    /// The talker's share: its route has a small request size on the free
    /// plan, and it only chats.
    static let talkerTokenBudget = 1_500
    /// Compacting starts once the window is this full...
    static let compactWhenFullFraction = 0.85
    /// ...and folds the oldest exchanges until the rest fill this much.
    static let keepAfterCompactingFraction = 0.4
    /// The newest exchanges are never folded, so the thread of the moment
    /// stays word for word.
    static let newestExchangesNeverFolded = 2
    /// Home keeps 200 messages; compacting well before that means no
    /// message drops out of Home unsummarized.
    static let maximumLiveExchanges = 120
    /// One very long line (a pasted page) can't fill the window alone.
    static let lineCharacterLimit = 2_000
    /// About 600 tokens.
    static let summaryCharacterLimit = 2_400
    /// A time mark goes on an exchange this long after the one before.
    static let timeMarkGapSeconds: TimeInterval = 30 * 60
    /// Words that stand in for the turn's user line when Dottie spoke first.
    static let dottieSpokeFirstLine = "(Dottie spoke up on her own)"
    static let summaryTurnHeading = "(earlier in this conversation, summarized)"
    static let summaryTurnAnswer = "Got it, I remember all that."

    // MARK: Measuring

    /// About four characters a token for English, plus a little for each
    /// message's own markup. An estimate is enough to fill a window.
    static func estimatedTokens(_ text: String) -> Int {
        text.isEmpty ? 0 : (text.utf8.count + 3) / 4
    }

    static let tokensPerMessage = 4

    static func tokens(of exchange: DottieContextExchange) -> Int {
        estimatedTokens(userLine(of: exchange)) + estimatedTokens(dottieLine(of: exchange)) + 2 * tokensPerMessage
    }

    static func summaryTokens(_ summary: String) -> Int {
        summary.isEmpty ? 0 : estimatedTokens(summaryTurnHeading + "\n" + summary) + estimatedTokens(summaryTurnAnswer) + 2 * tokensPerMessage
    }

    // MARK: Which exchanges are live

    /// Home's exchanges that are neither in the summary nor before a fresh
    /// start, oldest first.
    static func liveExchanges(from entries: [ConversationEntry], state: DottieContextWindowState) -> [DottieContextExchange] {
        let firstLiveIndex = max(
            firstIndexAfter(entryID: state.summarizedThroughEntryID, date: state.summarizedThrough, in: entries),
            firstIndexAfter(entryID: state.startedFreshAfterEntryID, date: state.startedFreshAt, in: entries)
        )
        return entries[firstLiveIndex...].map(DottieContextExchange.init(conversationEntry:))
    }

    /// Where the exchanges after a boundary start: right after its message
    /// when Home still has it (times are saved to the second, so two
    /// messages can share one), else after its time.
    static func firstIndexAfter(entryID: UUID?, date: Date?, in entries: [ConversationEntry]) -> Int {
        if let entryID, let boundaryIndex = entries.firstIndex(where: { $0.id == entryID }) {
            return boundaryIndex + 1
        }
        guard let date else { return 0 }
        return entries.firstIndex(where: { $0.createdAt > date }) ?? entries.count
    }

    // MARK: The window

    struct Window: Equatable {
        var summary: String
        /// The exchanges that fit, oldest first.
        var exchanges: [DottieContextExchange]
        /// Live exchanges too old to fit (until compacting folds them).
        var leftOutCount: Int
        var usedTokens: Int
        var budgetTokens: Int

        var fillFraction: Double {
            budgetTokens > 0 ? min(1, Double(usedTokens) / Double(budgetTokens)) : 0
        }
    }

    /// The summary and as many of the newest exchanges as fit the budget.
    /// The newest exchange always goes in, cut if it must be.
    static func window(liveExchanges: [DottieContextExchange], summary: String, budgetTokens: Int) -> Window {
        var usedTokens = summaryTokens(summary)
        var fittingExchanges: [DottieContextExchange] = []
        for exchange in liveExchanges.reversed() {
            let exchangeTokens = tokens(of: exchange)
            if !fittingExchanges.isEmpty && usedTokens + exchangeTokens > budgetTokens { break }
            usedTokens += exchangeTokens
            fittingExchanges.insert(exchange, at: 0)
        }
        return Window(
            summary: summary,
            exchanges: fittingExchanges,
            leftOutCount: liveExchanges.count - fittingExchanges.count,
            usedTokens: usedTokens,
            budgetTokens: budgetTokens
        )
    }

    /// The window as Gemini contents: the summary as one remembered turn,
    /// then each exchange.
    static func contents(of window: Window, timeZone: TimeZone = .current) -> [[String: Any]] {
        var contents: [[String: Any]] = []
        if !window.summary.isEmpty {
            contents.append(["role": "user", "parts": [["text": summaryTurnHeading + "\n" + window.summary]]])
            contents.append(["role": "model", "parts": [["text": summaryTurnAnswer]]])
        }
        var previousExchangeDate: Date?
        for exchange in window.exchanges {
            var userText = userLine(of: exchange)
            if needsTimeMark(exchangeDate: exchange.createdAt, previousExchangeDate: previousExchangeDate) {
                userText = "[\(timeMark(for: exchange.createdAt, timeZone: timeZone))] " + userText
            }
            previousExchangeDate = exchange.createdAt
            contents.append(["role": "user", "parts": [["text": userText]]])
            contents.append(["role": "model", "parts": [["text": dottieLine(of: exchange)]]])
        }
        return contents
    }

    /// A screen job's share of the conversation, for what "it" or "the other
    /// one" in the request means.
    static let screenJobTokenBudget = 1_200

    /// The window as plain lines, for Claude while a screen job runs.
    static func plainText(of window: Window) -> String {
        var lines = window.summary.isEmpty ? [] : ["Earlier, summarized: " + window.summary]
        for exchange in window.exchanges {
            lines.append("User: " + userLine(of: exchange))
            lines.append("Dottie: " + dottieLine(of: exchange))
        }
        return lines.joined(separator: "\n")
    }

    static func userLine(of exchange: DottieContextExchange) -> String {
        let trimmedUserText = exchange.userText.trimmingCharacters(in: .whitespacesAndNewlines)
        return cut(trimmedUserText.isEmpty ? dottieSpokeFirstLine : trimmedUserText)
    }

    /// Dottie's words, with what she did, so "the page you opened" still
    /// means something three asks later.
    static func dottieLine(of exchange: DottieContextExchange) -> String {
        let spokenText = cut(exchange.dottieText.trimmingCharacters(in: .whitespacesAndNewlines))
        guard !exchange.didText.isEmpty else { return spokenText.isEmpty ? "(no answer)" : spokenText }
        return (spokenText.isEmpty ? "" : spokenText + "\n") + "[did: \(exchange.didText)]"
    }

    static func cut(_ line: String) -> String {
        line.count <= lineCharacterLimit ? line : String(line.prefix(lineCharacterLimit)) + "…"
    }

    /// The first exchange, and any after a long quiet, carries its day and
    /// time, so "earlier today" and "yesterday" mean something.
    static func needsTimeMark(exchangeDate: Date, previousExchangeDate: Date?) -> Bool {
        guard let previousExchangeDate else { return true }
        return exchangeDate.timeIntervalSince(previousExchangeDate) >= timeMarkGapSeconds
    }

    static func timeMark(for date: Date, timeZone: TimeZone) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = timeZone
        formatter.dateFormat = "EEE d MMM, h:mm a"
        return formatter.string(from: date)
    }

    // MARK: Compacting

    /// Whether the live exchanges (and summary) have grown past the point
    /// where the oldest should be folded into the summary.
    static func needsCompacting(liveExchanges: [DottieContextExchange], summary: String) -> Bool {
        guard liveExchanges.count > newestExchangesNeverFolded else { return false }
        if liveExchanges.count > maximumLiveExchanges { return true }
        let totalTokens = summaryTokens(summary) + liveExchanges.reduce(0) { $0 + tokens(of: $1) }
        return Double(totalTokens) > Double(requestTokenBudget) * compactWhenFullFraction
    }

    /// The oldest exchanges to fold, so the rest fill about
    /// `keepAfterCompactingFraction` of the window. `everything` (Compact
    /// now) folds all but the newest few.
    static func exchangesToFold(liveExchanges: [DottieContextExchange], everything: Bool = false) -> [DottieContextExchange] {
        let foldableCount = max(0, liveExchanges.count - newestExchangesNeverFolded)
        guard foldableCount > 0 else { return [] }
        if everything { return Array(liveExchanges.prefix(foldableCount)) }
        let keepTokens = Int(Double(requestTokenBudget) * keepAfterCompactingFraction)
        var keptTokens = 0
        var keptCount = 0
        for exchange in liveExchanges.reversed() {
            let exchangeTokens = tokens(of: exchange)
            if keptCount >= newestExchangesNeverFolded && keptTokens + exchangeTokens > keepTokens { break }
            keptTokens += exchangeTokens
            keptCount += 1
        }
        // Never keep so many that Home's limit is reached again at once.
        keptCount = min(keptCount, maximumLiveExchanges / 2)
        return Array(liveExchanges.prefix(max(0, liveExchanges.count - max(keptCount, newestExchangesNeverFolded))))
    }

    static let compactionSystemInstruction = """
    You keep the running summary of a conversation between Dottie, an assistant who lives on the user's Mac, and the user. \
    Merge the earlier summary and the new exchanges into one updated summary that Dottie reads before every answer, in place of the exchanges themselves.
    Keep: who the user is and what they told Dottie about themselves; their preferences, corrections and decisions; \
    what they asked for and what Dottie did (apps, pages, files, sheets, screen jobs, helpers) and how it ended; \
    promises and things still to do; names, numbers, links and file paths that may come up again.
    Drop: greetings, small talk, filler, and failed tries that a later try fixed.
    Write short plain lines, oldest first, under 300 words in all. Reply with the summary only.
    """

    static func compactionPrompt(previousSummary: String, exchangesToFold: [DottieContextExchange]) -> String {
        let exchangeLines = exchangesToFold.map { exchange in
            "User: \(userLine(of: exchange))\nDottie: \(dottieLine(of: exchange))"
        }.joined(separator: "\n\n")
        return """
        Earlier summary:
        \(previousSummary.isEmpty ? "(none yet)" : previousSummary)

        New exchanges to fold in:
        \(exchangeLines)
        """
    }

    /// The model's summary, tidied and kept to its size; nil when it wrote
    /// nothing usable, so the exchanges stay as they are.
    static func cleanedSummary(_ reply: String?) -> String? {
        guard let reply else { return nil }
        var lines = reply.components(separatedBy: .newlines)
        lines.removeAll { $0.trimmingCharacters(in: .whitespaces).hasPrefix("```") }
        let summary = lines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !summary.isEmpty else { return nil }
        guard summary.count > summaryCharacterLimit else { return summary }
        // Cut at the last line end that fits, so no line ends mid-word.
        let fittingText = String(summary.prefix(summaryCharacterLimit))
        if let lastLineBreak = fittingText.lastIndex(of: "\n") {
            return String(fittingText[..<lastLineBreak])
        }
        return fittingText
    }

    /// The state after folding `foldedExchanges` into `newSummary`.
    static func stateAfterCompacting(_ state: DottieContextWindowState, newSummary: String,
                                     foldedExchanges: [DottieContextExchange]) -> DottieContextWindowState {
        // Folded exchanges are the oldest live ones, in order.
        guard let lastFoldedExchange = foldedExchanges.last else { return state }
        var newState = state
        newState.summary = newSummary
        newState.summarizedThroughEntryID = lastFoldedExchange.id
        newState.summarizedThrough = lastFoldedExchange.createdAt
        newState.summarizedExchangeCount += foldedExchanges.count
        return newState
    }

    /// "Start fresh": nothing said so far stays in the context.
    static func stateAfterStartingFresh(newestEntry: ConversationEntry?, now: Date) -> DottieContextWindowState {
        var freshState = DottieContextWindowState()
        freshState.startedFreshAfterEntryID = newestEntry?.id
        freshState.startedFreshAt = newestEntry?.createdAt ?? now
        return freshState
    }

    // MARK: Home

    /// "23%" for the meter.
    static func percentText(_ window: Window) -> String {
        "\(Int((window.fillFraction * 100).rounded()))%"
    }

    /// "1,840 of 8,000 tokens".
    static func tokensText(_ window: Window) -> String {
        let numberFormatter = NumberFormatter()
        numberFormatter.numberStyle = .decimal
        numberFormatter.locale = Locale(identifier: "en_US")
        let used = numberFormatter.string(from: NSNumber(value: window.usedTokens)) ?? "\(window.usedTokens)"
        let budget = numberFormatter.string(from: NSNumber(value: window.budgetTokens)) ?? "\(window.budgetTokens)"
        return "\(used) of \(budget) tokens"
    }

    /// The first exchange Dottie still holds word for word, so Home can put
    /// a line above it; nil when she holds every message Home shows.
    static func firstRememberedEntryID(window: Window, entries: [ConversationEntry]) -> UUID? {
        guard let firstExchange = window.exchanges.first,
              let firstEntry = entries.first, firstEntry.id != firstExchange.id else { return nil }
        return firstExchange.id
    }

    /// What a voice ask about the context hears.
    static func statusText(window: Window, summarizedExchangeCount: Int) -> String {
        var parts = ["Context window \(percentText(window)) full (\(tokensText(window)))."]
        parts.append("\(window.exchanges.count) recent exchange\(window.exchanges.count == 1 ? "" : "s") word for word.")
        if !window.summary.isEmpty {
            parts.append("A summary of \(summarizedExchangeCount) earlier exchange\(summarizedExchangeCount == 1 ? "" : "s"):\n\(window.summary)")
        }
        return parts.joined(separator: " ")
    }
}
