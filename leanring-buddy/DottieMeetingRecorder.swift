//
//  DottieMeetingRecorder.swift
//  leanring-buddy
//
//  Meeting mode. Off until the user starts it (Home → Meetings, or asking
//  Dottie). While on, it hears the user's mic and the Mac's own audio (the
//  other people on the call) and Apple's speech recognizer writes both down
//  as they talk; when it stops, the words are sent once for a summary with
//  decisions and action items. Each meeting is saved as a Markdown file and
//  in the second brain. Audio is never kept and never sent to Dottie's
//  server (it used to be uploaded every 45 seconds to models that refuse
//  audio, so the notes stayed empty). Live help (DottieMeetingLiveHelp)
//  reads the same words for suggested answers in the notch.
//

import AVFoundation
import Combine
import CoreMedia
import Foundation
import ScreenCaptureKit

@MainActor
final class DottieMeetingRecorder: ObservableObject {
    struct PastMeeting: Identifiable, Equatable {
        let fileURL: URL
        let title: String
        let date: Date
        var id: URL { fileURL }
    }

    @Published private(set) var isRecording = false
    @Published private(set) var isSummarizing = false
    @Published private(set) var startedAt: Date?
    @Published private(set) var transcriptLines: [String] = []
    @Published private(set) var pastMeetings: [PastMeeting] = []
    @Published private(set) var statusNote: String?

    /// Called with the saved meeting once the summary is written.
    var onMeetingSaved: ((_ title: String, _ summary: String, _ fileURL: URL) -> Void)?

    nonisolated static let meetingsFolderURL: URL = {
        let applicationSupportURL = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return applicationSupportURL.appendingPathComponent("Dottie/Meetings", isDirectory: true)
    }()

    private static let summaryModel = DottieModelPicker.normalModelName
    private static let maximumDuration: TimeInterval = 3 * 3600
    /// Quiet this long after someone speaks ends what they said.
    private static let pauseSecondsEndingSpeech: TimeInterval = 0.7

    private let audioMixer = MeetingAudioMixer()
    private let microphoneSide: MeetingLiveSpeechSide
    private let computerSide: MeetingLiveSpeechSide
    private var transcript = DottieMeetingTranscript()
    /// Suggested answers while the meeting runs, when turned on.
    let liveHelp: DottieMeetingLiveHelp
    private var captureStream: SCStream?
    private var streamOutput: MeetingStreamOutput?
    private var audioEngine: AVAudioEngine?
    private var pauseCheckTimer: Timer?
    /// Stops the meeting when the plan's minutes for the month run out.
    private var planLimitTimer: Timer?

    init() {
        let microphoneSide = MeetingLiveSpeechSide(speakerName: DottieMeetingTranscript.youSpeakerName)
        let computerSide = MeetingLiveSpeechSide(speakerName: DottieMeetingTranscript.themSpeakerName)
        self.microphoneSide = microphoneSide
        self.computerSide = computerSide
        liveHelp = DottieMeetingLiveHelp(microphoneSide: microphoneSide, computerSide: computerSide)
        for side in [microphoneSide, computerSide] {
            let speakerName = side.speakerName
            side.onSpeechEnded = { [weak self] spokenText in
                self?.handleFinishedSpeech(spokenText, speakerName: speakerName)
            }
        }
        try? FileManager.default.createDirectory(at: Self.meetingsFolderURL, withIntermediateDirectories: true)
        reloadPastMeetings()
    }

    // MARK: - Start and stop

