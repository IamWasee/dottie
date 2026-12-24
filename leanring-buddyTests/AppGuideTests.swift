//
//  AppGuideTests.swift
//  leanring-buddyTests
//
//  Dottie's guide to an app: the numbered evidence it's written from, an
//  answer checked against that evidence, learning again without losing or
//  undoing anything the user said, the user's corrections, and what a job
//  and Jev get of it. The last test walks one app from first jobs to a
//  corrected guide in use.
//

import Foundation
import Testing
@testable import Dottie

@MainActor
struct AppGuideTests {
    private typealias Plan = DottieAppGuidePlan

    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func fact(_ text: String, _ source: DottieAppGuide.Source = .seen, confirmed: Bool = false, daysAgo: Double = 0) -> DottieAppGuide.Fact {
        DottieAppGuide.Fact(id: UUID(), text: text, source: source, isConfirmed: confirmed, learnedAt: now.addingTimeInterval(-daysAgo * 86_400))
    }

    private func area(_ name: String, purpose: String = "", route: String = "", controls: [DottieAppGuide.Control] = [],
                      routeIsFromUser: Bool = false) -> DottieAppGuide.Area {
        DottieAppGuide.Area(id: UUID(), name: name, purpose: purpose, route: route, controls: controls, source: .seen,
                            routeIsFromUser: routeIsFromUser, learnedAt: now)
    }

    private func guide(areas: [DottieAppGuide.Area] = [], facts: [DottieAppGuide.Fact] = [], questions: [DottieAppGuide.Question] = []) -> DottieAppGuide {
        var guide = DottieAppGuide(appName: "OpenEMR", updatedAt: now)
        guide.areas = areas
        guide.facts = facts
        guide.questions = questions
        return guide
    }

    private func learned(_ existing: DottieAppGuide?, _ update: Plan.Update) -> DottieAppGuide {
        Plan.guide(existing, appName: "OpenEMR", applying: update, counts: Plan.MaterialCounts(), now: now)
    }

    private func newFact(_ text: String, _ source: DottieAppGuide.Source = .seen, replacing guideIndex: Int? = nil) -> Plan.Update {
        var update = Plan.Update()
        update.facts = [Plan.Update.Fact(guideIndex: guideIndex, text: text, source: source)]
        return update
    }

    private func newArea(_ name: String, route: String = "", controls: [DottieAppGuide.Control] = [], source: DottieAppGuide.Source = .seen,
                         replacing guideIndex: Int? = nil) -> Plan.Update {
        var update = Plan.Update()
        update.areas = [Plan.Update.Area(guideIndex: guideIndex, name: name, purpose: "", route: route, controls: controls, source: source)]
        return update
    }

    private func task(_ name: String, steps: [DottieAppTaskStep] = [], ran: Int = 1, worked: Int = 1, problems: [DottieAppTaskProblem] = []) -> DottieAppTask {
        DottieAppTask(id: UUID(), name: name, purpose: "", doneWhen: "the record shows", tips: [], appName: "OpenEMR", places: ["localhost"],
                      exampleRequests: [name], steps: steps, stepsRecordedFor: name, finalPageTitle: nil, timesRun: ran,
                      timesSucceeded: worked, problems: problems, createdAt: now, lastUsed: now, isNamed: true)
    }

    private func step(_ kind: DottieAppTaskStep.Kind, _ label: String, text: String? = nil) -> DottieAppTaskStep {
        DottieAppTaskStep(kind: kind, label: label, role: nil, centerX: nil, centerY: nil, text: text,
                          textCameFromRequest: text != nil, pressesReturn: false, pageTitle: "Finder")
    }

    private func flowStep(_ label: String, site: String?) -> DottieAppFlowStep {
        DottieAppFlowStep(action: .click, pageTitle: "Page", label: label, centerX: nil, centerY: nil, siteHost: site)
    }

    // MARK: Evidence

