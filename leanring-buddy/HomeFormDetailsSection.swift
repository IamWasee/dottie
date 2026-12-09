//
//  HomeFormDetailsSection.swift
//  leanring-buddy
//
//  Home → Profile → Form details: what Dottie fills into forms without
//  asking (DottieFormDetails), each one editable and deletable, plus the
//  switch that turns remembering them off.
//

import SwiftUI

struct HomeFormDetailsSection: View {
    @ObservedObject private var formDetails = DottieFormDetails.shared
    /// The field being edited and its text, while its box is open.
    @State private var editingField: String?
    @State private var editingValueText = ""
    @State private var newFieldNameText = ""
    @State private var newValueText = ""
    @State private var lastRefusalMessage: String?

    /// The Profile page's "Form details" group (profilePage): the remember
    /// switch, one row per detail with its value and Edit or forget, then
    /// a row to add one.
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HomeMoreGroup(title: "Form details", subtitle: "Filled in for you on forms, only on this Mac. Passwords, card, bank and ID numbers are never saved.") {
                HomeMoreRow(title: "Remember my details for forms", trailing: {
                    DottieToggle(isOn: $formDetails.isRememberingEnabled, accessibilityTitle: "Remember my details for forms")
                })
                if formDetails.isRememberingEnabled {
                    ForEach(formDetails.details) { detail in
                        HomeMoreRowDivider()
                        detailRow(detail)
                    }
                    HomeMoreRowDivider()
                    addDetailRow
                }
            }
            if let lastRefusalMessage {
                Text(lastRefusalMessage)
                    .dottieTextStyle(.caption)
                    .foregroundColor(DS.Colors.warningText)
            }
            if formDetails.isRememberingEnabled && !formDetails.details.isEmpty {
                DottieKitButton(title: "Forget all form details", kind: .plain) {
                    formDetails.forgetAll()
                }
            }
        }
    }

    @ViewBuilder
    private func detailRow(_ detail: DottieFormDetails.Detail) -> some View {
        if editingField == detail.field {
            HStack(spacing: 8) {
                Text(detail.readableFieldName)
                    .dottieTextStyle(.bodyEmphasised)
                    .foregroundColor(DS.Colors.textPrimary)
                    .frame(width: 120, alignment: .leading)
                TextField("Value", text: $editingValueText, onCommit: { saveEditedValue(forField: detail.field) })
                    .textFieldStyle(HomeMoreFieldStyle())
                DottieKitButton(title: "Save", kind: .primary) { saveEditedValue(forField: detail.field) }
                DottieKitButton(title: "Cancel", kind: .secondary) { editingField = nil }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
        } else {
            HomeMoreRow(title: detail.readableFieldName, trailing: {
                Text(detail.value)
                    .dottieTextStyle(.body)
                    .foregroundColor(DS.Colors.textSecondary)
                    .lineLimit(1)
                    .textSelection(.enabled)
                Menu {
                    Button("Edit") {
                        editingField = detail.field
                        editingValueText = detail.value
                        lastRefusalMessage = nil
                    }
                    Button("Forget", role: .destructive) { formDetails.forget(field: detail.field) }
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundColor(DS.Colors.textSecondary)
                        .frame(width: 28, height: 28)
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .help("Edit or forget")
                .pointerCursor()
            })
        }
    }

    private var addDetailRow: some View {
        HStack(spacing: 8) {
            TextField("Field, like email", text: $newFieldNameText)
                .textFieldStyle(HomeMoreFieldStyle())
                .frame(width: 150)
            TextField("Value", text: $newValueText, onCommit: addNewDetail)
                .textFieldStyle(HomeMoreFieldStyle())
            DottieKitButton(title: "Add", kind: .secondary, action: addNewDetail)
                .disabled(newFieldNameText.trimmingCharacters(in: .whitespaces).isEmpty || newValueText.trimmingCharacters(in: .whitespaces).isEmpty)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }

    private func saveEditedValue(forField field: String) {
        // Saving an emptied box means forget that detail.
        if editingValueText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            formDetails.forget(field: field)
            lastRefusalMessage = nil
            editingField = nil
            return
        }
        let saveResult = formDetails.save(field: field, value: editingValueText)
        lastRefusalMessage = Self.refusalMessage(for: saveResult)
        if saveResult == .saved {
            editingField = nil
        }
    }

    private func addNewDetail() {
        let saveResult = formDetails.save(field: newFieldNameText, value: newValueText)
        lastRefusalMessage = Self.refusalMessage(for: saveResult)
        if saveResult == .saved {
            newFieldNameText = ""
            newValueText = ""
        }
    }

    private static func refusalMessage(for saveResult: DottieFormDetails.SaveResult) -> String? {
        switch saveResult {
        case .saved, .rememberingOff:
            return nil
        case .refusedSensitive:
            return "Not saved: that looks like a password, card, bank or ID number, which Dottie never keeps."
        case .refusedEmpty:
            return "Not saved: type a field name and a value."
        }
    }
}
