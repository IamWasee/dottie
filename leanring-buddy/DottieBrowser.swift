//
//  DottieBrowser.swift
//  leanring-buddy
//
//  Real browser control through the browsers' own AppleScript: list and
//  switch tabs, open and close them, read the page the user is on, fill in
//  form fields and click buttons by their text. Works with Safari, Chrome,
//  Arc, Brave, Edge and Vivaldi. Reading and filling pages needs the
//  browser's "Allow JavaScript from Apple Events" switch, which Dottie can
//  turn on for Chrome-style browsers after asking.
//

import AppKit
import Foundation

@MainActor
enum DottieBrowser {
    private enum Dialect { case safari, chromium, arc }

    private struct Browser {
        let appName: String
        let dialect: Dialect
    }

    /// True for a web browser: one Dottie knows, or the default browser.
    nonisolated static func isBrowser(bundleIdentifier: String?) -> Bool {
        guard let bundleIdentifier else { return false }
        if knownBrowsers[bundleIdentifier] != nil || accessibilityOnlyBrowserIDs.contains(bundleIdentifier) { return true }
        guard let probeURL = URL(string: "https://example.com"),
              let defaultBrowserURL = NSWorkspace.shared.urlForApplication(toOpen: probeURL) else { return false }
        return Bundle(url: defaultBrowserURL)?.bundleIdentifier == bundleIdentifier
    }

    /// The names of the browsers Dottie knows ("Safari", "Google Chrome").
    nonisolated static var knownBrowserNames: Set<String> { Set(knownBrowsers.values.map(\.appName)) }

    /// Their bundle identifiers, lowercased the way place keys are.
    nonisolated static var knownBrowserIdentifiers: Set<String> { Set(knownBrowsers.keys.map { $0.lowercased() }) }

    nonisolated private static let knownBrowsers: [String: Browser] = [
        "com.apple.Safari": Browser(appName: "Safari", dialect: .safari),
        "com.google.Chrome": Browser(appName: "Google Chrome", dialect: .chromium),
        "com.brave.Browser": Browser(appName: "Brave Browser", dialect: .chromium),
        "com.microsoft.edgemac": Browser(appName: "Microsoft Edge", dialect: .chromium),
        "com.vivaldi.Vivaldi": Browser(appName: "Vivaldi", dialect: .chromium),
        "company.thebrowser.Browser": Browser(appName: "Arc", dialect: .arc)
    ]

    /// Browsers without usable tab scripting. Their tabs are read and
    /// switched through Accessibility instead (the tab strip's buttons).
    nonisolated private static let accessibilityOnlyBrowserIDs: Set<String> = [
        "com.operasoftware.Opera",
        "com.operasoftware.OperaGX",
        "com.operasoftware.OperaAir",
        "org.mozilla.firefox",
        "app.zen-browser.zen",
        "com.kagi.kagimacOS",
        "org.chromium.Chromium",
        "com.duckduckgo.macos.browser",
        "ai.perplexity.comet",
        "com.openai.atlas"
    ]

    private struct BrowserTab {
        let windowIndex: Int
        let tabIndex: Int
        let isActive: Bool
        let title: String
        let url: String
    }

    // MARK: - The user's browser

    nonisolated private static let lastUsedBrowserDefaultsKey = "dottieLastUsedBrowser"
    private static var activationObserver: NSObjectProtocol?

    /// Remembers the browser the user last switched to, since the one they
    /// use (say Opera GX) isn't always their default browser.
    static func startTrackingBrowserUse() {
        guard activationObserver == nil else { return }
        if let frontmostID = NSWorkspace.shared.frontmostApplication?.bundleIdentifier, isBrowser(bundleIdentifier: frontmostID) {
            UserDefaults.standard.set(frontmostID, forKey: lastUsedBrowserDefaultsKey)
        }
        activationObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { notification in
            let application = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            guard let bundleIdentifier = application?.bundleIdentifier,
                  bundleIdentifier != Bundle.main.bundleIdentifier,
                  isBrowser(bundleIdentifier: bundleIdentifier) else { return }
            UserDefaults.standard.set(bundleIdentifier, forKey: lastUsedBrowserDefaultsKey)
        }
    }

    /// The browser the user is using: the one in front, else the one they
    /// used last, else the default browser.
    nonisolated static var usersBrowserBundleIdentifier: String? {
        if let frontmostID = NSWorkspace.shared.frontmostApplication?.bundleIdentifier, isBrowser(bundleIdentifier: frontmostID) {
            return frontmostID
        }
        if let lastUsedID = UserDefaults.standard.string(forKey: lastUsedBrowserDefaultsKey),
           NSWorkspace.shared.urlForApplication(withBundleIdentifier: lastUsedID) != nil {
            return lastUsedID
        }
        guard let defaultBrowserURL = NSWorkspace.shared.urlForApplication(toOpen: URL(string: "https://example.com")!) else { return nil }
        return Bundle(url: defaultBrowserURL)?.bundleIdentifier
    }