    @Test func evidenceIsOrderedFromTheSurest() {
        var material = Plan.Material()
        material.notes = [DottieAppNote(id: UUID(), placeKey: "localhost", appName: "OpenEMR", text: "dates are DD/MM/YYYY", writtenAt: now)]
        material.tasks = [task("Add a patient", steps: [step(.click, "New/Search"), step(.typeIntoField, "First Name", text: "Jane")])]
        var form = DottieAppPage(key: "x|localhost|form", title: "Form", elements: [], clicks: [], lastSeen: now, screenshotFileName: nil)
        form.controls = [DottieAppPage.Control(label: "Create", kind: "button", centerX: 1, centerY: 1)]
        material.pages = [form]
        material.flows = [DottieAppFlow(startedAt: now, steps: [flowStep("Fees", site: "localhost"), flowStep("Billing", site: "localhost")])]
        let evidence = Plan.evidence(from: material)
        #expect(evidence.map(\.source) == [.toldByUser, .didIt, .seen, .watched])
        #expect(evidence[1].text.contains("click \"New/Search\""))
        #expect(evidence[1].text.contains("Done when: the record shows"))
        #expect(evidence[2].text.contains("button \"Create\""))
    }

    @Test func whatWasTypedNeverReachesTheEvidence() {
        var material = Plan.Material()
        material.tasks = [task("Add a patient", steps: [step(.typeIntoField, "First Name", text: "Jane"), step(.typeText, "", text: "Doe"), step(.searchWeb, "Jane Doe", text: "Jane Doe")])]
        let text = Plan.evidence(from: material).map(\.text).joined()
        #expect(text.contains("type into \"First Name\""))
        #expect(!text.contains("Jane") && !text.contains("Doe"))
    }

    @Test func aFixedProblemIsEvidenceAndAnUnfixedOneIsnt() {
        let problems = [
            DottieAppTaskProblem(stepNumber: 1, expected: "press Return", whatHappened: "nothing changed", fix: "click \"Save\"", seenAt: now),
            DottieAppTaskProblem(stepNumber: 2, expected: "click \"Gone\"", whatHappened: "it wasn't there", fix: nil, seenAt: now)
        ]
        var material = Plan.Material()
        material.tasks = [task("Save", problems: problems)]
        let evidence = Plan.evidence(from: material)
        #expect(evidence.count == 2)
        #expect(evidence[1].text.contains("what worked: click \"Save\""))
    }

    @Test func aFailedJobIsOnlySeen() {
        var material = Plan.Material()
        material.tasks = [task("Try", ran: 2, worked: 0)]
        #expect(Plan.evidence(from: material).map(\.source) == [.seen])
    }

    @Test func aLongNoteKeepsItsEndAndTheTotalIsCapped() {
        var material = Plan.Material()
        material.notes = [DottieAppNote(id: UUID(), placeKey: "p", appName: "A", text: String(repeating: "a", count: 2000) + "END", writtenAt: now)]
        #expect(Plan.evidence(from: material).last?.text.hasSuffix("END") == true)
        material.notes = (0..<20).map { _ in
            DottieAppNote(id: UUID(), placeKey: "p", appName: "A", text: String(repeating: "b", count: 5000), writtenAt: now)
        }
        let total = Plan.evidence(from: material).reduce(0) { $0 + $1.text.count }
        #expect(total <= Plan.maximumEvidenceCharacters)
        #expect(Plan.evidence(from: Plan.Material()).isEmpty)
    }

    @Test func aSitesFlowsAreToldFromTheBrowsersOthers() {
        let mixed = DottieAppFlow(startedAt: now, steps: [flowStep("a", site: "www.notion.so"), flowStep("b", site: "notion.so"), flowStep("c", site: "x.com")])
        let old = DottieAppFlow(startedAt: now, steps: [flowStep("d", site: nil), flowStep("e", site: nil)])
        #expect(Plan.flows([mixed, old], atSite: "notion.so").map { $0.steps.map(\.label) } == [["a", "b"]])
        #expect(Plan.flows([mixed, old], atSite: nil) == [old])
        #expect(Plan.flows([mixed], atSite: "x.com").isEmpty)
    }