    /// Starts taking notes. Returns a line for Dottie to say.
    @discardableResult
    func start() async -> String {
        guard !isRecording else { return "meeting notes are already on (\(elapsedText))." }
        guard !isSummarizing else { return "still writing up the last meeting; try again in a moment." }
        // The plan's meeting notes for the month (Wasee, 19 Dec: an hour without a paid plan).
        if let meetingRefusal = DottieAccount.shared.meetingRefusalMessage {
            return "couldn't start: \(meetingRefusal) tell them that in a few words."
        }
        guard await MeetingLiveSpeechSide.speechRecognitionIsAllowed() else {
            statusNote = "Meeting notes need Speech Recognition: allow Dottie in System Settings → Privacy & Security → Speech Recognition."
            return "couldn't start: Dottie isn't allowed to use Speech Recognition, which writes down what's said. tell the user to allow it in System Settings, Privacy & Security, Speech Recognition."
        }
        // Another start may have finished while the question was open.
        guard !isRecording else { return "meeting notes are already on (\(elapsedText))." }
        transcript = DottieMeetingTranscript()
        transcriptLines = []
        statusNote = nil

        let isMicStarted = await startMicrophone()
        let isComputerAudioStarted = await startComputerAudio()
        guard isMicStarted || isComputerAudioStarted else {
            statusNote = "Dottie couldn't hear the mic or the Mac's audio. Check Microphone and Screen Recording in System Settings → Privacy & Security."
            return "couldn't start: Dottie can't hear the microphone or the Mac's audio. tell the user to check Microphone and Screen Recording permissions."
        }
        if !isComputerAudioStarted {
            statusNote = "Only hearing your mic. Allow Screen Recording for Dottie to also hear the other people on the call."
        } else if !isMicStarted {
            statusNote = "Only hearing the Mac's audio, not your mic."
        }

        isRecording = true
        startedAt = Date()
        startWritingDownSpeech()
        if DottieMeetingLiveHelp.isEnabled {
            liveHelp.start()
        }
        if let minutesLeft = DottieAccount.shared.meetingMinutesLeft {
            planLimitTimer = Timer.scheduledTimer(withTimeInterval: max(60, minutesLeft * 60), repeats: false) { [weak self] _ in
                Task { @MainActor in
                    guard let self, self.isRecording else { return }
                    DottieLog.notice("Meeting notes stopped at the plan's minutes for the month")
                    self.statusNote = "Stopped at this month's meeting notes on your plan."
                    self.stop()
                }
            }
        }
        return "meeting notes are on. i'll write everything down and summarize when you say stop." + (statusNote.map { " note: \($0)" } ?? "")
    }

    /// Stops, writes down the last bit and has the summary written. Returns a
    /// line for Dottie to say right away; the summary arrives through
    /// onMeetingSaved.
    @discardableResult
    func stop() -> String {
        guard isRecording else { return "meeting notes weren't on." }
        let meetingStart = startedAt ?? Date()
        // Whatever is still being said counts as finished.
        microphoneSide.finishCurrentSpeech()
        computerSide.finishCurrentSpeech()
        liveHelp.stop()
        stopCapture()
        isRecording = false
        isSummarizing = true
        Task { [weak self] in
            await self?.writeSummary(meetingStart: meetingStart)
        }
        return "stopped. writing up the notes now; i'll tell you when they're ready."
    }

    /// The live help switch in Home → Meetings; takes effect right away
    /// when a meeting is running.
    func setLiveHelpEnabled(_ isEnabled: Bool) {
        UserDefaults.standard.set(isEnabled, forKey: DottieMeetingLiveHelp.isEnabledDefaultsKey)
        guard isRecording else { return }
        if isEnabled {
            liveHelp.start()
        } else {
            liveHelp.stop()
        }
    }

    var elapsedText: String {
        guard let startedAt else { return "0 min" }
        return "\(max(0, Int(Date().timeIntervalSince(startedAt) / 60))) min"
    }

    /// For the voice tool's status.
    func statusSummary() -> String {
        if isRecording {
            let recentLines = transcriptLines.suffix(12).joined(separator: "\n")
            return "meeting notes are on, \(elapsedText) so far.\(recentLines.isEmpty ? " nothing transcribed yet." : " latest:\n\(recentLines)")"
        }
        if isSummarizing { return "the meeting stopped and its notes are being written." }
        return "meeting notes are off."
    }

