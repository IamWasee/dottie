//
//  DottieStatePatterns.swift
//  leanring-buddy
//
//  The revamp's shared state patterns (design step 8, 98-states-assets.js):
//  the same look wherever a page is empty or Dottie needs an update. The
//  design's other states (loading, broken, offline, at a limit, locked…)
//  were never shown anywhere, so they were taken out; draw them from the
//  design file when a page needs one.
//

import SwiftUI

/// Empty: Dottie's eyes, one line on what to do, a button and asks to try.
struct DottieEmptyState: View {
    let message: String
    var detail: String?
    var actionTitle: String?
    var actionSystemImageName: String?
    var action: (() -> Void)?
    var suggestions: [String] = []
    var onSuggestion: ((String) -> Void)?

    var body: some View {
        VStack(spacing: 10) {
            DottieEyesBadge(size: 40, cornerRadius: 12)
            Text(message)
                .dottieTextStyle(.headline)
                .foregroundColor(DS.Colors.textPrimary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 360)
                .fixedSize(horizontal: false, vertical: true)
            if let detail {
                Text(detail)
                    .dottieTextStyle(.body)
                    .foregroundColor(DS.Colors.textSecondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 360)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let actionTitle, let action {
                DottieKitButton(title: actionTitle, systemImageName: actionSystemImageName, kind: .primary, action: action)
                    .padding(.top, 2)
            }
            if !suggestions.isEmpty {
                HStack(spacing: 6) {
                    ForEach(suggestions, id: \.self) { suggestion in
                        DottieChip(title: suggestion, isSelected: false) { onSuggestion?(suggestion) }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity)
    }
}

/// An old version once a minimum version is set: Update Dottie.
struct DottieUpdateRequiredState: View {
    let onUpdate: () -> Void

    var body: some View {
        VStack(spacing: 10) {
            DottieEyesBadge(size: 40, cornerRadius: 12)
            Text("Update Dottie to keep going")
                .dottieTextStyle(.bodyEmphasised)
                .foregroundColor(DS.Colors.textPrimary)
            Text("This version no longer works. It takes about a minute.")
                .dottieTextStyle(.caption)
                .foregroundColor(DS.Colors.textSecondary)
            DottieKitButton(title: "Update Dottie", systemImageName: "arrow.down.circle", kind: .primary, action: onUpdate)
        }
        .frame(maxWidth: .infinity)
    }
}