    @Test func forgettingASiteTakesItsStepsOutOfTheFlows() {
        let mixed = DottieAppFlow(startedAt: now, steps: [flowStep("a", site: "notion.so"), flowStep("b", site: "x.com"), flowStep("c", site: "x.com")])
        let onlyThere = DottieAppFlow(startedAt: now, steps: [flowStep("a", site: "notion.so"), flowStep("b", site: "www.notion.so")])
        let old = DottieAppFlow(startedAt: now, steps: [flowStep("d", site: nil), flowStep("e", site: nil)])
        let kept = DottieAppMemoryRecallPlan.flowsAfterForgetting([mixed, onlyThere, old], placeKey: "Notion.so")
        #expect(kept.map { $0.steps.map(\.label) } == [["b", "c"], ["d", "e"]])
    }

    // MARK: When to learn

    @Test func aFirstGuideNeedsAJobAWatchOrANote() {
        #expect(!Plan.isDue(nil, counts: Plan.MaterialCounts(pages: 90), now: now))
        #expect(Plan.isDue(nil, counts: Plan.MaterialCounts(tasks: 1), now: now))
        #expect(Plan.isDue(nil, counts: Plan.MaterialCounts(howTos: 1), now: now))
        #expect(Plan.isDue(nil, counts: Plan.MaterialCounts(notes: 1), now: now))
    }

    @Test func aGuideIsStudiedAgainOnlyWithSomethingNewAndNotTooSoon() {
        var known = guide()
        known.learnedFrom = Plan.MaterialCounts(pages: 5, tasks: 2, problems: 1)
        let soon = now.addingTimeInterval(3600), later = now.addingTimeInterval(Plan.quietSecondsBetweenUpdates + 1)
        #expect(!Plan.isDue(known, counts: Plan.MaterialCounts(pages: 5, tasks: 3, problems: 1), now: soon))
        #expect(Plan.isDue(known, counts: Plan.MaterialCounts(pages: 5, tasks: 3, problems: 1), now: later))
        #expect(Plan.isDue(known, counts: Plan.MaterialCounts(pages: 5, tasks: 2, problems: 2), now: later))
        #expect(!Plan.isDue(known, counts: known.learnedFrom, now: later))
        #expect(!Plan.isDue(known, counts: Plan.MaterialCounts(pages: 9, tasks: 2, problems: 1), now: later))
        #expect(Plan.isDue(known, counts: Plan.MaterialCounts(pages: 15, tasks: 2, problems: 1), now: later))
        #expect(Plan.isDue(known, counts: known.learnedFrom, now: now.addingTimeInterval(Plan.refreshSeconds + 1)))
    }

    // MARK: The prompt

    @Test func thePromptNumbersTheEvidenceAndTheGuide() {
        var known = guide(areas: [area("Calendar", route: "click \"Calendar\"")], facts: [fact("Dates are DD/MM/YYYY", confirmed: true)])
        known.turnedDown = ["Saves on Return"]
        known.closedQuestions = ["Which provider?"]
        let prompt = Plan.prompt(appName: "OpenEMR", guide: known, evidence: [Plan.EvidenceLine(text: "one", source: .seen), Plan.EvidenceLine(text: "two", source: .seen)])
        #expect(prompt.contains("[1] one\n[2] two"))
        #expect(prompt.contains("A1: Calendar. Get there: click \"Calendar\""))
        #expect(prompt.contains("F1 (the user's word): Dates are DD/MM/YYYY"))
        #expect(prompt.contains("never write them again: Saves on Return"))
        #expect(prompt.contains("never ask again: Which provider?"))
        #expect(Plan.prompt(appName: "OpenEMR", guide: nil, evidence: []).contains("Nothing yet."))
    }

    // MARK: Checking the answer

    private let evidence = [
        DottieAppGuidePlan.EvidenceLine(text: "Job \"Add a patient\": click \"New/Search\", then type into \"First Name\", then click \"Create New Patient\"", source: .didIt),
        DottieAppGuidePlan.EvidenceLine(text: "A page seen once: \"Patient Finder\". It has: button \"Search\"", source: .seen)
    ]

