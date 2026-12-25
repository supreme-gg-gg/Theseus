import AVFoundation
import FluidAudio
import Foundation

/// An audio file on its way to a transcript: what was said, when and by whom. Everything happens on the device, and the
/// file is only read. Words and voices are found side by side, and a line is cut only once its voices are known, so two
/// people never share one.
enum Recording {
    enum Event: Sendable {
        /// Finished lines, in order.
        case lines([TimedUtterance])
        /// How much of the recording has become lines, 0...1.
        case progress(Double)
        /// The voices couldn't be told apart, so from here on the lines have no speaker.
        case noVoices(String)
    }

    static func seconds(of url: URL) throws -> Double {
        let file = try AVAudioFile(forReading: url)
        return Double(file.length) / file.processingFormat.sampleRate
    }

    /// When it was recorded, as far as the file knows: its own creation date, else the day the file was made.
    static func date(of url: URL) async -> Date? {
        let item = try? await AVURLAsset(url: url).load(.creationDate)
        let own = try? await item?.load(.dateValue)
        let made = try? url.resourceValues(forKeys: [.creationDateKey]).creationDate
        return (own ?? made).flatMap { $0 <= Date() ? $0 : nil }
    }

    /// The recording's lines, from the start. `hold` is awaited between stretches of audio, so whoever reads can pause.
    /// Stop listening to the stream to stop the work.
    static func events(from url: URL, language: SessionLanguage, speakers: Bool = true,
                       hold: @escaping @Sendable () async throws -> Void = {}) -> AsyncThrowingStream<Event, Error> {
        AsyncThrowingStream { out in
            let work = Task.detached(priority: .userInitiated) {
                do {
                    let desk = Desk(length: try seconds(of: url), speakers: speakers) { out.yield($0) }
                    let (phrases, heard) = AsyncStream<[TimedWord]>.makeStream()
                    try await withThrowingTaskGroup(of: Void.self) { group in
                        group.addTask {
                            defer { heard.finish() }
                            _ = try await Transcriber.phrases(in: url, language: language, hold: hold, onPhrase: {
                                for p in Self.phrases(of: $0, from: $1, to: $2, language) { heard.yield(p) }
                            })
                        }
                        group.addTask {
                            for await p in phrases { await desk.add(p) }
                            await desk.wordsDone()
                        }
                        if speakers {
                            group.addTask {
                                do {
                                    try await voices(in: url) { try await hold(); await desk.add($0) }
                                } catch is CancellationError {
                                    throw CancellationError()
                                } catch {
                                    try Task.checkCancellation()
                                    out.yield(.noVoices(error.localizedDescription))
                                }
                                await desk.voicesDone()
                            }
                        }
                        for try await _ in group {}   // the first that fails stops the others
                    }
                    out.finish()
                } catch {
                    out.finish(throwing: error)
                }
            }
            out.onTermination = { _ in work.cancel() }
        }
    }

    /// A result of the recognizer's as phrases of timed words: one, unless the language hands over long stretches at once
    /// (`Transcriber.longResult`). Those are cut at their pauses, as they are live.
    static func phrases(of text: AttributedString, from: Double, to: Double, _ language: SessionLanguage) -> [[TimedWord]] {
        guard language.cutsLongResults else { return [Transcriber.words(of: text, from: from, to: to)] }
        var words = Transcriber.words(of: text, from: from, to: to, apart: true)[...]
        guard to - from >= Transcriber.longResult else { return [Array(words)] }
        var out: [[TimedWord]] = []
        for p in Transcriber.cutAtPauses(text) {
            var part = Array(words.prefix { $0.end <= p.end + 0.001 })
            words = words.dropFirst(part.count)
            guard let first = part.first else { continue }
            part[0].start = min(first.end, max(first.start, p.start))   // not from the pause before it
            out.append(part)
        }
        return words.isEmpty ? out : out + [Array(words)]
    }

    /// Reads the voices from start to end. `heard` gets the odds (`Voices`) of each new stretch, in order.
    private static func voices(in url: URL, heard: @escaping @Sendable ([Float]) async throws -> Void) async throws {
        let diarizer = SortformerDiarizer()
        diarizer.initialize(models: try await SortformerModels.loadFromHuggingFace(config: .default))
        let file = try AVAudioFile(forReading: url)
        let format = file.processingFormat
        let frames = AVAudioFrameCount(format.sampleRate * 2)
        while file.framePosition < file.length {
            try Task.checkCancellation()
            guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames) else { break }
            try file.read(into: buffer, frameCount: frames)
            guard buffer.frameLength > 0, let ch = buffer.floatChannelData else { break }
            try diarizer.addAudio(Array(UnsafeBufferPointer(start: ch[0], count: Int(buffer.frameLength))), sourceSampleRate: format.sampleRate)
            if let update = try diarizer.process() { try await heard(update.chunkResult.finalizedPredictions) }
        }
        if let update = try diarizer.finalizeSession() { try await heard(update.chunkResult.finalizedPredictions) }
    }

    /// Where words and voices meet: a phrase becomes lines once the voices have been read past its end.
    private actor Desk {
        private var waiting: [[TimedWord]] = []
        private var voices = Voices()
        private var cutter = LineCutter()
        private var allWords = false, allVoices: Bool
        private let length: Double
        private let send: @Sendable (Event) -> Void

        init(length: Double, speakers: Bool, send: @escaping @Sendable (Event) -> Void) {
            self.length = max(length, 1)
            allVoices = !speakers
            self.send = send
        }

        func add(_ phrase: [TimedWord]) { if !phrase.isEmpty { waiting.append(phrase) }; cut() }
        func add(_ odds: [Float]) { voices.odds += odds; cut() }
        func wordsDone() { allWords = true; cut() }
        func voicesDone() { allVoices = true; cut() }

        private func cut() {
            let ready = allVoices ? waiting.count : waiting.firstIndex { $0.last!.end > voices.through } ?? waiting.count
            var lines = waiting[..<ready].flatMap { cutter.add($0, voices) }
            let through = waiting[..<ready].last?.last?.end
            waiting.removeFirst(ready)
            if allWords, allVoices, waiting.isEmpty { lines += cutter.finish() }
            if !lines.isEmpty { send(.lines(lines)) }
            if let through { send(.progress(min(1, through / length))) }
        }
    }
}

