//
//  DottieContextWindow.swift
//  leanring-buddy
//
//  Dottie's context window (DottieContextWindowPlan has the rules): what
//  she holds of the conversation for every answer, kept on disk so it
//  survives relaunches, compacted into a running summary in the background
//  once it's nearly full (never before an answer, so no ask waits for it),
//  and shown in Home → Conversation with Compact and Start fresh. Voice
//  Dottie can read or clear it too (`context_window`).
//

import Combine
import Foundation

@MainActor
final class DottieContextWindow: ObservableObject {
    /// The one the companion made, for the voice tool.
    static weak var shared: DottieContextWindow?

    @Published private(set) var state: DottieContextWindowState
    /// Claude's window right now, for Home's meter.
    @Published private(set) var requestWindow: DottieContextWindowPlan.Window
    @Published private(set) var isCompacting = false

    private let conversationStore: ConversationStore
    private let stateFileURL: URL
    private var entriesSubscription: AnyCancellable?
    /// A failed compaction isn't retried for a minute.
    private var lastFailedCompactionAt: Date?

    init(conversationStore: ConversationStore, stateFileURL: URL? = nil) {
        self.conversationStore = conversationStore
        let applicationSupportDirectory = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let dottieDirectory = applicationSupportDirectory.appendingPathComponent("Dottie", isDirectory: true)
        try? FileManager.default.createDirectory(at: dottieDirectory, withIntermediateDirectories: true)
        let resolvedStateFileURL = stateFileURL ?? dottieDirectory.appendingPathComponent("context-window.json")
        self.stateFileURL = resolvedStateFileURL
        // Times are saved whole (not to the second), so a boundary falls
        // exactly between two messages.
        let savedState = DottieFileLoader.load(DottieContextWindowState.self, from: resolvedStateFileURL) ?? DottieContextWindowState()
        self.state = savedState
        self.requestWindow = DottieContextWindowPlan.window(
            liveExchanges: DottieContextWindowPlan.liveExchanges(from: conversationStore.entries, state: savedState),
            summary: savedState.summary,
            budgetTokens: DottieContextWindowPlan.requestTokenBudget
        )
        entriesSubscription = conversationStore.$entries
            .dropFirst()
            .sink { [weak self] newEntries in
                self?.refresh(entries: newEntries)
                self?.compactIfNeeded(entries: newEntries)
            }
    }

    // MARK: For the talker and Claude

    private var liveExchanges: [DottieContextExchange] {
        DottieContextWindowPlan.liveExchanges(from: conversationStore.entries, state: state)
    }

    /// The conversation as Claude gets it with each request.
    func contentsForRequest() -> [[String: Any]] {
        DottieContextWindowPlan.contents(of: requestWindow)
    }

    /// The talker's smaller share of the same window.
    func contentsForTalker() -> [[String: Any]] {
        let talkerWindow = DottieContextWindowPlan.window(
            liveExchanges: liveExchanges,
            summary: state.summary,
            budgetTokens: DottieContextWindowPlan.talkerTokenBudget
        )
        return DottieContextWindowPlan.contents(of: talkerWindow)
    }

    /// The newest part of the conversation for a screen job that starts now
    /// (DottieBrainTalk).
    func textForScreenJob() -> String {
        DottieContextWindowPlan.plainText(of: DottieContextWindowPlan.window(
            liveExchanges: liveExchanges, summary: state.summary, budgetTokens: DottieContextWindowPlan.screenJobTokenBudget
        ))
    }

    // MARK: Home's buttons

    /// Folds everything but the newest exchanges into the summary now.
    func compactNow() {
        Task { await compact(everything: true) }
    }

    /// Nothing said so far stays in the context; Home's messages stay.
    func startFresh() {
        state = DottieContextWindowPlan.stateAfterStartingFresh(newestEntry: conversationStore.entries.last, now: Date())
        save()
        refresh(entries: conversationStore.entries)
        DottieLog.notice("🧠 Context window started fresh")
    }

    /// Clearing Home's whole conversation clears the context with it.
    func clearEverything() {
        state = DottieContextWindowState()
        save()
        refresh(entries: conversationStore.entries)
    }

    // MARK: Compacting

