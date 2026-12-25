//
//  HomeAppGuideSection.swift
//  leanring-buddy
//
//  Dottie's guide to one app or site in Home → Apps she knows: what it's
//  for with a Study button, what she isn't sure of with a box to answer,
//  the app's places (each opens to how to get there and what its buttons
//  do), and good-to-know facts with where each came from. Every piece can
//  be ticked, corrected or removed on its own; the rules are in
//  DottieAppGuide.
//

import SwiftUI

struct HomeAppGuideSection: View {
    let place: DottieKnownPlace
    /// The paragraph kept from before guides, shown until there's a guide.
    let olderCardText: String?
    @ObservedObject private var appGuides = DottieAppGuides.shared
    @State private var openAreaIDs = Set<UUID>()
    @State private var answersByQuestion: [UUID: String] = [:]
    @State private var showsEveryFact = false

    /// Facts shown before "Show all".
    private static let shownFactCount = 8

    private var placeKey: String { place.placeKey }

    var body: some View {
        let guide = appGuides.guide(forPlace: placeKey)
        VStack(alignment: .leading, spacing: 18) {
            overviewCard(guide)
            if let guide {
                if !guide.questions.isEmpty { questionsList(guide.questions) }
                if !guide.areas.isEmpty { areasList(guide.areas) }
                if !guide.facts.isEmpty { factsList(DottieAppGuidePlan.factsInJobOrder("", in: guide)) }
            }
        }
    }

    // MARK: What it's for

