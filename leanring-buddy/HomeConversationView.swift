//
//  HomeConversationView.swift
//  leanring-buddy
//
//  Home → Conversation in the revamp's design (design step 3,
//  40-conversation.js): the saved exchanges in one 680 pt column with a
//  divider per day, the user's messages in grey bubbles on the right,
//  Dottie's beside her eyes with tags saying what she did, Copy and Delete
//  on hover, a friendly empty page with asks to try, and the composer with
//  picture, mic and send buttons.
//

import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct HomeConversationView: View {
    @ObservedObject var companionManager: CompanionManager
    @ObservedObject var conversationStore: ConversationStore
    @ObservedObject var shortcutMonitor: GlobalPushToTalkShortcutMonitor
    /// What Dottie holds of this conversation: the header's meter, and the
    /// line and dimming in the thread.
    @ObservedObject var contextWindow: DottieContextWindow
    @ObservedObject private var gettingStarted = DottieGettingStarted.shared
    @State private var typedMessage = ""
    /// How many of the newest messages the thread draws; "Show earlier
    /// messages" raises it.
    @State private var shownEntryCount = ConversationPageLayout.newestEntriesShownAtFirst
    /// Pictures waiting to go with the next message.
    @State private var attachedImages: [AttachedImage] = []
    @State private var isDropTargeted = false
    /// Catches ⌘V with a picture on the clipboard. The text field takes
    /// ⌘V for itself, so .onPasteCommand never sees pictures.
    @State private var pasteKeyMonitor: Any?
    @State private var isSearching = false
    @State private var searchText = ""
    @State private var isConfirmingClearHistory = false
    @FocusState private var isComposerFocused: Bool
    @FocusState private var isSearchFieldFocused: Bool

    /// The message column; wider windows keep it centred.
    static let messageColumnWidth: CGFloat = 820
    /// An invisible mark under the last message, so scrolling to the end
    /// shows all of it instead of stopping at its top.
    private static let bottomOfThreadID = "bottom-of-thread"

    private struct AttachedImage: Identifiable {
        let id = UUID()
        let data: Data
        let thumbnail: NSImage
    }

    var body: some View {
        VStack(spacing: 0) {
            pageHeader
            if gettingStarted.state?.isStripShown == true {
                HomeGettingStartedStrip(gettingStarted: gettingStarted, companionManager: companionManager)
            }
            if conversationStore.entries.isEmpty && isChecklistInThePage {
                ScrollView {
                    HomeGettingStartedChecklist(gettingStarted: gettingStarted, companionManager: companionManager)
                        .padding(.top, 72)
                        .padding(.bottom, 24)
                        .padding(.horizontal, 24)
                        .frame(maxWidth: .infinity)
                }
            } else if conversationStore.entries.isEmpty {
                emptyState
            } else {
                messageThread
            }
            composerArea
        }
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .stroke(DS.Colors.accent, lineWidth: 2)
                .padding(4)
                .opacity(isDropTargeted ? 1 : 0)
        )
        .onDrop(of: [.fileURL, .image], isTargeted: $isDropTargeted) { providers in
            loadImages(from: providers)
            return true
        }
        .onAppear(perform: startWatchingForPaste)
        .onDisappear(perform: stopWatchingForPaste)
        .confirmationDialog("Clear the whole conversation?", isPresented: $isConfirmingClearHistory) {
            Button("Clear conversation", role: .destructive) {
                withAnimation { companionManager.forgetWholeConversation() }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Every saved message goes from Home and from what Dottie remembers of this chat. Her other memories stay.")
        }
    }

    // MARK: Header

    private var pageHeader: some View {
        HomePageHeader(title: "Conversation") {
            HomeContextWindowMeterButton(contextWindow: contextWindow)
            if isSearching {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 11))
                        .foregroundColor(DS.Colors.textTertiary)
                    TextField("Search messages", text: $searchText)
                        .textFieldStyle(.plain)
                        .dottieTextStyle(.body)
                        .focused($isSearchFieldFocused)
                        .onExitCommand(perform: closeSearch)
                }
                .padding(.horizontal, 8)
                .frame(width: 220, height: 28)
                .background(RoundedRectangle(cornerRadius: DSRadius.small, style: .continuous).fill(DS.Colors.surface1))
                .overlay(RoundedRectangle(cornerRadius: DSRadius.small, style: .continuous).stroke(DS.Colors.borderSubtle, lineWidth: 1))
                DottieIconButton(systemImageName: "xmark", helpText: "Close search", action: closeSearch)
            } else {
                DottieIconButton(systemImageName: "magnifyingglass", helpText: "Search") {
                    isSearching = true
                    DispatchQueue.main.async { isSearchFieldFocused = true }
                }
            }
            Menu {
                gettingStartedMenuItems
                Button("Clear conversation…") { isConfirmingClearHistory = true }
                    .disabled(conversationStore.entries.isEmpty)
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundColor(DS.Colors.textSecondary)
                    .frame(width: 28, height: 28)
                    .contentShape(Rectangle())
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .help("More (clear history)")
            .pointerCursor()
        }
    }

    /// The full checklist; with only tomorrow's ask left it's the strip.
    private var isChecklistInThePage: Bool {
        guard let gettingStartedState = gettingStarted.state else { return false }
        return gettingStartedState.isChecklistShown && !gettingStartedState.isStripShown
    }

    @ViewBuilder
    private var gettingStartedMenuItems: some View {
        if let gettingStartedState = gettingStarted.state {
            if gettingStartedState.isHidden && !gettingStartedState.isFinished {
                Button("Show getting started") { withAnimation(DottieMotion.page) { gettingStarted.showAgain() } }
            }
            if gettingStartedState.isFinished, let job = gettingStartedState.job {
                let jobInSentence = DottieGettingStartedPlan.inSentence(job.name)
                if gettingStartedState.jobAsk == nil {
                    Button("Ask me to \(jobInSentence) every weekday") { gettingStarted.askAboutJobEveryWeekday() }
                } else {
                    Button("Stop asking me to \(jobInSentence)") { gettingStarted.stopAskingAboutJob() }
                }
            }
            if gettingStartedState.calendarAsk != nil {
                Button("Stop showing my calendar") { gettingStarted.stopShowingCalendar() }
            }
        }
    }

    private func closeSearch() {
        searchText = ""
        isSearching = false
    }

    // MARK: Messages

    private var entriesToDraw: (entries: [ConversationEntry], hiddenEarlierCount: Int) {
        ConversationPageLayout.entriesToDraw(conversationStore.entries, matching: searchText, shownCount: shownEntryCount)
    }

    /// The messages Dottie holds word for word right now.
    private var rememberedEntryIDs: Set<UUID> {
        Set(contextWindow.requestWindow.exchanges.map(\.id))
    }

    private var firstRememberedEntryID: UUID? {
        DottieContextWindowPlan.firstRememberedEntryID(window: contextWindow.requestWindow, entries: conversationStore.entries)
    }

    private var messageThread: some View {
        ScrollViewReader { scrollProxy in
            let rememberedIDs = rememberedEntryIDs
            let firstRememberedID = firstRememberedEntryID
            let drawnEntries = entriesToDraw
            let shownEntries = drawnEntries.entries
            ScrollView {
                VStack(spacing: 0) {
                    VStack(alignment: .leading, spacing: 22) {
                        if drawnEntries.hiddenEarlierCount > 0 {
                            DottieKitButton(title: "Show earlier messages", systemImageName: "arrow.up", kind: .plain) {
                                shownEntryCount += ConversationPageLayout.earlierEntriesShownPerClick
                            }
                            .frame(maxWidth: .infinity)
                        }
                        if shownEntries.isEmpty {
                            Text("No messages match \u{201C}\(searchText)\u{201D}")
                                .dottieTextStyle(.body)
                                .foregroundColor(DS.Colors.textTertiary)
                                .frame(maxWidth: .infinity)
                                .padding(.top, 40)
                        }
                        ForEach(ConversationPageLayout.entriesGroupedByDay(shownEntries)) { dayOfEntries in
                            Text(ConversationPageLayout.dayDividerTitle(for: dayOfEntries.dayStart, now: Date()))
                                .dottieTextStyle(.captionEmphasised)
                                .foregroundColor(DS.Colors.textTertiary)
                                .frame(maxWidth: .infinity)
                            ForEach(dayOfEntries.entries) { entry in
                                if searchText.isEmpty && entry.id == firstRememberedID {
                                    HomeContextWindowStartLine()
                                        .transition(.opacity)
                                }
                                HomeConversationEntryView(
                                    entry: entry,
                                    imageFolderURL: companionManager.imageMemory.folderURL,
                                    onDelete: {
                                        withAnimation { companionManager.forgetConversationEntry(entry.id) }
                                    }
                                )
                                // Redrawn only when the message itself changed, not on every
                                // change elsewhere on the page.
                                .equatable()
                                // Messages Dottie holds only as a summary, or not at all, are dimmed.
                                .opacity(rememberedIDs.contains(entry.id) ? 1 : 0.5)
                                .animation(DottieMotion.page, value: rememberedIDs.contains(entry.id))
                                .id(entry.id)
                                // A new message rises in from the composer; a deleted one fades away.
                                .transition(.asymmetric(
                                    insertion: .opacity.combined(with: .offset(y: 14)),
                                    removal: .opacity.combined(with: .scale(scale: 0.97))
                                ))
                            }
                        }
                        if isChecklistInThePage && searchText.isEmpty {
                            HomeGettingStartedChecklist(gettingStarted: gettingStarted, companionManager: companionManager)
                                .padding(.top, 8)
                                .frame(maxWidth: .infinity)
                        }
                    }
                    .animation(DottieMotion.appear, value: shownEntries.count)
                    .frame(maxWidth: Self.messageColumnWidth)
                    .padding(.top, 20)
                    .padding(.bottom, 16)
                    .padding(.horizontal, 24)
                    .frame(maxWidth: .infinity)
                    Color.clear
                        .frame(height: 1)
                        .id(Self.bottomOfThreadID)
                }
            }
            .defaultScrollAnchor(.bottom)
            .onAppear {
                scrollToBottom(using: scrollProxy, animated: false)
            }
            .onChange(of: conversationStore.entries.count) { _, _ in
                guard searchText.isEmpty else { return }
                scrollToBottom(using: scrollProxy, animated: true)
            }
            .onChange(of: gettingStarted.state?.stepsDone) { _, _ in
                // The next step opens at the end of the thread.
                guard searchText.isEmpty else { return }
                scrollToBottom(using: scrollProxy, animated: true)
            }
            .onChange(of: conversationStore.entries.last?.clickyText) { _, _ in
                // An answer that grows as it streams keeps its end in view.
                guard searchText.isEmpty else { return }
                scrollToBottom(using: scrollProxy, animated: false)
            }
        }
    }

    /// Scrolls to the very end once the newest message has its real
    /// height (the lazy list only knows estimates until it's laid out).
    private func scrollToBottom(using scrollProxy: ScrollViewProxy, animated: Bool) {
        DispatchQueue.main.async {
            if animated {
                withAnimation(DottieMotion.page) {
                    scrollProxy.scrollTo(Self.bottomOfThreadID, anchor: .bottom)
                }
            } else {
                scrollProxy.scrollTo(Self.bottomOfThreadID, anchor: .bottom)
            }
        }
    }

    // MARK: Empty page

    /// Asks the empty page offers; picking one puts it in the composer to
    /// send or change, so nothing runs by accident.
    static let suggestedAsks: [(systemImageName: String, askText: String)] = [
        ("calendar", "What\u{2019}s on my calendar today?"),
        ("arrow.up.forward.app", "Open Notes and start a shopping list"),
        ("record.circle", "Watch me add a patient in OpenEMR")
    ]

    private var emptyState: some View {
        VStack(spacing: 12) {
            Spacer()
            DottieEyesBadge(size: 64, cornerRadius: 18)
            Text("Hi, I\u{2019}m Dottie")
                .dottieTextStyle(.title3)
                .foregroundColor(DS.Colors.textPrimary)
            VStack(spacing: 8) {
                ForEach(Array(Self.suggestedAsks.enumerated()), id: \.element.askText) { order, suggestedAsk in
                    HomeConversationSuggestedAskButton(systemImageName: suggestedAsk.systemImageName, askText: suggestedAsk.askText) {
                        typedMessage = suggestedAsk.askText
                        isComposerFocused = true
                    }
                    .dottieAppear(order: order + 1)
                }
            }
            .padding(.top, 12)
            Spacer()
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 40)
    }

    // MARK: Composer

    private var canSend: Bool {
        !typedMessage.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !attachedImages.isEmpty
    }

    private var isListeningFromMicButton: Bool {
        companionManager.isTalkingFromMicButton && companionManager.voiceState == .listening
    }

    private var composerArea: some View {
        VStack(spacing: 12) {
            if !attachedImages.isEmpty {
                attachedImagesRow
            }
            HStack(spacing: 6) {
                DottieIconButton(systemImageName: "photo", helpText: "Add a picture (or drop or paste one)", action: pickImages)
                TextField(attachedImages.isEmpty ? "Ask Dottie" : "What is it?", text: $typedMessage)
                    .textFieldStyle(.plain)
                    .dottieTextStyle(.body)
                    .foregroundColor(DS.Colors.textPrimary)
                    .focused($isComposerFocused)
                    .onSubmit(sendTypedMessage)
                micButton
                sendButton
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 10)
            .frame(minHeight: 52)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(DS.Colors.background))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(DS.Colors.borderStrong, lineWidth: 1))
            .onPasteCommand(of: [.image, .fileURL]) { providers in
                loadImages(from: providers)
            }
            if isListeningFromMicButton {
                Text("Listening\u{2026} tap the mic again to send")
                    .dottieTextStyle(.caption)
                    .foregroundColor(DS.Colors.textTertiary)
            }
        }
        .frame(maxWidth: Self.messageColumnWidth)
        .padding(.horizontal, 24)
        .padding(.top, 10)
        .padding(.bottom, 12)
        .frame(maxWidth: .infinity)
    }

    private var attachedImagesRow: some View {
        VStack(alignment: .leading, spacing: 6) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(attachedImages) { attachedImage in
                        Image(nsImage: attachedImage.thumbnail)
                            .resizable()
                            .aspectRatio(contentMode: .fill)
                            .frame(width: 56, height: 56)
                            .clipShape(RoundedRectangle(cornerRadius: DSRadius.medium, style: .continuous))
                            .overlay(alignment: .topTrailing) {
                                Button {
                                    attachedImages.removeAll { $0.id == attachedImage.id }
                                } label: {
                                    Image(systemName: "xmark.circle.fill")
                                        .font(.system(size: 14))
                                        .foregroundColor(.white)
                                        .background(Circle().fill(Color.black.opacity(0.6)))
                                }
                                .buttonStyle(DottiePressableStyle())
                                .pointerCursor()
                                .help("Take this picture off")
                                .offset(x: 5, y: -5)
                            }
                    }
                }
                .padding(.top, 6)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var micButton: some View {
        Button {
            companionManager.toggleTalkingFromMicButton()
        } label: {
            Image(systemName: isListeningFromMicButton ? "mic.fill" : "mic")
                .font(.system(size: 13, weight: .medium))
                .foregroundColor(isListeningFromMicButton ? .white : DS.Colors.textSecondary)
                .frame(width: 28, height: 28)
                .background(
                    RoundedRectangle(cornerRadius: DSRadius.small, style: .continuous)
                        .fill(isListeningFromMicButton ? DS.Colors.accent : Color.clear)
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(DottiePressableStyle())
        .pointerCursor()
        .help(isListeningFromMicButton ? "Send what you said" : "Talk (or hold \(shortcutMonitor.talkHotkey.displayText))")
        .accessibilityLabel(isListeningFromMicButton ? "Stop talking" : "Talk")
    }

    private var sendButton: some View {
        Button(action: sendTypedMessage) {
            Image(systemName: "arrow.up")
                .font(.system(size: 13, weight: .bold))
                .foregroundColor(.white)
                .frame(width: 28, height: 28)
                .background(Circle().fill(DS.Colors.accent.opacity(canSend ? 1 : 0.35)))
        }
        .buttonStyle(DottiePressableStyle())
        .pointerCursor(isEnabled: canSend)
        .disabled(!canSend)
        .help("Send")
        .accessibilityLabel("Send")
    }

    private func sendTypedMessage() {
        let messageText = typedMessage.trimmingCharacters(in: .whitespacesAndNewlines)
        guard canSend else { return }
        let imageDataList = attachedImages.map(\.data)
        typedMessage = ""
        attachedImages = []
        companionManager.sendTypedMessage(messageText, imageDataList: imageDataList)
    }

    // MARK: Pictures

    private func startWatchingForPaste() {
        guard pasteKeyMonitor == nil else { return }
        pasteKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            let modifiers = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
            guard modifiers == .command,
                  event.charactersIgnoringModifiers?.lowercased() == "v",
                  event.window?.isKeyWindow == true,
                  !(event.window is NSPanel) else { return event }
            let pastedImages = Self.imagesOnClipboard()
            guard !pastedImages.isEmpty else { return event }
            pastedImages.forEach(attach)
            return nil
        }
    }

    private func stopWatchingForPaste() {
        if let pasteKeyMonitor { NSEvent.removeMonitor(pasteKeyMonitor) }
        pasteKeyMonitor = nil
    }

    /// Picture files copied in Finder, or picture data (a screenshot or an
    /// image copied from a web page).
    private static func imagesOnClipboard() -> [Data] {
        let pasteboard = NSPasteboard.general
        let fileURLs = pasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
        let imageFiles = fileURLs.compactMap { url -> Data? in
            guard let data = try? Data(contentsOf: url), NSImage(data: data) != nil else { return nil }
            return data
        }
        if !imageFiles.isEmpty { return imageFiles }
        for imageType in [NSPasteboard.PasteboardType.png, .tiff, NSPasteboard.PasteboardType("public.jpeg")] {
            if let data = pasteboard.data(forType: imageType), NSImage(data: data) != nil { return [data] }
        }
        if let image = NSImage(pasteboard: pasteboard), let tiffData = image.tiffRepresentation {
            return [tiffData]
        }
        return []
    }

    private func pickImages() {
        let openPanel = NSOpenPanel()
        openPanel.allowedContentTypes = [.image]
        openPanel.allowsMultipleSelection = true
        openPanel.canChooseDirectories = false
        openPanel.message = "Pick pictures for Dottie to remember"
        guard openPanel.runModal() == .OK else { return }
        for url in openPanel.urls {
            if let data = try? Data(contentsOf: url) { attach(data) }
        }
    }

    /// Dropped or pasted pictures: image files, or image data (a screenshot
    /// copied to the clipboard).
    private func loadImages(from providers: [NSItemProvider]) {
        for provider in providers {
            if provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
                _ = provider.loadObject(ofClass: URL.self) { url, _ in
                    guard let url, let data = try? Data(contentsOf: url), NSImage(data: data) != nil else { return }
                    DispatchQueue.main.async { attach(data) }
                }
            } else if provider.hasItemConformingToTypeIdentifier(UTType.image.identifier) {
                provider.loadDataRepresentation(forTypeIdentifier: UTType.image.identifier) { data, _ in
                    guard let data else { return }
                    DispatchQueue.main.async { attach(data) }
                }
            }
        }
    }

    private func attach(_ data: Data) {
        guard let thumbnail = NSImage(data: data), attachedImages.count < 6 else { return }
        attachedImages.append(AttachedImage(data: data, thumbnail: thumbnail))
    }
}

