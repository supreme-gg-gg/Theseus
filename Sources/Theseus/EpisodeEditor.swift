import AVFoundation
import Foundation

/// The session an episode is exported from.
struct EpisodeTarget: Identifiable, Equatable {
    var dir: URL
    var title: String
    var id: String { dir.path }
}

/// What the Export Episode sheet works on: the joined takes, the trimmed ends, and playing or saving the result.
@MainActor
final class EpisodeEditor: ObservableObject {
    enum Phase: Equatable {
        case preparing(Double), ready, saving(Double), saved(URL)
        /// The recording can't be opened at all.
        case unusable(String)
    }

    @Published private(set) var phase: Phase = .preparing(0)
    @Published private(set) var source: EpisodeSource?
    /// The waveform: the average level in each of many equal stretches, 0...1.
    @Published private(set) var bars: [Float] = []
    /// The trimmed ends and where playing starts, in seconds.
    @Published private(set) var start = 0.0
    @Published private(set) var end = 0.0
    @Published private(set) var position = 0.0
    @Published var evenLoudness = true { didSet { if evenLoudness != oldValue { changed() } } }
    /// Saving failed: shown in the sheet, which stays open.
    @Published private(set) var problem: String?

    let target: EpisodeTarget
    let player: EpisodePlayer
    static let shortest = 1.0
    private var work: Task<Void, Never>?
    private var cut: EpisodeSource.Cut?

    init(_ target: EpisodeTarget) {
        self.target = target
        player = EpisodePlayer()
        player.onPosition = { [weak self] in self?.position = $0 }
    }

    func load() async {
        guard source == nil else { return }
        do {
            let s = try await EpisodeSource.load(session: target.dir) { [weak self] done in
                Task { @MainActor [weak self] in
                    if case .preparing(let before) = self?.phase, done - before >= 0.01 { self?.phase = .preparing(done) }
                }
            }
            bars = Self.bars(s.levels.peak, count: 150)
            end = s.seconds
            source = s
            if !s.unreadable.isEmpty { problem = "Left out because it can’t be read: \(s.unreadable.joined(separator: ", "))" }
            phase = .ready
        } catch is CancellationError {
        } catch { phase = .unusable(error.localizedDescription) }
    }

    var length: Double { source?.seconds ?? 0 }
    var canEdit: Bool { switch phase { case .ready, .saved: return true; default: return false } }

    // MARK: Trim

    func setStart(_ s: Double) {
        guard canEdit else { return }
        start = max(0, min(s, end - Self.shortest))
        changed()
        position = start   // so Play lets you hear the new beginning
    }

    func setEnd(_ s: Double) {
        guard canEdit else { return }
        end = min(length, max(s, start + Self.shortest))
        changed()
        position = max(start, end - 3)   // and the new ending
    }

    func seek(_ s: Double) {
        let playing = player.isPlaying
        player.stop()
        position = max(start, min(s, end))
        if playing { play() }
    }

    private func changed() {
        player.stop()
        cut = nil
        problem = nil
        if case .saved = phase { phase = .ready }
    }

    /// The stretch to play or save. Working out an hour's gain curve takes a moment, so it happens off the main thread.
    private func currentCut() async -> EpisodeSource.Cut? {
        if let cut { return cut }
        guard let source else { return nil }
        let (a, b, even) = (start, end, evenLoudness)
        let made = await Task.detached(priority: .userInitiated) { source.cut(from: a, to: b, evenLoudness: even) }.value
        guard a == start, b == end, even == evenLoudness else { return nil }   // changed meanwhile
        cut = made
        return made
    }

    // MARK: Play

    func togglePlay() { if player.isPlaying { player.stop() } else { play() } }

    private func play() {
        work?.cancel()
        work = Task {
            guard let source, let cut = await currentCut(), !Task.isCancelled else { return }
            if position >= end - 0.05 || position < start { position = start }
            do { try player.play(source, cut, from: position) } catch { problem = "Couldn’t play: \(error.localizedDescription)" }
        }
    }

    // MARK: Save

