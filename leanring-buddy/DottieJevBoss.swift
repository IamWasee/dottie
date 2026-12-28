//
//  DottieJevBoss.swift
//  leanring-buddy
//
//  Claude as Jev's boss with no arms (Wasee, 30 Nov and 3 Dec): when Jev
//  gets stuck, Claude doesn't take the job over any more.
//  1. Jev looks again and rechecks itself: which parts of the request the
//     moves so far did, and what the screen shows now.
//  2. Still stuck: the boss (Jev's advisor, now shown the screenshot) looks
//     back at the moves, says what went wrong and gives Jev the one move for
//     this step only. Jev carries on by itself from the next step.
//  3. The boss can't tell either: Dottie asks the user one short question,
//     and the answer goes to Jev.
//  4. Only with no answer does the step model take over.
//  A job that asked a question ("what's my rank") is answered from the
//  screen's words by the advisor instead of being handed over just to read
//  it. Every stuck moment and hand-over is counted by reason in the job
//  report, and Home → Admin shows the totals. Foundation only, so it can
//  be unit tested.
//

import Foundation

/// Why Jev got stuck or handed a job over.
enum DottieJevStuckReason: String, Codable, CaseIterable, Sendable {
    /// Jev picked "none of these fit".
    case noneFits
    /// Jev's pick was a guess (low confidence and low probability).
    case lowConfidence
    /// Jev said "done" while its own done check said no.
    case doneGuess
    /// A move that's hard to take back, picked without being clearly sure.
    case riskyMove
    /// "This round is done" before the round made any move.
    case roundNotStarted
    /// Three moves in a row left the screen as it was.
    case screenUnchanged
    /// Jev's own step check said the last moves didn't work.
    case stepChecksFailed
    case jevNoAnswer
    case screenUnreadable
    case passwordBox
    case stepBudget
    /// A question job ("what's my rank") whose answer couldn't be read off the screen.
    case questionNotAnswered

    var title: String {
        switch self {
        case .noneFits: return "none of the moves fit"
        case .lowConfidence: return "Dottie was guessing"
        case .doneGuess: return "Dottie said done but wasn't sure"
        case .riskyMove: return "a hard-to-undo move without being sure"
        case .roundNotStarted: return "a round ended before it started"
        case .screenUnchanged: return "moves didn't change the screen"
        case .stepChecksFailed: return "the step check said moves didn't work"
        case .jevNoAnswer: return "the move picker didn't answer"
        case .screenUnreadable: return "the screen couldn't be read"
        case .passwordBox: return "a password box"
        case .stepBudget: return "out of steps"
        case .questionNotAnswered: return "the answer wasn't on the screen"
        }
    }
}

enum DottieJevBossPlan {
    /// Jev looks again at most this many times a job before asking the boss.
    static let maximumRechecksPerJob = 3
    /// Questions Dottie may ask the user in one job; after that it hands over.
    static let maximumQuestionsPerJob = 2
    static let maximumQuestionCharacters = 300
    static let maximumAnswerCharacters = 400

    /// Why Jev's answer was unsure, in the same order `DottieJevDriverPlan.decision`
    /// checks it. Nil when the answer isn't unsure.
    static func unsureReason(
        for answer: DottieJevDriverPlan.Answer, hasRoundsLeft: Bool = false, roundHasMoves: Bool = false,
        heldMouseAt: (centerX: Double, centerY: Double)? = nil
    ) -> DottieJevStuckReason? {
        let decision = DottieJevDriverPlan.decision(for: answer, hasRoundsLeft: hasRoundsLeft, roundHasMoves: roundHasMoves, heldMouseAt: heldMouseAt)
        guard decision == .unsure else { return nil }
        switch answer.move {
        case .finishedRound: return .roundNotStarted
        case .finished: return .doneGuess
        case .releaseMouseOn: return .riskyMove
        case .noneFits: return .noneFits
        default: break
        }
        if answer.confidence < DottieJevDriverPlan.minimumConfidence && answer.probability < DottieJevDriverPlan.minimumTopProbability {
            return .lowConfidence
        }
        if DottieJevDriverPlan.movesNeedingClearPick(answer.move) { return .riskyMove }
        return .lowConfidence
    }

    // MARK: 1. Jev rechecks itself

    /// Added to Jev's next ask after an unsure pick, on a fresh look.
    static let recheckLine = "Look again before you pick: your last pick on this screen wasn't sure. First check which parts of the request the moves so far already did and what this screen shows now, then pick the one next move that does the next part."

    // MARK: 2. The boss gives the one move

    /// What the boss reads when Jev is stuck: it can't click, Jev does.
    static let bossLine = """
    You are Jev's boss: this time you do see the screen yourself (the picture), but you still have no hands, Jev does the moves. First look back at the moves so far against the job: what's done, and what went wrong? Then tell Jev the one move for this step only (pick or click); Jev carries on by itself after it.
    Jev is stuck and can't act on a note: answer with pick or click (name the exact thing to click), an order that says what to type, press or open, or done or wait. If you can't tell what this step needs either, ask the user one short question: {"do":"ask","question":"..."}.
    """

    // MARK: 3. Asking the user

