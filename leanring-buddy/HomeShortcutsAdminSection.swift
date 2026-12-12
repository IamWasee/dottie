//
//  HomeShortcutsAdminSection.swift
//  leanring-buddy
//
//  Home → Admin's keyboard shortcuts (Wasee, 2 Dec): Dottie asks for the
//  shortcuts of the apps and sites she sees most, and each one is added
//  with two boxes, a name and a record box. Clicking the record box logs
//  every key pressed (the keys go nowhere else meanwhile) until the tick
//  is clicked with the mouse. Each place's card lists its shortcuts with
//  Forget. Jev uses them as moves (DottieUserShortcuts).
//

import AppKit
import Combine
import SwiftUI

/// Logs the keys pressed in Dottie's own windows while recording, as key
/// combinations ("cmd+k", "g"), and swallows them so they don't type into
/// a box or run a menu command. Stopped by the tick (or Clear).
@MainActor
final class DottieKeySequenceRecorder: ObservableObject {
    @Published private(set) var isRecording = false
    @Published private(set) var keys: [String] = []
    private var localEventMonitor: Any?

    func start() {
        stop()
        keys = []
        isRecording = true
        localEventMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown]) { [weak self] event in
            guard let self else { return event }
            // Local monitors run on the main thread.
            let swallowsEvent = MainActor.assumeIsolated { self.note(event) }
            return swallowsEvent ? nil : event
        }
    }

    /// Logs one key press; true while recording, so the key goes nowhere else.
    private func note(_ event: NSEvent) -> Bool {
        guard isRecording else { return false }
        // A held key repeats: one press is one key.
        if event.isARepeat { return true }
        let modifiers = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        if let keyName = DottieUserShortcutPlan.keyName(keyCode: event.keyCode, characters: event.charactersIgnoringModifiers) {
            let combination = DottieUserShortcutPlan.combination(
                command: modifiers.contains(.command), control: modifiers.contains(.control),
                option: modifiers.contains(.option), shift: modifiers.contains(.shift), keyName: keyName
            )
            keys = DottieUserShortcutPlan.appending(combination, to: keys)
        }
        return true
    }

    /// Stops logging and keeps the keys.
    func stop() {
        isRecording = false
        if let localEventMonitor { NSEvent.removeMonitor(localEventMonitor) }
        localEventMonitor = nil
    }

    func clear() {
        stop()
        keys = []
    }
}

/// The two boxes and the tick for one new shortcut at a place.
struct DottieShortcutAdderRow: View {
    let placeKey: String
    let appName: String
    @ObservedObject private var userShortcuts = DottieUserShortcuts.shared
    @StateObject private var recorder = DottieKeySequenceRecorder()
    @State private var shortcutName = ""
    @State private var problemText = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                TextField("Name it (Bold, New message, Go to inbox)", text: $shortcutName)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 12))
                    .frame(minWidth: 160)
                recordBox
                if !recorder.keys.isEmpty {
                    Button {
                        recorder.clear()
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 12))
                            .foregroundColor(DS.Colors.textTertiary)
                    }
                    .buttonStyle(DottiePressableStyle())
                    .help("Clear the keys")
                    .pointerCursor()
                }
                Button {
                    finish()
                } label: {
                    Image(systemName: "checkmark")
                        .font(.system(size: 12, weight: .bold))
                        .frame(width: 26, height: 22)
                }
                .buttonStyle(DSPrimaryButtonStyle(isFullWidth: false))
                .help("Stop recording and save the shortcut")
                .pointerCursor()
            }
            if !problemText.isEmpty {
                Text(problemText)
                    .font(.system(size: 11))
                    .foregroundColor(DS.Colors.warningText)
            }
        }
        .onDisappear { recorder.stop() }
    }

    private var recordBox: some View {
        Button {
            problemText = ""
            recorder.start()
        } label: {
            HStack(spacing: 6) {
                Image(systemName: recorder.isRecording ? "record.circle.fill" : "keyboard")
                    .font(.system(size: 11))
                    .foregroundColor(recorder.isRecording ? DS.Colors.destructive : DS.Colors.textTertiary)
                Text(recordBoxText)
                    .font(.system(size: 12, design: recorder.keys.isEmpty ? .default : .monospaced))
                    .foregroundColor(recorder.keys.isEmpty ? DS.Colors.textTertiary : DS.Colors.textPrimary)
                    .lineLimit(1)
                Spacer(minLength: 4)
            }
            .padding(.horizontal, 8)
            .frame(minWidth: 190, minHeight: 24)
            .background(
                RoundedRectangle(cornerRadius: DS.CornerRadius.small, style: .continuous)
                    .fill(DS.Colors.surface2)
            )
            .overlay(
                RoundedRectangle(cornerRadius: DS.CornerRadius.small, style: .continuous)
                    .stroke(recorder.isRecording ? DS.Colors.destructive : DS.Colors.borderSubtle, lineWidth: recorder.isRecording ? 1 : 0.5)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(DottiePressableStyle())
        .help("Click, press the keys, then click the tick")
        .pointerCursor()
    }

    private var recordBoxText: String {
        if !recorder.keys.isEmpty { return DottieUserShortcutPlan.displayText(recorder.keys) }
        return recorder.isRecording ? "Press the keys…" : "Click to record keys"
    }

    private func finish() {
        recorder.stop()
        let trimmedName = shortcutName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedName.isEmpty else {
            problemText = "Give the shortcut a name."
            return
        }
        guard !recorder.keys.isEmpty else {
            problemText = "Click the record box and press the keys first."
            return
        }
        userShortcuts.add(name: trimmedName, keys: recorder.keys, placeKey: placeKey, appName: appName)
        shortcutName = ""
        problemText = ""
        recorder.clear()
    }
}

/// A place's shortcuts with Forget, and the boxes to add one.
struct DottiePlaceShortcutsList: View {
    let placeKey: String
    let appName: String
    @ObservedObject private var userShortcuts = DottieUserShortcuts.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(userShortcuts.shortcuts(forPlace: placeKey)) { shortcut in
                HStack(spacing: 8) {
                    Text(shortcut.name)
                        .font(.system(size: 12))
                        .foregroundColor(DS.Colors.textPrimary)
                    Text(DottieUserShortcutPlan.displayText(shortcut.keys))
                        .font(.system(size: 12, design: .monospaced))
                        .foregroundColor(DS.Colors.textSecondary)
                    if !DottieUserShortcutPlan.riskyWords(inName: shortcut.name).isEmpty {
                        Text("only when asked")
                            .font(.system(size: 10))
                            .foregroundColor(DS.Colors.warningText)
                    }
                    Spacer(minLength: 8)
                    Button("Forget") { userShortcuts.forget(shortcutID: shortcut.id) }
                        .buttonStyle(DSSecondaryButtonStyle(isFullWidth: false))
                        .pointerCursor()
                }
            }
            DottieShortcutAdderRow(placeKey: placeKey, appName: appName)
        }
    }
}

