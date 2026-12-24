import Accelerate
import Foundation

/// Even Out Loudness: turns the loud moments down, sets the whole episode to a standard loudness, and keeps the peaks
/// below clipping. It works on a few numbers per 1.3 ms of audio (`EpisodeLevels`), so a gain curve for an hour takes
/// a moment to make and applying it is one multiplication per sample.
///
/// The target is Apple's recommendation for podcasts: −16 LUFS, with true peaks below −1 dB
/// (https://podcasters.apple.com/support/893-audio-requirements).
enum EpisodeLoudness {
    static let target = -16.0
    /// Sample peaks stop here. The dB left below −1 is for peaks between samples and for what AAC adds.
    static let ceiling = -2.0

    // Tunables for "loud moments". What is louder than ordinary talk in this episode by `headroom` is reduced to a third.
    static let headroom = 2.0, ratio = 3.0, knee = 6.0
    static let attack = 0.010, release = 0.200      // seconds
    static let limiterRelease = 0.080

    /// Gain at the start of each block (one more value than blocks), to apply with a straight line in between.
    static func gains(for levels: EpisodeLevels, in range: Range<Int>) -> [Float] {
        let n = range.count
        guard n > 0, let loudness = levels.loudness(in: range), let typical = levels.typicalLoudness(in: range) else { return [Float](repeating: 1, count: n + 1) }

        // 1. Compressor: follow the short-term level and turn down what is well above ordinary talk.
        let blockTime = Double(EpisodeLevels.blockFrames) / EpisodeLevels.sampleRate
        let up = Float(1 - exp(-blockTime / attack)), down = Float(1 - exp(-blockTime / release))
        // Measured from ordinary talk, not the average: long laughter would raise the average and get away with it.
        let threshold = min(loudness, typical) + headroom
        var compressor = [Float](repeating: 1, count: n + 1)
        var envelope: Float = 0
        for i in 0..<n {
            let e = levels.weighted[range.lowerBound + i]
            envelope += (e - envelope) * (e > envelope ? up : down)
            let over = EpisodeLevels.lufs(Double(envelope)) - threshold
            if over > -knee / 2 {
                let soft = over < knee / 2 ? (over + knee / 2) * (over + knee / 2) / (2 * knee) : over
                compressor[i] = Float(pow(10, -soft * (1 - 1 / ratio) / 20))
            }
        }
        compressor[n] = compressor[n - 1]

        // 2. One gain for the whole episode, 3. a limiter for the peaks. The limiter takes a little loudness away,
        // so go round until the result is on target.
        var makeup = Float(pow(10, (target - loudness) / 20))
        var result = compressor
        for _ in 0..<8 {
            result = limited(compressor, makeup: makeup, peaks: levels.peak, from: range.lowerBound)
            guard let now = levels.loudness(in: range, gains: result) else { break }
            let off = target - now
            if abs(off) < 0.05 { break }
            makeup *= Float(pow(10, off / 20))
        }
        return result
    }

    /// `gains` times `makeup`, turned down just before and during every peak that would pass the ceiling.
    private static func limited(_ gains: [Float], makeup: Float, peaks: [Float], from: Int) -> [Float] {
        let n = gains.count - 1
        let top = Float(pow(10, ceiling / 20))
        let ahead = 4   // blocks: about 5 ms
        // What each block may be multiplied by at most, on top of its gain.
        var allowed = [Float](repeating: 1, count: n)
        for i in 0..<n {
            let p = peaks[from + i] * max(gains[i], gains[i + 1]) * makeup
            if p > top { allowed[i] = top / p }
        }
        let release = Float(1 - exp(-Double(EpisodeLevels.blockFrames) / EpisodeLevels.sampleRate / limiterRelease))
        var held = [Float](repeating: 1, count: n + 1)
        var last: Float = 1
        for i in 0...n {
            var low: Float = 1
            for j in max(0, i - 1)...max(0, min(n - 1, i + ahead)) { low = min(low, allowed[j]) }
            last = min(low, last + (1 - last) * release)
            held[i] = last
        }
        // Averaging the last few turns the drop into a slope that reaches the bottom in time for the peak.
        var out = gains
        for i in 0...n {
            let first = max(0, i - ahead)
            var sum: Float = 0
            for j in first...i { sum += held[j] }
            out[i] = gains[i] * makeup * sum / Float(i - first + 1)
        }
        return out
    }
}

/// The level of the audio in blocks of 64 samples: all that loudness and the waveform need.
struct EpisodeLevels {
    static let sampleRate = 48_000.0
    static let blockFrames = 64

