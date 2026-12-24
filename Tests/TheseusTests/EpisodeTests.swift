import AVFoundation
import XCTest
@testable import Theseus

/// Podcast mode: takes, levelling and export. Offline, no microphone and no sound.
final class EpisodeTests: XCTestCase {
    private var dir: URL!

    override func setUpWithError() throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("episode-tests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: EpisodeAudio.folder(in: dir), withIntermediateDirectories: true)
    }
    override func tearDown() {
        Transcriber.fileInput = nil
        try? FileManager.default.removeItem(at: dir)
    }

    /// A take of a 1 kHz tone whose level (dB of its peak) changes over time.
    @discardableResult
    private func take(_ n: Int, seconds: Double, rate: Double = 48_000, channels: AVAudioChannelCount = 1, level: (Double) -> Double) throws -> URL {
        let url = EpisodeAudio.folder(in: dir).appendingPathComponent(String(format: "take-%02d.caf", n))
        let format = channels <= 2 ? AVAudioFormat(standardFormatWithSampleRate: rate, channels: channels)!
            : AVAudioFormat(standardFormatWithSampleRate: rate, channelLayout: AVAudioChannelLayout(layoutTag: kAudioChannelLayoutTag_DiscreteInOrder | channels)!)
        let w = try TakeWriter(url: url, sampleRate: rate, channels: channels)
        let b = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(seconds * rate))!
        b.frameLength = b.frameCapacity
        for i in 0..<Int(b.frameLength) {
            let t = Double(i) / rate
            for c in 0..<Int(channels) { b.floatChannelData![c][i] = Float(pow(10, level(t) / 20) * sin(2 * .pi * 1000 * t)) }
        }
        w.append(b)
        XCTAssertEqual(w.finish().seconds, seconds, accuracy: 0.001)
        return url
    }

    private func samples(_ s: EpisodeSource, _ cut: EpisodeSource.Cut) throws -> [Float] {
        var out: [Float] = []
        var at = cut.frames.lowerBound
        while let b = try s.read(cut, at: at, count: 10_000) {
            out += UnsafeBufferPointer(start: b.floatChannelData![0], count: Int(b.frameLength))
            at += Int(b.frameLength)
        }
        return out
    }

    func testTakesAreNumberedAndOrdered() throws {
        for n in [1, 2, 10, 100] { FileManager.default.createFile(atPath: EpisodeAudio.folder(in: dir).appendingPathComponent(String(format: "take-%02d.caf", n)).path, contents: nil) }
        FileManager.default.createFile(atPath: EpisodeAudio.folder(in: dir).appendingPathComponent("notes.caf").path, contents: nil)
        XCTAssertEqual(EpisodeAudio.takes(in: dir).map(\.lastPathComponent), ["take-01.caf", "take-02.caf", "take-10.caf", "take-100.caf"])
        XCTAssertEqual(EpisodeAudio.nextTake(in: dir).lastPathComponent, "take-101.caf")
    }

    func testATakeWithNothingInItLeavesNoFile() throws {
        let url = EpisodeAudio.nextTake(in: dir)
        let w = try TakeWriter(url: url, sampleRate: 48_000, channels: 1)
        _ = w.finish()
        XCTAssertFalse(EpisodeAudio.exists(in: dir))
    }

    /// Speech recognition may have failed for the whole session: the recording must still be there and be listed.
    @MainActor
    func testASessionWithOnlyARecordingIsKept() throws {
        let library = dir.appendingPathComponent("library")
        let folder = library.appendingPathComponent("s1")
        let s = Session.create(dir: folder, tickInterval: nil)
        try FileManager.default.createDirectory(at: EpisodeAudio.folder(in: folder), withIntermediateDirectories: true)
        try FileManager.default.moveItem(at: take(1, seconds: 1) { _ in -20 }, to: EpisodeAudio.nextTake(in: folder))
        s.close()
        XCTAssertEqual(SessionSummary.all(in: library).map(\.hasAudio), [true])

        let empty = Session.create(dir: library.appendingPathComponent("s2"), tickInterval: nil)
        empty.close()
        XCTAssertFalse(FileManager.default.fileExists(atPath: empty.dir.path), "an empty session is still tidied away")
    }

    /// BS.1770's own check: a 1 kHz tone at −23 dBFS on both channels is −23 LUFS.
    func testLoudnessMatchesTheStandard() async throws {
        try take(1, seconds: 10) { _ in -23 }
        let s = try await EpisodeSource.load(session: dir)
        XCTAssertEqual(try XCTUnwrap(s.levels.loudness(in: 0..<s.levels.peak.count)), -23, accuracy: 0.1)
    }

    func testLoudMomentsComeDownAndTheEpisodeIsOnTarget() async throws {
        try take(1, seconds: 60) { $0 >= 30 && $0 < 33 ? -14 : -32 }   // three seconds 18 dB louder
        let s = try await EpisodeSource.load(session: dir)
        let cut = s.cut(from: 0, to: s.seconds, evenLoudness: true)
        let gains = try XCTUnwrap(cut.gains)
        XCTAssertEqual(try XCTUnwrap(s.levels.loudness(in: 0..<s.levels.peak.count, gains: gains)), -16, accuracy: 0.2)
        let x = try samples(s, cut)
        func peak(_ a: Double, _ b: Double) -> Double { 20 * log10(Double(x[Int(a * 48_000)..<Int(b * 48_000)].map(abs).max()!)) }
        XCTAssertLessThanOrEqual(peak(0, 60), EpisodeLoudness.ceiling + 0.01, "no peak passes the ceiling, not even as the loud part starts")
        XCTAssertLessThan(peak(31, 32) - peak(10, 20), 10, "18 dB apart before")
        XCTAssertGreaterThan(peak(31, 32), peak(10, 20), "still the louder part")
    }

    func testSilenceIsLeftAlone() async throws {
        try take(1, seconds: 3) { _ in -200 }
        let s = try await EpisodeSource.load(session: dir)
        let x = try samples(s, s.cut(from: 0, to: 3, evenLoudness: true))
        XCTAssertTrue(x.allSatisfy { abs($0) < 0.001 })
    }

    /// Different microphones: another sample rate, one channel per person. Joined in order, and the takes untouched.
    func testJoinsTakesFromDifferentMicrophones() async throws {
        let urls = [try take(1, seconds: 2) { _ in -20 }, try take(2, seconds: 3, rate: 44_100, channels: 2) { _ in -30 }, try take(3, seconds: 1, rate: 24_000, channels: 4) { _ in -10 }]
        let before = try urls.map { try Data(contentsOf: $0) }
        let s = try await EpisodeSource.load(session: dir)
        XCTAssertEqual(s.seconds, 6, accuracy: 0.01)
        let x = try samples(s, s.cut(from: 0, to: s.seconds, evenLoudness: false))
        func peak(_ a: Double, _ b: Double) -> Double { 20 * log10(Double(x[Int(a * 48_000)..<Int(b * 48_000)].map(abs).max()!)) }
        XCTAssertEqual(peak(0.5, 1.5), -20, accuracy: 0.3)
        XCTAssertEqual(peak(2.5, 4.5), -30, accuracy: 0.3)
        XCTAssertEqual(peak(5.2, 5.8), -10, accuracy: 0.3)

        let out = dir.appendingPathComponent("e.m4a")
        try await s.export(s.cut(from: 1, to: 4.5, evenLoudness: true), to: out)
        let file = try AVAudioFile(forReading: out)
        XCTAssertEqual(Double(file.length) / file.processingFormat.sampleRate, 3.5, accuracy: 0.1)
        XCTAssertEqual(file.processingFormat.channelCount, 2)
        XCTAssertEqual(try urls.map { try Data(contentsOf: $0) }, before)
    }

    func testADamagedTakeIsLeftOutAndNamed() async throws {
        try take(1, seconds: 2) { _ in -20 }
        try Data("not audio".utf8).write(to: EpisodeAudio.nextTake(in: dir))
        let s = try await EpisodeSource.load(session: dir)
        XCTAssertEqual(s.unreadable, ["take-02.caf"])
        XCTAssertEqual(s.seconds, 2, accuracy: 0.01)
    }

    @MainActor
    func testRecorderSavesATakePerStretch() async throws {
        let input = try take(1, seconds: 20) { _ in -20 }
        let moved = dir.appendingPathComponent("input.caf")
        try FileManager.default.moveItem(at: input, to: moved)
        Transcriber.fileInput = (moved, 4)
        let r = EpisodeRecorder()
        for _ in 0..<2 {
            let problem = await r.start(in: dir)
            XCTAssertNil(problem)
            XCTAssertEqual(r.state, .recording)
            try await Task.sleep(for: .milliseconds(500))
            r.stop()
            XCTAssertEqual(r.state, .off)
        }
        let takes = EpisodeAudio.takes(in: dir)
        XCTAssertEqual(takes.count, 2)
        XCTAssertEqual(r.seconds, takes.reduce(0) { $0 + TakeWriter.length(of: $1) }, accuracy: 0.001)
        XCTAssertGreaterThan(r.seconds, 1)
    }

    /// What you hear before saving is what is saved.
    @MainActor
    func testPlayingMatchesTheExport() async throws {
        try take(1, seconds: 4) { $0 > 2 ? -10 : -30 }
        let s = try await EpisodeSource.load(session: dir)
        let cut = s.cut(from: 1, to: 3, evenLoudness: true)
        let p = EpisodePlayer()
        try p.engine.enableManualRenderingMode(.offline, format: AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 2)!, maximumFrameCount: 4800)
        try p.play(s, cut, from: 1.5)
        let b = AVAudioPCMBuffer(pcmFormat: p.engine.manualRenderingFormat, frameCapacity: 4800)!
        var heard: [Float] = []
        for _ in 0..<14 {   // stops short of the end, where the player stops itself
            try await Task.sleep(for: .milliseconds(20))   // lets the next stretch be scheduled
            _ = try p.engine.renderOffline(4800, to: b)
            heard += UnsafeBufferPointer(start: b.floatChannelData![0], count: Int(b.frameLength))
        }
        p.stop()
        let wanted = Array(try samples(s, cut).dropFirst(24_000))
        let scale = heard[1000..<60_000].map(abs).max()! / wanted[1000..<60_000].map(abs).max()!   // the mixer's pan law
        XCTAssertLessThan(zip(heard, wanted).prefix(60_000).map { abs($0 / scale - $1) }.max()!, 0.001)
    }

    func testTrimmingAndTimes() {
        XCTAssertEqual(EpisodeEditor.time(3723.46), "1:02:03.5")
        XCTAssertEqual(EpisodeEditor.time(59.96), "1:00.0")
        XCTAssertEqual(EpisodeEditor.time(59.96, tenths: false), "0:59")
        let bars = EpisodeEditor.bars([0, 0.25, 1, 0], count: 2)   // averages 0.125 and 0.5: 18 dB and 6 dB under full level
        XCTAssertEqual(bars[0], 1 - 18.06 / 48, accuracy: 0.001)
        XCTAssertEqual(bars[1], 1 - 6.02 / 48, accuracy: 0.001)
        XCTAssertEqual(RecordingStatus.recording(754).title, "Recording 12:34")
    }

    @MainActor
    func testTrimmedEndsKeepTheirOrder() async throws {
        try take(1, seconds: 10) { _ in -20 }
        let e = EpisodeEditor(EpisodeTarget(dir: dir, title: "T"))
        await e.load()
        XCTAssertEqual(e.end, 10, accuracy: 0.01)
        e.setEnd(6)
        e.setStart(20)
        XCTAssertEqual(e.start, 5, accuracy: 0.01)
        e.setEnd(-1)
        XCTAssertEqual(e.end, 6, accuracy: 0.01)
        e.setStart(-3)
        XCTAssertEqual(e.start, 0)
    }
}