    func save(to url: URL) {
        guard let source, canEdit else { return }
        player.stop()
        problem = nil
        phase = .saving(0)
        work?.cancel()
        let progress: @Sendable (Double) -> Void = { [weak self] done in
            Task { @MainActor [weak self] in
                if case .saving(let before) = self?.phase, done - before >= 0.01 { self?.phase = .saving(done) }
            }
        }
        work = Task {
            do {
                guard let cut = await currentCut() else { phase = .ready; return }
                try await source.export(cut, to: url, progress: progress)
                phase = .saved(url)
            } catch is CancellationError { phase = .ready }
            catch {
                problem = "Couldn’t save the episode: \(error.localizedDescription)"
                phase = .ready
            }
        }
    }

    func close() {
        work?.cancel()
        player.stop()
    }

    nonisolated static func bars(_ peaks: [Float], count: Int) -> [Float] {
        guard !peaks.isEmpty, count > 0 else { return [] }
        // The average, not the highest: in a long episode every stretch has a high peak, and pauses would not show.
        let levels: [Float] = (0..<count).map { i in
            let a = i * peaks.count / count, b = min(max(a + 1, (i + 1) * peaks.count / count), peaks.count)
            return peaks[a..<b].reduce(0, +) / Float(b - a)
        }
        let top = max(levels.max() ?? 0, 0.0001)
        return levels.map { sqrt($0 / top) }   // the square root keeps ordinary talk visible beside one loud laugh
    }

    /// 1:02:03.5, or 2:03.5 under an hour.
    nonisolated static func time(_ seconds: Double, tenths: Bool = true) -> String {
        let t = Int((seconds * 10).rounded(tenths ? .toNearestOrAwayFromZero : .down))
        let s = t / 10
        let clock = s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, s % 3600 / 60, s % 60) : String(format: "%d:%02d", s / 60, s % 60)
        return tenths ? clock + ".\(t % 10)" : clock
    }
}

/// Plays a cut exactly as it will be saved, half a second at a time.
@MainActor
final class EpisodePlayer: ObservableObject {
    @Published private(set) var isPlaying = false
    /// Where playing has got to, in seconds of the whole recording.
    var onPosition: ((Double) -> Void)?

    let engine = AVAudioEngine()
    private var node: AVAudioPlayerNode?
    private var timer: Timer?
    private var observer: NSObjectProtocol?
    private var generation = 0
    private var next = 0
    private var first = 0
    private static let chunk = 24_000, ahead = 4

    func play(_ source: EpisodeSource, _ cut: EpisodeSource.Cut, from seconds: Double) throws {
        stop()
        let node = AVAudioPlayerNode()
        engine.attach(node)
        self.node = node
        try engine.connectNode(node, to: engine.mainMixerNode, format: EpisodeSource.format)
        first = max(cut.frames.lowerBound, Int(seconds * EpisodeLevels.sampleRate))
        next = first
        let mine = generation
        for _ in 0..<Self.ahead { schedule(source, cut, mine) }
        do {
            try engine.start()
            try node.playAudio()
        } catch { stop(); throw error }
        isPlaying = true
        // Headphones unplugged: stop, rather than carry on out loud.
        observer = NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine, queue: nil) { [weak self] _ in
            Task { @MainActor [weak self] in if self?.engine.isRunning == false { self?.stop() } }
        }
        timer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.report(until: cut.frames.upperBound) }
        }
    }

    private func schedule(_ source: EpisodeSource, _ cut: EpisodeSource.Cut, _ mine: Int) {
        guard mine == generation, let node, let b = try? source.read(cut, at: next, count: Self.chunk) else { return }
        next += Int(b.frameLength)
        node.scheduleBuffer(b, completionCallbackType: .dataConsumed) { [weak self] _ in
            Task { @MainActor [weak self] in self?.schedule(source, cut, mine) }
        }
    }

    private func report(until last: Int) {
        guard let node, let t = node.lastRenderTime, t.isSampleTimeValid, let p = node.playerTime(forNodeTime: t) else { return }
        let at = first + Int(Double(p.sampleTime) / p.sampleRate * EpisodeLevels.sampleRate)
        onPosition?(Double(max(first, min(at, last))) / EpisodeLevels.sampleRate)
        if at >= last { stop() }
    }

    func stop() {
        generation += 1
        timer?.invalidate()
        timer = nil
        if let observer { NotificationCenter.default.removeObserver(observer) }
        observer = nil
        if let node {
            node.stop()
            engine.stop()
            engine.detach(node)
        }
        node = nil
        if isPlaying { isPlaying = false }
    }
}
