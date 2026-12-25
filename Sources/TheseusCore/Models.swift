import Foundation

// Saved with every session: lines, cards, map, claims, checks, usage and meta here, notes in Reasoning.swift, the list
// entry in Recap.swift. A new field on any of them must be optional (`var x: T? = nil`): a default value isn't enough,
// because decoding a file that lacks the field fails and the session opens without its cards.
// `testASessionSavedByVersion1StillOpens` checks it.

// MARK: - Transcript

enum LineSource: String, Codable { case mic, replay, typed }

struct TranscriptLine: Codable, Identifiable, Hashable {
    var n: Int            // 1-based; the argument map refers to lines as L<n>
    var at: Date
    var text: String
    var source: LineSource
    var ask: Bool = false // this line was addressed to Theseus
    /// Who said it: "Speaker 1" from diarization, a mic name, or a name from a labelled replay.
    var speaker: String? = nil
    var id: Int { n }

    /// Since the session started, breaks included. The transcript and the buttons that open it both show this.
    func seconds(since start: Date) -> Double { max(0, at.timeIntervalSince(start)) }
}

// MARK: - Research cards

enum CardKind: String, Codable, CaseIterable {
    case factCheck = "fact_check", data, research, news, definition, answer

    /// In English, for run reports. The apps show `title(in:)`, in the session's language (SessionText.swift).
    var title: String { title(in: .english) }
    var symbol: String {
        switch self {
        case .factCheck: return "checkmark.seal"
        case .data: return "number"
        case .research: return "books.vertical"
        case .news: return "newspaper"
        case .definition: return "character.book.closed"
        case .answer: return "bubble.left.and.text.bubble.right"
        }
    }
}

enum Verdict: String, Codable, CaseIterable {
    case supported, disputed, mixed, unclear, na = "n/a"

    /// The word shown on a card, in English; "" for n/a (definitions, plain data, news). The apps show `label(in:)`.
    var label: String { label(in: .english) }
}

enum Confidence: String, Codable, CaseIterable { case high, medium, low }

struct CardSource: Codable, Hashable {
    var title: String
    var url: String
    var fromSearch: Bool // URL came back from a real web search in that turn
}

enum CardOrigin: String, Codable { case proactive, direct }

struct Card: Codable, Identifiable, Hashable {
    var id: String
    var createdAt: Date
    var origin: CardOrigin
    var question: String?
    var kind: CardKind
    var about: String
    var headline: String
    var detail: String
    var verdict: Verdict
    var confidence: Confidence
    var sources: [CardSource]
    var mapNodeId: String?
    var pinned: Bool = false
    var dismissed: Bool = false
    /// Seconds to this card from the oldest line the look hadn't read yet (or from the question, or from the tap on a listed claim).
    var latency: Double? = nil
    /// The transcript line it answers: the newest line triage saw, or the question's line.
    var line: Int? = nil
    /// An answer Claude was sure of without searching the web, so it has no sources. nil on every other card.
    var unsearched: Bool? = nil
    /// What it checked is the claim of its map node, so its verdict is the node's badge. nil or false: it is only about the node.
    var checksNode: Bool? = nil
    /// The places in earlier sessions of the project that it rests on; empty when it says they have nothing on it. nil on
    /// every other card. Nothing in it was said in this session, so it stays off the map and out of the checks.
    var moments: [Moment]? = nil

}

extension Array where Element == Card {
    /// The cards on the map, by the node each is about. A node folded into another passes its cards on.
    func byNode(_ map: ArgumentMap) -> [String: [Card]] {
        var out: [String: [Card]] = [:]
        for c in self {
            guard let raw = c.mapNodeId else { continue }
            let id = map.aliases?[raw] ?? raw
            if map.node(id) != nil { out[id, default: []].append(c) }
        }
        return out
    }
}

// MARK: - Argument map

/// `evidence` nodes are no longer made (evidence is a badge on the claim), but maps saved by earlier versions can
/// contain them, so the case stays for decoding.
enum NodeType: String, Codable, CaseIterable {
    case root, thread, claim, pro, con, evidence, question, gap

    /// For becomes against and the reverse; anything else stays what it is.
    var otherSide: NodeType { self == .pro ? .con : self == .con ? .pro : self }
}
enum Drift: String, Codable, CaseIterable { case onTrack = "on_track", tangent, offTrack = "off_track" }
enum EvidenceStatus: String, Codable, CaseIterable {
    case none, unverified, supported, disputed, mixed

