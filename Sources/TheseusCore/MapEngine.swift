import Foundation

/// Map v0.2: focus and context.
///   - Long-term memory: one line per topic (label, when it was discussed, a rolling summary).
///   - Working set: the active topic's subtree. The live map call sees only that plus the latest lines,
///     and may only edit inside it. A routing decision first says where the new lines belong.
///     (On the Mac these are two calls, `EngineProfile.twoCallMap`: where the talk is, then what was argued since the last read.)
///   - Per-topic merger: when the talk leaves a topic (or every ~10 minutes), one call tidies that
///     subtree only: fold duplicates, set agreed / contested / open, add gaps for unexplored sub-questions.
///   - Global pass: sees only the topic outline; regroups topics and fixes the central question.
/// Every change is logged (map-edits.jsonl) with the node as it was, so it can be undone.
extension ArgumentMap {
    func children(of id: String) -> [MapNode] { nodes.filter { $0.parent == id && $0.type != .root } }

    /// All ids under (and including) a node.
    func subtree(_ id: String) -> Set<String> {
        var out = Set<String>()
        var st = [id]
        while let c = st.popLast() {
            guard !out.contains(c) else { continue }
            out.insert(c)
            st.append(contentsOf: nodes.filter { $0.parent == c }.map(\.id))
        }
        return out
    }

    var topics: [MapNode] {
        guard let root = rootId else { return [] }
        return nodes.filter { $0.parent == root && $0.type == .thread }
    }

    /// Every topic (thread) under `id`, at any depth.
    func nestedTopics(of id: String) -> [MapNode] {
        let ids = subtree(id)
        return nodes.filter { $0.id != id && $0.type == .thread && ids.contains($0.id) }
    }

    /// The points of a topic, without those of the topics nested in it. Includes the topic itself.
    func ownPoints(of id: String) -> [String] {
        let nested = nestedTopics(of: id).reduce(into: Set<String>()) { $0.formUnion(subtree($1.id)) }
        let ids = subtree(id).subtracting(nested)
        return nodes.map(\.id).filter { ids.contains($0) }
    }

    /// Where a topic was first taken up: its own first line, else the first of anything under it. nil when nobody did.
    func firstDiscussed(_ id: String) -> Int? {
        if let own = node(id)?.firstLine, own > 0 { return own }
        return subtree(id).compactMap { node($0)?.firstLine }.filter { $0 > 0 }.min()
    }

    /// The labels for the session list: the topics that were discussed, the top level first, then those nested in them.
    /// "Earlier topics" is a drawer, not a topic.
    var discussedTopics: [MapNode] {
        (topics + topics.flatMap { nestedTopics(of: $0.id) }).filter { $0.id != Self.earlierTopicsId && firstDiscussed($0.id) != nil }
    }

    /// Outline topics nobody took up, wherever the global pass has put them; not a heading over several of them.
    var undiscussedTopics: [MapNode] {
        nodes.filter { $0.type == .thread && firstDiscussed($0.id) == nil && nestedTopics(of: $0.id).isEmpty }
    }

    /// Long-term memory: every topic in one or two lines, in the order they came up.
    var topicOutline: String {
        guard let root = rootId else { return "(no topics yet)" }
        let top = nodes.filter { $0.parent == root && $0.type != .root }
            .sorted { ($0.firstLine == 0 ? Int.max : $0.firstLine) < ($1.firstLine == 0 ? Int.max : $1.firstLine) }
        if top.isEmpty { return "(no topics yet)" }
        var out = ""
        for t in top {
            let size = subtree(t.id).count - 1
            var tags = [t.type.rawValue]
            if t.drift != .onTrack { tags.append(t.drift.rawValue) }
            if t.firstLine == 0 { tags.append("not discussed yet") }
            else { tags.append("L\(t.firstLine)–L\(lastActivity(t.id))") }
            if size > 0 { tags.append("\(size) nodes") }
            if t.id == activeTopic { tags.append("ACTIVE") }
            out += "- \(t.id) [\(tags.joined(separator: ", "))] \(t.label)"
            if !t.summary.isEmpty { out += " — \(t.summary)" }
            out += "\n"
            for sub in children(of: t.id) where sub.type == .thread {
                out += "  - \(sub.id) [sub-topic\(firstDiscussed(sub.id) == nil ? ", not discussed yet" : "")] \(sub.label)\n"
            }
        }
        return out
    }

