import AVFoundation
import Combine
#if os(macOS)
import CoreAudio
#endif
import CoreMedia
import Foundation
import Speech

/// One finished utterance from an audio file, with its position in the recording.
struct TimedUtterance: Sendable, Codable {
    var text: String
    var start: Double   // seconds into the recording
    var end: Double
    /// "Speaker 1", when the voices were told apart (`Recording`).
    var speaker: String? = nil
}

/// One spoken word of an audio file and where the recognizer heard it. The times run on from word to word, pauses
/// included, and can be a fifth of a second out: enough to find the place, not to cut at.
struct TimedWord: Sendable, Codable, Equatable {
    var text: String    // with its punctuation
    var start: Double   // seconds into the recording
    var end: Double
    /// How sure the recognizer was of the word, 0...1, when it says (a transcribed recording; not live).
    var confidence: Double? = nil
}

/// Tells a microphone that hears talk but gets no words out of it from one that is simply in a quiet room.
struct UnheardSound {
    static let speechLevel: Float = 0.35
    private var since: Date?, last: Date?

    mutating func sound(at now: Date) {
        if let last, now.timeIntervalSince(last) > 5 { since = nil }   // a pause: a door or a cough isn't talk
        since = since ?? now
        last = now
    }
    mutating func words() { since = nil; last = nil }
    /// More than 20 s of sound, still going on, without a single word.
    func isStuck(at now: Date) -> Bool {
        guard let since, let last else { return false }
        return now.timeIntervalSince(since) > 20 && now.timeIntervalSince(last) <= 5
    }
}

/// The microphone's level, 0...1, for the meter. It changes about six times a second while listening.
@MainActor
final class MicLevel: ObservableObject {
    @Published fileprivate(set) var value: Float = 0
}

/// The words of the line being said (grey partial text). It changes with every result from the recognizer.
@MainActor
final class PendingWords: ObservableObject {
    @Published fileprivate(set) var text = ""
}

