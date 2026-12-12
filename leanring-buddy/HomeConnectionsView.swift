//
//  HomeConnectionsView.swift
//  leanring-buddy
//
//  Home → Connections in the revamp's design (design step 3,
//  91-notes-connections.js): the apps and services Dottie and the Dots can
//  use, each with Connect or Disconnect (turning it off keeps its keys),
//  and pairing the phone with Telegram. "Find more" opens the full catalog (Home → Tools' presets and
//  command-line tools) on this page until the Skills marketplace takes it
//  in design step 5.
//

import AppKit
import SwiftUI

struct HomeConnectionsView: View {
    @ObservedObject var companionManager: CompanionManager
    @ObservedObject var phoneBridge: DottiePhoneBridge
    @ObservedObject private var toolsStore = DottieToolsStore.shared
    @State private var isShowingCatalog = false
    @State private var isConnectingPhone = false
    @State private var phoneErrorText: String?

    static let columnWidth: CGFloat = 640

    var body: some View {
        VStack(spacing: 0) {
            if isShowingCatalog {
                HomePageHeader(title: "Find more") {
                    DottieKitButton(title: "Back to Connections", systemImageName: "chevron.left", kind: .plain) {
                        isShowingCatalog = false
                    }
                }
                HomeToolsView()
            } else {
                HomePageHeader(title: "Connections") {
                    DottieKitButton(title: "Find more", systemImageName: "square.grid.2x2", kind: .plain) {
                        isShowingCatalog = true
                    }
                }
                ScrollView {
                    VStack(alignment: .leading, spacing: 20) {
                        appsAndServicesGroup
                        phoneGroup
                    }
                    .frame(maxWidth: Self.columnWidth)
                    .padding(.horizontal, 24)
                    .padding(.top, 20)
                    .padding(.bottom, 24)
                    .frame(maxWidth: .infinity)
                }
            }
        }
        .onAppear {
            toolsStore.refreshStatuses()
        }
    }

    // MARK: Apps and services

    private var appsAndServicesGroup: some View {
        connectionGroup(title: "Apps and services", subtitle: nil) {
            if toolsStore.serverNames.isEmpty {
                HStack(spacing: 12) {
                    Text("No apps connected yet.")
                        .dottieTextStyle(.body)
                        .foregroundColor(DS.Colors.textSecondary)
                    Spacer(minLength: 8)
                    DottieKitButton(title: "Find apps to connect", kind: .primary) { isShowingCatalog = true }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 12)
            }
            ForEach(toolsStore.serverNames, id: \.self) { serverName in
                if serverName != toolsStore.serverNames.first { DottieDivider() }
                let serverStatus = toolsStore.isEnabled(serverName) ? toolsStore.status(for: serverName) : .off
                let statusLine = HomeConversationSectionsPlan.connectionStatus(serverStatus, toolCount: toolsStore.toolsByServer[serverName]?.count ?? 0)
                HomeConnectionRow(
                    title: toolsStore.title(for: serverName),
                    statusText: statusLine.text,
                    isConnected: statusLine.isConnected
                ) {
                    if toolsStore.isEnabled(serverName) {
                        DottieKitButton(title: "Disconnect") { toolsStore.setEnabled(false, for: serverName) }
                            .help("Turns it off and keeps its sign-in, so Connect brings it straight back")
                    } else {
                        DottieKitButton(title: "Connect", kind: .primary) { toolsStore.setEnabled(true, for: serverName) }
                    }
                }
            }
        }
    }

    // MARK: Phone