    /// The badge a card's verdict gives; nil when it gives none.
    init?(_ verdict: Verdict) {
        switch verdict {
        case .supported: self = .supported
        case .disputed: self = .disputed
        case .mixed: self = .mixed
        case .unclear, .na: return nil
        }
    }
    /// A card's verdict, rather than the map's own "none" or "not checked yet".
    var isVerdict: Bool { self != .none && self != .unverified }
}

struct MapNode: Codable, Identifiable, Hashable {
    var id: String
    var parent: String        // "" for the root
    var type: NodeType
    var label: String
    var summary: String
    var drift: Drift
    var evidence: EvidenceStatus
    var cardId: String        // the card behind the evidence badge, else the latest one about the node; "" if none
    var branchedFrom: String  // "" if none
    var firstLine: Int
    /// Claims: "agreed", "contested" or "open" (nil = not judged yet).
    var status: String? = nil
}

struct ArgumentMap: Codable, Hashable {
    var centralQuestion: String = ""
    var currentNodeId: String = ""
    var path: [String] = []
    var nodes: [MapNode] = []
    /// Ids the model used for a node that duplicated an existing one -> the existing node's id.
    var aliases: [String: String]?
    /// The topic (a thread directly under the root) the conversation is in now: the live map only edits inside it.
    var activeTopic: String?
    /// Nodes folded into another by the merger. Kept, so nothing is lost and a merge can be undone.
    var archive: [MapNode]?
    /// Lines that never got onto the map: Claude declined them, or couldn't be reached before the session ended.
    /// nil in a session saved before this was kept.
    var unread: [Int]?

    func node(_ id: String) -> MapNode? { nodes.first { $0.id == id } }
}

// MARK: - Session

/// How much Theseus does on its own. Every card is made the same way on every level; what changes is how many
/// claims are checked without being asked, which is nearly all of the cost.
enum Proactivity: String, Codable, CaseIterable, Identifiable {
    case off, quiet, balanced, eager
    var id: String { rawValue }
    var title: String { rawValue.capitalized }
    /// (cooldown seconds, minimum new words) between looks for a claim worth checking. A look is cheap, and Balanced's
    /// checks are limited, so it looks often. Eager's aren't: looking as often there would cost far more.
    var pacing: (cooldown: TimeInterval, minWords: Int)? {
        switch self {
        case .off: return nil
        case .quiet: return (75, 50)
        case .balanced: return (15, 15)
        case .eager: return (20, 15)
        }
    }
    /// Quiet and Balanced list the claims they don't check themselves, to be checked with a tap.
    var listsClaims: Bool { self == .quiet || self == .balanced }
    /// Balanced: at most this many checks of its own in any 10 minutes (18 an hour, up to about $1.60 in all).
    static let balancedChecksPer10Min = 3
    /// Eager: at most this many unprompted cards in any 10 minutes. Direct questions don't count.
    static let eagerCardsPer10Min = 7

    /// Whether a claim is checked right away. On Balanced an ordinary claim can't take the last check of the
    /// 10 minutes, so there is one left when something disputed or important comes up.
    func checksNow(important: Bool, recentChecks: Int) -> Bool {
        switch self {
        case .off, .quiet: return false
        case .balanced: return recentChecks < (important ? Self.balancedChecksPer10Min : Self.balancedChecksPer10Min - 1)
        case .eager: return true
        }
    }
    /// Reasoning notes are the most forward thing Theseus does, so only the highest level has them.
    var showsReasoningNotes: Bool { self == .eager }
}

struct SessionMeta: Codable, Identifiable, Hashable {
    var id: String
    var title: String
    var createdAt: Date
    var outline: String
    var proactivity: Proactivity
    /// Names the user gave detected speakers, e.g. "Speaker 1" -> "Ben".
    var speakerNames: [String: String]? = nil
    /// The project it is in (Project.swift). One this device doesn't have shows as none.
    var project: String? = nil
    /// The language it is held in (`SessionLanguage.id`). nil: English, as every session before languages was.
    var language: String? = nil
    /// The name of the audio file it was made from (Import.swift). nil: it was held live.
    var importedFrom: String? = nil
}

enum WorkState: Equatable { case idle, working, error }

