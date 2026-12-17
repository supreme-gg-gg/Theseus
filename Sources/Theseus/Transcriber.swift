import AVFoundation
import Combine
import CoreAudio
import CoreMedia
import Foundation
import Speech

/// One finished utterance from an audio file, with its position in the recording.
struct TimedUtterance: Sendable, Codable {
    var text: String
    var start: Double   // seconds into the recording
    var end: Double
}

/// Speech-to-text with Apple's SpeechAnalyzer + SpeechTranscriber (macOS 26+), fully on-device.
///
/// Live mic: audio is converted to the analyzer's format and streamed in. Volatile (in-progress)
/// results show as grey partial text; finalized results are collected, and when nobody has said
/// anything new for `pauseToCommit` seconds they are committed as one utterance.
///
/// Audio files are transcribed much faster than real time (`transcribeFile`), then replayed at
/// the chosen speed using the timestamps, so a 1-hour episode can be tested in 15 minutes or less.
@MainActor
final class Transcriber: ObservableObject {
    enum State: Equatable { case off, starting, listening, replaying, error(String) }

    @Published private(set) var state: State = .off
    @Published private(set) var partial = ""
    @Published private(set) var level: Float = 0          // 0...1, mic input level for the meter
    @Published private(set) var lastHeardAt: Date?
    /// SpeechAnalyzer always runs on this Mac.
    let onDevice = true

    /// Called on the main actor with each finished utterance.
    var onUtterance: ((String, LineSource) -> Void)?

    private let pauseToCommit: TimeInterval = 1.3
    private let maxUtteranceWords = 60

    private var engine: AVAudioEngine?
    private var analyzer: SpeechAnalyzer?
    private var inputContinuation: AsyncStream<AnalyzerInput>.Continuation?
    private var resultsTask: Task<Void, Never>?
    private var replayTask: Task<Void, Never>?
    private var timer: Timer?
    private var finalized = ""        // finalized text not yet committed
    private var volatile = ""         // the in-progress guess after it
    private var lastChange = Date()

    nonisolated static let locale = Locale(identifier: "en-US")

    // MARK: Setup shared by mic and files

    /// A transcriber module for the closest supported English locale, with its model installed.
    nonisolated static func makeModule(live: Bool) async throws -> SpeechTranscriber {
        guard SpeechTranscriber.isAvailable else {
            throw LLMError(kind: .api, message: "On-device speech transcription isn't available on this Mac.")
        }
        guard let locale = await SpeechTranscriber.supportedLocale(equivalentTo: locale) else {
            throw LLMError(kind: .api, message: "English speech transcription isn't supported on this Mac.")
        }
        let module = SpeechTranscriber(locale: locale, transcriptionOptions: [],
                                       reportingOptions: live ? [.volatileResults, .fastResults] : [],
                                       attributeOptions: [.audioTimeRange])
        if let request = try await AssetInventory.assetInstallationRequest(supporting: [module]) {
            try await request.downloadAndInstall()   // first run only: downloads the English model
        }
        return module
    }

    nonisolated static func context() -> AnalysisContext {
        let c = AnalysisContext()
        c.contextualStrings[AnalysisContext.ContextualStringsTag("general")] = ["Theseus", "Hey Theseus"]
        return c
    }

    // MARK: Mic

    static func requestMicPermission() async -> String? {
        let mic = await AVCaptureDevice.requestAccess(for: .audio)
        return mic ? nil : "Microphone access isn't allowed. Turn it on in System Settings → Privacy & Security → Microphone."
    }

    static var inputDeviceName: String? {
        let args = CommandLine.arguments
        if let i = args.firstIndex(of: "--input-device"), i + 1 < args.count { return args[i + 1] }
        return UserDefaults.standard.string(forKey: "inputDevice").flatMap { $0.isEmpty ? nil : $0 }
    }