    private func refresh(entries: [ConversationEntry]) {
        requestWindow = DottieContextWindowPlan.window(
            liveExchanges: DottieContextWindowPlan.liveExchanges(from: entries, state: state),
            summary: state.summary,
            budgetTokens: DottieContextWindowPlan.requestTokenBudget
        )
    }

    private func compactIfNeeded(entries: [ConversationEntry]) {
        guard !isCompacting else { return }
        if let lastFailedCompactionAt, Date().timeIntervalSince(lastFailedCompactionAt) < 60 { return }
        let currentLiveExchanges = DottieContextWindowPlan.liveExchanges(from: entries, state: state)
        guard DottieContextWindowPlan.needsCompacting(liveExchanges: currentLiveExchanges, summary: state.summary) else { return }
        Task { await compact(everything: false) }
    }

    private func compact(everything: Bool) async {
        guard !isCompacting else { return }
        let exchangesToFold = DottieContextWindowPlan.exchangesToFold(liveExchanges: liveExchanges, everything: everything)
        guard !exchangesToFold.isEmpty else { return }
        isCompacting = true
        defer { isCompacting = false }
        let startedAt = Date()
        let requestBody: [String: Any] = [
            "provider": "request",
            "model": DottieModelPicker.normalModelName,
            "systemInstruction": ["parts": [["text": DottieContextWindowPlan.compactionSystemInstruction]]],
            "contents": [["role": "user", "parts": [["text": DottieContextWindowPlan.compactionPrompt(
                previousSummary: state.summary, exchangesToFold: exchangesToFold
            )]]]],
            "generationConfig": ["maxOutputTokens": 900, "temperature": 0.2]
        ]
        let reply = await DottieChat.send(requestBody, timeout: 60)
        guard let newSummary = DottieContextWindowPlan.cleanedSummary(reply) else {
            lastFailedCompactionAt = Date()
            DottieLog.warning("⚠️ Couldn't compact the context window; the oldest messages stay as they are for now")
            return
        }
        lastFailedCompactionAt = nil
        state = DottieContextWindowPlan.stateAfterCompacting(state, newSummary: newSummary, foldedExchanges: exchangesToFold)
        save()
        refresh(entries: conversationStore.entries)
        let seconds = String(format: "%.1f", Date().timeIntervalSince(startedAt))
        DottieLog.notice("🧠 Compacted \(public: exchangesToFold.count) exchanges into the context summary in \(public: seconds) s; the window is \(public: DottieContextWindowPlan.percentText(requestWindow)) full")
    }

    private func save() {
        guard let encodedState = try? JSONEncoder().encode(state) else { return }
        DottieFileSaver.save(encodedState, to: stateFileURL)
    }
}

/// `context_window`: voice Dottie reads what she holds, compacts it or
/// starts fresh when the user asks ("what do you remember of our chat",
/// "start a fresh conversation").
enum DottieContextWindowTools: DottieToolModule {
    static var tools: [DottieTool] {
        [
            DottieTool(
                name: "context_window",
                description: """
                Dottie's context window: what she holds of this conversation for every answer (recent exchanges word for word, older ones as a summary). \
                status says how full it is and reads the summary; compact folds the older exchanges into the summary now; \
                start_fresh clears the context when the user asks for a fresh start or to forget this conversation (Home keeps the messages).
                """,
                parameters: [
                    "type": "object",
                    "properties": [
                        "action": ["type": "string", "enum": ["status", "compact", "start_fresh"]]
                    ],
                    "required": ["action"]
                ],
                run: { arguments in
                    guard let contextWindow = DottieContextWindow.shared else { return "The context window isn't ready yet." }
                    switch arguments["action"] as? String {
                    case "compact":
                        contextWindow.compactNow()
                        return "Compacting the older exchanges into the summary now."
                    case "start_fresh":
                        contextWindow.startFresh()
                        return "Started fresh: nothing said before this stays in the context. Home still shows the messages."
                    default:
                        return DottieContextWindowPlan.statusText(
                            window: contextWindow.requestWindow,
                            summarizedExchangeCount: contextWindow.state.summarizedExchangeCount
                        )
                    }
                }
            )
        ]
    }
}
