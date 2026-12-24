import Foundation

// Suggest Edits (podcast mode): after recording, find the places where a speaker breaks off and starts the same thing
// again, and offer to cut the failed attempt. Nothing else is ever offered: cutting something good is much worse than
// leaving a false start in.
//
// The recording is transcribed on this Mac with a time for every word. Only that text goes to Claude (the card model),
// which names the words to cut and the words where the speaker starts again. `EditRules` then checks every answer
// against the transcript and drops what doesn't hold, and `EpisodeQuiet` moves both ends of a cut into the quiet
// before a word, so that no kept word is touched. Nothing is cut until someone presses Cut.

// MARK: - A suggestion

/// One stretch the finder offers to cut.
struct EditSuggestion: Codable, Identifiable, Equatable, Sendable {
    var id: String
    /// The stretch to cut, in seconds of the joined recording. Both ends are in the quiet just before a word.
    var start: Double
    var end: Double
    /// The words that would go, and the words that come after them.
    var removed: String
    var then: String
    /// The words just before the cut, so that a row can show the cut in its sentence. Not in suggestions saved
    /// before this was added.
    var before: String? = nil
    /// Where its edges were moved to by hand. nil while they are as suggested; `start` and `end` stay what was
    /// suggested, so that it can be put back.
    var adjusted: Edges? = nil

    struct Edges: Codable, Equatable, Sendable {
        var start: Double
        var end: Double
    }

    var seconds: Double { end - start }
    /// The stretch it takes out of the recording: as suggested, or as adjusted.
    var range: ClosedRange<Double> {
        let from = adjusted?.start ?? start
        return from...max(from, adjusted?.end ?? end)
    }
}

/// What Suggest Edits found for a session and which of it was accepted, kept beside the takes so that opening the
/// sheet again doesn't transcribe and pay a second time. It only holds for the takes it was made from.
struct SavedEdits: Codable, Equatable {
    /// Name and size of each take when the suggestions were made.
    var takes: [String]
    var suggestions: [EditSuggestion]
    var accepted: [String] = []
    var model: String? = nil
    var cost: Double? = nil

    static func url(in session: URL) -> URL { EpisodeAudio.folder(in: session).appendingPathComponent("suggested-edits.json") }

    static func takes(in session: URL) -> [String] {
        EpisodeAudio.takes(in: session).map { url in
            let size = (try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0
            return "\(url.lastPathComponent) \(size)"
        }
    }

    /// nil when there is none, it can't be read, or the takes have changed since (a session that was continued).
    static func load(in session: URL) -> SavedEdits? {
        guard let data = try? Data(contentsOf: url(in: session)), let saved = try? JSONDecoder().decode(SavedEdits.self, from: data),
              saved.takes == takes(in: session) else { return nil }
        return saved
    }

    func save(in session: URL) {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try? encoder.encode(self).write(to: Self.url(in: session), options: .atomic)
    }
}

/// The recording's words with their times, kept beside the takes once it has been transcribed, so that the waveform
/// can show them. Like the suggestions, it only holds for the takes it was made from.
struct SavedWords: Codable, Equatable {
    var takes: [String]
    var words: [TimedWord]

    static func url(in session: URL) -> URL { EpisodeAudio.folder(in: session).appendingPathComponent("words.json") }

    static func load(in session: URL) -> [TimedWord]? {
        guard let data = try? Data(contentsOf: url(in: session)), let saved = try? JSONDecoder().decode(SavedWords.self, from: data),
              saved.takes == SavedEdits.takes(in: session) else { return nil }
        return saved.words
    }

    static func save(_ words: [TimedWord], in session: URL) {
        try? JSONEncoder().encode(SavedWords(takes: SavedEdits.takes(in: session), words: words)).write(to: url(in: session), options: .atomic)
    }
}

// MARK: - The finder

enum EditFinder {
    /// The card model: accuracy matters more than cost here, as for cards. Not the model set in Settings.
    static let model = EngineConfig.defaultResearchModel
    /// How many parts of a long transcript are with Claude at the same time.
    static let atOnce = 3

