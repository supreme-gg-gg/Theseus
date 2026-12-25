import CoreML
import Foundation
import FluidAudio

/// Tells speakers apart on one shared microphone, on device, with FluidAudio's streaming
/// Sortformer model (up to 4 speakers). The mic tap feeds it audio; finished transcript lines ask
/// it who spoke most during their time span. Labels are "Speaker 1", "Speaker 2", … and the user can
/// rename them in the transcript.
///
/// One tracker lasts a whole session, across pauses, so labels stay with their voices. Its clock is the
/// seconds of audio it has received; the speech analyzer's clock restarts at 0 on each start, so
/// `beginSegment()` records where each listening run began and `speaker(from:to:)` adds it.
final class SpeakerTracker: @unchecked Sendable {
    private struct Span { var start: Double; var end: Double; var speaker: Int }

    private let lock = NSLock()
    private let drainLock = NSLock()   // one drain at a time, so audio reaches the model in order
    private var pending: [Float] = []
    private var pendingRate: Double = 0
    private var received: Double = 0          // seconds of audio seen by the tap
    private var offset: Double?               // audio time where the model started receiving audio
    private var segmentBase: Double = 0       // audio time where the current listening run began
    private var finalized: [Span] = []
    private var tentative: [Span] = []
    private var diarizer: SortformerDiarizer?
    private var loop: Task<Void, Never>?       // feeds the model every 400 ms while listening
    private var listening = false
    private(set) var failure: String?

    /// Loads the model (downloaded from Hugging Face on first use, then cached). The background loop that
    /// feeds it runs only while listening.
    func prepare() async {
        do {
            // Neural Engine only: with Core ML's default the app holds a GPU copy of the model as well (about 110 MB more).
            let models = try await SortformerModels.loadFromHuggingFace(config: .default, computeUnits: .cpuAndNeuralEngine)
            let d = SortformerDiarizer()
            d.initialize(models: models)
            lock.withLock { diarizer = d }
            startLoop()
        } catch {
            lock.withLock { failure = error.localizedDescription }
        }
    }

    deinit { loop?.cancel() }

    /// Starts the feed loop if we are listening, the model is loaded and it isn't already running.
    private func startLoop() {
        lock.withLock {
            guard listening, diarizer != nil, loop == nil else { return }
            loop = Task.detached(priority: .utility) { [weak self] in
                while !Task.isCancelled {
                    self?.drain()
                    try? await Task.sleep(nanoseconds: 400_000_000)
                }
            }
        }
    }

    /// Called from the real-time audio thread: only buffers.
    func add(_ samples: [Float], sampleRate: Double) {
        lock.withLock {
            received += Double(samples.count) / sampleRate
            guard diarizer != nil else { return }        // model not ready yet: skip, keep the clock
            if offset == nil { offset = received - Double(samples.count) / sampleRate }
            pending.append(contentsOf: samples)
            pendingRate = sampleRate
            if pending.count > Int(sampleRate * 30) { pending.removeFirst(pending.count - Int(sampleRate * 30)) }
        }
    }

    /// A new listening run starts (the speech analyzer's times start again at 0).
    func beginSegment() {
        lock.withLock { segmentBase = received; listening = true }
        startLoop()
    }

    /// Listening stopped (a pause, or End). The model and what it knows of each voice are kept; the feed loop
    /// stops until the next `beginSegment()`, after the audio still waiting has gone to the model.
    func endSegment() {
        let running: Task<Void, Never>? = lock.withLock {
            listening = false
            defer { loop = nil }
            return loop
        }
        running?.cancel()
        Task.detached(priority: .utility) { [weak self] in self?.drain() }
    }

    func drain() {
        drainLock.lock(); defer { drainLock.unlock() }
        let (chunk, rate, d, base): ([Float], Double, SortformerDiarizer?, Double) = lock.withLock {
            defer { pending.removeAll(keepingCapacity: true) }
            return (pending, pendingRate, diarizer, offset ?? 0)
        }
        guard let d, !chunk.isEmpty, rate > 0 else { return }
        do {
            try d.addAudio(chunk, sourceSampleRate: rate)
            guard let update = try d.process() else { return }
            let fin = update.finalizedSegments.map { Span(start: base + Double($0.startTime), end: base + Double($0.endTime), speaker: $0.speakerIndex) }
            let ten = update.tentativeSegments.map { Span(start: base + Double($0.startTime), end: base + Double($0.endTime), speaker: $0.speakerIndex) }
            lock.withLock {
                finalized.append(contentsOf: fin)
                if finalized.count > 4000 { finalized.removeFirst(finalized.count - 4000) }
                tentative = ten
            }
        } catch {
            lock.withLock { failure = error.localizedDescription }
        }
    }

    /// The speaker who talked most between `from` and `to` (seconds into the current listening run), as
    /// "Speaker n", or nil when the model isn't ready or nobody clearly holds that span. Uses what the
    /// background loop has processed (no model inference here: this runs on the main thread).
    func speaker(from: Double, to: Double) -> String? {
        let (spans, base): ([Span], Double) = lock.withLock { (finalized + tentative, segmentBase) }
        let a = base + from - 0.3, b = base + max(to, from + 0.5) + 0.3
        var talk: [Int: Double] = [:]
        for s in spans where s.end > a && s.start < b {
            talk[s.speaker, default: 0] += min(s.end, b) - max(s.start, a)
        }
        guard let best = talk.max(by: { $0.value < $1.value }), best.value >= 0.25 * (b - a) else { return nil }
        return "Speaker \(best.key + 1)"
    }
}