    /// The working set: one topic's subtree in full.
    func subtreeOutline(_ id: String) -> String {
        guard let top = node(id) else { return "(none)" }
        var out = ""
        func walk(_ n: MapNode, _ depth: Int) {
            var tags = [n.type.rawValue]
            if n.drift != .onTrack { tags.append(n.drift.rawValue) }
            if n.evidence != .none { tags.append(n.evidence.rawValue) }
            if let s = n.status { tags.append(s) }
            tags.append(n.firstLine > 0 ? "L\(n.firstLine)" : "not discussed yet")
            if n.id == currentNodeId { tags.append("CURRENT") }
            out += String(repeating: "  ", count: depth) + "- \(n.id) [\(tags.joined(separator: ", "))] \(n.label)"
            if !n.summary.isEmpty { out += ": \(n.summary)" }
            out += "\n"
            for c in children(of: n.id) { walk(c, depth + 1) }
        }
        walk(top, 0)
        return out
    }

    /// Route the latest lines, then apply the edits inside the (new) active topic only.
    func applyingStep(_ dto: MapEditDTO, upTo lastLine: Int, onDrop: (MapDrop) -> Void = { _ in }) -> ArgumentMap {
        var m = self
        func clean(_ s: String?) -> String { (s ?? "").trimmingCharacters(in: .whitespacesAndNewlines) }
        if m.rootId == nil {
            let q = Self.readable(dto.central_question)
            m.nodes.insert(MapNode(id: "root", parent: "", type: .root, label: Self.validQuestion(q) ? q : "Discussion",
                                   summary: "", drift: .onTrack, evidence: .none, cardId: "", branchedFrom: "", firstLine: 0), at: 0)
        }
        let rootId = m.rootId!
        let aliases = m.aliases ?? [:]
        func resolve(_ id: String) -> String { aliases[id] ?? id }

        // 1. Route.
        let decision = clean(dto.route)
        let target = resolve(clean(dto.route_topic_id))
        let firstNew = dto.from_line ?? max(1, lastLine)
        switch decision {
        case "switch", "continue":
            if let t = m.takeUp(target, from: firstNew) { m.activeTopic = t }
        case "new", "tangent":
            let label = Self.readable(dto.new_topic_label)
            var id = clean(dto.new_topic_id)
            if label.count >= 3 {
                if let dup = m.duplicate(of: label, type: .thread), let t = m.takeUp(dup, from: firstNew) {
                    m.activeTopic = t   // a "new" topic that already exists is a return to it
                } else {
                    if id.isEmpty || m.node(id) != nil { id = "t-" + String(label.lowercased().filter { $0.isLetter || $0 == " " }
                        .split(separator: " ").prefix(3).joined(separator: "-")) + "-\(lastLine)" }
                    m.nodes.append(MapNode(id: id, parent: rootId, type: .thread, label: label, summary: "",
                                           drift: decision == "tangent" ? .tangent : .onTrack, evidence: .none,
                                           cardId: "", branchedFrom: m.activeTopic ?? "", firstLine: firstNew))
                    m.activeTopic = id
                }
            }
        default: break
        }
        if m.activeTopic.flatMap({ m.node($0) }) == nil { m.activeTopic = m.topics.filter { $0.id != Self.earlierTopicsId }.max { m.lastActivity($0.id) < m.lastActivity($1.id) }?.id }

        // 2. Edits inside the working set. With no topic yet, the first edits may create one.
        let scope = m.activeTopic.map { m.subtree($0) }
        m = m.applying(dto, upTo: lastLine, scope: scope, home: m.activeTopic, onDrop: onDrop)
        if let t = m.activeTopic {
            m.setSummary(of: t, dto.topic_summary)
            if let cur = m.node(m.currentNodeId), !m.subtree(t).contains(cur.id) { m.currentNodeId = t }
        }
        return m
    }