    /// The newest saved meeting's notes, without the full transcript.
    func latestMeetingNotes() -> String {
        guard let latestMeeting = pastMeetings.first,
              let text = try? String(contentsOf: latestMeeting.fileURL, encoding: .utf8) else {
            return "no meetings saved yet."
        }
        let notes = text.components(separatedBy: "\n## Transcript").first ?? text
        return "latest meeting (\(latestMeeting.date.formatted(date: .abbreviated, time: .shortened))):\n" + DottieMacActions.shortened(notes, to: 4000)
    }

    // MARK: - Capture

    private func startMicrophone() async -> Bool {
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized:
            break
        case .notDetermined:
            guard await AVCaptureDevice.requestAccess(for: .audio) else { return false }
        default:
            return false
        }
        let engine = AVAudioEngine()
        let inputNode = engine.inputNode
        let inputFormat = inputNode.outputFormat(forBus: 0)
        guard inputFormat.sampleRate > 0, inputFormat.channelCount > 0 else { return false }
        audioMixer.installMicrophoneTap(on: inputNode, format: inputFormat)
        do {
            try engine.start()
        } catch {
            inputNode.removeTap(onBus: 0)
            DottieLog.warning("⚠️ Meeting: mic failed to start: \(error)")
            return false
        }
        audioEngine = engine
        return true
    }

    private func startComputerAudio() async -> Bool {
        do {
            let shareableContent = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
            guard let display = shareableContent.displays.first else { return false }
            let filter = SCContentFilter(display: display, excludingApplications: [], exceptingWindows: [])
            let configuration = SCStreamConfiguration()
            configuration.capturesAudio = true
            configuration.excludesCurrentProcessAudio = true
            configuration.sampleRate = Int(MeetingAudioMixer.sampleRate)
            configuration.channelCount = 1
            // Video is required but unused: keep it tiny and rare.
            configuration.width = 2
            configuration.height = 2
            configuration.minimumFrameInterval = CMTime(value: 1, timescale: 1)
            let output = MeetingStreamOutput(mixer: audioMixer)
            let stream = SCStream(filter: filter, configuration: configuration, delegate: nil)
            try stream.addStreamOutput(output, type: .audio, sampleHandlerQueue: DispatchQueue(label: "dottie.meeting.audio"))
            try await stream.startCapture()
            captureStream = stream
            streamOutput = output
            return true
        } catch {
            DottieLog.warning("⚠️ Meeting: computer audio failed to start: \(error)")
            return false
        }
    }

    private func stopCapture() {
        audioMixer.setListeners(microphone: nil, computer: nil)
        microphoneSide.stop()
        computerSide.stop()
        pauseCheckTimer?.invalidate()
        pauseCheckTimer = nil
        planLimitTimer?.invalidate()
        planLimitTimer = nil
        if let audioEngine {
            audioEngine.inputNode.removeTap(onBus: 0)
            audioEngine.stop()
        }
        audioEngine = nil
        if let captureStream {
            Task { try? await captureStream.stopCapture() }
        }
        captureStream = nil
        streamOutput = nil
    }

    // MARK: - Writing down what's said

    private func startWritingDownSpeech() {
        microphoneSide.start()
        computerSide.start()
        let microphoneForwarder = microphoneSide.audioForwarder
        let computerForwarder = computerSide.audioForwarder
        audioMixer.setListeners(
            // Sendable so they aren't tied to the main actor: they run on
            // the audio threads.
            microphone: { @Sendable samples in microphoneForwarder.send(samples) },
            computer: { @Sendable samples in computerForwarder.send(samples) }
        )
        let timer = Timer(timeInterval: 0.2, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.checkForPausesAndTimeLimit()
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        pauseCheckTimer = timer
    }

    private func checkForPausesAndTimeLimit() {
        guard isRecording else { return }
        if let startedAt, Date().timeIntervalSince(startedAt) > Self.maximumDuration {
            stop()
            return
        }
        microphoneSide.finishSpeechIfPaused(pauseSeconds: Self.pauseSecondsEndingSpeech)
        computerSide.finishSpeechIfPaused(pauseSeconds: Self.pauseSecondsEndingSpeech)
    }

    private func handleFinishedSpeech(_ spokenText: String, speakerName: String) {
        guard isRecording, transcript.heard(spokenText, from: speakerName, at: Date()) else { return }
        transcriptLines = transcript.lines()
        liveHelp.heard(spokenText, from: speakerName)
    }

    // MARK: - Summary

    private func writeSummary(meetingStart: Date) async {
        defer { isSummarizing = false }
        let transcript = transcriptLines.joined(separator: "\n")
        let minutes = max(1, Int(Date().timeIntervalSince(meetingStart) / 60))
        guard !transcriptLines.isEmpty else {
            statusNote = "Nothing was said that Dottie could hear, so no notes were saved."
            onMeetingSaved?("Meeting", "nothing was said that i could hear, so there are no notes.", Self.meetingsFolderURL)
            return
        }

        let prompt = """
        here's the transcript of a \(minutes)-minute meeting the user was in. write their notes in markdown with exactly these parts:
        first line: "# " and a short title for the meeting (a few words).
        ## Summary
        two to four sentences.
        ## Decisions
        bullets, or "None."
        ## Action items
        "- [ ] who: what (by when, if said)" bullets, or "None."
        ## Open questions
        bullets, or "None."
        keep it tight. don't invent anything that isn't in the transcript.

        transcript:
        \(transcript.suffix(120_000))
        """
        // The meeting's minutes go to the plan's count with its notes request.
        DottieAccount.shared.reportMeetingMinutes(DottieFeatureUse.meetingMinutes(from: meetingStart, to: Date()))
        let summary = await DottieChat.ask(prompt, model: Self.summaryModel)
            ?? "# Meeting\n## Summary\nDottie couldn't write the summary (the AI was busy), but the full transcript is below."
        let title = summary.split(separator: "\n").first.map { $0.replacingOccurrences(of: "#", with: "").trimmingCharacters(in: .whitespaces) } ?? "Meeting"

        let dateFormatter = DateFormatter()
        dateFormatter.dateFormat = "yyyy-MM-dd HH.mm"
        let safeTitle = title.replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-").prefix(60)
        let fileURL = Self.meetingsFolderURL.appendingPathComponent("\(dateFormatter.string(from: meetingStart)) \(safeTitle).md")
        let header = "_\(meetingStart.formatted(date: .complete, time: .shortened)) · \(minutes) min_\n\n"
        let fileText = summary.replacingOccurrences(of: "\n", with: "\n" + header, options: [], range: summary.range(of: "\n"))
            + "\n\n## Transcript\n" + transcript + "\n"
        DottieFileSaver.save(text: fileText, to: fileURL)
        reloadPastMeetings()
        onMeetingSaved?(title, summary, fileURL)
    }

    func reloadPastMeetings() {
        let fileURLs = (try? FileManager.default.contentsOfDirectory(
            at: Self.meetingsFolderURL,
            includingPropertiesForKeys: [.creationDateKey],
            options: [.skipsHiddenFiles]
        )) ?? []
        pastMeetings = fileURLs
            .filter { $0.pathExtension == "md" }
            .map { fileURL in
                let date = (try? fileURL.resourceValues(forKeys: [.creationDateKey]).creationDate) ?? .distantPast
                // "2026-10-16 14.30 Title.md" → "Title"
                let name = fileURL.deletingPathExtension().lastPathComponent
                let title = name.count > 17 ? String(name.dropFirst(17)) : name
                return PastMeeting(fileURL: fileURL, title: title, date: date)
            }
            .sorted { $0.date > $1.date }
    }
}

