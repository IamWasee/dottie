//
//  DottieModelPicker.swift
//  leanring-buddy
//
//  Names what size of ask a /chat request is (quick, normal or careful) and
//  keeps how quickly each size is answered, for "Check everything". It picks
//  no model: the Worker chooses who answers from the request's "provider"
//  and drops the name, so nothing here changes the answer. The parts that
//  used to skip busy models are gone, because there was only ever one name
//  per size to pick from.
//

import Foundation

final class DottieModelPicker: @unchecked Sendable {
    static let shared = DottieModelPicker()

    /// The size names sent as "model" on /chat. The Worker drops the field
    /// and chooses the provider itself, so these only label the request in
    /// Dottie's own timing notes.
    static let quickModelName = "quick"
    static let normalModelName = "normal"
    static let carefulModelName = "careful"

    private struct Health {
        var averageSeconds: Double?
        var lastProblem: String?
    }

    private let lock = NSLock()
    private var healthByModel: [String: Health] = [:]

    /// An answer is "slow" for its size when it takes longer than this.
    private static func slowSeconds(for model: String) -> Double {
        if model == quickModelName { return 8 }
        if model == carefulModelName { return 35 }
        return 18
    }

    // MARK: - Learning

    /// Notes how a request went.
    func record(model: String, seconds: Double, statusCode: Int) {
        lock.lock()
        defer { lock.unlock() }
        var health = healthByModel[model] ?? Health()
        if [429, 500, 502, 503, 504].contains(statusCode) {
            health.lastProblem = statusCode == 429 ? "over its limit" : "busy"
        } else if statusCode == 200 {
            health.averageSeconds = health.averageSeconds.map { $0 * 0.6 + seconds * 0.4 } ?? seconds
            health.lastProblem = seconds > Self.slowSeconds(for: model) ? "slow (\(Int(seconds))s)" : nil
        }
        healthByModel[model] = health
    }

    /// Sends a /chat request and learns from how it went.
    /// `totalSeconds` caps the whole request. A request's own
    /// timeoutInterval only counts time with nothing arriving, so a slowly
    /// streamed answer could otherwise take minutes.
    func data(for request: URLRequest, model: String, totalSeconds: Double? = nil) async throws -> (Data, URLResponse) {
        let startedAt = Date()
        let deadlineSeconds = totalSeconds ?? (request.timeoutInterval + 10)
        do {
            let (responseData, response) = try await withThrowingTaskGroup(of: (Data, URLResponse).self) { requestGroup in
                requestGroup.addTask {
                    try await DottieSignInRetry.data(for: request)
                }
                requestGroup.addTask {
                    try await Task.sleep(nanoseconds: UInt64(deadlineSeconds * 1_000_000_000))
                    throw URLError(.timedOut)
                }
                defer { requestGroup.cancelAll() }
                guard let firstFinished = try await requestGroup.next() else { throw URLError(.unknown) }
                return firstFinished
            }
            let statusCode = (response as? HTTPURLResponse)?.statusCode ?? -1
            record(
                model: model,
                seconds: Date().timeIntervalSince(startedAt),
                statusCode: statusCode
            )
            return (responseData, response)
        } catch {
            if (error as? URLError)?.code == .timedOut {
                let waitedSeconds = Date().timeIntervalSince(startedAt)
                record(model: model, seconds: waitedSeconds, statusCode: 504)
                // Public on purpose: testers count these per ask (usage-per-ask.py).
                DottieLog.warning("⏱️ The step model timed out after \(public: String(format: "%.1f", waitedSeconds)) s")
            }
            throw error
        }
    }

    // MARK: - Status

    /// One line per model that has answered or failed, for the self-check.
    func summary() -> String {
        lock.lock()
        defer { lock.unlock() }
        guard !healthByModel.isEmpty else { return "No answers yet this session." }
        return healthByModel.keys.sorted().map { model in
            let health = healthByModel[model]!
            var line = model
            if let averageSeconds = health.averageSeconds {
                line += String(format: ": about %.1fs", averageSeconds)
            }
            if let lastProblem = health.lastProblem {
                line += " (last time: \(lastProblem))"
            }
            return line
        }.joined(separator: "\n")
    }

    // MARK: - How hard is a request?

    /// Whether a screen job is one or two obvious actions ("open spotify",
    /// "pause the video"). Apple's on-device model decides when the Mac has
    /// it; otherwise a short single-step request counts as simple.
    static func isSimpleScreenJob(_ taskText: String) async -> Bool {
        // The words often say on their own ("scroll down" is simple, "sign
        // in with this account" isn't), with no wait for the model.
        switch DottieTaskGoals.size(of: taskText) {
        case .short: return true
        case .long: return false
        case .unsure: break
        }
        if let answer = await DottieOnDeviceModel.classify(
            taskText,
            labels: ["simple", "complex"],
            instructions: """
            You sort requests for a Mac assistant that clicks and types on screen. \
            "simple" means one or two obvious actions in one app (open an app or site, press play, \
            click one named button). "complex" means several steps, searching, reading, comparing, \
            forms, or anything that needs care. Answer with one word: simple or complex.
            """
        ) {
            return answer == "simple"
        }
        let words = taskText.lowercased().components(separatedBy: CharacterSet.alphanumerics.inverted).filter { !$0.isEmpty }
        let sequencingWords: Set<String> = ["and", "then", "after", "also", "find", "search", "reply", "tell", "check", "compare", "fill", "write", "send"]
        return words.count <= 7 && words.allSatisfy { !sequencingWords.contains($0) } && !taskText.contains(",")
    }
}
