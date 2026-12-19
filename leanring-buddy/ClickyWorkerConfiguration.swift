//
//  ClickyWorkerConfiguration.swift
//  leanring-buddy
//
//  Where the app finds its Cloudflare Worker proxy. The Worker holds the
//  Gemini API key; the app only knows the Worker's URL and, optionally, a
//  shared secret that stops strangers from spending your free-tier quota.
//
//  Both values come from Info.plist so nothing needs to change in code:
//    ClickyWorkerBaseURL     e.g. https://dottie.yourname.workers.dev
//    ClickyAppSharedSecret   optional, must match APP_SHARED_SECRET on the Worker
//
//  The Release workflow writes them in when it builds Dottie.dmg. A copy
//  built without them asks for the address in Settings instead, which is
//  saved in UserDefaults and wins over Info.plist.
//

import Foundation

enum ClickyWorkerConfiguration {
    private static let placeholderWorkerBaseURL = "https://your-worker-name.your-subdomain.workers.dev"
    /// Set from Settings when the app wasn't built with an address.
    static let userWorkerBaseURLDefaultsKey = "clickyWorkerBaseURL"
    /// Where older versions kept the secret typed in Settings; now only read once to move it to the Keychain.
    static let userAppSharedSecretDefaultsKey = "clickyAppSharedSecret"
    private static let installIdentifierDefaultsKey = "dottieInstallIdentifier"

    /// The address this copy of Dottie was built with, if any.
    static var builtInWorkerBaseURL: String? {
        guard let bundledBaseURL = AppBundleConfiguration.stringValue(forKey: "ClickyWorkerBaseURL"),
              bundledBaseURL != placeholderWorkerBaseURL else { return nil }
        return bundledBaseURL
    }

    private static var userWorkerBaseURL: String? {
        let savedBaseURL = UserDefaults.standard.string(forKey: userWorkerBaseURLDefaultsKey)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return savedBaseURL.isEmpty ? nil : savedBaseURL
    }

    static var workerBaseURL: String {
        let configuredBaseURL = userWorkerBaseURL
            ?? builtInWorkerBaseURL
            ?? placeholderWorkerBaseURL
        // Tolerate a trailing slash so "https://x.workers.dev/" + "/chat" still works.
        return configuredBaseURL.hasSuffix("/") ? String(configuredBaseURL.dropLast()) : configuredBaseURL
    }

    static var isWorkerConfigured: Bool {
        workerBaseURL != placeholderWorkerBaseURL && URL(string: workerBaseURL)?.host != nil
    }

    /// The shared secret from Settings, else the one Dottie was built with.
    static var appSharedSecret: String? {
        let savedSecret = userAppSharedSecret.trimmingCharacters(in: .whitespacesAndNewlines)
        return savedSecret.isEmpty ? AppBundleConfiguration.stringValue(forKey: "ClickyAppSharedSecret") : savedSecret
    }

    /// Where the secret typed in Settings is kept: the login Keychain. It
    /// used to be in UserDefaults, a plain .plist any app could read.
    private static let userAppSharedSecretKeychainServer = "Dottie server"
    private static let userAppSharedSecretKeychainName = "app-secret"

    /// The secret typed in Settings ("" when none). Setting "" removes it.
    static var userAppSharedSecret: String {
        get {
            _ = movedUserAppSharedSecretOutOfUserDefaults
            // UserDefaults only still has one when the Keychain refused it.
            return DottieToolsKeychain.value(server: userAppSharedSecretKeychainServer, name: userAppSharedSecretKeychainName)
                ?? UserDefaults.standard.string(forKey: userAppSharedSecretDefaultsKey)
                ?? ""
        }
        set {
            _ = movedUserAppSharedSecretOutOfUserDefaults
            if DottieToolsKeychain.setValue(newValue, server: userAppSharedSecretKeychainServer, name: userAppSharedSecretKeychainName) {
                UserDefaults.standard.removeObject(forKey: userAppSharedSecretDefaultsKey)
            } else {
                // The Keychain refused it: keep it where it used to be, so it still works.
                UserDefaults.standard.set(newValue, forKey: userAppSharedSecretDefaultsKey)
            }
        }
    }

    /// Moves a secret saved by an older Dottie from UserDefaults into the
    /// Keychain, once per launch (a static let runs its closure once, safely
    /// from any thread), and removes the UserDefaults copy once the Keychain
    /// has it.
    private static let movedUserAppSharedSecretOutOfUserDefaults: Void = {
        let outcome = DottieSecretMove.move(
            oldCopy: UserDefaults.standard.string(forKey: userAppSharedSecretDefaultsKey),
            keychainValue: DottieToolsKeychain.value(server: userAppSharedSecretKeychainServer, name: userAppSharedSecretKeychainName),
            saveInKeychain: { secret in
                DottieToolsKeychain.setValue(secret, server: userAppSharedSecretKeychainServer, name: userAppSharedSecretKeychainName)
            }
        )
        if DottieSecretMove.removesOldCopy(outcome) {
            UserDefaults.standard.removeObject(forKey: userAppSharedSecretDefaultsKey)
            DottieLog.notice("Moved the server's app secret from UserDefaults into the Keychain")
        } else if outcome == .keychainRefusedKeepOldCopy {
            DottieLog.warning("The Keychain refused the server's app secret, so it stays in UserDefaults")
        }
    }()

