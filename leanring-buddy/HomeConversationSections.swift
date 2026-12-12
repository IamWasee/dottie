//
//  HomeConversationSections.swift
//  leanring-buddy
//
//  Home → Notes and drawings in the revamp's design (design step 3,
//  91-notes-connections.js): the notes pages Dottie wrote as cards with a
//  preview of their words, grouped Today and Earlier, with All / Notes /
//  Drawings and a search; plus the page title bar Home's new pages share.
//  Apps she knows and Connections have their own files.
//

import AppKit
import SwiftUI

// MARK: - Notes and drawings

/// One saved notes page, read once when the page shows.
struct HomeNotesPage: Identifiable, Equatable {
    let fileURL: URL
    let title: String
    let writtenAt: Date
    let previewLines: [String]
    var id: URL { fileURL }
}

/// Home → Notes and drawings: the notes pages Dottie wrote, newest first,
/// each opened from here. Drawings aren't kept yet (design step 7 keeps
/// them), so the Drawings filter says so.
struct HomeNotesAndDrawingsView: View {
    /// The newest pages read for cards; older ones stay in the Notes folder.
    static let maximumShownPageCount = 200

    @State private var notesPages: [HomeNotesPage] = []
    @State private var selectedFilterIndex = 0
    @State private var isSearching = false
    @State private var searchText = ""
    @FocusState private var isSearchFieldFocused: Bool

    private static let filterTitles = ["All", "Notes", "Drawings"]
    private static let drawingsFilterIndex = 2

    private var shownPages: [HomeNotesPage] {
        guard selectedFilterIndex != Self.drawingsFilterIndex else { return [] }
        let searchWords = searchText.lowercased().split(whereSeparator: \.isWhitespace).map(String.init)
        guard !searchWords.isEmpty else { return notesPages }
        return notesPages.filter { notesPage in
            let pageText = (notesPage.title + " " + notesPage.previewLines.joined(separator: " ")).lowercased()
            return searchWords.allSatisfy { pageText.contains($0) }
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            HomePageHeader(title: "Notes and drawings") {
                DottieSegmentedControl(segmentTitles: Self.filterTitles, selectedSegmentIndex: $selectedFilterIndex)
                if isSearching {
                    TextField("Search notes", text: $searchText)
                        .textFieldStyle(.plain)
                        .dottieTextStyle(.body)
                        .focused($isSearchFieldFocused)
                        .onExitCommand { closeSearch() }
                        .padding(.horizontal, 8)
                        .frame(width: 180, height: 28)
                        .background(RoundedRectangle(cornerRadius: DSRadius.small, style: .continuous).fill(DS.Colors.surface1))
                        .overlay(RoundedRectangle(cornerRadius: DSRadius.small, style: .continuous).stroke(DS.Colors.borderSubtle, lineWidth: 1))
                    DottieIconButton(systemImageName: "xmark", helpText: "Close search") { closeSearch() }
                } else {
                    DottieIconButton(systemImageName: "magnifyingglass", helpText: "Search") {
                        isSearching = true
                        DispatchQueue.main.async { isSearchFieldFocused = true }
                    }
                }
                DottieIconButton(systemImageName: "folder", helpText: "Open the Notes folder in Finder") {
                    try? FileManager.default.createDirectory(at: DottieNotesBoard.notesFolderURL, withIntermediateDirectories: true)
                    NSWorkspace.shared.open(DottieNotesBoard.notesFolderURL)
                }
            }
            if shownPages.isEmpty {
                emptyState
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        let now = Date()
                        ForEach(["Today", "Earlier"], id: \.self) { groupTitle in
                            let groupPages = shownPages.filter {
                                HomeConversationSectionsPlan.notesGroupTitle(writtenAt: $0.writtenAt, now: now) == groupTitle
                            }
                            if !groupPages.isEmpty {
                                Text(groupTitle)
                                    .dottieTextStyle(.bodyEmphasised)
                                    .foregroundColor(DS.Colors.textPrimary)
                                LazyVGrid(columns: [GridItem(.adaptive(minimum: 170), spacing: 16, alignment: .top)], alignment: .leading, spacing: 20) {
                                    ForEach(Array(groupPages.enumerated()), id: \.element.id) { order, notesPage in
                                        HomeNotesPageCard(notesPage: notesPage, onMovedToTrash: loadNotesPages)
                                            .dottieHoverLift()
                                            .dottieAppear(order: order)
                                    }
                                }
                            }
                        }
                    }
                    .padding(.horizontal, 24)
                    .padding(.top, 18)
                    .padding(.bottom, 24)
                }
            }
        }
        .onAppear(perform: loadNotesPages)
    }

    private func closeSearch() {
        searchText = ""
        isSearching = false
    }

    private var emptyState: some View {
        VStack(spacing: 8) {
            Spacer()
            Image(systemName: selectedFilterIndex == Self.drawingsFilterIndex ? "scribble.variable" : "note.text")
                .font(.system(size: 28))
                .foregroundColor(DS.Colors.textTertiary)
            Text(emptyStateTitle)
                .dottieTextStyle(.bodyEmphasised)
                .foregroundColor(DS.Colors.textSecondary)
            Text(emptyStateDetail)
                .dottieTextStyle(.body)
                .foregroundColor(DS.Colors.textTertiary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 380)
            Spacer()
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 40)
    }

    private var emptyStateTitle: String {
        if selectedFilterIndex == Self.drawingsFilterIndex { return "No drawings kept yet" }
        if !searchText.isEmpty && !notesPages.isEmpty { return "Nothing matches \u{201C}\(searchText)\u{201D}" }
        return "No notes yet"
    }

    private var emptyStateDetail: String {
        if selectedFilterIndex == Self.drawingsFilterIndex {
            return "When Dottie draws something out to explain it, the drawing will be kept here."
        }
        if !searchText.isEmpty && !notesPages.isEmpty { return "Try other words, or look in the Notes folder." }
        return "Ask Dottie to explain something with notes, and the pages she writes show up here."
    }

    private func loadNotesPages() {
        let folderContents = (try? FileManager.default.contentsOfDirectory(
            at: DottieNotesBoard.notesFolderURL,
            includingPropertiesForKeys: [.contentModificationDateKey]
        )) ?? []
        let datedFileURLs = folderContents
            .filter { $0.pathExtension.lowercased() == "md" }
            .map { fileURL in
                (fileURL: fileURL, modifiedAt: (try? fileURL.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast)
            }
            .sorted { $0.modifiedAt > $1.modifiedAt }
            .prefix(Self.maximumShownPageCount)
        notesPages = datedFileURLs.map { datedFileURL in
            let title = HomeConversationSectionsPlan.notesPageTitle(fromFileName: datedFileURL.fileURL.lastPathComponent)
            let markdownText = (try? String(contentsOf: datedFileURL.fileURL, encoding: .utf8)) ?? ""
            return HomeNotesPage(
                fileURL: datedFileURL.fileURL,
                title: title,
                writtenAt: datedFileURL.modifiedAt,
                previewLines: HomeConversationSectionsPlan.previewLines(fromMarkdown: markdownText, title: title)
            )
        }
    }
}

