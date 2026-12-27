import Foundation

// Reasoning notes: a suggestion that a step in someone's argument doesn't follow (a common fallacy, a hidden
// premise, a self-contradiction, numbers that don't add up). Separate from research cards on purpose: a card
// is a checked fact with sources; a note is a judgement people may disagree with, so it can be dismissed.
//
// There is no periodic check. The live map step reads every new stretch of talk anyway and may raise a flag
// (`reasoning_flag` in its output). Only then does the card model look at it, without web search, and either
// writes the note or drops it. `ReasoningRules` has the last word.

// MARK: - The note

enum ReasoningKind: String, Codable, CaseIterable {
    case fallacy, hiddenPremise = "hidden_premise", contradiction, arithmetic

    /// In English, for run reports. The apps show `title(in:)`, in the session's language (SessionText.swift).
    var title: String { title(in: .english) }
}

struct ReasoningNote: Codable, Identifiable, Hashable {
    var id: String
    var createdAt: Date
    var kind: ReasoningKind
    /// Only for a textbook case, e.g. "False dilemma".
    var fallacy: String? = nil
    var headline: String
    var detail: String
    /// The speaker's own words, and the line they are on.
    var quote: String
    var line: Int
    /// Contradictions: what the same speaker said earlier.
    var otherQuote: String? = nil
    var otherLine: Int? = nil
    /// The raw speaker label of the quoted line ("Speaker 1"), if it has one.
    var speaker: String? = nil
    var mapNodeId: String? = nil
    var confidence: Confidence = .high
    /// Someone said it isn't worth keeping: gone from the column, the map and the recap.
    var dismissed: Bool = false
    /// Left the Mac's card column after a few minutes. Still on the map, in the recap and under All cards.
    var faded: Bool = false
    var latency: Double? = nil

    static let symbol = "exclamationmark.bubble"
    /// "Reasoning · False dilemma", in English. The apps show `kicker(in:)`.
    var kicker: String { kicker(in: .english) }
}

extension Array where Element == ReasoningNote {
    /// The notes to badge on the map, by node. A node folded into another passes its notes on.
    func byNode(_ map: ArgumentMap) -> [String: [ReasoningNote]] {
        var out: [String: [ReasoningNote]] = [:]
        for n in self where !n.dismissed {
            guard let raw = n.mapNodeId else { continue }
            let id = map.aliases?[raw] ?? raw
            if map.node(id) != nil { out[id, default: []].append(n) }
        }
        return out
    }
}

/// What the map step noticed: a candidate, never shown as is.
struct ReasoningFlag: Equatable {
    var line: Int
    var quote: String
    var issue: String
    var raisedAt: Date
}

// MARK: - What the models return

struct ReasoningFlagDTO: Decodable {
    var line: Int?
    var quote: String?
    var issue: String?
}

struct ReasoningNoteDTO: Decodable {
    var show: Bool?
    /// Why it should or shouldn't be shown, in one sentence. Logged for every review, never shown in the apps.
    var reason: String?
    var kind: String?
    var fallacy: String?
    var headline: String?
    var detail: String?
    var quote: String?
    var line: Int?
    var other_quote: String?
    var other_line: Int?
    var hinges_on_misheard_word: Bool?
    var confidence: String?
    var map_node_id: String?
}

// MARK: - Rules the code enforces whatever the model returns

enum ReasoningRules {
    enum Outcome: Equatable {
        case note(ReasoningNote)
        case dropped(String)   // why, for the run report
    }

