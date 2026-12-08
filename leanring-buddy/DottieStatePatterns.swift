//
//  DottieStatePatterns.swift
//  leanring-buddy
//
//  The revamp's shared state patterns (design step 8, 98-states-assets.js):
//  the same look wherever a page is empty, loading, running long, broken,
//  offline, missing a permission, at a plan limit, locked behind Premium,
//  waiting for the Mac to unlock, or needing an update. Each page fills in
//  its own words; the shapes, spacing and colours live here once.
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

/// Loading in Home: grey placeholder lines, never a spinner (the notch
/// shows thinking dots, and a checklist step its own spinner).
struct DottieLoadingPlaceholder: View {
    var lineWidths: [CGFloat] = [300, 240, 270]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(Array(lineWidths.enumerated()), id: \.offset) { _, lineWidth in
                RoundedRectangle(cornerRadius: 4, style: .continuous)
                    .fill(DS.Colors.surface3)
                    .frame(width: lineWidth, height: 10)
            }
        }
        .accessibilityLabel("Loading")
    }
}

/// Long-running: what's going on with its step and time, a bar and Stop.
struct DottieLongRunningProgress: View {
    let title: String
    /// 0 to 1, or nil when how far along isn't known.
    let fractionDone: Double?
    var onStop: (() -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .dottieTextStyle(.bodyEmphasised)
                .foregroundColor(DS.Colors.textPrimary)
            if let fractionDone {
                GeometryReader { geometryProxy in
                    ZStack(alignment: .leading) {
                        Capsule().fill(DS.Colors.surface3)
                        Capsule()
                            .fill(DS.Colors.accent)
                            .frame(width: geometryProxy.size.width * CGFloat(min(max(fractionDone, 0), 1)))
                    }
                }
                .frame(height: 6)
            }
            if let onStop {
                DottieKitButton(title: "Stop", systemImageName: "stop.fill", kind: .secondary, action: onStop)
            }
        }
    }
}

/// Error: what didn't work, where things stand, and Retry.
struct DottieErrorState: View {
    let title: String
    let detail: String
    var retryTitle = "Retry"
    var onRetry: (() -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 14))
                    .foregroundColor(DS.Colors.destructiveText)
                Text(title)
                    .dottieTextStyle(.bodyEmphasised)
                    .foregroundColor(DS.Colors.textPrimary)
            }
            Text(detail)
                .dottieTextStyle(.body)
                .foregroundColor(DS.Colors.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            if let onRetry {
                DottieKitButton(title: retryTitle, systemImageName: "arrow.clockwise", kind: .primary, action: onRetry)
            }
        }
    }
}

/// Offline in Home: the same line the menu bar panel shows.
struct DottieOfflineBanner: View {
    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "wifi.slash")
                .font(.system(size: 13))
                .foregroundColor(DS.Colors.textSecondary)
            Text(MenuBarPanelPlan.offlineBannerText)
                .dottieTextStyle(.body)
                .foregroundColor(DS.Colors.textSecondary)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(RoundedRectangle(cornerRadius: DSRadius.medium, style: .continuous).fill(DS.Colors.surface1))
    }
}

/// A macOS permission that's off: which one, what Dottie can't do, and
/// the way to System Settings.
struct DottiePermissionMissingState: View {
    let title: String
    let explanation: String
    let onOpenSettings: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: "lock.fill")
                    .font(.system(size: 14))
                    .foregroundColor(DS.Colors.warningText)
                Text(title)
                    .dottieTextStyle(.bodyEmphasised)
                    .foregroundColor(DS.Colors.textPrimary)
            }
            Text(explanation)
                .dottieTextStyle(.caption)
                .foregroundColor(DS.Colors.textTertiary)
                .fixedSize(horizontal: false, vertical: true)
            DottieKitButton(title: "Open System Settings", kind: .secondary, action: onOpenSettings)
        }
    }
}

/// A plan limit hit: what ran out, when it comes back, Upgrade or Not now.
struct DottieLimitReachedState: View {
    let title: String
    let resetText: String
    var onUpgrade: (() -> Void)?
    var onNotNow: (() -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .dottieTextStyle(.bodyEmphasised)
                .foregroundColor(DS.Colors.textPrimary)
            Text(resetText)
                .dottieTextStyle(.body)
                .foregroundColor(DS.Colors.textSecondary)
            HStack(spacing: 8) {
                if let onUpgrade {
                    DottieKitButton(title: "Upgrade", kind: .primary, action: onUpgrade)
                }
                if let onNotNow {
                    DottieKitButton(title: "Not now", kind: .plain, action: onNotNow)
                }
            }
        }
    }
}

/// A Premium feature for a Free user: a faded preview, a lock and Upgrade.
struct DottieLockedState: View {
    let featureLine: String
    let onUpgrade: () -> Void

    var body: some View {
        VStack(spacing: 10) {
            DottieLoadingPlaceholder(lineWidths: [320, 280])
                .opacity(0.5)
            Image(systemName: "lock.fill")
                .font(.system(size: 22))
                .foregroundColor(DS.Colors.accentText)
            Text(featureLine)
                .dottieTextStyle(.bodyEmphasised)
                .foregroundColor(DS.Colors.textPrimary)
            DottieKitButton(title: "Upgrade to Premium", kind: .primary, action: onUpgrade)
        }
        .frame(maxWidth: .infinity)
    }
}

/// The Mac locked during a job: what's paused and that it carries on.
struct DottieScreenLockedState: View {
    let pausedJobLine: String

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Image(systemName: "lock.fill")
                    .font(.system(size: 14))
                    .foregroundColor(DS.Colors.textSecondary)
                Text("Waiting for you to unlock")
                    .dottieTextStyle(.bodyEmphasised)
                    .foregroundColor(DS.Colors.textPrimary)
            }
            Text(pausedJobLine)
                .dottieTextStyle(.caption)
                .foregroundColor(DS.Colors.textTertiary)
                .fixedSize(horizontal: false, vertical: true)
        }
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