    @Test func anAnswerBackedByTheEvidenceIsKept() throws {
        let answer = """
        Sure: {"app_name":"","purpose":"Patient records","areas":[{"id":"","name":"New patient form","for":"make a record","route":"click \\"New/Search\\"",\
        "controls":[{"name":"Create New Patient","does":"saves it"}],"from":[2,1]}],\
        "facts":[{"id":"F2","text":"The form saves with \\"Create New Patient\\"","from":["1"]}],"wrong":[{"id":"F1","from":[1]}],"questions":["Which provider?"]}
        """
        let update = try #require(Plan.update(fromAnswer: answer, evidence: evidence))
        #expect(update.purpose == "Patient records")
        #expect(update.areas.first?.source == .didIt)
        #expect(update.areas.first?.guideIndex == nil)
        #expect(update.areas.first?.route == "click \"New/Search\"")
        #expect(update.areas.first?.controls == [DottieAppGuide.Control(name: "Create New Patient", does: "saves it")])
        #expect(update.facts == [Plan.Update.Fact(guideIndex: 1, text: "The form saves with \"Create New Patient\"", source: .didIt)])
        #expect(update.wrongFacts == [Plan.Update.WrongFact(guideIndex: 0, source: .didIt)])
        #expect(update.questions == ["Which provider?"])
        #expect(update.droppedCount == 0)
    }

    @Test func whatNoLineBacksIsDropped() throws {
        let answer = """
        {"areas":[{"name":"Reports","from":[]},{"name":"Fees","from":[9]},
        {"name":"Finder","route":"click \\"Made Up\\"","controls":[{"name":"Export all"},{"name":"Search"}],"from":[2]}],
        "facts":[{"text":"It logs out after 15 minutes"},{"text":"Click \\"Publish\\" to save","from":[1]}],"wrong":[{"id":"F1"}]}
        """
        let update = try #require(Plan.update(fromAnswer: answer, evidence: evidence))
        #expect(update.areas.map(\.name) == ["Finder"])
        #expect(update.areas[0].route == "")
        #expect(update.areas[0].controls.map(\.name) == ["Search"])
        #expect(update.facts.isEmpty)
        #expect(update.wrongFacts.isEmpty)
        #expect(update.droppedCount == 6)
    }

    @Test func anUnreadableAnswerIsNoAnswer() {
        #expect(Plan.update(fromAnswer: "I can't", evidence: evidence) == nil)
        #expect(Plan.update(fromAnswer: "{\"areas\":[{\"name\":", evidence: evidence) == nil)
        #expect(Plan.update(fromAnswer: "{\"hello\":1}", evidence: evidence) == nil)
    }

    @Test func quotedWordsAreFoundInBothKindsOfQuotes() {
        #expect(Plan.quotedLabels(in: "click \"Save\" then \u{201C}Close\u{201D}") == ["Save", "Close"])
        #expect(Plan.quotedLabels(in: "no quotes, one \" left open").isEmpty)
    }

    // MARK: Learning again

    @Test func learningAgainKeepsWhatWasKnown() {
        let known = guide(areas: [area("Calendar", route: "click \"Calendar\"")], facts: [fact("Dates are day first")])
        let after = learned(known, newFact("Each visit needs a provider picked"))
        #expect(after.areas == known.areas)
        #expect(after.facts.map(\.text) == ["Dates are day first", "Each visit needs a provider picked"])
    }

    @Test func theSameFactIsntAddedTwiceButItsOppositeIs() {
        let known = guide(facts: [fact("The patient form saves with Return")])
        #expect(learned(known, newFact("The patient form saves with return.")).facts.count == 1)
        #expect(learned(known, newFact("The patient form never saves with Return")).facts.count == 2)
    }

    @Test func aFactIsReplacedUnlessItsTheUsersWord() {
        let update = newFact("Dates are month first", .didIt, replacing: 0)
        #expect(learned(guide(facts: [fact("Dates are day first")]), update).facts.map(\.text) == ["Dates are month first"])
        #expect(learned(guide(facts: [fact("Dates are day first", confirmed: true)]), update).facts.map(\.text) == ["Dates are day first"])
        #expect(learned(guide(facts: [fact("Dates are day first", .toldByUser)]), update).facts.map(\.text) == ["Dates are day first"])
        let fromNewNote = newFact("Dates are month first", .toldByUser, replacing: 0)
        #expect(learned(guide(facts: [fact("Dates are day first", .toldByUser)]), fromNewNote).facts.map(\.text) == ["Dates are month first"])
        #expect(learned(guide(facts: [fact("Dates are day first", confirmed: true)]), fromNewNote).facts.map(\.text) == ["Dates are day first"])
    }