// MARK: - One exchange

/// One saved exchange: the user's bubble (with any pictures) on the right
/// and Dottie's answer beside her eyes, with its tags and code rows.
private struct HomeConversationEntryView: View, Equatable {
    /// Lines CompanionManager records in parentheses when Dottie starts a
    /// turn herself (speakWhenFree, startLiveTextTurn).
    static func isDottieOwnTrigger(_ userText: String) -> Bool {
        userText.count > 2 && userText.hasPrefix("(") && userText.hasSuffix(")")
    }

    let entry: ConversationEntry
    let imageFolderURL: URL
    let onDelete: () -> Void

    /// The delete action always forgets this same entry, so two views of the
    /// same message are the same view.
    static func == (left: HomeConversationEntryView, right: HomeConversationEntryView) -> Bool {
        left.entry == right.entry && left.imageFolderURL == right.imageFolderURL
    }

    private var timeText: String {
        entry.createdAt.formatted(date: .omitted, time: .shortened)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            if Self.isDottieOwnTrigger(entry.userText) {
                // "(brain: …)", "(done: …)", "(job asks: …)": Dottie spoke up
                // on her own; the user didn't say this.
                Text(String(entry.userText.dropFirst().dropLast()))
                    .dottieTextStyle(.caption)
                    .italic()
                    .foregroundColor(DS.Colors.textTertiary)
                    .textSelection(.enabled)
                    .padding(.leading, 44)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else if !entry.userText.isEmpty || !(entry.imageFileNames ?? []).isEmpty {
                userMessage
            }
            if !entry.clickyText.isEmpty {
                HomeConversationDottieMessage(
                    messageText: entry.clickyText,
                    actionTags: entry.actionTags ?? [],
                    onDelete: onDelete
                )
            }
        }
        .contextMenu {
            Button("Copy") {
                DottieClipboardTools.copy(entry.clickyText.isEmpty ? entry.userText : entry.clickyText)
            }
            Button("Delete", role: .destructive, action: onDelete)
        }
    }

