//
//  DottieWatchCountdown.swift
//  leanring-buddy
//
//  Ends a watch ("watch me for 30 seconds") when its time is up. The
//  learning that follows runs in the countdown's own task, and stopping a
//  watch cancels the countdown, so the task used to cancel itself: the
//  model request died before it was sent and every watch that ran out its
//  time taught Dottie nothing, without a word (Wasee, 23 Dec). Here the
//  countdown lets go of its task before the learning starts, so cancelling
//  only ever stops the waiting. Foundation only, so it can be unit tested.
//

import Foundation

@MainActor
final class DottieWatchCountdown {
    private var waitingTask: Task<Void, Never>?

    /// Runs `whenTimeIsUp` after `seconds`, unless cancelled before then.
    func start(seconds: Double, whenTimeIsUp: @escaping @MainActor () async -> Void) {
        cancel()
        waitingTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
            guard !Task.isCancelled else { return }
            // From here the task is working, not waiting: cancel() must not reach it.
            self?.waitingTask = nil
            await whenTimeIsUp()
        }
    }

    /// Stops the waiting. Does nothing once the time is up.
    func cancel() {
        waitingTask?.cancel()
        waitingTask = nil
    }
}
