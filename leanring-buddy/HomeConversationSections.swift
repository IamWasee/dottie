//
//  HomeConversationSections.swift
//  leanring-buddy
//
//  The three pages nested under Conversation in the revamp's sidebar that
//  had no page of their own before (design/README.md step 2): Apps she
//  knows and Notes and drawings, plus the page title bar Home's new pages
//  share. Connections shows Home → Tools. Step 3 gives each its full design.
//

import AppKit
import SwiftUI

// MARK: - Apps she knows, Notes and drawings

/// Home → Apps she knows: every app and site Dottie learned, with its card,
/// tasks and a box to teach her more. Design step 3 gives it the revamp's
/// own layout (90-apps-she-knows.js); until then it shows the same parts
/// Admin has.
struct HomeAppsSheKnowsView: View {
    var body: some View {
        VStack(spacing: 0) {
            HomePageHeader(title: "Apps she knows")
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    HomeAppTasksAdminSection()
                }
                .padding(20)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }
}

/// Home → Notes and drawings: the notes pages Dottie wrote, newest first,
/// each opened from here. Design step 3 adds the drawings and the
/// revamp's layout (91-notes-connections.js).
struct HomeNotesAndDrawingsView: View {
    @State private var notesPageURLs: [URL] = []

    var body: some View {
        VStack(spacing: 0) {
            HomePageHeader(title: "Notes and drawings") {
                DottieKitButton(title: "Open the Notes folder", systemImageName: "folder") {
                    try? FileManager.default.createDirectory(at: DottieNotesBoard.notesFolderURL, withIntermediateDirectories: true)
                    NSWorkspace.shared.open(DottieNotesBoard.notesFolderURL)
                }
                .pointerCursor()
            }
            if notesPageURLs.isEmpty {
                VStack(spacing: 8) {
                    Spacer()
                    Image(systemName: "pencil.and.outline")
                        .font(.system(size: 28))
                        .foregroundColor(DS.Colors.textTertiary)
                    Text("No notes yet")
                        .dottieTextStyle(.bodyEmphasised)
                        .foregroundColor(DS.Colors.textSecondary)
                    Text("Ask Dottie to explain something with notes, and the pages she writes show up here.")
                        .dottieTextStyle(.body)
                        .foregroundColor(DS.Colors.textTertiary)
                        .multilineTextAlignment(.center)
                    Spacer()
                }
                .frame(maxWidth: .infinity)
                .padding(.horizontal, 40)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(notesPageURLs, id: \.self) { notesPageURL in
                            HomeNotesPageRow(notesPageURL: notesPageURL)
                            if notesPageURL != notesPageURLs.last {
                                DottieDivider()
                            }
                        }
                    }
                    .background(
                        RoundedRectangle(cornerRadius: DSRadius.large, style: .continuous)
                            .fill(DS.Colors.surface1)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: DSRadius.large, style: .continuous)
                            .stroke(DS.Colors.borderSubtle, lineWidth: 1)
                    )
                    .padding(20)
                }
            }
        }
        .onAppear(perform: loadNotesPages)
    }

    private func loadNotesPages() {
        let folderContents = (try? FileManager.default.contentsOfDirectory(
            at: DottieNotesBoard.notesFolderURL,
            includingPropertiesForKeys: [.contentModificationDateKey]
        )) ?? []
        notesPageURLs = folderContents
            .filter { $0.pathExtension.lowercased() == "md" }
            .sorted { firstURL, secondURL in
                let firstDate = (try? firstURL.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
                let secondDate = (try? secondURL.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
                return firstDate > secondDate
            }
    }
}

/// One saved notes page: its title, when it was written, and Open.
private struct HomeNotesPageRow: View {
    let notesPageURL: URL
    @State private var isHovered = false

    var body: some View {
        Button(action: { NSWorkspace.shared.open(notesPageURL) }) {
            HStack(spacing: 12) {
                Image(systemName: "doc.text")
                    .font(.system(size: 14))
                    .foregroundColor(DS.Colors.textSecondary)
                VStack(alignment: .leading, spacing: 2) {
                    Text(notesPageURL.deletingPathExtension().lastPathComponent)
                        .dottieTextStyle(.body)
                        .foregroundColor(DS.Colors.textPrimary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                Spacer(minLength: 0)
                Text("Open")
                    .dottieTextStyle(.captionEmphasised)
                    .foregroundColor(DS.Colors.accentText)
                    .opacity(isHovered ? 1 : 0)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .background(isHovered ? DS.Colors.surface2 : Color.clear)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering in isHovered = hovering }
        .pointerCursor()
        .help("Open this notes page")
    }
}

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
