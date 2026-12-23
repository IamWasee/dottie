//
//  SignInRetryTests.swift
//  leanring-buddyTests
//
//  A Worker request refused because the sign-in token ran out is sent once
//  more with a new token (DottieSignInRetry), and nothing else is.
//

import Foundation
import Testing
@testable import Dottie

/// A stand-in for the Worker: "Bearer new" is let in, anything else is asked to sign in.
private final class SignInCheckingServer: URLProtocol {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        let isLetIn = request.value(forHTTPHeaderField: "Authorization") == "Bearer new"
        let body = isLetIn ? "hello" : #"{"error":"Sign in to Dottie to keep going.","signInRequired":true}"#
        guard let url = request.url,
              let response = HTTPURLResponse(url: url, statusCode: isLetIn ? 200 : 401, httpVersion: nil, headerFields: nil) else { return }
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(body.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }

    static func makeSession() -> URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [SignInCheckingServer.self]
        return URLSession(configuration: configuration)
    }
}

/// Answers with the given status codes in turn and keeps what was asked.
private actor RecordingSender {
    private var statusCodesToAnswer: [Int]
    private(set) var sentRequests: [URLRequest] = []
    private(set) var refusedTokens: [String?] = []

    init(statusCodes: [Int]) { statusCodesToAnswer = statusCodes }

    func send(_ request: URLRequest) throws -> (Int, URLResponse) {
        sentRequests.append(request)
        let statusCode = statusCodesToAnswer.removeFirst()
        guard let url = request.url,
              let response = HTTPURLResponse(url: url, statusCode: statusCode, httpVersion: nil, headerFields: nil) else {
            throw URLError(.badURL)
        }
        return (sentRequests.count, response)
    }

    func renew(_ refusedToken: String?, to renewedToken: String?) -> String? {
        refusedTokens.append(refusedToken)
        return renewedToken
    }
}

