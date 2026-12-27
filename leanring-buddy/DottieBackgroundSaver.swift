//
//  DottieBackgroundSaver.swift
//  leanring-buddy
//
//  Saves big files without holding up the app. App memory's file holds up
//  to 200 pages of an app, and it was turned into JSON and written whole on
//  the main thread for every new page and every click it noted. The main
//  thread also passes on the user's own typing (the talk shortcut's event
//  tap), so everything waited for it. Here the caller only hands the value
//  over: the JSON and the write happen on a background queue, and changes
//  made close together become one write of the newest value.
//

import Foundation

nonisolated final class DottieBackgroundSaver: @unchecked Sendable {
    /// How long changes are gathered before they're written.
    static let defaultGatheringSeconds: TimeInterval = 2

    private let gatheringSeconds: TimeInterval
    private let writeFile: @Sendable (Data, URL) -> Bool
    /// One write at a time, so an older value never lands after a newer one.
    private let writingQueue = DispatchQueue(label: "com.dottie.background-saver", qos: .utility)
    /// Guards the two values below, which any thread may touch.
    private let waitingLock = NSLock()
    private var waitingEncodersByFileURL: [URL: @Sendable () throws -> Data] = [:]
    private var isWriteScheduled = false

    init(
        gatheringSeconds: TimeInterval = DottieBackgroundSaver.defaultGatheringSeconds,
        writeFile: @escaping @Sendable (Data, URL) -> Bool = { DottieBackgroundSaver.writeCreatingFolder($0, to: $1) }
    ) {
        self.gatheringSeconds = gatheringSeconds
        self.writeFile = writeFile
    }

    /// Takes the newest value for a file and returns right away. A value
    /// still waiting for the same file is replaced, never written.
    func save<Value: Encodable & Sendable>(_ value: Value, to fileURL: URL) {
        waitingLock.lock()
        waitingEncodersByFileURL[fileURL] = { try JSONEncoder().encode(value) }
        let needsSchedule = !isWriteScheduled
        isWriteScheduled = true
        waitingLock.unlock()
        guard needsSchedule else { return }
        writingQueue.asyncAfter(deadline: .now() + gatheringSeconds) { [self] in
            writeEverythingWaiting()
        }
    }

    /// Writes everything still waiting and returns once it's on disk: when
    /// Dottie quits, and before anything reads or forgets the files.
    func finishSaving() {
        writingQueue.sync { writeEverythingWaiting() }
    }

    /// Only ever runs on `writingQueue`.
    private func writeEverythingWaiting() {
        waitingLock.lock()
        let encodersByFileURL = waitingEncodersByFileURL
        waitingEncodersByFileURL = [:]
        isWriteScheduled = false
        waitingLock.unlock()
        for (fileURL, encodeValue) in encodersByFileURL {
            do {
                _ = writeFile(try encodeValue(), fileURL)
            } catch {
                DottieLog.error("Could not turn \(fileURL.lastPathComponent) into JSON: \(error.localizedDescription)")
            }
        }
    }

    static func writeCreatingFolder(_ data: Data, to fileURL: URL) -> Bool {
        // A folder that can't be made shows up as the failed save below.
        try? FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        return DottieFileSaver.save(data, to: fileURL)
    }
}
