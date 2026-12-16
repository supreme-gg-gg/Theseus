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
    /// (cooldown seconds, minimum new words) before Theseus offers something unprompted.
    var pacing: (cooldown: TimeInterval, minWords: Int)? {
        switch self {
        case .off: return nil
        case .quiet: return (120, 80)
        case .balanced: return (45, 40)
        case .eager: return (20, 20)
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

struct Usage: Sendable {
    var input = 0, cacheRead = 0, output = 0
    static func + (a: Usage, b: Usage) -> Usage {
        Usage(input: a.input + b.input, cacheRead: a.cacheRead + b.cacheRead, output: a.output + b.output)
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

struct MapDTO: Decodable {
    struct NodeDTO: Decodable {
        var id: String?
        var parent: String?
        var type: String?
        var label: String?
        var summary: String?
        var drift: String?
        var evidence: String?
        var card_id: String?
        var branched_from: String?
        var first_line: Int?
    }
    var central_question: String?
    var current_node_id: String?
    var path: [String]?
    var nodes: [NodeDTO]?
}

extension ArgumentMap {
    /// The map in the same snake_case shape the model writes, for sending it back as "previous map".
    var modelJSON: String {
        let nodes: [[String: Any]] = self.nodes.map {
            ["id": $0.id, "parent": $0.parent, "type": $0.type.rawValue, "label": $0.label, "summary": $0.summary,
             "drift": $0.drift.rawValue, "evidence": $0.evidence.rawValue, "card_id": $0.cardId,
             "branched_from": $0.branchedFrom, "first_line": $0.firstLine]
        }
        let obj: [String: Any] = ["central_question": centralQuestion, "current_node_id": currentNodeId, "path": path, "nodes": nodes]
        guard let data = try? JSONSerialization.data(withJSONObject: obj, options: [.sortedKeys]) else { return "{}" }
        return String(decoding: data, as: UTF8.self)
    }

    /// Turn the model's output into a map that is safe to draw: one root, no dangling parents, no cycles.
    static func sanitized(_ dto: MapDTO, knownCardIds: Set<String>) -> ArgumentMap {
        var seen = Set<String>()
        var nodes: [MapNode] = []
        for n in dto.nodes ?? [] {
            guard let id = n.id?.trimmingCharacters(in: .whitespaces), !id.isEmpty, !seen.contains(id) else { continue }
            seen.insert(id)
            nodes.append(MapNode(
                id: id,
                parent: n.parent ?? "",
                type: NodeType(rawValue: n.type ?? "") ?? .claim,
                label: (n.label ?? "").trimmingCharacters(in: .whitespacesAndNewlines),
                summary: (n.summary ?? "").trimmingCharacters(in: .whitespacesAndNewlines),
                drift: Drift(rawValue: n.drift ?? "") ?? .onTrack,
                evidence: EvidenceStatus(rawValue: n.evidence ?? "") ?? .none,
                cardId: n.card_id ?? "",
                branchedFrom: n.branched_from ?? "",
                firstLine: n.first_line ?? 0))
        }

        var rootIndex = nodes.firstIndex { $0.type == .root } ?? nodes.firstIndex { $0.parent.isEmpty }
        if rootIndex == nil {
            nodes.insert(MapNode(id: "root", parent: "", type: .root, label: dto.central_question ?? "Discussion",
                                 summary: "", drift: .onTrack, evidence: .none, cardId: "", branchedFrom: "", firstLine: 0), at: 0)
            rootIndex = 0
        }
        let rootId = nodes[rootIndex!].id
        nodes[rootIndex!].parent = ""
        nodes[rootIndex!].type = .root
        let ids = Set(nodes.map(\.id))
        for i in nodes.indices where nodes[i].id != rootId {
            if nodes[i].type == .root { nodes[i].type = .thread }
            if !ids.contains(nodes[i].parent) || nodes[i].parent == nodes[i].id { nodes[i].parent = rootId }
            if !nodes[i].cardId.isEmpty && !knownCardIds.contains(nodes[i].cardId) { nodes[i].cardId = "" }
            if !nodes[i].branchedFrom.isEmpty && !ids.contains(nodes[i].branchedFrom) { nodes[i].branchedFrom = "" }
        }
        // Break cycles by re-attaching to the root.
        var parentOf = Dictionary(uniqueKeysWithValues: nodes.map { ($0.id, $0.parent) })
        for i in nodes.indices {
            var visited = Set<String>()
            var cur = nodes[i].id
            while let p = parentOf[cur], !p.isEmpty {
                if visited.contains(cur) { nodes[i].parent = rootId; parentOf[nodes[i].id] = rootId; break }
                visited.insert(cur)
                cur = p
            }
        }
        if nodes[rootIndex!].label.isEmpty { nodes[rootIndex!].label = dto.central_question ?? "Discussion" }

        return ArgumentMap(
            centralQuestion: dto.central_question ?? nodes[rootIndex!].label,
            currentNodeId: ids.contains(dto.current_node_id ?? "") ? dto.current_node_id! : "",
            path: (dto.path ?? []).filter { ids.contains($0) },
            nodes: nodes)
    }
}