    @Test func aWrongFactGoesAndADoubtedUsersFactIsAskedAbout() throws {
        var update = Plan.Update()
        update.wrongFacts = [.init(guideIndex: 0, source: .didIt), .init(guideIndex: 1, source: .didIt), .init(guideIndex: 7, source: .didIt)]
        let known = guide(facts: [fact("Save is at the bottom"), fact("Dates are day first", confirmed: true)])
        let after = learned(known, update)
        #expect(after.facts.map(\.text) == ["Dates are day first"])
        let question = try #require(after.questions.first)
        #expect(question.text == "Is this still true? Dates are day first")
        #expect(question.aboutFactID == after.facts[0].id)
    }

    @Test func whatTheUserRemovedNeverComesBack() {
        let known = guide(areas: [area("Fees")], facts: [fact("The patient form saves with Return")])
        var trimmed = Plan.guide(known, removingFact: known.facts[0].id)
        trimmed = Plan.guide(trimmed, removingArea: known.areas[0].id)
        #expect(trimmed.facts.isEmpty && trimmed.areas.isEmpty)
        #expect(learned(trimmed, newFact("The patient form saves with Return", .didIt)).facts.isEmpty)
        #expect(learned(trimmed, newArea("fees")).areas.isEmpty)
    }

    @Test func anAreaSeenAgainGrowsInsteadOfDoubling() {
        let known = guide(areas: [area("Calendar", route: "click \"Calendar\"", controls: [.init(name: "Add", does: "new visit")])])
        let after = learned(known, newArea("calendar", controls: [.init(name: "add", does: ""), .init(name: "Today", does: "jumps to today")], source: .didIt))
        #expect(after.areas.count == 1)
        #expect(after.areas[0].id == known.areas[0].id)
        #expect(after.areas[0].route == "click \"Calendar\"")
        #expect(after.areas[0].controls == [.init(name: "Add", does: "new visit"), .init(name: "Today", does: "jumps to today")])
        #expect(after.areas[0].source == .didIt)
        #expect(learned(known, newArea("Schedule", replacing: 0)).areas.map(\.name) == ["Schedule"])
        #expect(learned(known, newArea("Schedule", replacing: 4)).areas.count == 2)
    }

    @Test func theUsersRouteStays() {
        let known = guide(areas: [area("Fees", route: "click \"Money\"")])
        let corrected = Plan.guide(known, correctingRouteOf: known.areas[0].id, to: " click \"Fees\" ")
        #expect(corrected.areas[0].routeIsFromUser)
        #expect(learned(corrected, newArea("Fees", route: "click \"Billing\"", source: .didIt)).areas[0].route == "click \"Fees\"")
        let emptied = Plan.guide(corrected, correctingRouteOf: known.areas[0].id, to: "")
        #expect(learned(emptied, newArea("Fees", route: "click \"Billing\"")).areas[0].route == "click \"Billing\"")
        #expect(Plan.guide(known, correctingRouteOf: UUID(), to: "x") == known)
    }

    @Test func tooManyFactsKeepTheUsersAndTheSurest() {
        let seenFacts = (0..<Plan.maximumFacts).map { fact("Seen thing number\($0)") }
        let known = guide(facts: [fact("Mine", confirmed: true, daysAgo: 400)] + seenFacts)
        let after = learned(known, newFact("Worked thing", .didIt))
        #expect(after.facts.count == Plan.maximumFacts)
        #expect(after.facts.contains { $0.text == "Mine" } && after.facts.contains { $0.text == "Worked thing" })
    }

    @Test func aSiteGetsTheNamePeopleCallIt() {
        var update = Plan.Update()
        update.appName = "OpenEMR"
        #expect(Plan.guide(nil, appName: "localhost", applying: update, counts: .init(), now: now).appName == "OpenEMR")
        #expect(Plan.guide(nil, appName: "Numbers", applying: update, counts: .init(), now: now).appName == "Numbers")
    }

