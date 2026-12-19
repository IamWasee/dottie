//
//  DottieLockedBrowserPlan.swift
//  leanring-buddy
//
//  The pure parts of doing a web job inside the browser while the Mac is
//  locked (Wasee, 12 Dec: "only if my mac's locked"). macOS doesn't let
//  anything see or click the screen behind the lock screen, so screen jobs
//  used to wait for an unlock. A job on a web page can still be done
//  through the browser's own scripting, which needs no screen: read the
//  page as numbered parts, ask the model for one move, do it in the page.
//  This file decides which jobs go that way, writes the step prompt and
//  reads the model's move. Foundation only, so it can be unit tested.
//

import Foundation

enum DottieLockedBrowserPlan {
    /// One thing to do in the page.
    enum Move: Equatable {
        case click(partNumber: Int)
        case type(partNumber: Int, text: String, pressesReturn: Bool)
        case open(address: String)
        case scroll(goesDown: Bool)
        case back
        /// The job is done; the answer is what to tell the user.
        case done(answer: String)
        /// The job needs the real screen (an app outside the browser, a
        /// password, a risky button): it waits for the unlock.
        case needsTheScreen(reason: String)
    }

    /// How many moves a locked web job gets before it waits for the unlock.
    static let maximumMoves = 25
    /// How much of the page's own text the model reads each step.
    static let pageTextCharacterLimit = 6000

    /// Marks a job that already had its browser try while locked, so it
    /// waits for the unlock instead of being tried in the browser again.
    static let triedInBrowserMarker = "(tried in the browser while the mac was locked:"

    /// Buttons that buy, send, post or delete. While the Mac is locked
    /// nobody can say yes on screen, so these wait for the unlock.
    static let riskyButtonWords = [
        "buy", "pay", "purchase", "order", "checkout", "check out", "send", "submit", "delete", "remove",
        "post", "publish", "confirm", "transfer", "subscribe", "book", "sign up", "unsubscribe", "cancel"
    ]

    // MARK: Which jobs

    /// Words that say a job happens on the web.
    private static let webWords = [
        "website", "web site", "web page", "webpage", "browser", "tab", "google", "youtube", "online",
        "search the web", "look up", "gmail", "kaggle", "wikipedia", "reddit", "amazon", "github",
        "chrome", "safari", "arc", "brave", "edge", "vivaldi", "url", "link", "site"
    ]

    /// Mac apps outside the browser: a job that names one needs the screen.
    private static let desktopAppWords = [
        "finder", "notes app", "apple notes", "in notes", "excel", "microsoft word", "keynote", "pages app",
        "numbers app", "system settings", "terminal", "xcode", "photoshop", "premiere", "final cut",
        "imessage", "messages app", "mail app", "apple mail", "calendar app", "reminders app", "spotify app",
        "desktop", "downloads folder", "documents folder", "a folder", "the folder"
    ]

    /// Whether a job can be tried in the browser while the Mac is locked:
    /// a browser Dottie can script is open, and the job is about the web
    /// (it names a site or web words, or the browser was in front) and
    /// names no app outside the browser.
    static func isWebJob(taskText: String, scriptableBrowserIsOpen: Bool, browserWasInFront: Bool) -> Bool {
        guard scriptableBrowserIsOpen else { return false }
        if taskText.contains(triedInBrowserMarker) { return false }
        let lowercasedTask = taskText.lowercased()
        if desktopAppWords.contains(where: { lowercasedTask.contains($0) }) { return false }
        if namesWebAddress(lowercasedTask) { return true }
        if webWords.contains(where: { containsWholeWord($0, in: lowercasedTask) }) { return true }
        return browserWasInFront
    }

    /// "kaggle.com", "https://…", "docs.google.com/…".
    static func namesWebAddress(_ text: String) -> Bool {
        if text.contains("http://") || text.contains("https://") || text.contains("www.") { return true }
        let addressPattern = #"\b[a-z0-9-]+\.(com|org|net|io|ai|app|dev|co|edu|gov|me|tv|uk|bd|in)\b"#
        return text.range(of: addressPattern, options: .regularExpression) != nil
    }

    private static func containsWholeWord(_ word: String, in text: String) -> Bool {
        let escapedWord = NSRegularExpression.escapedPattern(for: word)
        return text.range(of: "\\b\(escapedWord)\\b", options: .regularExpression) != nil
    }

    /// Whether a button's words buy, send, post or delete something.
    static func isRiskyButton(named buttonName: String) -> Bool {
        let lowercasedName = buttonName.lowercased()
        return riskyButtonWords.contains { containsWholeWord($0, in: lowercasedName) }
    }

    /// The job's text with a note of what the browser try did, for the
    /// screen job that carries on after the unlock.
    static func handOverText(taskText: String, reason: String, moveSummaries: [String]) -> String {
        let doneSoFar = moveSummaries.isEmpty ? "nothing yet" : moveSummaries.suffix(8).joined(separator: "; ")
        return taskText + "\n\n" + triedInBrowserMarker + " \(reason). done so far in the browser: \(doneSoFar). look at the screen first, keep what's already done and carry on.)"
    }

    // MARK: The step prompt

