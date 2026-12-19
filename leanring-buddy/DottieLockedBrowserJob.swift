//
//  DottieLockedBrowserJob.swift
//  leanring-buddy
//
//  Runs a web job inside the browser while the Mac is locked (Wasee,
//  12 Dec), so it doesn't wait for the unlock: read the page as numbered
//  parts (DottieBrowser.readNumberedPage), ask the model for one move
//  (DottieLockedBrowserPlan), do it in the page, and look again, until the
//  job is done or it needs the real screen. Buttons that buy, send, post
//  or delete, passwords, and anything outside the browser wait for the
//  unlock, where the screen job carries on from the note this leaves.
//

import Foundation

@MainActor
final class DottieLockedBrowserJob {
    enum Outcome {
        /// Done; the answer is what to tell the user.
        case finished(answer: String, moveSummaries: [String])
        /// It needs the real screen: the job waits for the unlock.
        case needsTheScreen(reason: String, moveSummaries: [String])
        /// The user stopped it, or the Mac unlocked and the screen job takes over.
        case stopped(moveSummaries: [String])
    }

    /// How long the model gets for one move.
    private static let moveTimeoutSeconds: TimeInterval = 30
    /// How long a page gets to load after a move.
    private static let longestPageWaitSeconds = 5.0
    /// The shortest wait after a move, so a page that starts loading a
    /// moment later isn't read half-drawn.
    private static let shortestPageWaitSeconds = 0.5
    /// Answers that weren't a move in a row before it gives up.
    private static let unreadableAnswerLimit = 2

    private(set) var isRunning = false
    private var wasStopped = false

    func stop() {
        wasStopped = true
    }

    func run(taskText: String) async -> Outcome {
        isRunning = true
        wasStopped = false
        DottieKeepAwake.shared.hold(.screenJob, true)
        defer {
            isRunning = false
            DottieKeepAwake.shared.hold(.screenJob, false)
        }
        var moveSummaries: [String] = []
        var unreadableAnswerCount = 0
        DottieLog.notice("🔒🌐 Locked web job started in the browser: \(taskText)")

        for _ in 0..<DottieLockedBrowserPlan.maximumMoves {
            if wasStopped { return .stopped(moveSummaries: moveSummaries) }
            let pageText: String
            switch await DottieBrowser.readNumberedPage() {
            case .page(let readPageText):
                pageText = readPageText
            case .unavailable(let reason):
                DottieLog.warning("🔒🌐 Couldn't read the page while locked: \(reason)")
                return .needsTheScreen(reason: "the browser didn't let Dottie read the page", moveSummaries: moveSummaries)
            }
            if wasStopped { return .stopped(moveSummaries: moveSummaries) }

            let prompt = DottieLockedBrowserPlan.stepPrompt(taskText: taskText, moveSummaries: moveSummaries, pageText: pageText)
            guard let replyText = await Self.askForMove(prompt: prompt) else {
                return .needsTheScreen(reason: "the model couldn't be reached", moveSummaries: moveSummaries)
            }
            if wasStopped { return .stopped(moveSummaries: moveSummaries) }
            guard let move = DottieLockedBrowserPlan.move(fromReply: replyText) else {
                unreadableAnswerCount += 1
                if unreadableAnswerCount >= Self.unreadableAnswerLimit {
                    return .needsTheScreen(reason: "the model's answers weren't moves", moveSummaries: moveSummaries)
                }
                continue
            }
            unreadableAnswerCount = 0

            let partNames = DottieLockedBrowserPlan.partNames(inPageText: pageText)
            switch move {
            case .done(let answer):
                DottieLog.notice("🔒🌐 Locked web job done in \(moveSummaries.count) moves")
                return .finished(answer: answer, moveSummaries: moveSummaries)
            case .needsTheScreen(let reason):
                return .needsTheScreen(reason: reason, moveSummaries: moveSummaries)
            case .click(let partNumber):
                let partName = partNames[partNumber] ?? ""
                if DottieLockedBrowserPlan.isRiskyButton(named: partName) {
                    return .needsTheScreen(reason: "\"\(partName)\" needs the user's yes", moveSummaries: moveSummaries)
                }
                let clickAnswer = await DottieBrowser.clickNumberedPart(partNumber)
                moveSummaries.append(DottieLockedBrowserPlan.summary(of: move, partName: partName) + Self.failureNote(clickAnswer))
            case .type(let partNumber, let text, let pressesReturn):
                let partName = partNames[partNumber] ?? ""
                if DottieLockedBrowserPlan.isPasswordBox(partNumber: partNumber, pageText: pageText) {
                    return .needsTheScreen(reason: "it needs a password", moveSummaries: moveSummaries)
                }
                let typeAnswer = await DottieBrowser.typeIntoNumberedPart(partNumber, text: text, pressesReturn: pressesReturn)
                if typeAnswer == "PASSWORD" {
                    return .needsTheScreen(reason: "it needs a password", moveSummaries: moveSummaries)
                }
                moveSummaries.append(DottieLockedBrowserPlan.summary(of: move, partName: partName) + Self.failureNote(typeAnswer))
            case .open(let address):
                let openAnswer = await DottieBrowser.openInFrontTabQuietly(DottieLockedBrowserPlan.normalizedAddress(address))
                moveSummaries.append(DottieLockedBrowserPlan.summary(of: move, partName: nil) + Self.failureNote(openAnswer))
            case .scroll(let goesDown):
                let scrollAnswer = await DottieBrowser.scrollPage(goesDown: goesDown)
                moveSummaries.append(DottieLockedBrowserPlan.summary(of: move, partName: nil) + Self.failureNote(scrollAnswer))
            case .back:
                let backAnswer = await DottieBrowser.goBackInPage()
                moveSummaries.append(DottieLockedBrowserPlan.summary(of: move, partName: nil) + Self.failureNote(backAnswer))
            }
            DottieLog.notice("🔒🌐 Locked web job move \(moveSummaries.count): \(moveSummaries.last ?? "")")
            await Self.waitForPageToSettle()
        }
        return .needsTheScreen(reason: "it took more than \(DottieLockedBrowserPlan.maximumMoves) moves", moveSummaries: moveSummaries)
    }

    /// Nothing for a move that worked; the page's own answer otherwise, so
    /// the model sees it failed and tries something else.
    private static func failureNote(_ pageAnswer: String) -> String {
        if pageAnswer == "OK" || pageAnswer.hasPrefix("OK ") { return "" }
        return " (didn't work: \(pageAnswer.prefix(80)))"
    }

    private static func waitForPageToSettle() async {
        try? await Task.sleep(nanoseconds: UInt64(shortestPageWaitSeconds * 1_000_000_000))
        let deadline = Date().addingTimeInterval(longestPageWaitSeconds - shortestPageWaitSeconds)
        while Date() < deadline {
            if await DottieBrowser.pageHasLoaded() { return }
            try? await Task.sleep(nanoseconds: 300_000_000)
        }
    }

    /// One move from the model, text only, through the Worker's request role.
    private static func askForMove(prompt: String) async -> String? {
        let requestBody: [String: Any] = [
            "provider": "request",
            "model": DottieModelPicker.normalModelName,
            "systemInstruction": ["parts": [["text": DottieLockedBrowserPlan.systemInstruction]]],
            "contents": [["role": "user", "parts": [["text": prompt]]]],
            "generationConfig": ["maxOutputTokens": 300]
        ]
        return await DottieChat.send(requestBody, timeout: moveTimeoutSeconds)
    }
}