/// The dedicated section: Dottie's asks, and adding shortcuts for any app or site.
struct HomeShortcutsAdminSection: View {
    let knownPlaces: [DottieKnownPlace]
    @ObservedObject private var userShortcuts = DottieUserShortcuts.shared
    @ObservedObject private var appNotes = DottieAppNotes.shared
    @State private var typedPlaceName = ""
    @State private var chosenPlace: (placeKey: String, appName: String)?
    @State private var problemText = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Keyboard shortcuts")
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(DS.Colors.textPrimary)
            Text("Add the shortcuts you use in an app or site: name it, click the record box, press the keys, then click the tick. Dottie uses them there.")
                .font(.system(size: 11))
                .foregroundColor(DS.Colors.textTertiary)
                .fixedSize(horizontal: false, vertical: true)

            let placesToAsk = DottieUserShortcutPlan.placesToAskAbout(knownPlaces: knownPlaces, shortcuts: userShortcuts.shortcuts)
            ForEach(placesToAsk) { place in
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Image(systemName: "questionmark.bubble")
                        .font(.system(size: 11))
                        .foregroundColor(DS.Colors.accentText)
                    Text("Dottie asks: " + DottieUserShortcutPlan.askText(for: place))
                        .font(.system(size: 12))
                        .foregroundColor(DS.Colors.textPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 8)
                    Button("Add") {
                        chosenPlace = (place.placeKey, place.appName)
                        typedPlaceName = place.appName
                        problemText = ""
                    }
                    .buttonStyle(DSSecondaryButtonStyle(isFullWidth: false))
                    .pointerCursor()
                }
            }

            HStack(spacing: 8) {
                TextField("App or site (Notion, Gmail, mail.google.com)", text: $typedPlaceName)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 12))
                    .onSubmit { choosePlace() }
                Button("Choose") { choosePlace() }
                    .buttonStyle(DSSecondaryButtonStyle(isFullWidth: false))
                    .disabled(typedPlaceName.trimmingCharacters(in: .whitespaces).isEmpty)
                    .pointerCursor()
            }
            if !problemText.isEmpty {
                Text(problemText)
                    .font(.system(size: 11))
                    .foregroundColor(DS.Colors.warningText)
            }
            if let chosenPlace {
                Text("Shortcuts in \(chosenPlace.appName)")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(DS.Colors.textSecondary)
                DottiePlaceShortcutsList(placeKey: chosenPlace.placeKey, appName: chosenPlace.appName)
                    .id(chosenPlace.placeKey)
            }
        }
    }

    private func choosePlace() {
        guard let place = appNotes.place(forTypedName: typedPlaceName, knownPlaces: knownPlaces) else {
            problemText = "Dottie doesn't know that app. Type its name as it's installed, or the site's web address."
            return
        }
        chosenPlace = place
        problemText = ""
    }
}