/// Who spoke when in a recording: for every 80 ms, how sure the model is that each of up to four voices is speaking.
/// (`SpeakerTracker`, for the microphone, keeps spans, and only the latest ones.)
struct Voices: Sendable {
    static let count = 4, frame = 0.08
    /// `count` numbers for each frame, from the start of the recording.
    var odds: [Float] = []
    /// Seconds of the recording covered so far.
    var through: Double { Double(odds.count / Self.count) * Self.frame }

    /// How much of a stretch each voice was speaking, 0...1. All zero where nothing was read.
    func share(from: Double, to: Double) -> [Double] {
        let first = max(0, Int(from / Self.frame)), last = min(odds.count / Self.count, max(first + 1, Int((to / Self.frame).rounded(.up))))
        guard first < last else { return [Double](repeating: 0, count: Self.count) }
        return (0..<Self.count).map { v in
            (first..<last).reduce(0) { $0 + Double(odds[$1 * Self.count + v]) } / Double(last - first)
        }
    }
}

/// Cuts a recording's words into lines: a new one at a pause, when one gets long (`Transcriber.merge`), and wherever the
/// voice changes, also in the middle of what the recognizer gave as one sentence.
struct LineCutter {
    private var open: TimedUtterance?
    private var voice: Int?

    /// One phrase of the recognizer's, with the voices read at least up to its end. Returns the lines that are now finished.
    mutating func add(_ words: [TimedWord], _ voices: Voices) -> [TimedUtterance] {
        guard !words.isEmpty else { return [] }
        let who = voices.odds.isEmpty ? words.map { _ in nil } : Self.speakers(of: words, voices, after: voice).map(Optional.some)
        voice = who.last ?? nil
        var out: [TimedUtterance] = []
        var from = 0
        for i in 1...words.count where i == words.count || who[i] != who[from] {
            let part = TimedUtterance(text: Words.join(words[from..<i].map(\.text)), start: words[from].start, end: words[i - 1].end,
                                      speaker: who[from].map { "Speaker \($0 + 1)" })
            var joined = Transcriber.merge([open, part].compactMap { $0 })
            open = joined.removeLast()
            out += joined
            from = i
        }
        return out
    }

    mutating func finish() -> [TimedUtterance] {
        defer { open = nil }
        return open.map { [$0] } ?? []
    }

    /// What a change of voice has to outweigh, in seconds of clear speech: next to nothing after a sentence, more inside
    /// one. Word times are up to a fifth of a second out, so without this a turn takes a word or two of the other's along.
    /// Measured on a 35-minute debate against its published transcript: of the lines at a change of speaker, 86% were
    /// right, against 35% when lines were cut first and then given a speaker.
    private static let afterSentence = 0.05, afterComma = 0.2, insideSentence = 0.4

    /// The voice of each word: the likeliest way through the phrase, given what each change costs.
    private static func speakers(of words: [TimedWord], _ voices: Voices, after last: Int?) -> [Int] {
        let all = 0..<Voices.count
        var cost = all.map { last == nil || $0 == last ? 0 : afterSentence }
        var cameFrom: [[Int]] = []
        for (i, w) in words.enumerated() {
            if i > 0 {
                let mark = words[i - 1].text.last ?? " "
                let change = mark.endsSentence ? afterSentence : ",-…，、；：".contains(mark) ? afterComma : insideSentence
                let from = all.map { v in all.min { cost[$0] + ($0 == v ? 0 : change) < cost[$1] + ($1 == v ? 0 : change) }! }
                cost = all.map { cost[from[$0]] + (from[$0] == $0 ? 0 : change) }
                cameFrom.append(from)
            }
            // A long word is mostly the pause after it, so it doesn't count for more.
            let share = voices.share(from: w.start, to: w.end), weight = min(0.5, max(0.1, w.end - w.start))
            cost = all.map { cost[$0] - share[$0] * weight }
        }
        var path = [all.min { cost[$0] < cost[$1] }!]
        for from in cameFrom.reversed() { path.append(from[path.last!]) }
        return path.reversed()
    }
}
