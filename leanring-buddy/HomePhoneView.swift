//
//  HomePhoneView.swift
//  leanring-buddy
//
//  Home → Phone in the revamp's design (94b-more-you.js: phonePairedPage,
//  phonePairingPage): text Dottie from anywhere with Telegram. Connect pairs the
//  phone in one tap through Dottie's own bot (scan the QR code or open the
//  link, then Start); the user's own bot stays as an advanced option. Also
//  shows the latest messages.
//

import AppKit
import CoreImage.CIFilterBuiltins
import SwiftUI

struct HomePhoneView: View {
    @ObservedObject var phoneBridge: DottiePhoneBridge
    @ObservedObject private var awayMode = DottieAwayMode.shared
    @State private var tokenText = ""
    @State private var errorText: String?
    @State private var isConnecting = false
    @State private var isConnectingOwnBot = false
    @State private var ownBotErrorText: String?
    @State private var isShowingOwnBotSetup = false

    var body: some View {
        VStack(spacing: 0) {
            HomePageHeader(title: "Phone")
            HomeMorePageColumn(contentWidth: 640) {
                if !phoneBridge.isConnected {
                    HomeMoreIntro(text: "Text Dottie from your phone with Telegram. Only your paired phone can use it, and the Mac has to be awake with Dottie running.")
                    connectCard
                    DottieKitButton(
                        title: isShowingOwnBotSetup ? "Hide my own Telegram bot" : "Use my own Telegram bot instead",
                        kind: .plain
                    ) {
                        withAnimation(.easeOut(duration: 0.2)) { isShowingOwnBotSetup.toggle() }
                    }
                    if isShowingOwnBotSetup {
                        ownBotSetupCard
                    }
                } else if phoneBridge.pairedChatID == nil, phoneBridge.usesDottieBot {
                    HomeMoreIntro(text: "Text Dottie from your phone with Telegram. Only your paired phone can use it, and the Mac has to be awake with Dottie running.")
                    pairingCard
                        .task { await phoneBridge.refreshPairingLinkIfOld() }
                    DottieKitButton(title: "Cancel", kind: .plain) { phoneBridge.disconnect() }
                } else if phoneBridge.pairedChatID == nil {
                    HomeMoreIntro(text: "Text Dottie from your phone with Telegram, through your own bot.")
                    ownBotPairingCard
                } else {
                    HomeMoreIntro(text: "Text Dottie from your phone with Telegram. A helper called Phone does the job on this Mac and texts you back.")
                    pairedGroup
                    awayGroup
                    latestMessages
                }
            }
        }
    }

    // MARK: - Not connected

    private var connectCard: some View {
        HomeMoreCard(cornerRadius: 12, padding: EdgeInsets(top: 20, leading: 20, bottom: 20, trailing: 20)) {
            HStack(spacing: 16) {
                HomeMoreIconTile(systemImageName: "iphone", size: 44, colourFamily: DotPalette.sky)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Connect your phone")
                        .dottieTextStyle(.headline)
                        .foregroundColor(DS.Colors.textPrimary)
                    Text("Dottie shows a code, you scan it and tap Start in Telegram. No bot to make, nothing to copy. Needs Telegram on your phone (free).")
                        .dottieTextStyle(.caption)
                        .foregroundColor(DS.Colors.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                    if let errorText {
                        Text(errorText)
                            .dottieTextStyle(.caption)
                            .foregroundColor(DS.Colors.warningText)
                    }
                }
                Spacer(minLength: 8)
                DottieKitButton(title: isConnecting ? "Connecting\u{2026}" : "Connect", kind: .primary) {
                    isConnecting = true
                    Task {
                        errorText = await phoneBridge.connectWithDottieBot()
                        isConnecting = false
                    }
                }
                .keyboardShortcut(.defaultAction)
                .disabled(isConnecting)
            }
        }
    }

    // MARK: - Pairing

