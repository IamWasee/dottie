//
//  HomeSkillsSheets.swift
//  leanring-buddy
//
//  The sheets of the revamp's Skills page (design step 5, 60-skills.js):
//  a skill's details (what it can do, asks to try, what it needs, which
//  Dots use it, Add or Remove), New skill (name, when to use it, steps in
//  plain words) and Let Dottie write one (a Dot writes the skill from a
//  short description).
//

import AppKit
import SwiftUI

// MARK: - Details

struct HomeSkillDetailSheet: View {
    let item: HomeSkillsPlan.Item
    @ObservedObject var clickyRoster: ClickyRoster
    let isAdded: Bool
    let isBusy: Bool
    let problemText: String?
    let onAdd: () -> Void
    let onRemove: () -> Void
    let onClose: () -> Void
    @State private var skillFileText = ""

    private var librarySkillName: String? {
        switch item.source {
        case .starterSkill(let skillName), .librarySkill(let skillName): return skillName
        case .connectorPreset, .commandLineTool: return nil
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 16) {
                HomeSkillIcon(item: item, size: 56)
                VStack(alignment: .leading, spacing: 3) {
                    Text(item.name)
                        .dottieTextStyle(.title3)
                        .foregroundColor(DS.Colors.textPrimary)
                    Text("\(item.makerLine) \u{00B7} \(item.category.rawValue)")
                        .dottieTextStyle(.caption)
                        .foregroundColor(DS.Colors.textTertiary)
                }
                Spacer(minLength: 8)
                primaryButton
            }

            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    Text(item.summary)
                        .dottieTextStyle(.body)
                        .foregroundColor(DS.Colors.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)

                    if let problemText {
                        Label(problemText, systemImage: "exclamationmark.triangle")
                            .dottieTextStyle(.body)
                            .foregroundColor(DS.Colors.destructiveText)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    if !item.whatItCanDo.isEmpty {
                        group("What it can do") {
                            ForEach(item.whatItCanDo, id: \.self) { abilityLine in
                                Label {
                                    Text(abilityLine).dottieTextStyle(.body).foregroundColor(DS.Colors.textPrimary)
                                } icon: {
                                    Image(systemName: "checkmark").foregroundColor(DS.Colors.success)
                                }
                            }
                        }
                    }

                    if !item.exampleAsks.isEmpty {
                        group("Try asking") {
                            HStack(spacing: 8) {
                                ForEach(item.exampleAsks, id: \.self) { exampleAsk in
                                    Text("\u{201C}\(exampleAsk)\u{201D}")
                                        .dottieTextStyle(.body)
                                        .foregroundColor(DS.Colors.textPrimary)
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 6)
                                        .background(RoundedRectangle(cornerRadius: DSRadius.medium, style: .continuous).fill(DS.Colors.surface1))
                                }
                            }
                        }
                    }

                    if !item.needs.isEmpty {
                        group("Needs") {
                            HStack(spacing: 8) {
                                ForEach(item.needs, id: \.self) { need in
                                    DottieBadge(title: need, tone: need.lowercased().contains("permission") ? .warning : .neutral)
                                }
                            }
                        }
                    }

                    if let librarySkillName {
                        group("Dots that can use it") {
                            if clickyRoster.agents.isEmpty {
                                Text("No Dots yet. Every new Dot gets the skills you\u{2019}ve added.")
                                    .dottieTextStyle(.body)
                                    .foregroundColor(DS.Colors.textSecondary)
                            } else if !isAdded {
                                Text("Add it first, then pick which Dots use it.")
                                    .dottieTextStyle(.body)
                                    .foregroundColor(DS.Colors.textSecondary)
                            } else {
                                ForEach(clickyRoster.agents) { agent in
                                    HStack(spacing: 10) {
                                        DottieDotLogo(identity: clickyRoster.dotIdentity(for: agent), size: 24)
                                        Text(agent.name)
                                            .dottieTextStyle(.body)
                                            .foregroundColor(DS.Colors.textPrimary)
                                        Spacer()
                                        DottieToggle(
                                            isOn: Binding(
                                                get: { clickyRoster.isSkill(librarySkillName, enabledFor: agent) },
                                                set: { clickyRoster.setSkill(librarySkillName, enabled: $0, forAgentID: agent.id) }
                                            ),
                                            accessibilityTitle: "\(agent.name) uses \(item.name)"
                                        )
                                    }
                                }
                            }
                        }
                    } else if item.kind == .connector {
                        group("Dots that can use it") {
                            Text("Once it\u{2019}s connected, Dottie and every Dot can use it.")
                                .dottieTextStyle(.body)
                                .foregroundColor(DS.Colors.textSecondary)
                        }
                    }

                    if !skillFileText.isEmpty {
                        group("The steps it follows") {
                            Text(skillFileText)
                                .font(.system(size: 12, design: .monospaced))
                                .foregroundColor(DS.Colors.textSecondary)
                                .textSelection(.enabled)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(12)
                                .background(RoundedRectangle(cornerRadius: DSRadius.medium, style: .continuous).fill(DS.Colors.surface1))
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(maxHeight: 460)

            HStack {
                if isAdded && item.kind != .tool {
                    DottieKitButton(title: "Remove", kind: .destructive, action: onRemove)
                }
                Spacer()
                DottieKitButton(title: "Done", action: onClose)
                    .keyboardShortcut(.cancelAction)
            }
        }
        .padding(.horizontal, 28)
        .padding(.top, 24)
        .padding(.bottom, 22)
        .frame(width: 600)
        .background(DS.Colors.background)
        .task(id: isAdded) { loadSkillFile() }
    }

    @ViewBuilder
    private var primaryButton: some View {
        if isBusy {
            ProgressView().controlSize(.small)
        } else if isAdded {
            Label("Added", systemImage: "checkmark")
                .dottieTextStyle(.bodyEmphasised)
                .foregroundColor(DS.Colors.success)
        } else {
            DottieKitButton(title: item.kind == .connector ? "Connect" : "Add",
                            systemImageName: item.kind == .connector ? "link" : "plus",
                            kind: .primary, action: onAdd)
        }
    }

    private func group<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .dottieTextStyle(.bodyEmphasised)
                .foregroundColor(DS.Colors.textPrimary)
            content()
        }
    }

    /// A skill already in the library shows its own SKILL.md, so the user
    /// sees exactly what a Dot reads; a starter shows the steps it will add.
    private func loadSkillFile() {
        guard let librarySkillName else { return }
        if let skill = clickyRoster.skillLibrary.skill(named: librarySkillName),
           let fileText = try? String(contentsOf: skill.skillFileURL, encoding: .utf8) {
            skillFileText = fileText
        } else if let starterSkill = DottieStarterSkills.starterSkill(named: librarySkillName) {
            skillFileText = starterSkill.instructions
        }
    }
}

