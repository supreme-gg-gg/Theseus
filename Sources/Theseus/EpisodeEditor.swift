import AVFoundation
import Foundation

/// The session an episode is exported from.
struct EpisodeTarget: Identifiable, Equatable {
    var dir: URL
    var title: String
    var id: String { dir.path }
}

/// What the Export Episode sheet works on: the joined takes, the trimmed ends, the suggested cuts, and playing or
/// saving the result.
@MainActor
final class EpisodeEditor: ObservableObject {
    enum Phase: Equatable {
        case preparing(Double), ready, saving(Double), saved(URL)
        /// The recording can't be opened at all.
        case unusable(String)
    }

    /// Where Suggest Edits has got to. Nothing is transcribed or sent until it is asked for.
    enum Finding: Equatable {
        case notAsked
        /// Transcribing on this Mac, 0...1.
        case listening(Double)
        case asking
        /// Done; `suggestions` may be empty.
        case found
        case needsKey
        case failed(String)

        var isBusy: Bool { switch self { case .listening, .asking: return true; default: return false } }
    }

    @Published private(set) var phase: Phase = .preparing(0)
    @Published private(set) var source: EpisodeSource?
    /// The waveform as the episode will sound: the level in each of many equal stretches, 0...1 on a scale that
    /// doesn't change, so evening out the loudness shows.
    @Published private(set) var bars: [Float] = []
    /// The trimmed ends and where playing starts, in seconds.
    @Published private(set) var start = 0.0
    @Published private(set) var end = 0.0
    @Published private(set) var position = 0.0
    @Published var evenLoudness = true { didSet { if evenLoudness != oldValue { changed() } } }
    /// Saving failed: shown in the sheet, which stays open.
    @Published private(set) var problem: String?

    @Published private(set) var finding: Finding = .notAsked
    @Published private(set) var suggestions: [EditSuggestion] = []
    /// The suggestions that Cut was pressed on. Only these are left out of the episode.
    @Published private(set) var accepted: Set<String> = []
    /// What is playing, or about to once its sound is ready: the episode, or a few seconds around one suggestion.
    /// Set the moment a play button is pressed, so the button answers at once.
    enum Playing: Equatable { case episode, join(String) }
    @Published private(set) var playing: Playing?
    /// The suggestion being played to hear its join.
    var previewing: String? { if case .join(let id) = playing { return id } else { return nil } }

    let target: EpisodeTarget
    let player: EpisodePlayer
    static let shortest = 1.0
    nonisolated static let barCount = 150
    /// How much is played on each side of a cut to judge it.
    static let previewSeconds = 3.0
    /// Saving.
    private var work: Task<Void, Never>?
    /// A press on a play button, until its sound starts.
    private var starting: Task<Void, Never>?
    private var finder: Task<Void, Never>?
    private var redraw: Task<Void, Never>?
    private var cut: EpisodeSource.Cut?
    /// Where the playhead was when a join began to play. It goes back there after: hearing a join is a look aside,
    /// and Play carries on from where it was.
    private var playheadBeforeJoin: Double?
    /// `cut` being worked out, and the state it is for.
    private var making: (revision: Int, task: Task<EpisodeSource.Cut?, Never>)?
    /// The waveform being drawn from `cut`.
    private var drawing: Task<Void, Never>?
    /// Goes up with every change to what is kept, so work on an older state is thrown away.
    private var revision = 0

    init(_ target: EpisodeTarget) {
        self.target = target
        player = EpisodePlayer()
        player.onPosition = { [weak self] in self?.position = $0 }
        player.onStop = { [weak self] in self?.stopped() }
    }

