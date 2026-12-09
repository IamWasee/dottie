//
//  CodeTrustTests.swift
//  leanring-buddyTests
//
//  Tests for DottieCodeTrust: a library is loaded only from inside
//  Dottie.app and only when its signature checks out, so a library planted
//  in a user-writable folder never gets Dottie's permissions.
//

import CryptoKit
import Foundation
import Testing
@testable import Dottie

struct CodeTrustTests {

    private func makeTemporaryFolder() throws -> URL {
        let folderURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("CodeTrustTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folderURL, withIntermediateDirectories: true)
        return folderURL
    }

    // MARK: Inside the bundle

    @Test func fileInsideTheBundleIsInside() {
        let bundleURL = URL(fileURLWithPath: "/Applications/Dottie.app")
        let libraryURL = bundleURL.appendingPathComponent("Contents/Frameworks/libneedle3.dylib")

        #expect(DottieCodeTrust.isFile(libraryURL, insideAppBundle: bundleURL))
    }

    @Test func fileInApplicationSupportIsOutside() {
        let bundleURL = URL(fileURLWithPath: "/Applications/Dottie.app")
        let plantedURL = URL(fileURLWithPath: NSHomeDirectory())
            .appendingPathComponent("Library/Application Support/Dottie/Models/Needle/libneedle3.dylib")

        #expect(!DottieCodeTrust.isFile(plantedURL, insideAppBundle: bundleURL))
    }

    @Test func siblingFolderWithTheSameStartIsOutside() {
        let bundleURL = URL(fileURLWithPath: "/Applications/Dottie.app")
        let lookalikeURL = URL(fileURLWithPath: "/Applications/Dottie.app-evil/libneedle3.dylib")

        #expect(!DottieCodeTrust.isFile(lookalikeURL, insideAppBundle: bundleURL))
    }

    @Test func dotDotOutOfTheBundleIsOutside() {
        let bundleURL = URL(fileURLWithPath: "/Applications/Dottie.app")
        let escapingURL = URL(fileURLWithPath: "/Applications/Dottie.app/Contents/../../evil.dylib")

        #expect(!DottieCodeTrust.isFile(escapingURL, insideAppBundle: bundleURL))
    }

    @Test func theBundleItselfIsNotAFileInsideIt() {
        let bundleURL = URL(fileURLWithPath: "/Applications/Dottie.app")

        #expect(!DottieCodeTrust.isFile(bundleURL, insideAppBundle: bundleURL))
    }

    @Test func symlinkInsideTheBundlePointingOutIsOutside() throws {
        let folderURL = try makeTemporaryFolder()
        defer { try? FileManager.default.removeItem(at: folderURL) }
        let bundleURL = folderURL.appendingPathComponent("Dottie.app", isDirectory: true)
        let frameworksURL = bundleURL.appendingPathComponent("Contents/Frameworks", isDirectory: true)
        try FileManager.default.createDirectory(at: frameworksURL, withIntermediateDirectories: true)
        let outsideFileURL = folderURL.appendingPathComponent("planted.dylib")
        try Data("not a library".utf8).write(to: outsideFileURL)
        let linkURL = frameworksURL.appendingPathComponent("libneedle3.dylib")
        try FileManager.default.createSymbolicLink(at: linkURL, withDestinationURL: outsideFileURL)

        #expect(!DottieCodeTrust.isFile(linkURL, insideAppBundle: bundleURL))
        #expect(DottieCodeTrust.reasonNotToLoadLibrary(at: linkURL, appBundleURL: bundleURL) == "the library isn't inside Dottie.app")
    }

    // MARK: Requirement text

    @Test func requirementNamesTheCertificatesSHA1() {
        let certificateBytes = Data("pretend certificate".utf8)
        let expectedHex = Insecure.SHA1.hash(data: certificateBytes).map { String(format: "%02x", $0) }.joined()

        let requirementText = DottieCodeTrust.leafCertificateRequirementText(forCertificateData: certificateBytes)

        #expect(requirementText == "certificate leaf = H\"\(expectedHex)\"")
        #expect(expectedHex.count == 40)
    }

    @Test func differentCertificatesGiveDifferentRequirements() {
        let first = DottieCodeTrust.leafCertificateRequirementText(forCertificateData: Data([1, 2, 3]))
        let second = DottieCodeTrust.leafCertificateRequirementText(forCertificateData: Data([1, 2, 4]))

        #expect(first != second)
    }

    // MARK: Signatures

    @Test func unsignedFileInsideAnUnsignedBundleIsRefused() throws {
        let folderURL = try makeTemporaryFolder()
        defer { try? FileManager.default.removeItem(at: folderURL) }
        let bundleURL = folderURL.appendingPathComponent("Dottie.app", isDirectory: true)
        let frameworksURL = bundleURL.appendingPathComponent("Contents/Frameworks", isDirectory: true)
        try FileManager.default.createDirectory(at: frameworksURL, withIntermediateDirectories: true)
        let fakeLibraryURL = frameworksURL.appendingPathComponent("libneedle3.dylib")
        try Data("plain text, no signature".utf8).write(to: fakeLibraryURL)

        #expect(DottieCodeTrust.reasonNotToLoadLibrary(at: fakeLibraryURL, appBundleURL: bundleURL) != nil)
    }

    @Test func validlySignedFileInsideAnAdHocBundleIsLoaded() throws {
        let folderURL = try makeTemporaryFolder()
        defer { try? FileManager.default.removeItem(at: folderURL) }
        let bundleURL = folderURL.appendingPathComponent("Dottie.app", isDirectory: true)
        let helpersURL = bundleURL.appendingPathComponent("Contents/Helpers", isDirectory: true)
        try FileManager.default.createDirectory(at: helpersURL, withIntermediateDirectories: true)
        // /bin/ls is signed by Apple; an unsigned "app" around it has no
        // certificate, so only the copy's own validity is checked.
        let signedCopyURL = helpersURL.appendingPathComponent("ls")
        try FileManager.default.copyItem(at: URL(fileURLWithPath: "/bin/ls"), to: signedCopyURL)

        #expect(DottieCodeTrust.signingCertificateData(ofCodeAt: bundleURL) == nil)
        #expect(DottieCodeTrust.reasonNotToLoadLibrary(at: signedCopyURL, appBundleURL: bundleURL) == nil)
    }

    @Test func appleSignedCodeHasACertificate() {
        #expect(DottieCodeTrust.signingCertificateData(ofCodeAt: URL(fileURLWithPath: "/bin/ls")) != nil)
    }

    @Test func libraryOutsideTheBundleIsRefusedBeforeItsSignatureIsRead() {
        let bundleURL = URL(fileURLWithPath: "/Applications/Dottie.app")

        #expect(DottieCodeTrust.reasonNotToLoadLibrary(at: URL(fileURLWithPath: "/bin/ls"), appBundleURL: bundleURL)
            == "the library isn't inside Dottie.app")
    }

    // MARK: The engine uses the check

    @Test func engineRefusedByItsCheckNeverOpensTheLibrary() async throws {
        let folderURL = try makeTemporaryFolder()
        defer { try? FileManager.default.removeItem(at: folderURL) }
        let plantedLibraryURL = folderURL.appendingPathComponent("libneedle3.dylib")
        try Data("planted".utf8).write(to: plantedLibraryURL)
        let weightsURL = folderURL.appendingPathComponent("needle3.cact")
        try Data().write(to: weightsURL)
        let engine = DottieNeedleEngine(
            libraryURL: plantedLibraryURL,
            needleWeightsURL: weightsURL,
            whistleWeightsURL: nil,
            reasonNotToLoadLibrary: { libraryURL in
                DottieCodeTrust.reasonNotToLoadLibrary(at: libraryURL, appBundleURL: URL(fileURLWithPath: "/Applications/Dottie.app"))
            }
        )

        let isReady = await engine.prepare()
        let failureReason = await engine.lastFailureReason

        #expect(!isReady)
        #expect(failureReason == "Dottie didn't load the on-Mac engine because the library isn't inside Dottie.app.")
    }
}
