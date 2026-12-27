import Foundation

// Filing: connecting a finished session to the project's earlier ones. The cheap model names the topics that may belong
// together, the research model reads the lines on both sides and decides, and code drops whatever it can't check: every
// connection needs words from both conversations that are really in their transcripts.

/// One end of a connection: a topic of a session, the point when there is one, and the line it rests on.
struct LinkEnd: Codable, Hashable {
    var topic: String
    var point: String? = nil
    var moment: Moment
    var session: String { moment.session }
}

struct ProjectLink: Codable, Identifiable, Hashable {
    enum Kind: String, Codable, CaseIterable {
        /// Two topics on the same subject. These are what themes are made of.
        case alsoDiscussed = "also_discussed"
        case samePoint = "same_point", otherSide = "other_side", picksUp = "picks_up", changedMind = "changed_mind"
    }
    enum State: String, Codable { case shown, removed, waiting }

    var id: String
    var kind: Kind
    var later: LinkEnd
    var earlier: LinkEnd
    /// What both ends are about: the subject, or the claim they take a position on. A claim is kept for judging the link
    /// and shown nowhere: tested on public podcasts, it often said a little more than one of the two had.
    var about: String
    /// For two points: what both are about, in a few words, for when they share no theme.
    var subject: String? = nil
    /// Why they belong together, in the model's words. Kept for judging them, and shown nowhere: tested on public podcasts,
    /// the places were right far more often than this sentence was.
    var reason: String
    var state: State
    /// The session whose filing made it: filing that one again replaces it.
    var filedWith: String

    /// The same connection, whichever words were quoted for it. A removed one keeps the like of it away.
    func isLike(_ other: ProjectLink) -> Bool {
        func same(_ a: LinkEnd, _ b: LinkEnd) -> Bool {
            a.session == b.session && a.topic == b.topic && (a.point == b.point || a.moment.line == b.moment.line)
        }
        guard (kind == .alsoDiscussed) == (other.kind == .alsoDiscussed) else { return false }
        if kind == .alsoDiscussed {
            return later.session == other.later.session && later.topic == other.later.topic
                && earlier.session == other.earlier.session && earlier.topic == other.earlier.topic
        }
        return same(later, other.later) && same(earlier, other.earlier)
    }
}

/// A subject that came back: topics of at least two sessions.
struct Theme: Codable, Identifiable, Hashable {
    struct Topic: Codable, Hashable {
        var session: String
        var topic: String
    }
    var id: String
    var name: String
    /// Where it stands, in one to three sentences. nil until it is written.
    var stands: [String]? = nil
    /// The moments those sentences rest on (`ThemePage.basis`).
    var writtenFrom: [String]? = nil
    var topics: [Topic]

    var sessions: [String] { topics.reduce(into: []) { if !$0.contains($1.session) { $0.append($1.session) } } }
}

/// links.json and themes.json.
struct ProjectConnections: Equatable {
    var links: [ProjectLink] = []
    var themes: [Theme] = []
    /// Sessions that were filed, with how many lines they had: more now means the session was continued.
    var filed: [String: Int] = [:]

    /// Raise it when connections are made in a better way: those an older version made of how two points relate are then
    /// dropped, and every session is compared again (about 7 cents each). Version 1's were wrong too often.
    static let version = 2

    private struct ThemesFile: Codable { var themes: [Theme]; var filed: [String: Int]; var version: Int? }

    init() {}
    init(project: Project) {
        links = Files.readJSON(project.dir.appendingPathComponent("links.json"), as: [ProjectLink].self) ?? []
        if let f = Files.readJSON(project.dir.appendingPathComponent("themes.json"), as: ThemesFile.self) {
            (themes, filed) = (f.themes, f.filed)
            if f.version != Self.version {
                filed = [:]
                // What two episodes both discuss stays until it is found again, and what was removed stays removed.
                links.removeAll { $0.kind != .alsoDiscussed && $0.state != .removed }
            }
        }
    }

    @discardableResult
    func save(to project: Project) -> Bool {
        // Its folder was moved to the Trash meanwhile: don't bring it back.
        guard Project.find(project.id) != nil else { return false }
        return Files.writeJSON(links, to: project.dir.appendingPathComponent("links.json"))
            && Files.writeJSON(ThemesFile(themes: themes, filed: filed, version: Self.version), to: project.dir.appendingPathComponent("themes.json"))
    }