    static let system = """
    You help edit a recorded conversation into a podcast episode. You are given its transcript, or a part of it, made \
    by speech recognition, as numbered lines. (0.8s) marks a silence of that length. The recognizer mishears some words, guesses \
    the punctuation, and doesn't say who is speaking.

    Find the false starts: places where a speaker begins to say something, breaks off partway, and at once starts it \
    again, this time carrying on. Cutting the broken-off attempt must leave everything the speaker meant, in their own \
    words, and a listener must not be able to tell that anything is gone.

    A retake is the same thing on a larger scale: a speaker gets a sentence or two into a point, stumbles or loses the \
    thread, stops with a sentence left unfinished, and makes the same point again from the top. It counts only when \
    the first attempt is broken off like that, and the second covers what the first one said, so that the first can \
    go without loss. A finished sentence that the speaker then puts another way is not a retake: both are part of the \
    talk. Words meant for the editor and not for the listener (an apology for the stumble, or saying that this part \
    will be redone or taken out) are a sign of a retake and go with the cut. So does any hesitation between the two \
    attempts: what is left must begin cleanly with the restart.

    Read every line with the same care. Short false starts in the middle of a sentence are as much wanted as retakes.

    For each false start give:
    - line: the number of the line where the broken-off attempt begins.
    - remove: the whole broken-off attempt, from its first word, copied from the transcript word for word. Only the \
    words to cut: stop before the word where the speaker starts again. When the restart says the attempt's opening \
    words again, begin the cut at the first of those words, so that a joining word before them that isn't said \
    again ("but", "so", "because") stays.
    - then: the next six words or so, copied word for word, beginning with the first word after the cut. This is where \
    the speaker starts again.
    - why: a few words on how you know the speaker broke off and started again.

    Suggest a cut only when you are sure. A cut that removes something the speaker meant to say is far worse than a \
    false start left in. Most talk has no false starts, and an empty list is a good answer.

    Never suggest:
    - Filler and hesitation: "um", "you know", "I mean", "like", or one repeated word ("the, the", "I, I think").
    - A pause, however long.
    - Repetition for emphasis or rhythm: "it's very, very big", "no, no, no", "we tried, and we tried again", or \
    several phrases built the same way one after another.
    - A correction of a fact or a word, which is part of the talk: "on Tuesday, sorry, Wednesday", "about ten, maybe twelve".
    - A tangent, an aside, a joke, or a thought the speaker drops and doesn't take up again. With no restart there is \
    nothing to join.
    - A place where someone else cuts in, or where one person repeats another's words. That is conversation.
    - Anything where the two attempts could be two separate points, or where the recognizer may simply have misheard.

    The restart must come straight after the words you remove, and must begin the same phrase again, usually with the \
    same words.
    """

    static let schema: [String: Any] = [
        "type": "object",
        "properties": [
            "edits": [
                "type": "array",
                "items": [
                    "type": "object",
                    "properties": [
                        "line": ["type": "integer"],
                        "remove": ["type": "string"],
                        "then": ["type": "string"],
                        "why": ["type": "string"],
                    ] as [String: Any],
                    "required": ["line", "remove", "then", "why"],
                    "additionalProperties": false,
                ] as [String: Any],
            ] as [String: Any],
        ] as [String: Any],
        "required": ["edits"],
        "additionalProperties": false,
    ]

    /// What the model answers for one false start. Tolerant: every field optional.
    struct Proposal: Decodable, Equatable, Sendable {
        var line: Int?
        var remove: String?
        var then: String?
        var why: String?
    }

    struct Reply: Decodable { var edits: [Proposal]? }

    struct Found: Sendable {
        var suggestions: [EditSuggestion] = []
        /// What the model proposed and the rules dropped, with the reason.
        var dropped: [(proposal: Proposal, why: EditRules.Drop)] = []
        var words: [TimedWord] = []
        /// The transcript as the model saw it.
        var transcript = ""
        var usage = Usage()
        var model = EditFinder.model
    }