    /// The question to ask when the boss had none: plain, about this step.
    static func fallbackQuestion(taskText: String) -> String {
        let shortTask = taskText.trimmingCharacters(in: .whitespacesAndNewlines)
        let cutTask = shortTask.count > 80 ? String(shortTask.prefix(80)) + "…" : shortTask
        return "I'm stuck on \"\(cutTask)\". What should I click or do next on this screen?"
    }

    /// A question over the limit is cut after a whole word, with "…". It
    /// used to be cut at 160 characters, mid-word:
    /// "Which insurance company should I ente" (Denise's test, 27 Dec).
    static func trimmedQuestion(_ question: String) -> String? {
        let trimmed = question.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        guard trimmed.count > maximumQuestionCharacters else { return trimmed }
        let start = String(trimmed.prefix(maximumQuestionCharacters - 1))
        let wholeWords = start.lastIndex(where: \.isWhitespace).map { String(start[..<$0]) } ?? start
        return wholeWords.trimmingCharacters(in: .whitespacesAndNewlines) + "…"
    }

    /// What Jev reads after the user answered.
    static func userAnswerNote(question: String, answer: String) -> String {
        "Dottie asked the user \"\(question)\" and they answered: \"\(answer.prefix(maximumAnswerCharacters))\". Do what they said next."
    }

    // MARK: Answering a question from the screen's words

    static func screenAnswerPrompt(taskText: String, screenLines: [(text: String, centerX: Double, centerY: Double)],
                                   openFolderText: String = "") -> String {
        let shownLines = screenLines
            .sorted { $0.centerY == $1.centerY ? $0.centerX < $1.centerX : $0.centerY < $1.centerY }
            .prefix(DottieJevAdvisorPlan.maximumScreenLines * 2)
            .map { "(\(Int($0.centerX * 100)),\(Int($0.centerY * 100))) \($0.text)" }
        return """
        The user asked Dottie, their Mac assistant: \(taskText)
        Dottie went to the right place on the screen. The text on the screen now, top to bottom, (x,y) from 0 to 100:
        \(shownLines.joined(separator: "\n"))\(openFolderText.isEmpty ? "" : "\n" + openFolderText)
        Answer the user's question from this text only, in one short spoken sentence. Don't guess: if the answer isn't in the text, say so. A window can show only part of a list, so never say something is missing, or the only one, unless the whole list is above.
        Answer JSON only: {"found":true,"answer":"Your rank is 312th."} or {"found":false}
        """
    }

    static func screenAnswer(fromAnswer answerText: String) -> String? {
        guard let object = DottieJevAdvisorPlan.jsonObject(in: answerText),
              (object["found"] as? Bool) == true,
              let answer = (object["answer"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
              !answer.isEmpty else { return nil }
        return String(answer.prefix(maximumAnswerCharacters))
    }

    // MARK: Totals for Home → Admin

    struct Totals: Equatable {
        var jobs = 0
        var handOvers: [DottieJevStuckReason: Int] = [:]
        var stuckMoments: [DottieJevStuckReason: Int] = [:]
        var rechecks = 0
        var bossCalls = 0
        var bossMoves = 0
        var questionsAsked = 0
        var questionsAnswered = 0
        var answeredFromScreen = 0
    }

    static func totals(of reports: [DottieJobReport]) -> Totals {
        var totals = Totals()
        for report in reports {
            totals.jobs += 1
            if let handOverReason = report.handOverReason.flatMap(DottieJevStuckReason.init(rawValue:)) {
                totals.handOvers[handOverReason, default: 0] += 1
            }
            for (reasonText, count) in report.stuckReasons ?? [:] {
                guard let reason = DottieJevStuckReason(rawValue: reasonText) else { continue }
                totals.stuckMoments[reason, default: 0] += count
            }
            totals.rechecks += report.rechecks ?? 0
            totals.bossCalls += report.bossCalls ?? 0
            totals.bossMoves += report.bossMoves ?? 0
            totals.questionsAsked += report.userQuestions ?? 0
            totals.questionsAnswered += report.userAnswers ?? 0
            if report.answeredFromScreen == true { totals.answeredFromScreen += 1 }
        }
        return totals
    }

    /// "Moves didn't change the screen 3, Dottie was guessing 1", most first.
    static func countsText(_ counts: [DottieJevStuckReason: Int]) -> String {
        counts
            .sorted { $0.value == $1.value ? $0.key.rawValue < $1.key.rawValue : $0.value > $1.value }
            .map { "\($0.key.title) \($0.value)" }
            .joined(separator: ", ")
    }

    static func totalsText(_ totals: Totals) -> String {
        guard totals.jobs > 0 else { return "No screen jobs reported yet." }
        let handOverCount = totals.handOvers.values.reduce(0, +)
        var lines = ["Dottie handed over \(handOverCount) of \(totals.jobs) jobs" + (handOverCount > 0 ? ": " + countsText(totals.handOvers) + "." : ".")]
        if !totals.stuckMoments.isEmpty {
            lines.append("Stuck moments: " + countsText(totals.stuckMoments) + ".")
        }
        lines.append("Dottie rechecked herself \(totals.rechecks) times. The checker was asked \(totals.bossCalls) times and gave her \(totals.bossMoves) moves.")
        lines.append("Dottie asked you \(totals.questionsAsked) times (\(totals.questionsAnswered) answered) and answered \(totals.answeredFromScreen) questions from the screen.")
        return lines.joined(separator: "\n")
    }
}
