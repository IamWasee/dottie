//
//  HomeNewDotSheet.swift
//  leanring-buddy
//
//  The revamp's New Dot sheet (design step 4, 50-dots.js): a name that
//  starts as the logo's own name, what its job is, the logo (a shape and
//  a colour, or Random), the skills it can use and an optional first
//  task. Also `HomeDotLogoPicker`, the same shape and colour picker the
//  Dot's Settings tab opens.
//

import SwiftUI

struct HomeNewDotSheet: View {
    @ObservedObject var clickyRoster: ClickyRoster
    @ObservedObject private var skillLibrary: ClickySkillLibrary
    let onFinish: (ClickyAgent?) -> Void

    @State private var chosenIdentity: DottieDotIdentity
    @State private var dotName: String
    /// The name follows the logo until the user types their own.
    @State private var hasTypedOwnName = false
    @State private var jobText = ""
    @State private var firstTaskText = ""
    @State private var chosenSkillNames: Set<String>

    private let isDotsRuntimeReady = GeminiCLIAgentRuntime.locateGeminiCLIExecutable() != nil

    init(clickyRoster: ClickyRoster, onFinish: @escaping (ClickyAgent?) -> Void) {
        self.clickyRoster = clickyRoster
        self._skillLibrary = ObservedObject(wrappedValue: clickyRoster.skillLibrary)
        self.onFinish = onFinish
        let suggestedIdentity = DottieDotIdentity.forNewDot(runningIdentities: clickyRoster.agents.compactMap(\.dotIdentity))
        self._chosenIdentity = State(initialValue: suggestedIdentity)
        self._dotName = State(initialValue: suggestedIdentity.defaultName)
        self._chosenSkillNames = State(initialValue: Set(clickyRoster.skillLibrary.skills.map(\.name)))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("New Dot")
                .dottieTextStyle(.headline)
                .foregroundColor(DS.Colors.textPrimary)

            if !isDotsRuntimeReady && !DottieMausBot.shared.isSetUp {
                Text("Dottie is still getting Dots ready (a one-time download of about 70 MB). You can make one now; its first task starts as soon as that's done.")
                    .dottieTextStyle(.caption)
                    .foregroundColor(DS.Colors.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            labeledField("Name") {
                TextField(chosenIdentity.defaultName, text: Binding(
                    get: { dotName },
                    set: { typedName in
                        dotName = typedName
                        hasTypedOwnName = true
                    }
                ))
                .textFieldStyle(.roundedBorder)
            }

            labeledField("What\u{2019}s its job?") {
                TextEditor(text: $jobText)
                    .font(.system(size: 13))
                    .scrollContentBackground(.hidden)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 5)
                    .frame(height: 58)
                    .background(DS.Colors.background)
                    .overlay(
                        RoundedRectangle(cornerRadius: DSRadius.small, style: .continuous)
                            .stroke(DS.Colors.borderStrong, lineWidth: 1)
                    )
                    .overlay(alignment: .topLeading) {
                        if jobText.isEmpty {
                            Text("Every Friday, collect receipts from Mail and file them as expenses in Xero.")
                                .dottieTextStyle(.body)
                                .foregroundColor(DS.Colors.textTertiary)
                                .padding(.horizontal, 11)
                                .padding(.vertical, 5)
                                .allowsHitTesting(false)
                        }
                    }
            }

            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    fieldLabel("Logo")
                    Spacer()
                    DottieKitButton(title: "Random", systemImageName: "repeat", kind: .plain) {
                        chooseIdentity(HomeDotLogoPicker.randomIdentity())
                    }
                }
                HomeDotLogoPicker(identity: Binding(get: { chosenIdentity }, set: { chooseIdentity($0) }))
            }