    /// Takes in what filing `session` found. What an earlier filing of it had made goes, except what was removed, and
    /// that isn't made again.
    mutating func replace(session: String, with found: [ProjectLink], names: [String: (theme: String?, name: String)]) {
        let removed = links.filter { $0.state == .removed }
        links.removeAll { $0.filedWith == session && $0.state != .removed }
        let new = found.filter { l in !removed.contains { $0.isLike(l) } }
        links += new
        for l in new where l.kind == .alsoDiscussed {
            let wanted = names[l.id]
            let topics = [l.earlier, l.later].map { Theme.Topic(session: $0.session, topic: $0.topic) }
            let i = themes.firstIndex { $0.id == wanted?.theme }
                ?? themes.firstIndex { $0.name.caseInsensitiveCompare(wanted?.name ?? l.about) == .orderedSame }
            if let i { themes[i].topics += topics.filter { !themes[i].topics.contains($0) } }
            else { themes.append(Theme(id: "theme-" + UUID().uuidString.prefix(8).lowercased(), name: wanted?.name ?? l.about, topics: topics)) }
        }
        prune()
    }

    /// A theme is held together by its shown connections: a topic none of them has left goes, and so does a theme that is
    /// down to one session.
    mutating func prune() {
        let held = links.filter { $0.kind == .alsoDiscussed && $0.state == .shown }
        func ref(_ e: LinkEnd) -> Theme.Topic { .init(session: e.session, topic: e.topic) }
        for i in themes.indices {
            let own = Set(themes[i].topics)
            let kept = Set(held.filter { own.contains(ref($0.later)) && own.contains(ref($0.earlier)) }.flatMap { [ref($0.later), ref($0.earlier)] })
            themes[i].topics.removeAll { !kept.contains($0) }
        }
        themes.removeAll { $0.sessions.count < 2 }
    }

    /// A session left the project or was moved to the Trash.
    /// False when there was nothing of it.
    @discardableResult
    mutating func forget(_ session: String) -> Bool {
        guard filed[session] != nil || links.contains(where: { $0.later.session == session || $0.earlier.session == session }) else { return false }
        links.removeAll { $0.later.session == session || $0.earlier.session == session }
        filed[session] = nil
        prune()
        return true
    }
}

struct FilingCandidatesDTO: Decodable {
    struct Pair: Decodable { var topic: String?; var conversation: String?; var other_topic: String? }
    var pairs: [Pair]?
}

struct FilingDTO: Decodable {
    struct Subject: Decodable {
        var topic: String?; var ref: String?; var quote: String?
        var other_conversation: String?; var other_topic: String?; var other_ref: String?; var other_quote: String?
        var both_about: String?; var theme: String?; var name: String?; var reason: String?
    }
    struct Link: Decodable {
        var ref: String?; var quote: String?; var said: String?
        var other_ref: String?; var other_quote: String?; var other_said: String?
        var claim: String?; var stance: String?; var other_stance: String?
        var kind: String?; var open_question: String?; var subject: String?
    }
    var subjects: [Subject]?
    var links: [Link]?
}

/// Files one session: two calls, and none when the project has nothing to connect it to.
struct ProjectFiling {
    let project: Project
    let config: EngineConfig
    let library: URL

    static let maxOthers = 8, maxOwn = 8, wordsPerTopic = 700, maxLinks = 6
    /// The letter of the session being filed.
    static let own = "N"

    struct Outcome {
        var links: [ProjectLink] = []
        var names: [String: (theme: String?, name: String)] = [:]
        /// Why code dropped something, for tests.
        var dropped: [String] = []
        var candidates = 0
    }

