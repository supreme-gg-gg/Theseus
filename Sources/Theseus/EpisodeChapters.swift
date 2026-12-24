import Foundation

// Chapters (podcast mode): a list of times and titles to paste into an episode's description, made from the map's
// topics. Apple Podcasts and Spotify both read it. Nothing is sent anywhere and no model is called: `TopicVisits`
// reads from the map's log which topic each line was on, `WordMatch` finds those lines in the recording by their
// words, and `ChapterPlan` turns that into chapters of the episode as it is trimmed and cut now.

// MARK: - A chapter

struct Chapter: Identifiable, Equatable, Sendable {
    /// The first transcript line of the talk it is named after. It stays the same when the trim or the cuts change, so
    /// a title that was edited stays with its chapter.
    var id: Int
    /// Where it starts in the saved episode, in seconds. The first one starts at 0.
    var seconds: Double
    var title: String
}

enum ChapterList {
    /// Apple Podcasts and Spotify show no chapters when there are fewer.
    static let fewest = 3

    /// What both read: `00:12:34 Title`, a line for each.
    static func text(_ chapters: [Chapter]) -> String {
        chapters.map { "\(stamp($0.seconds)) \($0.title)\n" }.joined()
    }

    /// Rounded down, so that a chapter never starts after its first word.
    static func stamp(_ seconds: Double) -> String {
        let s = max(0, Int(seconds))
        return String(format: "%02d:%02d:%02d", s / 3600, s % 3600 / 60, s % 60)
    }
}

enum ChapterTitle {
    /// Apple's advice. Spotify's is under 40, but a label that is a little longer reads better whole than cut off.
    static let longest = 45
    private static let small: Set<String> = ["a", "an", "the", "and", "but", "or", "nor", "for", "of", "in", "on", "at", "to", "by", "as", "if", "vs", "via", "with", "from"]

    /// A map label as a chapter title: short, on one line, with title capitals.
    static func from(_ label: String) -> String {
        var text = line(label)
        while let last = text.last, ".,;:".contains(last) { text.removeLast() }
        let words = shortened(text).split(separator: " ").map(String.init)
        return words.enumerated().map { i, w in capitalized(w, always: i == 0 || i == words.count - 1) }.joined(separator: " ")
    }

    /// Any text on one line, so that it can't break the list.
    static func line(_ text: String) -> String { text.split(whereSeparator: \.isWhitespace).joined(separator: " ") }

    /// The first clause when that is enough of it, or else as many words as fit.
    private static func shortened(_ text: String) -> String {
        guard text.count > longest else { return text }
        if let end = text.range(of: #"[,;:(–—]| - "#, options: .regularExpression)?.lowerBound {
            let clause = text[..<end].trimmingCharacters(in: .whitespaces)
            if clause.count <= longest, clause.split(separator: " ").count >= 3 { return clause }
        }
        var words: [Substring] = []
        for w in text.split(separator: " ") {
            guard words.joined(separator: " ").count + 1 + w.count < longest else { break }
            words.append(w)
        }
        while words.count > 1, let last = words.last, small.contains(last.lowercased()) { words.removeLast() }
        let start = words.isEmpty ? String(text.prefix(longest - 1)) : words.joined(separator: " ")
        return start.trimmingCharacters(in: CharacterSet(charactersIn: " ,;:")) + "…"
    }

    private static func capitalized(_ word: String, always: Bool) -> String {
        if word.contains("-"), !word.hasPrefix("-") {   // Car-Free
            return word.split(separator: "-", omittingEmptySubsequences: false).enumerated().map { capitalized(String($1), always: always && $0 == 0) }.joined(separator: "-")
        }
        if word.contains(where: \.isUppercase) || (!always && small.contains(word)) { return word }   // AI, iPhone
        guard let first = word.firstIndex(where: \.isLetter), !word[..<first].contains(where: \.isNumber) else { return word }   // 20th
        return word.replacingCharacters(in: first...first, with: word[first].uppercased())
    }
}

// MARK: - Which topic the talk was on

/// A stretch of the transcript on one topic.
struct TopicVisit: Equatable, Sendable {
    var topic: String
    /// The first line on it, and the last.
    var from: Int
    var to: Int
}

