//
//  DottieRiskPlan.swift
//  leanring-buddy
//
//  The one place that says which moves on the user's screen are risky and
//  what each needs before it's made. The teardown (27 Dec) found the check
//  spread over the step model's loop only: away from the Mac, Jev and saved
//  tasks clicked Send, Pay and Delete with nobody asked, Return in a chat
//  box never counted as sending, and only English buttons were known.
//  DottieRiskyCountdown acts on these rules for every path.
//  Foundation only, so it can be unit tested.
//

import Foundation

nonisolated enum DottieRiskPlan {
    enum Kind: String, CaseIterable {
        /// Spends money.
        case pays
        /// Deletes something for good.
        case deletes
        /// Sends, posts or publishes something to other people.
        case sends
        /// Agrees to something in the user's name: approve, book, sign.
        case commits
        /// Quits, closes or deletes with a shortcut; mostly undone easily.
        case quits
    }

    /// What has to happen before the move.
    enum Check: Equatable {
        case none
        /// A few seconds in the notch with Cancel, then it goes ahead.
        case countdown
        /// Waits for the user's yes at the Mac.
        case askAtTheMac
        /// Waits for Allow on the user's phone; no phone means no.
        case askOnPhone
    }

    // MARK: Which words are risky

    private static let wordsByKind: [(kind: Kind, words: [String])] = [
        (.pays, [
            "pay", "buy", "purchase", "checkout", "check out", "place order", "place your order", "order now", "subscribe", "donate",
            "transfer", "confirm payment",
            "pagar", "comprar", "payer", "acheter", "commander", "bezahlen", "kaufen", "jetzt bestellen", "paga", "acquista", "betalen", "kopen",
            "কিনুন", "পেমেন্ট করুন", "अभी खरीदें", "खरीदें", "भुगतान करें", "شراء", "ادفع", "الدفع", "купить", "оплатить"
        ]),
        (.deletes, [
            "delete", "remove", "erase", "empty trash", "discard", "unsubscribe", "cancel subscription", "close account", "deactivate",
            "eliminar", "borrar", "supprimer", "löschen", "elimina", "excluir", "apagar", "verwijderen",
            "মুছুন", "মুছে ফেলুন", "हटाएं", "मिटाएं", "حذف", "удалить"
        ]),
        (.sends, [
            "send", "post", "publish", "tweet", "reply all", "share now", "submit",
            "enviar", "publicar", "envoyer", "publier", "senden", "absenden", "veröffentlichen", "invia", "pubblica", "verzenden", "versturen",
            "পাঠান", "পোস্ট করুন", "জমা দিন", "भेजें", "पोस्ट करें", "إرسال", "نشر", "отправить", "опубликовать"
        ])
    ]

    /// Scripts written without spaces: the word counts wherever it is.
    private static let unspacedWordsByKind: [(kind: Kind, words: [String])] = [
        (.pays, ["支付", "付款", "购买", "購入", "購買", "注文を確定", "支払", "결제", "구매"]),
        (.deletes, ["删除", "刪除", "削除", "삭제"]),
        (.sends, ["发送", "發送", "送信", "发布", "發佈", "投稿", "전송", "보내기", "게시"])
    ]

    /// Each kind's words as one pattern, made once. Whole words only:
    /// "send" yes, "sender" or "repost settings" no.
    private static let patternsByKind: [(kind: Kind, pattern: NSRegularExpression)] = wordsByKind.compactMap { entry in
        let alternatives = entry.words.map { NSRegularExpression.escapedPattern(for: $0) }.joined(separator: "|")
        guard let pattern = try? NSRegularExpression(pattern: #"(?<![\p{L}\p{M}])(?:"# + alternatives + #")(?![\p{L}\p{M}])"#) else { return nil }
        return (entry.kind, pattern)
    }

    /// Short buttons that agree to something. Only as a button's first word,
    /// since "book" and "sign" are everyday words inside longer texts.
    private static let committingFirstWords: Set<String> = [
        "approve", "book", "reserve", "accept", "authorize", "authorise", "sign", "decline", "reject"
    ]
    private static let wordsThatMakeCommittingHarmless: Set<String> = [
        "in", "up", "out", "off", "on", "with", "cookie", "cookies", "all", "necessary"
    ]

    /// The risk in a button's words, or nil.
    static func kind(ofLabel label: String) -> Kind? {
        let lowercasedLabel = label.lowercased()
        let wholeRange = NSRange(lowercasedLabel.startIndex..., in: lowercasedLabel)
        if let match = patternsByKind.first(where: { $0.pattern.firstMatch(in: lowercasedLabel, range: wholeRange) != nil }) {
            return match.kind
        }
        if let match = unspacedWordsByKind.first(where: { entry in entry.words.contains { lowercasedLabel.contains($0) } }) {
            return match.kind
        }
        let labelWords = words(in: lowercasedLabel)
        if let firstWord = labelWords.first, labelWords.count <= 4, committingFirstWords.contains(firstWord),
           wordsThatMakeCommittingHarmless.isDisjoint(with: labelWords) {
            return .commits
        }
        return nil
    }

    /// The risk in a click: by what the model calls it, or by the words on
    /// the real control. Clicking into a text box only puts the cursor there.
    static func kind(ofClickOn modelLabel: String, controlText: String, isTextBox: Bool) -> Kind? {
        guard !isTextBox else { return nil }
        let kinds = [kind(ofLabel: modelLabel), kind(ofLabel: controlText)].compactMap { $0 }
        // The more serious of the two.
        return Kind.allCases.first(where: kinds.contains)
    }

    /// The risk in a shortcut. Return is judged by where it's pressed (returnSends).
    static func kind(ofNormalizedKeys keys: String) -> Kind? {
        if ["cmd+shift+delete", "cmd+shift+backspace"].contains(keys) { return .deletes }
        if ["cmd+enter", "cmd+return", "ctrl+enter", "ctrl+return", "cmd+shift+enter", "cmd+shift+return", "cmd+shift+d"].contains(keys) {
            // Mail sends with cmd+shift+D.
            return .sends
        }
        return quittingKeys.contains(keys) ? .quits : nil
    }

    static let quittingKeys: Set<String> = [
        "cmd+q", "cmd+w", "cmd+shift+w", "cmd+option+w", "cmd+delete", "cmd+backspace", "cmd+option+escape", "cmd+option+esc"
    ]

    static func isPlainReturn(_ normalizedKeys: String) -> Bool {
        ["enter", "return"].contains(normalizedKeys)
    }

    // MARK: Return

    /// Where Return is about to be pressed.
    struct FocusedField {
        var role = ""
        /// Its title, description and placeholder together.
        var label = ""
        var appBundleIdentifier = ""
        var siteHost = ""
        /// The words on the window's default button, which Return presses.
        var defaultButtonText = ""
    }

    private static let chatAppIdentifiers: Set<String> = [
        "com.apple.mobilesms", "com.tinyspeck.slackmacgap", "net.whatsapp.whatsapp", "ru.keepcoder.telegram", "org.telegram.desktop",
        "com.hnc.discord", "com.microsoft.teams2", "com.microsoft.teams", "com.facebook.archon", "org.whispersystems.signal-desktop",
        "com.viber.osx", "jp.naver.line.mac", "com.tencent.xinwechat"
    ]
    private static let chatSites: Set<String> = [
        "web.whatsapp.com", "messenger.com", "discord.com", "app.slack.com", "teams.microsoft.com", "teams.live.com", "web.telegram.org",
        "messages.google.com", "chat.google.com", "voice.google.com"
    ]
    private static let searchingWords: Set<String> = ["search", "find", "filter", "address", "url", "website", "location"]
    private static let messagingWords: Set<String> = ["message", "reply", "comment", "chat", "respond"]

    /// Whether Return here sends or presses something risky. In a document,
    /// a code editor or a search box it doesn't.
    static func kindOfReturn(in field: FocusedField) -> Kind? {
        if field.role == "AXSearchField" { return nil }
        let labelWords = Set(words(in: field.label.lowercased()))
        if !searchingWords.isDisjoint(with: labelWords) { return nil }
        let takesText = ["AXTextField", "AXTextArea", "AXComboBox"].contains(field.role)
        if takesText, chatAppIdentifiers.contains(field.appBundleIdentifier.lowercased()) || chatSites.contains(field.siteHost.lowercased()) {
            return .sends
        }
        if takesText, !messagingWords.isDisjoint(with: labelWords) { return .sends }
        // A new line in a long text box never presses the default button.
        guard field.role != "AXTextArea" else { return nil }
        return kind(ofLabel: field.defaultButtonText)
    }

    // MARK: What it needs

    private static let askingWordsByKind: [Kind: Set<String>] = [
        .sends: ["send", "post", "publish", "tweet", "reply", "share", "submit", "email", "mail", "message", "text", "dm", "tell", "answer", "comment", "fax"],
        .commits: ["approve", "book", "reserve", "accept", "authorize", "authorise", "sign", "decline", "reject"]
    ]

    /// Whether the user's own words asked for this kind of thing. "Don't
    /// send it yet" doesn't ask for sending.
    static func asksFor(_ kind: Kind, inTask taskText: String) -> Bool {
        let wantedText = DottieAskedWords.withoutLimits(taskText)
        if let askingWords = askingWordsByKind[kind], !askingWords.isDisjoint(with: words(in: wantedText.lowercased())) { return true }
        return self.kind(ofLabel: wantedText) == kind
    }

    /// What a risky move needs. Money and deleting always wait for a yes;
    /// sending what the user asked to send only counts down.
    /// `wasApproved`: the user already said yes to this button in this job.
    static func check(for kind: Kind?, taskText: String, isAway: Bool, isCountdownOn: Bool, wasApproved: Bool) -> Check {
        guard let kind else { return .none }
        if isAway {
            // Every payment is asked about; other things once a job.
            return wasApproved && kind != .pays ? .none : .askOnPhone
        }
        // "Count down before sending, deleting or paying" is off: the user's call.
        guard isCountdownOn else { return .none }
        switch kind {
        case .pays: return .askAtTheMac
        case .deletes: return wasApproved ? .countdown : .askAtTheMac
        case .sends, .commits: return wasApproved || asksFor(kind, inTask: taskText) ? .countdown : .askAtTheMac
        case .quits: return .countdown
        }
    }

    // MARK: Words

    static func question(moveText: String) -> String {
        "Should I \(moveText)?"
    }

    static func phoneQuestion(moveText: String, taskText: String) -> String {
        let shortTask = taskText.trimmingCharacters(in: .whitespacesAndNewlines).prefix(160)
        return (shortTask.isEmpty ? "I" : "For \"\(shortTask)\", I") + "'m about to \(moveText). Go ahead?"
    }

    private static func words(in text: String) -> [String] {
        text.components(separatedBy: CharacterSet.alphanumerics.inverted).filter { !$0.isEmpty }
    }
}