            if !skillLibrary.skills.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    fieldLabel("Skills it can use")
                    ScrollView {
                        VStack(alignment: .leading, spacing: 6) {
                            ForEach(skillLibrary.skills) { skill in
                                Toggle(skill.name, isOn: Binding(
                                    get: { chosenSkillNames.contains(skill.name) },
                                    set: { isChosen in
                                        if isChosen { chosenSkillNames.insert(skill.name) } else { chosenSkillNames.remove(skill.name) }
                                    }
                                ))
                                .toggleStyle(.checkbox)
                                .dottieTextStyle(.body)
                                .help(skill.description)
                                .pointerCursor()
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .frame(maxHeight: 120)
                }
            }

            labeledField("First task (optional)") {
                TextField("Collect this week\u{2019}s receipts", text: $firstTaskText)
                    .textFieldStyle(.roundedBorder)
            }

            HStack(spacing: 8) {
                Spacer()
                DottieKitButton(title: "Cancel") { onFinish(nil) }
                    .keyboardShortcut(.cancelAction)
                DottieKitButton(title: "Create Dot", kind: .primary) { createDot() }
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(.horizontal, 24)
        .padding(.top, 22)
        .padding(.bottom, 20)
        .frame(width: 500, alignment: .leading)
        .background(DS.Colors.background)
    }

    private func chooseIdentity(_ newIdentity: DottieDotIdentity) {
        chosenIdentity = newIdentity
        if !hasTypedOwnName { dotName = newIdentity.defaultName }
    }

    private func createDot() {
        let trimmedName = dotName.trimmingCharacters(in: .whitespacesAndNewlines)
        let createdAgent = clickyRoster.createAgent(
            name: trimmedName.isEmpty ? chosenIdentity.defaultName : trimmedName,
            purpose: jobText.trimmingCharacters(in: .whitespacesAndNewlines),
            dotIdentity: chosenIdentity,
            enabledSkillNames: skillLibrary.skills.map(\.name).filter { chosenSkillNames.contains($0) }
        )
        let trimmedFirstTask = firstTaskText.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedFirstTask.isEmpty {
            clickyRoster.sendMessage(trimmedFirstTask, to: createdAgent)
        }
        onFinish(createdAgent)
    }

    private func fieldLabel(_ title: String) -> some View {
        Text(title)
            .dottieTextStyle(.captionEmphasised)
            .foregroundColor(DS.Colors.textSecondary)
    }

    private func labeledField<Field: View>(_ title: String, @ViewBuilder field: () -> Field) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            fieldLabel(title)
            field()
        }
    }
}

/// The logo picker: the logo at 56 pt, a Round / Sharp switch with the
/// group's 10 shapes, and the 10 colour families (tone 3).
struct HomeDotLogoPicker: View {
    @Binding var identity: DottieDotIdentity

    static func randomIdentity() -> DottieDotIdentity {
        DottieDotIdentity(
            shapeIndex: Int.random(in: 0..<DottieDotIdentity.shapeCount),
            colourFamilyIndex: Int.random(in: 0..<DottieDotIdentity.colourFamilyNames.count)
        )
    }

    var body: some View {
        HStack(alignment: .center, spacing: 14) {
            DottieDotLogo(identity: identity, size: 56)
            VStack(alignment: .leading, spacing: 8) {
                DottieSegmentedControl(
                    segmentTitles: ["Round", "Sharp"],
                    selectedSegmentIndex: Binding(
                        get: { identity.isRoundShape ? 0 : 1 },
                        set: { selectedGroupIndex in
                            let numberWithinGroup = identity.numberWithinShapeGroup - 1
                            identity = DottieDotIdentity(
                                shapeIndex: selectedGroupIndex * DottieDotIdentity.roundShapeCount + numberWithinGroup,
                                colourFamilyIndex: identity.colourFamilyIndex, tone: identity.tone
                            )
                        }
                    )
                )
                .frame(width: 160)
                HStack(spacing: 6) {
                    let firstShapeIndexInGroup = identity.isRoundShape ? 0 : DottieDotIdentity.roundShapeCount
                    ForEach(firstShapeIndexInGroup..<(firstShapeIndexInGroup + DottieDotIdentity.roundShapeCount), id: \.self) { shapeIndex in
                        shapeButton(shapeIndex: shapeIndex)
                    }
                }
                HStack(spacing: 8) {
                    ForEach(DottieDotIdentity.colourFamilyNames.indices, id: \.self) { colourFamilyIndex in
                        colourButton(colourFamilyIndex: colourFamilyIndex)
                    }
                }
            }
        }
    }

    private func shapeButton(shapeIndex: Int) -> some View {
        let shapeIdentity = DottieDotIdentity(shapeIndex: shapeIndex, colourFamilyIndex: identity.colourFamilyIndex, tone: 2)
        let isSelected = shapeIndex == identity.shapeIndex
        return Button {
            identity = DottieDotIdentity(shapeIndex: shapeIndex, colourFamilyIndex: identity.colourFamilyIndex, tone: identity.tone)
        } label: {
            DottieDotLogo(identity: shapeIdentity, size: 28)
                .overlay(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .stroke(isSelected ? DS.Colors.accent : Color.clear, lineWidth: 2)
                )
        }
        .buttonStyle(.plain)
        .help(shapeIdentity.defaultName.components(separatedBy: " ").first ?? "")
        .pointerCursor()
    }

    private func colourButton(colourFamilyIndex: Int) -> some View {
        let isSelected = colourFamilyIndex == identity.colourFamilyIndex
        return Button {
            identity = DottieDotIdentity(shapeIndex: identity.shapeIndex, colourFamilyIndex: colourFamilyIndex, tone: identity.tone)
        } label: {
            Circle()
                .fill(DotPalette.all[colourFamilyIndex][DottieDotIdentity.defaultTone - 1])
                .frame(width: 18, height: 18)
                .overlay(Circle().stroke(isSelected ? DS.Colors.textPrimary : Color.clear, lineWidth: 2))
        }
        .buttonStyle(.plain)
        .help(DottieDotIdentity.colourFamilyNames[colourFamilyIndex])
        .pointerCursor()
    }
}
