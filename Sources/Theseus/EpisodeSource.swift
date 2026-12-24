import AVFoundation
import Foundation

/// A session's takes joined into one piece of audio, ready to listen to, trim, cut and export. It works on a copy in a
/// temporary file (mono, 48 kHz); the takes themselves are only read.
final class EpisodeSource: @unchecked Sendable {
    static let format = AVAudioFormat(standardFormatWithSampleRate: EpisodeLevels.sampleRate, channels: 1)!
    /// Fades where takes meet and at the trimmed ends, so a cut doesn't click.
    private static let fadeFrames = 480   // 10 ms

    let levels: EpisodeLevels
    let frames: Int
    var seconds: Double { Double(frames) / EpisodeLevels.sampleRate }
    /// Takes that couldn't be read, by name.
    let unreadable: [String]

    private let copy: URL
    private let file: AVAudioFile
    private let lock = NSLock()

    private init(copy: URL, file: AVAudioFile, levels: EpisodeLevels, frames: Int, unreadable: [String]) {
        self.copy = copy; self.file = file; self.levels = levels; self.frames = frames; self.unreadable = unreadable
    }

    deinit { try? FileManager.default.removeItem(at: copy) }

    /// Joins the takes and measures them. Runs off the main thread; `progress` goes from 0 to 1.
    static func load(session: URL, progress: @escaping @Sendable (Double) -> Void = { _ in }) async throws -> EpisodeSource {
        try await load(takes: EpisodeAudio.takes(in: session), progress: progress)
    }

    /// The same for any audio files, in the order given.
    static func load(takes: [URL], progress: @escaping @Sendable (Double) -> Void = { _ in }) async throws -> EpisodeSource {
        let work = Task.detached(priority: .userInitiated) { try join(takes, progress: progress) }
        return try await withTaskCancellationHandler { try await work.value } onCancel: { work.cancel() }
    }

    /// The words of the joined recording, heard on this Mac, so that their times are places in it.
    func words(progress: @escaping @Sendable (Double) -> Void = { _ in }) async throws -> [TimedWord] {
        try await Transcriber.transcribeWords(copy, progress: progress)
    }

    private static func join(_ takes: [URL], progress: (Double) -> Void) throws -> EpisodeSource {
        let copy = FileManager.default.temporaryDirectory.appendingPathComponent("episode-\(UUID().uuidString).caf")
        do {
            let files = takes.map { try? AVAudioFile(forReading: $0) }
            let unreadable = zip(takes, files).filter { $1 == nil }.map(\.0.lastPathComponent)
            let readable = files.compactMap { $0 }.filter { $0.length > 0 }
            let total = readable.reduce(0.0) { $0 + Double($1.length) / $1.processingFormat.sampleRate }
            guard total > 0 else { throw EpisodeRecorder.Problem(text: "The recording is empty or can’t be read.") }
            if let free = EpisodeRecorder.freeBytes(at: copy.deletingLastPathComponent()), Double(free) < total * EpisodeLevels.sampleRate * 4 + 100_000_000 {
                throw EpisodeRecorder.Problem(text: "There isn’t enough free storage to prepare the episode.")
            }
            var levels = EpisodeLevels()
            var frames = 0
            do {
                let out = try AVAudioFile(forWriting: copy, settings: format.settings, commonFormat: .pcmFormatFloat32, interleaved: false)
                for take in readable {
                    try read(take) { buffer in
                        try Task.checkCancellation()
                        try out.write(from: buffer)
                        levels.add(UnsafeBufferPointer(start: buffer.floatChannelData![0], count: Int(buffer.frameLength)))
                        frames += Int(buffer.frameLength)
                        progress(min(1, Double(frames) / EpisodeLevels.sampleRate / total))
                    }
                }
                levels.finish()
                out.close()
            }
            return EpisodeSource(copy: copy, file: try AVAudioFile(forReading: copy), levels: levels, frames: frames, unreadable: unreadable)
        } catch {
            try? FileManager.default.removeItem(at: copy)
            throw error
        }
    }

