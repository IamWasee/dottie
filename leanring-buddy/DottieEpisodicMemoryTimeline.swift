//
//  DottieEpisodicMemoryTimeline.swift
//  leanring-buddy
//
//  Home → Brain's Timeline of episodes by day (click one to see it all,
//  forget one), and What Dottie sees: the "Remember what's on my screen",
//  app memory and routines switches, with the apps Dottie never looks at
//  (94-more-home.js: brainTimelinePage, brainToolsPage).
//

import AppKit
import SwiftUI

struct DottieEpisodeTimeline: View {
    @ObservedObject var memory: DottieEpisodicMemory
    /// Only moments whose words contain this (the Brain page's search).
    var searchText: String = ""
    @State private var expandedEpisodeID: UUID?
    @State private var shownEpisodeCount = 60

    private struct Day: Identifiable {
        let id: Date
        let title: String
        let episodes: [DottieEpisode]
    }

    /// Each day a grouped list (brainTimelinePage): the moment, when, how
    /// and where, a chevron; the open one says what happened, how it
    /// ended, and Forget this.
    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            if memory.episodes.isEmpty {
                DottieEmptyState(
                    message: "Nothing yet",
                    detail: "After you talk with Dottie, or a Dot or screen job finishes, what happened shows up here."
                )
            }
            if memory.isSaving {
                Text("Saving the last conversation\u{2026}")
                    .dottieTextStyle(.caption)
                    .foregroundColor(DS.Colors.textTertiary)
            }
            ForEach(days) { day in
                HomeMoreGroup(title: day.title) {
                    ForEach(Array(day.episodes.enumerated()), id: \.element.id) { episodeIndex, episode in
                        if episodeIndex > 0 { HomeMoreRowDivider() }
                        row(for: episode)
                    }
                }
            }
            if filteredEpisodes.count > shownEpisodeCount {
                DottieKitButton(title: "Show older", kind: .secondary) { shownEpisodeCount += 60 }
            }
        }
    }

    private var filteredEpisodes: [DottieEpisode] {
        let trimmedSearch = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !trimmedSearch.isEmpty else { return memory.episodes }
        return memory.episodes.filter { episode in
            [episode.title, episode.summary, episode.appName ?? "", episode.whereText].contains { $0.lowercased().contains(trimmedSearch) }
        }
    }

    private var days: [Day] {
        let calendar = Calendar.current
        let shownEpisodes = filteredEpisodes.suffix(shownEpisodeCount).reversed()
        var days: [Day] = []
        var currentDay: Date?
        var currentEpisodes: [DottieEpisode] = []
        for episode in shownEpisodes {
            let day = calendar.startOfDay(for: episode.startedAt)
            if day != currentDay {
                if let currentDay { days.append(Day(id: currentDay, title: Self.dayTitle(currentDay), episodes: currentEpisodes)) }
                currentDay = day
                currentEpisodes = []
            }
            currentEpisodes.append(episode)
        }
        if let currentDay { days.append(Day(id: currentDay, title: Self.dayTitle(currentDay), episodes: currentEpisodes)) }
        return days
    }

    private static func dayTitle(_ day: Date) -> String {
        HomeMorePagesPlan.timelineDayHeading(for: day, now: Date())
    }

    private func row(for episode: DottieEpisode) -> some View {
        let isExpanded = expandedEpisodeID == episode.id
        let timeText = episode.startedAt.formatted(date: .omitted, time: .shortened)
        let metaText = "\(timeText) · \(episode.source.label)\(episode.appName.map { " · \($0)" } ?? "")"
        return VStack(alignment: .leading, spacing: 0) {
            Button {
                withAnimation(.easeOut(duration: 0.15)) {
                    expandedEpisodeID = isExpanded ? nil : episode.id
                }
            } label: {
                HomeMoreRow(
                    title: episode.title,
                    subtitle: metaText,
                    leading: { DottieEpisodeIcon(episode: episode, thumbnailURL: memory.thumbnailURL(for: episode)) },
                    trailing: {
                        Image(systemName: isExpanded ? "chevron.down" : "chevron.right")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundColor(DS.Colors.textTertiary)
                    }
                )
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .pointerCursor()

            if isExpanded {
                VStack(alignment: .leading, spacing: 6) {
                    if !episode.summary.isEmpty {
                        detailText(episode.summary)
                    }
                    if !episode.whereText.isEmpty {
                        labeledLine("Where", episode.whereText)
                    }
                    if !episode.people.isEmpty {
                        labeledLine("Involved", episode.people.joined(separator: ", "))
                    }
                    if !episode.tags.isEmpty {
                        labeledLine("Tags", episode.tags.joined(separator: ", "))
                    }
                    HStack(spacing: 8) {
                        if let outcome = episode.outcome, !outcome.isEmpty {
                            DottieBadge(title: outcome, tone: .success)
                        }
                        if let url = episode.url, url.hasPrefix("http"), let link = URL(string: url) {
                            DottieKitButton(title: "Open page", kind: .secondary) { NSWorkspace.shared.open(link) }
                        }
                        DottieKitButton(title: "Forget this", kind: .destructive) {
                            expandedEpisodeID = nil
                            memory.delete([episode.id])
                        }
                    }
                }
                .padding(.leading, 52)
                .padding(.trailing, 12)
                .padding(.bottom, 12)
            }
        }
        .contextMenu {
            Button("Copy") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString("\(episode.title)\n\(episode.summary)", forType: .string)
            }
            Button("Delete", role: .destructive) { memory.delete([episode.id]) }
        }
    }

    private func detailText(_ text: String) -> some View {
        Text(text)
            .dottieTextStyle(.body)
            .foregroundColor(DS.Colors.textSecondary)
            .textSelection(.enabled)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func labeledLine(_ label: String, _ value: String) -> some View {
        (Text("\(label): ").foregroundColor(DS.Colors.textTertiary) + Text(value).foregroundColor(DS.Colors.textSecondary))
            .font(.system(size: 11))
            .textSelection(.enabled)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// The episode's picture, else its app's icon, else a symbol for where it
/// came from.
private struct DottieEpisodeIcon: View {
    let episode: DottieEpisode
    let thumbnailURL: URL?

    var body: some View {
        Group {
            if let image = DottieEpisodeIconCache.image(for: episode, thumbnailURL: thumbnailURL) {
                Image(nsImage: image)
                    .resizable()
                    .aspectRatio(contentMode: thumbnailURL == nil ? .fit : .fill)
            } else {
                Image(systemName: episode.source.symbolName)
                    .font(.system(size: 12))
                    .foregroundColor(DS.Colors.textTertiary)
            }
        }
        .frame(width: 28, height: 28)
        .clipShape(RoundedRectangle(cornerRadius: DS.CornerRadius.small, style: .continuous))
    }
}

@MainActor
private enum DottieEpisodeIconCache {
    private static var images: [String: NSImage] = [:]

    static func image(for episode: DottieEpisode, thumbnailURL: URL?) -> NSImage? {
        if let thumbnailURL {
            let key = thumbnailURL.path
            if let cached = images[key] { return cached }
            guard let image = NSImage(contentsOf: thumbnailURL) else { return nil }
            images[key] = image
            return image
        }
        guard let bundleIdentifier = episode.bundleIdentifier else { return nil }
        if let cached = images[bundleIdentifier] { return cached }
        guard let applicationURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleIdentifier) else { return nil }
        let icon = NSWorkspace.shared.icon(forFile: applicationURL.path)
        images[bundleIdentifier] = icon
        return icon
    }
}

/// What Dottie sees (brainToolsPage): the three switches as rows, then
/// the apps she never looks at as chips.
struct DottieScreenMemorySettings: View {
    @ObservedObject var brain: DottieBrain
    @ObservedObject var screenMemory: DottieScreenMemory
    @ObservedObject var habits: DottieHabits
    @AppStorage(DottieAppMemory.enabledDefaultsKey) private var isAppMemorySwitchedOn = true

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HomeMoreGroup(title: "What Dottie sees") {
                HomeMoreRow(
                    title: "Remember what\u{2019}s on my screen",
                    subtitle: "Every few minutes, the app, window and a little of its text, read on this Mac. No screenshots kept. A small green light shows in the notch while it\u{2019}s on.",
                    trailing: {
                        DottieToggle(
                            isOn: Binding(get: { screenMemory.isEnabled }, set: { brain.setScreenJournalEnabled($0) }),
                            accessibilityTitle: "Remember what's on my screen"
                        )
                    }
                )
                HomeMoreRowDivider()
                HomeMoreRow(
                    title: "Learn my apps as I use them",
                    subtitle: screenMemory.isEnabled
                        ? "A memory of each app\u{2019}s pages and buttons, so screen jobs find things faster. Never what you type."
                        : "Needs \u{201C}Remember what\u{2019}s on my screen\u{201D} on too.",
                    trailing: {
                        DottieToggle(isOn: $isAppMemorySwitchedOn, accessibilityTitle: "Learn my apps as I use them")
                            .disabled(!screenMemory.isEnabled)
                            .opacity(screenMemory.isEnabled ? 1 : 0.5)
                    }
                )
                HomeMoreRowDivider()
                HomeMoreRow(
                    title: "Notice my routines",
                    subtitle: "App names only. After about a week she spots what you do at the same time most days.",
                    trailing: {
                        DottieToggle(isOn: $habits.isNoticingEnabled, accessibilityTitle: "Notice my routines")
                    }
                )
            }

            VStack(alignment: .leading, spacing: 8) {
                Text("Never look at")
                    .dottieTextStyle(.bodyEmphasised)
                    .foregroundColor(DS.Colors.textPrimary)
                FlowingAppList(apps: screenMemory.excludedApps, addableAppNames: addableAppNames, onAdd: { appName in
                    screenMemory.addExcludedApp(appName)
                }, onRemove: { appName in
                    screenMemory.removeExcludedApp(appName)
                })
            }
        }
    }

    /// Open apps not on the list yet.
    private var addableAppNames: [String] {
        let names = NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular && $0.bundleIdentifier != Bundle.main.bundleIdentifier }
            .compactMap(\.localizedName)
            .filter { name in !screenMemory.excludedApps.contains { $0.caseInsensitiveCompare(name) == .orderedSame } }
        return Array(Set(names)).sorted()
    }
}