    /// `index`: the sessions it may be connected to and itself.
    @MainActor
    func find(_ session: String, in index: ProjectIndex, themes: [Theme]) async throws -> Outcome {
        guard let mine = index.entries.first(where: { $0.session == session }), !mine.topics.isEmpty else { return Outcome() }
        var others = index
        others.entries.removeAll { $0.session == session || $0.topics.isEmpty }
        others.entries.sort { $0.date < $1.date }
        guard !others.entries.isEmpty else { return Outcome() }

        let language = SessionLanguage.saved(Files.readJSON(library.appendingPathComponent(mine.folder).appendingPathComponent("meta.json"), as: SessionMeta.self)?.language)
        let (picks, own) = try await project.timed("file-look", config.map(), session: library.appendingPathComponent(mine.folder)) { client in
            let (data, usage, model) = try await client.structured(
                system: Prompts.inLanguage(Prompts.filingLookSystem, language), input: .task(Prompts.filingLookTask(mine, others: others)),
                schema: Prompts.filingLookSchema, effort: .low, maxTokens: ReplyLimit.recall)
            guard let dto = try? JSONDecoder().decode(FilingCandidatesDTO.self, from: data) else {
                throw LLMError(kind: .format, message: "The look for connections came back as invalid JSON.", usage: usage, model: model)
            }
            return (Self.candidates(dto, mine: mine, others: others), usage, model)
        }
        var out = Outcome()
        out.candidates = picks.count
        guard !picks.isEmpty else { return out }

        let there = Recall.open(picks, aboutEarlier: true, from: others, in: library, words: Self.wordsPerTopic)
        var here = Recall.open(own, aboutEarlier: true, from: index, in: library, words: Self.wordsPerTopic)
        guard !there.passages.isEmpty, !here.passages.isEmpty else { return out }
        here.passages[0].letter = Self.own
        let known = themes.filter { t in t.topics.contains { r in picks.contains { $0.entry.session == r.session && $0.topic.id == r.topic } } }
        let maps = Dictionary(uniqueKeysWithValues: (here.passages + there.passages).map { p in
            (p.letter, Files.readJSON(library.appendingPathComponent(p.entry.folder).appendingPathComponent("map.json"), as: ArgumentMap.self) ?? ArgumentMap())
        })
        let dto = try await project.timed("file", config.research(), session: library.appendingPathComponent(mine.folder)) { client in
            let (data, usage, model) = try await client.structured(
                system: Prompts.inLanguage(Prompts.filingSystem, language), input: .task(Prompts.filingTask(here: here, there: there, maps: maps, themes: known)),
                schema: Prompts.filingSchema, effort: .medium, maxTokens: ReplyLimit.filing, fallback: false)
            guard let dto = try? JSONDecoder().decode(FilingDTO.self, from: data) else {
                throw LLMError(kind: .format, message: "The connections came back as invalid JSON.", usage: usage, model: model)
            }
            return (dto, usage, model)
        }
        check(dto, here: here, there: there, maps: maps, themes: known, into: &out)
        return out
    }

    /// The pairs that exist: the other sessions' topics to open, and the session's own.
    static func candidates(_ dto: FilingCandidatesDTO, mine: ProjectIndex.Entry, others: ProjectIndex) -> ([RecallPick], [RecallPick]) {
        var there: [RecallPick] = [], here: [RecallPick] = []
        for p in dto.pairs ?? [] {
            guard let t = mine.topics.first(where: { $0.id == p.topic }),
                  let i = others.entries.indices.first(where: { Recall.letter($0) == p.conversation?.uppercased() }),
                  let o = others.entries[i].topics.first(where: { $0.id == p.other_topic }) else { continue }
            let a = RecallPick(entry: others.entries[i], topic: o, lines: []), b = RecallPick(entry: mine, topic: t, lines: [])
            if !there.contains(a) { if there.count == maxOthers { continue }; there.append(a) }
            if !here.contains(b), here.count < maxOwn { here.append(b) }
        }
        return (there, here)
    }

    // MARK: Rules