    /// One take as mono 48 kHz buffers: the channels averaged, with a short fade at both ends.
    private static func read(_ take: AVAudioFile, _ body: (AVAudioPCMBuffer) throws -> Void) throws {
        let from = take.processingFormat
        let mono = AVAudioFormat(standardFormatWithSampleRate: from.sampleRate, channels: 1)!
        let converter = from.sampleRate == format.sampleRate ? nil : AVAudioConverter(from: mono, to: format)
        let size: AVAudioFrameCount = 48_000
        let fade = min(Double(fadeFrames) / format.sampleRate * from.sampleRate, Double(take.length) / 2)

        func next() throws -> AVAudioPCMBuffer? {
            guard take.framePosition < take.length, let all = AVAudioPCMBuffer(pcmFormat: from, frameCapacity: size) else { return nil }
            let at = take.framePosition
            try take.read(into: all, frameCount: size)
            guard all.frameLength > 0, let mixed = AVAudioPCMBuffer(pcmFormat: mono, frameCapacity: all.frameLength) else { return nil }
            mixed.frameLength = all.frameLength
            let channels = Int(from.channelCount), n = Int(all.frameLength)
            let source = all.floatChannelData!, out = mixed.floatChannelData![0]
            let last = take.length - 1 - at, count = Float(channels)
            var i = 0
            while i < n {   // `while`, and no `min`: a debug build runs this for every sample of the recording
                var sum: Float = 0
                var c = 0
                while c < channels {
                    sum += source[c][i]
                    c += 1
                }
                let fromStart = at + Int64(i), fromEnd = last - Int64(i)
                let edge = Double(fromEnd < fromStart ? fromEnd : fromStart)
                out[i] = sum / count * (edge < fade ? Float(edge / fade) : 1)
                i += 1
            }
            return mixed
        }

        guard let converter else {
            while let b = try next() { try body(b) }
            return
        }
        var failure: Error?
        while true {
            guard let out = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: size) else { return }
            var problem: NSError?
            let status = converter.convert(to: out, error: &problem) { _, state in
                do {
                    if let b = try next() { state.pointee = .haveData; return b }
                } catch { failure = error }
                state.pointee = .endOfStream
                return nil
            }
            if let e = failure ?? problem { throw e }
            if out.frameLength > 0 { try body(out) }
            if status == .endOfStream || status == .error { return }
        }
    }

    // MARK: The part that is kept

    /// What is played and exported: the episode between its trimmed ends, less the stretches cut out of it, and the
    /// gain curve for what is left.
    struct Cut: Sendable {
        /// From the trimmed start to the trimmed end.
        var frames: Range<Int>
        /// What is left of `frames` once the cuts are out, in order. One piece when nothing is cut.
        var kept: [Range<Int>]
        /// From `EpisodeLoudness`, a value per block of the kept pieces one after another; nil leaves the audio as it is.
        var gains: [Float]?
        /// What the loudness of the whole episode settled on, when it was evened out.
        var setting: EpisodeLoudness.Setting?
        /// The block of the recording that the first gain belongs to.
        var firstBlock = 0
        /// For each kept piece: add it to a block's number to get that block's place in `gains`.
        fileprivate var gainOffsets: [Int] = []

        init(frames: Range<Int>, removed: [Range<Int>] = []) {
            self.frames = frames
            kept = Self.pieces(of: frames, without: removed)
        }

        /// How many frames are played.
        var count: Int { kept.reduce(0) { $0 + $1.count } }

        /// `frames` without `removed`, which may come in any order, overlap or reach outside.
        static func pieces(of frames: Range<Int>, without removed: [Range<Int>]) -> [Range<Int>] {
            guard !frames.isEmpty else { return [] }
            var out: [Range<Int>] = []
            var at = frames.lowerBound
            for r in removed.sorted(by: { $0.lowerBound < $1.lowerBound }) where r.upperBound > at && r.lowerBound < frames.upperBound {
                if r.lowerBound > at { out.append(at..<r.lowerBound) }
                at = min(frames.upperBound, r.upperBound)
            }
            if at < frames.upperBound { out.append(at..<frames.upperBound) }
            return out
        }

        /// Where playing is `n` played frames after `position`: cut stretches are stepped over. The end when there are fewer.
        func advanced(_ position: Int, by n: Int) -> Int {
            var left = n
            for piece in kept where position < piece.upperBound {
                let at = max(position, piece.lowerBound)
                if left < piece.upperBound - at { return at + left }
                left -= piece.upperBound - at
            }
            return frames.upperBound
        }

        /// How many frames are played between two places in the recording.
        func played(from: Int, to: Int) -> Int {
            kept.reduce(0) { $0 + max(0, min($1.upperBound, to) - max($1.lowerBound, from)) }
        }

        /// What each of the recording's first `count` blocks is multiplied by: 1 where it is cut out or trimmed away, and
        /// everywhere when the audio is left as it is. For drawing the waveform as it will sound.
        func blockGains(count: Int) -> [Float] {
            var out = [Float](repeating: 1, count: count)
            guard let gains else { return out }
            let size = EpisodeLevels.blockFrames
            for (i, piece) in kept.enumerated() {
                for block in (piece.lowerBound / size)..<min(count, (piece.upperBound + size - 1) / size) {
                    let at = block + gainOffsets[i]
                    if at >= 0, at + 1 < gains.count { out[block] = (gains[at] + gains[at + 1]) / 2 }
                }
            }
            return out
        }
    }

    /// A stretch given in seconds, as frames of the recording.
    func frames(_ stretch: ClosedRange<Double>) -> Range<Int> {
        func frame(_ seconds: Double) -> Int { max(0, min(frames, Int((seconds * EpisodeLevels.sampleRate).rounded()))) }
        return frame(stretch.lowerBound)..<frame(stretch.upperBound)
    }

    /// `removing`: stretches to cut out between `start` and `end`, in seconds. The loudness is worked out on what is left.
    func cut(from start: Double, to end: Double, removing: [ClosedRange<Double>] = [], evenLoudness: Bool) -> Cut {
        let lower = max(0, min(frames, Int(start * EpisodeLevels.sampleRate)))
        let upper = max(lower, min(frames, Int((end * EpisodeLevels.sampleRate).rounded())))
        var cut = Cut(frames: lower..<upper, removed: removing.map(frames))
        guard evenLoudness, !cut.kept.isEmpty else { return cut }
        level(&cut)
        return cut
    }

    /// A few seconds of `cut` with one more stretch left out, as they will sound once that stretch is cut: for hearing
    /// a join before deciding on it. What the episode's loudness settled on is kept and only the curve for these seconds
    /// is worked out, so it is ready at once. (Working the whole episode out again for every press took seconds, and
    /// a few seconds less changes what it settles on by a few hundredths of a dB.)
    func join(in cut: Cut, without stretch: Range<Int>, from: Int, to: Int) -> Cut {
        // The curve follows the sound of the last second or so, so it starts well before what is played.
        let lower = max(cut.frames.lowerBound, from - Int(5 * EpisodeLevels.sampleRate))
        let upper = max(lower, min(cut.frames.upperBound, to))
        var out = Cut(frames: lower..<upper)
        out.kept = cut.kept.flatMap { Cut.pieces(of: $0.clamped(to: lower..<upper), without: [stretch]) }
        guard let setting = cut.setting, !out.kept.isEmpty else { return out }
        level(&out, as: setting)
        return out
    }

    /// Works out the gain curve of what `cut` keeps: for the whole episode, or with `setting` for a part of one.
    private func level(_ cut: inout Cut, as setting: EpisodeLoudness.Setting? = nil) {
        let size = EpisodeLevels.blockFrames
        let blocks = cut.kept.map { ($0.lowerBound / size)..<min(levels.peak.count, ($0.upperBound + size - 1) / size) }
        cut.firstBlock = blocks[0].lowerBound
        // As if the kept pieces had been recorded one after another.
        let left = blocks.count == 1 ? levels : levels.joined(blocks)
        let range = blocks.count == 1 ? blocks[0] : 0..<left.peak.count
        if let setting {
            cut.gains = EpisodeLoudness.gains(for: left, in: range, setting: setting)
            cut.setting = setting
        } else {
            (cut.gains, cut.setting) = EpisodeLoudness.curve(for: left, in: range)
        }
        cut.gainOffsets = []
        var before = 0
        for b in blocks {
            cut.gainOffsets.append(before - b.lowerBound)
            before += b.count
        }
    }

    /// The finished sound of `cut`: up to `count` frames from `position` on, stepping over what is cut out; nil at its
    /// end. Playing and exporting both use this, and move on with `cut.advanced(position, by:)`.
    func read(_ cut: Cut, at position: Int, count: Int) throws -> AVAudioPCMBuffer? {
        let total = min(count, cut.played(from: position, to: cut.frames.upperBound))
        guard total > 0, let out = AVAudioPCMBuffer(pcmFormat: Self.format, frameCapacity: AVAudioFrameCount(total)) else { return nil }
        let size = EpisodeLevels.blockFrames
        var filled = 0
        for (i, piece) in cut.kept.enumerated() where position < piece.upperBound && filled < total {
            let from = max(position, piece.lowerBound)
            let n = min(total - filled, piece.upperBound - from)
            // A stretch that lies in one piece (all of them, when nothing is cut) is read straight into the buffer that
            // is returned, as it was before there were cuts; only one that crosses a join is put together from two reads.
            guard let b = n == total ? out : AVAudioPCMBuffer(pcmFormat: Self.format, frameCapacity: AVAudioFrameCount(n)) else { break }
            try lock.withLock {
                file.framePosition = AVAudioFramePosition(from)
                try file.read(into: b, frameCount: AVAudioFrameCount(n))
            }
            guard b.frameLength > 0, let x = b.floatChannelData?[0] else { break }
            // Every piece fades in and out, so neither a trimmed end nor a join clicks.
            let fade = min(Self.fadeFrames, piece.count / 2)
            for j in 0..<Int(b.frameLength) {
                let at = from + j
                if let gains = cut.gains {
                    let block = at / size + cut.gainOffsets[i]
                    let along = Float(at % size) / Float(size)
                    x[j] *= gains[block] + (gains[block + 1] - gains[block]) * along
                }
                let edge = min(at - piece.lowerBound, piece.upperBound - 1 - at)
                if edge < fade { x[j] *= Float(edge) / Float(fade) }
            }
            if b !== out { out.floatChannelData![0].advanced(by: filled).update(from: x, count: Int(b.frameLength)) }
            filled += Int(b.frameLength)
            if Int(b.frameLength) < n { break }
        }
        guard filled > 0 else { return nil }
        out.frameLength = AVAudioFrameCount(filled)
        return out
    }

    // MARK: Export

    /// Writes an M4A (AAC, 48 kHz) with the same sound left and right, the form players and podcast apps measure as −16.
    func export(_ cut: Cut, to url: URL, progress: @escaping @Sendable (Double) -> Void = { _ in }) async throws {
        let work = Task.detached(priority: .userInitiated) { [self] in
            // Written elsewhere on the same disk and moved into place once complete, so a cancelled export never
            // leaves half an episode or damages the file it was to replace.
            let place = try FileManager.default.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: url, create: true)
            defer { try? FileManager.default.removeItem(at: place) }
            let draft = place.appendingPathComponent("episode.m4a")
            let out = try AVAudioFile(forWriting: draft, settings: [
                AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: EpisodeLevels.sampleRate,
                AVNumberOfChannelsKey: 2, AVEncoderBitRateKey: 160_000,
            ], commonFormat: .pcmFormatFloat32, interleaved: false)
            var at = cut.frames.lowerBound
            while let mono = try read(cut, at: at, count: 48_000) {
                try Task.checkCancellation()
                guard let both = AVAudioPCMBuffer(pcmFormat: out.processingFormat, frameCapacity: mono.frameLength) else { break }
                both.frameLength = mono.frameLength
                for c in 0..<2 { both.floatChannelData![c].update(from: mono.floatChannelData![0], count: Int(mono.frameLength)) }
                try out.write(from: both)
                at = cut.advanced(at, by: Int(mono.frameLength))
                progress(Double(cut.played(from: cut.frames.lowerBound, to: at)) / Double(max(1, cut.count)))
            }
            out.close()
            if FileManager.default.fileExists(atPath: url.path) {
                _ = try FileManager.default.replaceItemAt(url, withItemAt: draft)
            } else {
                try FileManager.default.moveItem(at: draft, to: url)
            }
        }
        try await withTaskCancellationHandler { try await work.value } onCancel: { work.cancel() }
    }
}
