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

    /// What the whole episode decides: the level above which talk is turned down, and the one gain for all of it.
    struct Setting: Sendable, Equatable {
        var threshold: Double
        var makeup: Float
    }

    /// Gain at the start of each block (one more value than blocks), to apply with a straight line in between.
    static func gains(for levels: EpisodeLevels, in range: Range<Int>) -> [Float] { curve(for: levels, in: range).gains }

    /// The same, with what it settled on; nil for silence, which is left as it is.
    ///
    /// The loops below are written with pointers and `while`, and without `min` and `max`, on purpose: this runs over a
    /// million blocks for 25 minutes, and written the short way it took 5 s in a debug build (0.03 s in a release one).
    /// A task that is cancelled gets an unfinished curve back early.
    static func curve(for levels: EpisodeLevels, in range: Range<Int>) -> (gains: [Float], setting: Setting?) {
        let n = range.count
        guard n > 0, let loudness = levels.loudness(in: range), let typical = levels.typicalLoudness(in: range) else { return ([Float](repeating: 1, count: n + 1), nil) }

        // 1. Compressor: follow the short-term level and turn down what is well above ordinary talk.
        // Measured from ordinary talk, not the average: long laughter would raise the average and get away with it.
        let threshold = min(loudness, typical) + headroom
        let compressor = compressed(levels, in: range, threshold: threshold)

        // 2. One gain for the whole episode, 3. a limiter for the peaks. The limiter takes a little loudness away,
        // so go round until the result is on target.
        var makeup = Float(pow(10, (target - loudness) / 20))
        var result = compressor
        var used = makeup
        for _ in 0..<8 {
            if Task.isCancelled { break }
            result = limited(compressor, makeup: makeup, peaks: levels.peak, from: range.lowerBound)
            used = makeup
            guard let now = levels.loudness(in: range, gains: result) else { break }
            let off = target - now
            if abs(off) < 0.05 { break }
            makeup *= Float(pow(10, off / 20))
        }
        return (result, Setting(threshold: threshold, makeup: used))
    }

    /// The curve for a stretch of an episode whose setting is known already: a few seconds can be heard as they will be
    /// saved without working out the whole episode again. Start a few seconds early; the first second or so is still
    /// finding its level.
    static func gains(for levels: EpisodeLevels, in range: Range<Int>, setting: Setting) -> [Float] {
        guard !range.isEmpty else { return [1] }
        return limited(compressed(levels, in: range, threshold: setting.threshold), makeup: setting.makeup, peaks: levels.peak, from: range.lowerBound)
    }

    /// What the compressor multiplies each block by.
    private static func compressed(_ levels: EpisodeLevels, in range: Range<Int>, threshold: Double) -> [Float] {
        let n = range.count
        let blockTime = Double(EpisodeLevels.blockFrames) / EpisodeLevels.sampleRate
        let up = Float(1 - exp(-blockTime / attack)), down = Float(1 - exp(-blockTime / release))
        var compressor = [Float](repeating: 1, count: n + 1)
        let halfKnee = knee / 2, twiceKnee = 2 * knee, slope = 1 - 1 / ratio
        levels.weighted.withUnsafeBufferPointer { all in
            compressor.withUnsafeMutableBufferPointer { out in
                let weighted = all.baseAddress! + range.lowerBound, out = out.baseAddress!
                var envelope: Float = 0
                var i = 0
                while i < n {
                    let e = weighted[i]
                    envelope += (e - envelope) * (e > envelope ? up : down)
                    let over = -0.691 + 10 * log10(Swift.max(2 * Double(envelope), 1e-20)) - threshold   // EpisodeLevels.lufs
                    if over > -halfKnee {
                        let soft = over < halfKnee ? (over + halfKnee) * (over + halfKnee) / twiceKnee : over
                        out[i] = Float(pow(10, -soft * slope / 20))
                    }
                    i += 1
                }
                out[n] = out[n - 1]
            }
        }
        return compressor
    }

    /// `gains` times `makeup`, turned down just before and during every peak that would pass the ceiling.
    private static func limited(_ gains: [Float], makeup: Float, peaks: [Float], from: Int) -> [Float] {
        let n = gains.count - 1
        let top = Float(pow(10, ceiling / 20))
        let ahead = 4   // blocks: about 5 ms
        let release = Float(1 - exp(-Double(EpisodeLevels.blockFrames) / EpisodeLevels.sampleRate / limiterRelease))
        // What each block may be multiplied by at most, on top of its gain.
        var allowed = [Float](repeating: 1, count: n)
        var held = [Float](repeating: 1, count: n + 1)
        var out = gains
        gains.withUnsafeBufferPointer { gains in
            peaks.withUnsafeBufferPointer { peaks in
                allowed.withUnsafeMutableBufferPointer { allowed in
                    held.withUnsafeMutableBufferPointer { held in
                        out.withUnsafeMutableBufferPointer { out in
                            let gains = gains.baseAddress!, peaks = peaks.baseAddress! + from
                            let allowed = allowed.baseAddress!, held = held.baseAddress!, out = out.baseAddress!
                            var i = 0
                            while i < n {
                                let a = gains[i], b = gains[i + 1]
                                let p = peaks[i] * (b >= a ? b : a) * makeup
                                if p > top { allowed[i] = top / p }
                                i += 1
                            }
                            var last: Float = 1
                            i = 0
                            while i <= n {
                                var low: Float = 1
                                var j = i > 0 ? i - 1 : 0
                                let end = i + ahead < n - 1 ? i + ahead : (n - 1 > 0 ? n - 1 : 0)
                                while j <= end {
                                    if allowed[j] < low { low = allowed[j] }
                                    j += 1
                                }
                                let risen = last + (1 - last) * release
                                last = risen < low ? risen : low
                                held[i] = last
                                i += 1
                            }
                            // Averaging the last few turns the drop into a slope that reaches the bottom in time for the peak.
                            i = 0
                            while i <= n {
                                let first = i > ahead ? i - ahead : 0
                                var sum: Float = 0
                                var j = first
                                while j <= i {
                                    sum += held[j]
                                    j += 1
                                }
                                out[i] = gains[i] * makeup * sum / Float(i - first + 1)
                                i += 1
                            }
                        }
                    }
                }
            }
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
        // The two filters (each `y = b0·x + z1`, `z1 = b1·x − a1·y + z2`, `z2 = b2·x − a2·y`) are written out here
        // and not called once per sample: that way 25 minutes took 19 s to measure in a debug build.
        let (s0, s1, s2) = shelf.b, (sa, sb) = shelf.a, (h0, h1, h2) = highPass.b, (ha, hb) = highPass.a
        var sz1 = shelf.z1, sz2 = shelf.z2, hz1 = highPass.z1, hz2 = highPass.z2
        rest.withUnsafeBufferPointer { p in
            let p = p.baseAddress!
            var start = 0
            while start < count {
                var top: Float = 0, sum = 0.0
                var i = start
                let end = start + Self.blockFrames
                while i < end {
                    let size = p[i].magnitude
                    if size >= top { top = size }
                    let x = Double(p[i])
                    let shelved = s0 * x + sz1
                    sz1 = s1 * x - sa * shelved + sz2
                    sz2 = s2 * x - sb * shelved
                    let y = h0 * shelved + hz1
                    hz1 = h1 * shelved - ha * y + hz2
                    hz2 = h2 * shelved - hb * y
                    sum += y * y
                    i += 1
                }
                peak.append(top)
                weighted.append(Float(sum / Double(Self.blockFrames)))
                start = end
            }
        }
        (shelf.z1, shelf.z2, highPass.z1, highPass.z2) = (sz1, sz2, hz1, hz2)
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
        let count = range.count / step
        guard count > 0 else { return nil }
        var steps = [Double](repeating: 0, count: count)
        weighted.withUnsafeBufferPointer { all in
            let weighted = all.baseAddress! + range.lowerBound
            func fill(_ gains: UnsafePointer<Float>?) {
                var s = 0, j = 0
                while s < count {
                    var sum = 0.0
                    let end = j + step
                    if let gains {
                        while j < end {
                            let g = Double(gains[j] + gains[j + 1]) / 2
                            sum += Double(weighted[j]) * g * g
                            j += 1
                        }
                    } else {
                        while j < end {
                            sum += Double(weighted[j])
                            j += 1
                        }
                    }
                    steps[s] = sum / Double(step)
                    s += 1
                }
            }
            if let gains { gains.withUnsafeBufferPointer { fill($0.baseAddress) } } else { fill(nil) }
        }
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
    }
}
