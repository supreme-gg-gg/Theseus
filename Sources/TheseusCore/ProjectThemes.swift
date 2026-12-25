import Foundation

// What a project's page shows of its themes, put together from the sessions' own files, and the short text on where each
// stands. Everything on a theme's page can be opened: the text says no more than the quotes under it.

extension ProjectConnections {
    /// Without what is kept out of the project's memory, and without sessions that are gone. Nothing is thrown away, so
    /// letting a session back in needs no new call.
    func visible(in project: Project, index: ProjectIndex) -> ProjectConnections {
        let there = Set(index.entries.map(\.session)), out = project.keptOut ?? []
        func shows(_ e: LinkEnd) -> Bool {
            there.contains(e.session) && !out.contains { $0.session == e.session && ($0.topic == nil || $0.topic == e.topic) }
        }
        var c = self
        c.links.removeAll { !shows($0.later) || !shows($0.earlier) }
        c.prune()
        return c
    }
}

/// One theme with what its page shows.
struct ThemePage: Identifiable, Hashable {
    /// A place where it came up: the point on that session's map, and the words.
    struct Said: Identifiable, Hashable {
        var point: String
        var moment: Moment
        /// The whole sentences the words are from, for the screen. Where it stands rests on the words themselves.
        var words: String
        var id: String { moment.id }
    }
    struct Question: Identifiable, Hashable {
        var id: String
        var text: String
    }
    struct Checked: Identifiable, Hashable {
        var card: Card
        /// "Ep 2"
        var session: String
        var id: String { "\(session) \(card.id)" }
    }

    var theme: Theme
    /// Oldest first.
    var sessions: [ProjectIndex.Entry]
    var said: [Said]
    var open: [Question]
    var evidence: [Checked]

    var id: String { theme.id }
    var lastAt: Date { sessions.last?.date ?? .distantPast }
    /// Where it stands, as long as it was written from exactly the moments shown under it.
    var stands: [String]? { theme.writtenFrom == Self.basis(said) ? theme.stands : nil }

    /// What the text rests on: when a moment comes or goes, or a speaker is given another name, it is written again.
    static func basis(_ said: [Said]) -> [String] { said.map { "\($0.id) \($0.moment.speaker ?? "")" } }

    /// "Ep 2, 5, 9", or dates when the titles have no numbers.
    var sessionNames: String {
        let names = sessions.map(\.name)
        let numbers = names.filter { $0.hasPrefix("Ep ") }.map { $0.dropFirst(3) }
        if numbers.count == names.count { return "Ep " + numbers.joined(separator: ", ") }
        return names.suffix(3).joined(separator: ", ") + (names.count > 3 ? " and \(names.count - 3) more" : "")
    }

    /// The project's themes, the one discussed last first. Reads the sessions they are about.
    static func all(_ project: Project, index: ProjectIndex, library: URL = Session.root) -> [ThemePage] {
        let c = ProjectConnections(project: project).visible(in: project, index: index)
        var files: [String: SessionFile] = [:]
        for id in Set(c.themes.flatMap(\.sessions)) {
            guard let e = index.entries.first(where: { $0.session == id }) else { continue }
            files[id] = try? SessionFile(dir: library.appendingPathComponent(e.folder))
        }
        return c.themes.map { ThemePage($0, links: c.links, index: index, files: files) }.sorted { ($0.lastAt, $0.theme.name) > ($1.lastAt, $1.theme.name) }
    }

