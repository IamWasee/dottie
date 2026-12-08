//
//  DottieCodeTrust.swift
//  leanring-buddy
//
//  Checks code before Dottie loads it into herself. Dottie holds Screen
//  Recording, Accessibility, the microphone and Apple events, so any library
//  she loads gets all of that too. Release builds run with the hardened
//  runtime, but a self-signed certificate has no Apple team id, so macOS's
//  own library validation can't be used (it would refuse Dottie's own
//  Needle engine). This does the same check by hand: a library is loaded
//  only from inside Dottie.app and only when it is signed by the same
//  certificate as Dottie herself (or, in an ad-hoc build, validly signed).
//

import CryptoKit
import Foundation
import Security

enum DottieCodeTrust {
    /// True when the file sits inside the app bundle (after resolving
    /// symlinks and ".."), so a library planted in a folder anyone can write
    /// to, like Application Support, is never loaded.
    nonisolated static func isFile(_ fileURL: URL, insideAppBundle appBundleURL: URL) -> Bool {
        let resolvedFilePath = fileURL.standardizedFileURL.resolvingSymlinksInPath().path
        let resolvedBundlePath = appBundleURL.standardizedFileURL.resolvingSymlinksInPath().path
        let bundlePathWithSlash = resolvedBundlePath.hasSuffix("/") ? resolvedBundlePath : resolvedBundlePath + "/"
        return resolvedFilePath.hasPrefix(bundlePathWithSlash)
    }

    /// The code-signing requirement "signed by this exact certificate", for
    /// a certificate's DER bytes. Pure, so it can be tested.
    nonisolated static func leafCertificateRequirementText(forCertificateData certificateData: Data) -> String {
        let certificateSHA1Hex = Insecure.SHA1.hash(data: certificateData)
            .map { String(format: "%02x", $0) }
            .joined()
        return "certificate leaf = H\"\(certificateSHA1Hex)\""
    }

    /// The certificate the code at this path is signed with, or nil when it
    /// is ad-hoc signed or unsigned.
    nonisolated static func signingCertificateData(ofCodeAt codeURL: URL) -> Data? {
        var staticCode: SecStaticCode?
        guard SecStaticCodeCreateWithPath(codeURL as CFURL, [], &staticCode) == errSecSuccess,
              let staticCode else { return nil }
        var signingInformation: CFDictionary?
        guard SecCodeCopySigningInformation(staticCode, SecCSFlags(rawValue: kSecCSSigningInformation), &signingInformation) == errSecSuccess,
              let signingInformationDictionary = signingInformation as? [String: Any],
              let certificates = signingInformationDictionary[kSecCodeInfoCertificates as String] as? [SecCertificate],
              let leafCertificate = certificates.first else { return nil }
        return SecCertificateCopyData(leafCertificate) as Data
    }

    /// Why a library may not be loaded, or nil when it may.
    nonisolated static func reasonNotToLoadLibrary(at libraryURL: URL, appBundleURL: URL = Bundle.main.bundleURL) -> String? {
        guard isFile(libraryURL, insideAppBundle: appBundleURL) else {
            return "the library isn't inside Dottie.app"
        }
        var libraryStaticCode: SecStaticCode?
        guard SecStaticCodeCreateWithPath(libraryURL as CFURL, [], &libraryStaticCode) == errSecSuccess,
              let libraryStaticCode else {
            return "the library's signature couldn't be read"
        }
        var requirement: SecRequirement?
        if let appCertificateData = signingCertificateData(ofCodeAt: appBundleURL) {
            let requirementText = leafCertificateRequirementText(forCertificateData: appCertificateData)
            guard SecRequirementCreateWithString(requirementText as CFString, [], &requirement) == errSecSuccess else {
                return "the signing check couldn't be built"
            }
        }
        let checkFlags = SecCSFlags(rawValue: UInt32(kSecCSCheckAllArchitectures | kSecCSStrictValidate))
        guard SecStaticCodeCheckValidity(libraryStaticCode, checkFlags, requirement) == errSecSuccess else {
            return requirement == nil
                ? "the library isn't validly signed"
                : "the library isn't signed by the same certificate as Dottie"
        }
        return nil
    }
}
