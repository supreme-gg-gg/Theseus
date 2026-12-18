import Foundation

/// `theseus score <run-dir> --reference ref.md`: judge a run's argument map against a coarse reference tree.
///
/// The reference holds only the essence of the discussion (topics and main positions). The generated map
/// is expected to be messier and more detailed; it is scored mainly on whether that essence is there and
/// in the right place, then on wrong nodes, duplicates and wordiness. A judge model does the matching.
extension CLI {
    static let scoreSchema: [String: Any] = [
        "type": "object",
        "additionalProperties": false,
        "required": ["coverage_table", "wrong_nodes", "duplicate_groups", "misplaced", "verbosity", "notes"],
        "properties": [
            "coverage_table": ["type": "string"],
            "wrong_nodes": idWhyList,
            "duplicate_groups": [
                "type": "array",
                "items": [
                    "type": "object",
                    "additionalProperties": false,
                    "required": ["ids", "why"],
                    "properties": [
                        "ids": ["type": "array", "items": ["type": "string"]] as [String: Any],
                        "why": ["type": "string"],
                    ] as [String: Any],
                ] as [String: Any],
            ] as [String: Any],
            "misplaced": idWhyList,
            "verbosity": ["type": "integer"],
            "notes": ["type": "string"],
        ] as [String: Any],
    ]

    private static let idWhyList: [String: Any] = [
        "type": "array",
        "items": [
            "type": "object",
            "additionalProperties": false,
            "required": ["id", "why"],
            "properties": ["id": ["type": "string"], "why": ["type": "string"]] as [String: Any],
        ] as [String: Any],
    ]

    static let judgeSystem = """
You judge an automatically generated argument map of a recorded discussion against a coarse reference tree written by a person.

The reference lists only the essence: the main topics (T1, T2, …) and the main positions in each (P1.1, …). The generated map was built live from speech and is expected to be messier and more detailed than the reference; that is fine. Be flexible about wording and grouping: a reference point is found if the map clearly expresses the same idea somewhere sensible, even split across a couple of nodes or under a differently named topic. This is an assistant, not formal verification.

Return:
- coverage_table: plain text, one line for EVERY reference id, topics and points, in order, formatted exactly as
  T1 | yes | t-budget, t-spending
  P1.1 | partly | c-tax-cuts
  The middle column is yes, partly or no; the last column lists the map ids that hold it (empty when no).
- wrong_nodes: map nodes that misrepresent what was said (a position nobody took, reversed meaning, attributing an agreed point as contested or vice versa when clearly wrong). Not merely vague or unimportant nodes. Use the transcript excerpt lines only through the map's own line numbers and the reference.
- duplicate_groups: sets of map nodes that say the same thing (near-repeats), with why.
- misplaced: nodes clearly under the wrong topic.
- Nodes marked "(folded in, shown when opened)" are hidden until the user opens their parent. They count for coverage (a point found only there is "partly"), not for wordiness, duplicates or wrong nodes.
- verbosity (visible nodes only): 1 = a concise overview someone could glance at during the talk, 3 = detailed but readable, 5 = minutes, far too much to glance at.
- notes: 2-4 sentences on the map's main strengths and problems.
"""

