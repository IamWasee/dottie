//
//  HomeAppsSheKnowsView.swift
//  leanring-buddy
//
//  Home → Apps she knows in the revamp's design (design step 3,
//  90-apps-she-knows.js): every app and site Dottie learned about in a
//  list on the left, and on the right what she knows about the one picked:
//  how it works, the tasks she can do there with their steps and the
//  problems she fixed, the user's notes with a box to teach her more, and
//  Forget. "Watch me teach" and "Teach a task" start watch me. The memory
//  trial and teaching an app she hasn't seen stay in Home → Admin.
//

import AppKit
import SwiftUI

struct HomeAppsSheKnowsView: View {
    @ObservedObject var companionManager: CompanionManager
    @ObservedObject private var appTasks = DottieAppTasks.shared
    @ObservedObject private var appNotes = DottieAppNotes.shared
    @ObservedObject private var watchAndLearn = DottieWatchAndLearn.shared
    /// App memory's places, read from disk when the page shows.
    @State private var memoryPlaces: [DottieAppNotesPlan.MemoryPlace] = []
    @State private var selectedPlaceKey: String?
    @State private var searchText = ""
    @State private var openTaskIDs = Set<UUID>()
    @State private var draftNotesByPlace: [String: String] = [:]
    @State private var placeToForget: DottieKnownPlace?
    @FocusState private var isNotesEditorFocused: Bool

    private var knownPlaces: [DottieKnownPlace] {
        HomeConversationSectionsPlan.placesInListOrder(
            DottieAppNotesPlan.knownPlaces(tasks: appTasks.tasks, howTos: watchAndLearn.howTos, memoryPlaces: memoryPlaces,
                                           notes: appNotes.notes, cardPlaceKeys: appTasks.cardPlaceKeys)
        )
    }

    private var selectedPlace: DottieKnownPlace? {
        let places = knownPlaces
        return places.first { $0.placeKey == selectedPlaceKey } ?? places.first
    }

    var body: some View {
        VStack(spacing: 0) {
            HomePageHeader(title: "Apps she knows") {
                DottieKitButton(title: "Watch me teach", systemImageName: "record.circle", kind: .primary) {
                    startWatching(openingPlace: nil)
                }
            }
            if knownPlaces.isEmpty {
                emptyState
            } else {
                HStack(spacing: 0) {
                    placeList
                        .frame(width: 280)
                    Rectangle().fill(DS.Colors.borderSubtle).frame(width: 1)
                    if let selectedPlace {
                        placeDetails(selectedPlace)
                            .id(selectedPlace.placeKey)
                    }
                }
            }
        }
        .onAppear { memoryPlaces = DottieAppMemory.shared.knownPlacesForAdmin() }
        .confirmationDialog(
            "Forget everything Dottie learned about \(placeToForget?.appName ?? "this")?",
            isPresented: Binding(get: { placeToForget != nil }, set: { if !$0 { placeToForget = nil } }),
            titleVisibility: .visible
        ) {
            Button("Forget", role: .destructive) {
                if let placeToForget { forget(placeToForget) }
                placeToForget = nil
            }
            Button("Cancel", role: .cancel) { placeToForget = nil }
        } message: {
            Text("Its remembered pages, tasks, how it works, watched how-tos and your notes are removed. Dottie learns it again only if she uses it or you teach her.")
        }
    }

    // MARK: Empty page

    private var emptyState: some View {
        VStack(spacing: 12) {
            Spacer()
            DottieEyesBadge(size: 64, cornerRadius: 18)
            Text("Show me how you do something")
                .dottieTextStyle(.title3)
                .foregroundColor(DS.Colors.textPrimary)
            Text("Do a task once while I watch, and I\u{2019}ll remember how it works in that app. You can correct me any time.")
                .dottieTextStyle(.body)
                .foregroundColor(DS.Colors.textSecondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 380)
            DottieKitButton(title: "Watch me", systemImageName: "record.circle", kind: .primary) {
                startWatching(openingPlace: nil)
            }
            .padding(.top, 6)
            Spacer()
            Spacer()
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 40)
    }