    /// The slow call of a split step: edits inside one topic, whether or not the talk is still on it.
    func applyingPoints(_ dto: MapEditDTO, topic: String, upTo lastLine: Int, maxNew: Int,
                        onDrop: (MapDrop) -> Void = { _ in }) -> ArgumentMap {
        var dto = dto
        dto.current_node_id = nil   // that is for the quick call to say
        if !centralQuestion.isEmpty, centralQuestion != "Discussion" { dto.central_question = nil }   // only the global pass changes it
        var m = applying(dto, upTo: lastLine, scope: subtree(topic), home: topic, maxNew: maxNew, onDrop: onDrop)
        m.setSummary(of: topic, dto.topic_summary)
        return m
    }

    /// The talk is on this topic: returns the top-level topic its points go to. An outline topic reached for the first
    /// time is discussed from `line` on, and gets a place of its own: the global pass may have put it under another
    /// topic before anyone spoke about it, and everything said on it would be filed there.
    private mutating func takeUp(_ id: String, from line: Int) -> String? {
        if let i = nodes.firstIndex(where: { $0.id == id }), nodes[i].type == .thread, nodes[i].firstLine == 0 {
            if id != Self.earlierTopicsId, firstDiscussed(id) == nil, let rootId { nodes[i].parent = rootId }
            nodes[i].firstLine = line
        }
        return reopenTopic(of: id)
    }

    private mutating func setSummary(of topic: String, _ raw: String?) {
        let summary = Self.shortSummary(Self.readable(raw))
        if summary.wordCount >= 3, let i = nodes.firstIndex(where: { $0.id == topic }) { nodes[i].summary = summary }
    }

    /// Which lines were said on each topic, worked out from where its points first came up: a line belongs to the
    /// topic of the latest point before it. For a session opened again, whose map steps aren't in memory.
    func linesByTopic(count: Int) -> [String: [Int]] {
        var topicOf: [String: String] = [:]
        for t in topics { for id in subtree(t.id) { topicOf[id] = t.id } }
        for t in children(of: Self.earlierTopicsId) { for id in subtree(t.id) { topicOf[id] = t.id } }
        topicOf[Self.earlierTopicsId] = nil
        let points = nodes.filter { $0.firstLine > 0 && topicOf[$0.id] != nil }.sorted { $0.firstLine < $1.firstLine }
        guard count > 0, let first = points.first else { return [:] }
        var out: [String: [Int]] = [:]
        var current = topicOf[first.id]!, next = 0
        for line in 1...count {
            while next < points.count, points[next].firstLine <= line { current = topicOf[points[next].id]!; next += 1 }
            out[current, default: []].append(line)
        }
        return out
    }

    /// The top-level topic that holds `id`. One filed under "Earlier topics" comes back out: the talk is on it again.
    /// nil for "Earlier topics" itself, which is a drawer, not a topic anyone discusses.
    mutating func reopenTopic(of id: String) -> String? {
        guard let rootId, let top = topLevel(of: id) else { return nil }
        guard top == Self.earlierTopicsId else { return top }
        guard let topic = children(of: top).first(where: { subtree($0.id).contains(id) })?.id,
              let i = nodes.firstIndex(where: { $0.id == topic }) else { return nil }
        nodes[i].parent = rootId
        return topic
    }

    /// Points the merger folded into this node (kept in the archive, shown when the node is opened).
    func folded(into id: String) -> [MapNode] {
        let al = aliases ?? [:]
        return (archive ?? []).filter { al[$0.id] == id }.sorted { $0.firstLine < $1.firstLine }
    }

    /// Folds a node into another: its children move over, and it goes to the archive with an alias. Nothing if that
    /// would fold a node into itself or into something under it.
    mutating func fold(_ id: String, into target: String) {
        guard id != target, node(target) != nil, !subtree(id).contains(target),
              let i = nodes.firstIndex(where: { $0.id == id }) else { return }
        let gone = nodes.remove(at: i)
        for j in nodes.indices where nodes[j].parent == id {
            nodes[j].parent = target
            // What answered an objection backs the point the objection was to.
            if gone.type == .con, gone.parent == target { nodes[j].type = nodes[j].type.otherSide }
        }
        if let t = nodes.firstIndex(where: { $0.id == target }) {
            // The card comes along (`byNode`), its verdict doesn't: the target may say something else, or more.
            if nodes[t].cardId.isEmpty { nodes[t].cardId = gone.cardId }
            if nodes[t].firstLine == 0 || (gone.firstLine > 0 && gone.firstLine < nodes[t].firstLine) { nodes[t].firstLine = gone.firstLine }
        }
        archive = (archive ?? []) + [gone]
        var al = aliases ?? [:]
        al[id] = target
        for (k, v) in al where v == id { al[k] = target }
        aliases = al
        if currentNodeId == id { currentNodeId = target }
    }

