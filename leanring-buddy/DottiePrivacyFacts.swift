//
//  DottiePrivacyFacts.swift
//  leanring-buddy
//
//  What Dottie says about the user's privacy. Denise's test (27 Dec) asked
//  who can see her patients' information, and Dottie answered twice that
//  nothing leaves the Mac. It does: words, and pictures of the screen when
//  she needs it, go through Dottie's server to AI companies. No prompt said
//  so, so the model made it up. A question about privacy now carries the
//  facts, and an answer that still promises the false thing is swapped for
//  the true one before it's said or saved. Change the facts here whenever
//  what Dottie sends or keeps changes. Foundation only, so it can be unit
//  tested.
//

import Foundation

nonisolated enum DottiePrivacyFacts {
    /// Everything Dottie may say about where the user's data goes.
    static let facts = """
    - what the user says or types goes, as words, through dottie's own server to the ai companies that answer: mostly anthropic and groq. helpers also use z.ai.
    - when an ask needs the screen, pictures of every connected display go the same way. a screen job sends a picture at almost every step with no keys held, to anthropic and to typesafe, which finds what to click.
    - turning speech into words is apple's speech recognition, on the mac when the mac can do it. everyday commands like "open notes" can run on the mac alone.
    - meeting notes: the call is turned into words by apple's speech recognition too and the audio isn't kept. the words go to the ai for the summary, and during the call when live help is on. the whole transcript is saved with the notes on this mac.
    - if they let dottie learn their apps, the words and buttons on pages they open are kept on this mac, and parts of them go to the ai when she does a job there or studies that app.
    - kept on this mac: the conversation, memories of what dottie did, tasks she learned and saved replays. names and details from a job can be in all of them, and parts are sent along with later asks so she can answer.
    - to clear them: settings, privacy and memory (the conversation and replays), home, brain, tools and privacy, forget everything (memories), and home, apps she knows, forget (what she learned in an app).
    - nobody has checked dottie for medical privacy rules like hipaa, so real patient records shouldn't go through her.
    - not known: how long those companies keep what they get. say you don't know instead of promising.
    """

    /// Added to the talker's and Claude's prompts when the user asks about
    /// their privacy; empty for every other ask, so those cost nothing more.
    static func promptSection(forQuestion transcript: String) -> String {
        guard isAPrivacyQuestion(transcript) else { return "" }
        return """
        if they're asking what happens to their information with you, answer that yourself, in up to three short sentences, only from these facts. never say everything stays on the mac or that nothing is sent. if an earlier answer of yours said that, say it was wrong.
        \(facts)
        """
    }

    /// For the helpers, who write to the user themselves. Kept to a line or
    /// two since every helper turn carries it.
    static let helperInstructions = """
    # The user's privacy

    Never tell the user that their data stays on their Mac or that nothing is sent. Their words and files you read go through Dottie's server to AI companies. Dottie hasn't been checked for medical privacy rules like HIPAA.

    """

    // MARK: Spotting the question

    private static let questionPatterns = [
        #"\b(is|are|stays?|keep|keeps|kept|remains?)\b.{0,30}\bprivate\b"#,
        #"\b(privacy|confidential|confidentiality|hipaa|gdpr|encrypted|encryption)\b"#,
        #"\b(leaves?|leaving|stays?|staying)\b.{0,30}\b(mac|computer|laptop|device|machine)\b"#,
        #"\b(who|anyone|anybody|someone|somebody|people)\b.{0,30}\b(see|sees|read|reads|access)\b.{0,40}\b(my|our|their|what i|what you see)\b"#,
        #"\b(do|does|are) (you|dottie|it|they|u)\b.{0,20}\b(upload|send|share|store|save|keep|record|sell|collect|train|uploading|sending|sharing|storing|saving|keeping|recording|selling|collecting|training)\b.{0,40}\b(my|our|their|anything|data|information|info|screenshots?|pictures)\b"#,
        #"\b(my|our|their) (\w+'?s? ){0,2}(data|info|information|records?|screen|screenshots?|files|words|voice)\b.{0,20}\b(safe|secure|stored|saved|sent|shared|kept|uploaded|go|goes|going)\b"#,
        #"\bwhere (do|does|is|are|did)\b.{0,40}\b(data|info|information|screenshots?|words|recordings?|voice)\b.{0,20}\b(go|goes|going|stored|saved|kept|sent)\b"#,
        #"\b(is|are) (this|you|dottie) (safe|secure)\b"#,
        #"\bis it (safe|secure) to (use|give|share|tell|type)\b"#,
        #"\b(do|does|are) (you|dottie)\b.{0,15}\b(spy|spying|record me|recording me|watch me|watching me|listening)\b"#
    ]

    private static let medicalPattern = #"\b(patients?|medical|hipaa|clinic|clinical|health records?|diagnos[ei]s)\b"#

    static func isAPrivacyQuestion(_ transcript: String) -> Bool {
        let question = normalized(transcript)
        return questionPatterns.contains { matches($0, in: question) }
    }

    // MARK: Stopping a false answer

    /// Promises that are never true, whatever was asked.
    private static let alwaysFalsePatterns = [
        #"\b(nothing|none of (it|this|that|your \w+))\b.{0,30}\b(leaves|leave|gets? (sent|uploaded|shared)|is (sent|uploaded|shared)|goes)\b.{0,30}\b(mac|computer|laptop|device|machine|anywhere|anyone|online|cloud|internet)\b"#,
        #"\bnever (leaves?|leaving) (your|the|this) (mac|computer|laptop|device|machine)\b"#,
        #"\b(everything|it all|all of (it|that|this|your \w+)|all your \w+|your (data|information|info|words|screen|screenshots?))\b.{0,30}\b(stays?|stay|remains?|kept|lives?)\b.{0,20}\b(on|in) (your|the|this) (mac|computer|laptop|device|machine)\b"#,
        #"\b(don't|do not|never|doesn't|isn't|aren't|not)\b.{0,25}\b(upload|send|share|transmit|uploaded|sent|shared|uploading|sending|sharing)\b.{0,60}\b(anywhere|to anyone|to anybody|to any (server|company)|online|to the (internet|cloud)|off (your|the|this) \w+)\b(?!.{0,15}\b(without|unless|until)\b)"#,
        #"\bonly (look|looks|see|sees|watch|watches)\b.{0,10}\b(your )?screen\b.{0,10}\b(when|while)\b.{0,15}\b(hold|holding|press|pressing)\b"#
    ]

    /// Promises that are false as an answer to a privacy question, but fine
    /// elsewhere ("okay, i won't send anything").
    private static let falseAsAPrivacyAnswerPatterns = [
        #"\b(don't|do not|never|doesn't|isn't|aren't|won't)\b.{0,25}\b(upload|send|share|transmit|uploaded|sent|shared)\b.{0,40}\b(screenshots?|pictures?|screen|files?|words|text|data|information|info|anything)\b"#,
        #"\b(only you|just you)\b.{0,15}\b(see|read|access|know)\b"#,
        #"\b(nobody|no one)( else)?\b.{0,15}\b(see|sees|read|reads|access|gets?|has)\b"#,
        #"\b(stays?|kept|stored|runs?|happens|processed|all)\b.{0,15}\b(local|locally|private)\b"#,
        #"\b(everything|it all)\b.{0,20}\bon (your|the|this) (mac|computer|laptop|device|machine)\b"#,
        #"\b(i'm|i am|it's|it is|we're|dottie is)( fully| totally| completely)? hipaa\b"#
    ]

    /// "So nothing leaves my computer?" answered with a plain yes.
    private static let falsePremisePatterns = [
        #"\b(nothing|never|not)\b.{0,20}\b(leaves?|leaving|sent|uploaded|shared)\b"#,
        #"\b(everything|it|all|data|information|info)\b.{0,20}\bstays?\b"#
    ]
    private static let agreementPattern = #"^(yes|yep|yeah|yup|right|exactly|correct|that's right|you got it|absolutely|totally|of course|for sure|definitely)\b"#

    /// A part of the answer that owns up to sending something.
    private static let admissionPattern = #"\b(go|goes|going|sent|send|sends|share|shared|shares|leave|leaves|pass|passes|passed)\b.{0,60}\b(ai|server|servers|company|companies|anthropic|groq|claude|typesafe|internet|cloud)\b"#
    private static let negationPattern = #"\b(nothing|never|not|no|none|without|\w+n't)\b"#
    private static let picturePattern = #"\b(screen|screens|screenshots?|pictures?|displays?)\b"#
    private static let deniesPicturesPattern = #"\b(don't|do not|never|doesn't|isn't|aren't|not)\b[^.!?;]{0,25}\b(upload|send|share|uploaded|sent|shared)\b[^.!?;]{0,40}\b(screen|screenshots?|pictures?)\b"#

    static func makesAFalsePrivacyClaim(_ answerText: String, question: String) -> Bool {
        let answer = normalized(answerText)
        let clauses = answer.components(separatedBy: CharacterSet(charactersIn: ".!?;,\n"))
            .flatMap { $0.components(separatedBy: " but ") }
        let admissions = clauses.filter { matches(admissionPattern, in: $0) && !matches(negationPattern, in: $0) }
        let isAboutPrivacy = isAPrivacyQuestion(question)
        // "your words go to an ai company, but i never send screenshots" is
        // still false: only owning up to pictures excuses a line on pictures.
        if isAboutPrivacy, matches(deniesPicturesPattern, in: answer), !admissions.contains(where: { matches(picturePattern, in: $0) }) {
            return true
        }
        guard admissions.isEmpty else { return false }
        if alwaysFalsePatterns.contains(where: { matches($0, in: answer) }) { return true }
        guard isAboutPrivacy else { return false }
        if falseAsAPrivacyAnswerPatterns.contains(where: { matches($0, in: answer) }) { return true }
        return matches(agreementPattern, in: answer) && falsePremisePatterns.contains { matches($0, in: normalized(question)) }
    }

    /// Said in place of a false promise.
    static let truthfulLine = "not everything stays on your mac. your words, and pictures of your screen when i need to see it, go through dottie's server to the ai companies that answer for me. my notes and our conversation are saved on this mac, and you can clear them in settings and home."
    static let medicalLine = "i haven't been checked for medical privacy rules, so please don't use me with real patient records."

    /// The answer as it may be said: itself, or the truth when it promises
    /// something false about the user's data.
    static func truthfulAnswer(_ answerText: String, question: String) -> String {
        guard makesAFalsePrivacyClaim(answerText, question: question) else { return answerText }
        return matches(medicalPattern, in: normalized(question)) ? truthfulLine + " " + medicalLine : truthfulLine
    }

    private static func normalized(_ text: String) -> String {
        text.lowercased().replacingOccurrences(of: "’", with: "'").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func matches(_ pattern: String, in text: String) -> Bool {
        text.range(of: pattern, options: .regularExpression) != nil
    }
}
