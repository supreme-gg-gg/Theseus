import Foundation

// Projects: a podcast's episodes, or a group's conversations. A session says which project it is in (`SessionMeta.project`),
// and is otherwise untouched: everything here points at sessions by id, line and map node. No AppKit or SwiftUI, and
// nothing here calls a model.

struct Project: Codable, Identifiable, Hashable {
    /// Something left out when earlier conversations are looked up: a session, or one topic of it.
    struct KeptOut: Codable, Hashable {
        var session: String
        var topic: String? = nil
    }

    var id: String
    var name: String
    /// A podcast has episodes; anything else has conversations.
    var podcast: Bool
    var createdAt: Date
    var keptOut: [KeptOut]? = nil

    /// What its sessions are called on screen: "Episodes", "9 episodes".
    var sessionsTitle: String { podcast ? "Episodes" : "Conversations" }
    func count(_ n: Int) -> String {
        let word = podcast ? "episode" : "conversation"
        return n == 1 ? "1 \(word)" : "\(n) \(word)s"
    }

    /// Whether a session, or one topic of it, is used when earlier sessions are looked up and connected.
    func remembers(_ session: String, topic: String? = nil) -> Bool { keptOut?.contains(KeptOut(session: session, topic: topic)) != true }
    mutating func remember(_ session: String, topic: String? = nil, _ on: Bool) {
        let it = KeptOut(session: session, topic: topic)
        keptOut = (keptOut ?? []).filter { $0 != it } + (on ? [] : [it])
        if keptOut?.isEmpty == true { keptOut = nil }
    }

    // MARK: Folders

    /// Next to the session library, so `--library` moves both.
    static var root: URL {
        if let o = Session.libraryOverride { return o.appendingPathComponent("Projects", isDirectory: true) }
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        return docs.appendingPathComponent("Theseus Projects", isDirectory: true)
    }

    var dir: URL { Self.root.appendingPathComponent(id, isDirectory: true) }

    /// An id can come from another device's file and becomes a folder name here.
    static func isSafe(_ id: String) -> Bool { !id.isEmpty && !id.hasPrefix(".") && !id.contains("/") && id.count < 100 }