enum TopicVisits {
    /// The topics in the order the talk was on them. From the map's log (`map-edits.jsonl`), which has every decision
    /// about where the talk is; for a session without one, from where each point first came up.
    static func visits(map: ArgumentMap, log: String, lineCount: Int) -> [TopicVisit] {
        guard lineCount > 0 else { return [] }
        var topicOf = [String?](repeating: nil, count: lineCount + 1)
        var read = 0
        for raw in log.split(separator: "\n") {
            guard let entry = try? JSONSerialization.jsonObject(with: Data(raw.utf8)) as? [String: Any],
                  let id = entry["active_topic"] as? String, !id.isEmpty, let to = entry["line"] as? Int, to > read else { continue }
            let upTo = min(to, lineCount)
            defer { read = upTo }
            guard upTo > read, let topic = topic(id, in: map) else { continue }
            // The lines read in this step, from the first one on the topic. Logs from before that was kept say it only
            // for a topic that was new then.
            let first = entry["from_line"] as? Int ?? newTopicLine(id, entry) ?? read + 1
            for n in max(read + 1, min(first, upTo))...upTo { topicOf[n] = topic }
        }
        if !topicOf.contains(where: { $0 != nil }) {
            for (topic, lines) in map.linesByTopic(count: lineCount) { for n in lines { topicOf[n] = topic } }
        }
        var out: [TopicVisit] = []
        for n in 1...lineCount {
            // A line that nothing was decided about goes with the line before it.
            guard let topic = topicOf[n] ?? out.last?.topic else { continue }
            if out.last?.topic == topic { out[out.count - 1].to = n } else { out.append(TopicVisit(topic: topic, from: n, to: n)) }
        }
        return out
    }

    private static func newTopicLine(_ id: String, _ entry: [String: Any]) -> Int? {
        for change in entry["changes"] as? [[String: Any]] ?? [] where change["id"] as? String == id {
            let before = (change["before"] as? [String: Any])?["firstLine"] as? Int ?? 0
            if before == 0, let line = (change["after"] as? [String: Any])?["firstLine"] as? Int, line > 0 { return line }
        }
        return nil
    }

    /// The topic an id from the log stands for in the finished map: the node itself, what it was folded into, or the
    /// topic that holds that. Topics nested in another stay apart: the map grouped them only when it was tidied, and
    /// the groups make chapters of half an hour.
    private static func topic(_ id: String, in map: ArgumentMap) -> String? {
        var node = map.node(map.aliases?[id] ?? id)
        for _ in 0..<50 {
            guard let n = node, n.type != .root, n.id != ArgumentMap.earlierTopicsId else { return nil }
            if n.type == .thread { return n.id }
            node = map.node(n.parent)
        }
        return nil
    }
}

// MARK: - Where a line is in the recording

/// Finds the live transcript's words in the recording's, by what was said and never by the clock: a line's time is when
/// it was finished, and the takes are joined without the time between them.
enum WordMatch {
    /// For each word of `said`, the word of `heard` it is, or nil. The matches are in order.
    static func match(_ said: [String], _ heard: [String]) -> [Int?] {
        var out = [Int?](repeating: nil, count: said.count)
        // Four words in a row that come only once in both are the same place. Between two of those, two words are enough.
        match(said, heard, said.indices, heard.indices, run: 4, &out)
        var a = 0, b = 0
        for i in 0...said.count {
            guard i == said.count || out[i] != nil else { continue }
            let end = i == said.count ? heard.count : out[i]!
            if i > a, end > b { match(said, heard, a..<i, b..<end, run: 2, &out) }
            a = i + 1
            b = end + 1
        }
        return out
    }

    private static func match(_ said: [String], _ heard: [String], _ a: Range<Int>, _ b: Range<Int>, run: Int, _ out: inout [Int?]) {
        func once(_ words: [String], _ r: Range<Int>) -> [ArraySlice<String>: Int] {
            guard r.count >= run else { return [:] }
            var at: [ArraySlice<String>: Int] = [:], again = Set<ArraySlice<String>>()
            for i in r.lowerBound...(r.upperBound - run) {
                let key = words[i..<(i + run)]
                if at.updateValue(i, forKey: key) != nil { again.insert(key) }
            }
            return at.filter { !again.contains($0.key) }
        }
        let there = once(heard, b)
        let pairs = once(said, a).compactMap { key, i in there[key].map { (i, $0) } }.sorted { $0.0 < $1.0 }
        for (i, j) in longestInOrder(pairs) {
            for k in 0..<run where out[i + k] == nil { out[i + k] = j + k }
        }
        // From each match on in both directions, for as long as the words agree.
        for i in a.dropFirst() where out[i] == nil {
            if let j = out[i - 1], j + 1 < b.upperBound, said[i] == heard[j + 1], next(after: i, in: a, out).map({ $0 > j + 1 }) ?? true { out[i] = j + 1 }
        }
        for i in a.dropLast().reversed() where out[i] == nil {
            if let j = out[i + 1], j - 1 >= b.lowerBound, said[i] == heard[j - 1], previous(before: i, in: a, out).map({ $0 < j - 1 }) ?? true { out[i] = j - 1 }
        }
    }