struct SignInRetryTests {
    private static func workerRequest(token: String?) throws -> URLRequest {
        var request = URLRequest(url: try #require(URL(string: "https://worker.example/chat")))
        request.httpMethod = "POST"
        request.httpBody = Data("the ask".utf8)
        request.setValue("an-install", forHTTPHeaderField: "x-dottie-install")
        request.setValue("voice_asks", forHTTPHeaderField: DottieFeatureUse.headerName)
        if let token { request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
        return request
    }

    /// Sends through a recording sender; gives back the last status code and the sender.
    private static func sendRecorded(
        _ request: URLRequest, statusCodes: [Int], renewedToken: String?
    ) async throws -> (statusCode: Int?, sender: RecordingSender) {
        let sender = RecordingSender(statusCodes: statusCodes)
        let (_, response) = try await DottieSignInRetry.send(
            request,
            using: { try await sender.send($0) },
            isSignInRefusal: { _, statusCode in statusCode == 401 },
            renewToken: { await sender.renew($0, to: renewedToken) }
        )
        return ((response as? HTTPURLResponse)?.statusCode, sender)
    }

    // MARK: - When it sends again

    @Test func aRefusedAskGoesAgainWithTheNewToken() async throws {
        let (statusCode, sender) = try await Self.sendRecorded(Self.workerRequest(token: "old"), statusCodes: [401, 200], renewedToken: "new")
        #expect(statusCode == 200)
        let sentRequests = await sender.sentRequests
        #expect(sentRequests.count == 2)
        #expect(sentRequests.last?.value(forHTTPHeaderField: "Authorization") == "Bearer new")
        // The same ask, still marked as the one that counts for the plan.
        #expect(sentRequests.last?.httpBody == Data("the ask".utf8))
        #expect(sentRequests.last?.value(forHTTPHeaderField: DottieFeatureUse.headerName) == "voice_asks")
        #expect(await sender.refusedTokens == ["old"])
    }

    @Test func anAskThatLeftWithNoTokenGoesAgainToo() async throws {
        // What happened on Wasee's Mac: the kept token had run out, so none was sent.
        let (statusCode, sender) = try await Self.sendRecorded(Self.workerRequest(token: nil), statusCodes: [401, 200], renewedToken: "new")
        #expect(statusCode == 200)
        #expect(await sender.refusedTokens == [nil])
    }

    @Test func aSecondRefusalIsNotTriedAThirdTime() async throws {
        let (statusCode, sender) = try await Self.sendRecorded(Self.workerRequest(token: "old"), statusCodes: [401, 401], renewedToken: "new")
        #expect(statusCode == 401)
        #expect(await sender.sentRequests.count == 2)
    }

    // MARK: - When it doesn't

    @Test(arguments: [200, 403, 426, 429, 503])
    func anyOtherAnswerComesBackAsItIs(answeredStatusCode: Int) async throws {
        let (statusCode, sender) = try await Self.sendRecorded(Self.workerRequest(token: "old"), statusCodes: [answeredStatusCode], renewedToken: "new")
        #expect(statusCode == answeredStatusCode)
        #expect(await sender.sentRequests.count == 1)
        #expect(await sender.refusedTokens.isEmpty)
    }

    @Test(arguments: [nil, "old"])
    func withNoNewTokenTheRefusalStands(renewedToken: String?) async throws {
        let (statusCode, sender) = try await Self.sendRecorded(Self.workerRequest(token: "old"), statusCodes: [401], renewedToken: renewedToken)
        #expect(statusCode == 401)
        #expect(await sender.sentRequests.count == 1)
    }

    @Test func anotherServerNeverGetsTheToken() async throws {
        let otherRequest = URLRequest(url: try #require(URL(string: "https://elsewhere.example/")))
        let (statusCode, sender) = try await Self.sendRecorded(otherRequest, statusCodes: [401], renewedToken: "new")
        #expect(statusCode == 401)
        #expect(await sender.sentRequests.count == 1)
        #expect(await sender.refusedTokens.isEmpty)
    }

    @Test func aConnectionProblemIsPassedOn() async throws {
        let request = try Self.workerRequest(token: "old")
        await #expect(throws: URLError.self) {
            _ = try await DottieSignInRetry.send(
                request,
                using: { _ -> (Int, URLResponse) in throw URLError(.notConnectedToInternet) },
                isSignInRefusal: { _, statusCode in statusCode == 401 },
                renewToken: { _ in "new" }
            )
        }
    }

    // MARK: - Through a real URLSession

    @Test func aWholeAskGetsItsAnswerAfterTheTokenRanOut() async throws {
        let (answerData, response) = try await DottieSignInRetry.data(
            for: Self.workerRequest(token: "old"), session: SignInCheckingServer.makeSession(), renewToken: { _ in "new" }
        )
        #expect((response as? HTTPURLResponse)?.statusCode == 200)
        #expect(String(decoding: answerData, as: UTF8.self) == "hello")
    }

    @Test func aStreamedAskGetsItsAnswerAfterTheTokenRanOut() async throws {
        let (byteStream, response) = try await DottieSignInRetry.bytes(
            for: Self.workerRequest(token: "old"), session: SignInCheckingServer.makeSession(), renewToken: { _ in "new" }
        )
        #expect((response as? HTTPURLResponse)?.statusCode == 200)
        var streamedData = Data()
        for try await byte in byteStream { streamedData.append(byte) }
        #expect(String(decoding: streamedData, as: UTF8.self) == "hello")
    }

    @Test func signedOutTheWorkersOwnWordsComeBack() async throws {
        let (answerData, response) = try await DottieSignInRetry.data(
            for: Self.workerRequest(token: nil), session: SignInCheckingServer.makeSession(), renewToken: { _ in nil }
        )
        let statusCode = (response as? HTTPURLResponse)?.statusCode ?? 0
        #expect(DottieAccountPlan.isSignInRequiredRefusal(statusCode: statusCode, body: answerData))
    }

    // MARK: - Reading the request

    @Test func theTokenIsReadOutOfTheRequest() throws {
        let signedInRequest = try Self.workerRequest(token: "old")
        let signedOutRequest = try Self.workerRequest(token: nil)
        #expect(DottieSignInRetry.sessionToken(in: signedInRequest) == "old")
        #expect(DottieSignInRetry.sessionToken(in: signedOutRequest) == nil)
    }

    // MARK: - Speed

    @Test func anAskThatWorksIsNotHeldUp() async throws {
        // On every Worker request: with a good answer it only reads two headers.
        let request = try Self.workerRequest(token: "new")
        let startNanoseconds = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
        for _ in 0..<1_000 {
            _ = DottieSignInRetry.isForTheWorker(request)
            _ = DottieSignInRetry.sessionToken(in: request)
        }
        let milliseconds = Double(clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) - startNanoseconds) / 1_000_000
        #expect(milliseconds < 200, "1,000 requests took \(milliseconds) ms")
    }
}
