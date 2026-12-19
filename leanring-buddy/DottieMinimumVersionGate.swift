//
//  DottieMinimumVersionGate.swift
//  leanring-buddy
//
//  The minimum version gate on the Mac (security review, Wasee 12 Dec).
//  The Worker holds the oldest copy it still answers and refuses older
//  ones with 426. Dottie reads that minimum from /health at launch and
//  every hour, and hears it straight away when a request is refused, then
//  shows a window that can't be closed: Update Dottie, which downloads and
//  installs the newest release through DottieUpdater, or Quit. The pure
//  parts are in DottieMinimumVersionPlan.
//

import AppKit
import Combine
import SwiftUI

@MainActor
final class DottieMinimumVersionGate: ObservableObject {
    static let shared = DottieMinimumVersionGate()

    /// The version the Worker asks for while this copy is too old, else nil.
    @Published private(set) var requiredVersion: String?

    private var updateRequiredWindow: NSWindow?
    private var periodicCheckTask: Task<Void, Never>?
    private static let checkIntervalSeconds: TimeInterval = 60 * 60

    /// What this copy tells the Worker: its release version, or
    /// "development" when it was built in Xcode.
    nonisolated static var versionToSend: String {
        #if DEBUG
        let isDebugBuild = true
        #else
        let isDebugBuild = false
        #endif
        return DottieMinimumVersionPlan.versionToSend(
            bundleVersion: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "",
            isDebugBuild: isDebugBuild
        )
    }

    /// Checks now and then every hour, so a copy that falls below the
    /// minimum while it's open finds out before the user asks for something.
    func start() {
        periodicCheckTask?.cancel()
        periodicCheckTask = Task { [weak self] in
            while !Task.isCancelled {
                await self?.checkNow()
                try? await Task.sleep(nanoseconds: UInt64(Self.checkIntervalSeconds * 1_000_000_000))
            }
        }
    }

    func checkNow() async {
        var healthRequest = URLRequest(url: ClickyWorkerConfiguration.url(forRoute: "/health"))
        healthRequest.timeoutInterval = 15
        guard let (answerData, response) = try? await URLSession.shared.data(for: healthRequest),
              (response as? HTTPURLResponse)?.statusCode == 200 else {
            // Offline or the Worker is down: nothing to say about versions.
            return
        }
        apply(minimumVersion: DottieMinimumVersionPlan.minimumVersion(fromHealthAnswer: answerData))
    }

    /// Called with every Worker answer the busiest paths get (the talker,
    /// /chat asks, screen steps, Jev). Only a 426 (and sign-in's 401) does anything.
    nonisolated static func noteWorkerAnswer(statusCode: Int, body: Data?) {
        // The same answers also say when the Worker wants the user signed in.
        DottieAccount.noteWorkerAnswer(statusCode: statusCode, body: body)
        guard statusCode == DottieMinimumVersionPlan.updateRequiredStatusCode else { return }
        let minimumVersionFromRefusal = body.flatMap(DottieMinimumVersionPlan.minimumVersion(fromRefusalBody:))
        Task { @MainActor in
            DottieLog.warning("The Worker says this copy of Dottie is too old")
            if let minimumVersionFromRefusal {
                shared.apply(minimumVersion: minimumVersionFromRefusal)
            } else {
                await shared.checkNow()
            }
        }
    }

    private func apply(minimumVersion: String?) {
        if DottieMinimumVersionPlan.mustUpdate(versionToSend: Self.versionToSend, minimumVersion: minimumVersion),
           let minimumVersion {
            requiredVersion = minimumVersion
            showUpdateRequiredWindow()
        } else {
            requiredVersion = nil
            updateRequiredWindow?.orderOut(nil)
            updateRequiredWindow = nil
        }
    }

    private func showUpdateRequiredWindow() {
        NotificationCenter.default.post(name: .clickyDismissPanel, object: nil)
        if let updateRequiredWindow {
            updateRequiredWindow.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }
        // Titled but with no close button: the only ways out are updating
        // or quitting, since nothing else works until Dottie is updated.
        let window = NSWindow(
            contentRect: CGRect(x: 0, y: 0, width: 420, height: 300),
            styleMask: [.titled, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isMovableByWindowBackground = true
        window.isReleasedWhenClosed = false
        window.level = .floating
        window.title = "Update Dottie"
        window.contentView = NSHostingView(rootView: DottieUpdateRequiredView(gate: self, updater: DottieUpdater.shared))
        window.center()
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        updateRequiredWindow = window
        DottieLog.notice("Showed the Update Dottie window")
    }
}

private struct DottieUpdateRequiredView: View {
    @ObservedObject var gate: DottieMinimumVersionGate
    @ObservedObject var updater: DottieUpdater

    var body: some View {
        VStack(spacing: 16) {
            DottieUpdateRequiredState(onUpdate: updateNow)
            Text(DottieMinimumVersionPlan.explanation(
                currentVersion: DottieUpdater.currentVersion,
                requiredVersion: gate.requiredVersion ?? ""
            ))
                .dottieTextStyle(.caption)
                .foregroundColor(DS.Colors.textSecondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            if let progressLine {
                Text(progressLine)
                    .dottieTextStyle(.caption)
                    .foregroundColor(DS.Colors.textTertiary)
                    .multilineTextAlignment(.center)
            }
            DottieKitButton(title: "Quit Dottie", kind: .plain) { NSApp.terminate(nil) }
        }
        .padding(28)
        .frame(width: 420)
    }

    private var progressLine: String? {
        switch updater.state {
        case .checking: return "Looking for the newest version…"
        case .downloading(let version): return "Downloading \(version)…"
        case .installing(let version): return "Installing \(version). Dottie reopens by herself."
        case .failed(let reason): return reason
        case .upToDate: return "No newer version was found yet. Try again in a few minutes."
        case .idle, .available: return nil
        }
    }

    private func updateNow() {
        Task {
            await updater.checkForUpdates()
            updater.installAvailableUpdate()
        }
    }
}