    /// What holds up in code. Anything else is dropped, with the reason.
    func check(_ dto: FilingDTO, here: Recall, there: Recall, maps: [String: ArgumentMap], themes: [Theme], into out: inout Outcome) {
        guard let mine = here.passages.first else { return }
        func passage(_ ref: String?) -> Recall.Passage? {
            let letter = String((ref ?? "").trimmingCharacters(in: CharacterSet.alphanumerics.inverted).prefix { $0.isLetter }).uppercased()
            return there.passages.first { $0.letter == letter }
        }
        func link(_ kind: ProjectLink.Kind, _ a: LinkEnd, _ b: LinkEnd, about: String, reason: String) -> ProjectLink {
            let (later, earlier) = a.moment.date >= b.moment.date ? (a, b) : (b, a)
            return ProjectLink(id: "link-" + UUID().uuidString.prefix(8).lowercased(), kind: kind, later: later, earlier: earlier,
                               about: about, reason: reason, state: kind == .changedMind ? .waiting : .shown, filedWith: mine.entry.session)
        }
        func text(_ s: String?) -> String { (s ?? "").trimmingCharacters(in: .whitespacesAndNewlines) }

        for s in dto.subjects ?? [] {
            guard let topic = mine.topics.first(where: { $0.id == s.topic }), let p = passage(s.other_ref),
                  let other = p.topics.first(where: { $0.id == s.other_topic }) else { out.dropped.append("subject: no such topic"); continue }
            guard let a = here.moment(ref: s.ref ?? "", quote: s.quote ?? ""), let b = there.moment(ref: s.other_ref ?? "", quote: s.other_quote ?? "")
            else { out.dropped.append("subject: quote not found: \(text(s.both_about))"); continue }
            let name = text(s.name).isEmpty ? text(s.both_about) : text(s.name)
            guard !name.isEmpty else { out.dropped.append("subject: no name"); continue }
            let l = link(.alsoDiscussed, LinkEnd(topic: topic.id, moment: a), LinkEnd(topic: other.id, moment: b),
                         about: text(s.both_about).isEmpty ? name : text(s.both_about), reason: text(s.reason))
            guard !out.links.contains(where: { $0.isLike(l) }) else { out.dropped.append("subject: twice"); continue }
            out.links.append(l)
            out.names[l.id] = (themes.first { $0.id == s.theme }?.id, name)
        }

        var points = 0
        for l in dto.links ?? [] {
            let about = text(l.claim)
            func drop(_ why: String) { out.dropped.append("\(l.kind ?? "link"): \(why): \(about)") }
            guard var kind = l.kind.flatMap(ProjectLink.Kind.init), kind != .alsoDiscussed, !about.isEmpty else { drop("no kind"); continue }
            guard !text(l.subject).isEmpty else { drop("no subject"); continue }
            guard let p = passage(l.other_ref), let a = here.moment(ref: l.ref ?? "", quote: l.quote ?? ""),
                  let b = there.moment(ref: l.other_ref ?? "", quote: l.other_quote ?? "") else { drop("quote not found"); continue }
            // The kind has to follow from what each side says about the same claim.
            let sides = Set([l.stance ?? "", l.other_stance ?? ""])
            switch kind {
            case .samePoint: guard sides == ["for"] || sides == ["against"] else { drop("the two sides differ"); continue }
            case .otherSide, .changedMind: guard sides == ["for", "against"] else { drop("the two sides don't differ"); continue }
            default: break
            }
            // Nobody argues against themselves: that is a change of mind, which waits to be confirmed.
            if kind == .otherSide, let who = a.speaker, who == b.speaker { kind = .changedMind }
            var ends = (LinkEnd(topic: Self.topic(of: a.line, in: mine, map: maps[Self.own]), point: Self.point(at: a.line, in: maps[Self.own]), moment: a),
                        LinkEnd(topic: Self.topic(of: b.line, in: p, map: maps[p.letter]), point: Self.point(at: b.line, in: maps[p.letter]), moment: b))
            if kind == .changedMind {
                guard let who = a.speaker, who == b.speaker else { drop("not one named person"); continue }
            }
            if kind == .picksUp {
                // The earlier of the two has to have left it open.
                let mineIsLater = a.date >= b.date
                let map = maps[mineIsLater ? p.letter : Self.own]
                guard let q = map?.openQuestions.first(where: { $0.id == l.open_question }) else { drop("no such open question"); continue }
                if mineIsLater { ends.1.point = q.id } else { ends.0.point = q.id }
            }
            var new = link(kind, ends.0, ends.1, about: about, reason: "")
            new.subject = text(l.subject)
            guard !out.links.contains(where: { $0.kind != .alsoDiscussed && $0.isLike(new) }) else { drop("twice"); continue }
            guard points < Self.maxLinks else { drop("one too many"); continue }
            points += 1
            out.links.append(new)
        }
    }

    /// The topic a line belongs to: that of the last point before it, among those that were opened.
    static func topic(of line: Int, in p: Recall.Passage, map: ArgumentMap?) -> String {
        if let top = map?.linesByTopic(count: line).first(where: { $0.value.contains(line) })?.key, p.topics.contains(where: { $0.id == top }) { return top }
        return (p.topics.last { $0.line <= line } ?? p.topics.first)?.id ?? ""
    }

    /// The point a line is part of, when it was said soon after it was first made.
    static func point(at line: Int, in map: ArgumentMap?) -> String? {
        map?.nodes.filter { $0.type != .root && $0.type != .thread && $0.type != .gap && $0.firstLine > 0 && $0.firstLine <= line && line - $0.firstLine <= 4 }
            .max { $0.firstLine < $1.firstLine }?.id
    }
}

extension ArgumentMap {
    /// Questions the session left open. A claim nobody settled isn't one: saying it again later doesn't pick anything up.
    var openQuestions: [MapNode] { nodes.filter { $0.type == .question && $0.status != "agreed" && $0.firstLine > 0 } }
}