/// Collects mic and computer audio at 16 kHz mono from their own threads
/// and hands each side on as it arrives, kept apart so it's clear who is
/// talking. Nothing is kept.
final class MeetingAudioMixer: @unchecked Sendable {
    nonisolated static let sampleRate: Double = 16_000

    private let lock = NSLock()
    private var microphoneListener: (@Sendable ([Float]) -> Void)?
    private var computerListener: (@Sendable ([Float]) -> Void)?
    private var microphoneConverter: AVAudioConverter?
    private let targetFormat = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 16_000, channels: 1, interleaved: false)!

    /// Hands on each new piece of 16 kHz audio, per side, from the audio
    /// threads. Nil stops it.
    nonisolated func setListeners(microphone: (@Sendable ([Float]) -> Void)?, computer: (@Sendable ([Float]) -> Void)?) {
        lock.lock()
        microphoneListener = microphone
        computerListener = computer
        lock.unlock()
    }

    nonisolated func installMicrophoneTap(on inputNode: AVAudioInputNode, format inputFormat: AVAudioFormat) {
        microphoneConverter = AVAudioConverter(from: inputFormat, to: targetFormat)
        inputNode.installTap(onBus: 0, bufferSize: 4096, format: inputFormat) { [weak self] buffer, _ in
            self?.appendMicrophone(buffer)
        }
    }

    private nonisolated func appendMicrophone(_ buffer: AVAudioPCMBuffer) {
        guard let microphoneConverter else { return }
        let ratio = Self.sampleRate / buffer.format.sampleRate
        let capacity = AVAudioFrameCount(Double(buffer.frameLength) * ratio + 32)
        guard let outputBuffer = AVAudioPCMBuffer(pcmFormat: targetFormat, frameCapacity: capacity) else { return }
        var didProvideInput = false
        var conversionError: NSError?
        microphoneConverter.convert(to: outputBuffer, error: &conversionError) { _, inputStatus in
            if didProvideInput {
                inputStatus.pointee = .noDataNow
                return nil
            }
            didProvideInput = true
            inputStatus.pointee = .haveData
            return buffer
        }
        guard conversionError == nil, let channelData = outputBuffer.floatChannelData else { return }
        let samples = Array(UnsafeBufferPointer(start: channelData[0], count: Int(outputBuffer.frameLength)))
        lock.lock()
        let listener = microphoneListener
        lock.unlock()
        listener?(samples)
    }

    nonisolated func appendComputerAudio(_ samples: UnsafeBufferPointer<Float>, sampleRate: Double) {
        var samplesAt16Kilohertz: [Float]
        if abs(sampleRate - Self.sampleRate) < 1 {
            samplesAt16Kilohertz = Array(samples)
        } else {
            // Rarely needed: pick samples to land on 16 kHz.
            samplesAt16Kilohertz = []
            let step = sampleRate / Self.sampleRate
            var position = 0.0
            while Int(position) < samples.count {
                samplesAt16Kilohertz.append(samples[Int(position)])
                position += step
            }
        }
        lock.lock()
        let listener = computerListener
        lock.unlock()
        listener?(samplesAt16Kilohertz)
    }
}

/// Receives the Mac's own audio from ScreenCaptureKit.
final class MeetingStreamOutput: NSObject, SCStreamOutput, @unchecked Sendable {
    private let mixer: MeetingAudioMixer

    init(mixer: MeetingAudioMixer) {
        self.mixer = mixer
    }

    nonisolated func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .audio, sampleBuffer.isValid else { return }
        var sampleRate = MeetingAudioMixer.sampleRate
        if let formatDescription = sampleBuffer.formatDescription,
           let streamDescription = CMAudioFormatDescriptionGetStreamBasicDescription(formatDescription) {
            sampleRate = streamDescription.pointee.mSampleRate
        }
        try? sampleBuffer.withAudioBufferList { audioBufferList, _ in
            // Non-interleaved float: the first buffer is the first channel.
            guard let firstBuffer = audioBufferList.first, let rawData = firstBuffer.mData else { return }
            let sampleCount = Int(firstBuffer.mDataByteSize) / MemoryLayout<Float>.size
            let samples = UnsafeBufferPointer(start: rawData.bindMemory(to: Float.self, capacity: sampleCount), count: sampleCount)
            mixer.appendComputerAudio(samples, sampleRate: sampleRate)
        }
    }
}