    private static func next(after i: Int, in r: Range<Int>, _ out: [Int?]) -> Int? {
        var k = i + 1
        while k < r.upperBound { if let j = out[k] { return j }; k += 1 }
        return nil
    }
    private static func previous(before i: Int, in r: Range<Int>, _ out: [Int?]) -> Int? {
        var k = i - 1
        while k >= r.lowerBound { if let j = out[k] { return j }; k -= 1 }
        return nil
    }

    /// The most pairs whose second numbers rise as the first ones do. One place matched to another part of the talk
    /// doesn't fit between its neighbours and falls out.
    private static func longestInOrder(_ pairs: [(Int, Int)]) -> [(Int, Int)] {
        var ends: [Int] = [], before = [Int](repeating: -1, count: pairs.count)
        for i in pairs.indices {
            let at = ends.partitioningIndex { pairs[$0].1 >= pairs[i].1 }
            if at > 0 { before[i] = ends[at - 1] }
            if at == ends.count { ends.append(i) } else { ends[at] = i }
        }
        var out: [(Int, Int)] = []
        var i = ends.last ?? -1
        while i >= 0 { out.append(pairs[i]); i = before[i] }
        return out.reversed()
    }
}

// MARK: - The chapters

/// Where each topic starts in the recording. Made once for a recording; the chapters follow from it for any trim and cuts.
struct ChapterPlan: Sendable {
    struct Part: Equatable, Sendable {
        var visit: TopicVisit
        /// In seconds of the joined recording, in the quiet before its first word.
        var start: Double
    }

    let map: ArgumentMap
    private(set) var parts: [Part] = []
    /// Lines whose topic starts somewhere in the recording that couldn't be told: that talk stays with the chapter before.
    private(set) var unplaced: [Int] = []

    /// Apple advises chapters of two minutes or more and at most six an hour.
    static let shortest = 120.0, perHour = 6.0
    /// Spotify's own limit.
    static let least = 30.0
    /// A start is only used when it is known to within this many seconds.
    static let sure = 10.0

    /// `words`: the recording's, as `EditRules.tidied` gives them.
    init(map: ArgumentMap, visits: [TopicVisit], lines: [TranscriptLine], words: [TimedWord], quiet: EpisodeQuiet?) {
        self.map = map
        var said: [String] = [], lineOf: [Int] = []
        for l in lines where l.source != .typed {
            for w in EditRules.tokens(l.text) { said.append(w); lineOf.append(l.n) }
        }
        let heardAt = WordMatch.match(said, words.map { EditRules.token($0.text) })
        for v in visits {
            let from = lineOf.partitioningIndex { $0 >= v.from }, to = lineOf.partitioningIndex { $0 > v.to }
            // Said while nothing was recorded: not part of the episode at all.
            guard Self.recorded(heardAt, lineOf, from..<to), let first = (from..<to).first(where: { heardAt[$0] != nil }) else { continue }
            guard let word = Self.firstWord(from: from, first: first, heardAt, words) else {
                if parts.isEmpty { parts.append(Part(visit: v, start: 0)) } else { unplaced.append(v.from) }
                continue
            }
            let at = word == 0 ? 0 : quiet?.edge(between: words[word - 1], and: words[word], keeping: .second) ?? words[word].start
            parts.append(Part(visit: v, start: max(at, parts.last?.start ?? 0)))
        }
    }

    /// Whether a line of these words is in the recording: at least half of it, and three words.
    private static func recorded(_ heardAt: [Int?], _ lineOf: [Int], _ range: Range<Int>) -> Bool {
        var i = range.lowerBound
        while i < range.upperBound {
            var j = i, found = 0
            while j < range.upperBound, lineOf[j] == lineOf[i] { if heardAt[j] != nil { found += 1 }; j += 1 }
            if found >= 3, found * 2 >= j - i { return true }
            i = j
        }
        return false
    }