    static func all() -> [Project] {
        let dirs = (try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? []
        return dirs.compactMap { find($0.lastPathComponent) }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    /// nil for a project this device doesn't have: its sessions then show as being in none.
    static func find(_ id: String?) -> Project? {
        guard let id, isSafe(id) else { return nil }
        let p = Files.readJSON(root.appendingPathComponent(id).appendingPathComponent("project.json"), as: Project.self)
        return p?.id == id ? p : nil
    }

    /// Makes and saves a new project; nil if it couldn't be written.
    static func create(name: String, podcast: Bool) -> Project? {
        let p = Project(id: Session.newSessionId(), name: name.trimmingCharacters(in: .whitespacesAndNewlines), podcast: podcast, createdAt: Date())
        return p.save() ? p : nil
    }

    @discardableResult
    func save() -> Bool {
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return Files.writeJSON(self, to: dir.appendingPathComponent("project.json"))
    }

    // MARK: Sessions

    /// Puts a saved session in a project, moves it to another, or takes it out (nil). It is in one project at most.
    /// `sessionDir`: the session's folder, which may be open. Returns false, changing nothing, when there is no session
    /// there or this device doesn't have the project.
    @MainActor @discardableResult
    static func put(sessionAt sessionDir: URL, in project: String?) -> Bool {
        let file = sessionDir.appendingPathComponent("meta.json")
        guard var meta = Files.readJSON(file, as: SessionMeta.self), project == nil || find(project) != nil else { return false }
        let before = meta.project
        meta.project = project
        guard before == project || Files.writeJSON(meta, to: file) else { return false }
        Session.setProject(project, at: sessionDir)
        if let before, before != project { find(before)?.forget(session: meta.id) }
        refresh(sessionAt: sessionDir)
        return true
    }

    /// Brings a session's entry in its project's index up to date: call it when a session has ended or was received.
    /// Nothing to do for a session in no project, or one that is gone.
    static func refresh(sessionAt sessionDir: URL) {
        guard let meta = Files.readJSON(sessionDir.appendingPathComponent("meta.json"), as: SessionMeta.self),
              let project = find(meta.project), let entry = ProjectIndex.Entry(sessionAt: sessionDir) else { return }
        var index = project.index
        index.entries.removeAll { $0.session == entry.session }
        index.entries.append(entry)
        project.write(index)
    }

    /// Drops a session that was taken out or moved to the Trash.
    func forget(session id: String) {
        var connections = ProjectConnections(project: self)
        if connections.forget(id) { connections.save(to: self) }
        var index = index
        guard index.entries.contains(where: { $0.session == id }) else { return }
        index.entries.removeAll { $0.session == id }
        write(index)
    }

    // MARK: Index

    private var indexFile: URL { dir.appendingPathComponent("index.json") }

    /// As it was last written. `sync` first when it has to be right.
    var index: ProjectIndex {
        let saved = Files.readJSON(indexFile, as: ProjectIndex.self)
        return saved?.version == ProjectIndex.current ? saved! : ProjectIndex()
    }

    private func write(_ index: ProjectIndex) {
        var index = index
        index.entries.sort { $0.date < $1.date }
        Files.writeJSON(index, to: indexFile)
    }

    /// The index made to match the sessions on disk, reading again only those that changed. `sessions`: the library.
    @discardableResult
    func sync(with sessions: [SessionSummary]) -> ProjectIndex {
        let old = index
        let known = Dictionary(old.entries.map { ($0.session, $0) }, uniquingKeysWith: { a, _ in a })
        var new = ProjectIndex()
        for s in sessions where s.project == id {
            let folder = URL(fileURLWithPath: s.path)
            if let e = known[s.id], e.folder == folder.lastPathComponent, e.stamp == ProjectIndex.stamp(folder) { new.entries.append(e) }
            else if let e = ProjectIndex.Entry(sessionAt: folder) { new.entries.append(e) }
        }
        new.entries.sort { $0.date < $1.date }
        if new != old { write(new) }
        return new
    }
}

/// What a project remembers of its sessions: small enough for the cheap model to read whole. Built from each session's
/// map without a model call, so it can be thrown away and built again.
struct ProjectIndex: Codable, Hashable {
    struct Point: Codable, Hashable {
        var node: String
        var line: Int
        var label: String
    }
    struct Topic: Codable, Hashable {
        var id: String
        var label: String
        var summary: String
        /// Where it was first taken up.
        var line: Int
        var points: [Point]
        /// Names its points mention that nothing above has, so that asking about a person finds the topic.
        var names: [String]? = nil
    }
    struct Entry: Codable, Hashable {
        var session: String
        /// The session's folder in the library: a session's id and its folder's name can differ.
        var folder: String
        /// As the session list shows it.
        var title: String
        var date: Date
        /// Names of who spoke, those who said most first. Detected speakers nobody has named aren't in it.
        var people: [String]
        var topics: [Topic]
        /// Stretches that never got onto the map, each with how it starts.
        var unread: [Topic]? = nil
        /// How long its transcript is, to see that a session was continued.
        var lines: Int? = nil
        /// When the session's files were last written, to see that an entry is out of date.
        var stamp: Double
    }

    /// Oldest first.
    var entries: [Entry] = []
    /// Raised when entries hold something new: an older index is then built again.
    var version: Int? = Self.current

    static let current = 3
    static let maxPoints = 10, maxNames = 8, maxUnread = 12

    /// Everyone named in the project's sessions, those in most of them first.
    var people: [String] {
        var count: [String: Int] = [:], order: [String] = []
        for name in entries.flatMap(\.people) {
            if count[name] == nil { order.append(name) }
            count[name, default: 0] += 1
        }
        return order.enumerated().sorted { (count[$0.element]!, -$0.offset) > (count[$1.element]!, -$1.offset) }.map(\.element)
    }

    static func stamp(_ sessionDir: URL) -> Double {
        ["meta.json", "map.json", "transcript.jsonl"].compactMap {
            try? sessionDir.appendingPathComponent($0).resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
        }.map { ($0.timeIntervalSince1970 * 1000).rounded() }.max() ?? 0
    }
}

extension ProjectIndex.Entry {
    /// nil when there is no session in the folder, or nothing in it yet.
    init?(sessionAt dir: URL) {
        let stamp = ProjectIndex.stamp(dir)
        guard let f = try? SessionFile(dir: dir) else { return nil }
        self.init(session: f.meta.id, folder: dir.lastPathComponent,
                  title: SessionSummary.displayTitle(title: f.meta.title, centralQuestion: f.map.centralQuestion),
                  date: f.meta.createdAt, people: Self.people(f), topics: Self.topics(f.map), unread: Self.unread(f, dir: dir), lines: f.lines.count, stamp: stamp)
    }

    /// The lines that aren't on the map, in stretches short enough to open whole. They are listed by how they start, or
    /// "it never came up" would be claimed of something nobody read.
    private static func unread(_ f: SessionFile, dir: URL) -> [ProjectIndex.Topic]? {
        let missing: Set<Int>
        if f.map.discussedTopics.isEmpty { missing = Set(f.lines.map(\.n)) }
        else { missing = Set(f.map.unread ?? []).union(CallRecord.unmappedLines(in: dir, count: f.lines.count)) }
        var runs: [[TranscriptLine]] = []
        for l in f.lines where !l.ask && missing.contains(l.n) {
            if let last = runs.last?.last, l.n - last.n <= 2 { runs[runs.count - 1].append(l) } else { runs.append([l]) }
        }
        runs.removeAll { $0.reduce(0) { $0 + $1.text.wordCount } < 12 }   // a goodbye
        let size = max(8, (runs.reduce(0) { $0 + $1.count } + ProjectIndex.maxUnread - 1) / ProjectIndex.maxUnread)
        let parts = runs.flatMap { run in stride(from: 0, to: run.count, by: size).map { Array(run[$0..<min($0 + size, run.count)]) } }
        return parts.isEmpty ? nil : parts.map { part in
            let text = Words.join(part.prefix(4).map(\.text)), start = Words.firstWords(text, 18) ?? text
            return ProjectIndex.Topic(id: "unread-\(part[0].n)", label: "Not summarised", summary: "Starts: “\(start)…”", line: part[0].n, points: [])
        }
    }

    /// "David Bellamy" in "Steve cites David Bellamy, who built viruses". A sentence's first word is left out. In writing
    /// without spaces, names in capitals are found ("小王提到Kubernetes"); names in its own characters are not.
    static func names(in summaries: [String], besides known: String) -> [String] {
        var out: [String] = []
        for s in summaries {
            var from = s.startIndex
            while let r = s.range(of: #"(?<=[\p{Ll}\p{N},;:\p{Lo}] |[\p{Lo}，、；：（])\p{Lu}[\p{L}\p{N}'’-]*(?: \p{Lu}[\p{L}\p{N}'’-]*)*"#, options: .regularExpression, range: from..<s.endIndex) {
                let name = String(s[r]).replacingOccurrences(of: #"['’]s$"#, with: "", options: .regularExpression)
                if !out.contains(name), known.range(of: name, options: .caseInsensitive) == nil { out.append(name) }
                from = r.upperBound
            }
        }
        return Array(out.prefix(ProjectIndex.maxNames))
    }

    private static func people(_ f: SessionFile) -> [String] {
        var words: [String: Int] = [:]
        for l in f.lines {
            guard let label = l.speaker else { continue }
            let name = f.meta.speakerNames?[label] ?? label
            if Session.detectedSpeaker(name) == nil { words[name, default: 0] += l.text.wordCount }
        }
        return words.sorted { ($0.value, $1.key) > ($1.value, $0.key) }.map(\.key)
    }

    /// The topics that were discussed, each with its own points: claims and questions first, then what was said for and
    /// against them, in the order they came up.
    static func topics(_ map: ArgumentMap) -> [ProjectIndex.Topic] {
        map.discussedTopics.compactMap { t in
            let own = map.ownPoints(of: t.id).compactMap(map.node).filter { $0.id != t.id && $0.firstLine > 0 && !$0.label.isEmpty }
            let main = own.filter { $0.type == .claim || $0.type == .question }
            let rest = own.filter { [.pro, .con, .evidence].contains($0.type) }
            let points = (main + rest).prefix(ProjectIndex.maxPoints).sorted { $0.firstLine < $1.firstLine }
            // Only a heading over other topics.
            if points.isEmpty, t.summary.isEmpty, !map.nestedTopics(of: t.id).isEmpty { return nil }
            let known = ([t.label, t.summary] + points.map(\.label)).joined(separator: "\n")
            let names = names(in: own.map(\.summary), besides: known)
            return ProjectIndex.Topic(id: t.id, label: t.label, summary: t.summary, line: map.firstDiscussed(t.id) ?? 0,
                                      points: points.map { .init(node: $0.id, line: $0.firstLine, label: $0.label) }, names: names.isEmpty ? nil : names)
        }.sorted { $0.line < $1.line }
    }
}

extension ArgumentMap {
    /// A node by an id saved earlier: the one it was folded into since, else its archived copy.
    func nodeEver(_ id: String) -> MapNode? {
        node(id) ?? aliases?[id].flatMap(node) ?? archive?.last { $0.id == id }
    }
}

// MARK: - Moments

/// A place in an earlier session that a card rests on. The words are checked against that session's transcript.
struct Moment: Codable, Hashable, Identifiable {
    var session: String
    var line: Int
    /// From the start of the session, as its transcript shows beside the line.
    var seconds: Double
    var speaker: String? = nil
    var quote: String
    /// The session's title and date when the card was made, for when the session is gone.
    var title: String
    var date: Date

    var id: String { "\(session)#\(line)" }

    /// "Ep 9 · 14:20", or "Dec 12 · 14:20" when the title has no episode number. `title`: the session's title now.
    func label(title now: String? = nil, in l: SessionLanguage = .english) -> String { "\(Self.name(title: now ?? title, date: date, in: l)) · \(Self.time(seconds))" }

    /// "Ep 9" when the title starts with "Episode 9" or "第9集", otherwise the date, so adding an older session renumbers nothing.
    static func name(title: String, date: Date, now: Date = Date(), in l: SessionLanguage = .english) -> String {
        episode(title).map { l.text(.episodeNumber, $0) } ?? day(date, now: now, in: l)
    }

    /// The episode's number, as the title starts with it.
    static func episode(_ title: String) -> String? {
        guard let r = title.range(of: #"^\s*(?:episode|ep\.?)\s*#?\s*\d+|^\s*第\s*\d+\s*[集期回]"#, options: [.regularExpression, .caseInsensitive]),
              title[r].last?.isNumber == false || title[r.upperBound...].first.map({ !$0.isLetter && !$0.isNumber }) ?? true else { return nil }
        return String(title[r].filter(\.isNumber))
    }

    /// Several sessions in one line: "Ep 2, 5, 9", or their dates when the titles have no numbers.
    static func names(_ entries: [ProjectIndex.Entry], in l: SessionLanguage = .english) -> String {
        let numbers = entries.compactMap { episode($0.title) }
        if numbers.count == entries.count { return l.text(.episodeNumber, numbers.joined(separator: l[.listComma])) }
        let names = entries.map { name(title: $0.title, date: $0.date, in: l) }, last = names.suffix(3).joined(separator: l[.listComma])
        return names.count > 3 ? l.text(.andMore, last, names.count - 3) : last
    }

    /// "Dec 12", or "Dec 12, 2024" for another year.
    static func day(_ date: Date, now: Date = Date(), in l: SessionLanguage = .english) -> String {
        let sameYear = Calendar.current.isDate(date, equalTo: now, toGranularity: .year)
        return date.formatted(l.dated(sameYear ? .dateTime.month(.abbreviated).day() : .dateTime.month(.abbreviated).day().year()))
    }

    static func time(_ seconds: Double) -> String {
        let s = max(0, Int(seconds))
        return s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, s % 3600 / 60, s % 60) : String(format: "%d:%02d", s / 60, s % 60)
    }
}