    /// Transcribes the episode on this Mac, asks the model for false starts and checks its answers.
    /// `words`: a transcript made earlier, to skip transcribing. `heard` goes from 0 to 1 while transcribing; `asking`
    /// is called once the text is about to be sent.
    static func find(in source: EpisodeSource, words given: [TimedWord]? = nil,
                     heard: @escaping @Sendable (Double) -> Void = { _ in },
                     asking: @escaping @Sendable () -> Void = {}) async throws -> Found {
        let heardWords: [TimedWord]
        if let given { heardWords = given } else { heardWords = try await source.words(progress: heard) }
        let words = EditRules.tidied(heardWords)
        var found = Found(words: words)
        let quiet = EpisodeQuiet(source.levels)
        let lines = EditRules.lines(words, pauseBefore: { i in i > 0 ? quiet.pause(between: words[i - 1], and: words[i]) : 0 })
        found.transcript = lines.text
        guard words.count >= 4 else { return found }   // nothing to restart in
        try Task.checkCancellation()
        asking()

        // A long transcript goes in parts, a few at a time: read whole, the short false starts in the middle get missed.
        let parts = EditRules.parts(lines.ranges)
        var replies = [[Proposal]](repeating: [], count: parts.count)
        try await withThrowingTaskGroup(of: (Int, [Proposal], Usage, String).self) { group in
            var next = 0
            func add() {
                guard next < parts.count else { return }
                let n = next, text = lines.text(parts[n])
                next += 1
                group.addTask {
                    let (data, usage, model) = try await ClaudeClient(model: Self.model).structured(
                        system: system, input: .task("Transcript:\n\(text)\n\nList the false starts."), schema: schema, effort: .high, fallback: false)
                    guard let reply = try? JSONDecoder().decode(Reply.self, from: data) else {
                        throw LLMError(kind: .format, message: "Claude’s answer couldn’t be read.", usage: usage, model: model)
                    }
                    return (n, reply.edits ?? [], usage, model)
                }
            }
            for _ in 0..<atOnce { add() }
            for try await (n, edits, usage, model) in group {
                replies[n] = edits
                found.usage = found.usage + usage
                found.model = model
                add()
            }
        }

        let checked = EditRules.check(replies.flatMap { $0 }, words: words, lines: lines.ranges)
        found.dropped = checked.dropped
        for (n, range) in checked.kept.enumerated() {
            guard let s = suggestion(id: "\(n + 1)", range, words: words, quiet: quiet, length: source.seconds) else { continue }
            found.suggestions.append(s)
        }
        return found
    }

    /// The cut for words `range`: from the quiet before its first word to the quiet before the word after its last.
    /// nil when that leaves nothing worth cutting.
    static func suggestion(id: String, _ range: ClosedRange<Int>, words: [TimedWord], quiet: EpisodeQuiet, length: Double) -> EditSuggestion? {
        guard range.upperBound + 1 < words.count else { return nil }
        let start = range.lowerBound == 0 ? 0 : quiet.edge(between: words[range.lowerBound - 1], and: words[range.lowerBound], keeping: .first)
        let end = min(length, quiet.edge(between: words[range.upperBound], and: words[range.upperBound + 1], keeping: .second))
        guard end - start >= 0.15 else { return nil }
        let after = words[(range.upperBound + 1)...].prefix(8).map(\.text).joined(separator: " ")
        let before = words[max(0, range.lowerBound - 8)..<range.lowerBound].map(\.text).joined(separator: " ")
        return EditSuggestion(id: id, start: start, end: end, removed: words[range].map(\.text).joined(separator: " "), then: after,
                              before: before.isEmpty ? nil : before)
    }
}

// MARK: - The rules in code

/// What must hold for a proposed cut whatever the model says. Anything that fails is dropped, never repaired.
enum EditRules {
    /// One repeated word is a stammer, and telling it from emphasis is a guess.
    static let minWords = 2
    /// A false start is short and a retake is a sentence or two. Longer than this is a passage, and a passage is never
    /// cut on a suggestion.
    static let maxWords = 60, maxSeconds = 30.0
    /// A cut of more words than this is a retake, and has to show more of itself in what follows (`startsAgain`).
    static let falseStartWords = 12

    enum Drop: String, Sendable {
        case noLine = "no such line"
        case notThere = "the words to remove aren’t on that line"
        case notFollowed = "what comes after them isn’t what the answer says"
        case tooShort = "one word"
        case tooLong = "too long for a false start"
        case noRestart = "what follows doesn’t start the same phrase again"
        case saidAlready = "the phrase was already said in full just before: a repetition, not a false start"
        case overlaps = "overlaps another cut"
    }

