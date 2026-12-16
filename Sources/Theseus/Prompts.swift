import Foundation

extension Prompts {

    // MARK: Tools and schemas (JSON objects sent as-is to the API)

    static func webSearchTool(maxUses: Int) -> [String: Any] {
        return ["type": "web_search_20260318", "name": "web_search", "max_uses": maxUses]
    }

    static var showCardsTool: [String: Any] {
        [
            "name": "show_cards",
            "description": "Put research cards on the shared screen. Call exactly once at the end of your turn. Pass an empty list when nothing is worth showing.",
            "strict": true,
            "input_schema": cardsSchema,
        ]
    }

    /// {"cards": [...]}: the show_cards tool input for Claude, the JSON response schema for Gemini.
    static let cardsSchema: [String: Any] = [
            "type": "object",
            "additionalProperties": false,
            "required": ["cards"],
            "properties": [
                "cards": [
                    "type": "array",
                    "items": [
                        "type": "object",
                        "additionalProperties": false,
                        "required": ["kind", "about", "headline", "detail", "verdict", "confidence", "sources", "map_node_id"],
                        "properties": [
                            "kind": ["type": "string", "enum": CardKind.allCases.map(\.rawValue)] as [String: Any],
                            "about": ["type": "string"],
                            "headline": ["type": "string"],
                            "detail": ["type": "string"],
                            "verdict": ["type": "string", "enum": Verdict.allCases.map(\.rawValue)] as [String: Any],
                            "confidence": ["type": "string", "enum": Confidence.allCases.map(\.rawValue)] as [String: Any],
                            "map_node_id": ["type": "string"],
                            "sources": [
                                "type": "array",
                                "items": [
                                    "type": "object",
                                    "additionalProperties": false,
                                    "required": ["title", "url"],
                                    "properties": ["title": ["type": "string"], "url": ["type": "string"]] as [String: Any],
                                ] as [String: Any],
                            ] as [String: Any],
                        ] as [String: Any],
                    ] as [String: Any],
                ] as [String: Any],
            ] as [String: Any],
    ]

    static let mapSchema: [String: Any] = [
        "type": "object",
        "additionalProperties": false,
        "required": ["central_question", "current_node_id", "path", "nodes"],
        "properties": [
            "central_question": ["type": "string"],
            "current_node_id": ["type": "string"],
            "path": ["type": "array", "items": ["type": "string"]] as [String: Any],
            "nodes": [
                "type": "array",
                "items": [
                    "type": "object",
                    "additionalProperties": false,
                    "required": ["id", "parent", "type", "label", "summary", "drift", "evidence", "card_id", "branched_from", "first_line"],
                    "properties": [
                        "id": ["type": "string"],
                        "parent": ["type": "string"],
                        "type": ["type": "string", "enum": NodeType.allCases.map(\.rawValue)] as [String: Any],
                        "label": ["type": "string"],
                        "summary": ["type": "string"],
                        "drift": ["type": "string", "enum": Drift.allCases.map(\.rawValue)] as [String: Any],
                        "evidence": ["type": "string", "enum": EvidenceStatus.allCases.map(\.rawValue)] as [String: Any],
                        "card_id": ["type": "string"],
                        "branched_from": ["type": "string"],
                        "first_line": ["type": "integer"],
                    ] as [String: Any],
                ] as [String: Any],
            ] as [String: Any],
        ] as [String: Any],
    ]

    // MARK: Per-call task text (goes after the cached transcript)

    static func restraint(_ p: Proactivity) -> String {
        switch p {
        case .off, .quiet:
            return "Be very selective: only show a card if a claim is likely wrong, someone explicitly flagged uncertainty, or a number is clearly needed. Most checks should return no card."
        case .balanced:
            return "Be selective: show a card when it would clearly improve the accuracy or depth of the discussion. Many checks should return no card."
        case .eager:
            return "Be helpful: show a card whenever there is a checkable claim, a vague number, an unfamiliar term, or relevant research. Still skip trivia."
        }
    }

    static func cardsAlreadyShown(_ cards: [Card]) -> String {
        if cards.isEmpty { return "(none yet)" }
        return cards.suffix(40).map {
            "- [\($0.kind.rawValue)\($0.origin == .direct ? ", asked" : "")] \($0.headline) (about: \($0.about))"
        }.joined(separator: "\n")
    }

    static func unverifiedClaims(_ map: ArgumentMap) -> String {
        let items = map.nodes.filter { $0.evidence == .unverified }
        if items.isEmpty { return "(none)" }
        return items.map { "- \($0.id): \($0.label) - \($0.summary)" }.joined(separator: "\n")
    }

    static func proactiveTask(provider: Provider, proactivity: Proactivity, newLines: String, cards: [Card], map: ArgumentMap, hedge: String?) -> String {
        var s = """
        <cards_already_shown>
        \(cardsAlreadyShown(cards))
        </cards_already_shown>

        <unverified_claims_in_argument_map>
        \(unverifiedClaims(map))
        </unverified_claims_in_argument_map>

        <new_since_last_check>
        \(newLines)
        </new_since_last_check>

        """
        if let hedge { s += "\nSomeone just signalled uncertainty: \"\(hedge)\". Check that first.\n" }
        s += "\nDecide whether ONE card about the new part of the conversation (or an unverified claim from the map) would help the participants right now. \(restraint(proactivity)) If you decide to show a card, research it with \(provider.searchToolName) first. Show at most 1 card. \(provider.deliverInstruction) (with an empty list if nothing clears the bar)."
        return s
    }

    static func directTask(provider: Provider, question: String, cards: [Card], map: ArgumentMap) -> String {
        let nodes = map.nodes.filter { $0.type != .root }.prefix(80).map { "- \($0.id) (\($0.type.rawValue)): \($0.label)" }.joined(separator: "\n")
        return """
        <cards_already_shown>
        \(cardsAlreadyShown(cards))
        </cards_already_shown>

        <argument_map_nodes>
        \(nodes.isEmpty ? "(empty)" : nodes)
        </argument_map_nodes>

        A participant asked you directly: "\(question)"

        Answer it with exactly ONE card. Use kind "answer" unless another kind fits clearly better. If the question refers to something just said ("that", "what she said"), resolve it from the latest transcript lines. Research with \(provider.searchToolName) unless it is a pure definition or arithmetic. Then \(provider.deliverInstruction.prefix(1).lowercased() + provider.deliverInstruction.dropFirst()).
        """
    }

    static func mapTask(previous: ArgumentMap, cards: [Card], lastLine: Int) -> String {
        let cardList = cards.filter { $0.verdict != .na || $0.kind == .research }.suffix(40).map {
            "- \($0.id): [\($0.kind.rawValue), verdict \($0.verdict.rawValue), confidence \($0.confidence.rawValue)] \($0.headline) (about: \($0.about))"
        }.joined(separator: "\n")
        return """
        <previous_map>
        \(previous.nodes.isEmpty ? "(empty: this is the first map)" : previous.modelJSON)
        </previous_map>

        <research_cards>
        \(cardList.isEmpty ? "(none)" : cardList)
        </research_cards>

        The transcript above runs to line L\(lastLine). Update the argument map to cover everything up to that line, following the rules. Return the complete map.
        """
    }
}