struct Usage: Sendable, Codable {
    var input = 0, cacheRead = 0, cacheWrite = 0, output = 0, searches = 0
    /// US$, priced per response as it came in (`Pricing.dollars`).
    var cost = 0.0
    static func + (a: Usage, b: Usage) -> Usage {
        Usage(input: a.input + b.input, cacheRead: a.cacheRead + b.cacheRead, cacheWrite: a.cacheWrite + b.cacheWrite,
              output: a.output + b.output, searches: a.searches + b.searches, cost: a.cost + b.cost)
    }
}

// MARK: - What the model returns (tolerant: every field optional)

struct CardsDTO: Decodable {
    struct CardDTO: Decodable {
        struct SourceDTO: Decodable { var title: String?; var url: String? }
        var kind: String?
        var about: String?
        var headline: String?
        var detail: String?
        var verdict: String?
        var confidence: String?
        var map_node_id: String?
        var checks_node: Bool?   // the verdict is also the verdict on that node
        var sources: [SourceDTO]?
    }
    var cards: [CardDTO]?
}

/// What the map model returns: only what changed since the previous map. When the step is split, the quick call fills
/// in the route and the slow one the edits.
struct MapEditDTO: Decodable {
    struct OpDTO: Decodable {
        var op: String?          // "add" | "update"
        var id: String?
        var parent: String?      // "" = unchanged (update) / root (add)
        var type: String?
        var label: String?
        var summary: String?
        var drift: String?
        var evidence: String?
        var first_line: Int?     // -1 = unchanged
        var status: String?      // claims: agreed | contested | open | ""
    }
    var central_question: String?
    var current_node_id: String?
    var ops: [OpDTO]?
    // Routing (v0.2): where the latest lines belong before any edits.
    var route: String?           // continue | switch | new | tangent
    var route_topic_id: String?  // switch: an existing topic id
    var new_topic_id: String?    // new / tangent
    var new_topic_label: String?
    var from_line: Int?          // new / tangent / switch: the first line on that topic (split step)
    var topic_summary: String?   // rolling 1-2 sentence summary of the active topic ("" = unchanged)
    var reasoning_flag: ReasoningFlagDTO?   // an obvious reasoning problem in the new lines (Reasoning.swift)
}

/// The per-topic merger: tidies one topic's subtree when the talk leaves it (or every ~10 minutes).
struct MapMergeDTO: Decodable {
    struct OpDTO: Decodable {
        var op: String?          // merge | move | side | relabel | correct | status | gap | split
        var id: String?          // the node (gap: a new id)
        var target: String?      // merge: absorb into; move: new parent; gap: parent
        var summary: String?     // correct
        var label: String?       // relabel / correct / gap
        var status: String?      // status: agreed | contested | open
        var side: String?        // side / move: for | against its (new) direct parent
    }
    var topic_summary: String?
    var ops: [OpDTO]?
}

/// The periodic tidy-up: regroup topics, move misplaced nodes, fix labels. Never deletes.
struct MapTidyDTO: Decodable {
    struct OpDTO: Decodable {
        var op: String?          // "group" | "move" | "covered" | "relabel"
        var id: String?          // group: the new thread's id; move/covered/relabel: the node
        var parent: String?      // group/move: the new parent ("" = root for group); covered: the topic that covered it
        var label: String?       // group: the new thread's label; relabel: the new label
        var members: [String]?   // group: the nodes to move under the new thread
    }
    var central_question: String?
    var ops: [OpDTO]?
}

/// The triage step: is there something in the new lines worth researching right now?
struct TriageDTO: Decodable {
    var check: Bool?
    var claim: String?
    var label: String?      // the claim in a few words, for the list
    var priority: String?   // high | normal
    var earlier: String?    // what someone referred to from an earlier session of the project
}

/// A claim worth checking that Theseus didn't check on its own (Quiet, Balanced). A tap checks it.
struct ListedClaim: Codable, Identifiable, Hashable {
    var id = "claim-" + UUID().uuidString.prefix(8).lowercased()
    /// In a few words, for the list.
    var label: String
    /// In full, for the check.
    var text: String
    /// The transcript line it was picked at.
    var line: Int
    var at: Date
    /// It was checked, and nothing reliable enough for a card turned up.
    var noAnswer = false
    /// The card of an earlier session of the project that settled it, shown in place of a new check.
    var earlier: EarlierCheck? = nil