    // MARK: The user's corrections

    @Test func correctingAFactMakesItTheUsersAndDropsTheOldWording() {
        let known = guide(facts: [fact("The patient form saves with Return")])
        let factID = known.facts[0].id
        let corrected = Plan.guide(known, correctingFact: factID, to: "The patient form only saves with the Save button")
        #expect(corrected.facts[0].isConfirmed && corrected.facts[0].source == .toldByUser)
        #expect(corrected.turnedDown == ["The patient form saves with Return"])
        #expect(Plan.guide(known, correctingFact: factID, to: "  ").facts.isEmpty)
        let ticked = Plan.guide(known, correctingFact: factID, to: known.facts[0].text)
        #expect(ticked.facts[0].isConfirmed && ticked.turnedDown.isEmpty)
        #expect(Plan.guide(known, confirmingFact: UUID()) == known)
    }

    @Test func anAnswerBecomesAFactAndIsntAskedAgain() {
        let question = DottieAppGuide.Question(id: UUID(), text: "Which provider is the usual one?", aboutFactID: nil)
        let known = guide(questions: [question])
        let answered = Plan.guide(known, answeringQuestion: question.id, with: "Primary care", now: now)
        #expect(answered.facts.map(\.text) == ["Which provider is the usual one? Primary care"])
        #expect(answered.facts[0].isUsersWord && answered.questions.isEmpty)
        var asksAgain = Plan.Update()
        asksAgain.questions = ["Which provider is the usual one?", "Does it print?"]
        #expect(learned(answered, asksAgain).questions.map(\.text) == ["Does it print?"])
        #expect(Plan.guide(known, answeringQuestion: question.id, with: nil, now: now).facts.isEmpty)
        #expect(Plan.guide(known, answeringQuestion: UUID(), with: "x", now: now) == known)
    }

    @Test func aDoubtedFactStaysOnYesAndGoesOnNo() {
        let doubted = fact("Dates are day first", .toldByUser)
        let question = DottieAppGuide.Question(id: UUID(), text: "Is this still true? Dates are day first", aboutFactID: doubted.id)
        let known = guide(facts: [doubted], questions: [question])
        let kept = Plan.guide(known, answeringQuestion: question.id, with: "Yes, always", now: now)
        #expect(kept.facts.map(\.text) == ["Dates are day first"] && kept.facts[0].isConfirmed)
        let changed = Plan.guide(known, answeringQuestion: question.id, with: "No, month first now", now: now)
        #expect(changed.facts.map(\.text) == ["Is this still true? Dates are day first No, month first now"])
    }

    // MARK: What a job gets

    @Test func aJobGetsItsPlacesInFullAndTheRestByName() {
        let known = guide(areas: [area("Calendar", purpose: "appointments", route: "click \"Calendar\""), area("Fees", purpose: "billing", route: "click \"Fees\"")],
                          facts: [fact("Search is slow"), fact("Appointments need a provider", .didIt), fact("Never pick Dr. Test", confirmed: true)])
        let text = Plan.jobText(known, forTask: "book an appointment for tomorrow")
        #expect(text.contains("Place: Calendar: appointments. Get there: click \"Calendar\""))
        #expect(text.contains("Other places there: Fees"))
        #expect(!text.contains("click \"Fees\""))
        #expect(text.contains("The user says: Never pick Dr. Test"))
        #expect(text.contains("Worked before: Appointments need a provider"))
        #expect(text.contains("Probably: Search is slow"))
        #expect(Plan.jobText(guide(), forTask: "x") == "")
    }

    @Test func aJobsTextIsCutBetweenLines() {
        let longFacts = (0..<30).map { fact("Fact number\($0) " + String(repeating: "word ", count: 30) + "end", confirmed: true) }
        let text = Plan.jobText(guide(facts: longFacts), forTask: "x")
        #expect(text.count <= Plan.maximumJobCharacters)
        #expect(text.hasSuffix("end"))
    }