    /// The word of the recording that a visit starts with. `from` is its first word in the transcript and `first` the
    /// first of its words that was found. When those differ, the start is as many words earlier, but after the last
    /// word found before the visit. nil when that leaves too much room to say.
    private static func firstWord(from: Int, first: Int, _ heardAt: [Int?], _ words: [TimedWord]) -> Int? {
        let found = heardAt[first]!, lead = first - from
        let free = (heardAt[..<from].last { $0 != nil }.flatMap { $0 } ?? -1) + 1
        guard lead <= 5 || words[found].start - words[min(free, found)].start <= sure else { return nil }
        return max(min(free, found), found - lead)
    }

    // MARK: For an episode

    /// Talk between two chapter marks.
    private struct Block {
        var pieces: [(part: Part, seconds: Double)]
        var start: Double
        var seconds: Double { pieces.reduce(0) { $0 + $1.seconds } }
    }

    /// The chapters of the episode that `cut` leaves, with what was changed by hand: edited titles, and chapters that
    /// were taken out, whose talk joins the chapter before.
    func chapters(in cut: EpisodeSource.Cut, titles: [Int: String] = [:], removed: Set<Int> = []) -> [Chapter] {
        let rate = EpisodeLevels.sampleRate
        let length = Double(cut.count) / rate
        let starts = parts.enumerated().map { i, p in i == 0 ? 0 : Double(cut.played(from: cut.frames.lowerBound, to: Int(p.start * rate))) / rate }
        var blocks: [Block] = []
        for (i, p) in parts.enumerated() {
            let seconds = (i + 1 < parts.count ? starts[i + 1] : length) - starts[i]
            // Trimmed or cut away. (The first word of a topic in a cut starts it where the talk carries on.)
            if seconds >= 1 { blocks.append(Block(pieces: [(p, seconds)], start: starts[i])) }
        }
        joinShort(&blocks, length: length)

        var out: [Chapter] = [], named: [Block] = []
        for b in blocks {
            var title = title(of: b, after: named)
            if out.contains(where: { $0.title == title }) { title = ChapterTitle.from("Back to " + title) }
            named.append(b)
            out.append(Chapter(id: id(of: b), seconds: b.start, title: title))
        }
        for i in out.indices { if let edited = titles[out[i].id], !edited.isEmpty { out[i].title = edited } }
        while out.count > 1, let i = out.firstIndex(where: { removed.contains($0.id) }) { out.remove(at: i) }
        if !out.isEmpty { out[0].seconds = 0 }
        return out
    }

    /// Joins short stretches to a neighbour until every chapter is long enough and there aren't too many. In a short
    /// episode chapters may be shorter, and a third chapter may be, because with two there would be none at all.
    private func joinShort(_ blocks: inout [Block], length: Double) {
        let shortest = min(Self.shortest, max(Self.least, length / 8))
        let most = max(5, Int((length / 3600 * Self.perHour).rounded(.up)))
        func join(_ i: Int) { blocks[i].pieces += blocks.remove(at: i + 1).pieces }
        func joinSame() {
            var i = 0
            while i + 1 < blocks.count { if topic(of: blocks[i]) == topic(of: blocks[i + 1]) { join(i) } else { i += 1 } }
        }
        joinSame()
        while blocks.count > 1, let i = blocks.indices.min(by: { blocks[$0].seconds < blocks[$1].seconds }) {
            let seconds = blocks[i].seconds
            guard blocks.count > most || seconds < Self.least || (seconds < shortest && blocks.count > ChapterList.fewest) else { break }
            // Into the one before, so that the next chapter still starts where its topic does. Two short ones that the
            // map has grouped make a chapter of their own.
            if i == 0 { join(0) }
            else if i + 1 < blocks.count, blocks[i + 1].seconds < shortest, group([topic(of: blocks[i]), topic(of: blocks[i + 1])]) != nil,
                    group([topic(of: blocks[i - 1]), topic(of: blocks[i])]) == nil { join(i) }
            else { join(i - 1) }
            joinSame()
        }
    }

    /// Seconds on each topic of a block.
    private func share(_ b: Block) -> [(topic: String, seconds: Double)] {
        var out: [(topic: String, seconds: Double)] = []
        for p in b.pieces {
            if let i = out.firstIndex(where: { $0.topic == p.part.visit.topic }) { out[i].seconds += p.seconds } else { out.append((p.part.visit.topic, p.seconds)) }
        }
        return out.sorted { $0.seconds > $1.seconds }
    }

