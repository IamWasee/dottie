//
//  HomeCodeView.swift
//  leanring-buddy
//
//  Home → Code: a deliberately small code editor. A file tree on the left
//  (Projects, the Dots' folders, folders the user opened), the file on the
//  right in a plain NSTextView with light syntax colors, a Save button
//  (cmd+S), a command box that runs in the file's folder with its output
//  underneath, and an "Ask Coder" box that has a helper make the change.
//  No language servers, extensions or indexing: it opens instantly.
//

import AppKit
import SwiftUI

struct HomeCodeView: View {
    @ObservedObject private var workspace = DottieCodeWorkspace.shared
    @State private var commandText = ""
    @State private var helperRequestText = ""
    @State private var isShowingOutput = true

    var body: some View {
        VStack(spacing: 0) {
            HomePageHeader(title: "Code") {
                DottieIconButton(systemImageName: "arrow.clockwise", helpText: "Read the folders again") {
                    workspace.refreshTree()
                }
                DottieKitButton(title: "Open a folder\u{2026}", systemImageName: "folder", kind: .secondary) {
                    workspace.chooseFolderToOpen()
                }
            }
            HStack(spacing: 0) {
                fileTree
                    .frame(width: 230)
                Rectangle().fill(DS.Colors.borderSubtle).frame(width: 1)
                VStack(spacing: 0) {
                    openFileBar
                    DottieDivider()
                    if workspace.selectedFileURL != nil {
                        DottieCodeTextView(text: $workspace.editorText, fileExtension: workspace.selectedFileURL?.pathExtension ?? "")
                    } else {
                        emptyEditor
                    }
                    if isShowingOutput && !workspace.commandOutput.isEmpty {
                        DottieDivider()
                        outputConsole
                    }
                    DottieDivider()
                    runAndAskBar
                }
            }
        }
        .onAppear { workspace.startWatchingOpenFile() }
        .onDisappear { workspace.stopWatchingOpenFile() }
        .background(
            // cmd+S saves, as in any editor.
            Button("") { workspace.save() }
                .keyboardShortcut("s", modifiers: .command)
                .opacity(0)
        )
    }

    // MARK: Tree

