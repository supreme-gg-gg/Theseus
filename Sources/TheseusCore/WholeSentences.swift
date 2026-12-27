import Foundation
import NaturalLanguage

/// A saved quote is the few words that show something, and on their own they can be unclear or sound like more than was
/// meant. On screen they are shown as the whole sentences they are part of. What is saved stays as it is.
enum WholeSentences {
    /// In columns (`String.columns`), so about 120 Chinese characters.
    static let most = 240
    /// Shorter than this, the sentence next to it is shown too.
    static let short = 90
    /// One sentence that is longer than `most` can't be cut at a sentence's end: it is shown whole up to this.
    static let longestOne = 320

    /// The sentences around `quote`, which is in line `n`. Only ever words of that line's speaker. The quote itself when it
    /// can't be found, and with "…" where it was cut when its sentence is too long.
    static func around(_ quote: String, line n: Int, in lines: [TranscriptLine]) -> String {
        guard let at = lines.firstIndex(where: { $0.n == n }), let inLine = find(quote, in: lines[at].text) else { return quote }
        // The same person's lines right before and after: a sentence can go on into the next one.
        func same(_ i: Int) -> Bool { lines.indices.contains(i) && !lines[i].ask && lines[i].speaker == lines[at].speaker }
        var from = at, to = at
        if lines[at].speaker != nil {   // without labels the next line may be anybody's
            while from > at - 2, same(from - 1) { from -= 1 }
            while to < at + 2, same(to + 1) { to += 1 }
        }
        var run = "", offset = 0
        for i in from...to {
            if let last = run.last, !last.isWide { run += " " }
            if i == at { offset = run.count }
            run += lines[i].text
        }
        let range = run.index(run.startIndex, offsetBy: offset + inLine.lowerBound)..<run.index(run.startIndex, offsetBy: offset + inLine.upperBound)
        return pick(range, in: run) ?? clipped(quote, range, in: run)
    }

    /// The first sentences of a line, as many as fit.
    static func opening(_ line: String) -> String {
        let all = sentences(of: line)
        guard var end = all.first?.upperBound else { return line }
        for s in all.dropFirst() where line[..<s.upperBound].reduce(0, { $0 + ($1.isWide ? 2 : 1) }) <= most { end = s.upperBound }
        return line[..<end].trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Part of a sentence that is too long to show, marked as part of one.
    private static func clipped(_ quote: String, _ range: Range<String.Index>, in s: String) -> String {
        let all = sentences(of: s)
        func bare(_ r: Range<String.Index>) -> Bool { !s[r].contains { $0.isLetter || $0.isNumber } }
        let starts = all.contains { $0.contains(range.lowerBound) && bare($0.lowerBound..<range.lowerBound) }
        let ends = all.contains { $0.lowerBound < range.upperBound && range.upperBound <= $0.upperBound && bare(range.upperBound..<$0.upperBound) }
        return (starts ? "" : "…") + quote + (ends ? "" : "…")
    }

    /// nil when it would be too long.
    private static func pick(_ range: Range<String.Index>, in s: String) -> String? {
        let all = sentences(of: s)
        guard var a = all.firstIndex(where: { $0.overlaps(range) }), var b = all.lastIndex(where: { $0.overlaps(range) }) else { return nil }
        func text(_ i: Int, _ j: Int) -> String { s[all[i].lowerBound..<all[j].upperBound].trimmingCharacters(in: .whitespacesAndNewlines) }
        guard text(a, b).columns <= (a == b ? longestOne : most) else { return nil }
        if text(a, b).columns < short {
            // What comes before explains more often than what comes after.
            if a > 0, text(a - 1, b).columns <= most { a -= 1 } else if b + 1 < all.count, text(a, b + 1).columns <= most { b += 1 }
        }
        return text(a, b)
    }

    private static func sentences(of s: String) -> [Range<String.Index>] {
        let t = NLTokenizer(unit: .sentence)
        t.string = s
        // A full stop also follows a short number or an abbreviation ("am 3. Mai", "z. B.", "EE. UU."): no sentence ends there.
        return t.tokens(for: s.startIndex..<s.endIndex).reduce(into: []) { all, next in
            if let last = all.last, goesOn(s[last], s[next]) { all[all.count - 1] = last.lowerBound..<next.upperBound } else { all.append(next) }
        }
    }

    private static func goesOn(_ before: Substring, _ after: Substring) -> Bool {
        let b = before.trimmingCharacters(in: .whitespacesAndNewlines)
        guard b.last == "." else { return false }
        let word = b.dropLast().reversed().prefix { $0.isLetter || $0.isNumber }.reversed()
        return after.first?.isLowercase == true || word.count == 1 || word.count == 2 && (word.allSatisfy(\.isNumber) || word[word.startIndex].isUppercase)
    }

    /// Where the words are, whatever the punctuation and capitals between them, in characters.
    private static func find(_ quote: String, in text: String) -> Range<Int>? {
        func plain(_ c: Character) -> Bool { c.isLetter || c.isNumber }
        let q = quote.lowercased().filter(plain).map { $0 }
        let t = text.enumerated().filter { plain($0.element) }.map { (at: $0.offset, c: Character(String($0.element).lowercased().prefix(1).description)) }
        guard !q.isEmpty, q.count <= t.count else { return nil }
        for i in 0...(t.count - q.count) where t[i].c == q[0] && (0..<q.count).allSatisfy({ t[i + $0].c == q[$0] }) {
            return t[i].at..<(t[i + q.count - 1].at + 1)
        }
        return nil
    }
}