// MARK: - New skill

struct HomeNewSkillSheet: View {
    @ObservedObject var clickyRoster: ClickyRoster
    @ObservedObject var skillLibrary: ClickySkillLibrary
    let onFinish: (ClickySkill?) -> Void

    @State private var skillDisplayName = ""
    @State private var skillDescription = ""
    @State private var skillInstructions = ""
    @State private var isEnabledForAllAgents = true
    @State private var problemText: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("New skill")
                .dottieTextStyle(.headline)
                .foregroundColor(DS.Colors.textPrimary)
            Text("Dots see each skill\u{2019}s name and when to use it, and read the steps only when a task calls for them.")
                .dottieTextStyle(.caption)
                .foregroundColor(DS.Colors.textTertiary)
                .fixedSize(horizontal: false, vertical: true)
            labeledField("Name") {
                TextField("Weekly team update", text: $skillDisplayName).textFieldStyle(.roundedBorder)
            }
            labeledField("When to use it") {
                TextField("When I ask for the weekly team update", text: $skillDescription).textFieldStyle(.roundedBorder)
            }
            labeledField("Steps in plain words") {
                TextEditor(text: $skillInstructions)
                    .font(.system(size: 13))
                    .scrollContentBackground(.hidden)
                    .padding(6)
                    .frame(height: 180)
                    .background(DS.Colors.background)
                    .overlay(RoundedRectangle(cornerRadius: DSRadius.small, style: .continuous).stroke(DS.Colors.borderStrong, lineWidth: 1))
            }
            Toggle("Give it to every Dot", isOn: $isEnabledForAllAgents)
                .toggleStyle(.checkbox)
                .dottieTextStyle(.body)
                .pointerCursor()
            if let problemText {
                Text(problemText)
                    .dottieTextStyle(.caption)
                    .foregroundColor(DS.Colors.warningText)
            }
            HStack(spacing: 8) {
                Spacer()
                DottieKitButton(title: "Cancel") { onFinish(nil) }
                    .keyboardShortcut(.cancelAction)
                DottieKitButton(title: "Save skill", kind: .primary) { saveSkill() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(!canSave)
            }
        }
        .padding(.horizontal, 24)
        .padding(.top, 22)
        .padding(.bottom, 20)
        .frame(width: 520, alignment: .leading)
        .background(DS.Colors.background)
    }

    private var canSave: Bool {
        !ClickySkillLibrary.skillName(from: skillDisplayName).isEmpty
            && !skillDescription.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !skillInstructions.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private func labeledField<Field: View>(_ title: String, @ViewBuilder field: () -> Field) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .dottieTextStyle(.captionEmphasised)
                .foregroundColor(DS.Colors.textSecondary)
            field()
        }
    }

    private func saveSkill() {
        do {
            let createdSkill = try skillLibrary.createSkill(displayName: skillDisplayName, description: skillDescription,
                                                            instructions: skillInstructions)
            if isEnabledForAllAgents { clickyRoster.enableSkillForAllAgents(createdSkill.name) }
            ClickyAnalytics.trackSkillChanged(action: "created")
            onFinish(createdSkill)
        } catch {
            problemText = error.localizedDescription
        }
    }
}

// MARK: - Let Dottie write one

struct HomeLetDottieWriteSkillSheet: View {
    let onFinish: (String?) -> Void
    @State private var skillDescription: String

    init(startingText: String, onFinish: @escaping (String?) -> Void) {
        self.onFinish = onFinish
        self._skillDescription = State(initialValue: startingText)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Let Dottie write a skill")
                .dottieTextStyle(.headline)
                .foregroundColor(DS.Colors.textPrimary)
            Text("Say what the skill should do. A Dot writes it into your skills, and it shows up under Made by me.")
                .dottieTextStyle(.body)
                .foregroundColor(DS.Colors.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            TextEditor(text: $skillDescription)
                .font(.system(size: 13))
                .scrollContentBackground(.hidden)
                .padding(6)
                .frame(height: 96)
                .background(DS.Colors.background)
                .overlay(RoundedRectangle(cornerRadius: DSRadius.small, style: .continuous).stroke(DS.Colors.borderStrong, lineWidth: 1))
            HStack(spacing: 8) {
                Spacer()
                DottieKitButton(title: "Cancel") { onFinish(nil) }
                    .keyboardShortcut(.cancelAction)
                DottieKitButton(title: "Write it", systemImageName: "sparkles", kind: .primary) { onFinish(skillDescription) }
                    .disabled(skillDescription.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(24)
        .frame(width: 480, alignment: .leading)
        .background(DS.Colors.background)
    }
}