    // MARK: List

    private var placeList: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 11))
                    .foregroundColor(DS.Colors.textTertiary)
                TextField("Search apps and sites", text: $searchText)
                    .textFieldStyle(.plain)
                    .dottieTextStyle(.body)
            }
            .padding(.horizontal, 8)
            .frame(height: 28)
            .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(DS.Colors.surface1))
            .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).stroke(DS.Colors.borderSubtle, lineWidth: 1))
            .padding(.horizontal, 16)
            .padding(.top, 14)

            ScrollView {
                VStack(spacing: 2) {
                    let matchingPlaces = HomeConversationSectionsPlan.places(knownPlaces, matching: searchText)
                    if matchingPlaces.isEmpty {
                        Text("No apps or sites match")
                            .dottieTextStyle(.caption)
                            .foregroundColor(DS.Colors.textTertiary)
                            .padding(.top, 12)
                    }
                    ForEach(Array(matchingPlaces.enumerated()), id: \.element.id) { order, place in
                        HomeKnownPlaceRow(
                            place: place,
                            isSelected: place.placeKey == selectedPlace?.placeKey
                        ) {
                            selectedPlaceKey = place.placeKey
                        }
                        .dottieAppear(order: order)
                    }
                }
                .padding(.horizontal, 8)
                .padding(.bottom, 12)
            }
        }
    }

    // MARK: One app or site

    private func placeDetails(_ place: DottieKnownPlace) -> some View {
        let isWebsite = HomeKnownPlaceTile.installedAppURL(forPlaceKey: place.placeKey) == nil
        return ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack(spacing: 14) {
                    HomeKnownPlaceTile(place: place, size: 52)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(place.appName)
                            .dottieTextStyle(.title3)
                            .foregroundColor(DS.Colors.textPrimary)
                        Text(placeSubtitle(place, isWebsite: isWebsite))
                            .dottieTextStyle(.caption)
                            .foregroundColor(DS.Colors.textTertiary)
                    }
                    Spacer(minLength: 8)
                    DottieKitButton(title: "Teach a task", systemImageName: "record.circle") {
                        startWatching(openingPlace: place)
                    }
                }

                howItWorksCard(place)

                let placeTasks = tasks(at: place)
                if !placeTasks.isEmpty {
                    sectionHeading("Tasks she knows")
                    VStack(spacing: 0) {
                        ForEach(placeTasks) { task in
                            if task.id != placeTasks.first?.id { DottieDivider() }
                            taskRow(task)
                        }
                    }
                    .clipShape(RoundedRectangle(cornerRadius: DSRadius.large, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: DSRadius.large, style: .continuous).stroke(DS.Colors.borderSubtle, lineWidth: 1))
                }

                let placeHowTos = watchAndLearn.howTos.filter { ($0.places ?? []).contains(place.placeKey) }
                if !placeHowTos.isEmpty {
                    sectionHeading("What she watched")
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(placeHowTos) { howTo in
                            HStack(alignment: .firstTextBaseline, spacing: 8) {
                                Image(systemName: howTo.isTour ? "map" : "record.circle")
                                    .font(.system(size: 11))
                                    .foregroundColor(DS.Colors.textTertiary)
                                Text("\(howTo.name). \(howTo.summary)")
                                    .dottieTextStyle(.body)
                                    .foregroundColor(DS.Colors.textSecondary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                }

                notesSection(place)

                DottieKitButton(title: "Forget this app", systemImageName: "trash", kind: .destructive) {
                    placeToForget = place
                }
                .padding(.top, 4)
            }
            .padding(.horizontal, 28)
            .padding(.top, 22)
            .padding(.bottom, 24)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func placeSubtitle(_ place: DottieKnownPlace, isWebsite: Bool) -> String {
        var parts = [isWebsite ? "Website" : "Mac app"]
        if place.appName.caseInsensitiveCompare(place.placeKey) != .orderedSame { parts.append(place.placeKey) }
        if let lastSeen = place.lastSeen {
            parts.append("last used " + HomeConversationSectionsPlan.lastUsedText(lastSeen, now: Date()).lowercased())
        }
        return parts.joined(separator: " \u{00B7} ")
    }

    @ViewBuilder
    private func howItWorksCard(_ place: DottieKnownPlace) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Text("How \(place.appName) works")
                    .dottieTextStyle(.bodyEmphasised)
                    .foregroundColor(DS.Colors.textPrimary)
                Spacer(minLength: 8)
                DottieKitButton(title: "Edit", kind: .plain) {
                    isNotesEditorFocused = true
                }
                .help("Add a note below; Dottie rewrites this from your notes")
            }
            if let card = appTasks.card(forPlace: place.placeKey) {
                Text(card.text)
                    .dottieTextStyle(.body)
                    .foregroundColor(DS.Colors.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
                Text("Written by Dottie from what she\u{2019}s seen \u{00B7} updated "
                     + HomeConversationSectionsPlan.lastUsedText(card.madeAt, now: Date()).lowercased())
                    .dottieTextStyle(.caption)
                    .foregroundColor(DS.Colors.textTertiary)
            } else {
                Text("Dottie writes this after a few jobs here, after watching you, or from your notes below.")
                    .dottieTextStyle(.body)
                    .foregroundColor(DS.Colors.textTertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: DSRadius.large, style: .continuous).fill(DS.Colors.surface1))
        .overlay(RoundedRectangle(cornerRadius: DSRadius.large, style: .continuous).stroke(DS.Colors.borderSubtle, lineWidth: 1))
    }

    private func tasks(at place: DottieKnownPlace) -> [DottieAppTask] {
        appTasks.tasks
            .filter { ($0.places.isEmpty ? [$0.appName.lowercased()] : $0.places).contains(place.placeKey) }
            .sorted { $0.timesRun == $1.timesRun ? $0.lastUsed > $1.lastUsed : $0.timesRun > $1.timesRun }
    }

    /// Steps shown when a task is opened; the rest are counted.
    private static let shownStepCount = 4

    private func taskRow(_ task: DottieAppTask) -> some View {
        let isOpen = openTaskIDs.contains(task.id)
        return VStack(alignment: .leading, spacing: 8) {
            Button {
                if isOpen { openTaskIDs.remove(task.id) } else { openTaskIDs.insert(task.id) }
            } label: {
                HStack(spacing: 8) {
                    Text(task.name)
                        .dottieTextStyle(.bodyEmphasised)
                        .foregroundColor(DS.Colors.textPrimary)
                        .lineLimit(1)
                    Spacer(minLength: 8)
                    Text(HomeConversationSectionsPlan.taskMetaLine(stepCount: task.steps.count, timesRun: task.timesRun,
                                                                   timesSucceeded: task.timesSucceeded))
                        .dottieTextStyle(.caption)
                        .foregroundColor(DS.Colors.textTertiary)
                    Image(systemName: isOpen ? "chevron.down" : "chevron.right")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundColor(DS.Colors.textTertiary)
                        .frame(width: 14)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(DottiePressableStyle())
            .pointerCursor()

            if isOpen {
                if !task.purpose.isEmpty {
                    Text(task.purpose)
                        .dottieTextStyle(.caption)
                        .foregroundColor(DS.Colors.textTertiary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                ForEach(Array(task.steps.prefix(Self.shownStepCount).enumerated()), id: \.offset) { stepIndex, step in
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text("\(stepIndex + 1)")
                            .dottieTextStyle(.caption)
                            .foregroundColor(DS.Colors.textTertiary)
                            .frame(width: 14, alignment: .leading)
                        Text(DottieAppTaskPlan.stepLine(step))
                            .dottieTextStyle(.body)
                            .foregroundColor(DS.Colors.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                if task.steps.count > Self.shownStepCount {
                    let remainingStepCount = task.steps.count - Self.shownStepCount
                    Text("\u{2026} \(remainingStepCount) more step\(remainingStepCount == 1 ? "" : "s")")
                        .dottieTextStyle(.body)
                        .foregroundColor(DS.Colors.textTertiary)
                        .padding(.leading, 22)
                }
                if let lastProblem = task.problems.last {
                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: lastProblem.fix == nil ? "exclamationmark.triangle" : "lightbulb")
                            .font(.system(size: 12))
                            .foregroundColor(lastProblem.fix == nil ? DS.Colors.warning : DS.Colors.success)
                            .frame(width: 14)
                        Text(problemLine(lastProblem))
                            .dottieTextStyle(.caption)
                            .foregroundColor(DS.Colors.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
                    .background(RoundedRectangle(cornerRadius: DSRadius.medium, style: .continuous).fill(DS.Colors.surface1))
                }
                HStack {
                    Spacer()
                    DottieKitButton(title: "Forget this task", kind: .plain) {
                        appTasks.forget(taskID: task.id)
                    }
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }

    private func problemLine(_ problem: DottieAppTaskProblem) -> String {
        let whenText = HomeConversationSectionsPlan.lastUsedText(problem.seenAt, now: Date())
        if let fix = problem.fix {
            return "Fixed \(whenText.lowercased()): step \(problem.stepNumber) went wrong (\(problem.whatHappened)), so she now does this: \(fix)"
        }
        return "Step \(problem.stepNumber) went wrong \(whenText.lowercased()): \(problem.whatHappened)"
    }

    // MARK: Notes

    @ViewBuilder
    private func notesSection(_ place: DottieKnownPlace) -> some View {
        sectionHeading("Your notes")
        let placeNotes = appNotes.notes(forPlace: place.placeKey)
        ForEach(placeNotes) { note in
            HStack(alignment: .top, spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(note.text)
                        .dottieTextStyle(.body)
                        .foregroundColor(DS.Colors.textPrimary)
                        .lineLimit(6)
                        .fixedSize(horizontal: false, vertical: true)
                        .textSelection(.enabled)
                    Text(note.learnedAt == nil ? "Kept for jobs here, not learned from yet" : (note.learnedSummary ?? "Learned"))
                        .dottieTextStyle(.caption)
                        .foregroundColor(DS.Colors.textTertiary)
                }
                Spacer(minLength: 8)
                DottieIconButton(systemImageName: "trash", helpText: "Forget this note") {
                    appNotes.forget(noteID: note.id)
                }
            }
        }
        let draftBinding = Binding(
            get: { draftNotesByPlace[place.placeKey] ?? "" },
            set: { draftNotesByPlace[place.placeKey] = $0 }
        )
        ZStack(alignment: .topLeading) {
            if draftBinding.wrappedValue.isEmpty {
                Text("Tell her something about \(place.appName), like \u{201C}always pick Primary care as the provider\u{201D}, or type a tour or a job\u{2019}s steps.")
                    .dottieTextStyle(.body)
                    .foregroundColor(DS.Colors.textTertiary)
                    .padding(.horizontal, 5)
                    .allowsHitTesting(false)
            }
            TextEditor(text: draftBinding)
                .dottieTextStyle(.body)
                .scrollContentBackground(.hidden)
                .focused($isNotesEditorFocused)
                .frame(minHeight: 60, maxHeight: 200)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .overlay(RoundedRectangle(cornerRadius: DSRadius.medium, style: .continuous).stroke(DS.Colors.borderStrong, lineWidth: 1))
        HStack(spacing: 8) {
            let isTeaching = appNotes.placesBeingTaught.contains(place.placeKey)
            let hasDraft = !draftBinding.wrappedValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            DottieKitButton(title: isTeaching ? "Learning\u{2026}" : "Teach Dottie", kind: .primary) {
                appNotes.teach(draftBinding.wrappedValue, placeKey: place.placeKey, appName: place.appName)
                draftNotesByPlace[place.placeKey] = ""
            }
            .disabled(isTeaching || !hasDraft)
            .opacity(isTeaching || !hasDraft ? 0.5 : 1)
            if let status = appNotes.statusByPlace[place.placeKey] {
                Text(status)
                    .dottieTextStyle(.caption)
                    .foregroundColor(DS.Colors.textTertiary)
            }
        }
    }

    private func sectionHeading(_ title: String) -> some View {
        Text(title)
            .dottieTextStyle(.bodyEmphasised)
            .foregroundColor(DS.Colors.textPrimary)
    }

    // MARK: Actions

    private func forget(_ place: DottieKnownPlace) {
        appNotes.forgetEverything(aboutPlace: place.placeKey)
        draftNotesByPlace[place.placeKey] = nil
        if selectedPlaceKey == place.placeKey { selectedPlaceKey = nil }
        memoryPlaces = DottieAppMemory.shared.knownPlacesForAdmin()
    }

    /// Starts watch me the same way saying it does. With a place, that app
    /// or site comes to the front first, so the user can start right away;
    /// Home steps aside either way so Dottie watches the app, not Home.
    private func startWatching(openingPlace place: DottieKnownPlace?) {
        if let place {
            if let appURL = HomeKnownPlaceTile.installedAppURL(forPlaceKey: place.placeKey) {
                NSWorkspace.shared.openApplication(at: appURL, configuration: NSWorkspace.OpenConfiguration())
            } else if let siteURL = URL(string: "https://" + place.placeKey) {
                NSWorkspace.shared.open(siteURL)
            }
            companionManager.sendTypedMessage("watch me show you a task in \(place.appName)")
        } else {
            companionManager.sendTypedMessage("watch me")
        }
        NSApp.keyWindow?.miniaturize(nil)
    }
}

/// One app or site in the list: its icon, name and "4 tasks · Website · Today".
private struct HomeKnownPlaceRow: View {
    let place: DottieKnownPlace
    let isSelected: Bool
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                HomeKnownPlaceTile(place: place, size: 32)
                VStack(alignment: .leading, spacing: 1) {
                    Text(place.appName)
                        .dottieTextStyle(.bodyEmphasised)
                        .foregroundColor(DS.Colors.textPrimary)
                        .lineLimit(1)
                    Text(HomeConversationSectionsPlan.appRowSubtitle(
                        taskCount: place.taskCount,
                        isWebsite: HomeKnownPlaceTile.installedAppURL(forPlaceKey: place.placeKey) == nil,
                        lastUsedText: HomeConversationSectionsPlan.lastUsedText(place.lastSeen, now: Date())
                    ))
                    .dottieTextStyle(.caption)
                    .foregroundColor(DS.Colors.textTertiary)
                    .lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .padding(.leading, 8)
            .padding(.trailing, 10)
            .frame(height: 50)
            .background(
                RoundedRectangle(cornerRadius: DSRadius.medium, style: .continuous)
                    .fill(isSelected ? DS.Colors.surface2 : (isHovered ? DS.Colors.surface1 : Color.clear))
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(DottiePressableStyle())
        .onHover { hovering in isHovered = hovering }
        .pointerCursor()
    }
}

/// An app's own icon, or for a site a coloured rounded tile with a globe
/// (the design's placeholder tile, in a Dot colour picked by its name).
struct HomeKnownPlaceTile: View {
    let place: DottieKnownPlace
    let size: CGFloat

    /// The installed app a place key names (app memory keys apps by bundle
    /// identifier, sites by host), or nil for a site.
    static func installedAppURL(forPlaceKey placeKey: String) -> URL? {
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: placeKey)
    }

    var body: some View {
        if let appURL = Self.installedAppURL(forPlaceKey: place.placeKey) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: appURL.path))
                .resizable()
                .frame(width: size, height: size)
        } else {
            let colourFamilyIndex = HomeConversationSectionsPlan.tileColourFamilyIndex(forName: place.placeKey, familyCount: DotPalette.all.count)
            ZStack {
                RoundedRectangle(cornerRadius: (size * 0.24).rounded(), style: .continuous)
                    .fill(DotPalette.all[colourFamilyIndex][3])
                Image(systemName: "globe")
                    .font(.system(size: (size * 0.5).rounded(), weight: .medium))
                    .foregroundColor(.white)
            }
            .frame(width: size, height: size)
        }
    }
}
