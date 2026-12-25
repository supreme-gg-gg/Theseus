import Foundation
import XCTest
@testable import Theseus

/// The map in two calls: which lines a read gets, and what a read or a tidy may change.
@MainActor
final class MapReadTests: SessionTestCase {
    private var route = ""
    private var points = 0
    private let rent = #"{"route": "continue", "route_topic_id": "t-rent", "from_line": 0, "current_node_id": ""}"#

    private func mapped() -> Session {
        route = #"{"route": "new", "new_topic_id": "t-rent", "new_topic_label": "Rent control", "from_line": 1, "current_node_id": ""}"#
        claude.reply[.whereNow] = { [self] _ in StandInClaude.json(route) }
        claude.reply[.points] = { [self] _ in
            points += 1
            return StandInClaude.json(#"{"ops": [{"op": "add", "id": "c-\#(points)", "parent": "", "type": "claim", "label": "Distinct position number \#(points) zz\#(points)", "first_line": \#(points)}], "topic_summary": "What was said so far.", "central_question": "Should cities cap the rent?"}"#)
        }
        claude.reply[.merge] = { _ in StandInClaude.json(#"{"topic_summary": "", "ops": []}"#) }
        claude.reply[.tidy] = { _ in StandInClaude.json(#"{"central_question": "", "ops": []}"#) }
        let s = session(.off, config: EngineConfig(profile: .mac, splitMap: true))
        s.disableMap = false
        return s
    }

    /// What each call of a kind was sent.
    private func sent(_ kind: StandInClaude.Call) -> [String] {
        claude.calls.indices.filter { claude.calls[$0] == kind }.map { i in
            let content = (claude.bodies[i]["messages"] as? [[String: Any]])?.first?["content"] as? [[String: Any]]
            return (content ?? []).compactMap { $0["text"] as? String }.joined(separator: "\n")
        }
    }
    /// The new lines of a read, by their first word.
    private func new(_ task: String) -> [String] {
        guard let a = task.range(of: "<what_was_said_on_this_topic>"), let b = task.range(of: "</what_was_said_on_this_topic>") else { return [] }
        return task[a.upperBound..<b.lowerBound].split(separator: "\n").filter { !$0.hasSuffix("(context)") }
            .compactMap { $0.split(separator: " ").dropFirst(2).first.map(String.init) }
    }
    private func node(_ id: String, _ parent: String, _ type: NodeType, _ label: String, line: Int = 1, card: String = "") -> MapNode {
        MapNode(id: id, parent: parent, type: type, label: label, summary: "", drift: .onTrack,
                evidence: card.isEmpty ? .none : .supported, cardId: card, branchedFrom: "", firstLine: line)
    }
    private var rentMap: ArgumentMap {
        var m = ArgumentMap()
        m.nodes = [node("root", "", .root, "Should cities cap rents?"), node("t-rent", "root", .thread, "Rent control"),
                   node("c-cap", "t-rent", .claim, "Caps protect tenants", line: 2),
                   node("t-tax", "root", .thread, "Property tax"), node("c-tax", "t-tax", .claim, "Tax land not buildings")]
        m.centralQuestion = "Should cities cap rents?"
        m.activeTopic = "t-rent"
        return m
    }

    func testLinesSaidBeforeTheFirstTopicGoToIt() async throws {
        let s = mapped()
        route = #"{"route": "continue", "route_topic_id": "", "from_line": 0, "current_node_id": ""}"#
        await talk(s, "Alpha")
        XCTAssertNil(s.map.activeTopic)
        route = #"{"route": "new", "new_topic_id": "t-rent", "new_topic_label": "Rent control", "from_line": 2, "current_node_id": ""}"#
        await talk(s, "Beta")
        route = rent
        await talk(s, "Gamma")
        XCTAssertEqual(sent(.points).first.map(new), ["Alpha", "Beta"])
    }

    func testARemarkLeftFromAnEarlierVisitDoesntHurryTheNextRead() async throws {
        let s = mapped()
        await talk(s, "One"); route = rent
        await talk(s, "Two")
        XCTAssertEqual(claude.count(.points), 1)
        clock.set(clock.now().addingTimeInterval(5))
        s.addUtterance("Short remark here.", source: .replay)   // too little for a read of its own
        route = #"{"route": "new", "new_topic_id": "t-tax", "new_topic_label": "Property tax", "from_line": 4, "current_node_id": ""}"#
        await talk(s, "Tax")
        route = #"{"route": "continue", "route_topic_id": "t-tax", "from_line": 0, "current_node_id": ""}"#
        await talk(s, "More")
        let before = claude.count(.points)
        route = #"{"route": "switch", "route_topic_id": "t-rent", "from_line": 6, "current_node_id": ""}"#
        await talk(s, after: 400, "Again")
        XCTAssertEqual(claude.count(.points), before, "the first line back was said this instant")
        route = rent
        await talk(s, "Still")
        XCTAssertEqual(sent(.points).last.map(new), ["Short", "Again", "Still"])
    }

    func testAPointSaidAgainDoesntUseUpTheLimit() throws {
        let dto = try JSONDecoder().decode(MapEditDTO.self, from: Data(#"""
        {"central_question": "", "topic_summary": "", "ops": [
         {"op": "add", "id": "c-protect", "parent": "", "type": "claim", "label": "Caps protect tenants", "summary": "Said again, more strongly."},
         {"op": "add", "id": "c-build", "parent": "", "type": "claim", "label": "Builders leave the city"},
         {"op": "add", "id": "c-repair", "parent": "", "type": "claim", "label": "Repairs stop first"}]}
        """#.utf8))
        var dropped: [MapDrop] = []
        let out = rentMap.applyingPoints(dto, topic: "t-rent", upTo: 9, maxNew: 1) { dropped.append($0) }
        XCTAssertEqual(out.children(of: "t-rent").map(\.label), ["Caps protect tenants", "Builders leave the city"])
        XCTAssertEqual(out.node("c-cap")?.summary, "Said again, more strongly.")
        XCTAssertEqual(dropped, [.overLimit])
    }

    func testAReadCantTurnItsTopicIntoAPoint() throws {
        let dto = try JSONDecoder().decode(MapEditDTO.self, from: Data(#"""
        {"route": "continue", "route_topic_id": "t-rent", "central_question": "", "topic_summary": "", "current_node_id": "", "ops": [
         {"op": "update", "id": "t-rent", "parent": "t-tax", "type": "claim", "label": "", "summary": "Now a claim."}]}
        """#.utf8))
        for out in [rentMap.applyingStep(dto, upTo: 9), rentMap.applyingPoints(dto, topic: "t-rent", upTo: 9, maxNew: 1)] {
            XCTAssertEqual(out.node("t-rent")?.type, .thread)
            XCTAssertEqual(out.topics.map(\.id), ["t-rent", "t-tax"])
        }
    }

    func testATidyDoesntCorrectAPointWithACardOrOneItCantCheck() throws {
        var m = rentMap
        m.nodes.append(node("c-supply", "t-rent", .claim, "Caps cut new supply", line: 6, card: "card-1"))
        m.nodes.append(node("c-old", "t-rent", .claim, "Vouchers work better", line: 3))
        m.nodes.append(node("c-new", "t-rent", .claim, "Ana backs the cap", line: 8))
        let dto = try JSONDecoder().decode(MapMergeDTO.self, from: Data(#"""
        {"topic_summary": "", "ops": [
         {"op": "correct", "id": "c-supply", "target": "", "label": "Caps do not cut supply", "summary": "Ben says supply held up.", "status": ""},
         {"op": "correct", "id": "c-old", "target": "", "label": "Vouchers work worse", "summary": "", "status": ""},
         {"op": "correct", "id": "c-new", "target": "", "label": "Ben backs the cap", "summary": "", "status": ""}]}
        """#.utf8))
        let out = m.applyingMerge(dto, topic: "t-rent", atLine: 9, saidFrom: 5)
        XCTAssertEqual(out.node("c-supply")?.label, "Caps cut new supply", "the card's verdict is on the point as it stood")
        XCTAssertEqual(out.node("c-old")?.label, "Vouchers work better", "said before the lines the tidy saw")
        XCTAssertEqual(out.node("c-new")?.label, "Ben backs the cap")
        XCTAssertEqual(m.applyingMerge(dto, topic: "t-rent", atLine: 9).node("c-old")?.label, "Vouchers work worse", "it saw every line")
    }

    func testATopicSplitOffLeavesUnreadLinesWithTheTopicTheyWereSaidOn() async throws {
        let s = mapped()
        for w in ["One", "Two", "Three", "Four", "Five", "Six", "Seven", "Eight", "Nine", "Ten", "Eleven", "Twelve"] { await talk(s, w); route = rent }
        XCTAssertEqual(s.map.children(of: "t-rent").count, 6)
        claude.reply[.merge] = { _ in StandInClaude.json(#"{"topic_summary": "", "ops": [{"op": "split", "id": "t-new", "target": "c-5,c-6", "label": "A second subject", "summary": "", "status": ""}]}"#) }
        await talk(s, after: 130, "Thirteen")
        XCTAssertEqual(s.map.topics.map(\.id), ["t-rent", "t-new"])
        claude.reply[.merge] = { _ in StandInClaude.json(#"{"topic_summary": "", "ops": []}"#) }
        await talk(s, "Fourteen")
        XCTAssertFalse(sent(.points).contains { $0.contains("(id t-new)") }, "nothing unread was said on the new topic")
        let last = try XCTUnwrap(sent(.points).last)
        XCTAssertTrue(last.contains("(id t-rent)"))
        XCTAssertEqual(new(last), ["Thirteen", "Fourteen"])
    }

    func testACardAtEndAddsNoPoint() async throws {
        let s = mapped()
        await talk(s, "One"); route = rent
        await talk(s, "Two")
        XCTAssertEqual(claude.count(.points), 1)
        // A card on another subject is no reason to read the topic again.
        claude.reply[.ask] = { _ in StandInClaude.card("Rents rose 40%") }
        s.ask("How much did rents rise?")
        await settle(s)
        var card = StandInClaude.card("Rents rose 12%")
        card["content"] = (card["content"] as? [[String: Any]])?.map { block in
            guard var input = block["input"] as? [String: Any], var cards = input["cards"] as? [[String: Any]] else { return block }
            cards[0]["map_node_id"] = "c-1"
            input["cards"] = cards
            return block.merging(["input": input]) { $1 }
        }
        claude.reply[.ask] = { _ in card }
        s.ask("And last year?")
        await settle(s)
        XCTAssertEqual(s.cards.map(\.mapNodeId), [nil, "c-1"])
        await s.finish()
        XCTAssertEqual(claude.count(.points), 2, "the read sees the card")
        let last = try XCTUnwrap(sent(.points).last)
        XCTAssertEqual(new(last), [])
        XCTAssertTrue(last.contains("Nothing new was said since your last read: add no node."))
        XCTAssertEqual(s.map.children(of: "t-rent").count, 1)
        // And only once.
        let again = try XCTUnwrap(Session.open(dir: dir, clock: clock, config: EngineConfig(profile: .mac, splitMap: true), tickInterval: nil))
        await again.finish()
        XCTAssertEqual(claude.count(.points), 2)
    }

    func testATopicWhoseLastReadWasRefusedIsStillTidied() async throws {
        let s = mapped()
        for w in ["One", "Two", "Three", "Four", "Five"] { await talk(s, w); route = rent }
        XCTAssertEqual(s.map.children(of: "t-rent").count, 2)
        claude.reply[.points] = { _ in ["model": "claude-haiku-5-5", "stop_reason": "refusal", "content": [[String: Any]](), "usage": ["input_tokens": 10, "output_tokens": 0]] }
        route = #"{"route": "new", "new_topic_id": "t-tax", "new_topic_label": "Property tax", "from_line": 6, "current_node_id": ""}"#
        let n = claude.calls.count
        await talk(s, "Tax")
        XCTAssertEqual(Array(claude.calls[n...]), [.whereNow, .points, .merge])
        XCTAssertEqual(s.mapState, .error)
        // What was declined is kept with the map, and still is after the session is opened again.
        await s.finish()
        let saved = try XCTUnwrap(Files.readJSON(dir.appendingPathComponent("map.json"), as: ArgumentMap.self)?.unread)
        XCTAssertTrue(saved.contains(6), "\(saved)")
        XCTAssertFalse(saved.contains(1), "\(saved)")
    }
}