    /// "for" or "against": which side of its direct parent a reason is on. Anything else, or a node that isn't a reason: no change.
    private mutating func setSide(of id: String, _ side: String) {
        guard let i = nodes.firstIndex(where: { $0.id == id }), [.pro, .con].contains(nodes[i].type) else { return }
        if side == "for" { nodes[i].type = .pro } else if side == "against" { nodes[i].type = .con }
    }

    /// Links a card to the point it names. Its verdict becomes the point's badge only when the card checked that very
    /// claim: a true fact mentioned beside an opinion says nothing about the opinion. A card that is only about the
    /// point leaves an earned badge, and the card behind it, alone. Returns whether the map changed.
    mutating func link(_ card: Card) -> Bool {
        guard let id = card.mapNodeId, let i = nodes.firstIndex(where: { $0.id == id }),
              [.claim, .pro, .con, .question].contains(nodes[i].type) else { return false }
        let before = nodes[i]
        if card.checksNode == true, card.confidence != .low, nodes[i].type != .question, let badge = EvidenceStatus(card.verdict) {
            nodes[i].evidence = badge
            nodes[i].cardId = card.id
        } else if !nodes[i].evidence.isVerdict {
            // Plain data and answers give no verdict, but the point is no longer "not checked yet".
            if card.verdict == .na { nodes[i].evidence = .none }
            nodes[i].cardId = card.id
        }
        return nodes[i] != before
    }

    /// Apply the per-topic merger, only inside `topic`.
    /// - saidFrom: the first line the merger was shown, when the topic's earlier lines were left out: it can't
    ///   check a point from before that, so it doesn't correct one.
    func applyingMerge(_ dto: MapMergeDTO, topic: String, atLine: Int, maxGaps: Int = 2, saidFrom: Int = 0) -> ArgumentMap {
        var m = self
        func clean(_ s: String?) -> String { (s ?? "").trimmingCharacters(in: .whitespacesAndNewlines) }
        let aliases = m.aliases ?? [:]
        func resolve(_ id: String) -> String { aliases[id] ?? id }
        var gaps = m.subtree(topic).filter { m.node($0)?.type == .gap }.count
        for op in dto.ops ?? [] {
            let scope = m.subtree(topic)
            let id = resolve(clean(op.id))
            let target = resolve(clean(op.target))
            switch clean(op.op) {
            case "merge":
                guard id != topic, scope.contains(id), scope.contains(target) else { continue }
                m.fold(id, into: target)
            case "move":
                guard id != topic, scope.contains(id), scope.contains(target), !m.subtree(id).contains(target),
                      let i = m.nodes.firstIndex(where: { $0.id == id }) else { continue }
                m.nodes[i].parent = target
                // Under another parent a reason can change sides.
                m.setSide(of: id, clean(op.side))
            case "side":
                guard scope.contains(id) else { continue }
                m.setSide(of: id, clean(op.side))
            case "relabel":
                guard scope.contains(id), Self.readable(op.label).count >= 3, let i = m.nodes.firstIndex(where: { $0.id == id }) else { continue }
                m.nodes[i].label = Self.readable(op.label)
            case "correct":
                guard id != topic, scope.contains(id), let i = m.nodes.firstIndex(where: { $0.id == id }) else { continue }
                // A card's verdict is on the point as it stood, and a point from before the lines shown can't be checked.
                guard !m.nodes[i].evidence.isVerdict, saidFrom == 0 || m.nodes[i].firstLine >= saidFrom else { continue }
                let label = Self.readable(op.label), summary = Self.readable(op.summary)
                if label.count >= 3 { m.nodes[i].label = label }
                if !summary.isEmpty { m.nodes[i].summary = summary }
            case "status":
                guard scope.contains(id), ["agreed", "contested", "open"].contains(clean(op.status)),
                      let i = m.nodes.firstIndex(where: { $0.id == id }) else { continue }
                m.nodes[i].status = clean(op.status)
            case "split":
                let members = clean(op.target).split(separator: ",").map { resolve(clean(String($0))) }
                    .filter { m.node($0)?.parent == topic }
                guard members.count >= 2, !id.isEmpty, m.node(id) == nil, Self.readable(op.label).count >= 3,
                      let home = m.node(topic) else { continue }
                let first = members.compactMap { m.node($0)?.firstLine }.filter { $0 > 0 }.min() ?? 0
                m.nodes.append(MapNode(id: id, parent: home.parent, type: .thread, label: Self.readable(op.label), summary: "",
                                       drift: home.drift, evidence: .none, cardId: "", branchedFrom: "", firstLine: first))
                for j in m.nodes.indices where members.contains(m.nodes[j].id) { m.nodes[j].parent = id }
                if m.activeTopic == topic, m.subtree(id).contains(m.currentNodeId) { m.activeTopic = id }
            case "gap":
                guard gaps < maxGaps, Self.readable(op.label).count >= 3, !id.isEmpty, m.node(id) == nil else { continue }
                let parent = scope.contains(target) ? target : topic
                m.nodes.append(MapNode(id: id, parent: parent, type: .gap, label: Self.readable(op.label), summary: "",
                                       drift: .onTrack, evidence: .none, cardId: "", branchedFrom: "", firstLine: 0))
                gaps += 1
            default: continue
            }
        }
        m.setSummary(of: topic, dto.topic_summary)
        m.normalize()
        return m
    }