    /// A word as it is compared: lower case, letters and digits only.
    static func token(_ word: String) -> String {
        String(String.UnicodeScalarView(word.lowercased().unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) }))
    }

    /// The words of a quote from the transcript, without the pause marks ("(0.8s)") it may have copied with them.
    static func tokens(_ text: String) -> [String] {
        text.replacingOccurrences(of: #"\(\d+(\.\d+)?s\)"#, with: " ", options: .regularExpression).split(whereSeparator: \.isWhitespace).map { token(String($0)) }.filter { !$0.isEmpty }
    }

    /// The recognizer's words with any piece that is only punctuation joined to the word before it.
    static func tidied(_ words: [TimedWord]) -> [TimedWord] {
        var out: [TimedWord] = []
        for w in words {
            if token(w.text).isEmpty, !out.isEmpty {
                out[out.count - 1].text += w.text
                out[out.count - 1].end = max(out[out.count - 1].end, w.end)
                if let c = w.confidence { out[out.count - 1].confidence = min(out[out.count - 1].confidence ?? 1, c) }
            } else if !token(w.text).isEmpty {
                out.append(w)
            }
        }
        return out
    }

    /// The transcript in lines for the model.
    struct Lines: Sendable {
        /// The words of each line.
        var ranges: [Range<Int>] = []
        /// Each line as text, pauses marked.
        var texts: [String] = []

        /// Lines `part` (all of them by default), each with its number from 1.
        func text(_ part: Range<Int>? = nil) -> String {
            (part ?? texts.indices).map { "\($0 + 1): \(texts[$0])" }.joined(separator: "\n")
        }
        var text: String { text() }
    }

    /// A new line after each sentence, long pause or 28 words. Pauses of 0.4 s and more are marked "(0.8s)".
    static func lines(_ words: [TimedWord], pauseBefore: (Int) -> Double) -> Lines {
        var lines = Lines()
        var from = 0
        var line = ""
        func close(_ to: Int) {
            guard to > from else { return }
            lines.ranges.append(from..<to)
            lines.texts.append(line)
            from = to
            line = ""
        }
        for (i, w) in words.enumerated() {
            let pause = pauseBefore(i)
            let sentenceOver = i > 0 && ".?!".contains(words[i - 1].text.last ?? " ")
            if (sentenceOver && i - from >= 6) || i - from >= 28 || (pause >= 2 && i > from) { close(i) }
            if pause >= 0.4, i > 0 { line += String(format: "(%.1fs) ", pause) }
            line += (line.isEmpty || line.hasSuffix(" ") ? "" : " ") + w.text + " "
        }
        close(words.count)
        lines.texts = lines.texts.map { $0.trimmingCharacters(in: .whitespaces) }
        return lines
    }

    /// The lines in parts of about `words` words for one call each. A part begins `overlap` lines before the last one
    /// ended, so a retake across the border is whole in one of them.
    static func parts(_ lines: [Range<Int>], words: Int = 1200, overlap: Int = 8) -> [Range<Int>] {
        var out: [Range<Int>] = []
        var from = 0
        while from < lines.count {
            var to = from + 1
            while to < lines.count, lines[to - 1].upperBound - lines[from].lowerBound < words { to += 1 }
            // A short rest isn't worth a call of its own.
            if let last = lines.last, last.upperBound - lines[to - 1].upperBound < words / 3 { to = lines.count }
            out.append(from..<to)
            if to == lines.count { break }
            from = max(from + 1, to - overlap)
        }
        return out
    }

    /// The words a proposal means, as a range of `words`: its `remove` must begin on its line, word for word, and its
    /// `then` must be what comes straight after.
    static func place(_ p: EditFinder.Proposal, tokens: [String], lines: [Range<Int>]) -> Result<ClosedRange<Int>, DropReason> {
        guard let n = p.line, lines.indices.contains(n - 1) else { return .failure(.init(.noLine)) }
        let remove = Self.tokens(p.remove ?? ""), then = Self.tokens(p.then ?? "")
        guard !remove.isEmpty, then.count >= 2 else { return .failure(.init(remove.isEmpty ? .notThere : .notFollowed)) }
        var there = false
        // The named line first, then the one either side: the answer is sometimes a line out, and the words that
        // must follow keep a match on a neighbouring line from being a different place.
        for line in [n - 1, n - 2, n] where lines.indices.contains(line) {
            for i in lines[line] where i + remove.count <= tokens.count && Array(tokens[i..<(i + remove.count)]) == remove {
                if line == n - 1 { there = true }
                let after = tokens[(i + remove.count)...].prefix(then.count)
                if Array(after) == then { return .success(i...(i + remove.count - 1)) }
            }
        }
        return .failure(.init(there ? .notFollowed : .notThere))
    }

    struct DropReason: Error { var why: Drop; init(_ why: Drop) { self.why = why } }

    /// Whether the talk after a cut begins the cut words' phrase again: two words in a row of the cut stretch come
    /// again, in a row, within the first few words after it. A word broken off partway ("the gov", "the government")
    /// counts as the same word. A retake, being longer, needs four words in a row to come again.
    ///
    /// Words like "and the" or "it's not" come round again in any talk. A run made only of such words counts only
    /// where both the cut and the talk after it begin with it ("but it's not, but it's not like work"); anywhere
    /// else it shows nothing.
    static func startsAgain(removed: [String], after: [String]) -> Bool {
        let window = Array(after.prefix(max(6, min(removed.count + 3, 25))))
        let run = removed.count > falseStartWords ? 4 : 2
        guard removed.count >= run, window.count >= run else { return false }
        for i in 0...(removed.count - run) {
            for j in 0...(window.count - run) where (0..<run).allSatisfy({ same(removed[i + $0], window[j + $0]) }) {
                if (0..<run).contains(where: { !small.contains(removed[i + $0]) }) || (i <= 1 && j <= 1) { return true }
            }
        }
        return false
    }

    /// The same word, or one of them broken off partway.
    private static func same(_ a: String, _ b: String) -> Bool {
        a == b || (min(a.count, b.count) >= 3 && (a.hasPrefix(b) || b.hasPrefix(a)))
    }

    /// Words that carry no meaning of their own, as `token` gives them.
    static let small: Set<String> = [
        "a", "an", "the", "and", "or", "but", "so", "of", "to", "in", "on", "at", "for", "with", "as", "if", "than",
        "i", "im", "ive", "you", "youre", "we", "were", "he", "hes", "she", "shes", "they", "theyre", "it", "its", "me", "my",
        "is", "was", "are", "be", "do", "does", "did", "have", "has", "had", "can", "will", "would",
        "that", "thats", "this", "there", "theres", "not", "no", "yes", "yeah", "like", "um", "uh", "well", "just", "then",
    ]

    /// Whether a short cut only repeats something said in full just before it: "here we go. Here we, here we
    /// go" has the whole phrase before the cut and again after it. That is saying it twice, for emphasis or
    /// out of habit, and there is no broken-off attempt to take out.
    static func saidAlready(removed: [String], before: [String], after: [String]) -> Bool {
        guard removed.count <= falseStartWords, !removed.isEmpty else { return false }
        let window = Array(after.prefix(removed.count + 4))
        guard window.count > removed.count else { return false }
        for j in 0...(window.count - removed.count - 1) where zip(removed, window[j...]).allSatisfy({ same($0, $1) }) {
            // The phrase as it is finished after the cut: the cut words and the word that follows them there.
            let whole = removed + [window[j + removed.count]]
            let recent = Array(before.suffix(whole.count + 6))
            guard recent.count >= whole.count else { continue }
            for i in 0...(recent.count - whole.count) where zip(whole, recent[i...]).allSatisfy({ $0 == $1 }) { return true }
        }
        return false
    }

    /// The proposals that hold, as word ranges in order and apart, and the ones that don't with the reason.
    static func check(_ proposals: [EditFinder.Proposal], words: [TimedWord], lines: [Range<Int>])
        -> (kept: [ClosedRange<Int>], dropped: [(proposal: EditFinder.Proposal, why: Drop)]) {
        let tokens = words.map { token($0.text) }
        var placed: [(range: ClosedRange<Int>, proposal: EditFinder.Proposal)] = []
        var dropped: [(proposal: EditFinder.Proposal, why: Drop)] = []
        for p in proposals {
            switch place(p, tokens: tokens, lines: lines) {
            case .failure(let reason): dropped.append((p, reason.why))
            case .success(let r):
                if placed.contains(where: { $0.range == r }) { continue }   // from two parts that overlap
                if r.count < minWords { dropped.append((p, .tooShort)) }
                else if r.count > maxWords || words[r.upperBound].end - words[r.lowerBound].start > maxSeconds { dropped.append((p, .tooLong)) }
                else if !startsAgain(removed: Array(tokens[r]), after: Array(tokens[(r.upperBound + 1)...].prefix(maxWords + 3))) { dropped.append((p, .noRestart)) }
                else if saidAlready(removed: Array(tokens[r]), before: Array(tokens[..<r.lowerBound].suffix(falseStartWords + 8)),
                                    after: Array(tokens[(r.upperBound + 1)...].prefix(falseStartWords + 6))) { dropped.append((p, .saidAlready)) }
                else { placed.append((r, p)) }
            }
        }
        placed.sort { $0.range.lowerBound < $1.range.lowerBound }
        var kept: [ClosedRange<Int>] = []
        for (r, p) in placed {
            // Touching counts: the word after a cut is where its restart begins, and must stay.
            if let last = kept.last, r.lowerBound <= last.upperBound + 1 { dropped.append((p, .overlaps)) } else { kept.append(r) }
        }
        return (kept, dropped)
    }
}