    private func overviewCard(_ guide: DottieAppGuide?) -> some View {
        let isStudying = appGuides.placesBeingStudied.contains(placeKey)
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Text("How \(guide?.appName ?? place.appName) works")
                    .dottieTextStyle(.bodyEmphasised)
                    .foregroundColor(DS.Colors.textPrimary)
                Spacer(minLength: 8)
                DottieKitButton(title: isStudying ? "Studying\u{2026}" : (guide == nil ? "Study it" : "Study again"), systemImageName: "book") {
                    appGuides.studyNow(placeKey: placeKey, appName: guide?.appName ?? place.appName)
                }
                .disabled(isStudying)
                .opacity(isStudying ? 0.5 : 1)
                .help("Dottie reads what she remembers of this app and works out how it works")
            }
            if let overviewText = guide?.purpose ?? olderCardText, !overviewText.isEmpty {
                Text(overviewText)
                    .dottieTextStyle(.body)
                    .foregroundColor(DS.Colors.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
            }
            Text(statusLine(guide))
                .dottieTextStyle(.caption)
                .foregroundColor(DS.Colors.textTertiary)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: DSRadius.large, style: .continuous).fill(DS.Colors.surface1))
        .overlay(RoundedRectangle(cornerRadius: DSRadius.large, style: .continuous).stroke(DS.Colors.borderSubtle, lineWidth: 1))
    }

    private func statusLine(_ guide: DottieAppGuide?) -> String {
        if let status = appGuides.statusByPlace[placeKey] { return status }
        guard let guide else { return "Not studied yet" }
        let studiedText = "studied " + HomeConversationSectionsPlan.lastUsedText(guide.updatedAt, now: Date()).lowercased()
        return [DottieAppGuidePlan.countsLine(guide), studiedText].filter { !$0.isEmpty }.joined(separator: " \u{00B7} ")
    }

    // MARK: What she isn't sure of

    private func questionsList(_ questions: [DottieAppGuide.Question]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            heading("She\u{2019}s not sure")
            ForEach(questions) { question in
                let answerBinding = Binding(
                    get: { answersByQuestion[question.id] ?? "" },
                    set: { answersByQuestion[question.id] = $0 }
                )
                VStack(alignment: .leading, spacing: 6) {
                    HStack(alignment: .top, spacing: 8) {
                        Text(question.text)
                            .dottieTextStyle(.body)
                            .foregroundColor(DS.Colors.textPrimary)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 8)
                        DottieIconButton(systemImageName: "xmark", helpText: "Don\u{2019}t ask this") {
                            appGuides.answer(questionID: question.id, with: nil, inPlace: placeKey)
                        }
                    }
                    HStack(spacing: 8) {
                        TextField("Your answer", text: answerBinding)
                            .textFieldStyle(.plain)
                            .dottieTextStyle(.body)
                            .padding(.horizontal, 8)
                            .frame(height: 28)
                            .overlay(RoundedRectangle(cornerRadius: DSRadius.small, style: .continuous).stroke(DS.Colors.borderStrong, lineWidth: 1))
                            .onSubmit { sendAnswer(to: question) }
                        DottieKitButton(title: "Answer") { sendAnswer(to: question) }
                            .disabled(answerBinding.wrappedValue.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(RoundedRectangle(cornerRadius: DSRadius.large, style: .continuous).fill(DS.Colors.accentSubtle))
            }
        }
    }

    private func sendAnswer(to question: DottieAppGuide.Question) {
        let answerText = (answersByQuestion[question.id] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !answerText.isEmpty else { return }
        appGuides.answer(questionID: question.id, with: answerText, inPlace: placeKey)
        answersByQuestion[question.id] = nil
    }

    // MARK: Places

    private func areasList(_ areas: [DottieAppGuide.Area]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            heading("Places in it")
            VStack(spacing: 0) {
                ForEach(areas) { area in
                    if area.id != areas.first?.id { DottieDivider() }
                    HomeGuideAreaRow(area: area, isOpen: openAreaIDs.contains(area.id)) {
                        if openAreaIDs.contains(area.id) { openAreaIDs.remove(area.id) } else { openAreaIDs.insert(area.id) }
                    } onCorrectRoute: { newRoute in
                        appGuides.correctRoute(ofArea: area.id, to: newRoute, inPlace: placeKey)
                    } onRemove: {
                        appGuides.remove(areaID: area.id, inPlace: placeKey)
                    }
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: DSRadius.large, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: DSRadius.large, style: .continuous).stroke(DS.Colors.borderSubtle, lineWidth: 1))
        }
    }

    // MARK: Facts

    private func factsList(_ facts: [DottieAppGuide.Fact]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            heading("Good to know")
            ForEach(showsEveryFact ? facts : Array(facts.prefix(Self.shownFactCount))) { fact in
                HomeGuideFactRow(fact: fact) {
                    appGuides.confirm(factID: fact.id, inPlace: placeKey)
                } onCorrect: { newText in
                    appGuides.correct(factID: fact.id, to: newText, inPlace: placeKey)
                } onRemove: {
                    appGuides.remove(factID: fact.id, inPlace: placeKey)
                }
            }
            if facts.count > Self.shownFactCount && !showsEveryFact {
                DottieKitButton(title: "Show all \(facts.count)", kind: .plain) { showsEveryFact = true }
            }
        }
    }

    private func heading(_ title: String) -> some View {
        Text(title)
            .dottieTextStyle(.bodyEmphasised)
            .foregroundColor(DS.Colors.textPrimary)
    }
}

