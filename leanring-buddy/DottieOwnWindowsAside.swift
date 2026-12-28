//
//  DottieOwnWindowsAside.swift
//  leanring-buddy
//
//  Moves Dottie's own windows out of a screen job's way. Screenshots leave
//  her windows out, so with Home in front (where the job was typed) she saw
//  the app behind it and clicked things under her own window, while keys
//  went to Home: 11 clicks on a Brave search box did nothing (Wasee, 27
//  Dec). Before each look, Home and Settings go to the back and the app
//  behind them comes to the front. Text being written in Home is waited for.
//

import AppKit
import Foundation

/// Which app was behind Dottie's windows. Pure, so it can be unit tested.
nonisolated enum DottieOwnWindowsPlan {
    struct Window: Equatable {
        let processIdentifier: Int32
        let layer: Int
        let width: Double
        let height: Double
    }

    /// Smaller ones are tooltips and helper windows, not the app's own.
    private static let smallestAppWindowSide = 120.0

    /// The first ordinary window that isn't Dottie's, front to back.
    static func processBehind(ownProcessIdentifier: Int32, windowsFrontToBack: [Window]) -> Int32? {
        windowsFrontToBack.first {
            $0.processIdentifier != ownProcessIdentifier && $0.layer == 0
                && $0.width >= smallestAppWindowSide && $0.height >= smallestAppWindowSide
        }?.processIdentifier
    }
}

@MainActor
enum DottieOwnWindowsAside {
    private static let longestWaitForWritingSeconds: TimeInterval = 15

    static func stepAside() async {
        let ownProcessIdentifier = ProcessInfo.processInfo.processIdentifier
        func isDottieInFront() -> Bool { NSWorkspace.shared.frontmostApplication?.processIdentifier == ownProcessIdentifier }
        guard isDottieInFront() else { return }
        // A tip for the job being typed in Home isn't cut off.
        let writingDeadline = Date().addingTimeInterval(longestWaitForWritingSeconds)
        while userIsWritingInDottie, isDottieInFront(), Date() < writingDeadline, !Task.isCancelled {
            try? await Task.sleep(nanoseconds: 300_000_000)
        }
        guard isDottieInFront(), !Task.isCancelled else { return }

        for window in NSApp.windows where window.isVisible && window.level == .normal
            && window.styleMask.contains(.titled) && !(window is NSPanel) {
            window.orderBack(nil)
        }
        let processBehind = DottieOwnWindowsPlan.processBehind(ownProcessIdentifier: ownProcessIdentifier, windowsFrontToBack: windowsFrontToBack())
        let applicationBehind = processBehind.flatMap { NSRunningApplication(processIdentifier: $0) }
            ?? NSRunningApplication.runningApplications(withBundleIdentifier: DottieJevQuickCommands.finderBundleIdentifier).first
        guard let applicationBehind else { return }
        DottieLog.notice("🪟 Dottie's own window was in front of a screen job; moved it behind \(applicationBehind.localizedName ?? "the app")")
        NSApp.yieldActivation(to: applicationBehind)
        applicationBehind.activate()
        for _ in 0..<10 where isDottieInFront() && !Task.isCancelled {
            try? await Task.sleep(nanoseconds: 100_000_000)
        }
    }

    private static var userIsWritingInDottie: Bool {
        guard let textView = NSApp.keyWindow?.firstResponder as? NSTextView, textView.isEditable else { return false }
        return !textView.string.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private static func windowsFrontToBack() -> [DottieOwnWindowsPlan.Window] {
        let windowList = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        return windowList.compactMap { windowInfo in
            guard let processIdentifier = windowInfo[kCGWindowOwnerPID as String] as? Int32,
                  let layer = windowInfo[kCGWindowLayer as String] as? Int,
                  let bounds = windowInfo[kCGWindowBounds as String] as? [String: Double] else { return nil }
            return DottieOwnWindowsPlan.Window(processIdentifier: processIdentifier, layer: layer,
                                               width: bounds["Width"] ?? 0, height: bounds["Height"] ?? 0)
        }
    }
}
