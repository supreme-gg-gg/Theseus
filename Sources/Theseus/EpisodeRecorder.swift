import AVFoundation
import Foundation

/// Podcast mode's switch (Settings → Podcast). Off unless someone turns it on: until then nothing about recording shows.
enum PodcastMode {
    static let key = "podcastMode"
    static var isOn: Bool { UserDefaults.standard.bool(forKey: key) }
}

/// Saves the microphone to the open session's `audio` folder while podcast mode is on.
///
/// It reads the microphone itself (`MicrophoneTap`) and shares nothing with `Transcriber`, so the recording starts before the speech
/// model has loaded and goes on if speech recognition or Claude fails. What it writes is never changed afterwards:
/// levelling and trimming happen on a copy (`EpisodeSource`).
@MainActor
final class EpisodeRecorder: ObservableObject {
    enum State: Equatable {
        case off, starting, recording
        /// Audio is being saved, but the microphone sends nothing but silence (muted, or the wrong input).
        case silent
        /// Audio is not being saved. It keeps trying, so this clears by itself if the microphone comes back.
        case failed(String)
    }

    @Published private(set) var state: State = .off
    /// Length of everything recorded in this session, earlier takes included.
    @Published private(set) var seconds: Double = 0
    var isOn: Bool { state != .off }

    /// Recording needs at least this much free space to start: about two hours of one microphone.
    nonisolated static let minimumFreeBytes: Int64 = 1_000_000_000
    private static let stalledAfter: TimeInterval = 3
    private static let silentAfter: TimeInterval = 10

    private var session: URL?
    /// The input picked in Settings when recording started; nil for the Mac's default.
    private var chosenInput: String?
    private var tap: MicrophoneTap?
    private var writer: TakeWriter?
    private var feed: Task<Void, Never>?
    private var restart: Task<Void, Never>?
    private var timer: Timer?
    private var activity: NSObjectProtocol?
    /// Seconds in the takes before the current one.
    private var before: Double = 0
    private var takeStarted = Date()
    private var generation = 0
    /// How far `--input-file` (tests) had got when the last take ended.
    private var feedPosition: AVAudioFramePosition = 0