    /// This copy of Dottie's own id, made up the first time it's needed and
    /// kept from then on. The Worker counts each install's requests for the
    /// day under it (worker/src/usageLimits.ts). It says nothing about the
    /// user or the Mac, and it isn't a secret.
    static var installIdentifier: String {
        // Requests start from many threads. Without the lock, two of them
        // on a fresh install could each make a different id, and one
        // request would be counted under an id that was never kept.
        installIdentifierLock.lock()
        defer { installIdentifierLock.unlock() }
        if let savedInstallIdentifier = UserDefaults.standard.string(forKey: installIdentifierDefaultsKey),
           !savedInstallIdentifier.isEmpty {
            return savedInstallIdentifier
        }
        let newInstallIdentifier = UUID().uuidString.lowercased()
        UserDefaults.standard.set(newInstallIdentifier, forKey: installIdentifierDefaultsKey)
        return newInstallIdentifier
    }
    private static let installIdentifierLock = NSLock()

    /// What Gemini CLI and the Gemini passthrough send as their "API key":
    /// the shared secret (any placeholder works without one) with the
    /// install id after it. The Worker checks the first part, counts under
    /// the second, and swaps in the real key. The signed-in user's helper
    /// key comes next (Gemini CLI can't send a sign-in header), and this
    /// copy's version goes on the end for the minimum version gate.
    static var passthroughAPIKey: String {
        (appSharedSecret ?? "clicky-worker") + ":" + installIdentifier
            + DottieAccount.passthroughKeyHelperKeySuffix
            + DottieMinimumVersionPlan.passthroughKeySuffix(versionToSend: DottieMinimumVersionGate.versionToSend)
    }

    static func url(forRoute routePath: String) -> URL {
        URL(string: workerBaseURL + routePath)
            ?? URL(string: placeholderWorkerBaseURL + routePath)!
    }

    enum HealthCheckResult: Equatable {
        case ready
        case missingModelKey
        case unreachable(String)
    }

    /// Asks the Worker's /health route whether it's up and has a model key.
    static func checkHealth(ofBaseURL baseURLText: String) async -> HealthCheckResult {
        var trimmedBaseURL = baseURLText.trimmingCharacters(in: .whitespacesAndNewlines)
        while trimmedBaseURL.hasSuffix("/") { trimmedBaseURL.removeLast() }
        guard let healthURL = URL(string: trimmedBaseURL + "/health"), healthURL.host != nil else {
            return .unreachable("That doesn't look like a web address.")
        }
        var request = URLRequest(url: healthURL)
        request.timeoutInterval = 15
        do {
            let (responseData, response) = try await URLSession.shared.data(for: request)
            guard (response as? HTTPURLResponse)?.statusCode == 200,
                  let responseObject = try JSONSerialization.jsonObject(with: responseData) as? [String: Any],
                  responseObject["ok"] as? Bool == true else {
                return .unreachable("Something answered, but it isn't a Dottie server (an older server may need redeploying).")
            }
            return responseObject["hasModelKey"] as? Bool == false ? .missingModelKey : .ready
        } catch {
            return .unreachable(error.localizedDescription)
        }
    }

    /// Adds the shared-secret header when one is configured, this install's
    /// id, this copy's version (the minimum version gate), and what the request is for (DottieCostCategory, from the file
    /// that made it). Every request to the Worker goes through here so none
    /// of them is ever forgotten.
    static func applyAuthenticationHeaders(to request: inout URLRequest, callerFile: String = #fileID) {
        if let appSharedSecret {
            request.setValue(appSharedSecret, forHTTPHeaderField: "x-clicky-secret")
        }
        request.setValue(installIdentifier, forHTTPHeaderField: "x-dottie-install")
        request.setValue(DottieMinimumVersionGate.versionToSend, forHTTPHeaderField: DottieMinimumVersionPlan.appVersionHeaderName)
        let costCategory = DottieCostCategory.category(forCallerFile: callerFile)
        request.setValue(costCategory, forHTTPHeaderField: DottieCostCategory.headerName)
        // The request that starts a voice ask, screen job, guide or coding
        // build says so once, for the plan's count (DottieFeatureUse).
        if let featureUseHeaderValue = DottieFeatureUse.takeHeaderValue(forCostCategory: costCategory) {
            request.setValue(featureUseHeaderValue, forHTTPHeaderField: DottieFeatureUse.headerName)
        }
        // Signed in to Dottie: the Worker checks this Clerk session token
        // (worker/src/clerkAuth.ts). It's topped up in the background, so
        // adding it never waits.
        if let sessionToken = DottieAccount.usableSessionToken {
            request.setValue(DottieAccountPlan.authorizationHeaderValue(forSessionToken: sessionToken), forHTTPHeaderField: "Authorization")
        }
    }
}
