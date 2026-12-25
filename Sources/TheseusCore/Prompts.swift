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

    /// {"cards": [...]}: the show_cards tool input. "required" also sets the order Opus fills the fields in
    /// (RequestJSON): sources stay last, after the text they back.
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
                    "required": ["kind", "about", "headline", "detail", "verdict", "confidence", "map_node_id", "checks_node", "sources"],
                    "properties": [
                        "kind": ["type": "string", "enum": CardKind.allCases.map(\.rawValue)] as [String: Any],
                        "about": ["type": "string"],
                        "headline": ["type": "string"],
                        "detail": ["type": "string"],
                        "verdict": ["type": "string", "enum": Verdict.allCases.map(\.rawValue)] as [String: Any],
                        "confidence": ["type": "string", "enum": Confidence.allCases.map(\.rawValue)] as [String: Any],
                        "map_node_id": ["type": "string"],
                        "checks_node": ["type": "boolean"],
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

    static let evidenceSchema: [String: Any] = [
        "type": "object",
        "additionalProperties": false,
        "required": ["passages"],
        "properties": [
            "passages": [
                "type": "array",
                "items": [
                    "type": "object",
                    "additionalProperties": false,
                    "required": ["url", "title", "date", "passage"],
                    "properties": ["url": ["type": "string"], "title": ["type": "string"],
                                   "date": ["type": "string"], "passage": ["type": "string"]] as [String: Any],
                ] as [String: Any],
            ] as [String: Any],
        ] as [String: Any],
    ]

    /// `earlier`: also ask whether someone referred to an earlier session of the project.
    static func triageSchema(listing: Bool, earlier: Bool = false) -> [String: Any] {
        var s = listing ? listingTriageSchema : plainTriageSchema
        guard earlier else { return s }
        var props = s["properties"] as? [String: Any] ?? [:]
        props["earlier"] = ["type": "string"]
        s["properties"] = props
        s["required"] = (s["required"] as? [String] ?? []) + ["earlier"]
        return s
    }

    private static let plainTriageSchema: [String: Any] = [
        "type": "object",
        "additionalProperties": false,
        "required": ["check", "claim", "map_node_id"],
        "properties": [
            "check": ["type": "boolean"],
            "claim": ["type": "string"],
            "map_node_id": ["type": "string"],
        ] as [String: Any],
    ]

    private static let listingTriageSchema: [String: Any] = [
        "type": "object",
        "additionalProperties": false,
        "required": ["check", "claim", "priority", "map_node_id", "label"],
        "properties": [
            "check": ["type": "boolean"],
            "claim": ["type": "string"],
            "priority": ["type": "string", "enum": ["high", "normal"]] as [String: Any],
            "map_node_id": ["type": "string"],
            "label": ["type": "string"],
        ] as [String: Any],
    ]

    /// Node types the map model may use. ("evidence" nodes are gone: evidence is a badge on the claim.)
    static let mapNodeTypes = ["thread", "claim", "pro", "con", "question", "gap"]

    /// The live map step's schema, with `reasoning_flag` when reasoning notes are on.
    static func mapEditSchema(reasoning: Bool) -> [String: Any] { reasoning ? withReasoningFlag(mapEditSchema) : mapEditSchema }
    static func mapWhereSchema(reasoning: Bool) -> [String: Any] { reasoning ? withReasoningFlag(mapWhereSchema) : mapWhereSchema }

    private static func withReasoningFlag(_ schema: [String: Any]) -> [String: Any] {
        var s = schema
        var props = s["properties"] as? [String: Any] ?? [:]
        props["reasoning_flag"] = reasoningFlagSchema
        s["properties"] = props
        s["required"] = (s["required"] as? [String] ?? []) + ["reasoning_flag"]
        return s
    }

    private static let mapEditSchema: [String: Any] = [
        "type": "object",
        "additionalProperties": false,
        "required": ["route", "route_topic_id", "new_topic_id", "new_topic_label", "central_question", "current_node_id", "topic_summary", "ops"],
        "properties": [
            "route": ["type": "string", "enum": ["continue", "switch", "new", "tangent"]] as [String: Any],
            "route_topic_id": ["type": "string"],
            "new_topic_id": ["type": "string"],
            "new_topic_label": ["type": "string"],
            "central_question": ["type": "string"],
            "current_node_id": ["type": "string"],
            "topic_summary": ["type": "string"],
            "ops": mapOpsSchema,
        ] as [String: Any],
    ]

    /// The two halves of a split step.
    private static let mapWhereSchema: [String: Any] = [
        "type": "object",
        "additionalProperties": false,
        "required": ["route", "route_topic_id", "new_topic_id", "new_topic_label", "from_line", "current_node_id"],
        "properties": [
            "route": ["type": "string", "enum": ["continue", "switch", "new", "tangent"]] as [String: Any],
            "route_topic_id": ["type": "string"],
            "new_topic_id": ["type": "string"],
            "new_topic_label": ["type": "string"],
            "from_line": ["type": "integer"],
            "current_node_id": ["type": "string"],
        ] as [String: Any],
    ]

    static let mapPointsSchema: [String: Any] = [
        "type": "object",
        "additionalProperties": false,
        "required": ["ops", "topic_summary", "central_question"],
        "properties": [
            "ops": mapOpsSchema,
            "topic_summary": ["type": "string"],
            "central_question": ["type": "string"],
        ] as [String: Any],
    ]

    private static let mapOpsSchema: [String: Any] = [
        "type": "array",
        "items": [
            "type": "object",
            "additionalProperties": false,
            "required": ["op", "id", "parent", "type", "label", "summary", "drift", "evidence", "first_line", "status"],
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
                "status": ["type": "string", "enum": ["agreed", "contested", "open", ""]] as [String: Any],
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
                        "op": ["type": "string", "enum": ["group", "move", "covered", "relabel"]] as [String: Any],
                        "id": ["type": "string"],
                        "parent": ["type": "string"],
                        "label": ["type": "string"],
                        "members": ["type": "array", "items": ["type": "string"]] as [String: Any],
                    ] as [String: Any],
                ] as [String: Any],
            ] as [String: Any],
        ] as [String: Any],
    ]

    static let mapMergeSchema: [String: Any] = [
        "type": "object",
        "additionalProperties": false,
        "required": ["topic_summary", "ops"],
        "properties": [
            "topic_summary": ["type": "string"],
            "ops": [
                "type": "array",
                "items": [
                    "type": "object",
                    "additionalProperties": false,
                    "required": ["op", "id", "target", "label", "summary", "status", "side"],
                    "properties": [
                        "op": ["type": "string", "enum": ["merge", "move", "side", "relabel", "correct", "status", "gap", "split"]] as [String: Any],
                        "id": ["type": "string"],
                        "target": ["type": "string"],
                        "label": ["type": "string"],
                        "summary": ["type": "string"],
                        "status": ["type": "string", "enum": ["agreed", "contested", "open", ""]] as [String: Any],
                        "side": ["type": "string", "enum": ["for", "against", ""]] as [String: Any],
                    ] as [String: Any],
                ] as [String: Any],
            ] as [String: Any],
        ] as [String: Any],
    ]

    /// The cards as the map steps see them. Every card counts, also plain data and answers (verdict "n/a"):
    /// without them the map calls a question unanswered after its answer was on screen.
    static func cardsForMap(_ cards: [Card]) -> String {
        if cards.isEmpty { return "(none)" }
        return cards.map { c in
            let line = c.line.map { "L\($0): " } ?? ""
            if c.origin == .direct, let q = c.question { return "- \(line)asked \"\(q.prefix(200))\" -> \(c.headline)" }
            return "- \(line)\(c.headline) (about: \(c.about)\(c.verdict == .na ? "" : "; verdict \(c.verdict.rawValue)"))"
        }.joined(separator: "\n")
    }

    static func mapMergeTask(map: ArgumentMap, topic: String, lines: String, cards: [Card] = []) -> String {
        """
        <other_topics>
        \(map.topicOutline)
        </other_topics>

        <topic_to_tidy>
        \(map.subtreeOutline(topic))
        </topic_to_tidy>

        <what_was_said_on_this_topic>
        \(lines)
        </what_was_said_on_this_topic>

        <research_cards_on_this_topic>
        \(cardsForMap(cards))
        </research_cards_on_this_topic>

        Tidy the topic "\(map.node(topic)?.label ?? topic)" (id \(topic)). It shows \(map.subtree(topic).count - 1) nodes. Return the ops and its summary.
        """
    }

    static func mapTidyTask(map: ArgumentMap) -> String {
        """
        <topics>
        \(map.topicOutline)
        </topics>
        Central question: \(map.centralQuestion)

        This is the topic outline only (positions and arguments inside each topic are not shown). Tidy the topic level. Return the few ops that make it a clean overview; an empty list if it already is one.
        """
    }

    // MARK: Per-call task text (goes after the cached transcript)

    static func cardsAlreadyShown(_ cards: [Card]) -> String {
        if cards.isEmpty { return "(none yet)" }
        return cards.suffix(40).map {
            "- [\($0.kind.rawValue)\($0.origin == .direct ? ", asked" : "")] \($0.headline) (about: \($0.about))"
        }.joined(separator: "\n")
    }

    static func triageTask(newLines: String, cards: [Card], checkedNoCard: [String] = [], listed: [String] = [],
                           map: ArgumentMap, hedge: String?) -> String {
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
        if !checkedNoCard.isEmpty {
            s += """

            <already_looked_up_without_a_clear_result>
            \(checkedNoCard.map { "- \($0)" }.joined(separator: "\n"))
            </already_looked_up_without_a_clear_result>
            Don't pick one of these again, also not reworded, unless the new lines add something that could settle it, such as a number, a name, a date or a source.

            """
        }
        if !listed.isEmpty {
            s += """

            <already_noted_for_later>
            \(listed.map { "- \($0)" }.joined(separator: "\n"))
            </already_noted_for_later>
            Don't pick one of these again, also not reworded.

            """
        }
        if let hedge { s += "\nSomeone just signalled uncertainty: \"\(hedge)\". Consider that first.\n" }
        s += "\nIs there one thing in the new lines worth researching right now? Pick the single most useful one, or say no."
        return s
    }

    static func evidenceTask(claim: String) -> String {
        "Claim, from a live conversation (speech recognition may have misheard words): \(claim)"
    }

    /// `evidence`: what the cheap model found; empty when the card model does the searching itself.
    static func proactiveTask(claim: String, fromLine: Int? = nil, cards: [Card], map: ArgumentMap, evidence: [Evidence.Passage] = []) -> String {
        let research = evidence.isEmpty
            ? "Research it with web_search. If the results clearly settle it, call show_cards with ONE card. If they don't, or the card would repeat one already shown, call show_cards with an empty list."
            : """
        A search was already run for you. These passages were copied from its results, and count as your web_search results in this turn:
        <search_results>
        \(evidence.map { "[\($0.title)](\($0.url)) \($0.date)\n\($0.passage)" }.joined(separator: "\n\n"))
        </search_results>

        They are excerpts, so the page around them is missing. Put a date, figure, name or quote on the card only if a passage itself ties it to that event; never work out a year from the claim or from a neighbouring passage. Leave out what isn't tied down.

        If they clearly settle it, call show_cards with ONE card, without searching again. If the card would repeat one already shown, or the claim isn't worth a card, call show_cards with an empty list. Use web_search yourself only when a good card is within reach but these passages fall short: they conflict, a figure looks wrong or out of date, or they only report on a study, poll or official statistic that you should cite directly. If it still isn't clearly settled, call show_cards with an empty list.
        """
        return """
        <argument_map>
        \(map.compactOutline)
        </argument_map>

        <cards_already_shown>
        \(cardsAlreadyShown(cards))
        </cards_already_shown>

        A colleague flagged this from \(fromLine.map { "around line L\($0)" } ?? "the latest part") of the conversation as worth checking:
        "\(claim)"

        \(research)
        """
    }

    /// `earlier`: what earlier sessions of the project have on it (`earlierForQuestion`).
    static func directTask(question: String, cards: [Card], map: ArgumentMap, earlier: String = "") -> String {
        """
        <cards_already_shown>
        \(cardsAlreadyShown(cards))
        </cards_already_shown>

        <argument_map>
        \(map.compactOutline)
        </argument_map>
        \(earlier.isEmpty ? "" : "\n\(earlier)\n")
        A participant asked you directly: "\(question)"

        Answer it with exactly ONE card. Use kind "answer" unless another kind fits clearly better. If the question refers to something just said ("that", "what she said"), resolve it from the latest transcript lines.

        They are waiting, and a search makes them wait several times longer, so first decide whether you need one:
        - Answer at once, without web_search, when you are certain of the whole answer: settled general knowledge (textbook science, how something works, what a word means, well-known history or geography), arithmetic, or what was said in this discussion. The rules about web_search results don't apply to such a card. Put only what you are certain of on it, and leave out any figure that the question doesn't ask for: a half-remembered number is how such a card goes wrong. Use confidence "high", verdict "n/a" and no sources.
        - Search first when the answer may have changed or is recent (news, prices, records, who holds a post, the latest figures), when it rests on a particular study, statistic, date or quote you would have to look up, when experts disagree, or when they ask you to check what someone said. Search too whenever you have any doubt: a wrong answer is worse than a slow one.

        Then call show_cards.
        """
    }

    static func mapWhereTask(previous: ArgumentMap, lastLine: Int) -> String {
        """
        \(mapSoFar(previous))

        The transcript above is the latest part of the discussion, up to line L\(lastLine). Lines marked (context) were handled last time. Say where the new lines belong and which node they are on.
        """
    }

    /// `lines`: what was said on the topic, those handled before marked (context).
    static func mapPointsTask(map: ArgumentMap, topic: String, lines: String, cards: [Card], newWords: Int, maxNew: Int, ask: String? = nil) -> String {
        let seconds = max(10, Int((Double(newWords) / 25).rounded()) * 10)   // people say about 150 words a minute
        let talk = seconds < 90 ? "\(seconds) seconds" : "\((seconds + 30) / 60) minutes"
        let expected = newWords < 60 ? "none or one" : newWords < 225 ? "about one" : "about \(Int((Double(newWords) / 150).rounded()))"
        let amount = ask ?? (maxNew == 0
            ? "Nothing new was said since your last read: add no node. Only change a node that a research card you haven't seen bears on."
            : "The new lines are about \(talk) of talk. At one new node per minute that makes \(expected) here, and never more than \(maxNew).")
        return """
        Central question: \(map.centralQuestion.isEmpty || map.centralQuestion == "Discussion" ? "(not set yet)" : map.centralQuestion)

        <all_topics>
        \(map.topicOutline)
        </all_topics>

        <topic>
        \(map.subtreeOutline(topic))
        </topic>

        <what_was_said_on_this_topic>
        \(lines)
        </what_was_said_on_this_topic>

        <research_cards_on_this_topic>
        \(cardsForMap(cards))
        </research_cards_on_this_topic>

        \(amount) Return the edits for the topic "\(map.node(topic)?.label ?? topic)" (id \(topic)) and its topic_summary.
        """
    }

    private static func mapSoFar(_ map: ArgumentMap) -> String {
        let active = map.activeTopic.flatMap { map.node($0) != nil ? $0 : nil }
        return """
        Central question: \(map.centralQuestion.isEmpty ? "(not set yet)" : map.centralQuestion)

        <topics>
        \(map.topicOutline)
        </topics>

        <active_topic>
        \(active.map { map.subtreeOutline($0) } ?? "(none yet)")
        </active_topic>
        """
    }

    static func mapTask(previous: ArgumentMap, cards: [Card], lastLine: Int) -> String {
        """
        \(mapSoFar(previous))

        <recent_research_cards>
        \(cardsForMap(cards.suffix(8)))
        </recent_research_cards>

        The transcript above is the latest part of the discussion, up to line L\(lastLine). Lines marked (context) were handled last time. First route the new lines, then return the edits for the topic they belong to and its topic_summary.
        """
    }
}
