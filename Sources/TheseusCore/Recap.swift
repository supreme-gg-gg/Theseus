import Foundation

// Past sessions: a small index entry per session (summary.json) and a one-screen recap built from the map and cards.
// No AppKit or SwiftUI here, so the iOS app can reuse it as is. Nothing here calls a model: the recap is assembled
// from what the session already produced (topic summaries, claim status, gaps, cards), so it is free and instant.

/// What the session list needs, written next to meta.json whenever the session changes.
struct SessionSummary: Codable, Identifiable, Hashable {
    var id: String
    var title: String
    var createdAt: Date
    var updatedAt: Date
    var minutes: Double
    var lines: Int
    var cards: Int
    var centralQuestion: String
    var topics: [String]
    /// Estimated model spend in US$ (live sessions), and the median seconds from hearing a claim
    /// to its card: measurements for tuning, not shown in the app.
    var costUSD: Double? = nil
    var medianCardLatency: Double? = nil
    /// Reasoning notes that weren't dismissed; nil in sessions saved before they existed.
    var notes: Int? = nil
    /// Folder on disk; filled in when loaded, not stored.
    var path: String = ""
    /// The project's id, from meta.json; not stored here either.
    var project: String? = nil
    /// It has recorded audio (podcast mode), so an episode can be exported from it.
    var hasAudio: Bool { !path.isEmpty && EpisodeAudio.exists(in: URL(fileURLWithPath: path)) }

    private enum CodingKeys: String, CodingKey {
        case id, title, createdAt, updatedAt, minutes, lines, cards, centralQuestion, topics, costUSD, medianCardLatency, notes
    }

    /// The meta title unless it is the automatic "Discussion <date>", then the central question.
    var displayTitle: String { Self.displayTitle(title: title, centralQuestion: centralQuestion) }

    /// The title both apps show: the one you gave it, else the central question once there is one.
    static func displayTitle(title: String, centralQuestion: String) -> String {
        isAutoTitle(title) && !centralQuestion.isEmpty && centralQuestion != "Discussion" ? centralQuestion : title
    }

    static func isAutoTitle(_ t: String) -> Bool { t.isEmpty || t.hasPrefix("Discussion 20") }

    static func make(meta: SessionMeta, lines: [TranscriptLine], cards: [Card], notes: [ReasoningNote] = [],
                     map: ArgumentMap, dir: URL, cost: Double? = nil) -> SessionSummary {
        var s = SessionSummary(id: meta.id, title: meta.title, createdAt: meta.createdAt,
                               updatedAt: lines.last?.at ?? meta.createdAt, minutes: Session.talkTime(lines) / 60,
                               lines: lines.count, cards: cards.count, centralQuestion: map.centralQuestion,
                               topics: map.discussedTopics.map(\.label))
        s.path = canonicalPath(dir)
        s.project = meta.project
        let kept = notes.filter { !$0.dismissed }.count
        if kept > 0 { s.notes = kept }
        if let cost, cost > 0 { s.costUSD = (cost * 1000).rounded() / 1000 }
        let lat = cards.compactMap(\.latency).sorted()
        if !lat.isEmpty { s.medianCardLatency = (lat[lat.count / 2] * 10).rounded() / 10 }
        return s
    }

    /// One spelling per folder (/tmp vs /private/tmp, trailing slashes), so the open session matches its list entry.
    static func canonicalPath(_ url: URL) -> String { url.resolvingSymlinksInPath().standardizedFileURL.path }

    /// summary.json if present, else built from the session files (sessions saved before the library existed).
    static func load(dir: URL) -> SessionSummary? {
        if var s = Files.readJSON(dir.appendingPathComponent("summary.json"), as: SessionSummary.self) {
            if let meta = Files.readJSON(dir.appendingPathComponent("meta.json"), as: SessionMeta.self) {
                s.title = meta.title
                s.project = meta.project
            }
            s.path = canonicalPath(dir)
            return s
        }
        guard let meta = Files.readJSON(dir.appendingPathComponent("meta.json"), as: SessionMeta.self) else { return nil }
        let d = JSONDecoder(); d.dateDecodingStrategy = .iso8601
        let text = (try? String(contentsOf: dir.appendingPathComponent("transcript.jsonl"), encoding: .utf8)) ?? ""
        let lines = text.split(separator: "\n").compactMap { try? d.decode(TranscriptLine.self, from: Data($0.utf8)) }
        let cards = Files.readJSON(dir.appendingPathComponent("cards.json"), as: [Card].self) ?? []
        let map = Files.readJSON(dir.appendingPathComponent("map.json"), as: ArgumentMap.self) ?? ArgumentMap()
        let notes = Files.readJSON(dir.appendingPathComponent("notes.json"), as: [ReasoningNote].self) ?? []
        let s = make(meta: meta, lines: lines, cards: cards, notes: notes, map: map, dir: dir)
        Files.writeJSON(s, to: dir.appendingPathComponent("summary.json"))
        return s
    }