    /// Whether a claim says nothing that `earlier` (a listed claim, or what a card is about) doesn't: most of its words
    /// are there, and all its numbers and names. The model is asked not to pick a claim twice, but over a long talk it
    /// does. A claim of one or two words is too little to go by, so it repeats only itself.
    static func repeats(_ claim: String, _ earlier: String) -> Bool {
        let new = ArgumentMap.meaningfulWords(claim), old = ArgumentMap.meaningfulWords(earlier)
        guard new.count >= 3 else { return !new.isEmpty && new == old }
        // Writing without capitals (Chinese) doesn't show which words are names, so there one different word is
        // enough to make it another claim, unless the claim is long.
        let share = claim.contains(where: \.isCased) ? 0.7 : 0.85
        // "Unemployment fell under Obama" is not "Unemployment fell under Trump". The first word has a capital anyway.
        // "Israeli" and "Israel's" are the same name.
        let names = claim.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).dropFirst()
            .filter { $0.first?.isUppercase ?? false }.map { String($0.lowercased().prefix(5)) }
        guard new.filter({ $0.contains(where: \.isNumber) }).isSubset(of: old),
              names.allSatisfy({ n in old.contains { $0.hasPrefix(n) } }) else { return false }
        return Double(new.intersection(old).count) / Double(new.count) >= share
    }
}

/// What Theseus has checked on its own, for Balanced's limit and so the same claim isn't looked up twice.
struct CheckHistory: Codable, Hashable {
    static let maxNoCard = 20
    /// When, in the last 10 minutes.
    var own: [Date] = []
    /// Claims that gave no card.
    var noCard: [String] = []
}

extension ArgumentMap {
    static let maxTopics = 6
    /// The thread that the oldest topics are filed under when there are too many (`normalize`).
    static let earlierTopicsId = "t-earlier-topics"
    static let maxAddsPerUpdate = 2

    var rootId: String? { nodes.first(where: { $0.type == .root })?.id }

    private var childrenIndex: [String: [MapNode]] {
        var c: [String: [MapNode]] = [:]
        for n in nodes where n.type != .root { c[n.parent, default: []].append(n) }
        return c
    }

    /// The node directly under the root that contains `id` (itself if it is one).
    func topLevel(of id: String) -> String? {
        guard let root = rootId else { return nil }
        let parent = Dictionary(nodes.map { ($0.id, $0.parent) }, uniquingKeysWith: { a, _ in a })
        var cur = id
        var seen = Set<String>()
        while let p = parent[cur], p != root, !p.isEmpty, !seen.contains(cur) { seen.insert(cur); cur = p }
        return parent[cur] == root ? cur : nil
    }

    /// The latest line anywhere under a node: how recently a topic was active.
    func lastActivity(_ id: String) -> Int {
        let kids = childrenIndex
        var best = 0
        var st = [id]
        while let c = st.popLast() {
            best = max(best, node(c)?.firstLine ?? 0)
            st.append(contentsOf: (kids[c] ?? []).map(\.id))
        }
        return best
    }

    /// Every node with ids, for the tidy-up and for small maps.
    var promptOutline: String { outline(focus: nil, summaries: true) }

    /// What the map model sees each update: the current topic in full, other topics with their direct
    /// children only. Keeps the prompt small however long the discussion runs.
    var compactOutline: String {
        nodes.count <= 30 ? promptOutline : outline(focus: topLevel(of: currentNodeId), summaries: true)
    }

    private func outline(focus: String?, summaries: Bool) -> String {
        guard let root = nodes.first(where: { $0.type == .root }) else { return "(empty: this is the first map)" }
        let children = childrenIndex
        var out = "root: \(root.label)\n"
        func count(_ id: String) -> Int { (children[id] ?? []).reduce(0) { $0 + 1 + count($1.id) } }
        func walk(_ n: MapNode, _ depth: Int, full: Bool) {
            var tags = [n.type.rawValue]
            if n.drift != .onTrack { tags.append(n.drift.rawValue) }
            if n.evidence != .none { tags.append(n.evidence.rawValue) }
            tags.append(n.firstLine > 0 ? "L\(n.firstLine)" : "not discussed yet")
            if n.id == currentNodeId { tags.append("CURRENT") }
            out += String(repeating: "  ", count: depth) + "- \(n.id) [\(tags.joined(separator: ", "))] \(n.label)"
            if summaries && full && !n.summary.isEmpty { out += ": \(n.summary)" }
            out += "\n"
            let kids = children[n.id] ?? []
            if full || depth == 0 {
                for c in kids {
                    if full { walk(c, depth + 1, full: true) }
                    else {
                        let hidden = count(c.id)
                        out += String(repeating: "  ", count: depth + 1) + "- \(c.id) [\(c.type.rawValue)] \(c.label)"
                            + (hidden > 0 ? " (+\(hidden) below)" : "") + "\n"
                    }
                }
            }
        }
        for c in children[root.id] ?? [] { walk(c, 0, full: focus == nil || focus == c.id) }
        return out
    }