/// One notes page as a card: a preview of its first lines, its title and
/// when it was written. Click opens it; hover shows a menu with Show in
/// Finder and Move to Trash (the Trash can give it back).
private struct HomeNotesPageCard: View {
    let notesPage: HomeNotesPage
    let onMovedToTrash: () -> Void
    @State private var isHovered = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button(action: { NSWorkspace.shared.open(notesPage.fileURL) }) {
                VStack(alignment: .leading, spacing: 7) {
                    Text(notesPage.title)
                        .dottieTextStyle(.captionEmphasised)
                        .foregroundColor(DS.Colors.textPrimary)
                        .lineLimit(1)
                    ForEach(Array(notesPage.previewLines.enumerated()), id: \.offset) { _, previewLine in
                        Text(previewLine)
                            .font(.system(size: 10))
                            .foregroundColor(DS.Colors.textSecondary)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 14)
                .padding(.top, 16)
                .frame(maxWidth: .infinity, minHeight: 124, maxHeight: 124, alignment: .topLeading)
                .background(RoundedRectangle(cornerRadius: DSRadius.large, style: .continuous).fill(DS.Colors.surface1))
                .overlay(
                    RoundedRectangle(cornerRadius: DSRadius.large, style: .continuous)
                        .stroke(isHovered ? DS.Colors.accent : DS.Colors.borderSubtle, lineWidth: isHovered ? 2 : 1)
                )
                .contentShape(RoundedRectangle(cornerRadius: DSRadius.large, style: .continuous))
            }
            .buttonStyle(DottiePressableStyle())
            .pointerCursor()
            .help("Open this notes page")
            .overlay(alignment: .topTrailing) {
                moreMenu
                    .opacity(isHovered ? 1 : 0)
                    .padding(8)
            }
            Text(notesPage.title)
                .dottieTextStyle(.bodyEmphasised)
                .foregroundColor(DS.Colors.textPrimary)
                .lineLimit(2)
            HStack(spacing: 6) {
                Image(systemName: "note.text")
                    .font(.system(size: 10))
                Text(HomeConversationSectionsPlan.notesMetaLine(
                    writtenAt: notesPage.writtenAt,
                    timeText: notesPage.writtenAt.formatted(date: .omitted, time: .shortened),
                    now: Date()
                ))
                .dottieTextStyle(.caption)
            }
            .foregroundColor(DS.Colors.textTertiary)
        }
        .onHover { hovering in isHovered = hovering }
    }

    private var moreMenu: some View {
        Menu {
            Button("Open") { NSWorkspace.shared.open(notesPage.fileURL) }
            Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([notesPage.fileURL]) }
            Divider()
            Button("Move to Trash") {
                NSWorkspace.shared.recycle([notesPage.fileURL]) { _, _ in
                    DispatchQueue.main.async { onMovedToTrash() }
                }
            }
        } label: {
            Image(systemName: "ellipsis")
                .font(.system(size: 12, weight: .medium))
                .foregroundColor(DS.Colors.textSecondary)
                .frame(width: 26, height: 26)
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(DS.Colors.background))
        .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).stroke(DS.Colors.borderSubtle, lineWidth: 1))
        .help("Open, show in Finder or move to Trash")
        .pointerCursor()
    }
}

// MARK: - Page title bar

/// A Home page's title bar: the page name on the left (headline), its
/// actions on the right, and a hairline under it (35-home-kit.js: 52 pt).
struct HomePageHeader<Actions: View>: View {
    let title: String
    @ViewBuilder var actions: () -> Actions

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Text(title)
                    .dottieTextStyle(.headline)
                    .foregroundColor(DS.Colors.textPrimary)
                Spacer(minLength: 0)
                actions()
            }
            .padding(.leading, 24)
            .padding(.trailing, 16)
            .frame(height: 52)
            DottieDivider()
        }
    }
}

extension HomePageHeader where Actions == EmptyView {
    init(title: String) {
        self.init(title: title, actions: { EmptyView() })
    }
}