    nonisolated static var usersBrowserName: String? {
        guard let bundleIdentifier = usersBrowserBundleIdentifier,
              let applicationURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleIdentifier) else { return nil }
        return FileManager.default.displayName(atPath: applicationURL.path).replacingOccurrences(of: ".app", with: "")
    }

    /// Opens a page (or a local HTML file) in the user's browser rather than
    /// whatever the system default is.
    @discardableResult
    static func openInUsersBrowser(_ url: URL) async -> Bool {
        guard let bundleIdentifier = usersBrowserBundleIdentifier,
              let applicationURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleIdentifier) else {
            return NSWorkspace.shared.open(url)
        }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        return (try? await NSWorkspace.shared.open([url], withApplicationAt: applicationURL, configuration: configuration)) != nil
    }

    /// For Dots' AGENTS.md: which browser to use, so they don't open a
    /// different one.
    nonisolated static var agentInstructions: String {
        guard let browserName = usersBrowserName else { return "" }
        return """
        # The user's web browser

        The user's browser is \(browserName). When a job needs a web page open in a browser (to show the user something, or to click around in it with computer use), use \(browserName): `open -a "\(browserName)" "<url>"`, or work in \(browserName)'s window. Never open Safari, Chrome or any other browser unless the user names it. To just read a page, use `web_fetch` or `curl` instead of a browser.

        """
    }

    /// The browser to script: the user's browser when Dottie can script it.
    /// When the user's browser can't be scripted (Opera, Firefox), nil, so
    /// Dottie never drives a different browser instead of theirs.
    private static func currentBrowser() -> Browser? {
        let runningBundleIDs = NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier)
        if let usersID = usersBrowserBundleIdentifier, runningBundleIDs.contains(usersID) {
            if let browser = knownBrowsers[usersID] { return browser }
            if accessibilityOnlyBrowserIDs.contains(usersID) { return nil }
        }
        if let frontmostID = NSWorkspace.shared.frontmostApplication?.bundleIdentifier, let browser = knownBrowsers[frontmostID] {
            return browser
        }
        if let defaultBrowserURL = NSWorkspace.shared.urlForApplication(toOpen: URL(string: "https://example.com")!),
           let defaultBrowserID = Bundle(url: defaultBrowserURL)?.bundleIdentifier,
           runningBundleIDs.contains(defaultBrowserID),
           let browser = knownBrowsers[defaultBrowserID] {
            return browser
        }
        return runningBundleIDs.lazy.compactMap { knownBrowsers[$0] }.first
    }

    // MARK: - Entry point

    static func perform(action: String, target: String?, value: String?) async -> String {
        let trimmedTarget = target?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let trimmedValue = value?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        // Tabs are looked for in every open browser, whichever app is in
        // front, so "switch to my YouTube tab" works from anywhere.
        switch action {
        case "list_tabs":
            return await listTabsInEveryBrowser()
        case "switch_tab":
            return await switchTabInAnyBrowser(matching: trimmedTarget, isConfirmed: isConfirmation(trimmedValue))
        default:
            break
        }
        guard let browser = currentBrowser() else {
            if action == "open_url" {
                var address = trimmedTarget
                if !address.contains("://") { address = "https://" + address }
                guard let url = URL(string: address), !trimmedTarget.isEmpty else { return "that isn't a web address." }
                let browserName = usersBrowserName ?? "the browser"
                return await openInUsersBrowser(url) ? "opened \(url.host ?? address) in \(browserName)." : "couldn't open that page."
            }
            if let browserName = usersBrowserName {
                return "\(browserName) can't be controlled this way. use the screen instead (do_task_on_screen, or look and point); never switch to another browser."
            }
            return "no supported browser is open (Safari, Chrome, Arc, Brave, Edge or Vivaldi). open_url opens a page in the default browser instead."
        }
        switch action {
        case "read_page":
            return await runPageScript(Self.readPageJavaScript, in: browser)
        case "open_url":
            return await openURL(trimmedTarget, newTab: trimmedValue.lowercased() != "same tab", in: browser)
        case "close_tab":
            return await closeTab(matching: trimmedTarget, in: browser)
        case "fill":
            return await fill(field: trimmedTarget, with: value ?? "", in: browser)
        case "click":
            return await click(text: trimmedTarget, in: browser)
        case "enable_page_access":
            return await enablePageAccess(in: browser)
        default:
            return "unknown browser action \(action)."
        }
    }

    // MARK: - Tabs

    private static func readTabs(in browser: Browser) async -> [BrowserTab]? {
        let titleProperty = browser.dialect == .safari ? "name" : "title"
        let activeIndexLine: String
        switch browser.dialect {
        case .safari: activeIndexLine = "set ai to index of current tab of w"
        case .chromium: activeIndexLine = "set ai to active tab index of w"
        case .arc: activeIndexLine = "set ai to 0"
        }
        let script = """
        tell application "\(browser.appName)"
            set out to ""
            set wi to 0
            repeat with w in windows
                set wi to wi + 1
                try
                    set ai to 0
                    try
                        \(activeIndexLine)
                    end try
                    set ti to 0
                    repeat with t in tabs of w
                        set ti to ti + 1
                        set isActive to "0"
                        if ti = ai then set isActive to "1"
                        set out to out & wi & tab & ti & tab & isActive & tab & (\(titleProperty) of t) & tab & (URL of t) & linefeed
                    end repeat
                end try
            end repeat
            return out
        end tell
        """
        let result = await DottieMacActions.runProcess("/usr/bin/osascript", arguments: ["-e", script], timeout: 20)
        guard result.exitCode == 0 else { return nil }
        return result.output.split(separator: "\n").compactMap { line -> BrowserTab? in
            let fields = line.split(separator: "\t", maxSplits: 4, omittingEmptySubsequences: false).map(String.init)
            guard fields.count == 5, let windowIndex = Int(fields[0]), let tabIndex = Int(fields[1]) else { return nil }
            return BrowserTab(windowIndex: windowIndex, tabIndex: tabIndex, isActive: fields[2] == "1", title: fields[3], url: fields[4])
        }
    }

    private static func findTab(matching text: String, in tabs: [BrowserTab]) -> BrowserTab? {
        let lowercasedText = text.lowercased()
        if lowercasedText.isEmpty || lowercasedText == "current" || lowercasedText == "this" {
            return tabs.first { $0.isActive && $0.windowIndex == 1 } ?? tabs.first { $0.windowIndex == 1 }
        }
        if let tabNumber = Int(lowercasedText) {
            return tabs.first { $0.windowIndex == 1 && $0.tabIndex == tabNumber }
        }
        return tabs.first { $0.title.lowercased() == lowercasedText }
            ?? tabs.first { $0.title.lowercased().contains(lowercasedText) || $0.url.lowercased().contains(lowercasedText) }
    }

    // MARK: - Watching a video to the end

    /// Waits until the main video on the page in front has played through
    /// once: it ended, or (a reel that loops) it jumped back to the start.
    /// Returns what happened, for the screen job to carry on from.
    static func waitForVideoToEnd(maximumSeconds: Double) async -> String {
        guard let browser = currentBrowser(),
              NSWorkspace.shared.frontmostApplication?.bundleIdentifier.flatMap({ knownBrowsers[$0] }) != nil else {
            return "the video isn't in a browser Dottie can read. if the screen shows its length or time left, call wait with that many seconds; for a reel with no timer, wait about 30 seconds."
        }
        var askedForPageAccess = false
        var lastPosition: Double?
        var sawPlayback = false
        let deadline = Date().addingTimeInterval(min(max(maximumSeconds, 5), 900))
        while Date() < deadline {
            if Task.isCancelled { return "stopped." }
            let output = await runPageScript(Self.videoStateJavaScript, in: browser)
            guard let stateData = output.data(using: .utf8),
                  let state = try? JSONSerialization.jsonObject(with: stateData) as? [String: Any] else {
                if output.trimmingCharacters(in: .whitespacesAndNewlines) == "none" {
                    return sawPlayback ? "the video is gone from the page, so it's done." : "there's no video playing on this page yet. start it, then call wait_for_video_end again."
                }
                // Reading the page needs the browser's JavaScript switch;
                // ask the user once, then try again.
                if !askedForPageAccess, output.contains("enable_page_access") {
                    askedForPageAccess = true
                    let enableResult = await enablePageAccess(in: browser)
                    if enableResult.hasPrefix("turned on") { continue }
                }
                return "couldn't watch the video: \(DottieMacActions.shortened(output, to: 200)). if the screen shows its length or time left, call wait with that many seconds instead."
            }
            let position = (state["t"] as? NSNumber)?.doubleValue ?? 0
            let duration = (state["d"] as? NSNumber)?.doubleValue ?? 0
            let isPaused = (state["p"] as? Bool) ?? false
            let hasEnded = (state["e"] as? Bool) ?? false
            if hasEnded {
                return "the video finished."
            }
            if let lastPosition, sawPlayback, position + 1 < lastPosition {
                return "the video played through once and started over (it loops), so it's done. carry on with the next step."
            }
            if duration.isFinite, duration > 0, position >= duration - 0.35, sawPlayback {
                return "the video reached its end."
            }
            if !isPaused, position > 0.2 { sawPlayback = true }
            lastPosition = position
            try? await Task.sleep(nanoseconds: 500_000_000)
        }
        return "the video was still playing after \(Int(maximumSeconds)) seconds, so I stopped waiting."
    }

    /// The biggest video in view: position, length, paused, ended.
    private static let videoStateJavaScript = """
    (function(){var best=null,bestArea=0;document.querySelectorAll('video').forEach(function(v){var r=v.getBoundingClientRect();var w=Math.max(0,Math.min(r.right,innerWidth)-Math.max(r.left,0));var h=Math.max(0,Math.min(r.bottom,innerHeight)-Math.max(r.top,0));if(w*h>bestArea&&v.readyState>0){bestArea=w*h;best=v;}});if(!best)return 'none';return JSON.stringify({t:best.currentTime,d:isFinite(best.duration)?best.duration:0,p:best.paused,e:best.ended});})()
    """

    // MARK: - Tabs in every browser

    /// One open browser and its tabs, in the order to look through them:
    /// the one in front, then the default browser, then the rest.
    private struct OpenBrowser {
        let bundleID: String
        let appName: String
        let scriptable: Browser?
        let processID: pid_t
    }

    private static func openBrowsers() -> [OpenBrowser] {
        let frontmostID = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
        let defaultBrowserID = NSWorkspace.shared.urlForApplication(toOpen: URL(string: "https://example.com")!)
            .flatMap { Bundle(url: $0)?.bundleIdentifier }
        let browsers = NSWorkspace.shared.runningApplications.compactMap { application -> OpenBrowser? in
            guard let bundleID = application.bundleIdentifier,
                  knownBrowsers[bundleID] != nil || accessibilityOnlyBrowserIDs.contains(bundleID) else { return nil }
            return OpenBrowser(
                bundleID: bundleID,
                appName: knownBrowsers[bundleID]?.appName ?? application.localizedName ?? bundleID,
                scriptable: knownBrowsers[bundleID],
                processID: application.processIdentifier
            )
        }
        func rank(_ browser: OpenBrowser) -> Int {
            browser.bundleID == frontmostID ? 0 : (browser.bundleID == defaultBrowserID ? 1 : 2)
        }
        return browsers.sorted { rank($0) < rank($1) }
    }

    private static func isConfirmation(_ value: String) -> Bool {
        ["confirmed", "confirm", "yes", "switch anyway"].contains(value.lowercased())
    }

    private static func listTabsInEveryBrowser() async -> String {
        let browsers = openBrowsers()
        guard !browsers.isEmpty else { return "no browser is open." }
        var sections: [String] = []
        for browser in browsers {
            if let scriptable = browser.scriptable {
                guard let tabs = await readTabs(in: scriptable) else {
                    sections.append(automationBlockedMessage(scriptable))
                    continue
                }
                let lines = tabs.prefix(60).map { tab in
                    "- \(tab.isActive ? "[showing] " : "")window \(tab.windowIndex), tab \(tab.tabIndex): \(DottieMacActions.shortened(tab.title, to: 80)) (\(DottieMacActions.shortened(tab.url, to: 80)))"
                }
                sections.append("\(tabs.count) tabs in \(browser.appName):\n" + lines.joined(separator: "\n"))
            } else {
                let tabs = accessibilityTabs(in: browser)
                let lines = tabs.prefix(60).map { "- \($0.isSelected ? "[showing] " : "")\(DottieMacActions.shortened($0.title, to: 80))" }
                sections.append("\(tabs.count) tabs in \(browser.appName):\n" + lines.joined(separator: "\n"))
            }
        }
        let frontmostName = NSWorkspace.shared.frontmostApplication?.localizedName ?? "another app"
        let isBrowserInFront = browsers.first.map { $0.bundleID == NSWorkspace.shared.frontmostApplication?.bundleIdentifier } ?? false
        return (isBrowserInFront ? "" : "the user is in \(frontmostName), not a browser. ") + sections.joined(separator: "\n\n")
    }

    /// Finds the tab in any open browser. When the user isn't in that
    /// browser right now, asks first instead of yanking them out of their
    /// app (the model asks, then calls again with value "confirmed").
    private static func switchTabInAnyBrowser(matching text: String, isConfirmed: Bool) async -> String {
        let browsers = openBrowsers()
        guard !browsers.isEmpty else { return "no browser is open, so there are no tabs to switch to." }
        let frontmostApplication = NSWorkspace.shared.frontmostApplication
        var searchedNames: [String] = []
        var blockedMessages: [String] = []

        for browser in browsers {
            searchedNames.append(browser.appName)
            let isInFront = browser.bundleID == frontmostApplication?.bundleIdentifier
            if let scriptable = browser.scriptable {
                guard let tabs = await readTabs(in: scriptable) else {
                    blockedMessages.append(automationBlockedMessage(scriptable))
                    continue
                }
                guard let tab = findTab(matching: text, in: tabs) else { continue }
                if !isInFront && !isConfirmed {
                    return askBeforeSwitching(tabTitle: tab.title, browserName: browser.appName, frontmostName: frontmostApplication?.localizedName)
                }
                return await select(tab, in: scriptable)
            } else {
                let tabs = accessibilityTabs(in: browser)
                guard let tab = findAccessibilityTab(matching: text, in: tabs) else { continue }
                if !isInFront && !isConfirmed {
                    return askBeforeSwitching(tabTitle: tab.title, browserName: browser.appName, frontmostName: frontmostApplication?.localizedName)
                }
                return select(tab, in: browser)
            }
        }
        if !blockedMessages.isEmpty {
            return blockedMessages.joined(separator: " ")
        }
        return "no tab matches \(text) in \(searchedNames.joined(separator: ", ")). call list_tabs to see every open tab, then tell the user which ones you found."
    }

    private static func askBeforeSwitching(tabTitle: String, browserName: String, frontmostName: String?) -> String {
        "found it: \"\(DottieMacActions.shortened(tabTitle, to: 80))\" in \(browserName), but the user is in \(frontmostName ?? "another app") right now, not \(browserName). don't switch yet: ask them in a few words, like \"you're in \(frontmostName ?? "another app"), your tab's in \(browserName). still want me to switch?\" if they say yes, call browser again with action switch_tab, the same target, and value \"confirmed\"."
    }

    private static func select(_ tab: BrowserTab, in browser: Browser) async -> String {
        let selectLine = browser.dialect == .safari
            ? "set current tab of window \(tab.windowIndex) to tab \(tab.tabIndex) of window \(tab.windowIndex)"
            : "set active tab index of window \(tab.windowIndex) to \(tab.tabIndex)"
        let script = """
        tell application "\(browser.appName)"
            activate
            \(selectLine)
            set index of window \(tab.windowIndex) to 1
        end tell
        """
        let result = await DottieMacActions.runProcess("/usr/bin/osascript", arguments: ["-e", script], timeout: 15)
        return result.exitCode == 0 ? "switched to \(tab.title) in \(browser.appName)." : "couldn't switch tabs: \(DottieMacActions.shortened(result.errorOutput, to: 200))"
    }

    // MARK: - Tabs through Accessibility

    private struct AccessibilityTab {
        let title: String
        let isSelected: Bool
        let element: AXUIElement
        let window: AXUIElement
    }

    /// The tab strip's buttons in every window of the browser.
    private static func accessibilityTabs(in browser: OpenBrowser) -> [AccessibilityTab] {
        let applicationElement = AXUIElementCreateApplication(browser.processID)
        var tabs: [AccessibilityTab] = []
        for window in accessibilityChildren(of: applicationElement, attribute: kAXWindowsAttribute) {
            collectTabs(in: window, window: window, depth: 0, into: &tabs)
        }
        return tabs
    }

    private static func collectTabs(in element: AXUIElement, window: AXUIElement, depth: Int, into tabs: inout [AccessibilityTab]) {
        guard depth < 12, tabs.count < 200 else { return }
        if accessibilityString(element, kAXRoleAttribute) == kAXTabGroupRole as String {
            for child in accessibilityChildren(of: element, attribute: kAXChildrenAttribute) {
                let role = accessibilityString(child, kAXRoleAttribute)
                guard role == kAXRadioButtonRole as String || accessibilityString(child, kAXSubroleAttribute) == "AXTabButton" else { continue }
                let title = accessibilityString(child, kAXTitleAttribute) ?? accessibilityString(child, kAXDescriptionAttribute) ?? ""
                guard !title.isEmpty else { continue }
                var selectedValue: CFTypeRef?
                AXUIElementCopyAttributeValue(child, kAXValueAttribute as CFString, &selectedValue)
                tabs.append(AccessibilityTab(title: title, isSelected: (selectedValue as? Int) == 1, element: child, window: window))
            }
            if !tabs.isEmpty { return }
        }
        for child in accessibilityChildren(of: element, attribute: kAXChildrenAttribute) {
            collectTabs(in: child, window: window, depth: depth + 1, into: &tabs)
        }
    }

    private static func findAccessibilityTab(matching text: String, in tabs: [AccessibilityTab]) -> AccessibilityTab? {
        let lowercasedText = text.lowercased()
        guard !lowercasedText.isEmpty else { return tabs.first { $0.isSelected } }
        return tabs.first { $0.title.lowercased() == lowercasedText }
            ?? tabs.first { $0.title.lowercased().contains(lowercasedText) }
    }

    private static func select(_ tab: AccessibilityTab, in browser: OpenBrowser) -> String {
        AXUIElementPerformAction(tab.element, kAXPressAction as CFString)
        AXUIElementPerformAction(tab.window, kAXRaiseAction as CFString)
        NSRunningApplication(processIdentifier: browser.processID)?.activate()
        return "switched to \(tab.title) in \(browser.appName)."
    }

    private static func accessibilityChildren(of element: AXUIElement, attribute: String) -> [AXUIElement] {
        var childrenValue: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &childrenValue) == .success else { return [] }
        return childrenValue as? [AXUIElement] ?? []
    }

    private static func accessibilityString(_ element: AXUIElement, _ attribute: String) -> String? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success else { return nil }
        return value as? String
    }

    private static func closeTab(matching text: String, in browser: Browser) async -> String {
        guard let tabs = await readTabs(in: browser) else { return automationBlockedMessage(browser) }
        guard let tab = findTab(matching: text, in: tabs) else {
            return "no tab matches \(text). call list_tabs to see them."
        }
        let script = "tell application \"\(browser.appName)\" to close tab \(tab.tabIndex) of window \(tab.windowIndex)"
        let result = await DottieMacActions.runProcess("/usr/bin/osascript", arguments: ["-e", script], timeout: 15)
        return result.exitCode == 0 ? "closed \(tab.title)." : "couldn't close it: \(DottieMacActions.shortened(result.errorOutput, to: 200))"
    }

    private static func openURL(_ urlText: String, newTab: Bool, in browser: Browser) async -> String {
        var normalizedURLText = urlText
        if !normalizedURLText.contains("://") {
            normalizedURLText = "https://" + normalizedURLText
        }
        guard URL(string: normalizedURLText) != nil, !urlText.isEmpty else { return "that isn't a web address." }
        let quotedURL = appleScriptString(normalizedURLText)
        let body: String
        switch (browser.dialect, newTab) {
        case (.safari, true):
            body = """
            if (count of windows) = 0 then
                make new document with properties {URL:\(quotedURL)}
            else
                tell front window to set current tab to (make new tab with properties {URL:\(quotedURL)})
            end if
            """
        case (.safari, false):
            body = "set URL of current tab of front window to \(quotedURL)"
        case (_, true):
            body = """
            if (count of windows) = 0 then make new window
            tell front window to make new tab with properties {URL:\(quotedURL)}
            """
        case (_, false):
            body = "set URL of active tab of front window to \(quotedURL)"
        }
        let script = "tell application \"\(browser.appName)\"\nactivate\n\(body)\nend tell"
        let result = await DottieMacActions.runProcess("/usr/bin/osascript", arguments: ["-e", script], timeout: 15)
        if result.exitCode != 0, let pageURL = URL(string: normalizedURLText) {
            await openInUsersBrowser(pageURL)
        }
        return "opened \(normalizedURLText)."
    }

    // MARK: - Page access

    private static func fill(field: String, with value: String, in browser: Browser) async -> String {
        guard !field.isEmpty else { return "say which field to fill." }
        let arguments = jsonLiteral([field, value])
        let outcome = await runPageScript("(\(Self.fillJavaScript)).apply(null, \(arguments))", in: browser)
        switch outcome {
        case "NOTFOUND": return "couldn't find a field like \(field). read_page lists the form fields."
        case "PASSWORD": return "that's a password field; Dottie never types passwords. ask the user to type it."
        case "NOOPTION": return "that dropdown has no option like \(value)."
        default: return outcome.hasPrefix("OK") ? "filled in \(outcome.dropFirst(3))." : outcome
        }
    }

    private static let riskyClickWords = [
        "buy", "pay", "purchase", "order", "checkout", "check out", "send", "submit", "delete", "remove",
        "post", "publish", "confirm", "transfer", "subscribe", "book", "sign up", "unsubscribe", "cancel"
    ]

    private static func click(text: String, in browser: Browser) async -> String {
        guard !text.isEmpty else { return "say what to click." }
        let lowercasedText = text.lowercased()
        if riskyClickWords.contains(where: { lowercasedText.contains($0) }) {
            let isAllowed = DottieConfirmation.ask(
                title: "Let Dottie click \u{201C}\(text)\u{201D}?",
                detail: "This could send, buy, post or delete something in \(browser.appName).",
                confirmButtonTitle: "Click it"
            )
            guard isAllowed else { return "the user said no, so it wasn't clicked." }
        }
        let outcome = await runPageScript("(\(Self.clickJavaScript))(\(jsonLiteral([text]).dropFirst().dropLast()))", in: browser)
        if outcome == "NOTFOUND" {
            return "couldn't find anything to click called \(text) on the page. read_page lists the buttons; for things outside the page use click_on_screen."
        }
        return outcome.hasPrefix("OK") ? "clicked \(outcome.dropFirst(3))." : outcome
    }

    private static func runPageScript(_ javaScript: String, in browser: Browser) async -> String {
        let quotedJavaScript = appleScriptString(javaScript)
        let script: String
        switch browser.dialect {
        case .safari:
            script = "tell application \"Safari\" to do JavaScript \(quotedJavaScript) in current tab of front window"
        case .chromium:
            script = "tell application \"\(browser.appName)\" to execute active tab of front window javascript \(quotedJavaScript)"
        case .arc:
            script = "tell application \"Arc\" to tell front window to tell active tab to execute javascript \(quotedJavaScript)"
        }
        let result = await DottieMacActions.runProcess("/usr/bin/osascript", arguments: ["-e", script], timeout: 30)
        guard result.exitCode == 0 else {
            let errorText = result.errorOutput
            if errorText.localizedCaseInsensitiveContains("javascript") {
                return "\(browser.appName) doesn't let Dottie read pages yet. call browser with action enable_page_access (it asks the user first), or tell the user: \(enableInstructions(for: browser))"
            }
            if errorText.contains("-1743") || errorText.localizedCaseInsensitiveContains("not authorized") {
                return automationBlockedMessage(browser)
            }
            return "couldn't reach the page: \(DottieMacActions.shortened(errorText, to: 200))"
        }
        return result.output
    }

    private static func enableInstructions(for browser: Browser) -> String {
        switch browser.dialect {
        case .safari:
            return "in Safari, Settings → Advanced → turn on Show features for web developers, then Develop menu → Allow JavaScript from Apple Events."
        case .chromium, .arc:
            return "in \(browser.appName), View menu → Developer → Allow JavaScript from Apple Events."
        }
    }

    /// Flips the browser's own menu switch, after the user says yes.
    private static func enablePageAccess(in browser: Browser) async -> String {
        guard browser.dialect != .arc else { return "tell the user: \(enableInstructions(for: browser))" }
        let isAllowed = DottieConfirmation.ask(
            title: "Let Dottie read and fill pages in \(browser.appName)?",
            detail: "Dottie will turn on \(browser.appName)'s \u{201C}Allow JavaScript from Apple Events\u{201D} setting, so she can read the page you're on and fill in forms when you ask. You can turn it off in the same menu.",
            confirmButtonTitle: "Turn it on"
        )
        guard isAllowed else { return "the user said no." }
        let menuPath = browser.dialect == .safari
            ? "click menu item \"Allow JavaScript from Apple Events\" of menu 1 of menu bar item \"Develop\" of menu bar 1"
            : "click menu item \"Allow JavaScript from Apple Events\" of menu 1 of menu item \"Developer\" of menu 1 of menu bar item \"View\" of menu bar 1"
        let script = """
        tell application "\(browser.appName)" to activate
        delay 0.3
        tell application "System Events" to tell process "\(browser.appName)"
            \(menuPath)
        end tell
        """
        let result = await DottieMacActions.runProcess("/usr/bin/osascript", arguments: ["-e", script], timeout: 15)
        guard result.exitCode == 0 else {
            return "couldn't flip it automatically. tell the user: \(enableInstructions(for: browser))"
        }
        return "turned on page access in \(browser.appName). \(browser.dialect == .safari ? "Safari may ask the user to confirm." : "")"
    }

    private static func automationBlockedMessage(_ browser: Browser) -> String {
        "macOS hasn't let Dottie control \(browser.appName) yet. the user needs to click OK on the macOS prompt, or turn on Dottie → \(browser.appName) in System Settings → Privacy & Security → Automation."
    }

    // MARK: - Helpers

    private static func appleScriptString(_ text: String) -> String {
        "\"" + text.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\""
    }

    /// A JSON array is also a valid JavaScript literal.
    private static func jsonLiteral(_ values: [String]) -> String {
        guard let data = try? JSONSerialization.data(withJSONObject: values) else { return "[]" }
        return String(decoding: data, as: UTF8.self)
    }

    private static let sharedJavaScriptHelpers = """
    function vis(e){var r=e.getBoundingClientRect();return r.width>0&&r.height>0;}
    function lab(e){if(e.id){var l=document.querySelector('label[for="'+CSS.escape(e.id)+'"]');if(l)return l.innerText.trim();}var p=e.closest('label');if(p&&p.innerText.trim())return p.innerText.trim();return (e.getAttribute('aria-label')||e.placeholder||e.name||e.id||'').trim();}
    """

    private static let readPageJavaScript = """
    (function(){\(sharedJavaScriptHelpers)
    var fields=[].slice.call(document.querySelectorAll('input,textarea,select,[contenteditable="true"]')).filter(function(e){return vis(e)&&e.type!=='hidden';}).slice(0,40).map(function(e){var kind=e.tagName==='INPUT'?(e.type||'text'):e.tagName.toLowerCase();var v=(e.value&&e.type!=='password')?' = '+String(e.value).slice(0,40):'';return '- '+(lab(e)||'(unnamed)').slice(0,60)+' ['+kind+']'+v;});
    var buttons=[].slice.call(document.querySelectorAll('button,[role=button],input[type=submit],input[type=button]')).filter(vis).map(function(e){return (e.innerText||e.value||e.getAttribute('aria-label')||'').trim();}).filter(Boolean).slice(0,40);
    var text=(document.body?document.body.innerText:'').replace(/\\n{3,}/g,'\\n\\n');
    return 'title: '+document.title+'\\nurl: '+location.href+'\\n\\nform fields:\\n'+(fields.join('\\n')||'none')+'\\n\\nbuttons: '+(buttons.join(' | ')||'none')+'\\n\\npage text:\\n'+text.slice(0,12000);
    })()
    """

    private static let fillJavaScript = """
    function(field,value){\(sharedJavaScriptHelpers)
    var want=field.toLowerCase().trim();
    var els=[].slice.call(document.querySelectorAll('input,textarea,select,[contenteditable="true"]')).filter(function(e){return vis(e)&&e.type!=='hidden';});
    var el=els.find(function(e){return lab(e).toLowerCase()===want;})||els.find(function(e){return lab(e).toLowerCase().indexOf(want)>=0;})||els.find(function(e){return (e.name||'').toLowerCase().indexOf(want)>=0;});
    if(!el)return 'NOTFOUND';
    if(el.type==='password')return 'PASSWORD';
    el.focus();
    if(el.isContentEditable){el.innerText=value;}
    else if(el.tagName==='SELECT'){var o=[].slice.call(el.options).find(function(o){return o.text.toLowerCase().indexOf(value.toLowerCase())>=0||o.value===value;});if(!o)return 'NOOPTION';el.value=o.value;}
    else if(el.type==='checkbox'||el.type==='radio'){var on=/^(true|yes|on|1|checked)$/i.test(value);if(el.checked!==on)el.click();}
    else{var proto=el.tagName==='TEXTAREA'?HTMLTextAreaElement.prototype:HTMLInputElement.prototype;Object.getOwnPropertyDescriptor(proto,'value').set.call(el,value);}
    el.dispatchEvent(new Event('input',{bubbles:true}));el.dispatchEvent(new Event('change',{bubbles:true}));
    return 'OK '+(lab(el)||'the field');
    }
    """

    private static let clickJavaScript = """
    function(want){\(sharedJavaScriptHelpers)
    want=want.toLowerCase().trim();
    var els=[].slice.call(document.querySelectorAll('a,button,[role=button],[role=link],[role=tab],[role=menuitem],[role=option],input[type=submit],input[type=button],summary')).filter(vis);
    function name(e){return (e.innerText||e.value||e.getAttribute('aria-label')||e.title||'').trim().toLowerCase();}
    var el=els.find(function(e){return name(e)===want;})||els.find(function(e){return name(e).indexOf(want)>=0;});
    if(!el)return 'NOTFOUND';
    el.scrollIntoView({block:'center'});el.click();
    return 'OK '+name(el).slice(0,60);
    }
    """
}