extension Project {
    /// Sessions waiting to be filed, oldest first: never filed, or continued since.
    func waiting(_ index: ProjectIndex, _ c: ProjectConnections) -> [ProjectIndex.Entry] {
        index.entries.filter { e in
            !e.topics.isEmpty && c.filed[e.session] != e.lines ?? 0 && remembers(e.session)
        }.sorted { $0.date < $1.date }
    }

    /// Files one session against those filed before it, and saves what was found. Throws when a call failed: it is then
    /// still waiting.
    @MainActor @discardableResult
    func file(_ entry: ProjectIndex.Entry, index: ProjectIndex, config: EngineConfig, library: URL = Session.root) async throws -> ProjectFiling.Outcome {
        var among = searchable(index, unread: false)
        let before = ProjectConnections(project: self)
        among.entries.removeAll { $0.session != entry.session && before.filed[$0.session] == nil }
        let found = try await ProjectFiling(project: self, config: config, library: library).find(entry.session, in: among, themes: before.visible(in: self, index: index).themes)
        var c = ProjectConnections(project: self)   // someone may have removed a connection meanwhile
        c.replace(session: entry.session, with: found.links, names: found.names)
        c.filed[entry.session] = entry.lines ?? 0
        c.save(to: self)
        return found
    }
}

// MARK: - Prompts

extension Prompts {
    private static func topics(_ e: ProjectIndex.Entry) -> String {
        e.topics.map { t in
            "- \(t.id): \(t.label)\(t.summary.isEmpty ? "" : ". \(t.summary)")\n" + t.points.map { "  - \($0.label)\n" }.joined()
        }.joined()
    }

    static let filingLookSystem = """
You prepare a group's newest conversation to be connected to their other ones. You get the topics of the new conversation, and an index of the others: each has a letter, a title and a date, then its topics (id, label, summary) with their main points. Someone else reads the transcripts of the pairs you name and decides whether they really belong together.

pairs: a topic of the new conversation and a topic of another one that may be about the same specific subject, or in which someone may make the same point, argue the other side, answer a question that was left open, or have changed their mind. At most \(ProjectFiling.maxOthers + 4) pairs, the most promising first. topic: the new conversation's topic id. conversation: the other one's letter. other_topic: its topic id.
Look at the points too: one point inside a broad topic can be what connects them. A pair that only shares a field, a company or a person isn't worth reading. No pairs when nothing fits.
"""

    static func filingLookTask(_ mine: ProjectIndex.Entry, others: ProjectIndex) -> String {
        """
        <new_conversation title="\(mine.title)" date="\(day(mine.date))">
        \(topics(mine))</new_conversation>

        <others>
        \(others.entries.enumerated().map { "\(Recall.letter($0)): \($1.title) (\(day($1.date)))\n\(topics($1))" }.joined())</others>
        """
    }

    static let filingLookSchema: [String: Any] = object(["pairs": list(object([
        "topic": string, "conversation": string, "other_topic": string]))])

