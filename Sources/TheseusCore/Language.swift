import Foundation
import NaturalLanguage

// A session is held in one language, chosen before it starts and saved with it. The engine has no code for any one
// language: what differs is data (`SessionLanguage`), and the text rules below hold for every language.
// To add a language, test it (DEVELOPER.md, "Languages"), add it to `SessionLanguage.tested` and add its wording to
// `SessionText.wording`.

/// A language a session can be held in.
struct SessionLanguage: Identifiable, Hashable, Sendable {
    /// Saved in the session's meta.json.
    let id: String
    /// In Settings and menus, which stay in English.
    let name: String
    /// The locale Apple's on-device recognizer is asked for.
    let recognizer: String
    /// What the prompts call the language the models write in. nil: the prompts' own language, so nothing is added.
    let writtenAs: String?
    // Extras that only English has, tuned on real sessions. No language needs one: Claude does the same job without.
    /// "Hey Theseus" starts a question. In other languages people use the Ask button, the hotkey or the keyboard.
    var wakePhrase = false
    /// Phrases of doubt ("don't quote me") bring the next check forward.
    var doubtPhrases = false
    /// "Numbers don't add up" notes, which the code double-checks against number words that sound alike.
    var sumNotes = false
    /// The words of a claim show whether it is about something that is over (`EarlierCheck.isSettled`), so the card of an
    /// earlier session can stand in for a check. Without this it is always checked again.
    var tellsSettled = false
    /// Offered, but not yet tried in enough real conversations: the apps say so where the language is chosen.
    var experimental = false
    /// A stretch the recognizer hands over all at once (`Transcriber.longResult`) is cut at its pauses into
    /// speaker turns. Off for English only, whose lines are made exactly as they were before other languages.
    var cutsLongResults = true

    static let english = SessionLanguage(id: "en", name: "English", recognizer: "en-US", writtenAs: nil,
                                         wakePhrase: true, doubtPhrases: true, sumNotes: true, tellsSettled: true, cutsLongResults: false)
    static let chinese = SessionLanguage(id: "zh-Hans", name: "Chinese (Mandarin)", recognizer: "zh-CN",
                                         writtenAs: "Simplified Chinese (Mandarin)", experimental: true)

    /// A language added after those two. Its id is the recognizer's locale, so another region of the same language
    /// can be added beside it later; `written` is its name in the prompts.
    private static func added(_ name: String, _ locale: String, written: String) -> SessionLanguage {
        SessionLanguage(id: locale, name: name, recognizer: locale, writtenAs: written, experimental: true)
    }

    /// The languages offered in the apps, in the order the pickers list them: the list to edit to add or drop one.
    /// Each was run end to end on a made-up discussion (DEVELOPER.md, "Languages"). A device lists the ones its
    /// recognizer supports (`ModelSetup.supportedLanguages`). Each language is heard as its main region speaks it.
    static let tested: [SessionLanguage] = [
        .english,
        .chinese,
        added("French", "fr-FR", written: "French"),
        added("German", "de-DE", written: "German"),
        added("Japanese", "ja-JP", written: "Japanese"),
        added("Korean", "ko-KR", written: "Korean"),
        added("Spanish", "es-ES", written: "Spanish"),
    ]

    /// The name where the language is chosen: "Chinese (Mandarin), experimental".
    var listName: String { experimental ? "\(name), experimental" : name }

    var locale: Locale { Locale(identifier: recognizer) }

    /// The language saved with a session. One this version doesn't know (or none) is English.
    static func saved(_ id: String?) -> SessionLanguage { tested.first { $0.id == id } ?? .english }

    /// For the command line: "zh", "zh-Hans", "zh-CN", "chinese"; "es", "es-ES", "spanish".
    static func matching(_ text: String) -> SessionLanguage? {
        let t = text.lowercased()
        return tested.first { l in
            [l.id, l.recognizer, String(l.id.prefix { $0 != "-" })].contains { $0.lowercased() == t } || l.name.lowercased().hasPrefix(t)
        }
    }

    /// What Apple's language recognizer calls the language as it is written: "fr" for French, and Chinese by its
    /// characters.
    var written: NLLanguage {
        let l = Locale.Language(identifier: recognizer), code = l.languageCode?.identifier ?? "en"
        guard code == "zh" else { return NLLanguage(code) }
        return l.script == .hanTraditional ? .traditionalChinese : .simplifiedChinese
    }

    /// The language a question was typed in, for an answer outside any session (a project's page). A name or a term in
    /// another script doesn't decide it: "Priya 说了什么？" is Chinese and "What did 小王 say?" is English. So is a
    /// question too short to tell ("Priya?").
    static func of(_ text: String) -> SessionLanguage {
        let words = Words.tokens(text), unspaced = words.filter { $0.contains(where: \.isUnspaced) }
        let telling = unspaced.count * 2 >= words.count ? unspaced : words.filter { !$0.contains(where: \.isUnspaced) }
        let r = NLLanguageRecognizer()
        r.languageConstraints = tested.map(\.written)
        r.processString(Words.join(telling))
        guard let found = r.languageHypotheses(withMaximum: 1).first, found.value >= 0.6 else { return .english }
        return tested.first { $0.written == found.key } ?? .english
    }

    /// Settings: the language a new session starts in. Each session can be given another before it starts.
    static let defaultsKey = "sessionLanguage"
    static var preferred: SessionLanguage { saved(UserDefaults.standard.string(forKey: defaultsKey)) }
}

// MARK: - Text rules that hold in every language

