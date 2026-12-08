//
//  SecretMoveTests.swift
//  leanring-buddyTests
//
//  Unit and journey tests for DottieSecretMove: a secret an older Dottie
//  kept in UserDefaults or a plain file goes into the Keychain, and the old
//  copy is removed only once the Keychain really has one.
//

import Foundation
import Testing
@testable import Dottie

struct SecretMoveTests {

    @Test func noOldCopyMeansNothingToMoveAndNothingSaved() {
        var savedSecrets: [String] = []
        let outcome = DottieSecretMove.move(oldCopy: nil, keychainValue: nil) { savedSecrets.append($0); return true }

        #expect(outcome == .nothingToMove)
        #expect(savedSecrets.isEmpty)
        #expect(!DottieSecretMove.removesOldCopy(outcome))
    }

    @Test func blankOldCopyCountsAsNoOldCopy() {
        var savedSecrets: [String] = []
        let outcome = DottieSecretMove.move(oldCopy: "   \n", keychainValue: nil) { savedSecrets.append($0); return true }

        #expect(outcome == .nothingToMove)
        #expect(savedSecrets.isEmpty)
    }

    @Test func oldCopyIsSavedTrimmedAndThenMayBeRemoved() {
        var savedSecrets: [String] = []
        let outcome = DottieSecretMove.move(oldCopy: "  s3cret-value \n", keychainValue: nil) { savedSecrets.append($0); return true }

        #expect(outcome == .movedRemoveOldCopy)
        #expect(savedSecrets == ["s3cret-value"])
        #expect(DottieSecretMove.removesOldCopy(outcome))
    }

    @Test func keychainValueWinsAndIsNotOverwritten() {
        var savedSecrets: [String] = []
        let outcome = DottieSecretMove.move(oldCopy: "old", keychainValue: "newer") { savedSecrets.append($0); return true }

        #expect(outcome == .keychainAlreadyHadOneRemoveOldCopy)
        #expect(savedSecrets.isEmpty)
        #expect(DottieSecretMove.removesOldCopy(outcome))
    }

    @Test func emptyKeychainValueDoesNotCountAsHavingOne() {
        var savedSecrets: [String] = []
        let outcome = DottieSecretMove.move(oldCopy: "old", keychainValue: "") { savedSecrets.append($0); return true }

        #expect(outcome == .movedRemoveOldCopy)
        #expect(savedSecrets == ["old"])
    }

    @Test func refusedKeychainKeepsTheOldCopy() {
        let outcome = DottieSecretMove.move(oldCopy: "old", keychainValue: nil) { _ in false }

        #expect(outcome == .keychainRefusedKeepOldCopy)
        #expect(!DottieSecretMove.removesOldCopy(outcome))
    }

    /// Journey: an older Dottie's secret in a pretend UserDefaults store is
    /// moved into a pretend Keychain, the old copy goes, and a second launch
    /// finds nothing left to move.
    @Test func secondLaunchAfterAMoveHasNothingLeftToMove() {
        var pretendUserDefaults: [String: String] = ["clickyAppSharedSecret": "abc123"]
        var pretendKeychain: [String: String] = [:]

        for _ in 0..<2 {
            let outcome = DottieSecretMove.move(
                oldCopy: pretendUserDefaults["clickyAppSharedSecret"],
                keychainValue: pretendKeychain["app-secret"]
            ) { secret in
                pretendKeychain["app-secret"] = secret
                return true
            }
            if DottieSecretMove.removesOldCopy(outcome) {
                pretendUserDefaults["clickyAppSharedSecret"] = nil
            }
        }

        #expect(pretendKeychain["app-secret"] == "abc123")
        #expect(pretendUserDefaults["clickyAppSharedSecret"] == nil)
    }
}