    /// The file tree on surface 1 (codePage's "File tree"): 26 pt rows,
    /// 14 pt in per level, the open file tinted with the accent.
    private var fileTree: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 1) {
                ForEach(workspace.roots) { root in
                    HomeCodeTreeRow(url: root.url, title: root.title, depth: 0, isRoot: true, workspace: workspace)
                }
            }
            .padding(.horizontal, 8)
            .padding(.top, 10)
            .padding(.bottom, 10)
            .id(workspace.treeRevision)
        }
        .background(DS.Colors.surface1)
    }

    // MARK: Editor

    /// The open file's bar (codePage's "Open file"): its folder and name,
    /// "Edited" while not saved, and Save.
    private var openFileBar: some View {
        HStack(spacing: 8) {
            Image(systemName: "doc.text")
                .font(.system(size: 12))
                .foregroundColor(DS.Colors.textSecondary)
            Text(openFileTitle)
                .dottieTextStyle(.bodyEmphasised)
                .foregroundColor(DS.Colors.textPrimary)
                .lineLimit(1)
                .truncationMode(.head)
            Spacer(minLength: 8)
            if !workspace.statusLine.isEmpty {
                Text(workspace.statusLine)
                    .dottieTextStyle(.caption)
                    .foregroundColor(DS.Colors.textTertiary)
                    .lineLimit(1)
            }
            if workspace.hasUnsavedChanges {
                DottieStatusDot(status: .needsYou, diameter: 7)
                Text("Edited")
                    .dottieTextStyle(.caption)
                    .foregroundColor(DS.Colors.textTertiary)
            }
            if let selectedFileURL = workspace.selectedFileURL {
                DottieIconButton(systemImageName: "folder", helpText: "Show in Finder") {
                    NSWorkspace.shared.activateFileViewerSelecting([selectedFileURL])
                }
            }
            DottieKitButton(title: "Save", kind: .primary) { workspace.save() }
                .disabled(!workspace.hasUnsavedChanges)
        }
        .padding(.leading, 16)
        .padding(.trailing, 12)
        .frame(height: 40)
    }

    /// "perfect-brew-website / index.html": the file's folder and name.
    private var openFileTitle: String {
        guard let selectedFileURL = workspace.selectedFileURL else { return "No file open" }
        let folderName = selectedFileURL.deletingLastPathComponent().lastPathComponent
        return folderName.isEmpty ? selectedFileURL.lastPathComponent : "\(folderName) / \(selectedFileURL.lastPathComponent)"
    }

    private var emptyEditor: some View {
        DottieEmptyState(
            message: "Pick a file on the left",
            detail: "Everything Dottie and the Dots build shows here. Or ask Dottie \u{201C}open the coffee store site in the code editor\u{201D}."
        )
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    /// Run a command in this folder, or ask the Coder Dot to change the
    /// file (codePage's "Run and ask"): 52 pt on surface 1.
    private var runAndAskBar: some View {
        HStack(spacing: 8) {
            Image(systemName: "terminal")
                .font(.system(size: 14))
                .foregroundColor(DS.Colors.textSecondary)
            TextField("Run in this folder, like npm start", text: $commandText)
                .textFieldStyle(HomeMoreFieldStyle())
                .font(.system(size: 12, design: .monospaced))
                .onSubmit { runCommand() }
            DottieKitButton(title: workspace.isRunningCommand ? "Running\u{2026}" : "Run", kind: .secondary) { runCommand() }
                .disabled(workspace.isRunningCommand || commandText.trimmingCharacters(in: .whitespaces).isEmpty)
            Image(systemName: "sparkles")
                .font(.system(size: 14))
                .foregroundColor(DS.Colors.accentText)
                .padding(.leading, 4)
            TextField("Ask Coder to change it", text: $helperRequestText)
                .textFieldStyle(HomeMoreFieldStyle())
                .onSubmit { askHelper() }
            DottieKitButton(title: "Ask", kind: .primary) { askHelper() }
                .disabled(helperRequestText.trimmingCharacters(in: .whitespaces).isEmpty)
            if !workspace.commandOutput.isEmpty {
                DottieIconButton(
                    systemImageName: isShowingOutput ? "chevron.down" : "chevron.up",
                    helpText: isShowingOutput ? "Hide the output" : "Show the output"
                ) {
                    isShowingOutput.toggle()
                }
            }
        }
        .padding(.horizontal, 12)
        .frame(height: 52)
        .background(DS.Colors.surface1)
    }

    private var outputConsole: some View {
        ScrollView {
            Text(workspace.commandOutput)
                .font(.system(size: 11, design: .monospaced))
                .foregroundColor(DS.Colors.textSecondary)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(10)
        }
        .frame(height: 140)
        .background(DS.Colors.surface2)
    }

    private func runCommand() {
        workspace.run(commandText)
    }

    private func askHelper() {
        _ = workspace.askHelper(helperRequestText)
        helperRequestText = ""
    }
}

/// One file or folder in the tree; folders open and close on click.
private struct HomeCodeTreeRow: View {
    let url: URL
    let title: String
    let depth: Int
    var isRoot = false
    @ObservedObject var workspace: DottieCodeWorkspace
    @State private var isExpanded = false
    @State private var isHovered = false

    private var isFolder: Bool { DottieCodeWorkspace.isFolder(url) }
    private var isSelected: Bool { workspace.selectedFileURL == url }

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            Button(action: {
                if isFolder {
                    isExpanded.toggle()
                } else {
                    workspace.open(url)
                }
            }) {
                HStack(spacing: 6) {
                    Image(systemName: isFolder ? (isExpanded ? "chevron.down" : "chevron.right") : "doc")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundColor(DS.Colors.textTertiary)
                        .frame(width: 12)
                    if isFolder {
                        Image(systemName: "folder")
                            .font(.system(size: 12))
                            .foregroundColor(DS.Colors.textSecondary)
                    }
                    Text(title)
                        .dottieTextStyle(isSelected ? .bodyEmphasised : .body)
                        .foregroundColor(isSelected ? DS.Colors.accentText : DS.Colors.textPrimary)
                        .lineLimit(1)
                    Spacer(minLength: 0)
                }
                .padding(.leading, 6 + CGFloat(depth) * 14)
                .frame(height: 26)
                .background(
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .fill(isSelected ? DS.Colors.accentSubtle : (isHovered ? DS.Colors.surface2 : Color.clear))
                )
                .contentShape(Rectangle())
            }
            .buttonStyle(DottiePressableStyle())
            .pointerCursor()
            .onHover { isHovered = $0 }
            .contextMenu {
                Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([url]) }
                if isRoot, workspace.openedFolderURLs.contains(url) {
                    Button("Remove from the list") { workspace.removeFolder(url) }
                }
            }

            if isFolder && isExpanded {
                ForEach(DottieCodeWorkspace.children(of: url), id: \.path) { childURL in
                    HomeCodeTreeRow(url: childURL, title: childURL.lastPathComponent, depth: depth + 1, workspace: workspace)
                }
            }
        }
    }
}