    /// The CoreAudio device with this exact name that has input channels.
    static func audioDevice(named name: String) -> AudioDeviceID? {
        let system = AudioObjectID(kAudioObjectSystemObject)
        var addr = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDevices,
                                              mScope: kAudioObjectPropertyScopeGlobal,
                                              mElement: kAudioObjectPropertyElementMain)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(system, &addr, 0, nil, &size) == noErr else { return nil }
        var ids = [AudioDeviceID](repeating: 0, count: Int(size) / MemoryLayout<AudioDeviceID>.size)
        guard AudioObjectGetPropertyData(system, &addr, 0, nil, &size, &ids) == noErr else { return nil }
        for id in ids {
            var nameAddr = AudioObjectPropertyAddress(mSelector: kAudioObjectPropertyName,
                                                      mScope: kAudioObjectPropertyScopeGlobal,
                                                      mElement: kAudioObjectPropertyElementMain)
            var cf: Unmanaged<CFString>?
            var n = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
            guard AudioObjectGetPropertyData(id, &nameAddr, 0, nil, &n, &cf) == noErr,
                  let deviceName = cf?.takeRetainedValue() as String?, deviceName == name else { continue }
            var inAddr = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyStreams,
                                                    mScope: kAudioObjectPropertyScopeInput,
                                                    mElement: kAudioObjectPropertyElementMain)
            var streams: UInt32 = 0
            if AudioObjectGetPropertyDataSize(id, &inAddr, 0, nil, &streams) == noErr, streams > 0 { return id }
        }
        return nil
    }

    func startMic() async {
        guard state == .off || isError else { return }
        state = .starting
        if let problem = await Self.requestMicPermission() { state = .error(problem); return }
        do {
            let module = try await Self.makeModule(live: true)
            let analyzer = SpeechAnalyzer(modules: [module])
            try? await analyzer.setContext(Self.context())
            guard let format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [module]) else {
                state = .error("No audio format is compatible with the speech model.")
                return
            }
            try await analyzer.prepareToAnalyze(in: format)

            let engine = AVAudioEngine()
            let input = engine.inputNode
            // `--input-device "<name>"` (or the inputDevice default) listens to another input, such as
            // a USB interface or the BlackHole loopback used to feed test audio in as if it were live.
            if let name = Self.inputDeviceName {
                guard let id = Self.audioDevice(named: name) else {
                    state = .error("No audio input named “\(name)”.")
                    return
                }
                try input.auAudioUnit.setDeviceID(id)
            }
            let micFormat = input.outputFormat(forBus: 0)
            guard micFormat.sampleRate > 0, micFormat.channelCount > 0 else {
                state = .error("No microphone input found.")
                return
            }
            let (stream, continuation) = AsyncStream<AnalyzerInput>.makeStream(bufferingPolicy: .unbounded)
            let onLevel: @Sendable (Float) -> Void = { [weak self] lvl in
                Task { @MainActor [weak self] in self?.level = lvl }
            }
            // The macOS 27 throwing variant (the old installTap is deprecated).
            try input.__installTap(onBus: 0, bufferSize: 2048, format: micFormat, error: (),
                                   block: Self.makeTap(from: micFormat, to: format, continuation: continuation, onLevel: onLevel))
            engine.prepare()
            try engine.start()

            self.engine = engine
            self.analyzer = analyzer
            self.inputContinuation = continuation
            try await analyzer.start(inputSequence: stream)
            listen(to: module)
            startTimer()
            state = .listening
        } catch {
            stop()
            state = .error("Couldn't start listening: \(error.localizedDescription)")
        }
    }

    private func listen(to module: SpeechTranscriber) {
        resultsTask = Task { @MainActor [weak self] in
            do {
                for try await result in module.results {
                    guard let self else { return }
                    let text = String(result.text.characters)
                    if result.isFinal {
                        self.finalized = [self.finalized, text.trimmingCharacters(in: .whitespaces)]
                            .filter { !$0.isEmpty }.joined(separator: " ")
                        self.volatile = ""
                    } else {
                        self.volatile = text
                    }
                    self.lastChange = Date()
                    self.lastHeardAt = Date()
                    self.partial = [self.finalized, self.volatile].filter { !$0.isEmpty }.joined(separator: " ")
                    if self.finalized.wordCount >= self.maxUtteranceWords && self.volatile.isEmpty { self.commit() }
                }
            } catch {
                guard let self, self.state == .listening else { return }
                self.state = .error("Speech recognition stopped: \(error.localizedDescription)")
            }
        }
    }

    func stop() {
        replayTask?.cancel()
        replayTask = nil
        timer?.invalidate()
        timer = nil
        engine?.inputNode.removeTap(onBus: 0)
        engine?.stop()
        engine = nil
        inputContinuation?.finish()
        inputContinuation = nil
        if let analyzer {
            Task { try? await analyzer.finalizeAndFinishThroughEndOfInput() }
        }
        analyzer = nil
        // Whatever was heard, finalized or not, is kept.
        finalized = [finalized, volatile].filter { !$0.isEmpty }.joined(separator: " ")
        volatile = ""
        commit()
        resultsTask?.cancel()
        resultsTask = nil
        partial = ""
        level = 0
        state = .off
    }

    private var isError: Bool { if case .error = state { return true } else { return false } }

    private func startTimer() {
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 0.3, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in self?.checkForPause() }
        }
    }

    private func checkForPause() {
        guard !finalized.isEmpty, volatile.isEmpty, Date().timeIntervalSince(lastChange) >= pauseToCommit else { return }
        commit()
    }

    private func commit() {
        let text = finalized.trimmingCharacters(in: .whitespacesAndNewlines)
        finalized = ""
        partial = volatile
        guard !text.isEmpty else { return }
        onUtterance?(text, .mic)
    }

    /// Built outside the main actor: the tap runs on a real-time audio thread.
    nonisolated private static func makeTap(from: AVAudioFormat, to: AVAudioFormat,
                                            continuation: AsyncStream<AnalyzerInput>.Continuation,
                                            onLevel: @escaping @Sendable (Float) -> Void) -> AVAudioNodeTapBlock {
        let converter = from == to ? nil : AVAudioConverter(from: from, to: to)
        var counter = 0
        return { buffer, _ in
            counter += 1
            if counter % 4 == 0 { onLevel(rms(buffer)) }
            guard let converter else { continuation.yield(AnalyzerInput(buffer: buffer)); return }
            let ratio = to.sampleRate / from.sampleRate
            let capacity = AVAudioFrameCount(Double(buffer.frameLength) * ratio) + 64
            guard let out = AVAudioPCMBuffer(pcmFormat: to, frameCapacity: capacity) else { return }
            var fed = false
            var error: NSError?
            converter.convert(to: out, error: &error) { _, status in
                if fed { status.pointee = .noDataNow; return nil }
                fed = true
                status.pointee = .haveData
                return buffer
            }
            if error == nil, out.frameLength > 0 { continuation.yield(AnalyzerInput(buffer: out)) }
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

    // MARK: Audio files

    /// Transcribe a whole recording, faster than real time. Each finalized phrase becomes one utterance.
    nonisolated static func transcribeFile(_ url: URL) async throws -> [TimedUtterance] {
        let module = try await makeModule(live: false)
        let file = try AVAudioFile(forReading: url)
        let analyzer = SpeechAnalyzer(modules: [module])
        try? await analyzer.setContext(context())
        let collector = Task { () -> [TimedUtterance] in
            var out: [TimedUtterance] = []
            for try await r in module.results where r.isFinal {
                let text = String(r.text.characters).trimmingCharacters(in: .whitespacesAndNewlines)
                guard !text.isEmpty else { continue }
                out.append(TimedUtterance(text: text, start: r.range.start.seconds, end: r.range.end.seconds))
            }
            return out
        }
        if let last = try await analyzer.analyzeSequence(from: file) {
            try await analyzer.finalizeAndFinish(through: last)
        } else {
            await analyzer.cancelAndFinishNow()
        }
        return merge(try await collector.value)
    }

    /// The analyzer finalizes roughly sentence by sentence. Join sentences spoken without a real
    /// pause into one utterance, the same way the live mic commits on a pause.
    nonisolated static func merge(_ parts: [TimedUtterance], pause: Double = 0.6, maxWords: Int = 45) -> [TimedUtterance] {
        var out: [TimedUtterance] = []
        for p in parts {
            if var last = out.last, p.start - last.end < pause, last.text.wordCount + p.text.wordCount <= maxWords {
                last.text += " " + p.text
                last.end = p.end
                out[out.count - 1] = last
            } else {
                out.append(p)
            }
        }
        return out
    }

    /// App replay: transcribe the file first, then play the utterances out at `speed`× using their timestamps.
    func replayAudio(url: URL, speed: Double) async {
        stop()
        state = .replaying
        partial = "Transcribing \(url.lastPathComponent)…"
        let utterances: [TimedUtterance]
        do { utterances = try await Self.transcribeFile(url) } catch {
            partial = ""
            state = .error("Couldn't transcribe the recording: \(error.localizedDescription)")
            return
        }
        partial = ""
        replayTask = Task { @MainActor [weak self] in
            let started = Date()
            for u in utterances {
                let due = started.addingTimeInterval(u.end / max(speed, 0.1))
                let wait = due.timeIntervalSinceNow
                if wait > 0 { try? await Task.sleep(nanoseconds: UInt64(wait * 1_000_000_000)) }
                guard let self, !Task.isCancelled else { return }
                self.lastHeardAt = Date()
                self.onUtterance?(u.text, .replay)
            }
            if !Task.isCancelled, let self, self.state == .replaying { self.state = .off }
        }
    }
}