    /// Highest sample of each block.
    private(set) var peak: [Float] = []
    /// Mean square of each block after the K weighting of ITU-R BS.1770 (how loud it sounds).
    private(set) var weighted: [Float] = []
    private var shelf = Biquad(b: (1.53512485958697, -2.69169618940638, 1.19839281085285), a: (-1.69065929318241, 0.73248077421585))
    private var highPass = Biquad(b: (1, -2, 1), a: (-1.99004745483398, 0.99007225036621))
    private var rest: [Float] = []

    /// Adds mono samples at 48 kHz, in any amounts.
    mutating func add(_ samples: UnsafeBufferPointer<Float>) {
        rest.append(contentsOf: samples)
        let whole = rest.count / Self.blockFrames * Self.blockFrames
        guard whole > 0 else { return }
        measure(whole)
        rest.removeFirst(whole)
    }

    /// The last block, filled up with silence.
    mutating func finish() {
        guard !rest.isEmpty else { return }
        rest.append(contentsOf: [Float](repeating: 0, count: Self.blockFrames - rest.count))
        measure(Self.blockFrames)
        rest = []
    }

    private mutating func measure(_ count: Int) {
        rest.withUnsafeBufferPointer { p in
            var start = 0
            while start < count {
                var top: Float = 0, sum = 0.0
                for i in start..<(start + Self.blockFrames) {
                    top = max(top, abs(p[i]))
                    let y = highPass.next(shelf.next(Double(p[i])))
                    sum += y * y
                }
                peak.append(top)
                weighted.append(Float(sum / Double(Self.blockFrames)))
                start += Self.blockFrames
            }
        }
    }

    /// The levels of some stretches of blocks, one after another: what is left of an episode once parts are cut out.
    func joined(_ ranges: [Range<Int>]) -> EpisodeLevels {
        var out = EpisodeLevels()
        for r in ranges {
            out.peak += peak[r]
            out.weighted += weighted[r]
        }
        return out
    }

    /// Loudness of a mean square, for one voice on both the left and the right channel, which is how episodes are saved.
    static func lufs(_ meanSquare: Double) -> Double { -0.691 + 10 * log10(max(2 * meanSquare, 1e-20)) }

    /// Integrated loudness (BS.1770-4: 400 ms windows, silence and quiet stretches left out) with `gains` applied.
    /// nil when there is nothing but silence.
    func loudness(in range: Range<Int>, gains: [Float]? = nil) -> Double? {
        gated(in: range, gains: gains).map { Self.lufs($0.reduce(0, +) / Double($0.count)) }
    }

    /// The middle one of those windows: how loud ordinary talk is.
    func typicalLoudness(in range: Range<Int>) -> Double? {
        gated(in: range, gains: nil).map { Self.lufs($0.sorted()[$0.count / 2]) }
    }

    /// The 400 ms windows that count towards loudness; nil when there are none.
    private func gated(in range: Range<Int>, gains: [Float]?) -> [Double]? {
        let step = 75   // blocks in 100 ms
        var steps: [Double] = []
        steps.reserveCapacity(range.count / step + 1)
        var i = 0
        while i + step <= range.count {
            var sum = 0.0
            for j in i..<(i + step) {
                let g = gains.map { Double($0[j] + $0[j + 1]) / 2 } ?? 1
                sum += Double(weighted[range.lowerBound + j]) * g * g
            }
            steps.append(sum / Double(step))
            i += step
        }
        guard !steps.isEmpty else { return nil }
        let windows = steps.count < 4 ? [steps.reduce(0, +) / Double(steps.count)]
            : (0...(steps.count - 4)).map { (steps[$0] + steps[$0 + 1] + steps[$0 + 2] + steps[$0 + 3]) / 4 }
        func mean(_ x: [Double]) -> Double { x.reduce(0, +) / Double(x.count) }
        let heard = windows.filter { Self.lufs($0) > -70 }
        guard !heard.isEmpty else { return nil }
        let gate = Self.lufs(mean(heard)) - 10
        return heard.filter { Self.lufs($0) > gate }
    }

    private struct Biquad {
        let b: (Double, Double, Double), a: (Double, Double)
        var z1 = 0.0, z2 = 0.0
        init(b: (Double, Double, Double), a: (Double, Double)) { self.b = b; self.a = a }
        mutating func next(_ x: Double) -> Double {
            let y = b.0 * x + z1
            z1 = b.1 * x - a.0 * y + z2
            z2 = b.2 * x - a.1 * y
            return y
        }
    }
}