// MARK: - Working in the page while the Mac is locked

/// The page access a locked web job uses (DottieLockedBrowserJob): the page
/// read as numbered parts, and clicks, typing and moves done inside the
/// page through the browser's scripting, so nothing needs the screen, the
/// mouse or the browser in front.
extension DottieBrowser {
    /// The page as text with its parts numbered, or why it can't be read.
    enum NumberedPageRead {
        case page(String)
        case unavailable(reason: String)
    }

    /// How many of a page's parts get a number.
    static let numberedPartLimit = 150

    /// Whether a browser Dottie can script is open.
    static var canScriptABrowser: Bool {
        currentBrowser() != nil
    }

    /// Whether the browser the user uses is the app in front.
    static var browserIsInFront: Bool {
        isBrowser(bundleIdentifier: NSWorkspace.shared.frontmostApplication?.bundleIdentifier)
    }

    static func readNumberedPage() async -> NumberedPageRead {
        guard let browser = currentBrowser() else { return .unavailable(reason: "no browser Dottie can script is open") }
        let pageText = await runPageScript(numberedPageJavaScript, in: browser).trimmingCharacters(in: .whitespacesAndNewlines)
        guard pageText.hasPrefix("title:") else {
            return .unavailable(reason: String(pageText.prefix(200)))
        }
        return .page(pageText)
    }

