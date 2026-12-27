import Foundation

/// What a session came back to from the project's earlier ones, for its recap.
struct RecapConnections: Equatable {
    struct Item: Identifiable, Equatable {
        /// One, or several on the same shared subject.
        var links: [ProjectLink]
        /// The two sides in the order they were said, as their sessions name them now.
        var earlier: [Moment], later: [Moment]
        var link: ProjectLink { links[0] }
        /// Whether the words of both sides are shown. For a shared subject the buttons are enough: in a test, 3 of 12 had a
        /// quote that was unclear or misleading without the lines around it, while the subject was right in 11.
        var quoted: Bool { link.kind != .alsoDiscussed }
        /// The theme both sides belong to, or a few words for what they are about.
        var subject: String
        var id: String { link.id }
        /// A change of mind stays a question until somebody confirms it.
        var asks: Bool { link.state == .waiting }
    }

    /// The kinds that people see. The others are found and saved, and wait here until enough of them were right in a test.
    static let shown: Set<ProjectLink.Kind> = [.alsoDiscussed]

    let session: String
    let project: Project
    var items: [Item] = []
    /// How many themes the session is part of.
    var themes = 0
    /// It hasn't been compared with the others yet, or not since it was continued.
    var waiting = false

    /// nil outside a project, in one with nothing earlier to come back to, and when the session is kept out of its memory.
    init?(session: String, in project: Project?, index known: ProjectIndex? = nil, library: URL = Session.root,
          kinds: Set<ProjectLink.Kind> = RecapConnections.shown) {
        guard let project, project.remembers(session) else { return nil }
        let index = known ?? project.index
        guard let own = index.entries.first(where: { $0.session == session }), index.entries.contains(where: { $0.date < own.date && project.remembers($0.session) }) else { return nil }
        (self.session, self.project) = (session, project)
        let saved = ProjectConnections(project: project)
        let c = saved.visible(in: project, index: index)
        waiting = project.waiting(index, saved).contains { $0.session == session }
        themes = c.themes.filter { $0.sessions.contains(session) }.count

        let mine = c.links.filter { $0.later.session == session && $0.state != .removed && kinds.contains($0.kind) }
        var files: [String: SessionFile] = [:]
        for id in Set(mine.flatMap { [$0.earlier.session, $0.later.session] }) {
            guard let e = index.entries.first(where: { $0.session == id }) else { continue }
            files[id] = try? SessionFile(dir: library.appendingPathComponent(e.folder))
        }
        let all = mine.compactMap { l -> Item? in
            guard let a = l.earlier.now(index, files[l.earlier.session]), let b = l.later.now(index, files[l.later.session]) else { return nil }
            return Item(links: [l], earlier: [a], later: [b], subject: c.subject(of: l))
        }
        .sorted { ($0.asks ? 0 : 1, Self.order($0.link.kind), $0.later[0].line) < ($1.asks ? 0 : 1, Self.order($1.link.kind), $1.later[0].line) }
        // A subject has one row, with every moment on it.
        for i in all {
            guard let n = items.firstIndex(where: { !i.quoted && !$0.quoted && $0.subject == i.subject }) else { items.append(i); continue }
            items[n].links += i.links
            items[n].earlier = (items[n].earlier + i.earlier.filter { !items[n].earlier.contains($0) }).sorted { ($0.date, $0.line) < ($1.date, $1.line) }
            items[n].later += i.later.filter { !items[n].later.contains($0) }
        }
    }

    /// The most telling first.
    private static func order(_ k: ProjectLink.Kind) -> Int {
        [.changedMind, .otherSide, .picksUp, .samePoint, .alsoDiscussed].firstIndex(of: k) ?? 9
    }

    /// For the recap's Markdown. A change of mind nobody confirmed isn't in it.
    func markdown(in l: SessionLanguage) -> String {
        let sure = items.filter { !$0.asks }
        guard !sure.isEmpty else { return "" }
        let here = l[project.podcast ? .thisEpisode : .thisConversation]
        func place(_ m: Moment, _ name: String?) -> String { name.map { "\($0) · \(Moment.time(m.seconds))" } ?? m.label(in: l) }
        func side(_ m: Moment, _ name: String?) -> String { "  - \(place(m, name))\(l[.colon])\(m.speaker.map { $0 + l[.colon] } ?? "")\(l.quoted(m.quote))\n" }
        return "\n## \(l[project.podcast ? .connectionsEpisodes : .connectionsConversations])\n\n" + sure.map { i in
            i.quoted ? "- **\(i.link.title(in: l))**\(l[.colon])\(i.subject)\n" + side(i.earlier[0], nil) + side(i.later[0], here)
                : "- \(i.subject)\(l.text(.inBrackets, (i.earlier.map { place($0, nil) } + i.later.map { place($0, here) }).joined(separator: l[.semicolon])))\n"
        }.joined()
    }
}

extension LinkEnd {
    /// The moment with its session's title and its speaker's name as they are now. nil when the line is gone.
    func now(_ index: ProjectIndex, _ file: SessionFile?) -> Moment? {
        guard let file, let line = file.lines.first(where: { $0.n == moment.line }) else { return nil }
        var m = moment
        m.speaker = file.name(of: line)   // may have been named since
        m.seconds = line.seconds(since: file.meta.createdAt)
        if let e = index.entries.first(where: { $0.session == session }) { (m.title, m.date) = (e.title, e.date) }
        return m
    }
}

extension ProjectLink {
    func title(in l: SessionLanguage) -> String {
        switch kind {
        case .alsoDiscussed: l[.sameSubject]
        case .samePoint: l[.samePoint]
        case .otherSide: l[.otherSide]
        case .picksUp: l[.picksUp]
        case .changedMind: l[state == .waiting ? .changeOfMindAsk : .changeOfMind]
        }
    }
}

extension ProjectConnections {
    /// What a connection is about, in a few words: the theme both ends belong to, when there is one.
    func subject(of l: ProjectLink) -> String {
        func has(_ t: Theme, _ e: LinkEnd) -> Bool { t.topics.contains(Theme.Topic(session: e.session, topic: e.topic)) }
        return themes.first { has($0, l.earlier) && has($0, l.later) }?.name ?? l.subject ?? l.about
    }

    /// Takes connections away for good: filing the session again won't bring them back. Returns the themes they were holding
    /// together, for `restore`.
    mutating func remove(_ ids: [String]) -> [Theme] {
        let before = themes
        for i in links.indices where ids.contains(links[i].id) { links[i].state = .removed }
        prune()
        return before.filter { !themes.contains($0) }
    }

    /// Undoes `remove`.
    mutating func restore(_ those: [ProjectLink], themes held: [Theme]) {
        for l in those { if let i = links.firstIndex(where: { $0.id == l.id }) { links[i].state = l.state } }
        for t in held {
            if let j = themes.firstIndex(where: { $0.id == t.id }) { themes[j].topics += t.topics.filter { !themes[j].topics.contains($0) } } else { themes.append(t) }
        }
        prune()
    }

    mutating func confirm(_ id: String) {
        guard let i = links.firstIndex(where: { $0.id == id }), links[i].state == .waiting else { return }
        links[i].state = .shown
    }
}
