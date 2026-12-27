//
//  BackgroundSaverTests.swift
//  leanring-buddyTests
//
//  App memory's pages saved in the background: the newest value lands on
//  disk, changes made close together are one write, quitting writes what's
//  waiting, files saved before still load, and handing a full app's memory
//  over is far quicker than writing it on the main thread was.
//

import Foundation
import Testing
@testable import Dottie

struct BackgroundSaverTests {
    /// Counts the writes and keeps what was written last to each file.
    private final class WriteLog: @unchecked Sendable {
        private let lock = NSLock()
        private var writes: [(data: Data, fileURL: URL)] = []

        func add(_ data: Data, _ fileURL: URL) {
            lock.lock()
            defer { lock.unlock() }
            writes.append((data, fileURL))
        }

        var all: [(data: Data, fileURL: URL)] {
            lock.lock()
            defer { lock.unlock() }
            return writes
        }
    }

    private struct ValueThatCannotBeSaved: Encodable, Sendable {
        func encode(to encoder: Encoder) throws {
            throw EncodingError.invalidValue(0, EncodingError.Context(codingPath: [], debugDescription: "never"))
        }
    }

    private static let listURL = URL(fileURLWithPath: "/tmp/dottie-tests/list.json")
    private static let otherURL = URL(fileURLWithPath: "/tmp/dottie-tests/other.json")

    /// A saver that writes nothing by itself during the test.
    private func quietSaver(_ writeLog: WriteLog, gatheringSeconds: TimeInterval = 600) -> DottieBackgroundSaver {
        DottieBackgroundSaver(gatheringSeconds: gatheringSeconds) { data, fileURL in
            writeLog.add(data, fileURL)
            return true
        }
    }