    /// The model's answer as a note, or why it isn't shown. Pure, so the rules can be unit tested.
    /// `names` are the names people gave detected speakers ("Speaker 1" -> "Ben").
    /// `sums`: "numbers don't add up" notes are on (`SessionLanguage.sumNotes`).
    static func note(from dto: ReasoningNoteDTO, lines: [TranscriptLine], names: [String: String] = [:],
                     existing: [ReasoningNote], sums: Bool = true, at now: Date) -> Outcome {
        func clean(_ s: String?) -> String { (s ?? "").trimmingCharacters(in: .whitespacesAndNewlines) }
        guard dto.show == true else { return .dropped("the reviewer said no") }
        let headline = clean(dto.headline), detail = clean(dto.detail)
        guard !headline.isEmpty, !detail.isEmpty, let kind = ReasoningKind(rawValue: clean(dto.kind)) else {
            return .dropped("incomplete note")
        }
        // Medium is fine: a note is a suggestion anyone can dismiss, unlike a card.
        guard let confidence = Confidence(rawValue: clean(dto.confidence)), confidence != .low else {
            return .dropped("low confidence: “\(headline)”")
        }
        guard dto.hinges_on_misheard_word != true else { return .dropped("hinges on a word or number that may be misheard") }

        // It must quote what was really said. The line number comes from where the quote is, not from the model.
        guard let found = find(clean(dto.quote), near: dto.line, in: lines) else { return .dropped("quote not in the transcript: “\(clean(dto.quote))”") }
        let speaker = lines.first { $0.n == found }?.speaker
        var note = ReasoningNote(id: "note-" + UUID().uuidString.prefix(8).lowercased(), createdAt: now, kind: kind,
                                 headline: headline, detail: detail, quote: unquoted(clean(dto.quote)), line: found, speaker: speaker, confidence: confidence)

        var quotes = [note.quote]
        if kind == .contradiction {
            // Only against yourself: both quotes real, on different lines, from the same labelled speaker.
            // Two labels given the same name are one person (a continued session numbers its voices on).
            let other = unquoted(clean(dto.other_quote))
            guard let otherLine = find(other, near: dto.other_line, in: lines), otherLine != found else {
                return .dropped("a contradiction needs two quotes from different lines of the transcript; the other was “\(other)”")
            }
            func shown(_ label: String) -> String { (names[label] ?? label).lowercased() }
            guard let speaker, let otherSpeaker = lines.first(where: { $0.n == otherLine })?.speaker,
                  shown(otherSpeaker) == shown(speaker) else {
                return .dropped("the two quotes aren't from the same labelled speaker")
            }
            note.otherQuote = other
            note.otherLine = otherLine
            quotes.append(other)
        }
        // The check for misheard numbers knows English number words only, so without it there are no such notes.
        if kind == .arithmetic, !sums { return .dropped("sums aren't checked in this language yet") }
        if kind == .arithmetic, let problem = numberProblem(quotes, lines: lines) { return .dropped(problem) }

        if kind == .fallacy || kind == .hiddenPremise {
            let name = clean(dto.fallacy)
            if (3...40).contains(name.columns) { note.fallacy = name.prefix(1).uppercased() + name.dropFirst() }
        }
        let node = clean(dto.map_node_id)
        if !node.isEmpty { note.mapNodeId = node }
        if existing.contains(where: { isRepeat(note, of: $0) }) { return .dropped("already noted") }
        return .note(note)
    }

    /// The same point again: the same words, or a near-identical headline. Dismissed notes count, so a
    /// point someone waved away doesn't come back.
    static func isRepeat(_ a: ReasoningNote, of b: ReasoningNote) -> Bool {
        if overlaps(a.quote, b.quote) { return true }
        if a.kind == b.kind, ArgumentMap.similarLabels(a.headline, b.headline) { return true }
        return a.mapNodeId != nil && a.mapNodeId == b.mapNodeId && a.kind == b.kind && a.fallacy == b.fallacy
    }

    static func overlaps(_ a: String, _ b: String) -> Bool {
        let x = words(a).joined(separator: " "), y = words(b).joined(separator: " ")
        guard !x.isEmpty, !y.isEmpty else { return false }
        return " \(x) ".contains(" \(y) ") || " \(y) ".contains(" \(x) ")
    }

    // MARK: Quotes

    private static let fillers: Set<String> = ["um", "uh", "er", "erm", "uhm"]