    private var userMessage: some View {
        VStack(alignment: .trailing, spacing: 4) {
            if let imageFileNames = entry.imageFileNames, !imageFileNames.isEmpty {
                HStack(spacing: 6) {
                    ForEach(imageFileNames, id: \.self) { fileName in
                        if let image = DottieThumbnailCache.thumbnail(of: imageFolderURL.appendingPathComponent(fileName), maximumPixelSize: 440) {
                            Image(nsImage: image)
                                .resizable()
                                .aspectRatio(contentMode: .fill)
                                .frame(width: 220, height: 124)
                                .clipShape(RoundedRectangle(cornerRadius: DSRadius.large, style: .continuous))
                                .overlay(
                                    RoundedRectangle(cornerRadius: DSRadius.large, style: .continuous)
                                        .stroke(DS.Colors.borderSubtle, lineWidth: 1)
                                )
                        }
                    }
                }
            }
            if !entry.userText.isEmpty {
                Text(entry.userText)
                    .dottieTextStyle(.body)
                    .foregroundColor(DS.Colors.textPrimary)
                    .textSelection(.enabled)
                    .frame(maxWidth: 420, alignment: .leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 9)
                    .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(DS.Colors.surface2))
            }
            Text(ConversationPageLayout.metaLine(inputKind: entry.inputKind, timeText: timeText))
                .dottieTextStyle(.caption)
                .foregroundColor(DS.Colors.textTertiary)
        }
        .padding(.leading, 60)
        .frame(maxWidth: .infinity, alignment: .trailing)
        // With no answer to hold the hover buttons, the user's message keeps them.
        .modifier(DeletableWhenAlone(isAlone: entry.clickyText.isEmpty, copyText: entry.userText, onDelete: onDelete))
    }
}