    static func score(_ args: [String]) async throws -> Int32 {
        let o = try parse(args, switches: [])
        guard let dirPath = o.positional.first, let refPath = o.value("reference") else {
            throw LLMError(kind: .api, message: "usage: theseus score <run-dir> --reference ref.md [--judge model]")
        }
        let dir = URL(fileURLWithPath: dirPath)
        guard let map = Files.readJSON(dir.appendingPathComponent("map.json"), as: ArgumentMap.self) else {
            throw LLMError(kind: .api, message: "No map.json in \(dirPath)")
        }
        let reference = try String(contentsOfFile: refPath, encoding: .utf8)
        let judge = ClaudeClient(model: o.value("judge") ?? "claude-opus-5-5")
        let refIds = referenceIds(reference)
        let task = """
        <reference_tree>
        \(reference)
        </reference_tree>

        <generated_map nodes="\(map.nodes.count)">
        Central question: \(map.centralQuestion)
        \(map.scoringOutline)
        </generated_map>

        Judge the generated map against the reference. You must return an entry for each of these reference ids:
        topics: \(refIds.topics.joined(separator: ", "))
        points: \(refIds.points.joined(separator: ", "))
        """
        let (data, usage, _) = try await judge.structured(
            system: judgeSystem,
            input: PromptInput(intro: "", stableLines: "", recentLines: "", task: task, cache: false),
            schema: scoreSchema, effort: .medium)
        try data.write(to: dir.appendingPathComponent("score.json"))
        guard let j = try JSONSerialization.jsonObject(with: data) as? [String: Any] else { return 1 }

        func val(_ s: String?) -> Double { s == "yes" ? 1 : s == "partly" ? 0.5 : 0 }
        // Parse the coverage table. Missing ids count as not found, so a lazy judge can't inflate the score.
        var found: [String: (String, [String])] = [:]
        for line in (j["coverage_table"] as? String ?? "").split(separator: "\n") {
            let cols = line.split(separator: "|", omittingEmptySubsequences: false).map { $0.trimmingCharacters(in: .whitespaces) }
            guard cols.count >= 2 else { continue }
            let ids = cols.count > 2 ? cols[2].split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty } : []
            found[cols[0]] = (cols[1].lowercased(), ids)
        }
        let topicCov = refIds.topics.isEmpty ? 0 : refIds.topics.map { val(found[$0]?.0) }.reduce(0, +) / Double(refIds.topics.count)
        let pointCov = refIds.points.isEmpty ? 0 : refIds.points.map { val(found[$0]?.0) }.reduce(0, +) / Double(refIds.points.count)
        let wrong = j["wrong_nodes"] as? [[String: Any]] ?? []
        let dups = j["duplicate_groups"] as? [[String: Any]] ?? []
        let dupExtra = dups.map { max(0, (($0["ids"] as? [String])?.count ?? 1) - 1) }.reduce(0, +)
        let misplaced = j["misplaced"] as? [[String: Any]] ?? []
        let lines = (try? String(contentsOf: dir.appendingPathComponent("transcript.jsonl"), encoding: .utf8))?
            .split(separator: "\n").count ?? 0
        let minutes = Double(lines) > 0 ? talkMinutes(dir) : 0
        let topLevel = map.nodes.filter { $0.parent == map.rootId }.count

