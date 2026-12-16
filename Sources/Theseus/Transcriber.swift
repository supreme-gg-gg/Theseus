import AVFoundation
import Combine
import Foundation
import Speech

/// Live speech-to-text using Apple's Speech framework (on-device when the Mac supports it).
///
/// The mic feeds one recognition request at a time. When the partial transcript stops
/// changing for `pauseToCommit` seconds (someone paused), the text is committed as one
/// utterance and a fresh request starts. Rotating on pauses keeps each request short,
/// which avoids the recognizer's time limits and its habit of rewriting older words.
@MainActor
final class Transcriber: ObservableObject {
    enum State: Equatable { case off, starting, listening, replaying, error(String) }

    @Published private(set) var state: State = .off
    @Published private(set) var partial = ""
    @Published private(set) var level: Float = 0          // 0...1, mic input level for the meter
    @Published private(set) var lastHeardAt: Date?
    @Published private(set) var onDevice = false

    /// Called on the main actor with each finished utterance.
    var onUtterance: ((String, LineSource) -> Void)?

    private let pauseToCommit: TimeInterval = 1.3
    private let maxUtterance: TimeInterval = 25

    private var recognizer = SFSpeechRecognizer(locale: Locale(identifier: "en-US"))
    private let feed = RequestFeed()
    private var engine: AVAudioEngine?
    private var task: SFSpeechRecognitionTask?
    private var generation = 0
    private var lastChange = Date()
    private var utteranceStart = Date()
    private var timer: Timer?
    private var source: LineSource = .mic
    private var replayTask: Task<Void, Never>?
    private var rapidFailures = 0
    private var preferOnDevice = true

    // MARK: Permissions

    static func requestPermissions() async -> String? {
        let speech = await withCheckedContinuation { (c: CheckedContinuation<SFSpeechRecognizerAuthorizationStatus, Never>) in
            SFSpeechRecognizer.requestAuthorization { c.resume(returning: $0) }
        }
        guard speech == .authorized else {
            return "Speech recognition isn't allowed. Turn it on in System Settings → Privacy & Security → Speech Recognition."
        }
        let mic = await AVCaptureDevice.requestAccess(for: .audio)
        guard mic else {
            return "Microphone access isn't allowed. Turn it on in System Settings → Privacy & Security → Microphone."
        }
        return nil
    }

    // MARK: Mic

    func startMic() async {
        guard state == .off || isError else { return }
        state = .starting
        if let problem = await Self.requestPermissions() { state = .error(problem); return }
        guard let recognizer, recognizer.isAvailable else {
            state = .error("Speech recognizer unavailable (check Siri & Dictation language is English).")
            return
        }
        onDevice = recognizer.supportsOnDeviceRecognition

        let engine = AVAudioEngine()
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else {
            state = .error("No microphone input found.")
            return
        }
        let onLevel: @Sendable (Float) -> Void = { [weak self] lvl in
            Task { @MainActor [weak self] in self?.level = lvl }
        }
        input.installTap(onBus: 0, bufferSize: 1024, format: format, block: Self.makeTap(feed: self.feed, onLevel: onLevel))
        do {
            engine.prepare()
            try engine.start()
        } catch {
            input.removeTap(onBus: 0)
            state = .error("Couldn't start the microphone: \(error.localizedDescription)")
            return
        }
        self.engine = engine
        source = .mic
        beginRequest()
        startTimer()
        state = .listening
    }

    func stop() {
        replayTask?.cancel()
        replayTask = nil
        commitIfAny()
        timer?.invalidate()
        timer = nil
        engine?.inputNode.removeTap(onBus: 0)
        engine?.stop()
        engine = nil
        feed.set(nil)?.endAudio()
        task?.cancel()
        task = nil
        partial = ""
        level = 0
        state = .off
    }

    private var isError: Bool { if case .error = state { return true } else { return false } }

    // MARK: Replay an audio file through the same pipeline (for testing on past recordings)

