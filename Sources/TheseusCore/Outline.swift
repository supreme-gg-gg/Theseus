import Foundation

/// What the session takes from the outline in code. The model reads the outline itself, as it was written.
enum Outline {
    /// A topic's label on the map is at most this long, in columns (`String.columns`: 80 letters, or 40 Chinese characters).
    static let maxLabel = 80

    /// The lines at the top level, without bullets, numbers and heading marks.
    static func lines(_ outline: String) -> [String] {
        outline.split(whereSeparator: \.isNewline).compactMap { raw in
            let line = String(raw)
            guard !line.hasPrefix(" "), !line.hasPrefix("\t") else { return nil }
            var t = line.trimmingCharacters(in: .whitespaces)
            for prefix in ["### ", "## ", "# ", "- ", "* ", "• "] where t.hasPrefix(prefix) { t = String(t.dropFirst(prefix.count)) }
            if let r = t.range(of: #"^\d+[.)]\s+"#, options: .regularExpression) { t = String(t[r.upperBound...]) }
            else if let r = t.range(of: #"^\d+[、．]\s*"#, options: .regularExpression) { t = String(t[r.upperBound...]) }
            t = t.trimmingCharacters(in: .whitespaces)
            return t.isEmpty ? nil : t
        }
    }

    /// The topics to put on the map before anyone has spoken: every short line, and the question in a long one.
    /// A long line without a question is a note.
    static func topics(_ outline: String) -> [String] {
        lines(outline).compactMap { line in
            if line.columns <= maxLabel { return line.isLabel ? line : nil }
            return question(in: line)
        }
    }

    /// The first question in a line, without a "Label:" before it, cut between words to fit a label.
    static func question(in line: String) -> String? {
        var found: String?
        line.enumerateSubstrings(in: line.startIndex..., options: .bySentences) { sentence, _, _, stop in
            let s = (sentence ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            if let last = s.last(where: { !"\"”’')」』）".contains($0) }), "?？؟".contains(last) { found = s; stop = true }
        }
        guard var q = found else { return nil }
        // "Main question: …": a few words and a colon, with the question after it.
        if let colon = q.range(of: ": ") ?? q.range(of: "："), String(q[..<colon.lowerBound]).wordCount <= 4 {
            q = String(q[colon.upperBound...]).trimmingCharacters(in: .whitespaces)
        }
        q = q.prefix(1).uppercased() + q.dropFirst()
        guard q.columns > maxLabel else { return q.isLabel ? q : nil }
        return Words.fitting(q, columns: maxLabel - 1).trimmingCharacters(in: CharacterSet(charactersIn: " ,;:–-，；：、")) + "…"
    }
}