    init(_ theme: Theme, links: [ProjectLink], index: ProjectIndex, files: [String: SessionFile]) {
        func has(_ e: LinkEnd) -> Bool { theme.topics.contains(.init(session: e.session, topic: e.topic)) }
        // Only that two episodes discuss the same subject is said on screen. How two points relate (the other kinds) was
        // wrong too often in tests to show, so their words are used and the relation isn't. A change of mind isn't used at all.
        // A point made in one of its topics, and in another part of an episode it came up in, belongs here with both ends.
        let own = links.filter { l in
            l.state == .shown && (has(l.later) && has(l.earlier) || l.kind != .alsoDiscussed && (has(l.later) || has(l.earlier))
                && theme.sessions.contains(l.later.session) && theme.sessions.contains(l.earlier.session))
        }
        self.theme = theme
        sessions = index.entries.filter { theme.sessions.contains($0.session) }.sorted { $0.date < $1.date }

        var said: [Said] = []
        for end in own.flatMap({ [$0.earlier, $0.later] }) where !said.contains(where: { $0.id == end.moment.id }) {
            guard let f = files[end.session], let line = f.lines.first(where: { $0.n == end.moment.line }) else { continue }
            var m = end.moment
            m.speaker = f.name(of: line)   // may have been named since
            m.seconds = line.seconds(since: f.meta.createdAt)
            if let e = index.entries.first(where: { $0.session == end.session }) { (m.title, m.date) = (e.title, e.date) }
            said.append(Said(point: Self.point(at: line, topic: end.topic, in: f), moment: m, words: WholeSentences.around(m.quote, line: line.n, in: f.lines)))
        }
        self.said = said.sorted { ($0.moment.date, $0.moment.line) < ($1.moment.date, $1.moment.line) }

        var open: [Question] = [], evidence: [Checked] = []
        for e in sessions {
            guard let f = files[e.session] else { continue }
            let nodes = theme.topics.filter { $0.session == e.session }.flatMap { f.map.ownPoints(of: $0.topic) }
            open += f.map.stillOpen.filter { $0.type == .question && nodes.contains($0.id) }.map { Question(id: "\(e.session) \($0.id)", text: $0.label) }
            let cards = f.checked.byNode(f.map)
            evidence += nodes.flatMap { cards[$0] ?? [] }.map { Checked(card: $0, session: e.name) }
        }
        self.open = open
        self.evidence = evidence.sorted { $0.card.createdAt < $1.card.createdAt }
    }

    /// The point the words made: the last one that came up at that line, or just before it with nobody else speaking in
    /// between, or it could be another person's. Otherwise the topic.
    private static func point(at line: TranscriptLine, topic: String, in f: SessionFile) -> String {
        let speakers = Dictionary(f.lines.map { ($0.n, $0.speaker) }, uniquingKeysWith: { a, _ in a })
        let near = f.map.nodes.filter { n in
            [.claim, .pro, .con, .question].contains(n.type) && n.firstLine > 0 && n.firstLine <= line.n && line.n - n.firstLine <= 3
                && (n.firstLine...line.n).allSatisfy { (speakers[$0] ?? nil) == line.speaker }
        }
        return near.max { $0.firstLine < $1.firstLine }?.label ?? f.map.nodeEver(topic)?.label ?? ""
    }
}

/// The Evidence tab: the project's checked cards, under the theme they came up in.
struct ProjectEvidence: Hashable {
    struct Group: Identifiable, Hashable {
        /// nil for the cards that came up outside every theme.
        var theme: String?
        var name: String
        var cards: [ThemePage.Checked]
        var id: String { theme ?? "" }
    }
    var groups: [Group] = []

    init() {}
    /// Reads every session of the project.
    init(_ project: Project, pages: [ThemePage], index: ProjectIndex, library: URL = Session.root) {
        groups = pages.filter { !$0.evidence.isEmpty }.map { Group(theme: $0.id, name: $0.theme.name, cards: $0.evidence) }
        let shown = Set(groups.flatMap(\.cards).map(\.id))
        var rest: [ThemePage.Checked] = []
        for e in index.entries where project.remembers(e.session) {
            guard let f = try? SessionFile(dir: library.appendingPathComponent(e.folder)) else { continue }
            let forgotten = Set(e.topics.filter { !project.remembers(e.session, topic: $0.id) }.flatMap { f.map.ownPoints(of: $0.id) })
            rest += f.checked.filter { c in c.mapNodeId.map { !forgotten.contains(f.map.aliases?[$0] ?? $0) } ?? true }
                .map { ThemePage.Checked(card: $0, session: e.name) }.filter { !shown.contains($0.id) }
        }
        if !rest.isEmpty {
            groups.append(Group(theme: nil, name: groups.isEmpty ? "Checked So Far" : "Outside the Themes", cards: rest.sorted { $0.card.createdAt < $1.card.createdAt }))
        }
    }
}

