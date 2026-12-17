import Foundation

// MARK: - Transcript

enum LineSource: String, Codable { case mic, replay, typed }

struct TranscriptLine: Codable, Identifiable, Hashable {
    var n: Int            // 1-based; the argument map refers to lines as L<n>
    var at: Date
    var text: String
    var source: LineSource
    var ask: Bool = false // this line was addressed to Theseus
    var id: Int { n }
}

// MARK: - Research cards

enum CardKind: String, Codable, CaseIterable {
    case factCheck = "fact_check", data, research, news, definition, answer

    var title: String {
        switch self {
        case .factCheck: return "Fact check"
        case .data: return "Data"
        case .research: return "Research"
        case .news: return "News"
        case .definition: return "Definition"
        case .answer: return "Answer"
        }
    }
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
}

// MARK: - Argument map

enum NodeType: String, Codable, CaseIterable { case root, thread, claim, pro, con, evidence, question, gap }
enum Drift: String, Codable, CaseIterable { case onTrack = "on_track", tangent, offTrack = "off_track" }
enum EvidenceStatus: String, Codable, CaseIterable { case none, unverified, supported, disputed, mixed }

struct MapNode: Codable, Identifiable, Hashable {
    var id: String
    var parent: String        // "" for the root
    var type: NodeType
    var label: String
    var summary: String
    var drift: Drift
    var evidence: EvidenceStatus
    var cardId: String        // "" if none
    var branchedFrom: String  // "" if none
    var firstLine: Int
}

struct ArgumentMap: Codable, Hashable {
    var centralQuestion: String = ""
    var currentNodeId: String = ""
    var path: [String] = []
    var nodes: [MapNode] = []

    func node(_ id: String) -> MapNode? { nodes.first { $0.id == id } }
}

// MARK: - Session

enum Proactivity: String, Codable, CaseIterable, Identifiable {
    case off, quiet, balanced, eager
    var id: String { rawValue }
    var title: String { rawValue.capitalized }
    /// (cooldown seconds, minimum new words) between checks for something worth researching.
    var pacing: (cooldown: TimeInterval, minWords: Int)? {
        switch self {
        case .off: return nil
        case .quiet: return (75, 50)
        case .balanced: return (30, 25)
        case .eager: return (20, 15)
        }
    }
    /// At most this many unprompted cards in any 10 minutes. Direct questions don't count.
    var cardsPer10Min: Int {
        switch self {
        case .off: return 0
        case .quiet: return 2
        case .balanced: return 4
        case .eager: return 7
        }
    }
}

struct SessionMeta: Codable, Identifiable, Hashable {
    var id: String
    var title: String
    var createdAt: Date
    var outline: String
    var proactivity: Proactivity
}

enum WorkState: Equatable { case idle, working, error }

struct Usage: Sendable, Codable {
    var input = 0, cacheRead = 0, cacheWrite = 0, output = 0, searches = 0
    static func + (a: Usage, b: Usage) -> Usage {
        Usage(input: a.input + b.input, cacheRead: a.cacheRead + b.cacheRead, cacheWrite: a.cacheWrite + b.cacheWrite,
              output: a.output + b.output, searches: a.searches + b.searches)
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
        var sources: [SourceDTO]?
    }
    var cards: [CardDTO]?
}

/// What the map model returns: only what changed since the previous map.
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
    }
    var central_question: String?
    var current_node_id: String?
    var ops: [OpDTO]?
}

/// The triage step: is there something in the new lines worth researching right now?
struct TriageDTO: Decodable {
    var check: Bool?
    var claim: String?
    var map_node_id: String?
}

extension ArgumentMap {
    /// The map as a compact indented outline with ids, for the prompt (much smaller than JSON).
    var promptOutline: String {
        guard let root = nodes.first(where: { $0.type == .root }) else { return "(empty: this is the first map)" }
        var children: [String: [MapNode]] = [:]
        for n in nodes where n.id != root.id { children[n.parent, default: []].append(n) }
        var out = "root: \(root.label)\n"
        func walk(_ n: MapNode, _ depth: Int) {
            var tags = [n.type.rawValue]
            if n.drift != .onTrack { tags.append(n.drift.rawValue) }
            if n.evidence != .none { tags.append(n.evidence.rawValue) }
            tags.append(n.firstLine > 0 ? "L\(n.firstLine)" : "not discussed yet")
            out += String(repeating: "  ", count: depth) + "- \(n.id) [\(tags.joined(separator: ", "))] \(n.label)"
            if !n.summary.isEmpty { out += ": \(n.summary)" }
            out += "\n"
            for c in children[n.id] ?? [] { walk(c, depth + 1) }
        }
        for c in children[root.id] ?? [] { walk(c, 0) }
        return out
    }