    /// Every session under a library folder that has something in it, newest first.
    static func all(in root: URL) -> [SessionSummary] {
        let dirs = (try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? []
        return dirs.compactMap { load(dir: $0) }.filter { $0.lines > 0 || $0.hasAudio }.sorted { $0.createdAt > $1.createdAt }
    }

    func matches(_ query: String) -> Bool {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        if q.isEmpty { return true }
        return ([title, centralQuestion] + topics).contains { $0.lowercased().contains(q) }
    }
}

/// The one-screen recap: what was discussed, what was checked, what is still unsettled.
struct Recap {
    struct Topic: Identifiable {
        var id: String
        var label: String
        var summary: String
        var firstLine: Int
        var drift: Drift
        var agreed: [String]
        var contested: [String]
        var open: [String]      // unresolved claims and open questions
        var gaps: [String]      // sub-questions nobody explored
        var checked: Int        // cards linked to this topic
        /// The topics grouped under this one, at any depth, in the order they came up. Each point is listed once, under
        /// the topic it belongs to.
        var subtopics: [Topic] = []

        /// Only a heading the global pass put over other topics: nothing was said on it itself.
        var isHeading: Bool {
            !subtopics.isEmpty && summary.isEmpty && agreed.isEmpty && contested.isEmpty && open.isEmpty && gaps.isEmpty
        }
    }
    struct Checked: Identifiable {
        var id: String
        var about: String
        var headline: String
        var verdict: Verdict
        var line: Int?
        var url: String?
    }

    var title: String
    var date: Date
    var minutes: Double
    var centralQuestion: String
    var topics: [Topic]
    var notDiscussed: [String]   // outline topics never reached
    var checked: [Checked]
    /// Reasoning notes nobody dismissed, in the order they came up.
    var notes: [ReasoningNote] = []
    /// The session's language: the recap's own words (headings, counts, where a point stands) are in it.
    var language: SessionLanguage = .english

    /// Every topic, nested ones too, without mere headings.
    var allTopics: [Topic] { topics.flatMap { [$0] + $0.subtopics }.filter { !$0.isHeading } }

    var unsettledCount: Int { allTopics.reduce(0) { $0 + $1.contested.count + $1.open.count } }

    /// The header line under the title on both apps: "12 min · 3 topics · 4 checked".
    var stats: String {
        let l = language
        return [l.text(.minutes, max(1, Int(minutes.rounded()))), l.count(allTopics.count, .topic, .topics),
                l.text(.checkedCount, checked.count)].joined(separator: " · ")
    }

    /// What is left to pick up next time, or nil when everything was settled and explored.
    var followUp: String? {
        let gaps = allTopics.reduce(0) { $0 + $1.gaps.count }
        let l = language
        var parts: [String] = []
        if unsettledCount > 0 { parts.append(l.count(unsettledCount, .pointUnsettled, .pointsUnsettled)) }
        if gaps > 0 { parts.append(l.count(gaps, .questionUnexplored, .questionsUnexplored)) }
        return parts.isEmpty ? nil : parts.joined(separator: l[.comma]) + l[.worthPickingUp]
    }