/// App names as chips with a remove mark, wrapping onto new lines, then
/// "Add app" (a menu of the open apps).
private struct FlowingAppList: View {
    let apps: [String]
    let addableAppNames: [String]
    let onAdd: (String) -> Void
    let onRemove: (String) -> Void

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 120), spacing: 6, alignment: .leading)], alignment: .leading, spacing: 6) {
            ForEach(apps, id: \.self) { appName in
                DottieChip(title: appName, systemImageName: "xmark", isSelected: false) {
                    onRemove(appName)
                }
                .help("Let Dottie look at \(appName)")
            }
            Menu {
                ForEach(addableAppNames, id: \.self) { appName in
                    Button(appName) { onAdd(appName) }
                }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "plus")
                        .font(.system(size: 11, weight: .medium))
                    Text("Add app")
                        .dottieTextStyle(.captionEmphasised)
                }
                .foregroundColor(DS.Colors.accentText)
                .padding(.horizontal, 10)
                .frame(height: 26)
                .background(Capsule().fill(DS.Colors.accentSubtle))
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .pointerCursor()
        }
        if apps.isEmpty {
            Text("No apps. Dottie may look at any app except password boxes and private windows.")
                .dottieTextStyle(.caption)
                .foregroundColor(DS.Colors.textTertiary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