/// The hover trash button for a message that has no answer under it.
private struct DeletableWhenAlone: ViewModifier {
    let isAlone: Bool
    let copyText: String
    let onDelete: () -> Void

    func body(content: Content) -> some View {
        if isAlone {
            content.deletableRow(copyText: copyText, onDelete: onDelete)
        } else {
            content
        }
    }
}

/// Dottie's answer: her eyes, the words, what she did as tags, any code
/// with a Copy button, and Copy / Delete on hover over a light grey row.
private struct HomeConversationDottieMessage: View {
    let messageText: String
    let actionTags: [ConversationActionTag]
    let onDelete: () -> Void
    @State private var isHovered = false

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            DottieEyesBadge(size: 24, cornerRadius: 7)
            VStack(alignment: .leading, spacing: 8) {
                Text(ConversationMarkdown.attributedText(from: messageText))
                    .dottieTextStyle(.body)
                    .foregroundColor(DS.Colors.textPrimary)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if !actionTags.isEmpty {
                    HStack(spacing: 6) {
                        ForEach(actionTags, id: \.self) { actionTag in
                            DottieActionTag(title: actionTag.title, systemImageName: actionTag.systemImageName)
                        }
                    }
                }
                // Commands and code in the answer, each with a Copy button.
                ForEach(DottieMathText.codeSnippets(in: messageText), id: \.self) { codeSnippet in
                    HomeCopyableCodeRow(code: codeSnippet)
                }
            }
            hoverActions
                .opacity(isHovered ? 1 : 0)
                .allowsHitTesting(isHovered)
        }
        .padding(8)
        .background(
            RoundedRectangle(cornerRadius: DSRadius.large, style: .continuous)
                .fill(isHovered ? DS.Colors.surface1 : Color.clear)
        )
        .onHover { hovering in isHovered = hovering }
    }

    private var hoverActions: some View {
        HStack(spacing: 0) {
            DottieIconButton(systemImageName: "doc.on.doc", helpText: "Copy") {
                DottieClipboardTools.copy(messageText)
            }
            DottieIconButton(systemImageName: "trash", helpText: "Delete message", action: onDelete)
        }
        .padding(2)
        .background(RoundedRectangle(cornerRadius: DSRadius.medium, style: .continuous).fill(DS.Colors.background))
        .overlay(RoundedRectangle(cornerRadius: DSRadius.medium, style: .continuous).stroke(DS.Colors.borderSubtle, lineWidth: 1))
    }
}