    func replayAudio(url: URL) async {
        stop()
        if let problem = await Self.requestPermissions() { state = .error(problem); return }
        guard let recognizer, recognizer.isAvailable else { state = .error("Speech recognizer unavailable."); return }
        let file: AVAudioFile
        do { file = try AVAudioFile(forReading: url) } catch {
            state = .error("Couldn't open audio: \(error.localizedDescription)")
            return
        }
        onDevice = recognizer.supportsOnDeviceRecognition
        source = .replay
        beginRequest()
        startTimer()
        state = .replaying
        let feed = self.feed
        let format = file.processingFormat
        let chunkFrames = AVAudioFrameCount(format.sampleRate / 10) // 100 ms
        replayTask = Task { @MainActor [weak self] in
            // Feed in real time so pauses in speech look like pauses to the commit logic.
            while !Task.isCancelled {
                guard let buf = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: chunkFrames) else { break }
                do { try file.read(into: buf, frameCount: chunkFrames) } catch { break }
                if buf.frameLength == 0 { break }
                feed.append(buf)
                self?.level = Self.rms(buf)
                try? await Task.sleep(nanoseconds: 100_000_000)
            }
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            if !Task.isCancelled { self?.stop() }
        }
    }

    // MARK: Recognition

    private func beginRequest() {
        guard let recognizer else { return }
        generation += 1
        let gen = generation
        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        request.addsPunctuation = true
        request.contextualStrings = ["Theseus", "Hey Theseus"]
        if preferOnDevice && recognizer.supportsOnDeviceRecognition { request.requiresOnDeviceRecognition = true }
        onDevice = request.requiresOnDeviceRecognition
        feed.set(request)?.endAudio()
        task?.cancel()
        lastChange = Date()
        utteranceStart = Date()
        task = recognizer.recognitionTask(with: request) { [weak self] result, error in
            let text = result?.bestTranscription.formattedString
            let isFinal = result?.isFinal ?? false
            let failed = error != nil
            let errorText = error?.localizedDescription
            Task { @MainActor [weak self] in
                guard let self, gen == self.generation else { return } // stale task
                if let text, text != self.partial {
                    if self.partial.isEmpty { self.utteranceStart = Date() }
                    self.partial = text
                    self.lastChange = Date()
                    self.lastHeardAt = Date()
                }
                if isFinal || failed {
                    // Recognizer ended this request (final result, silence timeout, or error): commit and start fresh.
                    let quick = Date().timeIntervalSince(self.utteranceStart) < 2 && self.partial.isEmpty
                    self.rapidFailures = failed && quick ? self.rapidFailures + 1 : 0
                    self.commitIfAny()
                    if self.rapidFailures == 3 && self.preferOnDevice {
                        // On-device model may be missing: fall back to Apple's server recognition.
                        self.preferOnDevice = false
                    }
                    if self.rapidFailures >= 6 {
                        let msg = "Speech recognition keeps failing: \(errorText ?? "unknown error")"
                        self.stop()
                        self.state = .error(msg)
                        return
                    }
                    if self.engine != nil || self.state == .replaying { self.beginRequest() }
                }
            }
        }
    }

    private func startTimer() {
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 0.3, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in self?.checkForPause() }
        }
    }

    private func checkForPause() {
        guard !partial.isEmpty else { return }
        let now = Date()
        if now.timeIntervalSince(lastChange) >= pauseToCommit || now.timeIntervalSince(utteranceStart) >= maxUtterance {
            commitIfAny()
            beginRequest()
        }
    }

    private func commitIfAny() {
        let text = partial.trimmingCharacters(in: .whitespacesAndNewlines)
        partial = ""
        guard !text.isEmpty else { return }
        onUtterance?(text, source)
    }

    /// Built outside the main actor: the tap runs on a real-time audio thread.
    nonisolated private static func makeTap(feed: RequestFeed, onLevel: @escaping @Sendable (Float) -> Void) -> AVAudioNodeTapBlock {
        return { buffer, _ in
            feed.append(buffer)
            if feed.tickLevelCounter() { onLevel(rms(buffer)) }
        }
    }

    nonisolated private static func rms(_ buffer: AVAudioPCMBuffer) -> Float {
        guard let ch = buffer.floatChannelData, buffer.frameLength > 0 else { return 0 }
        let n = Int(buffer.frameLength)
        var sum: Float = 0
        for i in 0..<n { sum += ch[0][i] * ch[0][i] }
        let db = 20 * log10(max(sqrt(sum / Float(n)), 1e-7))
        return max(0, min(1, (db + 60) / 60)) // -60 dB...0 dB -> 0...1
    }
}

/// Holds the current recognition request so the audio thread can append to it safely.
final class RequestFeed: @unchecked Sendable {
    private let lock = NSLock()
    private var request: SFSpeechAudioBufferRecognitionRequest?

    /// Swap in a new request; returns the previous one.
    @discardableResult
    func set(_ new: SFSpeechAudioBufferRecognitionRequest?) -> SFSpeechAudioBufferRecognitionRequest? {
        lock.lock(); defer { lock.unlock() }
        let old = request
        request = new
        return old
    }

    private var levelCounter = 0
    /// True every 6th buffer, to throttle level-meter updates (~8 per second).
    func tickLevelCounter() -> Bool {
        lock.lock(); defer { lock.unlock() }
        levelCounter += 1
        return levelCounter % 6 == 0
    }

    func append(_ buffer: AVAudioPCMBuffer) {
        lock.lock(); defer { lock.unlock() }
        request?.append(buffer)
    }
}
