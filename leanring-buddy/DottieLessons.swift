//
//  DottieLessons.swift
//  leanring-buddy
//
//  The lessons the user gave Dottie, waiting to be checked in Home → Apps
//  she knows: what she understood, what she still has to ask, and one try
//  while the user watches (DottieTeachPlan has the rules). A lesson only
//  leaves tasks and tips behind; it never clicks anything itself.
//

import Combine
import Foundation

@MainActor
final class DottieLessons: ObservableObject {
    static let shared = DottieLessons()

    @Published private(set) var lessons: [DottieLesson]

    private let fileURL: URL

    private init() {
        let applicationSupportURL = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        fileURL = applicationSupportURL.appendingPathComponent("Dottie/Watched/lessons.json")
        lessons = DottieFileLoader.load([DottieLesson].self, from: fileURL) ?? []
    }

    func waitingLessons(forPlace placeKey: String) -> [DottieLesson] {
        lessons.filter { $0.places.contains(placeKey) }.sorted { $0.taughtAt > $1.taughtAt }
    }

    func add(_ lesson: DottieLesson) {
        lessons = DottieLessonPlan.lessons(lessons, adding: lesson)
        save()
    }

    /// The answer becomes a tip for the lesson's tasks. Nil: not asked again.
    func answer(questionID: UUID, inLesson lessonID: UUID, with answer: String?) {
        guard let lessonIndex = lessons.firstIndex(where: { $0.id == lessonID }),
              let question = lessons[lessonIndex].questions.first(where: { $0.id == questionID }) else { return }
        lessons[lessonIndex].questions.removeAll { $0.id == questionID }
        save()
        guard let answer = answer?.trimmingCharacters(in: .whitespacesAndNewlines), !answer.isEmpty else { return }
        let lesson = lessons[lessonIndex]
        DottieAppTasks.shared.addTip(DottieLessonPlan.tip(question: question.text, answer: answer),
                                     toTasksNamed: lesson.taskNames, places: lesson.places)
    }

    /// The user checked it: the card goes, what was learned stays.
    func close(lessonID: UUID) {
        lessons.removeAll { $0.id == lessonID }
        save()
    }

    /// Everything about one place was forgotten.
    func forget(placeKey: String) {
        guard lessons.contains(where: { $0.places.contains(placeKey) }) else { return }
        lessons.removeAll { $0.places.contains(placeKey) }
        save()
    }

    func forgetAll() {
        lessons = []
        save()
    }

    private func save() {
        guard let lessonsData = try? JSONEncoder().encode(lessons) else { return }
        try? FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        DottieFileSaver.save(lessonsData, to: fileURL)
    }
}