// MARK: - Where it is quiet

/// Where the recording is quiet, worked out from its levels. The recognizer's word times run on from one word to the
/// next and can be a fifth of a second out, so a cut is never made at them: it is made in the quiet nearest to them.
struct EpisodeQuiet: Sendable {
    /// Blocks of `EpisodeLevels` per step: 512 samples, about 11 ms.
    static let stepBlocks = 8
    static let step = Double(stepBlocks * EpisodeLevels.blockFrames) / EpisodeLevels.sampleRate
    /// A pause between words is at least this long; anything shorter may be a consonant inside a word.
    static let pause = 0.15

    /// The highest sample in each step.
    let level: [Float]
    /// For each 5 s of the recording: a step under this is quiet. It is 12 dB above the quietest moments around it, and
    /// at least 14 dB under the talk, so a soft consonant still counts as sound and room noise doesn't.
    let threshold: [Float]
    private static let chunk = 469   // steps in 5 s

    init(_ levels: EpisodeLevels) { self.init(peaks: levels.peak) }

    init(peaks: [Float]) {
        let n = (peaks.count + Self.stepBlocks - 1) / Self.stepBlocks
        var level = [Float](repeating: 0, count: n)
        for (i, p) in peaks.enumerated() where p > level[i / Self.stepBlocks] { level[i / Self.stepBlocks] = p }
        self.level = level
        let chunks = (n + Self.chunk - 1) / Self.chunk
        threshold = (0..<chunks).map { c in
            let around = level[max(0, (c - 1) * Self.chunk)..<min(n, (c + 2) * Self.chunk)].sorted()
            guard let loudest = around.last, loudest > 0 else { return 0 }
            let floor = around[around.count / 20], talk = around[around.count * 9 / 10]
            return min(max(floor * 4, 0.001), talk * 0.2)   // 0.001: −60 dB counts as quiet whatever is around it
        }
    }

