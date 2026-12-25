import Foundation
import NaturalLanguage

// A session is held in one language, chosen before it starts and saved with it. The engine has no code for any one
// language: what differs is data (`SessionLanguage`), and the text rules below hold for every language.
// To add a language, add its entry to `SessionLanguage.all` and its wording to `SessionText.wording`
// (DEVELOPER.md, "Languages").

/// A language a session can be held in.
struct SessionLanguage: Identifiable, Hashable, Sendable {
    /// Saved in the session's meta.json.
    let id: String
    /// In Settings and menus, which stay in English: "Spanish (Mexico)".
    let name: String
    /// The locale Apple's on-device recognizer is asked for.
    let recognizer: String
    /// What the prompts call the language the models write in. nil: the prompts' own language, so nothing is added.
    let writtenAs: String?
    /// The table of fixed wording its content is labelled in (a key of `SessionText.wording`). nil: English.
    var wording: String? = nil
    // Extras that only English has, tuned on real sessions. No language needs one: Claude does the same job without.
    /// "Hey Theseus" starts a question. In other languages people use the Ask button, the hotkey or the keyboard.
    var wakePhrase = false
    /// Phrases of doubt ("don't quote me") bring the next check forward.
    var doubtPhrases = false
    /// "Numbers don't add up" notes, which the code double-checks against number words that sound alike.
    var sumNotes = false
    /// Offered, but not yet tried in enough real conversations: the apps say so where the language is chosen.
    var experimental = false
    /// A stretch the recognizer hands over all at once (`Transcriber.longResult`) is cut at its pauses into
    /// speaker turns. Off for English only, whose lines are made exactly as they were before other languages.
    var cutsLongResults = true

    static let english = SessionLanguage(id: "en", name: "English (US)", recognizer: "en-US", writtenAs: nil,
                                         wakePhrase: true, doubtPhrases: true, sumNotes: true, cutsLongResults: false)
    static let chinese = SessionLanguage(id: "zh-Hans", name: "Chinese (Mandarin)", recognizer: "zh-CN",
                                         writtenAs: "Simplified Chinese (Mandarin)", wording: "zh-Hans", experimental: true)

    /// English as another region speaks and spells it: the same prompts and extras as English (US), heard by that
    /// region's recognizer. Its id is the recognizer's locale.
    private static func english(_ region: String, _ locale: String) -> SessionLanguage {
        SessionLanguage(id: locale, name: "English (\(region))", recognizer: locale, writtenAs: nil,
                        wakePhrase: true, doubtPhrases: true, sumNotes: true, experimental: true, cutsLongResults: false)
    }

    /// Any other language. Its id is the recognizer's locale; `written` is its name in the prompts, and `wording`
    /// its table in `SessionText.wording` (regions that write alike share one).
    private static func other(_ name: String, _ locale: String, written: String, wording: String) -> SessionLanguage {
        SessionLanguage(id: locale, name: name, recognizer: locale, writtenAs: written, wording: wording, experimental: true)
    }

    /// Every language Theseus knows: one entry for each locale of Apple's recognizer that was looked at. The apps
    /// offer the ones the device's recognizer supports (`ModelSetup.supportedLanguages`). In each family the first
    /// entry is the one a bare code means on the command line ("es" is Spanish as in Spain).
    /// Odia has no wording of its own yet: its cards and map are written in Odia and labelled in English.
    /// Left out on purpose: Kashmiri (ks-IN) and Maithili (mai-IN), where neither the wording nor what the models
    /// write could be checked at all, and "Multiple languages (India)" (mul-IN), which mixes languages in one session.
    static let all: [SessionLanguage] = [
        .english,
        english("Australia", "en-AU"), english("Canada", "en-CA"), english("India", "en-IN"), english("Ireland", "en-IE"),
        english("New Zealand", "en-NZ"), english("Singapore", "en-SG"), english("South Africa", "en-ZA"), english("UK", "en-GB"),
        .chinese,
        other("Chinese (Mandarin, Taiwan)", "zh-TW", written: "Traditional Chinese (Mandarin, as written in Taiwan)", wording: "zh-Hant"),
        other("Cantonese (Hong Kong)", "zh-HK", written: "Cantonese (written in Traditional Chinese characters, as in Hong Kong)", wording: "yue-Hant"),
        other("Cantonese (China mainland)", "yue-CN", written: "Cantonese (written in Simplified Chinese characters)", wording: "yue-Hans"),
        other("Bengali", "bn-IN", written: "Bengali", wording: "bn"),
        other("French (France)", "fr-FR", written: "French", wording: "fr"),
        other("French (Belgium)", "fr-BE", written: "French as used in Belgium", wording: "fr"),
        other("French (Canada)", "fr-CA", written: "Canadian French", wording: "fr"),
        other("French (Switzerland)", "fr-CH", written: "French as used in Switzerland", wording: "fr"),
        other("German (Germany)", "de-DE", written: "German", wording: "de"),
        other("German (Austria)", "de-AT", written: "German as used in Austria", wording: "de"),
        other("German (Switzerland)", "de-CH", written: "Swiss Standard German (written with ss, never ß)", wording: "de-CH"),
        other("Gujarati", "gu-IN", written: "Gujarati", wording: "gu"),
        other("Hindi", "hi-IN", written: "Hindi", wording: "hi"),
        other("Italian (Italy)", "it-IT", written: "Italian", wording: "it"),
        other("Italian (Switzerland)", "it-CH", written: "Italian as used in Switzerland", wording: "it"),
        other("Japanese", "ja-JP", written: "Japanese", wording: "ja"),
        other("Kannada", "kn-IN", written: "Kannada", wording: "kn"),
        other("Korean", "ko-KR", written: "Korean", wording: "ko"),
        other("Malayalam", "ml-IN", written: "Malayalam", wording: "ml"),
        other("Marathi", "mr-IN", written: "Marathi", wording: "mr"),
        other("Nepali", "ne-IN", written: "Nepali", wording: "ne"),
        SessionLanguage(id: "or-IN", name: "Odia", recognizer: "or-IN", writtenAs: "Odia", experimental: true),   // labelled in English
        other("Portuguese (Brazil)", "pt-BR", written: "Brazilian Portuguese", wording: "pt-BR"),
        other("Portuguese (Portugal)", "pt-PT", written: "European Portuguese", wording: "pt-PT"),
        other("Punjabi", "pa-IN", written: "Punjabi (in Gurmukhi script)", wording: "pa"),
        other("Spanish (Spain)", "es-ES", written: "Spanish", wording: "es"),
        other("Spanish (Chile)", "es-CL", written: "Spanish as used in Chile", wording: "es"),
        other("Spanish (Mexico)", "es-MX", written: "Mexican Spanish", wording: "es"),
        other("Spanish (US)", "es-US", written: "Spanish as used in the United States", wording: "es"),
        other("Tamil", "ta-IN", written: "Tamil", wording: "ta"),
        other("Telugu", "te-IN", written: "Telugu", wording: "te"),
        other("Urdu", "ur-IN", written: "Urdu", wording: "ur"),
    ]