    // MARK: Duplicate detection

    private static let stopwords: Set<String> = ["the", "a", "an", "of", "and", "or", "to", "in", "on", "for", "is", "are",
                                                 "as", "by", "with", "vs", "versus", "its", "it", "be", "not", "no", "s"]
    static func words(_ label: String) -> Set<String> {
        let cleaned = label.lowercased().map { $0.isLetter || $0.isNumber ? $0 : " " }
        return Set(Words.split(String(cleaned).split(separator: " ").map(String.init)).filter { !stopwords.contains($0) })
    }

    /// An existing node that says the same thing: same words, or nearly (Jaccard >= 0.75 with 3+ words).
    /// `scope`: look only among these nodes.
    func duplicate(of label: String, type: NodeType, in scope: Set<String>? = nil) -> String? {
        let w = Self.words(label)
        guard !w.isEmpty else { return nil }
        let wantThread = type == .thread
        for n in nodes where n.type != .root && (n.type == .thread) == wantThread && scope?.contains(n.id) ?? true {
            let o = Self.words(n.label)
            if o == w { return n.id }
            let inter = Double(w.intersection(o).count), uni = Double(w.union(o).count)
            if min(w.count, o.count) >= 3 && inter / uni >= 0.75 { return n.id }
        }
        return nil
    }