    static let filingSystem = """
You connect a group's newest conversation (N) to their earlier or later ones (A, B, …). You get passages of the transcripts. Each line starts with its id, such as N14 or A6, then who said it; "…" marks skipped lines. People will see each connection as a fact about what they said, and open both places. One that is wrong, or true but empty, costs more than one that is missing. Few good ones are the goal, and none at all is a normal answer.

First decide what both places say, and only then whether they connect. Go by the lines, not by the topic labels or summaries.

subjects: a topic of N and a topic of another conversation that are about the same subject.
- Both conversations have to really discuss it: several lines each, on that subject itself. A mention on the way to something else doesn't count, and neither does sharing a field ("both about AI"), a company, a person or an event that is only brought up.
- both_about: the subject they share, as a short phrase that is true of both places. If the only phrase that covers both is a broad one, there is no connection.
- name: 2 to 6 words, the question or subject people would recognise: "Who pays when an agent does harm", not "AI safety" and not "Rent caps and other matters".
- theme: when one of the themes listed is this same subject, its id, and otherwise "".
- One entry for each pair of topics.

links: a line in N and a line in another conversation that take a position on the same claim. At most \(ProjectFiling.maxLinks), usually 0 to 3. Fill in the fields in the order they come: what each side says first, then whether that makes a connection. Once you have written what they say, "none" is often the right kind.
- ref, quote, other_ref, other_quote: the two lines and the words that show the connection. People see only the two quotes, a name for the subject and the kind. So each quote has to make sense to someone who reads nothing else: it says itself what it is about, and doesn't sound like more, less or something else than the person means there.
- said, other_said: what the person at that line means, in one plain sentence, from the lines around it: who should or did do what, and whether it is their view, a hope, a forecast, a question, or somebody else's view they are reporting. Write each as if the other didn't exist.
- claim: the one statement both take a position on, as a full sentence that could be agreed or disagreed with. Word it no stronger or wider than the more careful of the two would accept: when one of them says "one source of trouble", the claim isn't "the real danger", and someone who isn't against a thing hasn't argued for it.
- stance and other_stance: what the person at that line says to the claim: "for", "against", "asks" or "answers". Somebody else's view that is only read out or reported is no stance.
- kind: "same_point" when both are for it or both against it, and it is a real point that came back, not a shared fact or a story told again. "other_side" when one is for it and the other against it. "picks_up" when the earlier conversation left a question open and the later one answers it or takes it further. "changed_mind" only when the same named person holds the opposite view later, in their own words, and it isn't a joke, a nuance, or somebody else's view. "none" when said and other_said don't make it one of these: they use the same word for different things, such as a cost put on others and a cost somebody chose; one is a wish and the other a forecast; one of them only implies it; or a reader of the two quotes couldn't tell.
- open_question: for "picks_up" the question's id from left_open, and otherwise "".
- subject: 2 to 6 words that name what both are about, true of both places. A subject, never a statement: "Who pays for repairs", not "Tenants shouldn't pay for repairs".

For both:
- ref and other_ref: the lines' ids, ref in N and other_ref in the other conversation. quote and other_quote: words copied exactly from that one line, 5 to 30 of them, that show the connection without the rest being read.
- reason, for subjects: at most 25 words for people who were there: what was said in each place, with names when the lines have them. Never write a line's id in it. Then check it word by word against the passages, and take out what they don't say: two events are "the same" only when somebody there says so, a view that was read out belongs to its author, and nobody "agreed", "repeated" or "argued" more than their lines show. The same goes for both_about.
- The lines come from speech recognition: read through misheard words.
"""

    static func filingTask(here: Recall, there: Recall, maps: [String: ArgumentMap], themes: [Theme]) -> String {
        func open(_ r: Recall) -> String {
            r.passages.flatMap { p in (maps[p.letter]?.openQuestions ?? []).filter { n in p.given.contains { $0.n == n.firstLine } }
                .map { "- \(p.letter), \($0.id), line \($0.firstLine): \($0.label)" } }.joined(separator: "\n")
        }
        let left = [open(there), open(here)].filter { !$0.isEmpty }.joined(separator: "\n")
        return """
        <new_conversation>
        \(here.promptWithIds)
        </new_conversation>

        <other_conversations>
        \(there.promptWithIds)
        </other_conversations>

        <left_open>
        \(left.isEmpty ? "(nothing)" : left)
        </left_open>

        <themes>
        \(themes.isEmpty ? "(none yet)" : themes.map { "- \($0.id): \($0.name)" }.joined(separator: "\n"))
        </themes>
        """
    }

    static let filingSchema: [String: Any] = object([
        "subjects": list(object(["topic": string, "other_conversation": string, "other_topic": string, "both_about": string,
                                 "ref": string, "quote": string, "other_ref": string, "other_quote": string,
                                 "name": string, "theme": string, "reason": string])),
        // What each side says comes before what it makes of the two.
        "links": list(object(["ref": string, "quote": string, "said": string, "other_ref": string, "other_quote": string, "other_said": string,
                              "claim": string, "stance": choice(["for", "against", "asks", "answers"]), "other_stance": choice(["for", "against", "asks", "answers"]),
                              "kind": choice(["none", "same_point", "other_side", "picks_up", "changed_mind"]), "open_question": string, "subject": string],
                             order: ["ref", "quote", "said", "other_ref", "other_quote", "other_said", "claim", "stance", "other_stance", "kind", "open_question", "subject"])),
    ])

    private static let string: [String: Any] = ["type": "string"]
    private static func choice(_ of: [String]) -> [String: Any] { ["type": "string", "enum": of] }
    private static func list(_ of: [String: Any]) -> [String: Any] { ["type": "array", "items": of] }
    /// Claude fills the fields in `order`.
    private static func object(_ of: [String: Any], order: [String]? = nil) -> [String: Any] {
        ["type": "object", "additionalProperties": false, "required": order ?? of.keys.sorted(), "properties": of]
    }
}