    /// Lowercase words without punctuation, accents or fillers: "You’d, um, pay $60,000" -> you'd pay 60000.
    /// Writing without spaces is compared character by character: where a word ends there is a matter of opinion,
    /// and a quote need not start or end where the tokenizer would cut. Full-width forms and traditional Chinese
    /// characters count as their plain and simplified ones, since the recognizer and the model may differ on them.
    static func words(_ s: String) -> [String] {
        var out = s.folding(options: [.diacriticInsensitive, .caseInsensitive, .widthInsensitive], locale: Locale(identifier: "en_US")).lowercased()
        let unspaced = out.contains(where: \.isUnspaced)
        if unspaced { out = out.applyingTransform(StringTransform("Hant-Hans"), reverse: false) ?? out }
        out = out.replacingOccurrences(of: #"(?<=\d),(?=\d{3})"#, with: "", options: .regularExpression)
        out = out.replacingOccurrences(of: "[’'‘]", with: "", options: .regularExpression)
        let words = out.split { !$0.isLetter && !$0.isNumber }.map(String.init).filter { !fillers.contains($0) }
        guard unspaced else { return words }
        return words.flatMap { w -> [String] in
            guard w.contains(where: \.isUnspaced) else { return [w] }
            // "2023年" is the number and the character, so the number still counts as one.
            var parts: [String] = [], run = ""
            for c in w {
                if c.isUnspaced { if !run.isEmpty { parts.append(run); run = "" }; parts.append(String(c)) } else { run.append(c) }
            }
            if !run.isEmpty { parts.append(run) }
            return parts
        }
    }

    /// How much was quoted, in words: a character of writing without spaces counts as half a word.
    private static func weight(_ words: [String]) -> Double {
        words.reduce(0) { $0 + ($1.count == 1 && $1.first?.isUnspaced == true ? 0.5 : 1) }
    }

    /// The quotation marks a model may put around what it quotes, in any of the languages, and the spaces French
    /// sets inside them.
    static let quoteMarks = CharacterSet(charactersIn: "\"“”„«»'「」『』 \u{00A0}\u{202F}")

    private static func unquoted(_ s: String) -> String { s.trimmingCharacters(in: quoteMarks) }

    /// The line a quote is on (the nearest to `hint` if several), or nil when nobody said it. Case,
    /// punctuation and fillers are ignored, and "…" may skip words, but the words themselves must match: a
    /// dropped "not" would put the opposite in someone's mouth. A quote may run over a few consecutive
    /// lines of one labelled speaker.
    static func find(_ quote: String, near hint: Int?, in lines: [TranscriptLine]) -> Int? {
        let parts = quote.replacingOccurrences(of: "...", with: "…").components(separatedBy: "…").map(words).filter { !$0.isEmpty }
        guard parts.reduce(0, { $0 + weight($1) }) >= 3 else { return nil }
        let order = lines.indices.filter { !lines[$0].ask }
            .sorted { abs(lines[$0].n - (hint ?? lines[$0].n)) < abs(lines[$1].n - (hint ?? lines[$1].n)) }
        for span in 1...3 {
            for i in order where i + span <= lines.count {
                let run = lines[i..<(i + span)]
                if span > 1 {
                    guard let who = lines[i].speaker, run.allSatisfy({ $0.speaker == who && !$0.ask }) else { continue }
                }
                if contains(parts, in: run.flatMap { words($0.text) }) { return lines[i].n }
            }
        }
        return nil
    }

    private static func contains(_ parts: [[String]], in said: [String]) -> Bool {
        var from = 0
        for p in parts {
            guard said.count >= p.count,
                  let at = (from..<max(from, said.count - p.count + 1)).first(where: { Array(said[$0..<($0 + p.count)]) == p })
            else { return false }
            from = at + p.count
        }
        return true
    }

    // MARK: Numbers

    private static let numberWords: Set<String> = [
        "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten", "eleven", "twelve", "thirteen", "fourteen",
        "fifteen", "sixteen", "seventeen", "eighteen", "nineteen", "twenty", "thirty", "forty", "fifty", "sixty", "seventy",
        "eighty", "ninety", "hundred", "thousand", "million", "billion", "trillion", "half", "quarter", "third", "double",
        "doubled", "twice", "triple", "tripled", "zero"]
    /// "Fifteen" and "fifty" sound alike: these are the numbers speech recognition swaps most.
    private static let soundAlike: [String: String] = [
        "13": "13", "thirteen": "13", "14": "14", "fourteen": "14", "15": "15", "fifteen": "15", "16": "16", "sixteen": "16",
        "17": "17", "seventeen": "17", "18": "18", "eighteen": "18", "19": "19", "nineteen": "19",
        "30": "30", "thirty": "30", "40": "40", "forty": "40", "50": "50", "fifty": "50", "60": "60", "sixty": "60",
        "70": "70", "seventy": "70", "80": "80", "eighty": "80", "90": "90", "ninety": "90"]
    private static let units: Set<String> = ["one", "two", "three", "four", "five", "six", "seven", "eight", "nine"]

    private static func soundAlikes(_ w: [String]) -> [String] {
        w.indices.compactMap { i in
            // "fifty five" can't be a misheard "fifteen".
            if w[i].hasSuffix("ty"), i + 1 < w.count, units.contains(w[i + 1]) { return nil }
            return soundAlike[w[i]]
        }
    }

    /// Why a sum can't be trusted, or nil. It needs at least two numbers in the quotes, and a number that
    /// is easily misheard must have been said more than once.
    static func numberProblem(_ quotes: [String], lines: [TranscriptLine]) -> String? {
        let quoted = quotes.map(words)
        let count = quoted.joined().filter { $0.contains(where: \.isNumber) || numberWords.contains($0) }.count
        guard count >= 2 else { return "a sum needs at least two numbers in the quote" }
        var said: [String: Int] = [:]
        for l in lines { for n in soundAlikes(words(l.text)) { said[n, default: 0] += 1 } }
        for n in Set(quoted.flatMap(soundAlikes)) where said[n, default: 0] < 2 {
            return "hinges on one number (\(n)) that may be misheard"
        }
        return nil
    }
}

// MARK: - Prompts

extension Prompts {

