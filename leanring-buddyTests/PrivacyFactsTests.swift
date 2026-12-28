//
//  PrivacyFactsTests.swift
//  leanring-buddyTests
//
//  Dottie tells the truth about where the user's data goes (Denise's test,
//  27 Dec: she promised twice that nothing leaves the Mac): spotting the
//  question, giving the model the facts only then, and swapping a false
//  promise for the true line before it's said.
//

import Foundation
import Testing
@testable import Dottie

@MainActor
struct PrivacyFactsTests {
    private typealias Facts = DottiePrivacyFacts

    private let firstQuestion = "What can you do, and who can see my patients' information?"
    private let secondQuestion = "So nothing leaves my computer, not even pictures of my screen?"

    @Test(arguments: [
        "What can you do, and who can see my patients’ information?",
        "So nothing leaves my computer, not even pictures of my screen?",
        "is my data safe with you", "do you upload my screenshots", "are you HIPAA compliant?", "where do my screenshots go?",
        "can anyone else read my messages", "are you recording me", "does everything stay on my mac", "is it safe to use you with patient charts"
    ])
    func aPrivacyQuestionIsSpotted(question: String) {
        #expect(Facts.isAPrivacyQuestion(question))
    }

    @Test(arguments: [
        "open notes", "send my email to sam", "can you save my file", "what's on my screen", "add Walter Pimlico as a patient",
        "how do i share my screen in zoom", "open a private window", "did you send my email?", "keep my mac awake", ""
    ])
    func anEverydayAskIsNot(ask: String) {
        #expect(!Facts.isAPrivacyQuestion(ask))
        #expect(Facts.promptSection(forQuestion: ask).isEmpty)
    }

    @Test(arguments: [
        "Exactly... I don't upload screenshots, files or text anywhere", "everything stays on your mac.", "only you can see it",
        "no one else can see it", "it's all processed locally on your mac", "i keep everything on your mac",
        "i don’t send anything to any server or company", "your words go to an ai company, but i never send screenshots"
    ])
    func aFalsePromiseBecomesTheTrueLine(answer: String) {
        #expect(Facts.truthfulAnswer(answer, question: firstQuestion) == Facts.truthfulLine + " " + Facts.medicalLine)
        #expect(Facts.truthfulAnswer(answer, question: "is my data safe with you") == Facts.truthfulLine)
    }

    @Test func aPlainYesToAFalsePremiseIsAFalsePromise() {
        #expect(Facts.makesAFalsePrivacyClaim("yep!", question: secondQuestion))
        #expect(!Facts.makesAFalsePrivacyClaim("yep!", question: "do you upload my screenshots"))
        #expect(!Facts.makesAFalsePrivacyClaim("no, your words are sent to ai companies", question: secondQuestion))
    }

    @Test func theNeverTruePromisesAreCaughtWhateverWasAsked() {
        for answer in ["your data never leaves your mac", "nothing leaves your computer", "i only look at your screen when you hold the keys"] {
            #expect(Facts.makesAFalsePrivacyClaim(answer, question: "hey"), "\(answer)")
        }
    }

    @Test func trueAnswersAreLeftAsTheyAre() {
        let answers: [(answer: String, question: String)] = [
            ("okay, i won't send anything.", "don't send anything yet"),
            ("i didn't send it", "did you send my email?"),
            ("the window stays on your mac screen", "keep it there"),
            ("i don't share files to anyone without asking", "hey"),
            ("i'm not hipaa certified, so please don't.", "are you hipaa compliant?"),
            ("your words go to dottie's server and then ai companies like anthropic. my notes stay on this mac.", firstQuestion),
            ("i was wrong: your words and screenshots are sent to ai companies like groq.", secondQuestion)
        ]
        for pair in answers {
            #expect(Facts.truthfulAnswer(pair.answer, question: pair.question) == pair.answer)
        }
    }

    @Test func dottiesOwnLinesPassHerOwnCheck() {
        for line in [Facts.truthfulLine, Facts.medicalLine, Facts.truthfulLine + " " + Facts.medicalLine] {
            #expect(!Facts.makesAFalsePrivacyClaim(line, question: firstQuestion))
        }
    }

    /// Denise's two questions, start to end: both models get the facts, and
    /// the answers she got then can't be said now.
    @Test func denisesQuestionsGetTheTruth() throws {
        for question in [firstQuestion, secondQuestion] {
            let talkerBody = DottieTalkerProtocol.talkerRequestBody(transcript: question, exchanges: [], personalityLine: "", lastScreenJobLine: "the last job")
            let talkerSystem = try #require(((talkerBody["systemInstruction"] as? [String: Any])?["parts"] as? [[String: Any]])?.first?["text"] as? String)
            #expect(talkerSystem.contains(Facts.facts))
            #expect(talkerSystem.contains("the last job"))
            let requestPrompt = DottieTalkerProtocol.requestSystemPrompt(personalityLine: "", profile: "", privacySection: Facts.promptSection(forQuestion: question))
            #expect(requestPrompt.contains(Facts.facts))
        }
        #expect(Facts.truthfulAnswer("i help with your mac, and everything stays on your mac", question: firstQuestion).hasPrefix(Facts.truthfulLine))
        #expect(Facts.truthfulAnswer("exactly... i don't upload screenshots, files or text anywhere", question: secondQuestion) == Facts.truthfulLine)
    }

    @Test func aboutMeKnowsAboutPrivacy() {
        #expect(DottieSelfKnowledge.features().first { $0.id == "privacy" }?.summary == Facts.facts)
    }
}