    /// Starts a new take in the session's folder. Returns what is wrong when it can't, with nothing left running.
    func start(in session: URL) async -> String? {
        guard state == .off else { return nil }
        state = .starting
        generation += 1
        let mine = generation
        if Transcriber.fileInput == nil, let problem = await Transcriber.requestMicPermission() {
            if mine == generation { state = .off }
            return problem
        }
        guard mine == generation else { return nil }   // stopped while macOS asked
        self.session = session
        chosenInput = Transcriber.inputDeviceName
        before = EpisodeAudio.takes(in: session).reduce(0) { $0 + TakeWriter.length(of: $1) }
        seconds = before
        do {
            if let free = Self.freeBytes(at: session), free < Self.minimumFreeBytes {
                throw Problem(text: "This Mac is almost out of storage. Free up at least 1 GB.")
            }
            try beginTake(isResuming: false)
        } catch {
            NSLog("[Theseus] Recording didn't start: %@", "\(error)")
            endTake()
            state = .off
            return error.localizedDescription
        }
        state = .recording
        // The Mac doesn't go to sleep in the middle of an episode.
        activity = ProcessInfo.processInfo.beginActivity(options: [.userInitiated, .idleSystemSleepDisabled], reason: "Recording a podcast")
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.check() }
        }
        return nil
    }

    /// Finishes the take. Everything heard so far is on disk when this returns.
    func stop() {
        generation += 1
        restart?.cancel()
        restart = nil
        timer?.invalidate()
        timer = nil
        endTake()
        seconds = before
        if let activity { ProcessInfo.processInfo.endActivity(activity) }
        activity = nil
        state = .off
    }

    // MARK: Takes

    struct Problem: LocalizedError {
        var text: String
        var errorDescription: String? { text }
    }

    private func beginTake(isResuming: Bool) throws {
        guard let session else { return }
        takeStarted = Date()
        let url = EpisodeAudio.nextTake(in: session)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        if let input = Transcriber.fileInput {   // tests: a file in place of the microphone
            let file = try AVAudioFile(forReading: input.url)
            file.framePosition = min(feedPosition, file.length)
            let writer = try TakeWriter(url: url, sampleRate: file.processingFormat.sampleRate, channels: file.processingFormat.channelCount)
            self.writer = writer
            feed = Transcriber.feed(file, speed: input.speed) { buffer, _ in writer.append(buffer) }
            return
        }
        guard let device = microphone(orDefault: isResuming) else {
            throw Problem(text: chosenInput.map { "The microphone “\($0)” isn’t connected." } ?? "No microphone was found.")
        }
        guard let format = MicrophoneTap.format(of: device) else { throw Problem(text: "No microphone was found.") }
        let writer = try TakeWriter(url: url, sampleRate: format.rate, channels: AVAudioChannelCount(format.channels))
        self.writer = writer
        tap = try MicrophoneTap(device: device, receive: { writer.append($0) }, changed: { [weak self] in self?.inputChanged() })
    }

    /// The input chosen in Settings, or the Mac's default. If the chosen one is unplugged in the middle of a recording,
    /// the default takes over until it is back: a worse microphone is better than a gap.
    private func microphone(orDefault: Bool) -> AudioDeviceID? {
        guard let name = chosenInput else { return MicrophoneTap.defaultInput }
        return Transcriber.audioDevice(named: name) ?? (orDefault ? MicrophoneTap.defaultInput : nil)
    }

    private func endTake() {
        feed?.cancel()
        feed = nil
        tap?.stop()
        tap = nil
        if let writer {
            let end = writer.finish()
            before += end.seconds
            feedPosition += end.frames
        }
        writer = nil
    }

    /// The take's microphone is still the one to use, unchanged.
    private var tapIsCurrent: Bool { tap.map { $0.isCurrent && $0.device == microphone(orDefault: true) } ?? false }

    /// A microphone was plugged in or removed, or changed its format: go on in a new take if that affects this one.
    private func inputChanged() {
        guard isOn, !tapIsCurrent else { return }
        tap?.stop()   // at once: what it sends now may no longer fit the take's format
        tap = nil
        restart?.cancel()
        restart = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(300))   // one restart for a burst of changes
            guard let self, !Task.isCancelled, self.isOn, !self.tapIsCurrent else { return }
            self.newTake()
        }
    }

    private func newTake() {
        NSLog("[Theseus] Recording goes on in a new take")
        endTake()
        do { try beginTake(isResuming: true) } catch {
            endTake()
            state = .failed(error.localizedDescription)
        }
    }

    /// Once a second: is audio still reaching the file?
    private func check() {
        guard isOn else { return }
        let now = Date()
        let s = writer?.status
        seconds = before + (s?.seconds ?? 0)
        if let error = s?.error {
            state = .failed(error)
            newTake()
        } else if s == nil || now.timeIntervalSince(max(s?.lastWrite ?? .distantPast, takeStarted)) > Self.stalledAfter {
            // `--input-file` ends: that isn't a fault.
            if Transcriber.fileInput != nil, s != nil { return }
            if case .failed = state {} else { state = .failed("The microphone stopped sending audio") }
            if now.timeIntervalSince(takeStarted) > Self.stalledAfter { newTake() }
        } else if tap != nil, !tapIsCurrent {
            inputChanged()   // such as the chosen microphone being plugged in again
        } else if let s, s.frames > 0 {
            let next: State = now.timeIntervalSince(max(s.lastSound, takeStarted)) > Self.silentAfter ? .silent : .recording
            if state != next { state = next }
        }
    }

    nonisolated static func freeBytes(at url: URL) -> Int64? {
        // The first also counts what macOS would clear to make room, but is 0 on some external disks.
        let v = try? url.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey, .volumeAvailableCapacityKey])
        return v.map { max($0.volumeAvailableCapacityForImportantUsage ?? 0, Int64($0.volumeAvailableCapacity ?? 0)) }
    }
}

/// Writes one take: 24-bit PCM in a CAF file, every channel as the microphone gave it. CAF stays readable up to the
/// last write if the app is killed, where WAV and M4A need a proper ending.
final class TakeWriter: @unchecked Sendable {
    struct Status {
        var frames: AVAudioFramePosition = 0
        var seconds: Double = 0
        var lastWrite = Date.distantPast
        var lastSound = Date.distantPast
        var error: String?
    }