extension ProjectIndex.Entry {
    /// "Ep 2", or the date.
    var name: String { Moment.name(title: title, date: date) }
}

extension SessionFile {
    /// Cards that hold evidence: found in a search, and not hidden. A look at earlier sessions isn't one.
    var checked: [Card] { cards.filter { !$0.dismissed && $0.moments == nil && !$0.sources.isEmpty } }

    /// The name someone gave a line's speaker. nil for one that was only detected.
    func name(of line: TranscriptLine) -> String? {
        line.speaker.map { meta.speakerNames?[$0] ?? $0 }.flatMap { Session.detectedSpeaker($0) == nil ? $0 : nil }
    }
}

// MARK: - Where it stands

struct StandsDTO: Decodable {
    struct Sentence: Decodable { var text: String?; var rests_on: [String]? }
    var sentences: [Sentence]?
}

extension Project {
    /// Writes where each theme stands, for those whose moments changed: always from the moments, never from what was
    /// written before. `session`: the folder of the one that was just filed, which the cost is counted with.
    @MainActor
    func writeStands(config: EngineConfig, library: URL = Session.root, session: URL? = nil) async throws {
        for page in ThemePage.all(self, index: index, library: library) where page.theme.writtenFrom != ThemePage.basis(page.said) {
            let language = SessionLanguage.saved(page.sessions.last.flatMap {
                Files.readJSON(library.appendingPathComponent($0.folder).appendingPathComponent("meta.json"), as: SessionMeta.self)?.language
            })
            let dto = try await timed("stands", config.research(), session: session) { client in
                let (data, usage, model) = try await client.structured(
                    system: Prompts.inLanguage(Prompts.standsSystem, language), input: .task(Prompts.standsTask(page, library: library)),
                    schema: Prompts.standsSchema, effort: .low, maxTokens: ReplyLimit.memory, fallback: false)
                guard let dto = try? JSONDecoder().decode(StandsDTO.self, from: data) else {
                    throw LLMError(kind: .format, message: "Where a theme stands came back as invalid JSON.", usage: usage, model: model)
                }
                return (dto, usage, model)
            }
            var c = ProjectConnections(project: self)
            guard let i = c.themes.firstIndex(where: { $0.id == page.id }) else { continue }
            c.themes[i].stands = Self.sentences(dto, moments: page.said.count)
            c.themes[i].writtenFrom = ThemePage.basis(page.said)
            c.save(to: self)
        }
    }

    /// The sentences that name a moment they rest on.
    static func sentences(_ dto: StandsDTO, moments: Int) -> [String] {
        let known = Set((0..<moments).map { "S\($0 + 1)" })
        return (dto.sentences ?? []).compactMap { s in
            let text = (s.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            return text.isEmpty || known.isDisjoint(with: s.rests_on ?? []) ? nil : text
        }.prefix(3).map { $0 }
    }
}

extension Prompts {
    static let standsSystem = """
You write where a group stands on a subject they keep coming back to. You get the subject and the moments where it came up, oldest first. Each has an id such as S1, the conversation and its date, who spoke, and the words that will stand on the page. The lines around it are only there to show what the words refer to: the page doesn't have them, so write as if you had read the words alone.

sentences: 1 to 3, at most 45 words together, for people who were there. They stand above the quoted words on the page, and anyone can compare the two.
- The first says where it stands, in at most 14 words, and makes sense on its own: what they agree on, or what they are split on. When the moments don't show either, it says what was said last.
- Say only what the quoted words themselves say. Nothing from the lines around them, no motive, no reason and no strength of feeling that isn't in the words: nobody "wants", "insists", "worries" or "always" anything unless their words say so. Someone who asks hasn't taken a side, and expecting something isn't wanting it.
- Don't say what wasn't said: no "only", "so far", "nobody answered" or "still open". You see a few moments, not whole conversations. When they are questions, say what was asked.
- One person's view is that person's, not the group's. Say that people agree or differ only when words of both are quoted and show it.
- Use the names the moments have. For a moment without a name, say "someone".
- When one person said different things at different times, say what they said each time and leave it at that. Don't say that they changed their mind.
- rests_on: the ids of the moments whose words the sentence rests on. Check every verb and every name in the sentence against those words alone. Someone reading only them has to be able to say yes to all of it: leave out the part they couldn't, or the whole sentence.
- Plain words. No ids and no quotation marks in the text.
"""

