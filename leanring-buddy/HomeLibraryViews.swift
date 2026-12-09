//
//  HomeLibraryViews.swift
//  leanring-buddy
//
//  Home → Projects (each thing the user is making, its folder, files and
//  PROJECT.md checklist) and Home → Pictures (the picture library: add a
//  picture with a name and a description, edit them, see the ones Dottie
//  saved herself), in the revamp's design (93-more-work.js: projectsPage,
//  picturesPage).
//

import AppKit
import SwiftUI
import UniformTypeIdentifiers

// MARK: - Projects

struct HomeProjectsView: View {
    @ObservedObject var projects: DottieProjects
    @ObservedObject var clickyRoster: ClickyRoster
    @State private var openProjectID: UUID?
    @State private var searchText = ""
    @State private var isSearching = false
    @State private var projectBeingRenamed: DottieProjects.Project?
    @State private var renamedProjectName = ""

    private var shownProjects: [DottieProjects.Project] {
        let sortedProjects = projects.projects.sorted { $0.updatedAt > $1.updatedAt }
        let trimmedSearch = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !trimmedSearch.isEmpty else { return sortedProjects }
        return sortedProjects.filter {
            $0.name.lowercased().contains(trimmedSearch) || $0.summary.lowercased().contains(trimmedSearch)
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            HomePageHeader(title: "Projects") {
                if isSearching {
                    TextField("Search projects", text: $searchText)
                        .textFieldStyle(HomeMoreFieldStyle())
                        .frame(width: 200)
                }
                DottieIconButton(systemImageName: "magnifyingglass", helpText: "Search") {
                    isSearching.toggle()
                    if !isSearching { searchText = "" }
                }
            }
            HomeMorePageColumn(contentWidth: 720) {
                HomeMoreIntro(text: "Everything your Dots make lives in a project: its own folder, with a PROJECT.md of what\u{2019}s done and what\u{2019}s left. Say \u{201C}work on the café site again\u{201D} and the work goes back into the same one.")

                if projects.projects.isEmpty {
                    DottieEmptyState(
                        message: "No projects yet",
                        detail: "Ask Dottie to build something, like \u{201C}have a Dot make me a coffee store website\u{201D}."
                    )
                } else if shownProjects.isEmpty {
                    HomeMoreIntro(text: "No project matches \u{201C}\(searchText)\u{201D}.")
                } else {
                    HomeMoreGroup {
                        ForEach(Array(shownProjects.enumerated()), id: \.element.id) { projectIndex, project in
                            if projectIndex > 0 { HomeMoreRowDivider() }
                            projectRow(project)
                            if openProjectID == project.id {
                                projectChecklist(project)
                            }
                        }
                    }
                }
            }
        }
        .sheet(item: $projectBeingRenamed) { project in
            renameSheet(for: project)
        }
    }

