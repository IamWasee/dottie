//
//  DottieTeachListener.swift
//  leanring-buddy
//
//  Dottie's ears during a lesson ("let me teach you how to add a
//  patient"): the mic goes to Apple's speech recognizer, on the Mac when
//  it can, and each finished sentence comes back with when every word was
//  said, so "this" can be linked to what the pointer was on
//  (DottieTeachPlan). Only listens while a lesson runs; no audio is kept.
//

import AVFoundation
import Foundation
import Speech

@MainActor
final class DottieTeachListener {
    /// A finished sentence, word by word.
    var onSentence: (([DottieSpokenWord]) -> Void)?
    /// Dottie's own voice isn't part of the lesson: the mic waits while she speaks.
    var isDottieSpeaking: () -> Bool = { false }

    /// A pause this long ends a sentence.
    private static let pauseSeconds: TimeInterval = 0.9
    private static let checkSeconds: TimeInterval = 0.2

    private var audioEngine: AVAudioEngine?
    private let audioMixer = MeetingAudioMixer()
    private var speechSide: MeetingLiveSpeechSide?
    private var pauseTimer: Timer?
    private var wordClock = DottieSpokenWordClock()
    private var lessonStartedAt = Date()
    private var isWanted = false
    private var isMicrophoneHeard = false

    /// Why Dottie can't listen, in the user's words, or nil when she can
    /// (or can still ask).
    static var whyItCannotListen: String? {
        let microphoneStatus = AVCaptureDevice.authorizationStatus(for: .audio)
        if microphoneStatus == .denied || microphoneStatus == .restricted { return "Dottie needs Microphone access" }
        let speechStatus = SFSpeechRecognizer.authorizationStatus()
        if speechStatus == .denied || speechStatus == .restricted { return "Dottie needs Speech Recognition access" }
        return nil
    }

    func start(lessonStartedAt: Date) {
        self.lessonStartedAt = lessonStartedAt
        isWanted = true
        Task { [weak self] in
            guard await Self.askForPermissions() else {
                DottieLog.warning("🎓 A lesson runs without sound: the mic or speech recognition isn't allowed")
                return
            }
            self?.beginListening()
        }
    }

    /// Stops the mic. What was being said is handed over first.
    func stop() {
        isWanted = false
        pauseTimer?.invalidate()
        pauseTimer = nil
        speechSide?.finishCurrentSpeech()
        speechSide?.stop()
        speechSide = nil
        hearTheMicrophone(false)
        if let audioEngine {
            audioEngine.inputNode.removeTap(onBus: 0)
            audioEngine.stop()
        }
        audioEngine = nil
        audioMixer.reset()
        wordClock = DottieSpokenWordClock()
    }

    private static func askForPermissions() async -> Bool {
        guard whyItCannotListen == nil else { return false }
        if AVCaptureDevice.authorizationStatus(for: .audio) == .notDetermined {
            guard await AVCaptureDevice.requestAccess(for: .audio) else { return false }
        }
        guard SFSpeechRecognizer.authorizationStatus() == .notDetermined else { return true }
        return await withCheckedContinuation { continuation in
            SFSpeechRecognizer.requestAuthorization { status in
                continuation.resume(returning: status == .authorized)
            }
        }
    }

    private func beginListening() {
        // The lesson may have ended while macOS was asking.
        guard isWanted, audioEngine == nil else { return }
        let engine = AVAudioEngine()
        let inputNode = engine.inputNode
        let inputFormat = inputNode.outputFormat(forBus: 0)
        guard inputFormat.sampleRate > 0, inputFormat.channelCount > 0 else {
            DottieLog.warning("🎓 A lesson runs without sound: no microphone")
            return
        }
        let side = MeetingLiveSpeechSide(speakerName: "You")
        side.onPartialText = { [weak self] partialText in
            guard let self else { return }
            self.wordClock.note(partialText: partialText, at: Date().timeIntervalSince(self.lessonStartedAt))
        }
        side.onSpeechEnded = { [weak self] _ in
            guard let self else { return }
            let words = self.wordClock.finish()
            if !words.isEmpty { self.onSentence?(words) }
        }
        audioMixer.installMicrophoneTap(on: inputNode, format: inputFormat)
        do {
            try engine.start()
        } catch {
            inputNode.removeTap(onBus: 0)
            DottieLog.warning("🎓 A lesson runs without sound: the mic didn't start")
            return
        }
        audioEngine = engine
        speechSide = side
        side.start()
        hearTheMicrophone(!isDottieSpeaking())
        pauseTimer = Timer.scheduledTimer(withTimeInterval: Self.checkSeconds, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.checkForPause() }
        }
        DottieLog.notice("🎓 Listening to the lesson")
    }

    private func hearTheMicrophone(_ shouldHear: Bool) {
        guard shouldHear != isMicrophoneHeard else { return }
        isMicrophoneHeard = shouldHear
        guard shouldHear, let forwarder = speechSide?.audioForwarder else {
            audioMixer.setLiveListeners(microphone: nil, computer: nil)
            return
        }
        audioMixer.setLiveListeners(microphone: { samples in forwarder.send(samples) }, computer: nil)
    }

    private func checkForPause() {
        // The mixer keeps samples for meeting notes; a lesson only needs them live.
        audioMixer.reset()
        hearTheMicrophone(!isDottieSpeaking())
        speechSide?.finishSpeechIfPaused(pauseSeconds: Self.pauseSeconds)
    }
}
