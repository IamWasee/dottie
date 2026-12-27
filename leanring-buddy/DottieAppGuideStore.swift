//
//  DottieAppGuideStore.swift
//  leanring-buddy
//
//  Dottie's guides to apps and sites on disk (DottieAppGuide has the
//  rules), and the one call that writes them. A guide is updated in the
//  background after a job or a watch that left something new, after the
//  user teaches her, and when they press Study in Home → Apps she knows.
//  Nothing is sent just because an app was used: what app memory sees stays
//  on the Mac until one of those. Kept in Application Support/Dottie/
//  AppTasks/guides.json.
//

import Combine
import Foundation

@MainActor
final class DottieAppGuides: ObservableObject {
    static let shared = DottieAppGuides()

    @Published private(set) var guidesByPlace: [String: DottieAppGuide] = [:]
    @Published private(set) var placesBeingStudied = Set<String>()
    /// How the last study went, for the page.
    @Published private(set) var statusByPlace: [String: String] = [:]
    private let fileURL: URL

    private init() {
        let applicationSupportURL = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        fileURL = applicationSupportURL.appendingPathComponent("Dottie/AppTasks/guides.json")
        guidesByPlace = DottieFileLoader.load([String: DottieAppGuide].self, from: fileURL) ?? [:]
    }

    func guide(forPlace placeKey: String) -> DottieAppGuide? { guidesByPlace[placeKey.lowercased()] }

    /// The place a request names, among the ones she has a guide to.
    func placeNamed(in request: String) -> String? {
        DottieAppGuidePlan.placeNamed(in: request, appNamesByPlace: guidesByPlace.mapValues(\.appName))
    }

    // MARK: Learning

    /// After a job, a watch or typed notes: learns only when there's enough new.
    func studyIfDue(placeKey: String, appName: String) {
        study(placeKey: placeKey, appName: appName, isAskedByUser: false)
    }

    /// The user pressed Study, or taught her something.
    func studyNow(placeKey: String, appName: String) {
        study(placeKey: placeKey, appName: appName, isAskedByUser: true)
    }

    private func study(placeKey givenPlaceKey: String, appName: String, isAskedByUser: Bool) {
        let placeKey = givenPlaceKey.lowercased()
        guard !placesBeingStudied.contains(placeKey) else { return }
        let guideBefore = guidesByPlace[placeKey]
        // Studied a moment ago: not worth reading app memory's files to find out.
        if !isAskedByUser, let guideBefore,
           Date().timeIntervalSince(guideBefore.updatedAt) < DottieAppGuidePlan.quietSecondsBetweenUpdates { return }
        let material = gatheredMaterial(forPlace: placeKey)
        guard isAskedByUser || DottieAppGuidePlan.isDue(guideBefore, counts: material.counts, now: Date()) else { return }
        let evidence = DottieAppGuidePlan.evidence(from: material)
        guard !evidence.isEmpty else {
            if isAskedByUser { statusByPlace[placeKey] = "Nothing to learn from yet" }
            return
        }
        placesBeingStudied.insert(placeKey)
        statusByPlace[placeKey] = nil
        let requestBody: [String: Any] = [
            "provider": "request",
            "contents": [["role": "user", "parts": [["text": DottieAppGuidePlan.prompt(appName: appName, guide: guideBefore, evidence: evidence)]]]],
            "generationConfig": ["maxOutputTokens": 3000]
        ]
        Task { [weak self] in
            let answerText = await DottieChat.send(requestBody, timeout: 60)
            guard let self else { return }
            // Forgotten while the answer was on its way: it stays forgotten.
            guard self.placesBeingStudied.remove(placeKey) != nil else { return }
            guard let answerText, let update = DottieAppGuidePlan.update(fromAnswer: answerText, evidence: evidence) else {
                if isAskedByUser { self.statusByPlace[placeKey] = "That didn\u{2019}t work, try again" }
                DottieLog.notice("📖 An app's guide couldn't be written this time")
                return
            }
            // The model pointed at the guide's lines as they were when it was
            // asked, so a guide the user corrected meanwhile is kept as it is.
            guard self.guidesByPlace[placeKey] == guideBefore else {
                DottieLog.notice("📖 An app's guide was corrected while she studied; the correction was kept")
                if isAskedByUser { self.statusByPlace[placeKey] = "You changed it meanwhile, study again" }
                return
            }
            self.guidesByPlace[placeKey] = DottieAppGuidePlan.guide(guideBefore, appName: appName, applying: update, counts: material.counts, now: Date())
            self.save()
            DottieLog.notice("📖 Learned an app: \(public: update.areas.count) place(s), \(public: update.facts.count) fact(s), \(public: update.droppedCount) left out with nothing to back them")
        }
    }

    private func gatheredMaterial(forPlace placeKey: String) -> DottieAppGuidePlan.Material {
        let remembered = DottieAppMemory.shared.pagesAndFlows(forPlace: placeKey)
        return DottieAppGuidePlan.Material(
            pages: remembered.pages, flows: remembered.flows,
            tasks: DottieAppTasks.shared.tasks.filter { $0.places.contains(placeKey) },
            howTos: DottieWatchAndLearn.shared.howTos.filter { ($0.places ?? []).contains(placeKey) },
            notes: DottieAppNotes.shared.notes(forPlace: placeKey)
        )
    }

    // MARK: The user's corrections

    func confirm(factID: UUID, inPlace placeKey: String) {
        change(placeKey) { DottieAppGuidePlan.guide($0, confirmingFact: factID) }
    }

    func correct(factID: UUID, to newText: String, inPlace placeKey: String) {
        change(placeKey) { DottieAppGuidePlan.guide($0, correctingFact: factID, to: newText) }
    }

    func remove(factID: UUID, inPlace placeKey: String) {
        change(placeKey) { DottieAppGuidePlan.guide($0, removingFact: factID) }
    }

    func remove(areaID: UUID, inPlace placeKey: String) {
        change(placeKey) { DottieAppGuidePlan.guide($0, removingArea: areaID) }
    }

    func correctRoute(ofArea areaID: UUID, to newRoute: String, inPlace placeKey: String) {
        change(placeKey) { DottieAppGuidePlan.guide($0, correctingRouteOf: areaID, to: newRoute) }
    }

    /// Nil closes the question without an answer.
    func answer(questionID: UUID, with answer: String?, inPlace placeKey: String) {
        change(placeKey) { DottieAppGuidePlan.guide($0, answeringQuestion: questionID, with: answer, now: Date()) }
    }

    func forget(placeKey: String) {
        let key = placeKey.lowercased()
        placesBeingStudied.remove(key)
        statusByPlace[key] = nil
        guard guidesByPlace.removeValue(forKey: key) != nil else { return }
        save()
    }

    func forgetAll() {
        placesBeingStudied = []
        statusByPlace = [:]
        guidesByPlace = [:]
        save()
    }

    private func change(_ placeKey: String, _ corrected: (DottieAppGuide) -> DottieAppGuide) {
        let key = placeKey.lowercased()
        guard let guide = guidesByPlace[key] else { return }
        guidesByPlace[key] = corrected(guide)
        save()
    }

    private func save() {
        try? FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        guard let fileData = try? JSONEncoder().encode(guidesByPlace) else { return }
        _ = DottieFileSaver.save(fileData, to: fileURL)
    }
}