/// One of the empty page's asks to try: an icon and the words in a
/// rounded outline that fills light grey on hover.
private struct HomeConversationSuggestedAskButton: View {
    let systemImageName: String
    let askText: String
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: systemImageName)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundColor(DS.Colors.accentText)
                    .frame(width: 16, height: 16)
                Text(askText)
                    .dottieTextStyle(.body)
                    .foregroundColor(DS.Colors.textPrimary)
            }
            .padding(.leading, 12)
            .padding(.trailing, 14)
            .padding(.vertical, 8)
            .background(
                RoundedRectangle(cornerRadius: DSRadius.large, style: .continuous)
                    .fill(isHovered ? DS.Colors.surface1 : Color.clear)
            )
            .overlay(
                RoundedRectangle(cornerRadius: DSRadius.large, style: .continuous)
                    .stroke(DS.Colors.borderSubtle, lineWidth: 1)
            )
            .contentShape(RoundedRectangle(cornerRadius: DSRadius.large, style: .continuous))
        }
        .buttonStyle(DottiePressableStyle())
        .onHover { hovering in isHovered = hovering }
        .pointerCursor()
        .help("Put this ask in the box below")
    }
}

/// One command or piece of code from an answer, with a Copy button.
struct HomeCopyableCodeRow: View {
    let code: String
    @State private var wasJustCopied = false

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            ScrollView(.horizontal, showsIndicators: false) {
                Text(verbatim: code)
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundColor(DS.Colors.textPrimary)
                    .textSelection(.enabled)
                    .fixedSize()
            }
            Button {
                DottieClipboardTools.copy(code)
                wasJustCopied = true
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { wasJustCopied = false }
            } label: {
                Label(wasJustCopied ? "Copied" : "Copy", systemImage: wasJustCopied ? "checkmark" : "doc.on.doc")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundColor(DS.Colors.textSecondary)
                    // The copy icon turns into a tick and back.
                    .contentTransition(.symbolEffect(.replace))
                    .animation(DottieMotion.selection, value: wasJustCopied)
            }
            .buttonStyle(DottiePressableStyle())
            .pointerCursor()
            .help("Copy to the clipboard")
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(DS.Colors.textPrimary.opacity(0.06)))
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
