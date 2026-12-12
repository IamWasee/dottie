//
//  DottieMinimumVersionPlan.swift
//  leanring-buddy
//
//  The pure parts of the minimum version gate (security review, Wasee 12
//  Dec): which version this copy tells the Worker, how Gemini CLI's key
//  carries it, whether the Worker's minimum means this copy must update, and
//  reading that minimum from /health or a 426 answer. Foundation only, so it
//  can be unit tested. The Worker's side is worker/src/appVersion.ts.
//

import Foundation

enum DottieMinimumVersionPlan {
    /// The header every request to the Worker carries (ClickyWorkerConfiguration).
    static let appVersionHeaderName = "x-dottie-app-version"

    /// What a copy built in Xcode sends. The Worker always answers it, so
    /// Run in Xcode and the unit tests never hit the gate.
    static let developmentVersion = "development"

    /// HTTP 426 Upgrade Required: the Worker's answer to a copy that is too old.
    static let updateRequiredStatusCode = 426

    /// The project's own MARKETING_VERSION. Releases always set 1.0.N, so a
    /// copy that still says 1.0 was built by hand, not released.
    static let unreleasedBundleVersion = "1.0"

    static func versionToSend(bundleVersion: String, isDebugBuild: Bool) -> String {
        let trimmedBundleVersion = bundleVersion.trimmingCharacters(in: .whitespacesAndNewlines)
        if isDebugBuild || trimmedBundleVersion.isEmpty || trimmedBundleVersion == unreleasedBundleVersion {
            return developmentVersion
        }
        return trimmedBundleVersion
    }

    /// Gemini CLI can only send a key, so the version goes on its end
    /// ("secret:install-id:v1.0.92"). The Worker strips it before checking the secret.
    static func passthroughKeySuffix(versionToSend: String) -> String {
        ":v" + versionToSend
    }

    /// "1.0.91" is older than "1.0.92"; "1.0.100" isn't. Parts compare as numbers.
    static func isVersion(_ version: String, olderThan minimumVersion: String) -> Bool {
        let versionParts = version.split(separator: ".").map { Int($0) ?? 0 }
        let minimumParts = minimumVersion.split(separator: ".").map { Int($0) ?? 0 }
        for index in 0..<max(versionParts.count, minimumParts.count) {
            let versionPart = index < versionParts.count ? versionParts[index] : 0
            let minimumPart = index < minimumParts.count ? minimumParts[index] : 0
            if versionPart != minimumPart { return versionPart < minimumPart }
        }
        return false
    }

    /// Whether this copy must update before the Worker answers it again.
    static func mustUpdate(versionToSend: String, minimumVersion: String?) -> Bool {
        guard let minimumVersion, isReleaseVersion(minimumVersion) else { return false }
        if versionToSend == developmentVersion { return false }
        return isVersion(versionToSend, olderThan: minimumVersion)
    }

    /// The minimum in /health's answer, or nil when the gate is off or the answer isn't Dottie's.
    static func minimumVersion(fromHealthAnswer answerData: Data) -> String? {
        guard let answerObject = (try? JSONSerialization.jsonObject(with: answerData)) as? [String: Any],
              answerObject["ok"] as? Bool == true,
              let minimumVersion = answerObject["minimumAppVersion"] as? String,
              isReleaseVersion(minimumVersion) else {
            return nil
        }
        return minimumVersion
    }

    /// The version a 426 answer asks for, or nil when the body doesn't say.
    static func minimumVersion(fromRefusalBody refusalBody: Data) -> String? {
        guard let refusalObject = (try? JSONSerialization.jsonObject(with: refusalBody)) as? [String: Any],
              let minimumVersion = refusalObject["minimumAppVersion"] as? String,
              isReleaseVersion(minimumVersion) else {
            return nil
        }
        return minimumVersion
    }

    /// The words under the title of the Update Dottie window.
    static func explanation(currentVersion: String, requiredVersion: String) -> String {
        "This copy (\(currentVersion)) is too old to keep working. Dottie \(requiredVersion) or newer is needed, and updating takes about a minute."
    }

    private static func isReleaseVersion(_ version: String) -> Bool {
        let parts = version.split(separator: ".", omittingEmptySubsequences: false)
        return (1...4).contains(parts.count) && parts.allSatisfy { !$0.isEmpty && $0.allSatisfy(\.isNumber) }
    }
}