    private var phoneGroup: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Phone")
                .dottieTextStyle(.bodyEmphasised)
                .foregroundColor(DS.Colors.textPrimary)
            phoneCard
                .background(RoundedRectangle(cornerRadius: DSRadius.large, style: .continuous).fill(DS.Colors.surface1))
                .overlay(RoundedRectangle(cornerRadius: DSRadius.large, style: .continuous).stroke(DS.Colors.borderSubtle, lineWidth: 1))
        }
    }

    @ViewBuilder
    private var phoneCard: some View {
        if phoneBridge.pairedChatID != nil {
            HomeConnectionRow(
                title: "Telegram",
                statusText: "Paired with your phone" + (phoneBridge.botUsername.map { " through @\($0)" } ?? ""),
                isConnected: true
            ) {
                DottieKitButton(title: "Phone page") { DottieHomeNavigator.shared.requestedSection = .phone }
            }
        } else if phoneBridge.isConnected && phoneBridge.usesDottieBot {
            HStack(alignment: .top, spacing: 20) {
                pairingCode
                VStack(alignment: .leading, spacing: 8) {
                    pairingStep(1, "Open Telegram on your phone")
                    pairingStep(2, "Scan this code with the camera")
                    pairingStep(3, "Press Start to say hi to Dottie")
                    HStack(spacing: 6) {
                        ProgressView().controlSize(.small)
                        Text("Waiting for your phone\u{2026}")
                            .dottieTextStyle(.caption)
                            .foregroundColor(DS.Colors.textSecondary)
                    }
                    .padding(.top, 4)
                    HStack(spacing: 8) {
                        DottieKitButton(title: "New code", kind: .plain) {
                            Task { await phoneBridge.refreshPairingLinkIfOld(force: true) }
                        }
                        DottieKitButton(title: "Cancel", kind: .plain) { phoneBridge.disconnect() }
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(16)
            .task { await phoneBridge.refreshPairingLinkIfOld() }
        } else if phoneBridge.isConnected {
            // The user's own bot waits for its pairing code on the Phone page.
            HomeConnectionRow(title: "Telegram", statusText: "Waiting for the pairing code on the Phone page", isConnected: false) {
                DottieKitButton(title: "Phone page") { DottieHomeNavigator.shared.requestedSection = .phone }
            }
        } else {
            VStack(alignment: .leading, spacing: 10) {
                pairingStep(1, "Get Telegram on your phone (free in the App Store)")
                pairingStep(2, "Press Connect, then scan the code Dottie shows")
                pairingStep(3, "Press Start in Telegram, and you\u{2019}re paired")
                HStack(spacing: 8) {
                    DottieKitButton(title: isConnectingPhone ? "Connecting\u{2026}" : "Connect", kind: .primary) {
                        isConnectingPhone = true
                        Task {
                            phoneErrorText = await phoneBridge.connectWithDottieBot()
                            isConnectingPhone = false
                        }
                    }
                    .disabled(isConnectingPhone)
                    DottieKitButton(title: "Use my own bot", kind: .plain) { DottieHomeNavigator.shared.requestedSection = .phone }
                }
                if let phoneErrorText {
                    Text(phoneErrorText)
                        .dottieTextStyle(.caption)
                        .foregroundColor(DS.Colors.warningText)
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    @ViewBuilder
    private var pairingCode: some View {
        ZStack {
            RoundedRectangle(cornerRadius: DSRadius.medium, style: .continuous).fill(Color.white)
            if let pairingLink = phoneBridge.pairingLink, let qrImage = HomePhoneView.qrCodeImage(for: pairingLink.absoluteString) {
                Image(nsImage: qrImage)
                    .interpolation(.none)
                    .resizable()
                    .frame(width: 112, height: 112)
            } else {
                ProgressView().controlSize(.small)
            }
        }
        .frame(width: 132, height: 132)
        .help("Scan with your phone's camera")
    }

    private func pairingStep(_ stepNumber: Int, _ stepText: String) -> some View {
        HStack(spacing: 8) {
            Text("\(stepNumber)")
                .dottieTextStyle(.captionEmphasised)
                .foregroundColor(DS.Colors.textSecondary)
                .frame(width: 20, height: 20)
                .background(Circle().fill(DS.Colors.surface3))
            Text(stepText)
                .dottieTextStyle(.body)
                .foregroundColor(DS.Colors.textPrimary)
        }
    }

    // MARK: Group card

    private func connectionGroup<Rows: View>(title: String, subtitle: String?, @ViewBuilder rows: () -> Rows) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .dottieTextStyle(.bodyEmphasised)
                .foregroundColor(DS.Colors.textPrimary)
            if let subtitle {
                Text(subtitle)
                    .dottieTextStyle(.caption)
                    .foregroundColor(DS.Colors.textTertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            VStack(spacing: 0) {
                rows()
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: DSRadius.large, style: .continuous).fill(DS.Colors.surface1))
            .clipShape(RoundedRectangle(cornerRadius: DSRadius.large, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: DSRadius.large, style: .continuous).stroke(DS.Colors.borderSubtle, lineWidth: 1))
        }
    }
}

/// One connection: a coloured letter tile (until services have their own
/// logos), the name, a status light with a line, and its button.
private struct HomeConnectionRow<TrailingButton: View>: View {
    let title: String
    let statusText: String
    let isConnected: Bool
    @ViewBuilder var trailingButton: () -> TrailingButton

    var body: some View {
        HStack(spacing: 12) {
            let colourFamilyIndex = HomeConversationSectionsPlan.tileColourFamilyIndex(forName: title, familyCount: DotPalette.all.count)
            Text(String(title.prefix(1)).uppercased())
                .dottieTextStyle(.bodyEmphasised)
                .foregroundColor(.white)
                .frame(width: 32, height: 32)
                .background(RoundedRectangle(cornerRadius: DSRadius.medium, style: .continuous).fill(DotPalette.all[colourFamilyIndex][3]))
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .dottieTextStyle(.bodyEmphasised)
                    .foregroundColor(DS.Colors.textPrimary)
                    .lineLimit(1)
                HStack(spacing: 5) {
                    DottieStatusDot(status: isConnected ? .done : .idle, diameter: 6)
                    Text(statusText)
                        .dottieTextStyle(.caption)
                        .foregroundColor(DS.Colors.textTertiary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
            }
            Spacer(minLength: 8)
            trailingButton()
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
    }
}