    private func isQuiet(_ i: Int) -> Bool { level[i] < threshold[i / Self.chunk] }

    /// Where each of `words` begins for a listener: the quiet just before it is heard, which is where a cut that
    /// starts with it would start. The recognizer's own time for a word's start is often in the pause before it,
    /// or still inside the word before. Never earlier than the word before it.
    func starts(of words: [TimedWord]) -> [Double] {
        var out: [Double] = []
        out.reserveCapacity(words.count)
        for i in words.indices {
            let at = i == 0 ? words[0].start : edge(between: words[i - 1], and: words[i], keeping: .first)
            out.append(max(at, out.last ?? 0))
        }
        return out
    }

    /// The middle of every quiet moment in `range`, in seconds: places where a cut can start or end without
    /// touching a sound. For moving an edge by hand when there are no words to go by.
    func moments(in range: ClosedRange<Double>) -> [Double] {
        guard !level.isEmpty else { return [] }
        var out: [Double] = []
        var from: Int?
        for i in index(range.lowerBound)...index(range.upperBound) {
            if isQuiet(i) {
                if from == nil { from = i }
            } else if let a = from {
                if i - a >= 3 { out.append(Double(a + i) / 2 * Self.step) }
                from = nil
            }
        }
        if let a = from { out.append((Double(a + index(range.upperBound)) / 2 + 0.5) * Self.step) }
        return out
    }
    private func index(_ seconds: Double) -> Int { max(0, min(level.count - 1, Int(seconds / Self.step))) }