    static let systemInstruction = """
    You do a job for the user inside their web browser while their Mac is locked. You can't see the screen; you read the page as text with its parts numbered like [12]. Each turn, answer with ONE move as a JSON object and nothing else:
    {"do":"click","part":12}
    {"do":"type","part":5,"text":"words to type","return":true}   (return:true presses Return after typing, e.g. to search)
    {"do":"open","url":"https://example.com"}
    {"do":"scroll","direction":"down"}   (or "up")
    {"do":"back"}
    {"do":"done","answer":"what to tell the user, one or two short sentences; the answer itself for a question"}
    {"do":"needs_screen","why":"short reason"}
    Rules: never type a password, card number or code. Never click a button that buys, pays, sends, posts, deletes, subscribes or confirms: answer needs_screen instead, the user does that after unlocking. If the job needs an app outside the browser, a file on the Mac, or something you can't find after a few tries, answer needs_screen. Open a site directly by its address when you know it. Say done as soon as the job is done or the question is answered from the page.
    """

    /// One step's ask: the job, the moves so far and the page now.
    static func stepPrompt(taskText: String, moveSummaries: [String], pageText: String) -> String {
        let movesSoFar = moveSummaries.isEmpty
            ? "none yet"
            : moveSummaries.suffix(12).enumerated().map { "\($0.offset + 1). \($0.element)" }.joined(separator: "\n")
        return """
        The job: \(taskText)

        Moves so far:
        \(movesSoFar)

        The page now:
        \(String(pageText.prefix(pageTextCharacterLimit + 4000)))

        Your one move, as JSON:
        """
    }

    // MARK: Reading the page

    /// Each numbered part's words, from the page's "[12] button \"Search\"" lines.
    static func partNames(inPageText pageText: String) -> [Int: String] {
        var namesByPartNumber: [Int: String] = [:]
        for line in pageText.components(separatedBy: .newlines) where line.hasPrefix("[") {
            guard let closingBracket = line.firstIndex(of: "]"),
                  let partNumber = Int(line[line.index(after: line.startIndex)..<closingBracket]),
                  let openingQuote = line.firstIndex(of: "\""),
                  let closingQuote = line[line.index(after: openingQuote)...].firstIndex(of: "\"") else { continue }
            namesByPartNumber[partNumber] = String(line[line.index(after: openingQuote)..<closingQuote])
        }
        return namesByPartNumber
    }

    /// Whether a numbered part is a password box ("[4] box:password …").
    static func isPasswordBox(partNumber: Int, pageText: String) -> Bool {
        pageText.components(separatedBy: .newlines).contains { $0.hasPrefix("[\(partNumber)] box:password") }
    }

    // MARK: Reading the model's move

    /// The model's move, or nil when its answer isn't one.
    static func move(fromReply replyText: String) -> Move? {
        guard let replyObject = DottieReplyJSON.object(in: replyText),
              let moveName = (replyObject["do"] as? String)?.lowercased().trimmingCharacters(in: .whitespaces) else { return nil }
        switch moveName {
        case "click":
            guard let partNumber = number(replyObject["part"]) else { return nil }
            return .click(partNumber: partNumber)
        case "type":
            guard let partNumber = number(replyObject["part"]),
                  let textToType = replyObject["text"] as? String, !textToType.isEmpty else { return nil }
            return .type(partNumber: partNumber, text: textToType, pressesReturn: isTrue(replyObject["return"]))
        case "open":
            guard let address = (replyObject["url"] as? String)?.trimmingCharacters(in: .whitespaces), !address.isEmpty else { return nil }
            return .open(address: address)
        case "scroll":
            let direction = (replyObject["direction"] as? String)?.lowercased() ?? "down"
            return .scroll(goesDown: direction != "up")
        case "back":
            return .back
        case "done":
            let answer = (replyObject["answer"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            return .done(answer: answer.isEmpty ? "Done." : answer)
        case "needs_screen":
            let reason = (replyObject["why"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            return .needsTheScreen(reason: reason.isEmpty ? "it needs the screen" : reason)
        default:
            return nil
        }
    }

    /// A part number the model wrote as 12, 12.0 or "12" (or "[12]").
    private static func number(_ value: Any?) -> Int? {
        if let integerValue = value as? Int { return integerValue }
        if let doubleValue = value as? Double, doubleValue.rounded() == doubleValue { return Int(doubleValue) }
        if let textValue = value as? String {
            let digits = textValue.trimmingCharacters(in: CharacterSet(charactersIn: "[] "))
            return Int(digits)
        }
        return nil
    }

    private static func isTrue(_ value: Any?) -> Bool {
        if let boolValue = value as? Bool { return boolValue }
        if let textValue = value as? String { return ["true", "yes", "1"].contains(textValue.lowercased()) }
        if let numberValue = value as? Int { return numberValue != 0 }
        return false
    }

    /// A short line for the job's record ("typed \"cats\" into [3] and pressed Return").
    static func summary(of move: Move, partName: String?) -> String {
        let partLabel: (Int) -> String = { partNumber in
            guard let partName, !partName.isEmpty else { return "[\(partNumber)]" }
            return "[\(partNumber)] \(partName.prefix(60))"
        }
        switch move {
        case .click(let partNumber):
            return "clicked \(partLabel(partNumber))"
        case .type(let partNumber, let text, let pressesReturn):
            return "typed \"\(text.prefix(60))\" into \(partLabel(partNumber))" + (pressesReturn ? " and pressed Return" : "")
        case .open(let address):
            return "opened \(address.prefix(120))"
        case .scroll(let goesDown):
            return goesDown ? "scrolled down" : "scrolled up"
        case .back:
            return "went back"
        case .done(let answer):
            return "done: \(answer.prefix(120))"
        case .needsTheScreen(let reason):
            return "needs the screen: \(reason.prefix(120))"
        }
    }

    /// A web address with https:// added when it has none.
    static func normalizedAddress(_ address: String) -> String {
        address.contains("://") ? address : "https://" + address
    }
}