    static func make(meta: SessionMeta, lines: [TranscriptLine], cards: [Card], notes: [ReasoningNote] = [],
                     map: ArgumentMap) -> Recap {
        let summary = SessionSummary.make(meta: meta, lines: lines, cards: cards, map: map, dir: URL(fileURLWithPath: "/"))
        let language = SessionLanguage.saved(meta.language)
        var topics: [Topic] = []
        // Cards saved before they recorded their line: the last line said before the card appeared.
        let lineOfCard: [String: Int] = Dictionary(cards.compactMap { c in
            lines.last(where: { $0.at <= c.createdAt }).map { (c.id, $0.n) } }, uniquingKeysWith: { a, _ in a })
        let cardsByNode = cards.byNode(map)
        /// A topic with the points that are its own, not those of the topics grouped under it.
        func recap(_ t: MapNode, firstLine: Int) -> Topic {
            var agreed: [String] = [], contested: [String] = [], open: [String] = [], gaps: [String] = []
            let ids = map.ownPoints(of: t.id)
            for id in ids where id != t.id {
                guard let n = map.node(id) else { continue }
                switch n.type {
                case .claim:
                    switch n.status {
                    case "agreed": agreed.append(n.label)
                    case "contested": contested.append(n.label)
                    case "open": open.append(n.label)
                    default: break
                    }
                case .question: open.append(n.label)
                case .gap: gaps.append(n.label)
                default: break
                }
            }
            let checked = ids.reduce(0) { $0 + (cardsByNode[$1]?.count ?? 0) }
            return Topic(id: t.id, label: language.shown(t.label), summary: t.summary, firstLine: firstLine, drift: t.drift,
                         agreed: agreed, contested: contested, open: open, gaps: gaps, checked: checked)
        }
        for t in map.topics {
            // An outline topic nobody took up can still have ended up over topics that were discussed.
            guard let first = map.firstDiscussed(t.id) else { continue }
            var topic = recap(t, firstLine: first)
            topic.subtopics = map.nestedTopics(of: t.id).compactMap { n in map.firstDiscussed(n.id).map { recap(n, firstLine: $0) } }
                .sorted { $0.firstLine < $1.firstLine }
            topics.append(topic)
        }
        topics.sort { $0.firstLine < $1.firstLine }
        let checked = cards.filter { ($0.origin == .proactive || $0.kind == .factCheck) && $0.moments == nil }
            .sorted { $0.createdAt < $1.createdAt }
            .map { Checked(id: $0.id, about: $0.about, headline: $0.headline, verdict: $0.verdict,
                           line: $0.line ?? lineOfCard[$0.id], url: $0.sources.first?.url) }
        return Recap(title: summary.displayTitle, date: meta.createdAt, minutes: summary.minutes,
                     centralQuestion: map.centralQuestion, topics: topics,
                     notDiscussed: map.undiscussedTopics.map(\.label), checked: checked,
                     notes: notes.filter { !$0.dismissed }.sorted { $0.line < $1.line }, language: language)
    }

    /// Plain Markdown, for copying into notes or show notes.
    var markdown: String {
        let l = language
        let df = DateFormatter(); df.dateStyle = .medium; df.timeStyle = .short
        if let locale = l.dateLocale { df.locale = locale }
        // "**Central question:** …": a space after the bold part where the language's colon doesn't bring its own.
        func bold(_ t: SessionText) -> String { "**\(l[t])**" + (l[.colon].hasSuffix(" ") ? " " : "") }
        func list(_ t: SessionText, _ items: [String]) -> String {
            items.isEmpty ? "" : "- " + l[t] + l[.colon] + items.joined(separator: l[.semicolon]) + "\n"
        }
        var md = "# \(title)\n\n\(df.string(from: date)) · \(l.text(.minutes, Int(minutes.rounded())))\n\n"
        if !centralQuestion.isEmpty && centralQuestion != title { md += "\(bold(.centralQuestion))\(centralQuestion)\n\n" }
        md += "## \(l[.topicsHeading])\n\n"
        for (t, mark) in topics.flatMap({ t in [(t, "###")] + t.subtopics.map { ($0, "####") } }) {
            md += "\(mark) \(t.label)\(t.drift == .onTrack ? "" : l.text(.inBrackets, l[t.drift == .tangent ? .tangentLower : .offTrackLower]))\n\n"
            if !t.summary.isEmpty { md += "\(t.summary)\n\n" }
            md += list(.agreed, t.agreed) + list(.contested, t.contested) + list(.unresolved, t.open) + list(.notExplored, t.gaps)
            md += "\n"
        }
        if !notDiscussed.isEmpty { md += bold(.plannedNotDiscussedLower) + notDiscussed.joined(separator: l[.semicolon]) + "\n\n" }
        if !checked.isEmpty {
            md += "## \(l[.checkedHeading])\n\n"
            for c in checked {
                md += "- **\(c.headline)**\(l.text(.inBrackets, c.verdict.word(in: l)))\(c.line.map { " · L\($0)" } ?? "")"
                if let u = c.url { md += " · [\(l[.sourceLink])](\(u))" }
                md += "\n"
            }
        }
        if !notes.isEmpty {
            md += "\n## \(l[.reasoningToRevisit])\n\n"
            for n in notes { md += "- **\(n.headline)** · L\(n.line)\(l[.colon])\(l.quoted(n.quote))\(l[.afterQuote])\(n.detail)\n" }
        }
        return md
    }
}