/// A plain-text code view: monospaced, no smart quotes or autocorrect,
/// and light syntax colors redrawn as the user types.
struct DottieCodeTextView: NSViewRepresentable {
    @Binding var text: String
    let fileExtension: String

    func makeCoordinator() -> Coordinator {
        Coordinator(text: $text)
    }

    func makeNSView(context: Context) -> NSScrollView {
        let scrollView = NSTextView.scrollableTextView()
        guard let textView = scrollView.documentView as? NSTextView else { return scrollView }
        textView.delegate = context.coordinator
        textView.isRichText = false
        textView.allowsUndo = true
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.isAutomaticTextReplacementEnabled = false
        textView.isAutomaticSpellingCorrectionEnabled = false
        textView.isContinuousSpellCheckingEnabled = false
        textView.font = Coordinator.codeFont
        textView.textContainerInset = NSSize(width: 8, height: 8)
        textView.backgroundColor = .textBackgroundColor
        textView.string = text
        context.coordinator.highlight(textView, fileExtension: fileExtension)
        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        guard let textView = scrollView.documentView as? NSTextView else { return }
        context.coordinator.fileExtension = fileExtension
        // Only a change from outside (another file, a helper's edit)
        // replaces the text; typing already put it there.
        if textView.string != text {
            textView.string = text
            context.coordinator.highlight(textView, fileExtension: fileExtension)
        }
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        static let codeFont = NSFont.monospacedSystemFont(ofSize: 12, weight: .regular)
        private var text: Binding<String>
        var fileExtension = ""

        init(text: Binding<String>) {
            self.text = text
        }

        func textDidChange(_ notification: Notification) {
            guard let textView = notification.object as? NSTextView else { return }
            text.wrappedValue = textView.string
            highlight(textView, fileExtension: fileExtension)
        }

        private static let keywordPattern = "\\b(func|let|var|if|else|for|while|return|import|class|struct|enum|case|switch|default|guard|in|do|try|catch|throw|async|await|const|function|def|from|as|new|this|self|true|false|nil|null|None|True|False|public|private|static|extends|interface|type|export|break|continue|elif|lambda|with|yield|local|then|end|repeat|until|not|and|or)\\b"
        private static let stringPattern = "\"(\\\\.|[^\"\\\\])*\"|'(\\\\.|[^'\\\\])*'|`[^`]*`"
        private static let numberPattern = "\\b[0-9]+(\\.[0-9]+)?\\b"
        private static let lineCommentPattern = "(//|#|--)[^\\n]*"
        private static let blockCommentPattern = "/\\*[\\s\\S]*?\\*/"

        /// Keywords, strings, numbers and comments, in that order so a
        /// keyword inside a string or comment ends up colored as one.
        func highlight(_ textView: NSTextView, fileExtension: String) {
            guard let textStorage = textView.textStorage else { return }
            let fullRange = NSRange(location: 0, length: textStorage.length)
            // Very large files stay plain so typing stays quick.
            guard textStorage.length < 300_000 else { return }
            textStorage.beginEditing()
            textStorage.setAttributes([.font: Self.codeFont, .foregroundColor: NSColor.labelColor], range: fullRange)
            let isPlainText = ["txt", "md", "csv", "log", ""].contains(fileExtension.lowercased())
            if !isPlainText {
                color(Self.keywordPattern, NSColor(DS.Colors.accentText), in: textStorage)
                color(Self.numberPattern, NSColor(DS.Colors.warningText), in: textStorage)
                color(Self.stringPattern, NSColor(DS.Colors.success), in: textStorage)
                // "#" starts a comment in Python, shell and Ruby; "--" in Lua and SQL.
                let lineCommentPattern = ["swift", "js", "ts", "tsx", "jsx", "java", "c", "cpp", "h", "m", "go", "rs", "kt", "css", "scss"].contains(fileExtension.lowercased())
                    ? "//[^\\n]*"
                    : Self.lineCommentPattern
                color(lineCommentPattern, NSColor(DS.Colors.textTertiary), in: textStorage)
                color(Self.blockCommentPattern, NSColor(DS.Colors.textTertiary), in: textStorage)
            }
            textStorage.endEditing()
        }

        private func color(_ pattern: String, _ color: NSColor, in textStorage: NSTextStorage) {
            guard let expression = try? NSRegularExpression(pattern: pattern) else { return }
            let fullRange = NSRange(location: 0, length: textStorage.length)
            for match in expression.matches(in: textStorage.string, range: fullRange) {
                textStorage.addAttribute(.foregroundColor, value: color, range: match.range)
            }
        }
    }
}
