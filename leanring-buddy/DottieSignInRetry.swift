//
//  DottieSignInRetry.swift
//  leanring-buddy
//
//  Sends a Worker request and, when the Worker refuses it because the
//  sign-in token ran out, gets a new token and sends it once more. Wasee
//  (23 Dec) kept hearing "I couldn't reach my brain just now" while signed
//  in: the ask had gone out with a token that had just run out, and trying
//  again seconds later worked. A request that isn't for the Worker, any
//  other refusal and someone who is signed out get the first answer back
//  untouched.
//

import Foundation

nonisolated enum DottieSignInRetry {
    /// Gets a token to use after `refusedToken` was turned down; nil when
    /// nobody is signed in or no new one came.
    typealias TokenRenewal = @Sendable (_ refusedToken: String?) async -> String?

    static let accountTokenRenewal: TokenRenewal = { refusedToken in
        await DottieAccount.shared.sessionToken(afterRefusalOf: refusedToken)
    }

    /// `URLSession.data(for:)` with the retry.
    static func data(
        for request: URLRequest,
        session: URLSession = .shared,
        renewToken: @escaping TokenRenewal = accountTokenRenewal
    ) async throws -> (Data, URLResponse) {
        try await send(
            request,
            using: { try await session.data(for: $0) },
            isSignInRefusal: { DottieAccountPlan.isSignInRequiredRefusal(statusCode: $1, body: $0) },
            renewToken: renewToken
        )
    }

    /// `URLSession.bytes(for:)` with the retry. The answer's body isn't read
    /// yet, so any 401 counts as a sign-in refusal.
    static func bytes(
        for request: URLRequest,
        session: URLSession = .shared,
        renewToken: @escaping TokenRenewal = accountTokenRenewal
    ) async throws -> (URLSession.AsyncBytes, URLResponse) {
        try await send(
            request,
            using: { try await session.bytes(for: $0) },
            isSignInRefusal: { $1 == 401 },
            renewToken: renewToken
        )
    }

    static func send<Answer: Sendable>(
        _ request: URLRequest,
        using sendOnce: @Sendable (URLRequest) async throws -> (Answer, URLResponse),
        isSignInRefusal: @Sendable (Answer, Int) -> Bool,
        renewToken: TokenRenewal
    ) async throws -> (Answer, URLResponse) {
        let (firstAnswer, firstResponse) = try await sendOnce(request)
        let firstStatusCode = (firstResponse as? HTTPURLResponse)?.statusCode ?? 0
        guard isForTheWorker(request), isSignInRefusal(firstAnswer, firstStatusCode) else {
            return (firstAnswer, firstResponse)
        }
        let refusedToken = sessionToken(in: request)
        guard let renewedToken = await renewToken(refusedToken), renewedToken != refusedToken else {
            return (firstAnswer, firstResponse)
        }
        try Task.checkCancellation()
        DottieLog.notice("🔑 The sign-in had run out; sending the request again with a new one")
        var requestWithRenewedToken = request
        requestWithRenewedToken.setValue(DottieAccountPlan.authorizationHeaderValue(forSessionToken: renewedToken), forHTTPHeaderField: "Authorization")
        return try await sendOnce(requestWithRenewedToken)
    }

    /// Only requests given the Worker's headers
    /// (ClickyWorkerConfiguration.applyAuthenticationHeaders) may carry the
    /// token; it never goes to another server.
    static func isForTheWorker(_ request: URLRequest) -> Bool {
        request.value(forHTTPHeaderField: "x-dottie-install") != nil
    }

    static func sessionToken(in request: URLRequest) -> String? {
        let bearerPrefix = DottieAccountPlan.authorizationHeaderValue(forSessionToken: "")
        guard let headerValue = request.value(forHTTPHeaderField: "Authorization"), headerValue.hasPrefix(bearerPrefix) else { return nil }
        return String(headerValue.dropFirst(bearerPrefix.count))
    }
}