    /// Text from the map model, ready to show: a stray bracket or quote left at the end is cut off, and text that
    /// is code or a placeholder rather than words ("ImportError_placeholder") comes back empty, so whatever the
    /// map had before stays.
    static func readable(_ raw: String?) -> String {
        var s = (raw ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        while let last = s.last {
            let open: Character? = last == "}" ? "{" : last == "]" ? "[" : nil
            let unmatched = open.map { o in s.filter { $0 == last }.count > s.filter { $0 == o }.count }
                ?? (last == "\"" && s.filter { $0 == "\"" }.count % 2 == 1)
            guard unmatched else { break }
            s = String(s.dropLast()).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        let code = s.contains { "{}\\".contains($0) } || s.range(of: #"\w_\w"#, options: .regularExpression) != nil
        return code || s.lowercased().contains("placeholder") ? "" : s
    }

    /// Not a word or two: "房价会跌吗？" is a question too, in six characters and no spaces.
    static func validQuestion(_ q: String) -> Bool {
        q.columns >= 12 && q.wordCount >= 3
    }

    // MARK: Applying the model's edits

    /// Apply the model's edits. Nothing is ever deleted: the map only grows, moves and relabels,
    /// and the view collapses what isn't in focus.
    /// `onDrop`: told why, for each edit that is left out.
    func applying(_ dto: MapEditDTO, upTo lastLine: Int, scope initialScope: Set<String>? = nil, home: String? = nil,
                  maxNew: Int = ArgumentMap.maxAddsPerUpdate, onDrop: (MapDrop) -> Void = { _ in }) -> ArgumentMap {
        var m = self
        var scope = initialScope
        if m.rootId == nil {
            let read = Self.readable(dto.central_question)
            let q = Self.validQuestion(read) ? read : ""
            m.nodes.insert(MapNode(id: "root", parent: "", type: .root, label: q.isEmpty ? "Discussion" : q,
                                   summary: "", drift: .onTrack, evidence: .none, cardId: "", branchedFrom: "", firstLine: 0), at: 0)
        }
        let rootId = m.rootId!
        let q = Self.readable(dto.central_question)
        if Self.validQuestion(q) {
            m.centralQuestion = q
            if let i = m.nodes.firstIndex(where: { $0.id == rootId }) { m.nodes[i].label = q }
        }
        func clean(_ s: String?) -> String { (s ?? "").trimmingCharacters(in: .whitespacesAndNewlines) }
        var aliases = m.aliases ?? [:]
        /// New points whose id was taken by a point in another topic, and the id they got instead.
        var renamed: [String: String] = [:]
        func resolve(_ id: String) -> String { renamed[id] ?? aliases[id] ?? id }

        var ops = dto.ops ?? []
        let existing = Set(m.nodes.map(\.id))
        // A new point whose id (or an old alias of it) belongs to another topic is still a new point: give it its own id.
        if let sc = initialScope {
            for op in ops where clean(op.op) == "add" {
                let id = clean(op.id), taken = resolve(id)
                guard !id.isEmpty, taken != rootId, renamed[id] == nil, existing.contains(taken), !sc.contains(taken) else { continue }
                var n = max(lastLine, 1)
                while existing.contains("\(id)-\(n)") || aliases["\(id)-\(n)"] != nil { n += 1 }
                renamed[id] = "\(id)-\(n)"
            }
        }

        // Keep the map coarse: at most `maxNew` new nodes per update, topics and positions first.
        // A new node that repeats one already there becomes an update of it (below), so it doesn't count.
        func isAdd(_ o: MapEditDTO.OpDTO) -> Bool {
            guard !existing.contains(resolve(clean(o.id))), clean(o.op) != "update" else { return false }
            let type = NodeType(rawValue: clean(o.type)) ?? .claim
            return m.duplicate(of: Self.readable(o.label), type: type, in: type == .thread ? nil : initialScope) == nil
        }
        func rank(_ o: MapEditDTO.OpDTO) -> Int {
            switch NodeType(rawValue: clean(o.type)) { case .thread: return 0; case .claim: return 1; case .question: return 2; default: return 3 }
        }
        let adds = ops.enumerated().filter { isAdd($0.element) }
        if adds.count > maxNew {
            let keep = Set(adds.sorted { (rank($0.element), $0.offset) < (rank($1.element), $1.offset) }
                .prefix(maxNew).map(\.offset))
            for _ in keep.count..<adds.count { onDrop(.overLimit) }
            ops = ops.enumerated().filter { !isAdd($0.element) || keep.contains($0.offset) }.map(\.element)
        }

        for op in ops {
            var id = resolve(clean(op.id))
            guard !id.isEmpty, id != rootId else { continue }
            var parent = resolve(clean(op.parent))
            // Working set: the live call may only touch the active topic. Edits elsewhere are dropped,
            // and new nodes pointed elsewhere land in the active topic.
            if let sc = scope {
                if existing.contains(id) && !sc.contains(id) { onDrop(.outsideTopic); continue }
                // A point that is already there stays where it is ("" means the parent isn't changing).
                if !sc.contains(parent) { parent = existing.contains(id) ? "" : home ?? parent }
                scope?.insert(id)   // nodes added in this update are part of the working set too
            }
            let line = op.first_line ?? -1
            let validLine = (0...max(lastLine, 0)).contains(line) ? line : nil
            var isNew = m.nodes.firstIndex(where: { $0.id == id }) == nil
            let type = NodeType(rawValue: clean(op.type)).flatMap { $0 == .root ? nil : $0 }
            // A new node that repeats an existing one becomes an update of that one. Only in this topic: a point that
            // was also made in another one belongs in both. (A topic is the same topic wherever it is.)
            if isNew, let dup = m.duplicate(of: Self.readable(op.label), type: type ?? .claim, in: type == .thread ? nil : scope) {
                if let sc = scope, !sc.contains(dup) { onDrop(.outsideTopic); continue }   // a topic elsewhere: the route says when to go there
                aliases[id] = dup
                id = dup
                isNew = false
            }
            if let i = m.nodes.firstIndex(where: { $0.id == id }) {
                // update (an "add" of an existing id is an update too)
                // The topic itself stays a topic where it is: only the global pass moves one.
                if !parent.isEmpty, parent != id, id != home, clean(op.op) == "update" { m.nodes[i].parent = parent }
                if let t = type, id != home, clean(op.op) == "update" { m.nodes[i].type = t }
                if !Self.readable(op.label).isEmpty, clean(op.op) == "update" || !m.nodes[i].label.isLabel { m.nodes[i].label = Self.readable(op.label) }
                if !Self.readable(op.summary).isEmpty { m.nodes[i].summary = Self.readable(op.summary) }
                if let d = Drift(rawValue: clean(op.drift)) { m.nodes[i].drift = d }
                if let e = EvidenceStatus(rawValue: clean(op.evidence)), m.nodes[i].cardId.isEmpty { m.nodes[i].evidence = e }
                if let l = validLine, l > 0, m.nodes[i].firstLine == 0 || clean(op.op) == "update" { m.nodes[i].firstLine = l }
                if ["agreed", "contested", "open"].contains(clean(op.status)) { m.nodes[i].status = clean(op.status) }
            } else if isNew && (clean(op.op) != "update" || !Self.readable(op.label).isEmpty) {
                let label = Self.readable(op.label)
                guard label.isLabel else { onDrop(.noLabel); continue }   // junk like "x"
                m.nodes.append(MapNode(
                    id: id, parent: parent.isEmpty ? rootId : parent, type: type ?? .claim,
                    label: label, summary: Self.readable(op.summary),
                    drift: Drift(rawValue: clean(op.drift)) ?? .onTrack,
                    evidence: EvidenceStatus(rawValue: clean(op.evidence)) ?? .none,
                    cardId: "", branchedFrom: "", firstLine: validLine ?? 0,
                    status: ["agreed", "contested", "open"].contains(clean(op.status)) ? clean(op.status) : nil))
            }
        }
        m.aliases = aliases.isEmpty ? nil : aliases

        let current = resolve(clean(dto.current_node_id))
        if m.node(current) != nil, current != rootId {
            m.currentNodeId = current
            if m.path.last != current { m.path.append(current) }
        }
        m.normalize()
        if m.centralQuestion.isEmpty { m.centralQuestion = m.node(rootId)?.label ?? "" }
        return m
    }

    /// Apply a tidy-up: group topics under a broader one, move misplaced nodes, relabel. Never deletes.
    /// `frozen`: topics that changed parent recently; the pass doesn't move or group them again.
    func applying(_ dto: MapTidyDTO, frozen: Set<String> = []) -> ArgumentMap {
        var m = self
        guard let rootId = m.rootId else { return m }
        func clean(_ s: String?) -> String { (s ?? "").trimmingCharacters(in: .whitespacesAndNewlines) }
        let aliases = m.aliases ?? [:]
        func resolve(_ id: String) -> String { aliases[id] ?? id }
        let q = Self.readable(dto.central_question)
        if Self.validQuestion(q) {
            m.centralQuestion = q
            if let i = m.nodes.firstIndex(where: { $0.id == rootId }) { m.nodes[i].label = q }
        }
        for op in dto.ops ?? [] {
            let id = resolve(clean(op.id))
            let parent = resolve(clean(op.parent))
            switch clean(op.op) {
            case "group":
                let members = (op.members ?? []).map { resolve(clean($0)) }
                    .filter { m.node($0)?.type == .thread && !frozen.contains($0) }
                let label = Self.readable(op.label)
                guard members.count >= 2, label.isLabel, !id.isEmpty else { continue }
                // A group named like one of its members is a re-nest ("Settlements" > "Settlements"):
                // that member should take the others in instead, which the model can do with move.
                if members.contains(where: { Self.similarLabels(m.node($0)?.label ?? "", label) }) { continue }
                var gid = id
                if let existing = m.node(id), existing.type == .thread { gid = existing.id }
                else if m.node(id) != nil { gid = id + "-group" }
                if m.node(gid) == nil {
                    let p = m.node(parent) != nil ? parent : rootId
                    let first = members.compactMap { m.node($0)?.firstLine }.filter { $0 > 0 }.min() ?? 0
                    m.nodes.append(MapNode(id: gid, parent: p, type: .thread, label: label, summary: "",
                                           drift: .onTrack, evidence: .none, cardId: "", branchedFrom: "", firstLine: first))
                }
                for mem in members where mem != gid {
                    if let i = m.nodes.firstIndex(where: { $0.id == mem }) { m.nodes[i].parent = gid }
                }
            case "move":
                guard id != rootId, !frozen.contains(id), m.node(id)?.type == .thread, m.node(parent) != nil, parent != id, !m.subtree(id).contains(parent),
                      let i = m.nodes.firstIndex(where: { $0.id == id }) else { continue }
                m.nodes[i].parent = parent
            case "covered":
                // An outline topic the talk took up under another name: it isn't waiting to be discussed any more.
                // Only an untouched one, into a topic that was discussed.
                guard id != rootId, m.node(id)?.type == .thread, m.firstDiscussed(id) == nil, m.children(of: id).isEmpty,
                      m.node(parent)?.type == .thread, m.firstDiscussed(parent) != nil, parent != Self.earlierTopicsId else { continue }
                m.fold(id, into: parent)
            case "relabel":
                guard Self.readable(op.label).isLabel, let i = m.nodes.firstIndex(where: { $0.id == id }) else { continue }
                m.nodes[i].label = Self.readable(op.label)
            default: continue
            }
        }
        m.normalize()
        return m
    }

    static func meaningfulWords(_ s: String) -> Set<String> {
        let stop: Set<String> = ["the", "a", "an", "of", "and", "or", "in", "on", "to", "for", "vs", "with", "about"]
        return Set(Words.split(s.lowercased().split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init)).filter { !stop.contains($0) })
    }

    /// True when two labels share most of their meaningful words.
    static func similarLabels(_ a: String, _ b: String) -> Bool {
        let x = meaningfulWords(a), y = meaningfulWords(b)
        guard !x.isEmpty, !y.isEmpty else { return false }
        return Double(x.intersection(y).count) / Double(min(x.count, y.count)) >= 0.75
    }

    /// Rules the code enforces whatever the model returns:
    /// every parent exists and there are no cycles; only topics, questions and gaps sit directly under
    /// the root; and if there are still too many topics, the least recently active ones are tucked
    /// under "Earlier topics" (collapsed, not lost).
    mutating func normalize() {
        guard let rootId else { return }
        let ids = Set(nodes.map(\.id))
        for i in nodes.indices where nodes[i].id != rootId {
            if !ids.contains(nodes[i].parent) || nodes[i].parent == nodes[i].id { nodes[i].parent = rootId }
        }
        var parentOf = Dictionary(nodes.map { ($0.id, $0.parent) }, uniquingKeysWith: { a, _ in a })
        for i in nodes.indices {
            var visited = Set<String>()
            var cur = nodes[i].id
            while let p = parentOf[cur], !p.isEmpty {
                if visited.contains(cur) { nodes[i].parent = rootId; parentOf[nodes[i].id] = rootId; break }
                visited.insert(cur)
                cur = p
            }
        }

        // Loose claims and arguments under the root go under the current topic (or the latest one).
        let topics = nodes.filter { $0.parent == rootId && $0.type == .thread }
        let home = topLevel(of: currentNodeId).flatMap { t in topics.contains { $0.id == t } ? t : nil }
            ?? topics.max { lastActivity($0.id) < lastActivity($1.id) }?.id
        for i in nodes.indices where nodes[i].parent == rootId && [.claim, .pro, .con, .evidence].contains(nodes[i].type) {
            if let home { nodes[i].parent = home } else { nodes[i].type = .thread }
        }

        // Reasons hang off positions, one level deep: a pro/con under another pro/con moves up to its claim.
        // (One rebuttal level is allowed: a con answering a pro, or the reverse.)
        for i in nodes.indices where [.pro, .con].contains(nodes[i].type) {
            var p = nodes[i].parent, type = nodes[i].type
            var hops = 0
            while let pn = node(p), [.pro, .con].contains(pn.type), let gp = node(pn.parent), [.pro, .con].contains(gp.type), hops < 10 {
                // Whoever answers an objection to a point is on that point's side.
                if pn.type == .con { type = type.otherSide }
                p = pn.parent; hops += 1
            }
            nodes[i].parent = p
            nodes[i].type = type
        }

        // Too many topics: tuck the least recently active ones under "Earlier topics".
        let earlierId = Self.earlierTopicsId
        var top = nodes.filter { $0.parent == rootId && $0.type == .thread && $0.id != earlierId }
        let limit = Self.maxTopics + 2
        if top.count > limit {
            if node(earlierId) == nil {
                nodes.append(MapNode(id: earlierId, parent: rootId, type: .thread, label: "Earlier topics", summary: "",
                                     drift: .onTrack, evidence: .none, cardId: "", branchedFrom: "", firstLine: 1))
            }
            let active = topLevel(of: currentNodeId)
            top.sort { lastActivity($0.id) < lastActivity($1.id) }
            for t in top where t.id != active && t.id != activeTopic && nodes.filter({ $0.parent == rootId && $0.type == .thread }).count > Self.maxTopics {
                if let i = nodes.firstIndex(where: { $0.id == t.id }) { nodes[i].parent = earlierId }
            }
        }
    }
}