    private func makeTemporaryFolder() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("BackgroundSaverTests-\(UUID().uuidString)", isDirectory: true)
    }

    /// An app whose memory is as full as it gets, as on a well used Mac.
    private static func fullAppMemory() -> DottieAppMemoryFile {
        var pages: [String: DottieAppPage] = [:]
        for pageNumber in 0..<DottieAppMemoryPlan.maximumPagesPerApp {
            let key = "com.google.chrome|openemr.example|patient page \(pageNumber)"
            let elements = (0..<DottieAppMemoryPlan.maximumElementsPerPage).map {
                DottieAppPage.Element(label: "Policy number field \($0)", centerX: Double($0) * 7.31, centerY: Double($0) * 3.17)
            }
            let controls = (0..<DottieAppMemoryPlan.maximumElementsPerPage).map {
                DottieAppPage.Control(label: "Save section \($0)", kind: "button", centerX: Double($0) * 5.23, centerY: Double($0) * 4.19)
            }
            pages[key] = DottieAppPage(key: key, title: "Patient page \(pageNumber)", elements: elements, clicks: [],
                                       lastSeen: Date(timeIntervalSince1970: Double(pageNumber)), screenshotFileName: nil, controls: controls)
        }
        return DottieAppMemoryFile(appName: "Google Chrome", pages: pages)
    }

    private func milliseconds(_ work: () -> Void) -> Double {
        let duration = ContinuousClock().measure(work)
        return Double(duration.components.seconds) * 1_000 + Double(duration.components.attoseconds) / 1_000_000_000_000_000
    }

    /// Leaves a measured time for the Build workflow to show: what a test
    /// prints doesn't reach its log.
    private func noteSpeed(_ speedLine: String) {
        let folderURL = FileManager.default.temporaryDirectory.appendingPathComponent("dottie-speed-numbers", isDirectory: true)
        try? FileManager.default.createDirectory(at: folderURL, withIntermediateDirectories: true)
        try? Data((speedLine + "\n").utf8).write(to: folderURL.appendingPathComponent("\(UUID().uuidString).txt"))
    }

    @Test func nothingIsWrittenWhileChangesAreGathered() {
        let writeLog = WriteLog()
        let saver = quietSaver(writeLog)
        saver.save([1], to: Self.listURL)
        #expect(writeLog.all.isEmpty)
        saver.finishSaving()
        #expect(writeLog.all.count == 1)
    }

    @Test func changesCloseTogetherAreOneWriteOfTheNewest() throws {
        let writeLog = WriteLog()
        let saver = quietSaver(writeLog)
        for number in 1...50 { saver.save([number], to: Self.listURL) }
        saver.finishSaving()
        #expect(writeLog.all.count == 1)
        let onlyWrite = try #require(writeLog.all.first)
        #expect(try JSONDecoder().decode([Int].self, from: onlyWrite.data) == [50])
    }

    @Test func eachFileKeepsItsOwnNewestValue() throws {
        let writeLog = WriteLog()
        let saver = quietSaver(writeLog)
        saver.save(["list"], to: Self.listURL)
        saver.save(["other"], to: Self.otherURL)
        saver.finishSaving()
        #expect(Set(writeLog.all.map(\.fileURL)) == [Self.listURL, Self.otherURL])
        let otherWrite = try #require(writeLog.all.first { $0.fileURL == Self.otherURL })
        #expect(try JSONDecoder().decode([String].self, from: otherWrite.data) == ["other"])
    }

    @Test func finishingTwiceWritesOnce() {
        let writeLog = WriteLog()
        let saver = quietSaver(writeLog)
        saver.finishSaving()
        #expect(writeLog.all.isEmpty)
        saver.save([1], to: Self.listURL)
        saver.finishSaving()
        saver.finishSaving()
        #expect(writeLog.all.count == 1)
    }

    @Test func changesAreWrittenByThemselvesAndAgainAfterThat() async throws {
        let writeLog = WriteLog()
        let saver = quietSaver(writeLog, gatheringSeconds: 0.05)
        for expectedWriteCount in 1...2 {
            saver.save([expectedWriteCount], to: Self.listURL)
            let deadline = Date().addingTimeInterval(20)
            while writeLog.all.count < expectedWriteCount, Date() < deadline {
                try await Task.sleep(nanoseconds: 20_000_000)
            }
            #expect(writeLog.all.count == expectedWriteCount)
        }
        let lastWrite = try #require(writeLog.all.last)
        #expect(try JSONDecoder().decode([Int].self, from: lastWrite.data) == [2])
    }

    @Test func aValueThatCannotBeSavedDoesNotStopTheOthers() {
        let writeLog = WriteLog()
        let saver = quietSaver(writeLog)
        saver.save(ValueThatCannotBeSaved(), to: Self.listURL)
        saver.save([1], to: Self.otherURL)
        saver.finishSaving()
        #expect(writeLog.all.map(\.fileURL) == [Self.otherURL])
    }

    /// The whole way: notes on a page, saved into a folder that isn't there
    /// yet, read back as app memory reads it at the next launch.
    @Test func appMemorySavedInTheBackgroundLoadsAgain() throws {
        let folderURL = makeTemporaryFolder()
        defer { try? FileManager.default.removeItem(at: folderURL) }
        let fileURL = folderURL.appendingPathComponent("com.example.app/pages.json")
        var appFile = DottieAppMemoryFile(appName: "Example", pages: [
            "home": DottieAppPage(key: "home", title: "Home", elements: [], clicks: [], lastSeen: Date(timeIntervalSince1970: 1), screenshotFileName: nil)
        ])
        let saver = DottieBackgroundSaver(gatheringSeconds: 600)
        saver.save(appFile, to: fileURL)
        let homePage = try #require(appFile.pages["home"])
        appFile.pages["home"] = DottieAppMemoryPlan.page(homePage, notingMiss: DottieAppPage.Miss(
            label: "Save", centerX: 1, centerY: 2, timesMissed: 1, lastMissed: Date(timeIntervalSince1970: 2), fixLabel: "Create"))
        saver.save(appFile, to: fileURL)
        saver.finishSaving()
        #expect(DottieFileLoader.load(DottieAppMemoryFile.self, from: fileURL) == appFile)
    }

    @Test func aFileThatCannotBeWrittenIsReported() {
        // A folder can't be made inside a file.
        let impossibleURL = URL(fileURLWithPath: "/dev/null/folder/pages.json")
        #expect(!DottieBackgroundSaver.writeCreatingFolder(Data("{}".utf8), to: impossibleURL))
    }

    /// Ten changes to a full app's memory, as a screen job makes them: the
    /// old way (the whole file as JSON, written, every time, on the main
    /// thread) against handing them over. What the main thread waits for
    /// must be at least 10 times less.
    @Test func handingOverAFullMemoryIsAtLeastTenTimesQuicker() throws {
        let folderURL = makeTemporaryFolder()
        try FileManager.default.createDirectory(at: folderURL, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folderURL) }
        let fileURL = folderURL.appendingPathComponent("pages.json")
        let appFile = Self.fullAppMemory()
        let changeCount = 10

        let oldMilliseconds = milliseconds {
            for _ in 0..<changeCount {
                guard let fileData = try? JSONEncoder().encode(appFile) else { return }
                _ = DottieFileSaver.save(fileData, to: fileURL)
            }
        }
        let fileKilobytes = try Data(contentsOf: fileURL).count / 1_000
        let saver = DottieBackgroundSaver(gatheringSeconds: 600)
        let handOverMilliseconds = milliseconds {
            for _ in 0..<changeCount { saver.save(appFile, to: fileURL) }
        }
        let backgroundMilliseconds = milliseconds { saver.finishSaving() }

        noteSpeed("App memory, \(fileKilobytes) KB file, \(changeCount) changes: main thread before \(oldMilliseconds) ms, "
            + "now \(handOverMilliseconds) ms, one background write \(backgroundMilliseconds) ms")
        #expect(handOverMilliseconds * 10 < oldMilliseconds,
                "handing over took \(handOverMilliseconds) ms, the old way \(oldMilliseconds) ms")
    }

    // MARK: Jev's options on a page with wrong clicks

    /// The notes on Jev's options with each label's words worked out once
    /// are the same as comparing every option with every miss from scratch.
    @Test func optionNotesAreTheSameAsComparingFromScratch() {
        let labels = ["Save", "Save (3)", "Save changes", "Inbox (5)", "Nov 27 report", "1043", "New Patient", "", "Search", "Delete draft"]
        let now = Date()
        func miss(_ label: String, times: Int, fix: String?) -> DottieAppPage.Miss {
            DottieAppPage.Miss(label: label, centerX: 1, centerY: 1, timesMissed: times, lastMissed: now, fixLabel: fix)
        }
        let misses = [miss("Save", times: 1, fix: "Create"), miss("Inbox (3)", times: 2, fix: nil),
                      miss("1043", times: 1, fix: "Search"), miss("Nov 26 report", times: 1, fix: "1044")]
        let page = DottieAppPage(key: "home", title: "Home", elements: [], clicks: [], lastSeen: now, screenshotFileName: nil, misses: misses)
        let options = labels.enumerated().map {
            DottieJevDriverPlan.Option(key: "o\($0.offset)", move: .click(label: $0.element, centerX: 1, centerY: 1))
        }
        func isSame(_ firstLabel: String, _ secondLabel: String) -> Bool {
            DottieLooseLabels.similarity(firstLabel, secondLabel) >= DottieLooseLabels.sameControlScore
        }
        let expectedNotes = zip(labels, options).compactMap { label, option -> String? in
            if let miss = misses.first(where: { isSame($0.label, label) }) {
                if miss.timesMissed >= DottieAppMemoryPlan.missesBeforeStrikingOff { return nil }
                return "\(option.key): did nothing"
            }
            let isAFix = misses.contains { $0.fixLabel.map { isSame($0, label) } ?? false }
            return "\(option.key): \(isAFix ? "worked" : "plain")"
        }
        let notes = DottieAppMemoryPlan.optionsNotingMisses(options, on: page, now: now).map { option -> String in
            guard let memoryNote = option.memoryNote else { return "\(option.key): plain" }
            return "\(option.key): \(memoryNote.contains("clicked this here before") ? "did nothing" : "worked")"
        }
        #expect(notes == expectedNotes)
        #expect(notes.contains("o8: worked"))
    }

    /// The fullest page and list of moves Jev can get, on every step.
    @Test func notingWrongClicksOnAFullPageStaysQuick() {
        let now = Date()
        let misses = (0..<DottieAppMemoryPlan.maximumMissesPerPage).map {
            DottieAppPage.Miss(label: "Insurance policy section \(Self.word($0))", centerX: 1, centerY: 1, timesMissed: 1,
                               lastMissed: now, fixLabel: "Billing address tab \(Self.word($0))")
        }
        let page = DottieAppPage(key: "home", title: "Home", elements: [], clicks: [], lastSeen: now, screenshotFileName: nil, misses: misses)
        let options = (0..<255).map {
            DottieJevDriverPlan.Option(key: "o\($0)", move: .click(label: "Patient record row \(Self.word($0)) details", centerX: 1, centerY: 1))
        }
        let fromScratchMilliseconds = milliseconds {
            for option in options {
                guard let label = DottieAppMemoryPlan.clickedLabel(of: option) else { continue }
                for miss in misses {
                    _ = DottieLooseLabels.similarity(miss.label, label)
                    _ = DottieLooseLabels.similarity(miss.fixLabel ?? "", label)
                }
            }
        }
        let nowMilliseconds = milliseconds { _ = DottieAppMemoryPlan.optionsNotingMisses(options, on: page, now: now) }
        noteSpeed("Wrong click notes, one step: before \(fromScratchMilliseconds) ms, now \(nowMilliseconds) ms")
        #expect(nowMilliseconds < fromScratchMilliseconds)
    }

    /// A made-up word for a number ("bcd"), since digits aren't compared.
    private static func word(_ number: Int) -> String {
        String(String(number).compactMap { $0.wholeNumberValue }.map { Character(UnicodeScalar(UInt8(98 + $0))) })
    }
}
