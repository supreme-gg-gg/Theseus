import AVFoundation
import Foundation

/// A session's takes joined into one piece of audio, ready to listen to, trim and export. It works on a copy in a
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
        let work = Task.detached(priority: .userInitiated) { try join(EpisodeAudio.takes(in: session), progress: progress) }
        return try await withTaskCancellationHandler { try await work.value } onCancel: { work.cancel() }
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
            for i in 0..<n {
                var sum: Float = 0
                for c in 0..<channels { sum += source[c][i] }
                let edge = Double(min(at + Int64(i), take.length - 1 - at - Int64(i)))
                out[i] = sum / Float(channels) * (edge < fade ? Float(edge / fade) : 1)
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

    /// What is played and exported: a stretch of the episode and the gain curve for it.
    struct Cut: Sendable {
        var frames: Range<Int>
        /// From `EpisodeLoudness`, starting at `firstBlock`; nil leaves the audio as it is.
        var gains: [Float]?
        var firstBlock = 0
    }

    func cut(from start: Double, to end: Double, evenLoudness: Bool) -> Cut {
        let lower = max(0, min(frames, Int(start * EpisodeLevels.sampleRate)))
        let upper = max(lower, min(frames, Int((end * EpisodeLevels.sampleRate).rounded())))
        guard evenLoudness, upper > lower else { return Cut(frames: lower..<upper) }
        let size = EpisodeLevels.blockFrames
        let blocks = (lower / size)..<min(levels.peak.count, (upper + size - 1) / size)
        return Cut(frames: lower..<upper, gains: EpisodeLoudness.gains(for: levels, in: blocks), firstBlock: blocks.lowerBound)
    }

    /// The finished sound of `cut` from `position` on; nil at its end. Playing and exporting both use this.
    func read(_ cut: Cut, at position: Int, count: Int) throws -> AVAudioPCMBuffer? {
        let n = min(count, cut.frames.upperBound - position)
        guard n > 0, let b = AVAudioPCMBuffer(pcmFormat: Self.format, frameCapacity: AVAudioFrameCount(n)) else { return nil }
        try lock.withLock {
            file.framePosition = AVAudioFramePosition(position)
            try file.read(into: b, frameCount: AVAudioFrameCount(n))
        }
        guard b.frameLength > 0, let x = b.floatChannelData?[0] else { return nil }
        let size = EpisodeLevels.blockFrames
        let fade = min(Self.fadeFrames, cut.frames.count / 2)
        for i in 0..<Int(b.frameLength) {
            let at = position + i
            if let gains = cut.gains {
                let block = at / size - cut.firstBlock
                let along = Float(at % size) / Float(size)
                x[i] *= gains[block] + (gains[block + 1] - gains[block]) * along
            }
            let edge = min(at - cut.frames.lowerBound, cut.frames.upperBound - 1 - at)
            if edge < fade { x[i] *= Float(edge) / Float(fade) }
        }
        return b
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
                at += Int(mono.frameLength)
                progress(Double(at - cut.frames.lowerBound) / Double(cut.frames.count))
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
