//
//  DottieWhistleTranscriptionProvider.swift
//  leanring-buddy
//
//  Hears a short push-to-talk turn with Whistle, the speech model inside
//  the app, when the user said no to macOS's Speech Recognition. Without it
//  the talk shortcut did nothing at all then: the recorder for this was
//  written for Gemini Live and nothing started it any more (the teardown,
//  27 Dec). Turns over six seconds are too long for it, and say so.
//

import AVFoundation
import Foundation

struct DottieWhistleTranscriptionProvider: BuddyTranscriptionProvider {
    let displayName = "Whistle (on this Mac)"
    let requiresSpeechRecognitionPermission = false
    let isConfigured = true
    let unavailableExplanation: String? = nil
    /// Turns 16 kHz mono PCM16 audio into words; "" when nothing was heard.
    let hearWords: @Sendable (Data) async -> String

    /// Nil when the speech model isn't in this copy or is switched off.
    @MainActor static func ifAvailable() -> DottieWhistleTranscriptionProvider? {
        guard DottieNeedleRouter.shared.canHearWithWhistle else { return nil }
        return DottieWhistleTranscriptionProvider(hearWords: { recordedAudio in
            await DottieNeedleRouter.shared.hear(pcm16AudioData: recordedAudio)
        })
    }

    func startStreamingSession(
        keyterms: [String],
        onTranscriptUpdate: @escaping (String) -> Void,
        onFinalTranscriptReady: @escaping (String) -> Void,
        onError: @escaping (Error) -> Void
    ) async throws -> any BuddyStreamingTranscriptionSession {
        DottieWhistleTranscriptionSession(hearWords: hearWords, onFinalTranscriptReady: onFinalTranscriptReady, onError: onError)
    }
}

enum DottieWhistleTranscriptionError: LocalizedError {
    case turnTooLong

    var errorDescription: String? {
        "that was too long for me without Speech Recognition. keep it under six seconds, or allow Speech Recognition in System Settings."
    }
}

final class DottieWhistleTranscriptionSession: BuddyStreamingTranscriptionSession {
    /// Long enough for the model to load the first time.
    let finalTranscriptFallbackDelaySeconds: TimeInterval = 6
    private let hearWords: @Sendable (Data) async -> String
    private let onFinalTranscriptReady: (String) -> Void
    private let onError: (Error) -> Void
    private let recorder = DottieWhistleTurnRecorder()
    private let audioConverter = BuddyPCM16AudioConverter(targetSampleRate: 16_000)

    init(
        hearWords: @escaping @Sendable (Data) async -> String,
        onFinalTranscriptReady: @escaping (String) -> Void,
        onError: @escaping (Error) -> Void
    ) {
        self.hearWords = hearWords
        self.onFinalTranscriptReady = onFinalTranscriptReady
        self.onError = onError
        recorder.start()
    }

    func appendAudioBuffer(_ audioBuffer: AVAudioPCMBuffer) {
        guard let pcm16AudioData = audioConverter.convertToPCM16Data(from: audioBuffer) else { return }
        recorder.append(pcm16AudioData)
    }

    func requestFinalTranscript() {
        if recorder.recordedSeconds == .infinity {
            recorder.stop()
            onError(DottieWhistleTranscriptionError.turnTooLong)
            return
        }
        guard let recordedAudio = recorder.takeRecording() else {
            onFinalTranscriptReady("")
            return
        }
        let hearWords = hearWords
        let onFinalTranscriptReady = onFinalTranscriptReady
        Task { @MainActor in
            onFinalTranscriptReady(await hearWords(recordedAudio))
        }
    }

    func cancel() {
        recorder.stop()
    }
}