    private func projectRow(_ project: DottieProjects.Project) -> some View {
        let fileCount = projects.fileNames(in: project).count
        let lastHelperName = project.helperNames.last
        let lastHelper = clickyRoster.agents.last { $0.name == lastHelperName }
        let isOpen = openProjectID == project.id
        return HomeMoreRow(
            title: project.name,
            subtitle: HomeMorePagesPlan.projectSubtitle(summary: project.summary, fileCount: fileCount),
            leading: { HomeMoreIconTile(systemImageName: "folder", size: 32) },
            trailing: {
                HStack(spacing: 6) {
                    if let lastHelper {
                        if clickyRoster.isRunning(lastHelper) {
                            ProgressView().controlSize(.mini)
                        } else {
                            DottieDotLogo(identity: clickyRoster.dotIdentity(for: lastHelper), size: 18)
                        }
                    }
                    Text(HomeMorePagesPlan.workedOnLine(helperName: lastHelperName, updatedAt: project.updatedAt, now: Date()))
                        .dottieTextStyle(.caption)
                        .foregroundColor(DS.Colors.textTertiary)
                        .lineLimit(1)
                }
                DottieKitButton(title: isOpen ? "Hide files" : "Show files", kind: .secondary) {
                    withAnimation(.easeOut(duration: 0.2)) { openProjectID = isOpen ? nil : project.id }
                }
                Menu {
                    Button("Open folder") { projects.revealInFinder(project) }
                    Button("Rename…") {
                        renamedProjectName = project.name
                        projectBeingRenamed = project
                    }
                    Divider()
                    Button("Move to Trash", role: .destructive) { projects.remove(project) }
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundColor(DS.Colors.textSecondary)
                        .frame(width: 28, height: 28)
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .help("Open folder, rename, move to Trash")
                .pointerCursor()
            }
        )
    }

    /// The open project's PROJECT.md checklist, or its files when the notes
    /// have no checklist yet. Indented to line up with the row's title.
    private func projectChecklist(_ project: DottieProjects.Project) -> some View {
        let notesText = projects.notes(for: project, maximumLength: 6000)
        let checklistItems = HomeMorePagesPlan.projectChecklist(fromNotes: notesText)
        let fileNames = projects.fileNames(in: project)
        return VStack(alignment: .leading, spacing: 6) {
            if let checklistSummary = HomeMorePagesPlan.checklistSummary(checklistItems) {
                Text(checklistSummary)
                    .dottieTextStyle(.captionEmphasised)
                    .foregroundColor(DS.Colors.textSecondary)
                ForEach(Array(checklistItems.enumerated()), id: \.offset) { _, checklistItem in
                    HStack(spacing: 8) {
                        Image(systemName: checklistItem.isDone ? "checkmark.circle.fill" : "circle")
                            .font(.system(size: 12))
                            .foregroundColor(checklistItem.isDone ? DS.Colors.success : DS.Colors.textTertiary)
                        Text(checklistItem.text)
                            .dottieTextStyle(.body)
                            .foregroundColor(checklistItem.isDone ? DS.Colors.textSecondary : DS.Colors.textPrimary)
                    }
                }
            } else if fileNames.isEmpty {
                Text("No files yet.")
                    .dottieTextStyle(.caption)
                    .foregroundColor(DS.Colors.textTertiary)
            } else {
                Text(HomeMorePagesPlan.fileCountText(fileNames.count))
                    .dottieTextStyle(.captionEmphasised)
                    .foregroundColor(DS.Colors.textSecondary)
                ForEach(fileNames, id: \.self) { fileName in
                    Text(fileName)
                        .font(.system(size: 12, design: .monospaced))
                        .foregroundColor(DS.Colors.textSecondary)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.leading, 56)
        .padding(.trailing, 12)
        .padding(.bottom, 12)
    }

    private func renameSheet(for project: DottieProjects.Project) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Rename project")
                .dottieTextStyle(.headline)
                .foregroundColor(DS.Colors.textPrimary)
            TextField("Name", text: $renamedProjectName)
                .textFieldStyle(HomeMoreFieldStyle())
                .frame(width: 320)
            HStack(spacing: 8) {
                Spacer()
                DottieKitButton(title: "Cancel", kind: .secondary) { projectBeingRenamed = nil }
                DottieKitButton(title: "Rename", kind: .primary) {
                    projects.rename(project, to: renamedProjectName)
                    projectBeingRenamed = nil
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
    }
}

// MARK: - Pictures

struct HomePicturesView: View {
    @ObservedObject var imageMemory: DottieImageMemory
    @State private var newPictureData: Data?
    @State private var newPictureName = ""
    @State private var newPictureDescription = ""
    @State private var editingItemID: UUID?
    @State private var editedName = ""
    @State private var editedDescription = ""
    @State private var isDropTargeted = false
    @State private var searchText = ""
    @State private var isSearching = false

    /// Four pictures a row, 16 pt apart, 20 pt between rows (picturesPage).
    private let gridColumns = Array(repeating: GridItem(.flexible(), spacing: 16, alignment: .top), count: 4)

    private var shownItems: [DottieImageMemory.Item] {
        let newestFirst = Array(imageMemory.items.reversed())
        let trimmedSearch = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !trimmedSearch.isEmpty else { return newestFirst }
        return newestFirst.filter {
            $0.name.lowercased().contains(trimmedSearch) || $0.description.lowercased().contains(trimmedSearch)
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            HomePageHeader(title: "Pictures") {
                if isSearching {
                    TextField("Search pictures", text: $searchText)
                        .textFieldStyle(HomeMoreFieldStyle())
                        .frame(width: 200)
                }
                DottieIconButton(systemImageName: "magnifyingglass", helpText: "Search") {
                    isSearching.toggle()
                    if !isSearching { searchText = "" }
                }
                DottieKitButton(title: "Add a picture", systemImageName: "plus", kind: .primary) { choosePicture() }
            }
            HomeMorePageColumn {
                HomeMoreIntro(text: "Pictures Dottie remembers by name. Say what each one is and where it\u{2019}s from, and when you ask her to \u{201C}grab the golden sword\u{201D} she knows what to look for on the screen.")

                if newPictureData != nil {
                    newPictureCard
                } else {
                    dropZone
                }

                if imageMemory.items.isEmpty {
                    DottieEmptyState(
                        message: "No pictures yet",
                        detail: "Add one above, or paste a picture in Conversation and tell Dottie what it is."
                    )
                } else {
                    LazyVGrid(columns: gridColumns, alignment: .leading, spacing: 20) {
                        ForEach(shownItems) { item in
                            pictureCard(item)
                        }
                    }
                }
            }
        }
        .onDrop(of: [.fileURL, .image], isTargeted: $isDropTargeted) { providers in
            loadDroppedPicture(from: providers)
            return true
        }
    }

    /// The dashed drop zone (picturesPage's "Drop zone").
    private var dropZone: some View {
        Button(action: choosePicture) {
            HStack(spacing: 8) {
                Image(systemName: "photo")
                    .font(.system(size: 14))
                    .foregroundColor(DS.Colors.textTertiary)
                Text("Drop a picture here, or paste one with \u{2318}V in Conversation")
                    .dottieTextStyle(.body)
                    .foregroundColor(DS.Colors.textSecondary)
            }
            .frame(maxWidth: .infinity)
            .frame(height: 56)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(isDropTargeted ? DS.Colors.accentSubtle : Color.clear)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .stroke(isDropTargeted ? DS.Colors.accent : DS.Colors.borderStrong, style: StrokeStyle(lineWidth: 1, dash: [5, 4]))
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .pointerCursor()
    }

    /// Naming a picture that was just chosen or dropped.
    private var newPictureCard: some View {
        HomeMoreCard {
            HStack(alignment: .top, spacing: 14) {
                if let newPictureData, let previewImage = NSImage(data: newPictureData) {
                    Image(nsImage: previewImage)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                        .frame(width: 120, height: 120)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
                VStack(alignment: .leading, spacing: 8) {
                    TextField("Name, like golden sword", text: $newPictureName)
                        .textFieldStyle(HomeMoreFieldStyle())
                    TextField("What it is, where it\u{2019}s from, how it looks", text: $newPictureDescription, axis: .vertical)
                        .textFieldStyle(HomeMoreFieldStyle())
                        .lineLimit(2...4)
                    HStack(spacing: 8) {
                        DottieKitButton(title: "Save", kind: .primary) { saveNewPicture() }
                            .keyboardShortcut(.defaultAction)
                            .disabled(newPictureName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        DottieKitButton(title: "Cancel", kind: .secondary) { clearNewPicture() }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func pictureCard(_ item: DottieImageMemory.Item) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            ZStack {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(DS.Colors.surface2)
                if let image = DottieThumbnailCache.thumbnail(of: imageMemory.fileURL(for: item), maximumPixelSize: 600) {
                    Image(nsImage: image)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                } else {
                    Image(systemName: "photo")
                        .font(.system(size: 22))
                        .foregroundColor(DS.Colors.textTertiary)
                }
            }
            .frame(height: 120)
            .frame(maxWidth: .infinity)
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))

            if editingItemID == item.id {
                TextField("Name", text: $editedName)
                    .textFieldStyle(HomeMoreFieldStyle())
                TextField("Description", text: $editedDescription, axis: .vertical)
                    .textFieldStyle(HomeMoreFieldStyle())
                    .lineLimit(2...5)
                HStack(spacing: 6) {
                    DottieKitButton(title: "Save", kind: .primary) {
                        imageMemory.rename(item, to: editedName)
                        imageMemory.updateDescription(item, to: editedDescription)
                        editingItemID = nil
                    }
                    DottieKitButton(title: "Cancel", kind: .secondary) { editingItemID = nil }
                }
            } else {
                HStack(spacing: 6) {
                    Text(item.name)
                        .dottieTextStyle(.bodyEmphasised)
                        .foregroundColor(DS.Colors.textPrimary)
                        .lineLimit(1)
                    if item.savedByDottie == true {
                        DottieBadge(title: "Saved by Dottie")
                    }
                    Spacer(minLength: 0)
                    Menu {
                        Button("Edit") {
                            editedName = item.name
                            editedDescription = item.description
                            editingItemID = item.id
                        }
                        Button("Forget", role: .destructive) { imageMemory.remove(item) }
                    } label: {
                        Image(systemName: "ellipsis")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundColor(DS.Colors.textTertiary)
                            .frame(width: 22, height: 22)
                    }
                    .menuStyle(.borderlessButton)
                    .menuIndicator(.hidden)
                    .fixedSize()
                    .help("Edit or forget")
                    .pointerCursor()
                }
                if !item.description.isEmpty {
                    Text(item.description)
                        .dottieTextStyle(.caption)
                        .foregroundColor(DS.Colors.textSecondary)
                        .lineLimit(4)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    private func choosePicture() {
        let openPanel = NSOpenPanel()
        openPanel.allowedContentTypes = [.image]
        openPanel.allowsMultipleSelection = false
        openPanel.canChooseDirectories = false
        guard openPanel.runModal() == .OK, let url = openPanel.url, let data = try? Data(contentsOf: url) else { return }
        startNewPicture(with: data, suggestedName: url.deletingPathExtension().lastPathComponent)
    }

    private func loadDroppedPicture(from providers: [NSItemProvider]) {
        guard let provider = providers.first else { return }
        if provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
            _ = provider.loadObject(ofClass: URL.self) { url, _ in
                guard let url, let data = try? Data(contentsOf: url), NSImage(data: data) != nil else { return }
                DispatchQueue.main.async { startNewPicture(with: data, suggestedName: url.deletingPathExtension().lastPathComponent) }
            }
        } else if provider.hasItemConformingToTypeIdentifier(UTType.image.identifier) {
            provider.loadDataRepresentation(forTypeIdentifier: UTType.image.identifier) { data, _ in
                guard let data else { return }
                DispatchQueue.main.async { startNewPicture(with: data, suggestedName: "") }
            }
        }
    }

    private func startNewPicture(with data: Data, suggestedName: String) {
        guard NSImage(data: data) != nil else { return }
        newPictureData = data
        // Screenshot file names make poor names; only keep a real one.
        newPictureName = suggestedName.lowercased().hasPrefix("screenshot") ? "" : suggestedName
        newPictureDescription = ""
    }

    private func saveNewPicture() {
        guard let newPictureData else { return }
        _ = imageMemory.add(imageData: newPictureData, name: newPictureName, description: newPictureDescription, savedByDottie: false)
        clearNewPicture()
    }

    private func clearNewPicture() {
        newPictureData = nil
        newPictureName = ""
        newPictureDescription = ""
    }
}
