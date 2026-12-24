//
//  HomeLessonSection.swift
//  leanring-buddy
//
//  A lesson read back in Home → Apps she knows: what Dottie understood,
//  her questions with a box to answer, a request to try it with while the
//  user watches, and That's right to put the card away. The steps
//  themselves are in the task list below it.
//

import SwiftUI

struct HomeLessonSection: View {
    let lesson: DottieLesson
    /// Runs a request on the screen, with the user watching.
    let tryRequest: (String) -> Void
    let teachAgain: () -> Void

    @ObservedObject private var lessonStore = DottieLessons.shared
    @State private var answersByQuestion: [UUID: String] = [:]
    @State private var testRequest: String

    init(lesson: DottieLesson, tryRequest: @escaping (String) -> Void, teachAgain: @escaping () -> Void) {
        self.lesson = lesson
        self.tryRequest = tryRequest
        self.teachAgain = teachAgain
        _testRequest = State(initialValue: lesson.testRequest)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Did I get this right? \(lesson.name)")
                    .dottieTextStyle(.bodyEmphasised)
                    .foregroundColor(DS.Colors.textPrimary)
                Text(lesson.summary)
                    .dottieTextStyle(.body)
                    .foregroundColor(DS.Colors.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
            }
            ForEach(lesson.questions) { question in
                questionRow(question)
            }
            if !lesson.taskNames.isEmpty {
                HStack(spacing: 8) {
                    textBox("Try it with other details", text: $testRequest) { runTest() }
                    DottieKitButton(title: "Try it while I watch", systemImageName: "play") { runTest() }
                        .disabled(isBlank(testRequest))
                }
            }
            HStack(spacing: 8) {
                DottieKitButton(title: "That\u{2019}s right", kind: .primary) { lessonStore.close(lessonID: lesson.id) }
                DottieKitButton(title: "Teach it again", systemImageName: "record.circle") { teachAgain() }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: DSRadius.large, style: .continuous).fill(DS.Colors.accentSubtle))
    }

    private func questionRow(_ question: DottieLesson.Question) -> some View {
        let answerBinding = Binding(
            get: { answersByQuestion[question.id] ?? "" },
            set: { answersByQuestion[question.id] = $0 }
        )
        return VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top, spacing: 8) {
                Text(question.text)
                    .dottieTextStyle(.body)
                    .foregroundColor(DS.Colors.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 8)
                DottieIconButton(systemImageName: "xmark", helpText: "Don\u{2019}t ask this") {
                    lessonStore.answer(questionID: question.id, inLesson: lesson.id, with: nil)
                }
            }
            HStack(spacing: 8) {
                textBox("Your answer", text: answerBinding) { sendAnswer(to: question) }
                DottieKitButton(title: "Answer") { sendAnswer(to: question) }
                    .disabled(isBlank(answerBinding.wrappedValue))
            }
        }
    }

    private func textBox(_ placeholder: String, text: Binding<String>, onSubmit: @escaping () -> Void) -> some View {
        TextField(placeholder, text: text)
            .textFieldStyle(.plain)
            .dottieTextStyle(.body)
            .padding(.horizontal, 8)
            .frame(height: 28)
            .overlay(RoundedRectangle(cornerRadius: DSRadius.small, style: .continuous).stroke(DS.Colors.borderStrong, lineWidth: 1))
            .onSubmit(onSubmit)
    }

    private func isBlank(_ text: String) -> Bool {
        text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private func sendAnswer(to question: DottieLesson.Question) {
        let answerText = answersByQuestion[question.id] ?? ""
        guard !isBlank(answerText) else { return }
        lessonStore.answer(questionID: question.id, inLesson: lesson.id, with: answerText)
        answersByQuestion[question.id] = nil
    }

    private func runTest() {
        guard !isBlank(testRequest) else { return }
        tryRequest(testRequest.trimmingCharacters(in: .whitespacesAndNewlines))
    }
}
