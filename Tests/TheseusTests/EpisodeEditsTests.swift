import AVFoundation
import Speech
import XCTest
@testable import Theseus

/// Suggest Edits: the rules that check Claude's answers, where a cut's ends are put, cuts in the middle of an episode,
/// and the waveform's levels. Offline: Claude is a stand-in, and "speech" is bursts of a tone.
final class EpisodeEditsTests: XCTestCase {
    private var dir: URL!

    override func setUpWithError() throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("episode-edits-tests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: EpisodeAudio.folder(in: dir), withIntermediateDirectories: true)
    }
    override func tearDown() {
        ClaudeClient.standIn = nil
        try? FileManager.default.removeItem(at: dir)
    }

    /// A take of a 1 kHz tone whose level (dB of its peak) changes over time.
    @discardableResult
    private func take(_ n: Int = 1, seconds: Double, level: (Double) -> Double) throws -> URL {
        let url = EpisodeAudio.folder(in: dir).appendingPathComponent(String(format: "take-%02d.caf", n))
        let w = try TakeWriter(url: url, sampleRate: 48_000, channels: 1)
        let b = AVAudioPCMBuffer(pcmFormat: AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 1)!, frameCapacity: AVAudioFrameCount(seconds * 48_000))!
        b.frameLength = b.frameCapacity
        for i in 0..<Int(b.frameLength) {
            let t = Double(i) / 48_000
            b.floatChannelData![0][i] = Float(pow(10, level(t) / 20) * sin(2 * .pi * 1000 * t))
        }
        w.append(b)
        _ = w.finish()
        return url
    }

    private func samples(_ s: EpisodeSource, _ cut: EpisodeSource.Cut) throws -> [Float] {
        var out: [Float] = []
        var at = cut.frames.lowerBound
        while let b = try s.read(cut, at: at, count: 10_000) {
            out += UnsafeBufferPointer(start: b.floatChannelData![0], count: Int(b.frameLength))
            at = cut.advanced(at, by: Int(b.frameLength))
        }
        return out
    }

    private func dB(_ x: ArraySlice<Float>) -> Double { 20 * log10(Double(x.map(abs).max() ?? 0) + 1e-12) }

    // MARK: Someone who says "so what I think", stops, and says "what I think we should" (made-up times)

    /// When each word is really heard, and the pause after "think".
    private let heard: [(String, Double, Double)] = [
        ("So", 0.50, 0.70), ("what", 0.75, 1.00), ("I", 1.02, 1.15), ("think", 1.18, 1.50),
        ("what", 2.20, 2.45), ("I", 2.47, 2.60), ("think", 2.63, 2.95), ("we", 2.97, 3.10), ("should.", 3.12, 3.50),
    ]
    /// What a recognizer makes of it: times that run on from word to word, the first "think" over before its sound
    /// is, and the pause inside the second "what".
    private let words: [TimedWord] = [
        TimedWord(text: "So", start: 0.44, end: 0.72), TimedWord(text: "what", start: 0.72, end: 1.02), TimedWord(text: "I", start: 1.02, end: 1.14),
        TimedWord(text: "think", start: 1.14, end: 1.38), TimedWord(text: "what", start: 1.38, end: 2.46), TimedWord(text: "I", start: 2.46, end: 2.62),
        TimedWord(text: "think", start: 2.62, end: 2.96), TimedWord(text: "we", start: 2.96, end: 3.12), TimedWord(text: "should.", start: 3.12, end: 3.50),
    ]

    private func talk() async throws -> EpisodeSource {
        try take(seconds: 4) { t in self.heard.contains { t >= $0.1 && t < $0.2 } ? -20 : -200 }
        return try await EpisodeSource.load(session: dir)
    }

    private func isHeard(_ t: Double) -> Bool { heard.contains { t >= $0.1 - 0.001 && t < $0.2 + 0.001 } }

    func testACutsEndsAreInTheQuietBeforeAWord() async throws {
        let quiet = EpisodeQuiet(try await talk().levels)
        let start = quiet.edge(between: words[0], and: words[1], keeping: .first), end = quiet.edge(between: words[3], and: words[4], keeping: .second)
        XCTAssertTrue(start > 0.70 && start < 0.75, "in the short gap before the first cut word, not at the recognizer's 0.72 blindly: \(start)")
        XCTAssertTrue(end > 2.05 && end < 2.20, "at the end of the pause, just before the restart is heard, not at the recognizer's 1.38: \(end)")
        XCTAssertFalse(isHeard(start) || isHeard(end), "never inside a word")
        XCTAssertEqual(quiet.pause(between: words[3], and: words[4]), 0.70, accuracy: 0.03)
        XCTAssertEqual(quiet.pause(between: words[4], and: words[5]), 0, "the pause before a word isn't also taken for one after it")
        XCTAssertEqual(quiet.pause(between: words[1], and: words[2]), 0, "a gap of 20 ms is no pause")
    }

    func testWordsThatRunTogetherAreCutAtTheirQuietestMoment() {
        // No silence at all: the level only dips for a moment, 30 ms after the time the recognizer gives.
        var peaks = [Float](repeating: 0.2, count: 3000)
        for i in 1520..<1530 { peaks[i] = 0.05 }
        let quiet = EpisodeQuiet(peaks: peaks)
        let t = 2.0
        let a = TimedWord(text: "a", start: 1.7, end: t), b = TimedWord(text: "b", start: t, end: 2.3)
        XCTAssertEqual(quiet.edge(between: a, and: b, keeping: .first), 1525.0 * 64 / 48_000, accuracy: 0.012)
        XCTAssertEqual(quiet.edge(between: a, and: b, keeping: .second), 1525.0 * 64 / 48_000, accuracy: 0.012)
        XCTAssertNil(quiet.gap(between: a, and: b))
    }

    func testWithNoPauseAnEdgeStaysOutOfTheWordThatIsKept() {
        // Words that run together, with a dip of 30 ms that starts 60 ms after the recognizer's time: it may be the
        // true end of the first word, or a consonant inside the second.
        var peaks = [Float](repeating: 0.2, count: 3000)
        for i in 1545..<1568 { peaks[i] = 0.0005 }   // 2.06 s to 2.09 s
        let quiet = EpisodeQuiet(peaks: peaks)
        let t = 2.0
        let a = TimedWord(text: "a", start: 1.7, end: t), b = TimedWord(text: "b", start: t, end: 2.3)
        XCTAssertNotNil(quiet.gap(between: a, and: b))
        let cutSecond = quiet.edge(between: a, and: b, keeping: .first), keptSecond = quiet.edge(between: a, and: b, keeping: .second)
        XCTAssertTrue(cutSecond > 2.06 && cutSecond < 2.09, "the second word is cut anyway, so the dip is used: \(cutSecond)")
        XCTAssertTrue(keptSecond > 1.94 && keptSecond < 2.04, "the second word stays, so the edge keeps to the recognizer's time: \(keptSecond)")
    }

    func testAWordDrawnOutBeforeThePauseIsCutWithIt() {
        // "…that the, (pause) the main…": the recognizer ends the first "the" at 1.86 s, but it is heard until 2.15 s,
        // and the half second of silence after it sits inside the second "the", which is heard from 2.66 s.
        func quiet(soundAgainAt again: Double) -> EpisodeQuiet {
            var peaks = [Float](repeating: 0.2, count: 3000)
            for i in Int(2.15 * 750)..<Int(again * 750) { peaks[i] = 0.0005 }
            return EpisodeQuiet(peaks: peaks)
        }
        let a = TimedWord(text: "the,", start: 1.62, end: 1.86), b = TimedWord(text: "the", start: 1.86, end: 2.82)
        let end = quiet(soundAgainAt: 2.66).edge(between: a, and: b, keeping: .second)
        XCTAssertTrue(end > 2.55 && end < 2.66, "after the pause, so the broken-off word goes too: \(end)")
        XCTAssertEqual(quiet(soundAgainAt: 2.66).pause(between: a, and: b), 0.51, accuracy: 0.03)
        // With no time left for the second word after the pause, it may have been said before it: it stays whole.
        let unsure = quiet(soundAgainAt: 2.78).edge(between: a, and: b, keeping: .second)
        XCTAssertTrue(unsure > 1.78 && unsure < 1.92, "\(unsure)")
    }

    func testRoomNoiseIsQuietAndASoftConsonantIsNot() {
        // Talk at −14 dB, a room at −60 dB, and a consonant at −40 dB that starts the second word.
        var peaks = [Float](repeating: 0.001, count: 6000)
        for i in 0..<2250 { peaks[i] = 0.2 }
        for i in 2700..<2775 { peaks[i] = 0.01 }   // 3.6 s to 3.7 s
        for i in 2775..<6000 { peaks[i] = 0.2 }
        let quiet = EpisodeQuiet(peaks: peaks)
        let edge = quiet.edge(between: TimedWord(text: "a", start: 2.5, end: 3.0), and: TimedWord(text: "b", start: 3.0, end: 4.0), keeping: .second)
        XCTAssertTrue(edge > 3.0 && edge < 3.6, "before the soft start of the word, which is kept whole: \(edge)")
    }

    // MARK: The rules that check an answer

    private func sentence(_ text: String) -> (words: [TimedWord], lines: [Range<Int>]) {
        let w = text.split(separator: " ").enumerated().map { TimedWord(text: String($1), start: Double($0) * 0.3, end: Double($0 + 1) * 0.3) }
        return (w, EditRules.lines(w, pauseBefore: { _ in 0 }).ranges)
    }

    private func proposal(_ line: Int, _ remove: String, _ then: String) -> EditFinder.Proposal {
        EditFinder.Proposal(line: line, remove: remove, then: then, why: "")
    }

    func testAnAnswerMustMatchTheTranscriptWordForWord() {
        let (w, lines) = sentence("Well, the reason that the, the reason that we left was money. It was never about the people there. We said so at the time, we said so in public.")
        XCTAssertEqual(lines, [0..<12, 12..<19, 19..<30])
        func check(_ p: EditFinder.Proposal) -> (kept: [ClosedRange<Int>], why: EditRules.Drop?) {
            let c = EditRules.check([p], words: w, lines: lines)
            return (c.kept, c.dropped.first?.why)
        }
        XCTAssertEqual(check(proposal(1, "the reason that the,", "the reason that we left")).kept, [1...4])
        XCTAssertEqual(check(proposal(1, "The reason (0.8s) that the", "the reason that we")).kept, [1...4], "capitals, punctuation and pause marks don't count")
        XCTAssertEqual(check(proposal(2, "the reason that the", "the reason that we")).kept, [1...4], "one line out is still found")
        XCTAssertEqual(check(proposal(3, "the reason that the", "the reason that we")).why, .notThere, "the right words on the wrong line")
        XCTAssertEqual(check(proposal(1, "the reason why the", "the reason that we")).why, .notThere, "words that weren't said")
        XCTAssertEqual(check(proposal(1, "the reason that the", "we left was money")).why, .notFollowed, "the restart must come straight after the cut")
        XCTAssertEqual(check(proposal(1, "the reason that the", "")).why, .notFollowed)
        XCTAssertEqual(check(proposal(9, "the reason that the", "the reason that we")).why, .noLine)
        XCTAssertEqual(check(proposal(1, "the,", "the reason that we")).why, .tooShort, "one repeated word is left alone")
        XCTAssertEqual(check(proposal(2, "It was never about the people there.", "We said so at")).why, .noRestart, "a sentence that isn't said again is never cut")
        XCTAssertEqual(check(proposal(1, "that we left was", "money. It was never")).why, .noRestart)
    }

    func testCutsComeBackInOrderAndApart() {
        let (w, lines) = sentence("I went to, I went to the shop and then, and then I, and then I came home.")
        let c = EditRules.check([proposal(1, "and then I,", "and then I came"), proposal(1, "I went to,", "I went to the"), proposal(1, "and then,", "and then I, and")],
                                words: w, lines: lines)
        XCTAssertEqual(c.kept, [0...2, 8...9], "sorted by place; the third touches the second, so one of them goes")
        XCTAssertEqual(c.dropped.map(\.why), [.overlaps])
        let twice = EditRules.check([proposal(1, "I went to,", "I went to the"), proposal(1, "I went to", "I went to the shop")], words: w, lines: lines)
        XCTAssertEqual(twice.kept, [0...2])
        XCTAssertTrue(twice.dropped.isEmpty, "the same cut from two parts of the transcript is one cut")
    }

    func testOnlyAPhraseThatStartsAgainCounts() {
        XCTAssertTrue(EditRules.startsAgain(removed: ["what", "i", "think"], after: ["what", "i", "think", "we", "should"]))
        XCTAssertTrue(EditRules.startsAgain(removed: ["so", "the", "gov"], after: ["the", "government", "has"]), "a word broken off partway")
        XCTAssertTrue(EditRules.startsAgain(removed: ["i", "went", "to"], after: ["we", "went", "to", "the", "shop"]))
        XCTAssertFalse(EditRules.startsAgain(removed: ["on", "tuesday"], after: ["sorry", "on", "wednesday", "we", "met"]), "a correction")
        XCTAssertFalse(EditRules.startsAgain(removed: ["it", "was", "cold"], after: ["we", "stayed", "in", "and", "it", "rained", "and", "it", "was", "cold"]),
                       "the same words much later are not a restart")
        XCTAssertFalse(EditRules.startsAgain(removed: ["very"], after: ["very", "big"]))
    }

    func testSmallWordsShowARestartOnlyWhereBothBegin() {
        XCTAssertTrue(EditRules.startsAgain(removed: ["and", "i", "was"], after: ["and", "i", "was", "late", "again"]))
        XCTAssertTrue(EditRules.startsAgain(removed: ["and", "the"], after: ["um", "and", "the", "river", "rose"]), "a filler first is still the start")
        XCTAssertFalse(EditRules.startsAgain(removed: ["the", "bridge", "that", "we", "crossed", "and", "the"], after: ["second", "road", "is", "slower", "and", "the", "first"]),
                       "'and the' comes round again in any talk")
        XCTAssertTrue(EditRules.startsAgain(removed: ["we", "saw", "the", "numbers", "and", "the"], after: ["we", "saw", "the", "numbers", "fall"]),
                      "words that mean something count anywhere")
    }

    func testAPhraseSaidTwiceIsNotAFalseStart() {
        let (said, lines) = sentence("Okay, here we go. Here we, here we go with the first question.")
        let twice = EditRules.check([proposal(1, "Here we,", "here we go with")], words: said, lines: lines)
        XCTAssertEqual(twice.dropped.map(\.why), [.saidAlready], "the whole phrase came just before: it is being repeated")
        XCTAssertTrue(twice.kept.isEmpty)
        let (once, lines2) = sentence("We have an hour. Here we, here we go with the first question.")
        XCTAssertEqual(EditRules.check([proposal(1, "Here we,", "here we go with")], words: once, lines: lines2).kept, [4...5], "the same words as a real false start")
        XCTAssertFalse(EditRules.saidAlready(removed: ["the", "reason", "that", "the"], before: ["well"], after: ["the", "reason", "that", "we", "left"]))
        XCTAssertFalse(EditRules.saidAlready(removed: ["here", "we"], before: ["okay", "here", "we", "are"], after: ["here", "we", "go"]),
                       "what was said before has to be the phrase as it is finished")
    }

    func testARetakeMustSayItAgain() {
        let first = "so the second thing i wanted to raise is the cost of of the whole hmm let me start that again".split(separator: " ").map(String.init)
        XCTAssertTrue(EditRules.startsAgain(removed: first, after: "so the second thing i wanted to raise is the cost of upkeep".split(separator: " ").map(String.init)))
        XCTAssertFalse(EditRules.startsAgain(removed: first, after: "anyway the cost of the new bridge is what worries me most of all".split(separator: " ").map(String.init)),
                       "two words in common are enough for a few words, not for two sentences")
    }

    func testALongPassageIsNeverCut() {
        let passage = (0..<70).map { "word\($0)" }.joined(separator: " ")
        let (w, lines) = sentence(passage + " " + passage + " and on.")
        let c = EditRules.check([proposal(1, passage, "word0 word1 word2")], words: w, lines: lines)
        XCTAssertEqual(c.dropped.map(\.why), [.tooLong])
    }

    func testTheTranscriptForClaudeHasLinesAndPauses() {
        let w = [TimedWord(text: "One", start: 0, end: 1), TimedWord(text: "two.", start: 1, end: 2), TimedWord(text: "Three", start: 2, end: 3),
                 TimedWord(text: "–", start: 3, end: 3.1), TimedWord(text: "four", start: 3.1, end: 4)]
        let tidy = EditRules.tidied(w)
        XCTAssertEqual(tidy.map(\.text), ["One", "two.", "Three–", "four"], "a dash alone is no word")
        let lines = EditRules.lines(tidy, pauseBefore: { [0, 0, 2.5, 0.6][$0] })
        XCTAssertEqual(lines.text, "1: One two.\n2: (2.5s) Three– (0.6s) four")
        XCTAssertEqual(lines.ranges, [0..<2, 2..<4])
        XCTAssertEqual(lines.text(1..<2), "2: (2.5s) Three– (0.6s) four", "a part keeps its line numbers")
    }

    func testALongTranscriptGoesInPartsThatOverlap() {
        let lines = (0..<100).map { ($0 * 20)..<(($0 + 1) * 20) }   // 100 lines of 20 words
        XCTAssertEqual(EditRules.parts(Array(lines.prefix(50))), [0..<50], "up to 1,200 words and a bit: one call")
        XCTAssertEqual(EditRules.parts(lines), [0..<60, 52..<100], "each part starts 8 lines back, and a short rest joins the last")
        XCTAssertEqual(EditRules.parts(lines, words: 400, overlap: 5).first, 0..<20)
        XCTAssertEqual(EditRules.parts([]), [])
    }

    /// The recognizer's own times, word by word.
    func testWordsKeepTheTimesTheRecognizerGives() {
        func part(_ text: String, _ from: Double, _ to: Double) -> AttributedString {
            var s = AttributedString(text)
            s.audioTimeRange = CMTimeRange(start: CMTime(seconds: from, preferredTimescale: 600), end: CMTime(seconds: to, preferredTimescale: 600))
            return s
        }
        let text = part("So ", 1.0, 1.2) + part("what I", 1.2, 1.8) + AttributedString(" think") + part("ing", 2.0, 2.2) + part(" it.", 2.2, 2.5)
        let w = Transcriber.words(of: text, from: 1.0, to: 2.4)
        XCTAssertEqual(w.map(\.text), ["So", "what", "I", "thinking", "it."])
        XCTAssertEqual(w[0].start, 1.0, accuracy: 0.01)
        XCTAssertEqual(w[1].end, 1.68, accuracy: 0.01, "two words with one time share it by their length")
        XCTAssertEqual(w[3].end, 2.2, accuracy: 0.01, "a word in two pieces is one word")
        XCTAssertEqual(w[4].end, 2.4, accuracy: 0.01, "never past the end of the phrase")
        XCTAssertNil(w[0].confidence, "the recognizer said nothing about it")

        var unsure = part("too ", 3.0, 3.2), sure = part("creatively", 3.2, 3.9)
        unsure.transcriptionConfidence = 0.2
        sure.transcriptionConfidence = 0.9
        let heard = Transcriber.words(of: unsure + sure, from: 3.0, to: 3.9)
        XCTAssertEqual(heard.map(\.confidence), [0.2, 0.9], "how sure it was of each word is kept")
        XCTAssertEqual(EditRules.tidied(heard + [TimedWord(text: "–", start: 3.9, end: 4, confidence: 0.1)]).last?.confidence, 0.1)
    }

    // MARK: The finder, with a stand-in for Claude

    func testTheFinderKeepsWhatHoldsAndDropsTheRest() async throws {
        let source = try await talk()
        var sent = ""
        ClaudeClient.standIn = { body in
            sent = String(describing: body["messages"] ?? "")
            XCTAssertEqual(body["model"] as? String, "claude-opus-5-5")
            XCTAssertNil(body["tools"], "no web search: the transcript is all it gets")
            return StandInClaude.json(#"""
            {"edits": [{"line": 1, "remove": "what I think", "then": "what I think we should.", "why": "starts again"},
                       {"line": 1, "remove": "we should.", "then": "and so on", "why": "made up"},
                       {"line": 1, "remove": "So", "then": "what I think", "why": "one word"}]}
            """#, model: "claude-opus-5-5")
        }
        let found = try await EditFinder.find(in: source, words: words)
        XCTAssertTrue(sent.contains("1: So what I think (0.7s) what I think we should."), sent)
        XCTAssertEqual(found.suggestions.count, 1)
        let s = try XCTUnwrap(found.suggestions.first)
        XCTAssertEqual(s.removed, "what I think")
        XCTAssertEqual(s.then, "what I think we should.")
        XCTAssertEqual(s.before, "So", "the words before it, to show it in its sentence")
        XCTAssertTrue(s.start > 0.70 && s.start < 0.75 && s.end > 2.05 && s.end < 2.20, "\(s.start) to \(s.end)")
        XCTAssertEqual(found.dropped.map(\.why), [.notFollowed, .tooShort])
        XCTAssertGreaterThan(found.usage.cost, 0)

        // Cutting it leaves "So" and, after the same short gap, the second "what I think we should".
        let x = try samples(source, source.cut(from: 0, to: source.seconds, removing: [s.start...s.end], evenLoudness: false))
        XCTAssertEqual(Double(x.count) / 48_000, 4 - s.seconds, accuracy: 0.001)
        let join = Int(s.start * 48_000)
        XCTAssertLessThan(dB(x[(join - 100)..<(join + 100)]), -100, "the join is in silence")
        XCTAssertEqual(dB(x[(join + 2400)..<(join + 4800)]), -20, accuracy: 0.5, "and the restart follows whole")
    }

    func testAnAnswerThatCantBeReadIsAnErrorNotACut() async throws {
        let source = try await talk()
        ClaudeClient.standIn = { _ in StandInClaude.json("Here are the edits you asked for", model: "claude-opus-5-5") }
        do {
            _ = try await EditFinder.find(in: source, words: words)
            XCTFail("should have thrown")
        } catch let e as LLMError { XCTAssertEqual(e.kind, .format) }
    }

    // MARK: Cuts in the middle of an episode

    func testWhatIsLeftOfAnEpisode() {
        typealias Cut = EpisodeSource.Cut
        XCTAssertEqual(Cut.pieces(of: 0..<100, without: []), [0..<100])
        XCTAssertEqual(Cut.pieces(of: 10..<100, without: [60..<70, 20..<30]), [10..<20, 30..<60, 70..<100], "in any order")
        XCTAssertEqual(Cut.pieces(of: 10..<100, without: [0..<20, 25..<40, 35..<50, 90..<200]), [20..<25, 50..<90], "overlapping, and past the ends")
        XCTAssertEqual(Cut.pieces(of: 10..<100, without: [0..<200]), [])
        let cut = Cut(frames: 0..<100, removed: [20..<30, 60..<70])
        XCTAssertEqual(cut.count, 80)
        XCTAssertEqual(cut.advanced(0, by: 15), 15)
        XCTAssertEqual(cut.advanced(15, by: 5), 30, "at a cut, playing is already on its other side")
        XCTAssertEqual(cut.advanced(15, by: 40), 75)
        XCTAssertEqual(cut.advanced(25, by: 0), 30)
        XCTAssertEqual(cut.advanced(0, by: 80), 100)
        XCTAssertEqual(cut.played(from: 15, to: 65), 35)
    }

    func testCutStretchesAreLeftOutAndTheJoinsDontClick() async throws {
        // Quiet talk with two loud stretches that are cut: 2 s to 3 s, and 6 s to 6.5 s.
        try take(seconds: 10) { ($0 >= 2 && $0 < 3) || ($0 >= 6 && $0 < 6.5) ? -6 : -30 }
        let s = try await EpisodeSource.load(session: dir)
        let cut = s.cut(from: 1, to: 9, removing: [6...6.5, 2...3], evenLoudness: false)
        XCTAssertEqual(cut.kept, [48_000..<96_000, 144_000..<288_000, 312_000..<432_000])
        let x = try samples(s, cut)
        XCTAssertEqual(x.count, 48_000 * 13 / 2)
        XCTAssertLessThan(dB(x[...]), -29, "nothing of the loud stretches is left")
        for join in [48_000, 192_000] {
            XCTAssertLessThan(abs(x[join - 1]), 0.0001)
            XCTAssertLessThan(abs(x[join]), 0.0001)
            XCTAssertEqual(dB(x[(join - 4800)..<(join - 480)]), -30, accuracy: 0.2, "10 ms fades, and nothing else changed")
            XCTAssertEqual(dB(x[(join + 480)..<(join + 4800)]), -30, accuracy: 0.2)
        }

        // The same without cuts is the trim alone, sample for sample.
        let plain = try samples(s, s.cut(from: 1, to: 9, evenLoudness: false))
        XCTAssertEqual(plain.count, 8 * 48_000)
        XCTAssertEqual(Array(plain[0..<48_000 - 480]), Array(x[0..<48_000 - 480]))
        XCTAssertEqual(try samples(s, s.cut(from: 1, to: 9, removing: [], evenLoudness: true)), try samples(s, s.cut(from: 1, to: 9, evenLoudness: true)))

        let out = dir.appendingPathComponent("e.m4a")
        try await s.export(cut, to: out)
        let file = try AVAudioFile(forReading: out)
        XCTAssertEqual(Double(file.length) / file.processingFormat.sampleRate, 6.5, accuracy: 0.1, "the episode is shorter by what was cut")
    }

    func testLoudnessIsWorkedOutOnWhatIsLeft() async throws {
        try take(seconds: 60) { $0 >= 30 && $0 < 33 ? -14 : -32 }   // three seconds 18 dB louder, which are cut
        let s = try await EpisodeSource.load(session: dir)
        let whole = try XCTUnwrap(s.cut(from: 0, to: 60, evenLoudness: true).gains)
        let cut = s.cut(from: 0, to: 60, removing: [29.9...33.1], evenLoudness: true)
        let gains = try XCTUnwrap(cut.gains)
        XCTAssertLessThan(gains.max()! / gains.min()!, 1.02, "nothing loud is left, so nothing is turned down")
        XCTAssertGreaterThan(whole.max()! / whole.min()!, 2)
        let x = try samples(s, cut)
        var levels = EpisodeLevels()
        x.withUnsafeBufferPointer { levels.add($0) }
        levels.finish()
        XCTAssertEqual(try XCTUnwrap(levels.loudness(in: 0..<levels.peak.count)), -16, accuracy: 0.2, "what is saved is on target")
        let join = Int(29.9 * 48_000)
        XCTAssertEqual(dB(x[(join - 9600)..<(join - 960)]), dB(x[(join + 960)..<(join + 9600)]), accuracy: 0.1, "as loud after the join as before it")
    }

    /// What you hear before saving is what is saved, with the cut stepped over.
    @MainActor
    func testPlayingStepsOverACut() async throws {
        try take(seconds: 6) { $0 >= 2 && $0 < 3 ? -6 : $0 < 2 ? -30 : -20 }
        let s = try await EpisodeSource.load(session: dir)
        let cut = s.cut(from: 0, to: 6, removing: [2...3], evenLoudness: true)
        let p = EpisodePlayer()
        var position = 0.0
        p.onPosition = { position = $0 }
        try p.engine.enableManualRenderingMode(.offline, format: AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 2)!, maximumFrameCount: 4800)
        try p.play(s, cut, from: 1.5, to: 4)
        let b = AVAudioPCMBuffer(pcmFormat: p.engine.manualRenderingFormat, frameCapacity: 4800)!
        var heard: [Float] = []
        for _ in 0..<40 where p.isPlaying {
            try await Task.sleep(for: .milliseconds(30))   // lets the next stretch be scheduled, and the place be reported
            guard p.isPlaying else { break }
            _ = try p.engine.renderOffline(4800, to: b)
            heard += UnsafeBufferPointer(start: b.floatChannelData![0], count: Int(b.frameLength))
        }
        XCTAssertFalse(p.isPlaying, "it stops by itself at the end of the stretch")
        XCTAssertEqual(position, 4, accuracy: 0.11, "the place it reports is in the recording, past the cut")
        let wanted = Array(try samples(s, cut).dropFirst(72_000).prefix(72_000))   // 1.5 s to 2 s, then 3 s to 4 s
        let scale = heard[1000..<20_000].map(abs).max()! / wanted[1000..<20_000].map(abs).max()!   // the mixer's pan law
        XCTAssertLessThan(zip(heard, wanted).map { abs($0 / scale - $1) }.max()!, 0.001)
        XCTAssertLessThan(dB(heard[72_000...].prefix(4800)), -80, "and nothing after it")
    }

    // MARK: The waveform

    func testTheWaveformShowsWhatEveningOutDoes() async throws {
        // A fixed scale: full level is the top, −24 dB is half-way, −48 dB and under is nothing.
        XCTAssertEqual(EpisodeEditor.bars([1, 1, 1, 1], count: 2), [1, 1])
        XCTAssertEqual(EpisodeEditor.bars([0.063, 0.063], count: 1)[0], 0.5, accuracy: 0.01)
        XCTAssertEqual(EpisodeEditor.bars([0.001, 0], count: 2), [0, 0])
        XCTAssertEqual(EpisodeEditor.bars([0.063, 0.063], gains: [2, 2], count: 1)[0], 0.5 + 6.02 / 48, accuracy: 0.01, "twice as loud is 6 dB up")

        try take(seconds: 60) { $0 >= 30 && $0 < 36 ? -14 : -32 }   // six seconds 18 dB louder
        let s = try await EpisodeSource.load(session: dir)
        let n = s.levels.peak.count
        let off = EpisodeEditor.bars(s.levels.peak, gains: s.cut(from: 0, to: 60, evenLoudness: false).blockGains(count: n), count: 60)
        let on = EpisodeEditor.bars(s.levels.peak, gains: s.cut(from: 0, to: 60, evenLoudness: true).blockGains(count: n), count: 60)
        XCTAssertEqual(off, EpisodeEditor.bars(s.levels.peak, count: 60), "off: the recording as it is")
        XCTAssertEqual(off[10], 1 - 32 / 48, accuracy: 0.01)
        XCTAssertEqual(off[32] - off[10], 18 / 48, accuracy: 0.01)
        XCTAssertGreaterThan(on[10], off[10] + 0.2, "the whole episode comes up to the level podcast apps expect")
        XCTAssertLessThan(on[32] - on[10], (off[32] - off[10]) * 0.6, "and the loud stretch stands out less")
        XCTAssertGreaterThan(on[32], on[10], "but is still the louder part")

        // Trimmed away or cut out: drawn as recorded, since none of it is saved.
        let cut = s.cut(from: 5, to: 60, removing: [40...50], evenLoudness: true).blockGains(count: n)
        XCTAssertEqual(cut[750 * 2], 1)
        XCTAssertEqual(cut[750 * 45], 1)
        XCTAssertGreaterThan(cut[750 * 20], 2)
    }

    // MARK: Play buttons

    /// A suggestion's play button works out the loudness for the few seconds it plays, not for the whole episode
    /// again: that took seconds on a long recording, and the button seemed dead. What is heard is still what the
    /// episode will sound like once the cut is made.
    func testAPlaceIsHeardBothWaysWithoutWorkingOutTheWholeEpisode() async throws {
        // Quiet talk, one loud second just before the stretch to cut, and another loud one much later.
        try take(seconds: 60) { ($0 >= 19 && $0 < 20) || ($0 >= 40 && $0 < 41) ? -8 : -28 }
        let s = try await EpisodeSource.load(session: dir)
        func heard(_ cut: EpisodeSource.Cut, from: Double, to: Double) throws -> [Float] {
            var out: [Float] = []
            var at = cut.advanced(Int(from * 48_000), by: 0)
            let last = Int(to * 48_000)
            while at < last, let b = try s.read(cut, at: at, count: min(10_000, cut.played(from: at, to: last))) {
                out += UnsafeBufferPointer(start: b.floatChannelData![0], count: Int(b.frameLength))
                at = cut.advanced(at, by: Int(b.frameLength))
            }
            return out
        }
        for already in [[], [30.0...31.0]] {   // nothing cut yet, and with another cut made
            let whole = s.cut(from: 0, to: 60, removing: already, evenLoudness: true)
            let made = s.cut(from: 0, to: 60, removing: already + [20...22], evenLoudness: true)   // once it is cut
            let others = already.map(s.frames)
            let join = s.part(of: whole, removing: others + [s.frames(20...22)], from: 17 * 48_000, to: 25 * 48_000)
            XCTAssertEqual(join.setting, whole.setting, "what the episode settled on is kept")
            XCTAssertLessThan(try XCTUnwrap(join.gains).count, 20 * 750, "and only these seconds are worked out")
            let a = try heard(made, from: 17, to: 25), b = try heard(join, from: 17, to: 25)
            XCTAssertEqual(a.count, 6 * 48_000)
            XCTAssertEqual(b.count, a.count, "the stretch is stepped over")
            // All but the last 10 ms, where what is played fades out.
            XCTAssertLessThan(zip(a, b).dropLast(480).map { abs($0 - $1) }.max()!, 0.004, "the same sound, the turned-down second and the join included")
            XCTAssertEqual(b.last, 0, "it ends without a click")
            XCTAssertEqual(b[3 * 48_000 - 1], 0, "faded out at the join")
            XCTAssertEqual(b[3 * 48_000], 0, "and in again")

            // And once it is cut, the same place as it was recorded, its two seconds back in.
            let original = s.part(of: made, removing: others, from: 17 * 48_000, to: 25 * 48_000)
            let c = try heard(whole, from: 17, to: 25), d = try heard(original, from: 17, to: 25)
            XCTAssertEqual(d.count, 8 * 48_000, "nothing is stepped over")
            XCTAssertEqual(d.count, c.count)
            XCTAssertLessThan(zip(c, d).dropLast(480).map { abs($0 - $1) }.max()!, 0.004, "the same sound as before it was cut")
        }
        let asRecorded = s.cut(from: 0, to: 60, evenLoudness: false)
        let plain = s.part(of: asRecorded, removing: [s.frames(20...22)], from: 17 * 48_000, to: 25 * 48_000)
        XCTAssertNil(plain.gains, "with the loudness left alone it is left alone here too")
        XCTAssertEqual(try heard(plain, from: 17, to: 25).count, 6 * 48_000)
        XCTAssertEqual(s.part(of: asRecorded, removing: [0..<2_880_000], from: 17 * 48_000, to: 25 * 48_000).count, 0, "everything left out plays nothing")
    }

    /// A press shows on the button before the sound is ready, a second press takes it back, and a press straight
    /// after a change waits for the new loudness instead of doing nothing.
    @MainActor
    func testAPlayButtonAnswersAtOnceAndNoPressIsLost() async throws {
        try take(seconds: 30) { _ in -20 }
        SavedEdits(takes: SavedEdits.takes(in: dir), suggestions: [
            EditSuggestion(id: "1", start: 10, end: 11, removed: "what I think", then: "what I think we should"),
            EditSuggestion(id: "2", start: 20, end: 21.5, removed: "and then", then: "and then we left"),
        ], model: "claude-opus-5-5", cost: 0).save(in: dir)
        let editor = EpisodeEditor(EpisodeTarget(dir: dir, title: "T"))
        await editor.load()
        try editor.player.engine.enableManualRenderingMode(.offline, format: AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 2)!, maximumFrameCount: 4800)
        func sounds() async throws -> Bool {
            for _ in 0..<300 where !editor.player.isPlaying { try await Task.sleep(for: .milliseconds(10)) }
            return editor.player.isPlaying
        }
        let one = editor.suggestions[0], two = editor.suggestions[1]
        let b = AVAudioPCMBuffer(pcmFormat: editor.player.engine.manualRenderingFormat, frameCapacity: 4800)!
        /// Lets what is playing play to its end, a tenth of a second at a time, and says how long that took and
        /// whether the playhead was seen between `through`. The player looks every tenth of a real second, so the
        /// length is a few tenths over.
        func playOut(_ version: EpisodeEditor.Playing, through: ClosedRange<Double> = 10.05...10.95) async throws -> (seconds: Double, passed: Bool) {
            var seconds = 0.0, passed = false
            while editor.playing == version, editor.player.isPlaying, seconds < 30 {
                _ = try editor.player.engine.renderOffline(4800, to: b)
                seconds += 0.1
                try await Task.sleep(for: .milliseconds(30))   // the next stretch is scheduled, the playhead reported
                if through.contains(editor.position) { passed = true }
            }
            return (seconds, passed)
        }

        editor.listen(to: one, .withCut)
        XCTAssertEqual(editor.playing, .withCut("1"), "its button shows Stop from the press on")
        XCTAssertEqual(editor.focused, "1", "and the suggestion is the one being looked at")
        let itSounds = try await sounds()
        XCTAssertTrue(itSounds)
        _ = try editor.player.engine.renderOffline(4800, to: b)
        try await Task.sleep(for: .milliseconds(250))
        XCTAssertEqual(editor.position, 7.1, accuracy: 0.05, "the playhead shows where it is playing")
        editor.listen(to: two, .original)   // another one while the first plays
        XCTAssertEqual(editor.playing, .original("2"))
        XCTAssertEqual(editor.focused, "2")
        let theOtherSounds = try await sounds()
        XCTAssertTrue(theOtherSounds)
        editor.togglePlay()         // the play button, or Space, stops whatever is playing
        XCTAssertNil(editor.playing)
        XCTAssertNil(editor.listening)
        XCTAssertFalse(editor.player.isPlaying)
        XCTAssertEqual(editor.position, 17, accuracy: 0.001, "and the playhead is back just before the suggestion")

        editor.listen(to: one, .original)
        editor.listen(to: one, .original)   // pressed again before any sound: taken back, not started twice
        try await Task.sleep(for: .milliseconds(300))
        XCTAssertNil(editor.playing)
        XCTAssertFalse(editor.player.isPlaying)

        // The place as recorded, 3 s either side of its 1 s, and then the same without it.
        editor.listen(to: one, .original)
        XCTAssertEqual(editor.playing, .original("1"))
        XCTAssertEqual(editor.listening, .original)
        let originalSounds = try await sounds()
        XCTAssertTrue(originalSounds)
        let asRecorded = try await playOut(.original("1"))
        XCTAssertEqual(asRecorded.seconds, 7.2, accuracy: 0.4, "3 s, the second that would go, 3 s")
        XCTAssertTrue(asRecorded.passed, "the playhead runs through the stretch")
        XCTAssertNil(editor.playing, "it stops by itself, and nothing follows")
        XCTAssertNil(editor.listening)
        XCTAssertEqual(editor.position, 7, accuracy: 0.001, "the playhead is back where the listening began")
        editor.listen(to: one, .withCut)
        XCTAssertEqual(editor.listening, .withCut)
        let withCutSounds = try await sounds()
        XCTAssertTrue(withCutSounds)
        let without = try await playOut(.withCut("1"))
        XCTAssertEqual(without.seconds, 6.2, accuracy: 0.4, "the same seconds with the second left out")
        XCTAssertFalse(without.passed, "the playhead jumps the stretch")
        XCTAssertNil(editor.playing)
        XCTAssertNil(editor.listening)
        XCTAssertEqual(editor.position, 7, accuracy: 0.001)

        editor.focus(nil)
        editor.seek(0)

        editor.setCut(one, true)    // the loudness has to be worked out again
        editor.togglePlay()
        XCTAssertEqual(editor.playing, .episode, "Pause shows while it is")
        let playsAfterACut = try await sounds()
        XCTAssertTrue(playsAfterACut, "and the press is not lost")
        editor.setCut(two, true)    // a change stops what is playing: it is no longer what will be saved
        XCTAssertNil(editor.playing)
        XCTAssertFalse(editor.player.isPlaying)

        editor.listen(to: one, .original)   // a suggestion that is cut can still be heard as it was recorded
        let cutSounds = try await sounds()
        XCTAssertTrue(cutSounds)
        let back = try await playOut(.original("1"))
        XCTAssertEqual(back.seconds, 7.2, accuracy: 0.4, "its second is played, though the episode leaves it out")
        XCTAssertTrue(back.passed)

        editor.setStart(1); editor.setStart(2); editor.setCut(two, false); editor.evenLoudness = false
        editor.togglePlay()         // after several changes in a row, the last state is what plays
        let playsAfterMany = try await sounds()
        XCTAssertTrue(playsAfterMany)
        XCTAssertEqual(editor.episodeLength, 27, accuracy: 0.001)
        editor.seek(15)             // a click on the waveform while playing carries on from there
        XCTAssertEqual(editor.playing, .episode)
        let playsFromThere = try await sounds()
        XCTAssertTrue(playsFromThere)
        editor.togglePlay()
        XCTAssertNil(editor.playing)
        XCTAssertEqual(editor.position, 15, accuracy: 0.001)

        editor.togglePlay()
        editor.close()              // the sheet closed before the sound came
        try await Task.sleep(for: .milliseconds(300))
        XCTAssertNil(editor.playing)
        XCTAssertFalse(editor.player.isPlaying)
    }

    /// The waveform shows any part of the recording, and the playhead is never left inside a stretch that is cut.
    @MainActor
    func testTheWaveformZoomsAndThePlayheadKeepsOutOfCuts() async throws {
        try take(seconds: 60) { _ in -20 }
        SavedEdits(takes: SavedEdits.takes(in: dir), suggestions: [
            EditSuggestion(id: "1", start: 10, end: 11, removed: "what I think", then: "what I think we should"),
            EditSuggestion(id: "2", start: 20, end: 21.5, removed: "and then", then: "and then we left", before: "we packed"),
        ], accepted: ["2"], model: "claude-opus-5-5", cost: 0).save(in: dir)
        SavedWords.save("so here is what I think what I think we should".split(separator: " ").enumerated().map {
            TimedWord(text: String($1), start: 8.5 + Double($0) * 0.5, end: 9 + Double($0) * 0.5)
        }, in: dir)
        let editor = EpisodeEditor(EpisodeTarget(dir: dir, title: "T"))
        await editor.load()
        XCTAssertEqual(editor.visible, 0...60, "the whole recording to begin with")
        XCTAssertFalse(editor.isZoomed)
        XCTAssertEqual(editor.bars.count, EpisodeEditor.barCount)
        XCTAssertEqual(editor.words.count, 11)

        editor.focus("1")
        XCTAssertEqual(editor.focused, "1")
        XCTAssertEqual(editor.visible.lowerBound, 6, accuracy: 0.001, "the suggestion, the 3 s played either side and a little more")
        XCTAssertEqual(editor.visible.upperBound, 15, accuracy: 0.001)
        XCTAssertEqual(editor.position, 7, accuracy: 0.001, "the playhead is where listening starts")
        XCTAssertTrue(editor.wordsFit)
        XCTAssertEqual(editor.talk(around: editor.suggestions[0]).before, "so here is", "saved without the words before it: found by their times")
        XCTAssertEqual(editor.talk(around: editor.suggestions[1]).before, "we packed")
        editor.context = 10
        XCTAssertEqual(editor.visible.upperBound - editor.visible.lowerBound, 23, accuracy: 0.001)
        editor.context = 3

        editor.zoom(by: 2)
        XCTAssertEqual(editor.visible.upperBound - editor.visible.lowerBound, 4.5, accuracy: 0.001)
        XCTAssertEqual(editor.visible.lowerBound, 6.5, accuracy: 0.001, "around the playhead, which stays where it is on screen")
        editor.zoom(by: 1000)
        XCTAssertEqual(editor.visible.upperBound - editor.visible.lowerBound, EpisodeEditor.closest, accuracy: 0.001, "no closer than this")
        editor.scroll(by: 10)
        XCTAssertEqual(editor.visible.lowerBound, 16.5, accuracy: 0.6)
        editor.scroll(by: 1000)
        XCTAssertEqual(editor.visible.upperBound, 60, accuracy: 0.001, "never past the end")
        editor.zoom(by: 0.5, around: 59)
        XCTAssertEqual(editor.visible.upperBound, 60, accuracy: 0.001)
        editor.showFocused()
        XCTAssertEqual(editor.visible.lowerBound, 6, accuracy: 0.001)
        try await Task.sleep(for: .milliseconds(200))
        XCTAssertEqual(editor.barsWindow, editor.visible, "the level is drawn again for what shows")
        editor.showWholeEpisode()
        XCTAssertEqual(editor.visible, 0...60)
        XCTAssertFalse(editor.wordsFit)
        editor.seek(40)
        editor.choose("1")          // a click on the row that is already chosen
        XCTAssertEqual(editor.focused, "1")
        XCTAssertEqual(editor.visible.lowerBound, 6, accuracy: 0.001, "the waveform comes back to it")
        XCTAssertEqual(editor.visible.upperBound, 15, accuracy: 0.001)
        XCTAssertEqual(editor.position, 40, accuracy: 0.001, "and the playhead stays where it was put")
        editor.choose("2")          // a click on another row chooses it
        XCTAssertEqual(editor.focused, "2")
        editor.choose("1")
        XCTAssertEqual(editor.position, 7, accuracy: 0.001)
        editor.showWholeEpisode()

        editor.seek(20.5)           // a click inside what is cut
        XCTAssertEqual(editor.position, 21.5, accuracy: 0.001, "goes to where the talk carries on")
        editor.nudge(by: -0.1)      // the left arrow
        XCTAssertEqual(editor.position, 20, accuracy: 0.001, "back over the cut, not into it")
        editor.nudge(by: 0.1)
        XCTAssertEqual(editor.position, 21.5, accuracy: 0.001, "and forwards over it")
        editor.nudge(by: 1)
        XCTAssertEqual(editor.position, 22.5, accuracy: 0.001)
        editor.seek(10.5)           // inside one that is only suggested: it is still in the episode
        XCTAssertEqual(editor.position, 10.5, accuracy: 0.001)
        editor.setCut(editor.suggestions[0], true)
        XCTAssertEqual(editor.position, 11, accuracy: 0.001, "once it is cut the playhead is out of it")

        editor.focusNext()
        XCTAssertEqual(editor.focused, "2")
        editor.focusNext()
        XCTAssertEqual(editor.focused, "2", "the last one stays")
        editor.focusNext(by: -1)
        XCTAssertEqual(editor.focused, "1")
        editor.focus(nil)
        editor.focusNext()
        XCTAssertEqual(editor.focused, "1", "with none chosen, the first")
        editor.focus("9")
        XCTAssertNil(editor.focused)
    }

    /// Either edge of the chosen suggestion can be moved, a word at a time or freely, and put back. What is cut,
    /// what the words show and what is saved all follow.
    @MainActor
    func testACutsEdgesCanBeMovedAndPutBack() async throws {
        let source = try await talk()
        let quiet = EpisodeQuiet(source.levels)
        let suggested = try XCTUnwrap(EditFinder.suggestion(id: "1", 1...3, words: words, quiet: quiet, length: 4))
        let later = EditSuggestion(id: "2", start: 3.3, end: 3.6, removed: "should.", then: "")
        SavedEdits(takes: SavedEdits.takes(in: dir), suggestions: [suggested, later], accepted: ["1"], model: "claude-opus-5-5", cost: 0).save(in: dir)
        SavedWords.save(words, in: dir)
        let editor = EpisodeEditor(EpisodeTarget(dir: dir, title: "T"))
        await editor.load()
        editor.stepEdge(.end, by: 1)
        XCTAssertNil(editor.suggestions[0].adjusted, "nothing moves until a suggestion is chosen")
        editor.focus("1")
        XCTAssertEqual(editor.talk(around: editor.suggestions[0]).removed, "what I think")
        let length = editor.episodeLength

        editor.stepEdge(.end, by: 1)        // a word more
        var s = editor.suggestions[0]
        XCTAssertEqual(s.range.upperBound, quiet.edge(between: words[4], and: words[5], keeping: .second), accuracy: 0.001, "to the quiet before the next word")
        XCTAssertEqual(s.range.lowerBound, suggested.start, accuracy: 0.001)
        XCTAssertEqual(s.start, suggested.start, "what was suggested is kept")
        XCTAssertEqual(s.end, suggested.end)
        XCTAssertEqual(editor.talk(around: s).removed, "what I think what", "the words follow the edges")
        XCTAssertEqual(editor.talk(around: s).before, "So")
        XCTAssertEqual(editor.talk(around: s).after, "I think we should.")
        XCTAssertEqual(editor.episodeLength, length - (s.range.upperBound - suggested.end), accuracy: 0.001, "it is cut, so the episode is shorter")
        XCTAssertEqual(editor.removed, [s.range, later.range].filter { $0 == s.range }, "and the export leaves out the stretch as it is now")
        XCTAssertEqual(SavedEdits.load(in: dir)?.suggestions.first?.adjusted, s.adjusted, "saved with the choice")

        // The sheet opened again: the moved edges are still there.
        let again = EpisodeEditor(EpisodeTarget(dir: dir, title: "T"))
        await again.load()
        XCTAssertEqual(again.suggestions[0].range, s.range)
        XCTAssertEqual(again.episodeLength, editor.episodeLength, accuracy: 0.001)
        let cut = source.cut(from: 0, to: 4, removing: again.removed, evenLoudness: false)
        XCTAssertEqual(Double(cut.count) / 48_000, again.episodeLength, accuracy: 0.001, "what is saved is as long as the sheet says")

        editor.stepEdge(.start, by: 1)      // and a word less at the front
        s = editor.suggestions[0]
        XCTAssertEqual(s.range.lowerBound, quiet.edge(between: words[1], and: words[2], keeping: .first), accuracy: 0.001)
        XCTAssertEqual(editor.talk(around: s).removed, "I think what")
        editor.stepEdge(.start, by: -1)
        editor.stepEdge(.end, by: -1)
        XCTAssertNil(editor.suggestions[0].adjusted, "back where it was suggested is not adjusted")
        for _ in 0..<6 { editor.stepEdge(.start, by: 1) }
        XCTAssertEqual(editor.talk(around: editor.suggestions[0]).removed, "think", "the steps stop while a word is still left between the edges")
        editor.resetEdges()
        XCTAssertEqual(editor.episodeLength, length, accuracy: 0.001)

        editor.moveEdge(.end, to: 2.52, snap: 0.08)     // a drag that ends near a word's start settles before it
        XCTAssertEqual(editor.suggestions[0].range.upperBound, quiet.edge(between: words[4], and: words[5], keeping: .second), accuracy: 0.001)
        editor.moveEdge(.end, to: 2.80, snap: 0.02)     // and away from one it stays where it was put
        XCTAssertEqual(editor.suggestions[0].range.upperBound, 2.80, accuracy: 0.001)
        editor.moveEdge(.end, to: 0.2)                  // never past the other edge
        XCTAssertEqual(editor.suggestions[0].range.upperBound, suggested.start + EpisodeEditor.shortestCut, accuracy: 0.001)
        editor.moveEdge(.end, to: 3.9)                  // nor into the next suggestion
        XCTAssertEqual(editor.suggestions[0].range.upperBound, 3.3 - EpisodeEditor.apart, accuracy: 0.001)
        editor.moveEdge(.start, to: -1)
        XCTAssertEqual(editor.suggestions[0].range.lowerBound, 0, accuracy: 0.001)
        editor.edgesMoved()
        XCTAssertEqual(SavedEdits.load(in: dir)?.suggestions.first?.range, 0...(3.3 - EpisodeEditor.apart))

        editor.resetEdges()
        XCTAssertNil(editor.suggestions[0].adjusted)
        XCTAssertEqual(editor.suggestions[0].range, suggested.start...suggested.end)
        XCTAssertEqual(editor.talk(around: editor.suggestions[0]).removed, "what I think")
        XCTAssertEqual(editor.episodeLength, length, accuracy: 0.001)
        XCTAssertNil(SavedEdits.load(in: dir)?.suggestions.first?.adjusted)

        // One that is only suggested: moving its edges changes nothing in the episode until it is cut.
        editor.focus("2")
        editor.moveEdge(.start, to: 3.2)
        XCTAssertEqual(editor.episodeLength, length, accuracy: 0.001)
        editor.setCut(editor.suggestions[1], true)
        XCTAssertEqual(editor.episodeLength, length - 0.4, accuracy: 0.001)

        // A file from before edges could be moved opens as it was suggested.
        let old = #"{"id": "1", "start": 2, "end": 3.5, "removed": "what I think", "then": "what I think we"}"#
        XCTAssertEqual(try JSONDecoder().decode(EditSuggestion.self, from: Data(old.utf8)).range, 2...3.5)
    }

    /// Without the recording's words, an edge steps from one pause to the next.
    @MainActor
    func testWithoutWordsAnEdgeGoesFromPauseToPause() async throws {
        _ = try await talk()
        SavedEdits(takes: SavedEdits.takes(in: dir), suggestions: [EditSuggestion(id: "1", start: 0.72, end: 2.1, removed: "what I think", then: "what I think we")],
                   model: "claude-opus-5-5", cost: 0).save(in: dir)
        let editor = EpisodeEditor(EpisodeTarget(dir: dir, title: "T"))
        await editor.load()
        editor.focus("1")
        editor.stepEdge(.end, by: 1)
        XCTAssertEqual(editor.suggestions[0].range.upperBound, 3.75, accuracy: 0.05, "the silence after the last word")
        editor.stepEdge(.end, by: -1)
        XCTAssertEqual(editor.suggestions[0].range.upperBound, 1.85, accuracy: 0.05, "the pause where the speaker broke off")
        XCTAssertEqual(editor.talk(around: editor.suggestions[0]).removed, "what I think", "with no words to go by, the text stays as suggested")
    }

    // MARK: What is kept beside the session

    func testSuggestionsAreKeptUntilTheTakesChange() async throws {
        try take(seconds: 10) { _ in -20 }
        XCTAssertNil(SavedEdits.load(in: dir))
        let saved = SavedEdits(takes: SavedEdits.takes(in: dir), suggestions: [
            EditSuggestion(id: "1", start: 2, end: 3.5, removed: "what I think", then: "what I think we should"),
            EditSuggestion(id: "2", start: 6, end: 7, removed: "and then", then: "and then we left"),
        ], accepted: ["2"], model: "claude-opus-5-5", cost: 0.05)
        saved.save(in: dir)
        XCTAssertEqual(SavedEdits.load(in: dir), saved)
        XCTAssertEqual(EpisodeAudio.takes(in: dir).count, 1, "it is not taken for a take")

        // The recording's words are kept the same way, and so is a file from before they had a confidence.
        XCTAssertNil(SavedWords.load(in: dir))
        let words = [TimedWord(text: "what", start: 2, end: 2.4, confidence: 0.4), TimedWord(text: "I", start: 2.4, end: 2.5)]
        SavedWords.save(words, in: dir)
        XCTAssertEqual(SavedWords.load(in: dir), words)
        XCTAssertEqual(EpisodeAudio.takes(in: dir).count, 1)
        let plain = try JSONDecoder().decode([TimedWord].self, from: Data(#"[{"text": "what", "start": 2, "end": 2.4}]"#.utf8))
        XCTAssertNil(plain[0].confidence)

        // A file saved by version 1.0, before a suggestion kept the words before it.
        let old = #"{"takes": [], "suggestions": [{"id": "1", "start": 2, "end": 3.5, "removed": "what I think", "then": "what I think we"}], "accepted": ["1"], "model": "claude-opus-5-5", "cost": 0.05}"#
        let opened = try JSONDecoder().decode(SavedEdits.self, from: Data(old.utf8))
        XCTAssertEqual(opened.suggestions.first?.removed, "what I think")
        XCTAssertNil(opened.suggestions.first?.before)

        // Opening the sheet again shows them, with the choices made, and calls nothing.
        ClaudeClient.standIn = { _ in XCTFail("nothing is sent until Suggest Edits is pressed"); throw StandInClaude.offline }
        let editor = await EpisodeEditor(EpisodeTarget(dir: dir, title: "T"))
        await editor.load()
        await MainActor.run {
            XCTAssertEqual(editor.finding, .found)
            XCTAssertEqual(editor.suggestions.map(\.id), ["1", "2"])
            XCTAssertEqual(editor.accepted, ["2"])
            XCTAssertEqual(editor.episodeLength, 9, accuracy: 0.001)
            editor.setCut(editor.suggestions[0], true)
            XCTAssertEqual(editor.episodeLength, 7.5, accuracy: 0.001)
            editor.setStart(3)   // a trim that takes part of a cut with it
            XCTAssertEqual(editor.episodeLength, 5.5, accuracy: 0.001)
            editor.setCut(editor.suggestions[1], false)
        }
        XCTAssertEqual(SavedEdits.load(in: dir)?.accepted, ["1"])

        // Recorded some more: the old suggestions are about another episode.
        try take(2, seconds: 1) { _ in -20 }
        XCTAssertNil(SavedEdits.load(in: dir))
        XCTAssertNil(SavedWords.load(in: dir))
        let later = await EpisodeEditor(EpisodeTarget(dir: dir, title: "T"))
        await later.load()
        await MainActor.run {
            XCTAssertEqual(later.finding, .notAsked)
            XCTAssertTrue(later.suggestions.isEmpty)
        }
    }

    @MainActor
    func testWithoutAKeyNothingIsTranscribedOrSent() async throws {
        try take(seconds: 3) { _ in -20 }
        ClaudeClient.standIn = { _ in XCTFail("no call without a key"); throw StandInClaude.offline }
        let editor = EpisodeEditor(EpisodeTarget(dir: dir, title: "T"))
        XCTAssertEqual(editor.finding, .notAsked)
        await editor.load()
        XCTAssertEqual(editor.finding, .notAsked, "nothing happens until it is asked for")
        editor.suggestEdits()
        for _ in 0..<100 where editor.finding.isBusy { try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertEqual(editor.finding, .needsKey)
        XCTAssertFalse(FileManager.default.fileExists(atPath: SavedEdits.url(in: dir).path))
    }
}