    /// Clicks a numbered part. "OK", "NOTFOUND" or why it failed.
    static func clickNumberedPart(_ partNumber: Int) async -> String {
        guard let browser = currentBrowser() else { return "NOBROWSER" }
        let script = "(\(clickNumberedPartJavaScript)).apply(null,\(jsonArrayLiteral([partNumber])))"
        return await runPageScript(script, in: browser).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Types into a numbered box (replacing what's there), optionally
    /// pressing Return. "OK", "NOTFOUND", "PASSWORD", "NOTABOX", "NOOPTION".
    static func typeIntoNumberedPart(_ partNumber: Int, text: String, pressesReturn: Bool) async -> String {
        guard let browser = currentBrowser() else { return "NOBROWSER" }
        let script = "(\(typeIntoNumberedPartJavaScript)).apply(null,\(jsonArrayLiteral([partNumber, text, pressesReturn])))"
        return await runPageScript(script, in: browser).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Opens an address in the tab in front, without bringing the browser
    /// forward: inside the page first, else through the browser's own
    /// scripting (a new-tab page runs no page scripts).
    static func openInFrontTabQuietly(_ address: String) async -> String {
        guard let browser = currentBrowser() else { return "NOBROWSER" }
        let script = "location.href=\(jsonArrayLiteral([address]).dropFirst().dropLast());'OK'"
        let pageAnswer = await runPageScript(script, in: browser).trimmingCharacters(in: .whitespacesAndNewlines)
        if pageAnswer == "OK" { return "OK" }
        let quotedAddress = appleScriptString(address)
        let body: String
        switch browser.dialect {
        case .safari:
            body = "if (count of windows) = 0 then\nmake new document with properties {URL:\(quotedAddress)}\nelse\nset URL of current tab of front window to \(quotedAddress)\nend if"
        case .chromium, .arc:
            body = "if (count of windows) = 0 then make new window\nset URL of active tab of front window to \(quotedAddress)"
        }
        let appleScript = "tell application \"\(browser.appName)\"\n\(body)\nend tell"
        let result = await DottieMacActions.runProcess("/usr/bin/osascript", arguments: ["-e", appleScript], timeout: 15)
        return result.exitCode == 0 ? "OK" : "couldn't open it: \(DottieMacActions.shortened(result.errorOutput, to: 200))"
    }

    static func scrollPage(goesDown: Bool) async -> String {
        guard let browser = currentBrowser() else { return "NOBROWSER" }
        let direction = goesDown ? 1 : -1
        return await runPageScript("window.scrollBy(0,\(direction)*Math.round(window.innerHeight*0.8));'OK'", in: browser)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func goBackInPage() async -> String {
        guard let browser = currentBrowser() else { return "NOBROWSER" }
        return await runPageScript("history.back();'OK'", in: browser).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Whether the page in front finished loading.
    static func pageHasLoaded() async -> Bool {
        guard let browser = currentBrowser() else { return true }
        let readyState = await runPageScript("document.readyState", in: browser).trimmingCharacters(in: .whitespacesAndNewlines)
        return readyState == "complete"
    }

    /// A JSON array (numbers, text, true/false) is also a JavaScript literal.
    private static func jsonArrayLiteral(_ values: [Any]) -> String {
        guard let data = try? JSONSerialization.data(withJSONObject: values) else { return "[]" }
        return String(decoding: data, as: UTF8.self)
    }

    /// Numbers every visible link, button and box ([12]) and lists them
    /// with their words, kind and value (never a password's), then the
    /// page's text. Numbers from the last read are cleared first.
    private static var numberedPageJavaScript: String {
        #"""
        (function(){\#(sharedJavaScriptHelpers)
        var old=document.querySelectorAll('[data-dottie-part]');for(var i=0;i<old.length;i++){old[i].removeAttribute('data-dottie-part');}
        var sel='a[href],button,input,textarea,select,[contenteditable="true"],[role=button],[role=link],[role=tab],[role=menuitem],[role=option],[role=checkbox],[role=searchbox],[role=textbox],[role=combobox],summary';
        var els=[].slice.call(document.querySelectorAll(sel)).filter(function(e){return vis(e)&&e.type!=='hidden'&&!e.disabled;}).slice(0,\#(numberedPartLimit));
        var lines=[];
        els.forEach(function(e,i){var n=i+1;e.setAttribute('data-dottie-part',String(n));
        var tag=e.tagName.toLowerCase();var isBox=tag==='input'||tag==='textarea'||tag==='select'||e.isContentEditable;
        var kind=tag==='a'?'link':tag==='input'?('box:'+(e.type||'text')):tag==='textarea'?'box':tag==='select'?'dropdown':e.isContentEditable?'box':(e.getAttribute('role')||tag);
        var name=isBox?lab(e):(e.innerText||e.value||e.getAttribute('aria-label')||e.title||'');
        name=String(name).replace(/\s+/g,' ').trim().slice(0,80).replace(/"/g,"'");
        var v='';
        if((tag==='input'||tag==='textarea')&&e.value&&e.type!=='password'&&e.type!=='checkbox'&&e.type!=='radio'){v=' = "'+String(e.value).slice(0,40).replace(/"/g,"'")+'"';}
        if(tag==='select'&&e.selectedOptions&&e.selectedOptions[0]){v=' = "'+e.selectedOptions[0].text.slice(0,40)+'"';}
        if(e.type==='checkbox'||e.type==='radio'){v=e.checked?' (checked)':' (not checked)';}
        lines.push('['+n+'] '+kind+' "'+name+'"'+v);});
        var text=(document.body?document.body.innerText:'').replace(/\n{3,}/g,'\n\n').slice(0,\#(DottieLockedBrowserPlan.pageTextCharacterLimit));
        return 'title: '+document.title+'\nurl: '+location.href+'\n\nparts:\n'+(lines.join('\n')||'none')+'\n\npage text:\n'+text;
        })()
        """#
    }

    private static let clickNumberedPartJavaScript = #"""
    function(n){var e=document.querySelector('[data-dottie-part="'+n+'"]');
    if(!e)return 'NOTFOUND';
    e.scrollIntoView({block:'center'});
    if(e.focus)e.focus();
    e.click();
    return 'OK';}
    """#

    private static let typeIntoNumberedPartJavaScript = #"""
    function(n,value,enter){var e=document.querySelector('[data-dottie-part="'+n+'"]');
    if(!e)return 'NOTFOUND';
    if(e.type==='password')return 'PASSWORD';
    e.scrollIntoView({block:'center'});if(e.focus)e.focus();
    if(e.isContentEditable){e.innerText=value;}
    else if(e.tagName==='SELECT'){var o=[].slice.call(e.options).find(function(o){return o.text.toLowerCase().indexOf(value.toLowerCase())>=0||o.value===value;});if(!o)return 'NOOPTION';e.value=o.value;}
    else if(e.tagName==='INPUT'||e.tagName==='TEXTAREA'){var proto=e.tagName==='TEXTAREA'?HTMLTextAreaElement.prototype:HTMLInputElement.prototype;Object.getOwnPropertyDescriptor(proto,'value').set.call(e,value);}
    else return 'NOTABOX';
    e.dispatchEvent(new Event('input',{bubbles:true}));e.dispatchEvent(new Event('change',{bubbles:true}));
    if(enter){var k={key:'Enter',code:'Enter',keyCode:13,which:13,bubbles:true,cancelable:true};
    var carriesOn=e.dispatchEvent(new KeyboardEvent('keydown',k));e.dispatchEvent(new KeyboardEvent('keypress',k));e.dispatchEvent(new KeyboardEvent('keyup',k));
    if(carriesOn&&e.form){if(e.form.requestSubmit){e.form.requestSubmit();}else{e.form.submit();}}}
    return 'OK';}
    """#
}

// MARK: - A whole page from whichever tab has it

/// For copy_page_to_sheet and screen jobs that name a page: the tab that
/// already has the page, in any browser Dottie can script, read whole (its
/// tables row by row) or brought to the front. On Wasee's Mac (14 Dec) the
/// directory was open in Brave, the job said Chrome, and Safari opened on
/// a blank page instead.
extension DottieBrowser {
    enum WholePageRead: Equatable {
        case page(title: String, address: String, text: String, wasCut: Bool, browserName: String)
        /// No open tab matches, and none is in front to read.
        case notOpen
        case unavailable(reason: String)
    }

    /// Reads the tab matching `pageWords` (an address or words from its
    /// title) in any open browser, or the front tab of the user's browser
    /// when the words are empty.
    static func readWholePage(matching pageWords: String) async -> WholePageRead {
        let trimmedPageWords = pageWords.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let located = await locateTab(matching: trimmedPageWords) else {
            return .notOpen
        }
        let pageScript = wholePageJavaScript(characterLimit: DottiePageToSheetPlan.pageCharacterLimit)
        let output = await runPageScript(pageScript, in: located.browser, windowIndex: located.windowIndex, tabIndex: located.tabIndex)
        guard let outputData = output.trimmingCharacters(in: .whitespacesAndNewlines).data(using: .utf8),
              let pageObject = (try? JSONSerialization.jsonObject(with: outputData)) as? [String: Any],
              let pageText = pageObject["text"] as? String else {
            return .unavailable(reason: String(output.prefix(300)))
        }
        return .page(
            title: (pageObject["title"] as? String) ?? "the page",
            address: (pageObject["url"] as? String) ?? "",
            text: pageText,
            wasCut: (pageObject["cut"] as? Bool) ?? false,
            browserName: located.browser.appName
        )
    }

    /// Brings the tab already showing `address` to the front, in any
    /// browser Dottie can script. False when no open tab has it.
    static func bringOpenTabForward(address: String) async -> Bool {
        let wantedAddress = DottiePageToSheetPlan.comparableAddress(address)
        guard !wantedAddress.isEmpty else { return false }
        for openBrowser in openBrowsers() {
            guard let browser = openBrowser.scriptable, let tabs = await readTabs(in: browser) else { continue }
            // A bare site ("youtube.com") only matches its home page, so a
            // job never takes over a video or page the user has open there.
            let matchesUnderThePage = wantedAddress.contains("/")
            guard let tab = tabs.first(where: { DottiePageToSheetPlan.comparableAddress($0.url) == wantedAddress })
                ?? tabs.first(where: { matchesUnderThePage && DottiePageToSheetPlan.comparableAddress($0.url).hasPrefix(wantedAddress) }) else { continue }
            _ = await select(tab, in: browser)
            DottieLog.notice("🌐 Used the tab that already had the page, in \(browser.appName)")
            return true
        }
        return false
    }

    private struct LocatedTab {
        let browser: Browser
        let windowIndex: Int?
        let tabIndex: Int?
    }

    private static func locateTab(matching pageWords: String) async -> LocatedTab? {
        if !pageWords.isEmpty {
            for openBrowser in openBrowsers() {
                guard let browser = openBrowser.scriptable, let tabs = await readTabs(in: browser) else { continue }
                if let matchIndex = DottiePageToSheetPlan.bestTabIndex(matching: pageWords, tabs: tabs.map { (title: $0.title, address: $0.url) }) {
                    return LocatedTab(browser: browser, windowIndex: tabs[matchIndex].windowIndex, tabIndex: tabs[matchIndex].tabIndex)
                }
            }
        }
        guard let browser = currentBrowser() else { return nil }
        return LocatedTab(browser: browser, windowIndex: nil, tabIndex: nil)
    }

    /// Runs a script in one tab (by window and tab number), or in the
    /// front tab when they're nil.
    private static func runPageScript(_ javaScript: String, in browser: Browser, windowIndex: Int?, tabIndex: Int?) async -> String {
        guard let windowIndex, let tabIndex else { return await runPageScript(javaScript, in: browser) }
        let quotedJavaScript = appleScriptString(javaScript)
        let script: String
        switch browser.dialect {
        case .safari:
            script = "tell application \"Safari\" to do JavaScript \(quotedJavaScript) in tab \(tabIndex) of window \(windowIndex)"
        case .chromium:
            script = "tell application \"\(browser.appName)\" to execute tab \(tabIndex) of window \(windowIndex) javascript \(quotedJavaScript)"
        case .arc:
            script = "tell application \"Arc\" to tell window \(windowIndex) to tell tab \(tabIndex) to execute javascript \(quotedJavaScript)"
        }
        let result = await DottieMacActions.runProcess("/usr/bin/osascript", arguments: ["-e", script], timeout: 30)
        guard result.exitCode == 0 else {
            let errorText = result.errorOutput
            if errorText.localizedCaseInsensitiveContains("javascript") {
                return "\(browser.appName) doesn't let Dottie read pages yet. call browser with action enable_page_access (it asks the user first), or tell the user: \(enableInstructions(for: browser))"
            }
            if errorText.contains("-1743") || errorText.localizedCaseInsensitiveContains("not authorized") {
                return automationBlockedMessage(browser)
            }
            return "couldn't reach the page: \(DottieMacActions.shortened(errorText, to: 200))"
        }
        return result.output
    }

    /// The page's tables row by row ("cell | cell | cell", a cell's lines
    /// joined with " / "), or its text when it has no real table, as JSON.
    static func wholePageJavaScript(characterLimit: Int) -> String {
        #"""
        (function(){
        function clean(t){return String(t||'').replace(/\s+/g,' ').trim();}
        var out=[];var rowCount=0;
        [].slice.call(document.querySelectorAll('table')).forEach(function(table){
          var rows=[].slice.call(table.rows||[]);
          if(rows.length<3)return;
          out.push('TABLE');
          rows.forEach(function(row){
            var cells=[].slice.call(row.cells).map(function(cell){
              var parts=String(cell.innerText||cell.textContent||'').split('\n').map(clean).filter(function(p){return p.length>0;});
              [].slice.call(cell.querySelectorAll('a[href^="http"]')).forEach(function(a){var h=a.getAttribute('href');if(parts.join(' ').indexOf(h)<0&&clean(a.innerText).indexOf('.')<0){parts.push(h);}});
              return parts.join(' / ');
            });
            if(cells.join('').length>0){out.push(cells.join(' | '));rowCount++;}
          });
        });
        var text=rowCount>=3?out.join('\n'):(document.body?document.body.innerText:'');
        text=text.replace(/\n{3,}/g,'\n\n');
        var limit=\#(characterLimit);
        return JSON.stringify({title:document.title,url:location.href,text:text.slice(0,limit),cut:text.length>limit});
        })()
        """#
    }
}
