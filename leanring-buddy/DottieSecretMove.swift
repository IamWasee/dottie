//
//  DottieSecretMove.swift
//  leanring-buddy
//
//  Moving a secret Dottie used to keep in a plain file or in UserDefaults
//  (a readable .plist in ~/Library/Preferences) into the login Keychain.
//  The Worker's app secret typed in Settings, the Home Assistant token and
//  the Hue key lived outside the Keychain until the security review
//  (OWASP MASVS-STORAGE-1, Kroll's "plaintext secrets in plist files").
//  Foundation only, so the decision can be unit tested.
//

import Foundation

enum DottieSecretMove {
    /// What to do with the old copy of a secret.
    enum Outcome: Equatable {
        /// There was no old copy.
        case nothingToMove
        /// The Keychain has it now; the old copy should be removed.
        case movedRemoveOldCopy
        /// The Keychain already had one (it wins); the old copy should be removed.
        case keychainAlreadyHadOneRemoveOldCopy
        /// The Keychain refused it; keep the old copy so nothing is lost.
        case keychainRefusedKeepOldCopy
    }

    /// Decides, and saves into the Keychain when needed, through the
    /// `saveInKeychain` closure (true when the Keychain kept it).
    static func move(oldCopy: String?, keychainValue: String?, saveInKeychain: (String) -> Bool) -> Outcome {
        let trimmedOldCopy = oldCopy?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !trimmedOldCopy.isEmpty else { return .nothingToMove }
        if let keychainValue, !keychainValue.isEmpty { return .keychainAlreadyHadOneRemoveOldCopy }
        return saveInKeychain(trimmedOldCopy) ? .movedRemoveOldCopy : .keychainRefusedKeepOldCopy
    }

    /// True when the outcome means the old copy may go.
    static func removesOldCopy(_ outcome: Outcome) -> Bool {
        outcome == .movedRemoveOldCopy || outcome == .keychainAlreadyHadOneRemoveOldCopy
    }
}