    @Test func jevGetsOnlyTheWayThereAndSureFacts() {
        let known = guide(areas: [area("Calendar", purpose: "appointments", route: "click \"Calendar\"")],
                          facts: [fact("Appointments are blue"), fact("Appointments need a provider", .didIt), fact("Dates are day first", .toldByUser)])
        let text = Plan.jevText(known, forTask: "book an appointment")
        #expect(text == "In OpenEMR:\nTo get to Calendar: click \"Calendar\"\nDates are day first\nAppointments need a provider")
        #expect(Plan.jevText(guide(facts: [fact("Appointments are blue")]), forTask: "book an appointment") == "")
    }

    @Test func aRequestNamesItsAppOnlyWhenItPointsAtIt() {
        let names = ["localhost": "OpenEMR", "com.apple.notes": "Notes", "google.com": "Google", "docs.google.com": "Google Docs"]
        #expect(Plan.placeNamed(in: "add a patient in OpenEMR", appNamesByPlace: names) == "localhost")
        #expect(Plan.placeNamed(in: "Open docs.google.com and start a page", appNamesByPlace: names) == "docs.google.com")
        #expect(Plan.placeNamed(in: "write this in Google Docs", appNamesByPlace: names) == "docs.google.com")
        #expect(Plan.placeNamed(in: "write notes about cats", appNamesByPlace: names) == nil)
    }

    // MARK: Words for Home

    @Test func theCountsAndSourcesRead() {
        #expect(Plan.countsLine(guide(areas: [area("A")], facts: [fact("a"), fact("b")])) == "1 place \u{00B7} 2 facts")
        #expect(Plan.countsLine(guide()) == "")
        #expect(Plan.sourceText(.seen, isConfirmed: false) == "Seen on screen")
        #expect(Plan.sourceText(.seen, isConfirmed: true) == "You confirmed")
        #expect(Plan.sourceText(.toldByUser, isConfirmed: true) == "You told her")
        #expect(Plan.sourceText(.didIt, isConfirmed: false) == "Worked in a job")
        #expect(Plan.sourceText(.watched, isConfirmed: false) == "Watched you")
    }

    // MARK: The whole way

    @Test func aGuideIsLearnedCorrectedSavedAndUsed() throws {
        var material = Plan.Material()
        material.tasks = [task("Add a patient", steps: [step(.click, "New/Search"), step(.click, "Create New Patient")])]
        #expect(Plan.isDue(nil, counts: material.counts, now: now))
        let answer = """
        {"purpose":"Patient records","areas":[{"name":"New patient form","for":"add a patient","route":"click \\"New/Search\\"","from":[1]}],\
        "facts":[{"text":"Return saves the patient form","from":[1]}]}
        """
        let update = try #require(Plan.update(fromAnswer: answer, evidence: Plan.evidence(from: material)))
        var guide = Plan.guide(nil, appName: "OpenEMR", applying: update, counts: material.counts, now: now)
        guide = Plan.guide(guide, correctingFact: guide.facts[0].id, to: "Only Create New Patient saves the patient form")
        let saved = try JSONDecoder().decode(DottieAppGuide.self, from: JSONEncoder().encode(guide))
        #expect(saved == guide)
        let studiedAgain = Plan.guide(saved, appName: "OpenEMR", applying: update, counts: material.counts, now: now)
        #expect(studiedAgain.facts.map(\.text) == ["Only Create New Patient saves the patient form"])
        #expect(studiedAgain.areas.count == 1)
        let text = Plan.jobText(studiedAgain, forTask: "add a patient named Sam")
        #expect(text.contains("Get there: click \"New/Search\"") && text.contains("The user says: Only Create New Patient"))
    }

    @Test func aJobsTextIsQuick() {
        let known = guide(areas: (0..<Plan.maximumAreas).map { area("Area \($0)", purpose: "does thing \($0)", route: "click \"Thing \($0)\"") },
                          facts: (0..<Plan.maximumFacts).map { fact("Fact number\($0) about patients and visits") })
        let startedAt = Date()
        for _ in 0..<50 { _ = Plan.jobText(known, forTask: "add a patient visit") }
        #expect(Date().timeIntervalSince(startedAt) < 1.5)
    }
}