    /// The extra output field of the live map step.
    static let reasoningFlagSchema: [String: Any] = [
        "type": "object",
        "additionalProperties": false,
        "required": ["line", "quote", "issue"],
        "properties": [
            "line": ["type": "integer"],
            "quote": ["type": "string"],
            "issue": ["type": "string"],
        ] as [String: Any],
    ]

    /// Added to the live map step's instructions when reasoning notes are on.
    static let reasoningFlagInstructions = """


3. reasoning_flag: separately from the map, point out an obvious reasoning problem in the new lines, if there is one. Usually there is none: then line 0, quote "", issue "". A careful reviewer looks at every flag before anyone sees it.
Flag when an attentive listener would notice that the conclusion doesn't follow from what was said: a false either/or, one anecdote taken as a general rule, popularity or fame offered as proof, "it came after, so it was caused by", a circular argument, an unsupported slide to an extreme outcome, answering a position the other person didn't take, a conclusion that rests on a big assumption nobody stated or defended, someone contradicting what they said earlier, or numbers that don't add up. For contradictions, compare each speaker's new lines with that same speaker's earlier ones, including the (context) lines and their positions in the active topic.
Don't flag: disagreement, opinions, values, predictions or preferences; a claim that is merely factually doubtful (that is checked elsewhere); hedged guesses, jokes, banter, questions or hypotheticals; a speaker reporting or criticising someone else's argument; a problem another speaker already pointed out.
line: the line number (Lnn) where it was said. quote: the key words copied exactly from that line (4 to 25 words). issue: what doesn't follow, at most 20 words. At most one, the clearest.
"""