        var md = "# Map score: \(dir.lastPathComponent)\n\n"
        md += "Reference: `\(refPath)` · judge `\(judge.model)` · judging cost $\(String(format: "%.2f", Pricing.dollars(usage, model: judge.model)))\n\n"
        md += "| Measure | Value |\n|---|---|\n"
        md += "| Reference topics covered | \(pct(topicCov)) |\n"
        md += "| Reference points covered | \(pct(pointCov)) |\n"
        md += "| Wrong nodes | \(wrong.count) |\n"
        md += "| Duplicate nodes | \(dupExtra) (in \(dups.count) groups) |\n"
        md += "| Misplaced nodes | \(misplaced.count) |\n"
        md += "| Wordiness (1 glanceable – 5 minutes) | \(j["verbosity"] as? Int ?? 0) |\n"
        md += "| Nodes | \(map.nodes.count)\(minutes > 0 ? String(format: " (%.0f per hour)", Double(map.nodes.count) / minutes * 60) : "") |\n"
        md += "| Items directly under the question | \(topLevel) |\n\n"
        md += "**Notes:** \(j["notes"] as? String ?? "")\n\n"
        md += "## Reference coverage\n\n"
        let answered = (refIds.topics + refIds.points).filter { found[$0] != nil }.count
        md += "Judge answered \(answered) of \(refIds.topics.count + refIds.points.count) reference ids.\n\n"
        for t in refIds.topics {
            md += "- **\(t)**: \(found[t]?.0 ?? "missing") → \(found[t]?.1.joined(separator: ", ") ?? "")\n"
            for p in refIds.points where p.hasPrefix("P" + t.dropFirst() + ".") {
                md += "  - \(p): \(found[p]?.0 ?? "missing") \(found[p]?.1.joined(separator: ", ") ?? "")\n"
            }
        }
        if !wrong.isEmpty {
            md += "\n## Wrong nodes\n\n" + wrong.map { "- `\($0["id"] as? String ?? "")` (\(map.node($0["id"] as? String ?? "")?.label ?? "?")): \($0["why"] as? String ?? "")" }.joined(separator: "\n") + "\n"
        }
        if !dups.isEmpty {
            md += "\n## Duplicates\n\n" + dups.map { "- \(($0["ids"] as? [String] ?? []).joined(separator: ", ")): \($0["why"] as? String ?? "")" }.joined(separator: "\n") + "\n"
        }
        if !misplaced.isEmpty {
            md += "\n## Misplaced\n\n" + misplaced.map { "- `\($0["id"] as? String ?? "")`: \($0["why"] as? String ?? "")" }.joined(separator: "\n") + "\n"
        }
        try md.write(to: dir.appendingPathComponent("score.md"), atomically: true, encoding: .utf8)
        print(md)
        return 0
    }

    /// T and P ids from the reference markdown ("## T1." headings, "- P1.1" bullets).
    static func referenceIds(_ ref: String) -> (topics: [String], points: [String]) {
        var t: [String] = [], p: [String] = []
        for line in ref.split(separator: "\n") {
            let l = line.trimmingCharacters(in: .whitespaces)
            if let r = l.range(of: #"^## (T\d+)"#, options: .regularExpression) { t.append(String(l[r].dropFirst(3))) }
            if let r = l.range(of: #"^- (P\d+\.\d+)"#, options: .regularExpression) { p.append(String(l[r].dropFirst(2))) }
        }
        return (t, p)
    }

    private static func pct(_ x: Double) -> String { String(format: "%.0f%%", x * 100) }

    /// Talk length from the run's summary ("Talk replayed: 54:26 …").
    private static func talkMinutes(_ dir: URL) -> Double {
        guard let s = try? String(contentsOf: dir.appendingPathComponent("summary.md"), encoding: .utf8),
              let r = s.range(of: #"Talk replayed: (\d+):(\d+)"#, options: .regularExpression) else { return 0 }
        let parts = s[r].dropFirst("Talk replayed: ".count).split(separator: ":").compactMap { Double($0) }
        return parts.count == 2 ? parts[0] + parts[1] / 60 : 0
    }
}

extension ArgumentMap {
    /// Every node with id, type, status, first line, label and summary: for the judge.
    var scoringOutline: String {
        guard let root = rootId else { return "(empty)" }
        var out = ""
        func walk(_ id: String, _ depth: Int) {
            for n in children(of: id) {
                var tags = [n.type.rawValue]
                if n.drift != .onTrack { tags.append(n.drift.rawValue) }
                if let s = n.status { tags.append(s) }
                tags.append(n.firstLine > 0 ? "L\(n.firstLine)" : "not discussed")
                out += String(repeating: "  ", count: depth) + "- \(n.id) [\(tags.joined(separator: ", "))] \(n.label)"
                if !n.summary.isEmpty { out += ": \(n.summary)" }
                out += "\n"
                for f in folded(into: n.id) {
                    out += String(repeating: "  ", count: depth + 1) + "- (folded in, shown when opened) \(f.label)"
                    if !f.summary.isEmpty { out += ": \(f.summary)" }
                    out += "\n"
                }
                walk(n.id, depth + 1)
            }
        }
        walk(root, 0)
        return out
    }
}