/// One place in the app: its name and what it's for; open, how to get
/// there and what its buttons do.
private struct HomeGuideAreaRow: View {
    let area: DottieAppGuide.Area
    let isOpen: Bool
    let onToggle: () -> Void
    let onCorrectRoute: (String) -> Void
    let onRemove: () -> Void
    @State private var routeDraft: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button(action: onToggle) {
                HStack(spacing: 8) {
                    Text(area.name)
                        .dottieTextStyle(.bodyEmphasised)
                        .foregroundColor(DS.Colors.textPrimary)
                        .lineLimit(1)
                        .layoutPriority(1)
                    Text(area.purpose)
                        .dottieTextStyle(.caption)
                        .foregroundColor(DS.Colors.textTertiary)
                        .lineLimit(1)
                    Spacer(minLength: 8)
                    Image(systemName: isOpen ? "chevron.down" : "chevron.right")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundColor(DS.Colors.textTertiary)
                        .frame(width: 14)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(DottiePressableStyle())
            .pointerCursor()

            if isOpen { openDetails }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }

    @ViewBuilder
    private var openDetails: some View {
        if let routeDraft {
            HomeGuideEditor(startingText: routeDraft) { newRoute in
                onCorrectRoute(newRoute)
                self.routeDraft = nil
            } onCancel: {
                self.routeDraft = nil
            }
        } else {
            Text(area.route.isEmpty ? "She doesn\u{2019}t know how to get here yet" : "Get there: \(area.route)")
                .dottieTextStyle(.body)
                .foregroundColor(area.route.isEmpty ? DS.Colors.textTertiary : DS.Colors.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
        }
        ForEach(Array(area.controls.enumerated()), id: \.offset) { _, control in
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(control.name)
                    .dottieTextStyle(.captionEmphasised)
                    .foregroundColor(DS.Colors.textPrimary)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .overlay(RoundedRectangle(cornerRadius: 5, style: .continuous).stroke(DS.Colors.borderStrong, lineWidth: 1))
                Text(control.does)
                    .dottieTextStyle(.body)
                    .foregroundColor(DS.Colors.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        HStack(spacing: 4) {
            Text(DottieAppGuidePlan.sourceText(area.source, isConfirmed: false))
                .dottieTextStyle(.caption)
                .foregroundColor(DS.Colors.textTertiary)
            Spacer(minLength: 8)
            DottieIconButton(systemImageName: "pencil", helpText: "Correct how to get here") { routeDraft = area.route }
            DottieIconButton(systemImageName: "trash", helpText: "Remove this place", action: onRemove)
        }
    }
}

/// One fact with where it came from, and tick, correct and remove.
private struct HomeGuideFactRow: View {
    let fact: DottieAppGuide.Fact
    let onConfirm: () -> Void
    let onCorrect: (String) -> Void
    let onRemove: () -> Void
    @State private var isEditing = false

    var body: some View {
        if isEditing {
            HomeGuideEditor(startingText: fact.text) { newText in
                isEditing = false
                onCorrect(newText)
            } onCancel: {
                isEditing = false
            }
        } else {
            HStack(alignment: .top, spacing: 4) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(fact.text)
                        .dottieTextStyle(.body)
                        .foregroundColor(DS.Colors.textPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                        .textSelection(.enabled)
                    Text(DottieAppGuidePlan.sourceText(fact.source, isConfirmed: fact.isConfirmed))
                        .dottieTextStyle(.caption)
                        .foregroundColor(fact.isUsersWord ? DS.Colors.success : DS.Colors.textTertiary)
                }
                Spacer(minLength: 8)
                if !fact.isUsersWord {
                    DottieIconButton(systemImageName: "checkmark", helpText: "That\u{2019}s right", action: onConfirm)
                }
                DottieIconButton(systemImageName: "pencil", helpText: "Correct it") { isEditing = true }
                DottieIconButton(systemImageName: "trash", helpText: "Remove it", action: onRemove)
            }
        }
    }
}

/// A small box to correct one line, with Save and Cancel.
private struct HomeGuideEditor: View {
    let onSave: (String) -> Void
    let onCancel: () -> Void
    @State private var draftText: String
    @FocusState private var isFocused: Bool

    init(startingText: String, onSave: @escaping (String) -> Void, onCancel: @escaping () -> Void) {
        self.onSave = onSave
        self.onCancel = onCancel
        _draftText = State(initialValue: startingText)
    }

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            TextField("", text: $draftText, axis: .vertical)
                .textFieldStyle(.plain)
                .dottieTextStyle(.body)
                .focused($isFocused)
                .padding(.horizontal, 8)
                .padding(.vertical, 6)
                .overlay(RoundedRectangle(cornerRadius: DSRadius.small, style: .continuous).stroke(DS.Colors.borderStrong, lineWidth: 1))
                .onSubmit { onSave(draftText) }
            DottieKitButton(title: "Save", kind: .primary) { onSave(draftText) }
            DottieKitButton(title: "Cancel", kind: .plain, action: onCancel)
        }
        .onAppear { isFocused = true }
        .onExitCommand(perform: onCancel)
    }
}