    /// A topic summary is a glance, not a paragraph: two sentences, about 45 words at most.
    static func shortSummary(_ s: String) -> String {
        var sentences: [String] = []
        s.enumerateSubstrings(in: s.startIndex..., options: .bySentences) { sub, _, _, stop in
            if let sub { sentences.append(sub.trimmingCharacters(in: .whitespaces)) }
            if sentences.count == 2 { stop = true }
        }
        var out = sentences.isEmpty ? s : sentences.joined(separator: " ")
        let words = out.split(separator: " ")
        if words.count > 45 { out = words.prefix(45).joined(separator: " ") + "…" }
        return out
    }

    /// What changed between two maps, with the old node kept so each change can be undone.
    static func changes(from a: ArgumentMap, to b: ArgumentMap) -> [[String: Any]] {
        let old = Dictionary(a.nodes.map { ($0.id, $0) }, uniquingKeysWith: { x, _ in x })
        let new = Dictionary(b.nodes.map { ($0.id, $0) }, uniquingKeysWith: { x, _ in x })
        func json(_ n: MapNode) -> Any {
            (try? JSONSerialization.jsonObject(with: JSONEncoder().encode(n))) ?? [:]
        }
        var out: [[String: Any]] = []
        for n in b.nodes {
            if let o = old[n.id] {
                if o != n { out.append(["change": "update", "id": n.id, "before": json(o), "after": json(n)]) }
            } else {
                out.append(["change": "add", "id": n.id, "after": json(n)])
            }
        }
        for o in a.nodes where new[o.id] == nil {
            out.append(["change": "archive", "id": o.id, "before": json(o)])
        }
        if a.centralQuestion != b.centralQuestion {
            out.append(["change": "question", "before": a.centralQuestion, "after": b.centralQuestion])
        }
        return out
    }
}

extension ArgumentMap {
    /// Where a topic stands: the status the map gave it, else what its claims add up to
    /// (any contested claim → contested; every claim agreed → agreed; open claims or questions → open).
    func topicStatus(_ id: String) -> String? {
        if let s = node(id)?.status, ["agreed", "contested", "open"].contains(s) { return s }
        var agreed = 0, contested = 0, open = 0
        for n in subtree(id) where n != id {
            guard let m = node(n) else { continue }
            if m.type == .claim {
                switch m.status {
                case "agreed": agreed += 1
                case "contested": contested += 1
                case "open": open += 1
                default: break
                }
            } else if m.type == .question { open += 1 }
        }
        if contested > 0 { return "contested" }
        if agreed > 0 && open == 0 { return "agreed" }
        if open > 0 { return "open" }
        return nil
    }
}