    /// The quiet stretch between two words that follow each other, in steps; nil when one runs into the other.
    ///
    /// The recognizer gives one time `t` for the end of the first word and the start of the second, and puts a pause
    /// between them inside either word. So a pause belongs here when `t` is at its start (up to a quarter of a second
    /// before it, where the first word trails off), inside it, or at its end, and when it leaves room for the sound of
    /// both words. The first word can also run on well past `t` before the pause (a word drawn out as the speaker
    /// breaks off); that pause is this one only when more of the second word's time follows it, enough that the
    /// second word can't have been said before it. A shorter dip only counts right at `t`: further off it is more
    /// likely a consonant inside a word.
    func gap(between a: TimedWord, and b: TimedWord) -> Range<Int>? {
        guard !level.isEmpty else { return nil }
        let t = b.start, at = index(t)
        var runs: [Range<Int>] = []
        var i = index(t - 0.12)
        let to = index(t + 0.52)
        while i <= to {
            guard isQuiet(i) else { i += 1; continue }
            var lower = i, upper = i + 1
            while lower > 0, isQuiet(lower - 1) { lower -= 1 }
            while upper < level.count, isQuiet(upper) { upper += 1 }
            runs.append(lower..<upper)
            i = upper
        }
        func seconds(_ i: Int) -> Double { Double(i) * Self.step }
        func distance(_ r: Range<Int>) -> Int { r.contains(at) ? 0 : min(abs(r.lowerBound - at), abs(r.upperBound - 1 - at)) }
        let pauses = runs.filter {
            seconds($0.count) >= Self.pause && seconds($0.lowerBound) >= a.start + 0.06 && seconds($0.upperBound) <= b.end - 0.06
                && t <= seconds($0.upperBound) + 0.10
                && (t >= seconds($0.lowerBound) - 0.25 || (t >= seconds($0.lowerBound) - 0.5 && seconds($0.upperBound) <= b.end - 0.12))
        }
        if let nearest = pauses.min(by: { distance($0) < distance($1) }) { return nearest }
        return runs.filter { $0.count >= 2 && seconds($0.count) < Self.pause && seconds(distance($0)) <= 0.08 }.min { distance($0) < distance($1) }
    }

    /// Seconds of silence between two words that follow each other; 0 when there is no real pause.
    func pause(between a: TimedWord, and b: TimedWord) -> Double {
        guard let g = gap(between: a, and: b) else { return 0 }
        let seconds = Double(g.count) * Self.step
        return seconds >= Self.pause ? seconds : 0
    }

    /// Which of the two words at a cut's edge stays in the episode.
    enum Kept { case first, second }

    /// Where to cut between two words that follow each other: the quietest moment at the end of the gap between
    /// them, a little before the second word is heard. Cutting from such a place to another keeps the pause the
    /// speaker made before the first, and touches neither word.
    ///
    /// Where the words run together nothing shows where one ends, and the recognizer's time is the best guide. The
    /// edge then stays close to that time on the side of the word that stays (about 30 ms) and may go further on the
    /// side of the word that goes (about 50 ms, or 80 ms to a dip): leaving a trace of a cut word is better than
    /// clipping one that is kept.
    func edge(between a: TimedWord, and b: TimedWord, keeping: Kept) -> Double {
        guard !level.isEmpty else { return b.start }
        let at = index(b.start)
        let near = (at - (keeping == .first ? 3 : 5))...(at + (keeping == .second ? 3 : 5))
        let search: ClosedRange<Int>
        if let g = gap(between: a, and: b), Double(g.count) * Self.step >= Self.pause
            || (keeping == .first ? g.upperBound > near.lowerBound : g.lowerBound <= near.upperBound) {
            let lead = min(2, g.count / 2)   // steps left before the word, for a consonant that starts softly
            let upper = g.upperBound - 1 - lead
            search = max(g.lowerBound, upper - 3)...upper
        } else {
            search = max(0, near.lowerBound)...min(level.count - 1, near.upperBound)
        }
        let quietest = search.min { level[$0] < level[$1] } ?? at
        return (Double(quietest) + 0.5) * Self.step
    }
}