    /// Apply the model's edits. Nothing is ever deleted: the map only grows, moves and relabels,
    /// and the view collapses what isn't in focus.
    func applying(_ dto: MapEditDTO, upTo lastLine: Int) -> ArgumentMap {
        var m = self
        if m.nodes.first(where: { $0.type == .root }) == nil {
            m.nodes.insert(MapNode(id: "root", parent: "", type: .root, label: dto.central_question ?? "Discussion",
                                   summary: "", drift: .onTrack, evidence: .none, cardId: "", branchedFrom: "", firstLine: 0), at: 0)
        }
        let rootId = m.nodes.first(where: { $0.type == .root })!.id
        if let q = dto.central_question?.trimmingCharacters(in: .whitespacesAndNewlines), !q.isEmpty {
            m.centralQuestion = q
            if let i = m.nodes.firstIndex(where: { $0.id == rootId }) { m.nodes[i].label = q }
        }
        func clean(_ s: String?) -> String { (s ?? "").trimmingCharacters(in: .whitespacesAndNewlines) }

        for op in dto.ops ?? [] {
            let id = clean(op.id)
            guard !id.isEmpty, id != rootId else { continue }
            let line = op.first_line ?? -1
            let validLine = (0...max(lastLine, 0)).contains(line) ? line : nil
            if let i = m.nodes.firstIndex(where: { $0.id == id }) {
                // update (an "add" of an existing id is an update too)
                if !clean(op.parent).isEmpty { m.nodes[i].parent = clean(op.parent) }
                if let t = NodeType(rawValue: clean(op.type)), t != .root { m.nodes[i].type = t }
                if !clean(op.label).isEmpty { m.nodes[i].label = clean(op.label) }
                if !clean(op.summary).isEmpty { m.nodes[i].summary = clean(op.summary) }
                if let d = Drift(rawValue: clean(op.drift)) { m.nodes[i].drift = d }
                if let e = EvidenceStatus(rawValue: clean(op.evidence)), m.nodes[i].cardId.isEmpty { m.nodes[i].evidence = e }
                if let l = validLine, l > 0 { m.nodes[i].firstLine = l }
            } else if clean(op.op) != "update" || !clean(op.label).isEmpty {
                let label = clean(op.label)
                guard label.count >= 3 else { continue }   // skip junk like "x"
                let type = NodeType(rawValue: clean(op.type)).flatMap { $0 == .root ? nil : $0 } ?? .claim
                m.nodes.append(MapNode(
                    id: id, parent: clean(op.parent).isEmpty ? rootId : clean(op.parent), type: type,
                    label: label, summary: clean(op.summary),
                    drift: Drift(rawValue: clean(op.drift)) ?? .onTrack,
                    evidence: EvidenceStatus(rawValue: clean(op.evidence)) ?? .none,
                    cardId: "", branchedFrom: "", firstLine: validLine ?? 0))
            }
        }

        // Safe to draw: every parent exists, no cycles.
        let ids = Set(m.nodes.map(\.id))
        for i in m.nodes.indices where m.nodes[i].id != rootId {
            if !ids.contains(m.nodes[i].parent) || m.nodes[i].parent == m.nodes[i].id { m.nodes[i].parent = rootId }
        }
        var parentOf = Dictionary(uniqueKeysWithValues: m.nodes.map { ($0.id, $0.parent) })
        for i in m.nodes.indices {
            var visited = Set<String>()
            var cur = m.nodes[i].id
            while let p = parentOf[cur], !p.isEmpty {
                if visited.contains(cur) { m.nodes[i].parent = rootId; parentOf[m.nodes[i].id] = rootId; break }
                visited.insert(cur)
                cur = p
            }
        }

        let current = clean(dto.current_node_id)
        if ids.contains(current), current != rootId {
            m.currentNodeId = current
            if m.path.last != current { m.path.append(current) }
        }
        if m.centralQuestion.isEmpty { m.centralQuestion = m.nodes.first { $0.id == rootId }?.label ?? "" }
        return m
    }
}