    /// What a block is about: the topic with most of its time, or else the topic the map has grouped them under.
    private func topic(of b: Block) -> String {
        let all = share(b)
        if all[0].seconds < b.seconds * 0.6, let group = group(all.map(\.topic)) { return group }
        return all[0].topic
    }

    /// The closest topic that holds all of these. Not the root, and not "Earlier topics", which is a drawer.
    private func group(_ topics: [String]) -> String? {
        func path(_ id: String) -> [String] {
            var out: [String] = [], at = map.node(id)
            while let n = at, n.type != .root, n.id != ArgumentMap.earlierTopicsId, !out.contains(n.id) { out.append(n.id); at = map.node(n.parent) }
            return out
        }
        guard let first = topics.first else { return nil }
        let others = topics.dropFirst().map(path)
        return path(first).first { id in map.node(id)?.type == .thread && others.allSatisfy { $0.contains(id) } }
    }

    private func id(of b: Block) -> Int {
        let main = share(b)[0].topic
        return b.pieces.filter { $0.part.visit.topic == main }.max { $0.seconds < $1.seconds }!.part.visit.from
    }

    /// The label of what a block is about. When the talk comes back to a topic that has had its chapter, the main thing
    /// that was new this time. Not a topic that has talk of its own: that is a chapter of its own, or was too short for one.
    private func title(of b: Block, after earlier: [Block]) -> String {
        let topic = topic(of: b)
        let label = map.node(topic)?.label ?? ""
        guard earlier.contains(where: { self.topic(of: $0) == topic }) else { return ChapterTitle.from(label) }
        let lines = b.pieces.map(\.part.visit)
        let visited = Set(parts.map(\.visit.topic))
        let new = map.nodes.filter { n in
            !visited.contains(n.id) && n.id != topic && [.thread, .claim, .question].contains(n.type) && lines.contains { $0.from <= n.firstLine && n.firstLine <= $0.to }
                && map.subtree(topic).contains(n.id)
        }
        func rank(_ n: MapNode) -> (Int, Int, Int) { (n.type == .thread ? 0 : 1, -map.subtree(n.id).count, n.firstLine) }
        return ChapterTitle.from(new.min { rank($0) < rank($1) }?.label ?? "Back to " + label)
    }
}

// MARK: - What is kept with the session

/// What was changed in the list by hand, kept beside the takes like the suggested edits. The chapters themselves are
/// worked out again each time.
struct SavedChapters: Codable, Equatable {
    var takes: [String]
    var titles: [Int: String] = [:]
    var removed: Set<Int> = []

    static func url(in session: URL) -> URL { EpisodeAudio.folder(in: session).appendingPathComponent("chapters.json") }

    /// Nothing changed when there is no file, it can't be read, or the takes have changed since.
    static func load(in session: URL) -> SavedChapters {
        let takes = SavedEdits.takes(in: session)
        guard let data = try? Data(contentsOf: url(in: session)), let saved = try? JSONDecoder().decode(SavedChapters.self, from: data),
              saved.takes == takes else { return SavedChapters(takes: takes) }
        return saved
    }

    func save(in session: URL) {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try? encoder.encode(self).write(to: Self.url(in: session), options: .atomic)
    }
}

/// What the chapters are made from: the session's transcript, and the topics its map gave it.
struct ChapterTopics: Sendable {
    var map: ArgumentMap
    var lines: [TranscriptLine]
    var visits: [TopicVisit]

    /// nil when the map has no topics, such as for a session recorded without a Claude key.
    init?(session: URL) {
        guard let file = try? SessionFile(dir: session) else { return nil }
        self.init(map: file.map, lines: file.lines, log: file.mapEdits)
    }

    init?(map: ArgumentMap, lines: [TranscriptLine], log: String) {
        self.map = map
        self.lines = lines
        visits = TopicVisits.visits(map: map, log: log, lineCount: lines.map(\.n).max() ?? 0)
        if visits.isEmpty { return nil }
    }

    func plan(words: [TimedWord], quiet: EpisodeQuiet?) -> ChapterPlan {
        ChapterPlan(map: map, visits: visits, lines: lines, words: words, quiet: quiet)
    }
}