    static func standsTask(_ page: ThemePage, library: URL) -> String {
        var files: [String: SessionFile] = [:]
        for e in page.sessions { files[e.session] = try? SessionFile(dir: library.appendingPathComponent(e.folder)) }
        let moments = page.said.enumerated().map { i, s in
            let near = files[s.moment.session].map { f in
                f.lines.filter { abs($0.n - s.moment.line) <= 2 && !$0.ask }.map { "\(f.name(of: $0).map { "\($0): " } ?? "")\($0.text)" }.joined(separator: "\n")
            }
            return """
            <moment id="S\(i + 1)" conversation="\(s.moment.title)" date="\(day(s.moment.date))" speaker="\(s.moment.speaker ?? "not named")">
            Lines around it, not on the page: \(near ?? "")
            Words on the page: \(s.moment.quote)
            </moment>
            """
        }
        return "Subject: \(page.theme.name)\n\n" + moments.joined(separator: "\n\n")
    }

    static let standsSchema: [String: Any] = [
        "type": "object", "additionalProperties": false, "required": ["sentences"],
        "properties": ["sentences": ["type": "array", "items": [
            "type": "object", "additionalProperties": false, "required": ["rests_on", "text"],
            "properties": ["text": ["type": "string"], "rests_on": ["type": "array", "items": ["type": "string"]]],
        ] as [String: Any]] as [String: Any]],
    ]
}

// MARK: - Filing in the background

/// Files a project's sessions one after another, oldest first, and writes where its themes stand. A session that can't be
/// filed now (no connection, no key) stays waiting until the next time.
@MainActor
final class ProjectFiler: ObservableObject {
    /// The session being connected, by project.
    @Published private(set) var working: [String: String] = [:]
    /// Why the last try stopped, by project.
    @Published private(set) var problem: [String: String] = [:]
    /// Goes up when a project's connections or themes were saved.
    @Published private(set) var saves = 0

    /// Not while someone is talking: a live session comes first.
    var mayRun: () -> Bool = { true }
    /// Sessions that aren't finished yet.
    var unfinished: () -> Set<String> = { [] }
    /// More sessions are on their way into this project: it waits for them, so that they are connected oldest first.
    var expectsMore: (_ project: String) -> Bool = { _ in false }
    var config: () -> EngineConfig = { .fromDefaults() }
    private var queue: [String] = []
    private var running = false

    func file(_ project: String?) {
        guard let project, !queue.contains(project) else { return }
        queue.append(project)
        guard !running else { return }
        running = true
        Task {
            while !queue.isEmpty { await work(on: queue.removeFirst()) }
            running = false
        }
    }

    private func work(on id: String) async {
        defer { working[id] = nil }
        problem[id] = nil
        do {
            var last: URL?
            while mayRun(), !expectsMore(id), let p = Project.find(id) {
                let index = p.sync(with: SessionSummary.all(in: Session.root)), busy = unfinished()
                guard let next = p.waiting(index, ProjectConnections(project: p)).first(where: { !busy.contains($0.session) }) else { break }
                working[id] = next.title
                try await p.file(next, index: index, config: config())
                last = Session.root.appendingPathComponent(next.folder)
                saves += 1
            }
            guard mayRun(), !expectsMore(id), let p = Project.find(id) else { return }
            try await p.writeStands(config: config(), session: last)
            saves += 1
        } catch {
            problem[id] = error.localizedDescription
        }
    }
}