    /// The name where the language is chosen and nothing else says it is experimental: "Chinese (Mandarin), experimental".
    var listName: String { experimental ? "\(name), experimental" : name }

    /// "Spanish" for "Spanish (Mexico)": the menus list languages of one family together.
    var family: String { name.range(of: " (").map { String(name[..<$0.lowerBound]) } ?? name }

    /// "Mexico" for "Spanish (Mexico)": what tells it from the others of its family. nil when the name has no such part.
    var variant: String? {
        guard let open = name.range(of: " ("), name.hasSuffix(")") else { return nil }
        return String(name[open.upperBound...].dropLast())
    }

    var locale: Locale { Locale(identifier: recognizer) }

    /// Written from right to left (Urdu): the session's content is laid out that way round.
    var rightToLeft: Bool { Locale.Language(identifier: recognizer).characterDirection == .rightToLeft }

    /// The language saved with a session. One this version doesn't know (or none) is English.
    static func saved(_ id: String?) -> SessionLanguage { all.first { $0.id == id } ?? .english }

    /// For the command line: an id or a recognizer locale ("zh-Hans", "es-MX"), a bare language code ("zh", "es":
    /// the first of that family), or the start of a name ("chinese", "spanish (mex").
    static func matching(_ text: String) -> SessionLanguage? {
        let t = text.lowercased()
        return all.first { $0.id.lowercased() == t || $0.recognizer.lowercased() == t }
            ?? all.first { $0.id.prefix { $0 != "-" }.lowercased() == t }
            ?? all.first { $0.name.lowercased().hasPrefix(t) }
    }

    /// The languages to choose from, as the menus list them: the ones that are not experimental, then the rest with
    /// each family together, the families by name and a family's regions in the order of `all` (its main one first).
    static func grouped(_ languages: [SessionLanguage]) -> (settled: [SessionLanguage], experimental: [(family: String, languages: [SessionLanguage])]) {
        var families: [(family: String, languages: [SessionLanguage])] = []
        for l in languages where l.experimental {
            if let i = families.firstIndex(where: { $0.family == l.family }) { families[i].languages.append(l) }
            else { families.append((l.family, [l])) }
        }
        families.sort { $0.family.localizedStandardCompare($1.family) == .orderedAscending }
        return (languages.filter { !$0.experimental }, families)
    }

    /// What Apple's language recognizer calls the language as it is written: "fr" for every French, and Chinese by
    /// its characters, Cantonese included.
    var written: NLLanguage {
        let l = Locale.Language(identifier: recognizer), code = l.languageCode?.identifier ?? "en"
        guard code == "zh" || code == "yue" else { return NLLanguage(code) }
        return l.script == .hanTraditional ? .traditionalChinese : .simplifiedChinese
    }

    /// The language a question was typed in, for an answer outside any session (a project's page). A name or a term in
    /// another script doesn't decide it: "Priya 说了什么？" is Chinese and "What did 小王 say?" is English. So is a
    /// question too short to tell ("Priya?"). Of a language's regions it is the one in Settings, else the first.
    /// Apple's recognizer doesn't know Nepali: a question in it is taken for Hindi.
    static func of(_ text: String) -> SessionLanguage {
        let words = Words.tokens(text), unspaced = words.filter { $0.contains(where: \.isUnspaced) }
        let telling = unspaced.count * 2 >= words.count ? unspaced : words.filter { !$0.contains(where: \.isUnspaced) }
        let r = NLLanguageRecognizer()
        r.languageConstraints = Array(Set(all.map(\.written)))
        r.processString(Words.join(telling))
        guard let found = r.languageHypotheses(withMaximum: 1).first, found.value >= 0.6 else { return .english }
        let usual = preferred
        return usual.written == found.key ? usual : all.first { $0.written == found.key } ?? .english
    }

    /// Settings: the language a new session starts in.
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