/// Speech-to-text with Apple's SpeechAnalyzer + SpeechTranscriber, fully on-device.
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

    /// The only thing a change here announces: it changes when listening starts, stops or fails. The level and the
    /// words in progress change several times a second, so they have observable objects of their own (`meter`,
    /// `pending`): a view that shows one of them redraws, and the window, toolbar and menus that follow `state` don't.
    @Published private(set) var state: State = .off
    let pending = PendingWords()
    let meter = MicLevel()
    /// The line being said, as far as it has been heard.
    private(set) var partial: String {
        get { pending.text }
        set { if pending.text != newValue { pending.text = newValue } }
    }
    /// 0...1, mic input level for the meter.
    private(set) var level: Float {
        get { meter.value }
        set { if meter.value != newValue { meter.value = newValue } }
    }
    /// Not announced: the status line reads it on its own once-a-second tick.
    private(set) var lastHeardAt: Date? { didSet { unheard.words() } }
    /// Sound is coming in but nothing is recognised: the status line says so instead of "Listening".
    private(set) var unheard = UnheardSound()

    /// Called on the main actor with each finished utterance: its text, source, speaker, and when its first words were heard.
    var onUtterance: ((String, LineSource, String?, Date?) -> Void)?
    /// When the line now being said began; nil between lines.
    var lineStartedAt: Date? { lanes.compactMap(\.startedAt).min() }

    private let pauseToCommit: TimeInterval = 1.3
    private let maxUtteranceWords = 60
    /// In continuous speech (no 1.3 s pause) finalized text is committed at its last sentence end
    /// once it reaches this many words, so cards and the map don't wait for a speaker to stop.
    private let sentenceSplitWords = 30

    private var engine: AVAudioEngine?
    private var lanes: [Lane] = []
    /// Who spoke when, on a shared mic (nil with separate mics or when speaker labels are off).
    private(set) var speakers: SpeakerTracker?
    private var replayTask: Task<Void, Never>?
    /// Bumped by stop(), so a replay still transcribing knows it was cancelled.
    private var replayGeneration = 0
    private var fileFeed: Task<Void, Never>?

    /// Testing: feed this audio file into the live path (recognizer, speaker labels, line splitting) in place
    /// of the mic, paced at `speed`× real time. No playback, no mic permission. Set by test launch flags.
    nonisolated(unsafe) static var fileInput: (url: URL, speed: Double)?
    private var timer: Timer?

    /// The language to listen in: the open session's. The apps set it before listening starts.
    var language = SessionLanguage.english

    // MARK: Setup shared by mic and files

    /// A transcriber module for the closest supported locale of the language, with its model installed.
    nonisolated static func makeModule(live: Bool, language: SessionLanguage) async throws -> SpeechTranscriber {
        guard SpeechTranscriber.isAvailable else {
            throw LLMError(kind: .api, message: "On-device speech transcription isn't available on this device.")
        }
        guard let locale = await SpeechTranscriber.supportedLocale(equivalentTo: language.locale) else {
            throw LLMError(kind: .api, message: "\(language.name) speech transcription isn't supported on this device.")
        }
        let module = SpeechTranscriber(locale: locale, transcriptionOptions: [],
                                       reportingOptions: live ? [.volatileResults, .fastResults] : [],
                                       attributeOptions: live ? [.audioTimeRange] : [.audioTimeRange, .transcriptionConfidence])
        await ModelSetup.makeRoom(for: module)
        if let request = try await AssetInventory.assetInstallationRequest(supporting: [module]) {
            try await request.downloadAndInstall()   // first run in this language only: downloads its model
        }
        return module
    }

    nonisolated static func context(_ language: SessionLanguage) -> AnalysisContext {
        let c = AnalysisContext()
        if language.wakePhrase { c.contextualStrings[AnalysisContext.ContextualStringsTag("general")] = ["Theseus", "Hey Theseus"] }
        return c
    }

    // MARK: Mic

    static func requestMicPermission() async -> String? {
        #if os(macOS)
        let mic = await AVCaptureDevice.requestAccess(for: .audio)
        return mic ? nil : "Microphone access isn't allowed. Turn it on in System Settings → Privacy & Security → Microphone."
        #else
        let mic = await AVAudioApplication.requestRecordPermission()
        return mic ? nil : "Microphone access isn't allowed. Turn it on in Settings → Privacy & Security → Microphone."
        #endif
    }

    /// Set by the iPhone app: configures and activates the audio session before the engine starts.
    static var prepareAudioSession: (() throws -> Void)?

    #if os(macOS)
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

    /// Input device names that have input channels, for Settings.
    static func inputDeviceNames() -> [String] {
        let system = AudioObjectID(kAudioObjectSystemObject)
        var addr = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDevices,
                                              mScope: kAudioObjectPropertyScopeGlobal,
                                              mElement: kAudioObjectPropertyElementMain)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(system, &addr, 0, nil, &size) == noErr else { return [] }
        var ids = [AudioDeviceID](repeating: 0, count: Int(size) / MemoryLayout<AudioDeviceID>.size)
        guard AudioObjectGetPropertyData(system, &addr, 0, nil, &size, &ids) == noErr else { return [] }
        var out: [String] = []
        for id in ids {
            var inAddr = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyStreams,
                                                    mScope: kAudioObjectPropertyScopeInput,
                                                    mElement: kAudioObjectPropertyElementMain)
            var streams: UInt32 = 0
            guard AudioObjectGetPropertyDataSize(id, &inAddr, 0, nil, &streams) == noErr, streams > 0 else { continue }
            var nameAddr = AudioObjectPropertyAddress(mSelector: kAudioObjectPropertyName,
                                                      mScope: kAudioObjectPropertyScopeGlobal,
                                                      mElement: kAudioObjectPropertyElementMain)
            var cf: Unmanaged<CFString>?
            var n = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
            if AudioObjectGetPropertyData(id, &nameAddr, 0, nil, &n, &cf) == noErr, let name = cf?.takeRetainedValue() as String? {
                out.append(name)
            }
        }
        return out
    }
    #endif

    /// What the microphone delivers. On the Mac, an input chosen by name keeps the *default* input's format on the
    /// node's output side, and starting then fails when the two differ (AirPods as default: 24 kHz); its input side is right.
    nonisolated static func format(_ input: AVAudioInputNode) -> AVAudioFormat {
        #if os(macOS)
        return input.inputFormat(forBus: 0)
        #else
        return input.outputFormat(forBus: 0)
        #endif
    }

    /// How the hosts are recorded (Settings → Microphones).
    enum MicSetup: String, CaseIterable, Identifiable {
        /// One shared microphone (the Mac's own, by default): speakers are told apart on device.
        case shared
        /// One microphone per person on a multi-channel input: each channel is one speaker.
        case separate
        var id: String { rawValue }
        static var current: MicSetup {
            MicSetup(rawValue: UserDefaults.standard.string(forKey: "micSetup") ?? "") ?? .shared
        }
    }

    /// Speaker labels on a shared mic (Settings; on by default).
    static var diarizationEnabled: Bool {
        UserDefaults.standard.object(forKey: "speakerLabels") as? Bool ?? true
    }

    /// One speech recognizer and its pending text. A shared mic has one lane; separate mics have
    /// one lane per input channel, each a known speaker.
    @MainActor final class Lane {
        let channel: Int
        let fixedSpeaker: String?
        let analyzer: SpeechAnalyzer
        let module: SpeechTranscriber
        let continuation: AsyncStream<AnalyzerInput>.Continuation
        var resultsTask: Task<Void, Never>?
        var finalized = ""        // finalized text not yet committed
        var volatile = ""         // the in-progress guess after it
        var lastChange = Date()
        var startedAt: Date?      // when the pending text's first words were heard
        var start: Double?        // audio time (s) where the pending finalized text starts
        var end: Double = 0       // and ends
        var volatileEnd: Double = 0
        /// Audio already committed by `flushPending` as a volatile guess: its final result is skipped.
        var committedThrough: Double = 0
        /// Summed input levels of every channel while this lane had pending text (bleed check).
        var levelSums: [Float] = []
        var levelCount = 0

        init(channel: Int, fixedSpeaker: String?, analyzer: SpeechAnalyzer, module: SpeechTranscriber,
             continuation: AsyncStream<AnalyzerInput>.Continuation) {
            self.channel = channel; self.fixedSpeaker = fixedSpeaker
            self.analyzer = analyzer; self.module = module; self.continuation = continuation
        }
    }

    /// Starts listening. From an error state it cleans up first; any failure leaves a clean `.error` state
    /// (no analyzers running, never stuck on `.starting`).
    func startMic() async {
        if isError { stop() }
        guard state == .off else { return }
        state = .starting
        unheard.words()
        let file: AVAudioFile?
        if let f = Self.fileInput {
            do { file = try AVAudioFile(forReading: f.url) } catch {
                state = .error("Couldn't open the test audio file: \(error.localizedDescription)")
                return
            }
        } else {
            file = nil
            if let problem = await Self.requestMicPermission() {
                if state == .starting { state = .error(problem) }
                return
            }
        }
        var started: [Lane] = []
        var tapped: AVAudioEngine?
        /// Undoes a partial start. `message` nil: stop() was called meanwhile, so the state is already right.
        func fail(_ message: String?) {
            tapped?.inputNode.removeTap(onBus: 0)
            tapped?.stop()
            for lane in started {
                lane.continuation.finish()
                let analyzer = lane.analyzer
                Task { await analyzer.cancelAndFinishNow() }
            }
            if let message, state == .starting { state = .error(message) }
        }
        do {
            if file == nil { try Self.prepareAudioSession?() }
            let engine = AVAudioEngine()
            // A recording (`--input-file`) never touches the mic, so it doesn't ask for it either.
            let input = file == nil ? engine.inputNode : nil
            #if os(macOS)
            // `--input-device "<name>"` (or the inputDevice setting) listens to another input, such as
            // a USB interface or the BlackHole loopback used to feed test audio in as if it were live.
            if let name = Self.inputDeviceName {
                guard let id = Self.audioDevice(named: name) else { return fail("No audio input named “\(name)”.") }
                try input?.auAudioUnit.setDeviceID(id)
            }
            #endif
            guard let micFormat = file?.processingFormat ?? input.map(Self.format) else { return fail("No microphone input found.") }
            #if DEBUG
            NSLog("[Theseus] input format %@", micFormat.description)
            #endif
            guard micFormat.sampleRate > 0, micFormat.channelCount > 0 else { return fail("No microphone input found.") }

            let setup = Self.MicSetup.current
            let channels = setup == .separate ? Int(micFormat.channelCount) : 1
            if setup == .separate && channels < 2 {
                return fail("Separate microphones need an input with 2 or more channels (Settings → Microphones).")
            }
            var format: AVAudioFormat?
            let language = language
            for ch in 0..<channels {
                let module = try await Self.makeModule(live: true, language: language)
                let analyzer = SpeechAnalyzer(modules: [module])
                try? await analyzer.setContext(Self.context(language))
                guard let f = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [module]) else {
                    return fail("No audio format is compatible with the speech model.")
                }
                format = f
                try await analyzer.prepareToAnalyze(in: f)
                let (stream, continuation) = AsyncStream<AnalyzerInput>.makeStream(bufferingPolicy: .unbounded)
                let lane = Lane(channel: ch, fixedSpeaker: setup == .separate ? "Mic \(ch + 1)" : nil,
                                analyzer: analyzer, module: module, continuation: continuation)
                try await analyzer.start(inputSequence: stream)
                started.append(lane)
            }
            guard state == .starting else { return fail(nil) }   // stopped while the models loaded
            guard let format else { return fail("No microphone input found.") }

            // Shared mic: tell speakers apart on device (the model downloads on first use). One tracker per
            // session, so "Speaker 2" stays the same voice across a pause.
            if setup == .shared && Self.diarizationEnabled {
                if speakers == nil {
                    let tracker = SpeakerTracker()
                    speakers = tracker
                    Task { await tracker.prepare() }
                }
                speakers?.beginSegment()
            } else {
                speakers = nil
            }

            let onLevels: @Sendable ([Float]) -> Void = { [weak self] lv in
                Task { @MainActor [weak self] in self?.levels(lv) }
            }
            let tap = Self.makeTap(from: micFormat, to: format, split: setup == .separate,
                                   continuations: started.map(\.continuation),
                                   speakers: speakers, onLevels: onLevels)
            if let file {
                fileFeed = Self.feed(file, speed: Self.fileInput?.speed ?? 1, into: tap)
            } else {
                try input?.__installTap(onBus: 0, bufferSize: 2048, format: micFormat, error: (), block: tap)
                tapped = engine
                engine.prepare()
                try engine.start()
                self.engine = engine
                observeAudioChanges(engine)
            }
            self.lanes = started
            for lane in started { listen(lane) }
            startTimer()
            listeningSince = Date()
            state = .listening
        } catch {
            fail("Couldn't start listening: \(error.localizedDescription)")
        }
    }

    /// A new conversation: speaker labels start again from Speaker 1.
    func resetSpeakers() { speakers = nil }

    // MARK: Audio route changes

    private var observers: [NSObjectProtocol] = []
    private var restartTask: Task<Void, Never>?
    private var restarts: [Date] = []
    private var listeningSince = Date.distantPast

    /// A headset plugged in or the default input switched: the engine stops delivering audio, so the mic is
    /// restarted (the session and its lines are untouched).
    private func observeAudioChanges(_ engine: AVAudioEngine) {
        let nc = NotificationCenter.default
        let changed: @Sendable (Notification) -> Void = { [weak self] _ in
            Task { @MainActor [weak self] in self?.audioChanged() }
        }
        observers.append(nc.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine, queue: nil, using: changed))
        #if os(iOS)
        observers.append(nc.addObserver(forName: AVAudioSession.routeChangeNotification, object: nil, queue: nil) { [weak self] note in
            // Our own category and input choices post route changes too: only a device coming or going matters.
            let reason = (note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt).flatMap(AVAudioSession.RouteChangeReason.init)
            guard reason == .newDeviceAvailable || reason == .oldDeviceUnavailable else { return }
            Task { @MainActor [weak self] in self?.audioChanged() }
        })
        observers.append(nc.addObserver(forName: AVAudioSession.mediaServicesWereResetNotification, object: nil, queue: nil, using: changed))
        #endif
    }

    private func audioChanged() {
        // Starting the engine can post a change of its own.
        guard state == .listening, Date().timeIntervalSince(listeningSince) > 1 else { return }
        restartTask?.cancel()
        restartTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 500_000_000)   // one restart for a burst of notifications
            guard let self, !Task.isCancelled, self.state == .listening else { return }
            self.restartTask = nil   // so stop() below doesn't cancel this task
            let now = Date()
            self.restarts = self.restarts.filter { now.timeIntervalSince($0) < 30 } + [now]
            self.stop()
            if self.restarts.count > 3 {
                self.state = .error("The audio input keeps changing. Check the microphone, then start listening again.")
                return
            }
            NSLog("[Theseus] Audio input changed: restarting the microphone")
            await self.startMic()
        }
    }

    private var levelLogAt = Date.distantPast
    private func levels(_ lv: [Float]) {
        level = lv.max() ?? 0
        if level > UnheardSound.speechLevel { unheard.sound(at: Date()) }
        #if DEBUG
        if Date().timeIntervalSince(levelLogAt) > 5 {
            levelLogAt = Date()
            NSLog("[Theseus] input level %.4f, %d characters pending", level, partial.count)
        }
        #endif
        for lane in lanes where !(lane.finalized.isEmpty && lane.volatile.isEmpty) {
            if lane.levelSums.count != lv.count { lane.levelSums = Array(repeating: 0, count: lv.count) }
            for i in lv.indices { lane.levelSums[i] += lv[i] }
            lane.levelCount += 1
        }
    }

    private func listen(_ lane: Lane) {
        lane.resultsTask = Task { @MainActor [weak self] in
            do {
                for try await result in lane.module.results {
                    guard let self else { return }
                    var text = Words.tidy(String(result.text.characters))
                    let r = result.range
                    if result.isFinal {
                        // Its volatile guess was already committed as a line (Ask was pressed or let go): skip it, or
                        // keep only the words after it, so they aren't said twice.
                        if r.end.isNumeric, r.end.seconds <= lane.committedThrough + 0.05 { continue }
                        var from = r.start.seconds
                        var heard = result.text
                        if r.start.isNumeric, r.start.seconds < lane.committedThrough {
                            heard = Self.part(of: result.text, after: lane.committedThrough)
                            text = Words.tidy(String(heard.characters)).trimmingCharacters(in: .whitespaces)
                            from = lane.committedThrough
                        }
                        if self.language.cutsLongResults, r.start.isNumeric, r.end.isNumeric, r.end.seconds - from >= Self.longResult {
                            self.takeLongResult(heard, lane: lane, until: r.end.seconds)
                            lane.lastChange = Date()
                            self.lastHeardAt = Date()
                            continue
                        }
                        if r.start.isNumeric, r.duration.isNumeric {
                            if lane.start == nil || lane.finalized.isEmpty { lane.start = from }
                            lane.end = max(lane.end, r.end.seconds)
                        }
                        if self.language.cutsLongResults {
                            // The full stop of the result before: it closes the text still waiting, or has nothing left to close.
                            let opening = Self.openingMarks(of: text)
                            if !opening.marks.isEmpty, !lane.finalized.isEmpty { lane.finalized += opening.marks }
                            text = opening.rest
                        }
                        lane.finalized = Words.join([lane.finalized, text.trimmingCharacters(in: .whitespaces)])
                        lane.volatile = ""
                    } else {
                        lane.volatile = self.language.cutsLongResults ? Self.openingMarks(of: text).rest : text
                        if r.end.isNumeric { lane.volatileEnd = max(lane.volatileEnd, r.end.seconds) }
                    }
                    lane.lastChange = Date()
                    self.lastHeardAt = Date()
                    self.updatePartial()
                    if lane.finalized.wordCount >= self.maxUtteranceWords && lane.volatile.isEmpty { self.commit(lane) }
                    else if lane.finalized.wordCount >= self.sentenceSplitWords { self.commitCompleteSentences(lane) }
                }
            } catch {
                guard let self, self.state == .listening else { return }
                self.state = .error("Speech recognition stopped: \(error.localizedDescription)")
            }
        }
    }

    /// Live, the French, German and Spanish recognizers put the full stop that ends one result at the start of the
    /// next (". Aber Island ist klein"). The marks a text opens with, and what follows them. A mark that opens a
    /// sentence in the language's own writing ("¿Quién paga?", «…») is not one of them. English results are not
    /// passed through this (`SessionLanguage.cutsLongResults`).
    nonisolated static func openingMarks(of text: String) -> (marks: String, rest: String) {
        let from = text.drop(while: \.isWhitespace)
        let marks = from.prefix { $0.endsSentence || ",;:，、；：".contains($0) }
        guard !marks.isEmpty else { return ("", text) }
        return (String(marks), String(from.dropFirst(marks.count).drop(while: \.isWhitespace)))
    }

    /// The words of a result that end after `seconds` of audio, by their time ranges. Words without a time are kept.
    nonisolated static func words(of text: AttributedString, after seconds: Double) -> String {
        Words.tidy(String(part(of: text, after: seconds).characters)).trimmingCharacters(in: .whitespaces)
    }

    nonisolated static func part(of text: AttributedString, after seconds: Double) -> AttributedString {
        var kept = AttributedString()
        for run in text.runs {
            if let range = run.audioTimeRange, range.end.isNumeric, range.end.seconds <= seconds + 0.05 { continue }
            kept.append(text[run.range])
        }
        return kept
    }

    // MARK: Long results

    /// A finalized result that covers this many seconds is the recognizer handing over a long stretch at once: several
    /// sentences, few full stops, and often two speakers. It does that in Chinese, 15 to 20 seconds at a time; in
    /// English it finalizes sentence by sentence and a result this long is rare. Such a result is not held back for
    /// a pause or a sentence end: it becomes lines at once, one for each speaker's turn. English is left out
    /// (`SessionLanguage.cutsLongResults`), so its lines are made as they always were.
    nonisolated static let longResult = 10.0

    /// A result cut into phrases at its pauses. The recognizer's times run on from word to word with the pauses
    /// inside them, so a pause shows as a word that took longer than its length explains, or as a punctuation
    /// mark that took time. Each phrase has the times its own words were said.
    nonisolated static func cutAtPauses(_ text: AttributedString, pause: Double = 0.25) -> [TimedUtterance] {
        struct Piece { var text: String; var start: Double?; var end: Double?; var letters: Int }
        let pieces: [Piece] = text.runs.map { run in
            let part = String(text[run.range].characters)
            let range = run.audioTimeRange.flatMap { $0.start.isNumeric && $0.end.isNumeric ? $0 : nil }
            return Piece(text: part, start: range?.start.seconds, end: range?.end.seconds,
                         letters: part.reduce(0) { $0 + ($1.isLetter || $1.isNumber ? 1 : 0) })
        }
        // How long one letter usually takes here: the middle value, so the pauses themselves don't count.
        let rates = pieces.compactMap { p in p.letters > 0 ? p.start.flatMap { a in p.end.map { ($0 - a) / Double(p.letters) } } : nil }.sorted()
        let rate = rates.isEmpty ? 0 : rates[rates.count / 2]
        var out: [TimedUtterance] = []
        var line = "", start: Double?, end = 0.0, silence = 0.0, last: Double?
        func close() {
            let t = Words.tidy(line).trimmingCharacters(in: .whitespacesAndNewlines)
            if !t.isEmpty, let start { out.append(TimedUtterance(text: t, start: start, end: max(start, end))) }
            line = ""; start = nil
        }
        for p in pieces {
            guard let a = p.start, let b = p.end else { line += p.text; continue }
            if p.letters == 0 {
                // A mark belongs to the words before it, and the time it took was silence. At the very start it
                // closes a sentence of the result before, which has gone: left out.
                if start != nil { line += p.text }
                silence += b - (last ?? a)
                last = b
                continue
            }
            let spoken = min(b - a, rate * Double(p.letters))
            silence += max(0, a - (last ?? a)) + (b - a - spoken)
            if silence >= pause, start != nil { close() }
            if start == nil { start = b - spoken }
            line += p.text
            end = b
            last = b
            silence = 0
        }
        close()
        return out
    }

    /// Phrases joined into lines: one for each stretch by the same speaker, and a new one where a line would pass
    /// `maxWords`. `who` names the speaker of a span of audio, or nil when nobody clearly holds it: such a phrase
    /// goes with the one before it.
    nonisolated static func turns(_ phrases: [TimedUtterance], maxWords: Int,
                                  who: (_ from: Double, _ to: Double) -> String?) -> [TimedUtterance] {
        var out: [TimedUtterance] = []
        var speaker: String?
        for p in phrases {
            let name = who(p.start, p.end)
            if var line = out.last, name == nil || speaker == nil || name == speaker,
               line.text.wordCount + p.text.wordCount <= maxWords {
                line.text = Words.join(line.text, p.text)
                line.end = p.end
                out[out.count - 1] = line
                speaker = speaker ?? name
            } else {
                out.append(p)
                speaker = name
            }
        }
        return out
    }

    /// A long result becomes lines now. Text still waiting from before goes out first when it is another speaker's.
    private func takeLongResult(_ text: AttributedString, lane: Lane, until end: Double) {
        let speakers = lane.fixedSpeaker == nil ? self.speakers : nil
        let lines = Self.turns(Self.cutAtPauses(text), maxWords: maxUtteranceWords) { speakers?.speaker(from: $0, to: $1) }
        lane.volatile = ""
        if !lane.finalized.isEmpty, let first = lines.first, let now = speakers?.speaker(from: first.start, to: first.end),
           let was = speakers?.speaker(from: lane.start ?? lane.end, to: lane.end), was != now {
            commit(lane)
        }
        for line in lines {
            if lane.finalized.isEmpty {
                lane.start = line.start
                // When its first words were heard: that long before the end of the result, which has just arrived.
                lane.startedAt = lane.startedAt ?? Date().addingTimeInterval(-max(0, end - line.start))
            }
            lane.end = max(lane.end, line.end)
            lane.finalized = Words.join([lane.finalized, line.text])
            commit(lane)
        }
        lane.end = max(lane.end, end)
        updatePartial()
    }

    /// Commits whatever is in progress as a line, now. Called when Ask is pressed, so a line someone was already
    /// saying stays an ordinary line, and when it is let go, so the question ends with the last word heard.
    func flushPending() {
        for lane in lanes where !(lane.finalized.isEmpty && lane.volatile.isEmpty) {
            if !lane.volatile.isEmpty {
                lane.committedThrough = max(lane.end, lane.volatileEnd)
                lane.end = lane.committedThrough
            }
            lane.finalized = Words.join([lane.finalized, lane.volatile])
            lane.volatile = ""
            commit(lane)
        }
    }

    private func updatePartial() {
        for lane in lanes {
            lane.startedAt = lane.finalized.isEmpty && lane.volatile.isEmpty ? nil : lane.startedAt ?? Date()
        }
        partial = lanes.map { Words.join([$0.finalized, $0.volatile]) }
            .filter { !$0.isEmpty }.joined(separator: " / ")
    }

    /// Reads the file in mic-sized buffers and hands them to the tap at `speed`× real time.
    nonisolated static func feed(_ file: AVAudioFile, speed: Double, into tap: @escaping AVAudioNodeTapBlock) -> Task<Void, Never> {
        Task.detached(priority: .userInitiated) {
            let format = file.processingFormat
            let frames: AVAudioFrameCount = 2048
            let started = Date()
            var position: AVAudioFramePosition = 0
            while !Task.isCancelled {
                guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames),
                      (try? file.read(into: buffer, frameCount: frames)) != nil, buffer.frameLength > 0 else { return }
                tap(buffer, AVAudioTime(sampleTime: position, atRate: format.sampleRate))
                position += AVAudioFramePosition(buffer.frameLength)
                let due = Double(position) / format.sampleRate / max(speed, 0.1)
                let wait = due - Date().timeIntervalSince(started)
                if wait > 0 { try? await Task.sleep(nanoseconds: UInt64(wait * 1_000_000_000)) }
            }
        }
    }

    /// Stops listening or replaying. Pending text is committed. Speaker labels are kept for the next start.
    func stop() {
        replayGeneration += 1
        restartTask?.cancel()
        restartTask = nil
        observers.forEach(NotificationCenter.default.removeObserver)
        observers = []
        replayTask?.cancel()
        replayTask = nil
        fileFeed?.cancel()
        fileFeed = nil
        timer?.invalidate()
        timer = nil
        engine?.inputNode.removeTap(onBus: 0)
        engine?.stop()
        engine = nil
        speakers?.endSegment()
        for lane in lanes {
            lane.continuation.finish()
            let analyzer = lane.analyzer
            Task { try? await analyzer.finalizeAndFinishThroughEndOfInput() }
            // Whatever was heard, finalized or not, is kept.
            lane.finalized = Words.join([lane.finalized, lane.volatile])
            lane.volatile = ""
            commit(lane, checkBleed: false)
            lane.resultsTask?.cancel()
        }
        lanes = []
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
        for lane in lanes where !lane.finalized.isEmpty && lane.volatile.isEmpty
            && Date().timeIntervalSince(lane.lastChange) >= pauseToCommit {
            commit(lane)
        }
    }

    /// The last mark that ends a sentence, in any script (. ? ! and 。？！ among others). Not a . ? or ! inside "2.5",
    /// "U.S." or "example.com", nor a full stop after a number at the very end, where the rest of the number may
    /// still be coming. Writing without spaces has none after a sentence either, so there the next sentence may follow at once.
    nonisolated static func sentenceEnd(in text: String) -> String.Index? {
        text.indices.last { i in
            guard text[i].endsSentence else { return false }
            guard ".?!".contains(text[i]) else { return true }
            let before = text[..<i], after = text[text.index(after: i)...]
            if let next = after.first, !next.isWhitespace, !"\"'”’)".contains(next), !next.joinsUnspaced { return false }
            guard text[i] == "." else { return true }
            if after.isEmpty, before.last?.isNumber == true { return false }
            // A single capital letter: an initial or an abbreviation, but not the word "I".
            if let letter = before.last, letter.isUppercase, letter != "I", before.dropLast().last?.isLetter != true { return false }
            return true
        }
    }

    /// Commits finalized text up to its last sentence end and keeps the rest for the next line.
    private func commitCompleteSentences(_ lane: Lane) {
        guard let end = Self.sentenceEnd(in: lane.finalized) else { return }
        let head = String(lane.finalized[...end]).trimmingCharacters(in: .whitespaces)
        guard head.wordCount >= 8 else { return }
        let total = max(1, lane.finalized.wordCount)
        let rest = String(lane.finalized[lane.finalized.index(after: end)...]).trimmingCharacters(in: .whitespaces)
        // Where the split falls in the audio, by share of words.
        let start = lane.start ?? lane.end
        let splitAt = start + (lane.end - start) * Double(head.wordCount) / Double(total)
        emit(head, lane: lane, from: start, to: splitAt, startedAt: lane.startedAt, checkBleed: true)
        lane.finalized = rest
        lane.start = rest.isEmpty ? nil : splitAt
        lane.startedAt = nil   // what is left is a new line, from now
        updatePartial()
    }

    private func commit(_ lane: Lane, checkBleed: Bool = true) {
        let text = lane.finalized.trimmingCharacters(in: .whitespacesAndNewlines)
        let start = lane.start ?? lane.end
        let startedAt = lane.startedAt
        lane.finalized = ""
        lane.start = nil
        updatePartial()
        guard !text.isEmpty else { return }
        emit(text, lane: lane, from: start, to: lane.end, startedAt: startedAt, checkBleed: checkBleed)
    }

    private func emit(_ text: String, lane: Lane, from: Double, to: Double, startedAt: Date?, checkBleed: Bool) {
        defer { lane.levelSums = []; lane.levelCount = 0 }
        if let fixed = lane.fixedSpeaker {
            // Separate mics: a voice also reaches the other mics, more quietly. Drop a line when
            // another channel was clearly louder (about 10 dB on the meter) while it was spoken.
            if checkBleed, lane.levelCount > 0, lane.channel < lane.levelSums.count {
                let own = lane.levelSums[lane.channel]
                let loudest = lane.levelSums.enumerated().filter { $0.offset != lane.channel }.map(\.element).max() ?? 0
                if loudest - own > 0.17 * Float(lane.levelCount) { return }
            }
            onUtterance?(text, .mic, fixed, startedAt)
        } else {
            onUtterance?(text, .mic, speakers?.speaker(from: from, to: to), startedAt)
        }
    }

    /// Built outside the main actor: the tap runs on a real-time audio thread. With `split`, each
    /// input channel goes to its own recognizer; otherwise the input goes to the one recognizer.
    nonisolated private static func makeTap(from: AVAudioFormat, to: AVAudioFormat, split: Bool,
                                            continuations: [AsyncStream<AnalyzerInput>.Continuation],
                                            speakers: SpeakerTracker?,
                                            onLevels: @escaping @Sendable ([Float]) -> Void) -> AVAudioNodeTapBlock {
        let mono = AVAudioFormat(standardFormatWithSampleRate: from.sampleRate, channels: 1)!
        let converter = split || from == to ? nil : AVAudioConverter(from: from, to: to)
        // Split: one converter per channel, because converters keep state between buffers.
        let splitConverters = split ? continuations.map { _ in mono == to ? nil : AVAudioConverter(from: mono, to: to) } : []
        var counter = 0
        return { buffer, _ in
            counter += 1
            if counter % 4 == 0 { onLevels(rmsPerChannel(buffer)) }
            if let speakers, let ch = buffer.floatChannelData {
                speakers.add(Array(UnsafeBufferPointer(start: ch[0], count: Int(buffer.frameLength))), sampleRate: from.sampleRate)
            }
            if split {
                guard let ch = buffer.floatChannelData else { return }
                for (i, c) in continuations.enumerated() where i < Int(buffer.format.channelCount) {
                    guard let m = AVAudioPCMBuffer(pcmFormat: mono, frameCapacity: buffer.frameLength) else { continue }
                    m.frameLength = buffer.frameLength
                    m.floatChannelData![0].update(from: ch[i], count: Int(buffer.frameLength))
                    if let conv = splitConverters[i] { convert(m, with: conv, to: to, into: c) } else { c.yield(AnalyzerInput(buffer: m)) }
                }
            } else if let c = continuations.first {
                if let converter { convert(buffer, with: converter, to: to, into: c) } else { c.yield(AnalyzerInput(buffer: buffer)) }
            }
        }
    }

    nonisolated private static func convert(_ buffer: AVAudioPCMBuffer, with converter: AVAudioConverter, to: AVAudioFormat,
                                            into c: AsyncStream<AnalyzerInput>.Continuation) {
        let ratio = to.sampleRate / buffer.format.sampleRate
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
        if error == nil, out.frameLength > 0 { c.yield(AnalyzerInput(buffer: out)) }
    }

    nonisolated private static func rmsPerChannel(_ buffer: AVAudioPCMBuffer) -> [Float] {
        guard let ch = buffer.floatChannelData, buffer.frameLength > 0 else { return [0] }
        let n = Int(buffer.frameLength)
        return (0..<Int(buffer.format.channelCount)).map { c in
            var sum: Float = 0
            for i in 0..<n { sum += ch[c][i] * ch[c][i] }
            let db = 20 * log10(max(sqrt(sum / Float(n)), 1e-7))
            return max(0, min(1, (db + 60) / 60)) // -60 dB...0 dB -> 0...1
        }
    }

    // MARK: Audio files

    /// Transcribe a whole recording, faster than real time. Each finalized phrase becomes one utterance.
    nonisolated static func transcribeFile(_ url: URL, language: SessionLanguage = .english) async throws -> [TimedUtterance] {
        merge(try await phrases(in: url, language: language).flatMap { p -> [TimedUtterance] in
            // A long stretch handed over at once is cut at its pauses; `merge` joins what was said without a real one.
            if language.cutsLongResults, p.end - p.start >= longResult { return cutAtPauses(p.text) }
            let text = Words.tidy(String(p.text.characters)).trimmingCharacters(in: .whitespacesAndNewlines)
            return text.isEmpty ? [] : [TimedUtterance(text: text, start: p.start, end: p.end)]
        })
    }

    /// The same, word by word, for finding places in the audio. `progress` goes from 0 to 1.
    nonisolated static func transcribeWords(_ url: URL, language: SessionLanguage = .english,
                                            progress: @escaping @Sendable (Double) -> Void = { _ in }) async throws -> [TimedWord] {
        try await phrases(in: url, language: language, progress: progress).flatMap { words(of: $0.text, from: $0.start, to: $0.end) }
    }

    /// The words of a finalized phrase with their times. A stretch of text that has one time for several words shares it
    /// out by their length; one without a time takes what is left between its neighbours. `apart`: words of writing that
    /// takes no spaces are told apart by their times too, instead of a whole Chinese sentence being one word.
    nonisolated static func words(of text: AttributedString, from: Double, to: Double, apart: Bool = false) -> [TimedWord] {
        var out: [TimedWord] = []
        var at = from, joined = false   // `joined`: the text so far ends in the middle of a word
        for run in text.runs {
            let part = String(text[run.range].characters)
            let range = run.audioTimeRange.flatMap { $0.start.isNumeric && $0.end.isNumeric ? $0 : nil }
            let start = max(at, range?.start.seconds ?? at), end = max(start, range?.end.seconds ?? start)
            let pieces = part.split(whereSeparator: \.isWhitespace)
            let letters = Double(max(1, pieces.reduce(0) { $0 + $1.count }))
            var t = start
            for (i, piece) in pieces.enumerated() {
                let until = t + (end - start) * Double(piece.count) / letters
                if apart {
                    // A mark goes with the word before it, and the time it took was a pause, so the word doesn't get longer.
                    // At the very start it belongs to a sentence that has gone.
                    let spoken = piece.contains { $0.isLetter || $0.isNumber }
                    if !spoken, !out.isEmpty { out[out.count - 1].text += piece }
                    if !spoken { t = until; continue }
                    if let before = out.last?.text.last, let first = piece.first, before.joinsUnspaced || first.isUnspaced { joined = false }
                }
                if i == 0, joined, part.first?.isWhitespace == false, !out.isEmpty {
                    out[out.count - 1].text += piece
                    out[out.count - 1].end = max(out[out.count - 1].end, until)
                    if let c = run.transcriptionConfidence { out[out.count - 1].confidence = min(out[out.count - 1].confidence ?? 1, c) }
                } else {
                    out.append(TimedWord(text: String(piece), start: t, end: until, confidence: run.transcriptionConfidence))
                }
                t = until
            }
            if let last = part.last { joined = !last.isWhitespace && !out.isEmpty }
            at = end
        }
        if let last = out.last, last.end > to { out[out.count - 1].end = max(last.start, to) }
        return out
    }

    /// The finalized phrases of a recording as the recognizer gives them. `onPhrase` gets each one as it is ready.
    /// `hold`: awaited before each stretch of audio, so the recognizer can be paused.
    nonisolated static func phrases(in url: URL, language: SessionLanguage, hold: (@Sendable () async throws -> Void)? = nil,
                                    progress: @escaping @Sendable (Double) -> Void = { _ in },
                                    onPhrase: @escaping @Sendable (AttributedString, Double, Double) -> Void = { _, _, _ in }) async throws
        -> [(text: AttributedString, start: Double, end: Double)] {
        let module = try await makeModule(live: false, language: language)
        let file = try AVAudioFile(forReading: url)
        guard file.length > 0 else { return [] }   // the analyzer waits for ever for a file without sound
        let length = max(1, Double(file.length) / file.processingFormat.sampleRate)
        let analyzer = SpeechAnalyzer(modules: [module])
        try? await analyzer.setContext(context(language))
        let collector = Task { () -> [(text: AttributedString, start: Double, end: Double)] in
            var out: [(text: AttributedString, start: Double, end: Double)] = []
            for try await r in module.results where r.isFinal {
                out.append((r.text, r.range.start.seconds, r.range.end.seconds))
                onPhrase(r.text, r.range.start.seconds, r.range.end.seconds)
                progress(min(1, r.range.end.seconds / length))
            }
            return out
        }
        return try await withTaskCancellationHandler {
            let last = if let hold { try await analyzer.analyzeSequence(try await Stretches.of(file, for: module, hold: hold)) }
                       else { try await analyzer.analyzeSequence(from: file) }
            if let last {
                try await analyzer.finalizeAndFinish(through: last)
            } else {
                await analyzer.cancelAndFinishNow()
            }
            return try await collector.value
        } onCancel: {
            // Whoever asked has gone (the Export Episode sheet was closed mid-search): don't listen to the rest.
            Task { await analyzer.cancelAndFinishNow() }
        }
    }

    /// A recording in stretches of a few seconds, each read only when the recognizer asks for it.
    private final class Stretches: @unchecked Sendable {   // asked for one at a time
        private let file: AVAudioFile, converter: AVAudioConverter, format: AVAudioFormat
        private var ended = false
        private init(_ file: AVAudioFile, _ converter: AVAudioConverter, _ format: AVAudioFormat) { (self.file, self.converter, self.format) = (file, converter, format) }

        nonisolated static func of(_ file: AVAudioFile, for module: SpeechTranscriber, hold: @escaping @Sendable () async throws -> Void) async throws
            -> AsyncThrowingStream<AnalyzerInput, Error> {
            let natural = file.processingFormat
            guard let format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [module], considering: natural),
                  let converter = AVAudioConverter(from: natural, to: format) else {
                throw LLMError(kind: .api, message: "Speech recognition can't read this kind of audio.")
            }
            let all = Stretches(file, converter, format)
            return AsyncThrowingStream { try await hold(); return try all.next() }
        }

        private func next() throws -> AnalyzerInput? {
            guard !ended, let out = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(format.sampleRate * 4)) else { return nil }
            var problem: Error?, failed: NSError?
            converter.convert(to: out, error: &failed) { [file] want, status in
                let frames = min(max(want, 4096), AVAudioFrameCount(file.processingFormat.sampleRate))
                guard file.framePosition < file.length, let b = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: frames) else { status.pointee = .endOfStream; return nil }
                do { try file.read(into: b, frameCount: frames) } catch { problem = error }
                guard problem == nil, b.frameLength > 0 else { status.pointee = .endOfStream; return nil }
                status.pointee = .haveData
                return b
            }
            if let error = problem ?? failed { throw error }
            if out.frameLength < out.frameCapacity { ended = true }
            return out.frameLength > 0 ? AnalyzerInput(buffer: out) : nil
        }
    }

    /// The analyzer finalizes roughly sentence by sentence. Join sentences spoken without a real
    /// pause into one utterance, the same way the live mic commits on a pause.
    nonisolated static func merge(_ parts: [TimedUtterance], pause: Double = 0.6, maxWords: Int = 45) -> [TimedUtterance] {
        var out: [TimedUtterance] = []
        for p in parts {
            if var last = out.last, last.speaker == p.speaker, p.start - last.end < pause, last.text.wordCount + p.text.wordCount <= maxWords {
                last.text = Words.join(last.text, p.text)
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
        let generation = replayGeneration
        state = .replaying
        partial = "Transcribing \(url.lastPathComponent)…"
        let utterances: [TimedUtterance]
        do { utterances = try await Self.transcribeFile(url, language: language) } catch {
            guard generation == replayGeneration else { return }   // stopped meanwhile
            partial = ""
            state = .error("Couldn't transcribe the recording: \(error.localizedDescription)")
            return
        }
        guard generation == replayGeneration else { return }   // stopped while transcribing: don't play it
        partial = ""
        replayTask = Task { @MainActor [weak self] in
            let started = Date()
            for u in utterances {
                let due = started.addingTimeInterval(u.end / max(speed, 0.1))
                let wait = due.timeIntervalSinceNow
                if wait > 0 { try? await Task.sleep(nanoseconds: UInt64(wait * 1_000_000_000)) }
                guard let self, !Task.isCancelled else { return }
                self.lastHeardAt = Date()
                self.onUtterance?(u.text, .replay, nil, nil)
            }
            if !Task.isCancelled, let self, self.state == .replaying { self.state = .off }
        }
    }
}

extension Transcriber {
    /// Playback of a saved run (demo recordings): the toolbar shows "listening" and a level that moves
    /// with each line, while no audio is captured.
    func playbackState(_ on: Bool) {
        state = on ? .listening : .off
        if !on { level = 0 }
    }

    func playbackHeard() {
        lastHeardAt = Date()
        level = Float.random(in: 0.25...0.6)
    }
}