    /// The code and three steps (phonePairingPage's "Telegram pairing").
    private var pairingCard: some View {
        HomeMoreCard(cornerRadius: 12, padding: EdgeInsets(top: 20, leading: 20, bottom: 20, trailing: 20)) {
            HStack(alignment: .top, spacing: 24) {
                ZStack {
                    RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.white)
                    if let pairingLink = phoneBridge.pairingLink, let qrImage = Self.qrCodeImage(for: pairingLink.absoluteString) {
                        Image(nsImage: qrImage)
                            .interpolation(.none)
                            .resizable()
                            .frame(width: 144, height: 144)
                    } else {
                        ProgressView().controlSize(.small)
                    }
                }
                .frame(width: 168, height: 168)
                VStack(alignment: .leading, spacing: 10) {
                    pairingStep("1", "Point your phone\u{2019}s camera at the code")
                    pairingStep("2", "Open it in Telegram")
                    pairingStep("3", "Tap Start. That\u{2019}s all.")
                    if let pairingLink = phoneBridge.pairingLink {
                        HStack(spacing: 8) {
                            DottieKitButton(title: "Copy link", systemImageName: "doc.on.doc", kind: .secondary) {
                                NSPasteboard.general.clearContents()
                                NSPasteboard.general.setString(pairingLink.absoluteString, forType: .string)
                            }
                            DottieKitButton(title: "Open Telegram on this Mac", systemImageName: "arrow.up.right.square", kind: .plain) {
                                NSWorkspace.shared.open(pairingLink)
                            }
                        }
                        .padding(.top, 6)
                        HStack(spacing: 6) {
                            ProgressView().controlSize(.mini)
                            Text("Waiting for your phone · the code works for 15 minutes")
                                .dottieTextStyle(.caption)
                                .foregroundColor(DS.Colors.textSecondary)
                            DottieKitButton(title: "New code", kind: .plain) {
                                Task { await phoneBridge.refreshPairingLinkIfOld(force: true) }
                            }
                        }
                    } else {
                        Text(phoneBridge.statusText.isEmpty ? "Getting a code\u{2026}" : phoneBridge.statusText)
                            .dottieTextStyle(.caption)
                            .foregroundColor(DS.Colors.textTertiary)
                        DottieKitButton(title: "Try again", kind: .secondary) {
                            Task { await phoneBridge.refreshPairingLinkIfOld(force: true) }
                        }
                    }
                }
            }
        }
    }

    private func pairingStep(_ number: String, _ text: String) -> some View {
        HStack(spacing: 8) {
            Text(number)
                .dottieTextStyle(.captionEmphasised)
                .foregroundColor(DS.Colors.textSecondary)
                .frame(width: 20, height: 20)
                .background(Circle().fill(DS.Colors.surface3))
            Text(text)
                .dottieTextStyle(.body)
                .foregroundColor(DS.Colors.textPrimary)
        }
    }

    /// The user's own bot: send it the code to pair.
    private var ownBotPairingCard: some View {
        HomeMoreCard(cornerRadius: 12, padding: EdgeInsets(top: 20, leading: 20, bottom: 20, trailing: 20)) {
            VStack(alignment: .leading, spacing: 10) {
                Text("Open your bot\(phoneBridge.botUsername.map { " @\($0)" } ?? "") in Telegram and send it this code:")
                    .dottieTextStyle(.body)
                    .foregroundColor(DS.Colors.textSecondary)
                Text(phoneBridge.pairingCode)
                    .font(.system(size: 28, weight: .bold, design: .monospaced))
                    .foregroundColor(DS.Colors.textPrimary)
                    .textSelection(.enabled)
                HStack(spacing: 8) {
                    if let botUsername = phoneBridge.botUsername, let botURL = URL(string: "https://t.me/\(botUsername)") {
                        DottieKitButton(title: "Open @\(botUsername)", kind: .secondary) { NSWorkspace.shared.open(botURL) }
                    }
                    Spacer()
                    DottieKitButton(title: "Disconnect bot", kind: .destructive) { phoneBridge.disconnect() }
                }
            }
        }
    }

    // MARK: - Paired

    private var pairedGroup: some View {
        let lastMessageAt = phoneBridge.log.last?.date
        return HomeMoreGroup {
            HomeMoreRow(
                title: "Your phone",
                subtitle: HomeMorePagesPlan.pairedPhoneSubtitle(lastMessageAt: lastMessageAt, now: Date()),
                leading: { HomeMoreIconTile(systemImageName: "iphone", size: 36, colourFamily: DotPalette.sky) },
                trailing: {
                    Menu {
                        Button("Send a test message") {
                            Task { await phoneBridge.send("Hi from your Mac! 👋") }
                        }
                        Button(phoneBridge.usesDottieBot ? "Disconnect" : "Disconnect bot", role: .destructive) {
                            phoneBridge.disconnect()
                        }
                    } label: {
                        Image(systemName: "ellipsis")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundColor(DS.Colors.textSecondary)
                            .frame(width: 28, height: 28)
                    }
                    .menuStyle(.borderlessButton)
                    .menuIndicator(.hidden)
                    .fixedSize()
                    .pointerCursor()
                    DottieKitButton(title: "Unpair", kind: .secondary) { phoneBridge.unpair() }
                }
            )
        }
    }

    private var awayGroup: some View {
        HomeMoreGroup(title: "While you\u{2019}re away") {
            HomeMoreRow(
                title: "Away mode",
                subtitle: "Questions and risky clicks (pay, send, post, delete) come to your phone with Allow and Deny. Results, and a screenshot when a job fails, are texted to you.",
                trailing: {
                    DottieToggle(
                        isOn: Binding(get: { awayMode.isAway }, set: { _ = awayMode.setAway($0, from: "Home") }),
                        accessibilityTitle: "Away mode"
                    )
                }
            )
        }
    }

    /// The latest messages as chat bubbles: yours on the right in the
    /// accent, Dottie's on the left.
    @ViewBuilder
    private var latestMessages: some View {
        if !phoneBridge.log.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Text("Latest messages")
                    .dottieTextStyle(.bodyEmphasised)
                    .foregroundColor(DS.Colors.textPrimary)
                ForEach(phoneBridge.log.suffix(20)) { entry in
                    HStack(alignment: .bottom, spacing: 8) {
                        if entry.isFromPhone { Spacer(minLength: 60) }
                        Text(entry.text)
                            .dottieTextStyle(.body)
                            .foregroundColor(entry.isFromPhone ? .white : DS.Colors.textPrimary)
                            .lineLimit(6)
                            .textSelection(.enabled)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 7)
                            .background(
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .fill(entry.isFromPhone ? DS.Colors.accent : DS.Colors.surface2)
                            )
                        Text(entry.date.formatted(date: .omitted, time: .shortened))
                            .dottieTextStyle(.caption)
                            .foregroundColor(DS.Colors.textTertiary)
                        if !entry.isFromPhone { Spacer(minLength: 60) }
                    }
                }
            }
        }
    }

    // MARK: - Own bot

    /// The advanced way: the user's own bot made with @BotFather.
    private var ownBotSetupCard: some View {
        HomeMoreCard {
            VStack(alignment: .leading, spacing: 10) {
                Text("Your own bot (about two minutes)")
                    .dottieTextStyle(.bodyEmphasised)
                    .foregroundColor(DS.Colors.textPrimary)
                step(1, "On your phone, open Telegram and message @BotFather.")
                step(2, "Send /newbot, give it any name, then a username ending in \u{201C}bot\u{201D}.")
                step(3, "BotFather replies with a token like 123456:ABC-DEF\u{2026}. Paste it here.")
                HStack(spacing: 8) {
                    SecureField("Bot token", text: $tokenText)
                        .textFieldStyle(HomeMoreFieldStyle())
                    DottieKitButton(title: isConnectingOwnBot ? "Connecting\u{2026}" : "Connect", kind: .primary) {
                        isConnectingOwnBot = true
                        Task {
                            ownBotErrorText = await phoneBridge.connect(token: tokenText)
                            isConnectingOwnBot = false
                            if ownBotErrorText == nil { tokenText = "" }
                        }
                    }
                    .disabled(tokenText.isEmpty || isConnectingOwnBot)
                }
                if let ownBotErrorText {
                    Text(ownBotErrorText)
                        .dottieTextStyle(.caption)
                        .foregroundColor(DS.Colors.warningText)
                }
                if let botFatherURL = URL(string: "https://t.me/BotFather") {
                    DottieKitButton(title: "Open BotFather", systemImageName: "arrow.up.right.square", kind: .plain) {
                        NSWorkspace.shared.open(botFatherURL)
                    }
                }
            }
        }
    }

    /// A crisp QR code for the pairing link (drawn without smoothing).
    static func qrCodeImage(for text: String) -> NSImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(text.utf8)
        filter.correctionLevel = "M"
        guard let outputImage = filter.outputImage else { return nil }
        let scaledImage = outputImage.transformed(by: CGAffineTransform(scaleX: 8, y: 8))
        guard let cgImage = CIContext().createCGImage(scaledImage, from: scaledImage.extent) else { return nil }
        return NSImage(cgImage: cgImage, size: NSSize(width: scaledImage.extent.width, height: scaledImage.extent.height))
    }

    private func step(_ number: Int, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Text("\(number)")
                .dottieTextStyle(.captionEmphasised)
                .foregroundColor(DS.Colors.textSecondary)
                .frame(width: 20, height: 20)
                .background(Circle().fill(DS.Colors.surface3))
            Text(text)
                .dottieTextStyle(.body)
                .foregroundColor(DS.Colors.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