    func load() async {
        guard source == nil else { return }
        do {
            let s = try await EpisodeSource.load(session: target.dir) { [weak self] done in
                Task { @MainActor [weak self] in
                    if case .preparing(let before) = self?.phase, done - before >= 0.01 { self?.phase = .preparing(done) }
                }
            }
            end = s.seconds
            source = s
            if let saved = SavedEdits.load(in: target.dir) {
                suggestions = saved.suggestions
                accepted = Set(saved.accepted).intersection(saved.suggestions.map(\.id))
                finding = .found
            }
            _ = await currentCut()
            await drawing?.value   // the sheet opens with its waveform drawn
            if !s.unreadable.isEmpty { problem = "Left out because it can’t be read: \(s.unreadable.joined(separator: ", "))" }
            phase = .ready
        } catch is CancellationError {
        } catch { phase = .unusable(error.localizedDescription) }
    }

    var length: Double { source?.seconds ?? 0 }
    var canEdit: Bool { switch phase { case .ready, .saved: return true; default: return false } }

    /// The accepted cuts, as stretches of the recording.
    var removed: [ClosedRange<Double>] { suggestions.filter { accepted.contains($0.id) }.map { $0.start...$0.end } }

    /// How long the saved episode will be: between the trimmed ends, less the accepted cuts.
    var episodeLength: Double {
        removed.reduce(end - start) { $0 - max(0, min($1.upperBound, end) - max($1.lowerBound, start)) }
    }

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
        let wasPlaying = playing == .episode
        halt()
        position = max(start, min(s, end))
        if wasPlaying { play() }
    }

    private func changed() {
        halt()
        cut = nil
        revision += 1
        making?.task.cancel()   // nobody wants the cut for the state before
        making = nil
        problem = nil
        if case .saved = phase { phase = .ready }
        // The waveform follows, once a drag has stopped changing it many times a second.
        redraw?.cancel()
        redraw = Task {
            try? await Task.sleep(for: .milliseconds(150))
            if !Task.isCancelled { _ = await currentCut() }
        }
    }

    /// The stretch to play or save. Working out an hour's gain curve takes a moment, so it happens off the main thread
    /// and once for each state: whoever asks meanwhile waits for the same one, and a change of state stops it. nil only
    /// when there is no recording, or the sheet has closed.
    private func currentCut() async -> EpisodeSource.Cut? {
        while true {
            if let cut { return cut }
            guard let source else { return nil }
            let mine = revision
            let task: Task<EpisodeSource.Cut?, Never>
            if let making, making.revision == mine {
                task = making.task
            } else {
                let (a, b, even, out) = (start, end, evenLoudness, removed)
                task = Task.detached(priority: .userInitiated) {
                    let made = source.cut(from: a, to: b, removing: out, evenLoudness: even)
                    return Task.isCancelled ? nil : made
                }
                making?.task.cancel()
                making = (mine, task)
            }
            let made = await task.value
            if mine != revision { continue }   // changed meanwhile: the cut for the new state is the one wanted
            guard let made else { return nil }
            if cut == nil {
                cut = made
                making = nil
                draw(made, from: source)
            }
            return made
        }
    }

    /// The waveform follows the cut a moment later, so that a press on play never waits for a drawing.
    private func draw(_ cut: EpisodeSource.Cut, from source: EpisodeSource) {
        let mine = revision
        drawing?.cancel()
        drawing = Task {
            let bars = await Task.detached(priority: .userInitiated) {
                EpisodeEditor.bars(source.levels.peak, gains: cut.blockGains(count: source.levels.peak.count), count: EpisodeEditor.barCount)
            }.value
            if mine == revision { self.bars = bars }
        }
    }

    // MARK: Suggested edits

    /// Transcribes the episode on this Mac and asks Claude where a speaker broke off and started again.
    func suggestEdits() {
        guard let source, canEdit, !finding.isBusy else { return }
        finding = .listening(0)
        let dir = target.dir
        let heard: @Sendable (Double) -> Void = { [weak self] done in
            Task { @MainActor [weak self] in
                if case .listening(let before) = self?.finding, done - before >= 0.01 { self?.finding = .listening(done) }
            }
        }
        let asking: @Sendable () -> Void = { [weak self] in
            Task { @MainActor [weak self] in if self?.finding.isBusy == true { self?.finding = .asking } }
        }
        finder = Task {
            // Asked first: without a key there is no point in transcribing for a minute.
            guard await Credentials.shared.current() != nil else { finding = .needsKey; return }
            do {
                let found = try await EditFinder.find(in: source, heard: heard, asking: asking)
                guard !Task.isCancelled else { return }
                let before = removed
                suggestions = found.suggestions
                accepted = []
                finding = .found
                SavedEdits(takes: SavedEdits.takes(in: dir), suggestions: found.suggestions, model: found.model, cost: found.usage.cost).save(in: dir)
                // Nothing is cut yet, so the episode is as it was and goes on playing, unless cuts from an earlier
                // search have just gone.
                if removed != before { changed() }
            } catch is CancellationError {
                finding = .notAsked
            } catch let e as LLMError where e.kind == .noCredentials {
                finding = .needsKey
            } catch {
                finding = Task.isCancelled ? .notAsked : .failed(error.localizedDescription)
            }
        }
    }

    func isCut(_ s: EditSuggestion) -> Bool { accepted.contains(s.id) }

    /// Cut, or put back. The choice is saved with the suggestions.
    func setCut(_ s: EditSuggestion, _ on: Bool) {
        guard canEdit, on != accepted.contains(s.id) else { return }
        if on { accepted.insert(s.id) } else { accepted.remove(s.id) }
        if var saved = SavedEdits.load(in: target.dir) {
            saved.accepted = suggestions.map(\.id).filter(accepted.contains)
            saved.save(in: target.dir)
        }
        changed()
    }

    /// Plays a few seconds up to the cut, steps over it, and plays a few seconds more: how the join will sound,
    /// whether or not it is accepted yet. Pressed again, it stops.
    func togglePreview(_ s: EditSuggestion) {
        let wasThis = playing == .join(s.id)
        halt()
        guard !wasThis, source != nil else { return }
        playing = .join(s.id)
        playheadBeforeJoin = position
        starting = Task {
            guard let source, let whole = await currentCut(), !Task.isCancelled else {
                if !Task.isCancelled { stopped() }
                return
            }
            let from = max(start, s.start - Self.previewSeconds), to = min(end, s.end + Self.previewSeconds)
            guard to > from else { stopped(); return }
            // One not accepted yet is heard with just these seconds worked out, not the whole episode again: waiting
            // for that on every press is what made this button seem dead.
            let rate = EpisodeLevels.sampleRate
            let cut = accepted.contains(s.id) ? whole
                : source.join(in: whole, without: source.frames(s.start...s.end), from: Int(from * rate), to: Int((to * rate).rounded(.up)))
            do { try player.play(source, cut, from: from, to: to) } catch {
                problem = "Couldn’t play: \(error.localizedDescription)"
                stopped()
            }
        }
    }

    // MARK: Play

    /// The play button: starts the episode from the playhead, or stops it. While a suggestion's join is playing, that
    /// suggestion's own button stops it.
    func togglePlay() {
        switch playing {
        case .episode: halt()
        case .join: break
        case nil: play()
        }
    }

    private func play() {
        halt()
        guard source != nil else { return }
        playing = .episode
        starting = Task {
            guard let source, let cut = await currentCut(), !Task.isCancelled else {
                if !Task.isCancelled { stopped() }
                return
            }
            if position >= end - 0.05 || position < start { position = start }
            do { try player.play(source, cut, from: position) } catch {
                problem = "Couldn’t play: \(error.localizedDescription)"
                stopped()
            }
        }
    }

    /// Stops what is playing, and a press that hasn't got as far as sound yet.
    func halt() {
        starting?.cancel()
        starting = nil
        player.stop()
        stopped()
    }

    /// Nothing is playing any more: stopped, or played to its end.
    private func stopped() {
        playing = nil
        if let before = playheadBeforeJoin { position = max(start, min(before, end)) }
        playheadBeforeJoin = nil
    }

    // MARK: Save

    func save(to url: URL) {
        guard let source, canEdit else { return }
        halt()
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
        finder?.cancel()
        redraw?.cancel()
        drawing?.cancel()
        halt()
        making?.task.cancel()
        making = nil
    }

    /// The waveform's bars: the average level of each of `count` equal stretches with `gains` applied (one per level;
    /// nil for the recording as it is), in dB on a fixed scale from −48 (0) to full level (1). The scale never follows
    /// the recording, so turning Even Out Loudness on shows both the loud moments coming down and the whole episode
    /// getting louder or quieter.
    nonisolated static func bars(_ peaks: [Float], gains: [Float]? = nil, count: Int) -> [Float] {
        guard !peaks.isEmpty, count > 0 else { return [] }
        // The average, not the highest: in a long episode every stretch has a high peak, and pauses would not show.
        return (0..<count).map { i in
            let a = i * peaks.count / count, b = min(max(a + 1, (i + 1) * peaks.count / count), peaks.count)
            var sum: Float = 0
            if let gains { for j in a..<b { sum += peaks[j] * gains[j] } } else { for j in a..<b { sum += peaks[j] } }
            let dB = 20 * log10(max(sum / Float(b - a), 1e-6))
            return max(0, min(1, 1 + dB / barFloor))
        }
    }

    /// The level, in dB under full, at which a bar has no height.
    nonisolated static let barFloor: Float = 48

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
    var onStop: (() -> Void)?

    let engine = AVAudioEngine()
    private var node: AVAudioPlayerNode?
    private var timer: Timer?
    private var observer: NSObjectProtocol?
    private var generation = 0
    private var next = 0
    private var first = 0
    private var last = 0
    private static let chunk = 24_000, ahead = 4

    /// Plays `cut` from `seconds` of the recording to its end, or to `end`. What is cut out is stepped over.
    func play(_ source: EpisodeSource, _ cut: EpisodeSource.Cut, from seconds: Double, to end: Double? = nil) throws {
        stop()
        let node = AVAudioPlayerNode()
        engine.attach(node)
        self.node = node
        try engine.connectNode(node, to: engine.mainMixerNode, format: EpisodeSource.format)
        first = cut.advanced(max(cut.frames.lowerBound, Int(seconds * EpisodeLevels.sampleRate)), by: 0)
        last = min(cut.frames.upperBound, end.map { Int($0 * EpisodeLevels.sampleRate) } ?? cut.frames.upperBound)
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
            MainActor.assumeIsolated { self?.report(cut) }
        }
    }

    private func schedule(_ source: EpisodeSource, _ cut: EpisodeSource.Cut, _ mine: Int) {
        guard mine == generation, let node, next < last,
              let b = try? source.read(cut, at: next, count: min(Self.chunk, cut.played(from: next, to: last))) else { return }
        next = cut.advanced(next, by: Int(b.frameLength))
        node.scheduleBuffer(b, completionCallbackType: .dataConsumed) { [weak self] _ in
            Task { @MainActor [weak self] in self?.schedule(source, cut, mine) }
        }
    }

    private func report(_ cut: EpisodeSource.Cut) {
        guard let node, let t = node.lastRenderTime, t.isSampleTimeValid, let p = node.playerTime(forNodeTime: t) else { return }
        let played = max(0, Int(Double(p.sampleTime) / p.sampleRate * EpisodeLevels.sampleRate))
        let at = cut.advanced(first, by: played)
        onPosition?(Double(max(first, min(at, last))) / EpisodeLevels.sampleRate)
        if at >= last || played >= cut.played(from: first, to: last) { stop() }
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
        if isPlaying {
            isPlaying = false
            onStop?()
        }
    }
}