    let url: URL
    private let queue = DispatchQueue(label: "app.theseus.take", qos: .userInitiated)
    private let lock = NSLock()
    private var file: AVAudioFile?   // only touched on `queue`
    private let format: AVAudioFormat
    private var current = Status()

    var status: Status { lock.withLock { current } }

    init(url: URL, sampleRate: Double, channels: AVAudioChannelCount) throws {
        self.url = url
        // More than two channels need a layout; "discrete" is one microphone per channel.
        let plain = channels <= 2 ? AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: channels)
            : AVAudioChannelLayout(layoutTag: kAudioChannelLayoutTag_DiscreteInOrder | channels)
                .map { AVAudioFormat(standardFormatWithSampleRate: sampleRate, channelLayout: $0) }
        guard let plain else { throw EpisodeRecorder.Problem(text: "This microphone’s audio format isn’t supported.") }
        var settings = plain.settings
        settings[AVFormatIDKey] = kAudioFormatLinearPCM
        settings[AVLinearPCMBitDepthKey] = 24
        settings[AVLinearPCMIsFloatKey] = false
        settings[AVLinearPCMIsNonInterleaved] = false
        let file: AVAudioFile
        do {
            file = try AVAudioFile(forWriting: url, settings: settings, commonFormat: .pcmFormatFloat32, interleaved: false)
        } catch {
            NSLog("[Theseus] Couldn't write %@: %@", url.lastPathComponent, "\(error)")
            try? FileManager.default.removeItem(at: url)   // a full disk can leave an empty file behind
            throw EpisodeRecorder.Problem(text: Self.whyNotSaved(url))
        }
        self.file = file
        self.format = file.processingFormat
    }

    func append(_ buffer: AVAudioPCMBuffer) { append(buffer.audioBufferList) }

    /// Called on an audio thread: copies the samples (32-bit floats, one or more channels per buffer in the list) and
    /// writes them on the take's own queue.
    func append(_ list: UnsafePointer<AudioBufferList>) {
        let buffers = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: list))
        guard let first = buffers.first, first.mNumberChannels > 0 else { return }
        let n = Int(first.mDataByteSize) / 4 / Int(first.mNumberChannels)
        guard n > 0, let copy = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(n)), let to = copy.floatChannelData else { return }
        copy.frameLength = AVAudioFrameCount(n)
        var peak: Float = 0
        var channel = 0
        for b in buffers {
            let width = Int(b.mNumberChannels)
            guard let from = b.mData?.assumingMemoryBound(to: Float.self), Int(b.mDataByteSize) >= n * width * 4 else { continue }
            for c in 0..<width where channel + c < Int(format.channelCount) {
                for i in 0..<n {
                    let v = from[i * width + c]
                    to[channel + c][i] = v
                    peak = max(peak, abs(v))
                }
            }
            channel += width
        }
        let heard = peak > 0.00001   // -100 dB: any working microphone's own noise is above it
        nonisolated(unsafe) let ready = copy
        queue.async { [self] in
            guard let file else { return }
            do {
                try file.write(from: ready)
                lock.withLock {
                    current.frames += AVAudioFramePosition(n)
                    current.seconds = Double(current.frames) / format.sampleRate
                    current.lastWrite = Date()
                    if heard { current.lastSound = current.lastWrite }
                }
            } catch {
                NSLog("[Theseus] Couldn't write %@: %@", url.lastPathComponent, "\(error)")
                let why = Self.whyNotSaved(url)
                lock.withLock { current.error = why }
                self.file = nil
            }
        }
    }

    /// Waits for what is queued, closes the file, and removes it if nothing was recorded.
    func finish() -> Status {
        queue.sync { file?.close(); file = nil }
        let end = status
        if end.frames == 0 { try? FileManager.default.removeItem(at: url) }
        return end
    }

    private static func whyNotSaved(_ url: URL) -> String {
        (EpisodeRecorder.freeBytes(at: url.deletingLastPathComponent()) ?? .max) < 50_000_000
            ? "This Mac is out of storage" : "The audio couldn’t be saved"
    }

    static func length(of url: URL) -> Double {
        guard let f = try? AVAudioFile(forReading: url) else { return 0 }
        return Double(f.length) / f.processingFormat.sampleRate
    }
}
