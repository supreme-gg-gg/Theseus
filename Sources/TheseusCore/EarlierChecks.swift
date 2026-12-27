import Foundation
import NaturalLanguage

/// A claim someone makes again after a card in an earlier session of the project settled it: that card is offered, with
/// its date and Check Again, and nothing is looked up. Using the wrong card is worse than checking twice, so all of this
/// is strict and rarely applies. Whatever it can't be sure of is checked as always.
struct EarlierCheck: Codable, Hashable {
    var session: String
    var card: String
    var title: String
    var date: Date
    var headline: String
    var verdict: Verdict
    /// When it was checked.
    var checkedAt: Date

    init(_ card: Card, in e: ProjectIndex.Entry) {
        (session, self.card, title, date, headline, verdict, checkedAt) = (e.session, card.id, e.title, e.date, card.headline, card.verdict, card.createdAt)
    }

    /// Whether the claim is about something that is over: it names a past year, says nothing of now, and all its verbs are in
    /// the past. Only a language marked `tellsSettled` says so in a way that can be told here, so nothing else counts.
    static func isSettled(_ label: String, _ claim: String, in language: SessionLanguage, now: Date) -> Bool {
        let all = "\(label) \(claim)", thisYear = Calendar.current.component(.year, from: now)
        let years = years(in: all).compactMap { Int($0) }
        guard language.tellsSettled, let last = years.max(), last < thisYear,
              all.range(of: ofNow, options: [.regularExpression, .caseInsensitive]) == nil else { return false }
        let tagger = NLTagger(tagSchemes: [.lexicalClass, .lemma])
        tagger.string = label
        var past = 0, other = 0
        tagger.enumerateTags(in: label.startIndex..<label.endIndex, unit: .word, scheme: .lexicalClass, options: [.omitWhitespace, .omitPunctuation]) { tag, r in
            guard tag == .verb else { return true }
            let word = label[r].lowercased(), base = tagger.tag(at: r.lowerBound, unit: .word, scheme: .lemma).0?.rawValue.lowercased()
            // "Fell" is a form of "fall" and "cut" may be one of today, so only what differs from its base counts.
            let isPast = word == "was" || base != nil && word != base && !word.hasSuffix("s") && !word.hasSuffix("ing")
            if isPast { past += 1 } else { other += 1 }
            return true
        }
        return past > 0 && other == 0
    }
    private static let ofNow = #"\b(now|nowadays|currently|current|today|still|recent|recently|latest|ongoing|since|as of|so far|to date|yet|this|is|are|am|has|have|will|would)\b|n[’']t\b"#

    /// Whether a card answers this very claim: every word, number and year of the claim is in it.
    static func answers(_ card: Card, _ label: String, _ claim: String) -> Bool {
        guard card.kind != .news, card.confidence == .high, ListedClaim.repeats(label, card.about) else { return false }
        let said = "\(card.about) \(card.headline) \(card.detail)"
        // "Fell" and "falls" stay two words; "delist" and "delisted" are one.
        func stems(_ s: String) -> Set<String> { Set(ArgumentMap.meaningfulWords(s).map { $0.contains(where: \.isNumber) ? $0 : String($0.prefix(5)) }) }
        return stems(label).isSubset(of: stems(said)) && years(in: claim).isSubset(of: years(in: said)) && denies(label) == denies(card.about)
    }

    private static func years(in s: String) -> Set<String> {
        Set(s.split { !$0.isNumber }.map(String.init).filter { $0.count == 4 && ("1000"..."2999").contains($0) })
    }
    private static func denies(_ s: String) -> Bool { s.range(of: #"\b(not|no|never|none|nobody|without)\b"#, options: [.regularExpression, .caseInsensitive]) != nil }
}

extension Project {
    /// The cards with evidence that its sessions have, without what is left out of its memory. Reads every session.
    func checkedCards(_ index: ProjectIndex, library: URL = Session.root) -> [(entry: ProjectIndex.Entry, card: Card)] {
        index.entries.filter { remembers($0.session) }.flatMap { e -> [(entry: ProjectIndex.Entry, card: Card)] in
            guard let f = try? SessionFile(dir: library.appendingPathComponent(e.folder)) else { return [] }
            let forgotten = forgottenNodes(e, f.map)
            return f.checked.filter { c in c.mapNodeId.map { !forgotten.contains(f.map.aliases?[$0] ?? $0) } ?? true }.map { (e, $0) }
        }
    }

    /// The nodes of the topics that are left out.
    private func forgottenNodes(_ e: ProjectIndex.Entry, _ map: ArgumentMap) -> Set<String> {
        Set(e.topics.filter { !remembers(e.session, topic: $0.id) }.flatMap { map.ownPoints(of: $0.id) })
    }

    /// Questions its sessions left open, the last session's first.
    func leftOpen(_ index: ProjectIndex, library: URL = Session.root) -> [LeftOpen] {
        var out: [LeftOpen] = []
        for e in index.entries.filter({ remembers($0.session) }).sorted(by: { $0.date > $1.date }) {
            guard let f = try? SessionFile(dir: library.appendingPathComponent(e.folder)) else { continue }
            let forgotten = forgottenNodes(e, f.map)
            for q in f.map.openQuestions where !forgotten.contains(q.id) && !out.contains(where: { $0.question == q.label && $0.entry.session == e.session }) {
                guard let line = f.lines.first(where: { $0.n == q.firstLine }) else { continue }
                let words = WholeSentences.opening(line.text)
                let m = Moment(session: e.session, line: line.n, seconds: line.seconds(since: f.meta.createdAt), speaker: f.name(of: line),
                               quote: words, title: e.title, date: e.date)
                out.append(LeftOpen(question: q.label, entry: e, said: .init(point: q.label, moment: m, words: words)))
            }
        }
        return out
    }
}

/// A question an earlier session left open. It can be put in the outline of the next one.
struct LeftOpen: Identifiable, Hashable {
    var question: String
    var entry: ProjectIndex.Entry
    /// Where it came up.
    var said: ThemePage.Said
    var id: String { "\(said.id) \(question)" }

    /// In every session of the project but this one. Reads them away from the screen's thread.
    static func all(in project: String?, before session: String) async -> [LeftOpen] {
        guard let p = Project.find(project) else { return [] }
        let root = Session.root
        return await Task.detached(priority: .userInitiated) { p.leftOpen(p.searchable(p.index, except: session, unread: false), library: root) }.value
    }
}