    static func reasoningSystem(outline: String) -> String {
        var s = """
You review the reasoning in a live spoken discussion between 2-4 people. A colleague flagged one line as a possible reasoning problem. Decide whether it deserves one short note on the shared screen. The note is a suggestion the speakers can dismiss: it should help them think, not score points.

Show it if most listeners who haven't picked a side would agree that the argument takes a leap: the conclusion needs more than what was given for it. It doesn't need to be a named fallacy. Read the line with the talk around it and use your own judgement; people talk in shorthand, so a step everyone there would accept can go unsaid.

Three limits always hold:
- The speaker means it, as support for a conclusion. Not a joke, a question, a hypothetical, a guess offered as a guess, or someone else's view they report.
- The problem is in the reasoning, not in whether a fact is true and not in their values or opinion. Disagreement is not a reasoning problem.
- Nobody (the speaker or another participant) has already pointed it out or repaired it in the transcript. A remark that merely hints at it doesn't count.
Otherwise return show: false.

kind:
- fallacy: a common fallacy (false dilemma, hasty generalisation, appeal to popularity or authority as proof, correlation taken as causation, circular reasoning, slippery slope with no support, straw man, and so on).
- hidden_premise: the conclusion needs a substantial, contestable premise that nobody stated or justified.
- contradiction: the same speaker says two things that can't both hold, with no sign they changed their mind or were qualifying. Needs speaker labels on both lines. Two different speakers disagreeing is never a contradiction.
- arithmetic: the numbers given don't add up by themselves, without looking anything up.

Fields:
- reason: always, whether or not you show it: one sentence, at most 30 words, on what decided it. It is only logged.
- headline: at most 10 words, naming the leap, e.g. "Assumes the drop was caused by the law" or "Leaves out options between a ban and nothing". Neutral: describe the argument, never the person, and never "wrong", "false", "flawed" or "fallacy".
- detail: at most 30 words. The missing step, or why the conclusion doesn't follow, and if it helps, what would close the gap. No line numbers (people on screen can't see them).
- fallacy: the common name ("False dilemma", "Hasty generalisation") only for a textbook case most people would recognise; otherwise "".
- quote: the speaker's words, copied exactly from one line of the transcript, 4 to 25 words. Don't correct, shorten or paraphrase them; use "…" where you skip words. line: its number.
- other_quote, other_line: for a contradiction, the earlier statement, copied the same way; otherwise "" and 0.
- hinges_on_misheard_word: true if the problem would disappear should one word, name or number have been misheard by speech recognition ("fifteen" for "fifty", a dropped "not"). For arithmetic, true only when a number is of that easily confused kind or the line looks garbled, not simply because numbers are involved.
- confidence: high if you would expect most fair listeners, whichever side they are on, to agree that the step doesn't follow as stated; medium or low if it is debatable.
- map_node_id: the id of the argument map node that states this argument or its conclusion, the most specific one; "" if none does.
When show is false, still give the reason, and use "" and 0 for the other fields, kind "fallacy" and confidence "low".

The transcript comes from live speech recognition: expect misheard words and broken sentences, and read through them. Lines may start with a speaker label; a label can be wrong for a few words at a turn change. When lines have no label, don't guess who said what.
"""
        let o = outline.trimmingCharacters(in: .whitespacesAndNewlines)
        if !o.isEmpty { s += "\n\nThe participants prepared this outline:\n<outline>\n\(o)\n</outline>" }
        return s
    }

    static func reasoningTask(flag: ReasoningFlag, notes: [ReasoningNote], map: ArgumentMap) -> String {
        let shown = notes.suffix(20).map { "- \($0.headline) (L\($0.line): “\($0.quote)”)" }.joined(separator: "\n")
        return """
        <argument_map>
        \(map.compactOutline)
        </argument_map>

        <notes_already_made>
        \(shown.isEmpty ? "(none)" : shown)
        </notes_already_made>

        A colleague flagged L\(flag.line): "\(flag.quote)"
        Possible issue: \(flag.issue)

        Is this a leap worth a note? Judge it yourself from the transcript. Don't repeat a note already made.
        """
    }

    static let reasoningSchema: [String: Any] = [
        "type": "object",
        "additionalProperties": false,
        "required": ["show", "reason", "kind", "fallacy", "headline", "detail", "quote", "line", "other_quote", "other_line",
                     "hinges_on_misheard_word", "confidence", "map_node_id"],
        "properties": [
            "show": ["type": "boolean"],
            "reason": ["type": "string"],
            "kind": ["type": "string", "enum": ReasoningKind.allCases.map(\.rawValue)] as [String: Any],
            "fallacy": ["type": "string"],
            "headline": ["type": "string"],
            "detail": ["type": "string"],
            "quote": ["type": "string"],
            "line": ["type": "integer"],
            "other_quote": ["type": "string"],
            "other_line": ["type": "integer"],
            "hinges_on_misheard_word": ["type": "boolean"],
            "confidence": ["type": "string", "enum": Confidence.allCases.map(\.rawValue)] as [String: Any],
            "map_node_id": ["type": "string"],
        ] as [String: Any],
    ]
}