extension Character {
    /// A letter of a script written without spaces between words: Chinese, Japanese, Thai, Lao, Khmer, Burmese.
    var isUnspaced: Bool {
        guard let v = unicodeScalars.first?.value, v >= 0x0E00 else { return false }
        switch v {
        case 0x0E00...0x0EFF, 0x1000...0x109F, 0x1780...0x17FF,                  // Thai and Lao, Burmese, Khmer
             0x3040...0x30FF, 0x31F0...0x31FF,                                   // kana
             0x3400...0x4DBF, 0x4E00...0x9FFF, 0xF900...0xFAFF, 0x20000...0x323AF:   // Chinese characters
            return true
        default: return false
        }
    }

    /// Takes two columns of a line: East Asian characters and their full-width punctuation.
    var isWide: Bool {
        guard let v = unicodeScalars.first?.value, v >= 0x1100 else { return false }
        switch v {
        case 0x1100...0x115F, 0x2E80...0xA4CF, 0xAC00...0xD7A3, 0xF900...0xFAFF, 0xFE30...0xFE4F,
             0xFF00...0xFF60, 0xFFE0...0xFFE6, 0x20000...0x3FFFD:
            return true
        default: return false
        }
    }

    /// Hangul. It is as wide as a Chinese character, but Korean is written with spaces between its words.
    var isHangul: Bool {
        guard let v = unicodeScalars.first?.value, v >= 0x1100 else { return false }
        switch v {
        case 0x1100...0x11FF, 0x3130...0x318F, 0xA960...0xA97F, 0xAC00...0xD7FF: return true
        default: return false
        }
    }

    /// Stands against its neighbour with no space between them: a letter of writing without spaces, or East Asian
    /// full-width punctuation.
    var joinsUnspaced: Bool { isUnspaced || (isWide && !isHangul) }

    /// Ends a sentence in some script: . ? ! and 。？！ among others (Unicode's Sentence_Terminal).
    var endsSentence: Bool { unicodeScalars.first?.properties.isSentenceTerminal ?? false }
}

extension String {
    /// Words as people would count them. Text written with spaces: what the spaces separate. A stretch written
    /// without them (a Chinese sentence is one such stretch) is counted with Apple's word tokenizer.
    var wordCount: Int {
        split(whereSeparator: \.isWhitespace).reduce(0) { n, piece in
            n + (piece.contains(where: \.isUnspaced) ? max(1, Words.tokens(String(piece)).count) : 1)
        }
    }

    /// How much room the text takes on a line, in columns: a Chinese character counts as two letters.
    var columns: Int { reduce(0) { $0 + ($1.isWide ? 2 : 1) } }

    /// Long enough to be a label on the map: not junk like "x". Two Chinese characters are a word.
    var isLabel: Bool { columns >= 3 }
}

enum Words {
    private static let lock = NSLock()
    nonisolated(unsafe) private static let tokenizer = NLTokenizer(unit: .word)

    /// The words Apple's tokenizer finds, without punctuation.
    static func tokens(_ s: String) -> [String] {
        lock.lock()
        defer { lock.unlock() }
        tokenizer.string = s
        defer { tokenizer.string = nil }
        return tokenizer.tokens(for: s.startIndex..<s.endIndex).map { String(s[$0]) }
    }

    /// Words that were split at spaces and punctuation, with each one that is written without spaces split again
    /// into its own words. The others are left as they are.
    static func split(_ words: [String]) -> [String] {
        words.flatMap { $0.contains(where: \.isUnspaced) ? tokens($0) : [$0] }
    }

    /// Two stretches of speech as one: with a space between them, unless the writing on either side takes none.
    static func join(_ a: String, _ b: String) -> String {
        guard let left = a.last, let right = b.first else { return a + b }
        return left.joinsUnspaced || right.joinsUnspaced ? a + b : a + " " + b
    }

    static func join(_ parts: [String]) -> String { parts.filter { !$0.isEmpty }.reduce("", join) }

    /// What the recognizer heard, as it is written. Apple's recognizer puts a space before a number or a comma
    /// in writing that takes none ("到 14%了 ，"): those go. Text written with spaces comes back as it was, Korean
    /// included: the spaces between its words stay.
    static func tidy(_ s: String) -> String {
        guard s.contains(where: \.joinsUnspaced) else { return s }
        var out = "", space = false
        for c in s {
            if c == " " || c == "\u{3000}" { space = !out.isEmpty; continue }
            if space, let last = out.last, !(last.joinsUnspaced || c.joinsUnspaced) { out.append(" ") }
            space = false
            out.append(c)
        }
        return out
    }

    /// The text up to the end of its `limit`th word, or nil when it has no more words than that.
    static func firstWords(_ s: String, _ limit: Int) -> String? {
        guard s.contains(where: \.isUnspaced) else {
            let words = s.split(separator: " ")
            return words.count > limit ? words.prefix(limit).joined(separator: " ") : nil
        }
        lock.lock()
        defer { lock.unlock() }
        tokenizer.string = s
        defer { tokenizer.string = nil }
        let words = tokenizer.tokens(for: s.startIndex..<s.endIndex)
        return words.count > limit ? String(s[..<words[limit - 1].upperBound]) : nil
    }

    /// The start of the text that fits in `columns`, cut between words where it has spaces.
    static func fitting(_ s: String, columns limit: Int) -> Substring {
        var used = 0
        var end = s.startIndex
        for i in s.indices {
            used += s[i].isWide ? 2 : 1
            if used > limit { break }
            end = s.index(after: i)
        }
        let cut = s[..<end]
        guard end < s.endIndex, let space = cut.lastIndex(of: " ") else { return cut }
        return cut[..<space]
    }
}
