//
//  MinimumVersionGateTests.swift
//  leanring-buddyTests
//
//  The minimum version gate's pure parts (DottieMinimumVersionPlan): which
//  version this copy sends, whether the Worker's minimum means it must
//  update, and reading that minimum from /health and from a 426 answer.
//  The Worker's side is tested in worker/test/appVersion.test.ts.
//

import Foundation
import Testing
@testable import Dottie

struct MinimumVersionGateTests {
    // MARK: - The version this copy sends

    @Test func aReleasedCopySendsItsVersion() {
        #expect(DottieMinimumVersionPlan.versionToSend(bundleVersion: "1.0.92", isDebugBuild: false) == "1.0.92")
        #expect(DottieMinimumVersionPlan.versionToSend(bundleVersion: " 1.0.92\n", isDebugBuild: false) == "1.0.92")
    }

    @Test func aCopyBuiltInXcodeSaysDevelopment() {
        #expect(DottieMinimumVersionPlan.versionToSend(bundleVersion: "1.0.92", isDebugBuild: true) == "development")
        #expect(DottieMinimumVersionPlan.versionToSend(bundleVersion: "1.0", isDebugBuild: false) == "development")
        #expect(DottieMinimumVersionPlan.versionToSend(bundleVersion: "", isDebugBuild: false) == "development")
    }

    @Test func theTestHostIsNeverGated() {
        #expect(DottieMinimumVersionPlan.mustUpdate(versionToSend: DottieMinimumVersionGate.versionToSend, minimumVersion: "99.0.0") == false)
    }

    @Test func geminiCLIsKeyCarriesTheVersionOnItsEnd() {
        #expect(DottieMinimumVersionPlan.passthroughKeySuffix(versionToSend: "1.0.92") == ":v1.0.92")
        #expect(DottieMinimumVersionPlan.passthroughKeySuffix(versionToSend: "development") == ":vdevelopment")
        #expect(ClickyWorkerConfiguration.passthroughAPIKey.hasSuffix(":v" + DottieMinimumVersionGate.versionToSend))
    }

    @Test func everyWorkerRequestSaysItsVersion() {
        var request = URLRequest(url: URL(string: "https://worker.test/chat")!)
        ClickyWorkerConfiguration.applyAuthenticationHeaders(to: &request)
        #expect(request.value(forHTTPHeaderField: "x-dottie-app-version") == DottieMinimumVersionGate.versionToSend)
    }

    // MARK: - Who must update

    @Test func comparingVersionsGoesPartByPartAsNumbers() {
        #expect(DottieMinimumVersionPlan.isVersion("1.0.91", olderThan: "1.0.92"))
        #expect(!DottieMinimumVersionPlan.isVersion("1.0.92", olderThan: "1.0.92"))
        #expect(!DottieMinimumVersionPlan.isVersion("1.0.100", olderThan: "1.0.92"))
        #expect(DottieMinimumVersionPlan.isVersion("1.0", olderThan: "1.0.1"))
        #expect(!DottieMinimumVersionPlan.isVersion("2", olderThan: "1.9.9"))
    }

    @Test func anOlderCopyMustUpdate() {
        #expect(DottieMinimumVersionPlan.mustUpdate(versionToSend: "1.0.91", minimumVersion: "1.0.92"))
        #expect(DottieMinimumVersionPlan.mustUpdate(versionToSend: "0.9", minimumVersion: "1.0.92"))
    }

    @Test func theMinimumANewerCopyOrDevelopmentMayGoOn() {
        #expect(!DottieMinimumVersionPlan.mustUpdate(versionToSend: "1.0.92", minimumVersion: "1.0.92"))
        #expect(!DottieMinimumVersionPlan.mustUpdate(versionToSend: "1.0.93", minimumVersion: "1.0.92"))
        #expect(!DottieMinimumVersionPlan.mustUpdate(versionToSend: "development", minimumVersion: "1.0.92"))
    }

    @Test func nobodyIsGatedWhileTheGateIsOffOrTheMinimumIsNonsense() {
        #expect(!DottieMinimumVersionPlan.mustUpdate(versionToSend: "0.1", minimumVersion: nil))
        #expect(!DottieMinimumVersionPlan.mustUpdate(versionToSend: "0.1", minimumVersion: ""))
        #expect(!DottieMinimumVersionPlan.mustUpdate(versionToSend: "0.1", minimumVersion: "latest"))
        #expect(!DottieMinimumVersionPlan.mustUpdate(versionToSend: "0.1", minimumVersion: "1..2"))
    }

    // MARK: - Reading the Worker's answers

    @Test func healthSaysTheMinimum() {
        let answer = Data(#"{"ok":true,"app":"dottie","hasModelKey":true,"minimumAppVersion":"1.0.92"}"#.utf8)
        #expect(DottieMinimumVersionPlan.minimumVersion(fromHealthAnswer: answer) == "1.0.92")
    }

    @Test func healthWithTheGateOffOrFromAnOlderWorkerSaysNothing() {
        #expect(DottieMinimumVersionPlan.minimumVersion(fromHealthAnswer: Data(#"{"ok":true,"minimumAppVersion":null}"#.utf8)) == nil)
        #expect(DottieMinimumVersionPlan.minimumVersion(fromHealthAnswer: Data(#"{"ok":true,"app":"dottie","hasModelKey":true}"#.utf8)) == nil)
        #expect(DottieMinimumVersionPlan.minimumVersion(fromHealthAnswer: Data(#"{"ok":false,"minimumAppVersion":"1.0.92"}"#.utf8)) == nil)
        #expect(DottieMinimumVersionPlan.minimumVersion(fromHealthAnswer: Data("<html>not json</html>".utf8)) == nil)
    }

    @Test func aRefusalSaysTheVersionNeeded() {
        let refusal = Data(#"{"error":"This copy of Dottie is too old.","updateRequired":true,"minimumAppVersion":"1.0.95"}"#.utf8)
        #expect(DottieMinimumVersionPlan.minimumVersion(fromRefusalBody: refusal) == "1.0.95")
        #expect(DottieMinimumVersionPlan.minimumVersion(fromRefusalBody: Data(#"{"error":"busy"}"#.utf8)) == nil)
        #expect(DottieMinimumVersionPlan.minimumVersion(fromRefusalBody: Data()) == nil)
    }

    @Test func theWindowSaysBothVersions() {
        let explanation = DottieMinimumVersionPlan.explanation(currentVersion: "1.0.91", requiredVersion: "1.0.92")
        #expect(explanation.contains("1.0.91"))
        #expect(explanation.contains("1.0.92"))
    }

    @Test func onlyA426Counts() {
        #expect(DottieMinimumVersionPlan.updateRequiredStatusCode == 426)
    }

    // MARK: - Speed: every request asks for the version

    @Test func workingOutTheVersionIsQuick() {
        let startTime = Date()
        for _ in 0..<10_000 {
            _ = DottieMinimumVersionGate.versionToSend
            _ = DottieMinimumVersionPlan.mustUpdate(versionToSend: "1.0.100", minimumVersion: "1.0.92")
        }
        #expect(Date().timeIntervalSince(startTime) < 1.0)
    }
}
