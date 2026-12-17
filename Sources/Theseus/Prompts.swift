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

    /// {"cards": [...]}: the show_cards tool input.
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

    static let triageSchema: [String: Any] = [
        "type": "object",
        "additionalProperties": false,
        "required": ["check", "claim", "map_node_id"],
        "properties": [
            "check": ["type": "boolean"],
            "claim": ["type": "string"],
            "map_node_id": ["type": "string"],
        ] as [String: Any],
    ]

    /// Node types the map model may use. ("evidence" nodes are gone: evidence is a badge on the claim.)
    static let mapNodeTypes = ["thread", "claim", "pro", "con", "question", "gap"]

    static let mapEditSchema: [String: Any] = [
        "type": "object",
        "additionalProperties": false,
        "required": ["central_question", "current_node_id", "ops"],
        "properties": [
            "central_question": ["type": "string"],
            "current_node_id": ["type": "string"],
            "ops": [
                "type": "array",
                "items": [
                    "type": "object",
                    "additionalProperties": false,
                    "required": ["op", "id", "parent", "type", "label", "summary", "drift", "evidence", "first_line"],
                    "properties": [
                        "op": ["type": "string", "enum": ["add", "update"]] as [String: Any],
                        "id": ["type": "string"],
                        "parent": ["type": "string"],
                        "type": ["type": "string", "enum": mapNodeTypes + [""]] as [String: Any],
                        "label": ["type": "string"],
                        "summary": ["type": "string"],
                        "drift": ["type": "string", "enum": Drift.allCases.map(\.rawValue) + [""]] as [String: Any],
                        "evidence": ["type": "string", "enum": ["none", "unverified", ""]] as [String: Any],
                        "first_line": ["type": "integer"],
                    ] as [String: Any],
                ] as [String: Any],
            ] as [String: Any],
        ] as [String: Any],
    ]

    static let mapTidySchema: [String: Any] = [
        "type": "object",
        "additionalProperties": false,
        "required": ["central_question", "ops"],
        "properties": [
            "central_question": ["type": "string"],
            "ops": [
                "type": "array",
                "items": [
                    "type": "object",
                    "additionalProperties": false,
                    "required": ["op", "id", "parent", "label", "members"],
                    "properties": [
                        "op": ["type": "string", "enum": ["group", "move", "relabel"]] as [String: Any],
                        "id": ["type": "string"],
                        "parent": ["type": "string"],
                        "label": ["type": "string"],
                        "members": ["type": "array", "items": ["type": "string"]] as [String: Any],
                    ] as [String: Any],
                ] as [String: Any],
            ] as [String: Any],
        ] as [String: Any],
    ]

    static func mapTidyTask(map: ArgumentMap) -> String {
        """
        <current_map>
        \(map.promptOutline)
        </current_map>

        Tidy this map. Return the few ops that make it a clean overview; an empty list if it already is one.
        """
    }

    // MARK: Per-call task text (goes after the cached transcript)

    static func cardsAlreadyShown(_ cards: [Card]) -> String {
        if cards.isEmpty { return "(none yet)" }
        return cards.suffix(40).map {
            "- [\($0.kind.rawValue)\($0.origin == .direct ? ", asked" : "")] \($0.headline) (about: \($0.about))"
        }.joined(separator: "\n")
    }

    static func triageTask(newLines: String, cards: [Card], map: ArgumentMap, hedge: String?) -> String {
        var s = """
        <cards_already_shown>
        \(cardsAlreadyShown(cards))
        </cards_already_shown>

        <argument_map>
        \(map.compactOutline)
        </argument_map>

        <new_since_last_check>
        \(newLines)
        </new_since_last_check>

        """
        if let hedge { s += "\nSomeone just signalled uncertainty: \"\(hedge)\". Consider that first.\n" }
        s += "\nIs there one thing in the new lines worth researching right now? Pick the single most useful one, or say no."
        return s
    }

    static func proactiveTask(claim: String, cards: [Card], map: ArgumentMap) -> String {
        """
        <argument_map>
        \(map.compactOutline)
        </argument_map>

        <cards_already_shown>
        \(cardsAlreadyShown(cards))
        </cards_already_shown>

        A colleague flagged this from the latest part of the conversation as worth checking:
        "\(claim)"

        Research it with web_search. If the results clearly settle it, call show_cards with ONE card. If they don't, or the card would repeat one already shown, call show_cards with an empty list.
        """
    }

    static func directTask(question: String, cards: [Card], map: ArgumentMap) -> String {
        """
        <cards_already_shown>
        \(cardsAlreadyShown(cards))
        </cards_already_shown>

        <argument_map>
        \(map.compactOutline)
        </argument_map>

        A participant asked you directly: "\(question)"

        Answer it with exactly ONE card. Use kind "answer" unless another kind fits clearly better. If the question refers to something just said ("that", "what she said"), resolve it from the latest transcript lines. Research with web_search unless it is a pure definition or arithmetic. Then call show_cards.
        """
    }

    static func mapTask(previous: ArgumentMap, cards: [Card], lastLine: Int) -> String {
        let cardList = cards.filter { $0.verdict != .na || $0.kind == .research }.suffix(20).map {
            "- \($0.headline) (about: \($0.about); verdict \($0.verdict.rawValue))"
        }.joined(separator: "\n")
        return """
        <current_map>
        \(previous.compactOutline)
        </current_map>

        <research_cards>
        \(cardList.isEmpty ? "(none)" : cardList)
        </research_cards>

        The transcript above is the latest part of the discussion, up to line L\(lastLine); everything earlier is already in the map. Lines marked (context) were handled last time. Return the ops that bring the map up to date, following the rules. Only changes; an empty list if nothing important changed. Topics marked "(+N below)" are collapsed here: you can still attach new nodes to any id you see.
        """
    }
}
