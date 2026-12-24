import Foundation
import XCTest
@testable import Theseus

/// The live map step in two calls: a quick one for where the talk is, a slower one for what was argued.
@MainActor
final class MapStepTests: SessionTestCase {
    /// What the quick call answers.
    private var route = ""
    private var points = 0

    private func mapped(_ config: EngineConfig = EngineConfig(profile: .mac, splitMap: true)) -> Session {
        route = #"{"route": "new", "new_topic_id": "t-rent", "new_topic_label": "Rent control", "from_line": 1, "current_node_id": ""}"#
        claude.reply[.whereNow] = { [self] _ in StandInClaude.json(route) }
        claude.reply[.points] = { [self] _ in
            points += 1
            return StandInClaude.json(#"{"ops": [{"op": "add", "id": "c-\#(points)", "parent": "", "type": "claim", "label": "\#(Self.labels[points])"}], "topic_summary": "What was said so far.", "central_question": "Should cities cap the rent?"}"#)
        }
        claude.reply[.merge] = { _ in StandInClaude.json(#"{"topic_summary": "", "ops": []}"#) }
        claude.reply[.tidy] = { _ in StandInClaude.json(#"{"central_question": "", "ops": []}"#) }
        let s = session(.off, config: config)
        s.disableMap = false
        return s
    }
    private static let labels = ["", "Caps protect tenants", "Builders leave the city", "Repairs stop first", "Seniors gain the most", "Vouchers work better"]
    private let rent = #"{"route": "continue", "route_topic_id": "t-rent", "current_node_id": ""}"#

    /// The text of the last call of a kind.
    private func sent(_ kind: StandInClaude.Call) throws -> String {
        let i = try XCTUnwrap(claude.calls.lastIndex(of: kind))
        let content = (claude.bodies[i]["messages"] as? [[String: Any]])?.first?["content"] as? [[String: Any]]
        return (content ?? []).compactMap { $0["text"] as? String }.joined(separator: "\n")
    }

    func testTheTopicShowsAtOnceAndItsPointsAreReadTogether() async throws {
        let s = mapped()
        await talk(s, "Rents doubled")
        XCTAssertEqual(claude.calls, [.whereNow])
        XCTAssertEqual(s.map.activeTopic, "t-rent")
        route = rent
        await talk(s, after: 10, "Wages did not")
        XCTAssertEqual(claude.calls, [.whereNow], "the quick call runs every 20 seconds")
        await talk(s, after: 10, "Landlords disagree")
        XCTAssertEqual(claude.calls, [.whereNow, .whereNow, .points], "a topic without points gets its first at the next quick call")
        for said in ["Rents doubled", "Wages did not", "Landlords disagree"] { XCTAssertTrue(try sent(.points).contains(said)) }
        XCTAssertFalse(try sent(.points).contains(" (context)\n"))
        XCTAssertEqual(s.map.children(of: "t-rent").map(\.label), ["Caps protect tenants"])
        XCTAssertEqual(s.map.centralQuestion, "Should cities cap the rent?")

        await talk(s, after: 20, "Four")
        XCTAssertEqual(claude.count(.points), 1, "then once what it hasn't read is 15 seconds old")
        await talk(s, after: 20, "Five")
        XCTAssertEqual(claude.count(.points), 2)
        XCTAssertEqual(claude.count(.whereNow), 4)
        XCTAssertTrue(try sent(.points).contains("Four and so on"))
        XCTAssertTrue(try sent(.points).split(separator: "\n").contains { $0.contains("Rents doubled") && $0.hasSuffix(" (context)") })
        XCTAssertEqual(claude.count(.map), 0)
    }

    func testALeftTopicGetsItsLastLinesBeforeItIsTidied() async throws {
        let s = mapped()
        for w in ["One", "Two", "Three"] { await talk(s, w); route = rent }
        await talk(s, "Four")
        let had = s.map.children(of: "t-rent").count
        XCTAssertEqual(had, 2)
        // Two lines arrive together: the first still on rent, the second on tax.
        s.addUtterance("Last word on rent" + String(repeating: " and so on", count: 20), source: .replay)
        route = #"{"route": "new", "new_topic_id": "t-tax", "new_topic_label": "Property tax", "from_line": 6, "current_node_id": ""}"#
        await talk(s, "Now tax")
        XCTAssertEqual(s.map.activeTopic, "t-tax")
        XCTAssertEqual(s.map.node("t-tax")?.firstLine, 6)
        XCTAssertEqual(claude.calls.suffix(3), [.whereNow, .points, .merge])
        let index = try XCTUnwrap(claude.calls.lastIndex(of: .points))
        XCTAssertEqual(index, claude.calls.count - 2)
        let text = try sent(.points)
        XCTAssertTrue(text.contains("Last word on rent"))
        XCTAssertFalse(text.contains("Now tax"), "said on the new topic")
        XCTAssertEqual(s.map.children(of: "t-rent").count, had + 1)
        XCTAssertTrue(s.map.children(of: "t-tax").isEmpty)
    }

    /// The log says from which line the talk was on a topic, also when it comes back to one: an episode's chapter
    /// starts there.
    func testTheLogSaysWhereEachVisitBegan() async throws {
        let s = mapped()
        await talk(s, "One")
        route = #"{"route": "new", "new_topic_id": "t-tax", "new_topic_label": "Property tax", "from_line": 2, "current_node_id": ""}"#
        await talk(s, "Two")
        s.addUtterance("Last word on tax" + String(repeating: " and so on", count: 20), source: .replay)
        route = #"{"route": "switch", "route_topic_id": "t-rent", "from_line": 4, "current_node_id": ""}"#
        await talk(s, "Rent again")
        let visits = try XCTUnwrap(ChapterTopics(session: dir)).visits
        XCTAssertEqual(visits, [TopicVisit(topic: "t-rent", from: 1, to: 1), TopicVisit(topic: "t-tax", from: 2, to: 3), TopicVisit(topic: "t-rent", from: 4, to: 4)])
    }

    func testAFailedReadIsTriedAgainWithTheSameLines() async throws {
        let s = mapped()
        await talk(s, "One")
        route = rent
        let works = claude.reply[.points]
        claude.reply[.points] = { _ in throw StandInClaude.offline }
        await talk(s, "Two")
        XCTAssertEqual(claude.count(.points), 1)
        XCTAssertEqual(s.mapState, .error)
        claude.reply[.points] = works
        await talk(s, "Three")
        XCTAssertEqual(claude.count(.points), 2)
        XCTAssertTrue(try sent(.points).contains("One and so on"))
        XCTAssertEqual(s.map.children(of: "t-rent").count, 1)
    }

    func testPointsDontWaitForMoreTalk() async throws {
        let s = mapped()
        await talk(s, "One")
        clock.set(clock.now().addingTimeInterval(20))   // silence
        s.tick()
        await settle(s)
        XCTAssertEqual(claude.calls, [.whereNow, .points])
        clock.set(clock.now().addingTimeInterval(300))
        s.tick()
        await settle(s)
        XCTAssertEqual(claude.calls, [.whereNow, .points], "nothing left to read")
    }

    func testEndReadsWhatIsLeft() async throws {
        let s = mapped()
        s.addUtterance("Rents doubled.", source: .replay)
        await s.finish()
        XCTAssertEqual(claude.calls, [.whereNow, .points])
        XCTAssertEqual(Session.open(dir: dir, tickInterval: nil)?.map.children(of: "t-rent").count, 1)
    }

    func testEndReadsATopicWhoseLastReadFailed() async throws {
        let s = mapped()
        for w in ["One", "Two"] { await talk(s, w); route = rent }
        await talk(s, "Three")
        let works = claude.reply[.points]
        claude.reply[.points] = { _ in throw StandInClaude.offline }
        route = #"{"route": "new", "new_topic_id": "t-tax", "new_topic_label": "Property tax", "from_line": 4, "current_node_id": ""}"#
        await talk(s, "Now tax")
        XCTAssertEqual(s.map.children(of: "t-rent").count, 1)
        claude.reply[.points] = works
        await s.finish()
        XCTAssertEqual(s.map.children(of: "t-rent").count, 2)
        XCTAssertEqual(s.map.children(of: "t-tax").count, 1)
    }

    func testAShortChatTidiesItsLastTopicAtEnd() async throws {
        for profile in [EngineProfile.shortChat, .mac] {
            points = 0
            let before = claude.count(.merge)
            let s = mapped(EngineConfig(profile: profile, splitMap: true))
            for w in ["One", "Two", "Three", "Four", "Five"] { await talk(s, w); route = rent }
            XCTAssertEqual(claude.count(.merge), before)
            await s.finish()
            XCTAssertEqual(claude.count(.merge) - before, profile == .mac ? 0 : 1, "\(profile.name): the Mac tidies every ten minutes")
            try FileManager.default.removeItem(at: dir)
        }
    }

    func testAReadAddsAboutOnePointAMinute() async throws {
        XCTAssertEqual([0, 100, 101, 250, 900].map { Session.newPoints(for: $0, limit: 3) }, [1, 1, 2, 3, 3])
        XCTAssertEqual(Session.newPoints(for: 900, limit: 2), 2)
        claude.reply[.points] = nil
        let s = mapped()
        claude.reply[.points] = { _ in
            StandInClaude.json(#"{"ops": [{"op": "add", "id": "c-1", "parent": "", "type": "claim", "label": "Caps protect tenants"}, {"op": "add", "id": "c-2", "parent": "", "type": "claim", "label": "Builders leave the city"}], "topic_summary": "", "central_question": ""}"#)
        }
        await talk(s, "One")
        clock.set(clock.now().addingTimeInterval(20))
        s.tick()
        await settle(s)
        XCTAssertEqual(claude.count(.points), 1)
        let text = try sent(.points)
        XCTAssertTrue(text.contains("about 20 seconds of talk"), text)
        XCTAssertTrue(text.contains("never more than 1."))
        XCTAssertEqual(s.map.children(of: "t-rent").map(\.label), ["Caps protect tenants"], "the second is over the limit for so little talk")
    }

    func testTheOneCallKeepsItsPace() async {
        claude.reply[.map] = { _ in
            StandInClaude.json(#"{"route": "new", "new_topic_id": "t-rent", "new_topic_label": "Rent control", "topic_summary": "", "ops": []}"#)
        }
        let s = mapped(EngineConfig(profile: .mac, splitMap: false))
        await talk(s, "One")
        await talk(s, after: 20, "Two")
        XCTAssertEqual(claude.calls, [.map], "40 seconds apart on the Mac")
        await talk(s, after: 20, "Three")
        XCTAssertEqual(claude.calls, [.map, .map])
    }

    func testTheMacTakesTwoCallsAndThePhoneOne() async {
        XCTAssertTrue(EngineConfig(profile: .mac).twoCallMap)
        XCTAssertFalse(EngineConfig(profile: .shortChat).twoCallMap)
        XCTAssertFalse(EngineConfig(profile: .mac, splitMap: false).twoCallMap, "a setting wins")
        claude.reply[.map] = { _ in
            StandInClaude.json(#"{"route": "new", "new_topic_id": "t-rent", "new_topic_label": "Rent control", "topic_summary": "", "ops": []}"#)
        }
        let phone = mapped(EngineConfig(profile: .shortChat))
        for w in ["One", "Two", "Three", "Four", "Five"] { await talk(phone, w) }
        XCTAssertEqual(Set(claude.calls), [.map])
        try? FileManager.default.removeItem(at: dir)
        let mac = mapped(EngineConfig(profile: .mac))
        await talk(mac, "One")
        XCTAssertEqual(claude.calls.last, .whereNow)
    }

    func testPlaybackShowsWhereTheTalkWas() {
        var m = ArgumentMap()
        func node(_ id: String, _ parent: String, _ type: NodeType) -> MapNode {
            MapNode(id: id, parent: parent, type: type, label: id, summary: "", drift: .onTrack, evidence: .none, cardId: "", branchedFrom: "", firstLine: 1)
        }
        m.nodes = [node("root", "", .root), node("t-rent", "root", .thread), node("c-cap", "t-rent", .claim)]
        let shown = m.applying(changes: [], activeTopic: "t-rent", current: "c-cap")
        XCTAssertEqual(shown.currentNodeId, "c-cap")
        let folded = shown.applying(changes: [["change": "archive", "id": "c-cap"]], activeTopic: "t-rent")
        XCTAssertEqual(folded.currentNodeId, "t-rent", "the point is gone: the marker falls back to its topic")
        XCTAssertEqual(m.applying(changes: [], activeTopic: "t-rent").currentNodeId, "t-rent", "an older log has no current point")
    }

    func testPointsStayInTheirTopicAndLeaveTheQuestionAlone() throws {
        var m = ArgumentMap()
        func node(_ id: String, _ parent: String, _ type: NodeType, _ label: String) -> MapNode {
            MapNode(id: id, parent: parent, type: type, label: label, summary: "", drift: .onTrack, evidence: .none, cardId: "", branchedFrom: "", firstLine: 1)
        }
        m.nodes = [node("root", "", .root, "Should cities cap rents?"), node("t-rent", "root", .thread, "Rent control"),
                   node("t-tax", "root", .thread, "Property tax"), node("c-tax", "t-tax", .claim, "Tax land not buildings")]
        m.centralQuestion = "Should cities cap rents?"
        m.activeTopic = "t-tax"
        m.currentNodeId = "c-tax"
        let dto = try JSONDecoder().decode(MapEditDTO.self, from: Data(#"""
        {"central_question": "Is something else entirely the question?", "topic_summary": "Whether caps help tenants or not.", "ops": [
         {"op": "add", "id": "c-cap", "parent": "", "type": "claim", "label": "Caps protect tenants"},
         {"op": "update", "id": "c-tax", "label": "Changed from elsewhere"}]}
        """#.utf8))
        var dropped: [MapDrop] = []
        let out = m.applyingPoints(dto, topic: "t-rent", upTo: 9, maxNew: 3) { dropped.append($0) }
        XCTAssertEqual(out.node("c-cap")?.parent, "t-rent")
        XCTAssertEqual(out.node("t-rent")?.summary, "Whether caps help tenants or not.")
        XCTAssertEqual(out.node("c-tax")?.label, "Tax land not buildings")
        XCTAssertEqual(dropped, [.outsideTopic])
        XCTAssertEqual(out.centralQuestion, "Should cities cap rents?")
        XCTAssertEqual(out.currentNodeId, "c-tax", "the talk is still there")
        XCTAssertEqual(out.activeTopic, "t-tax")
    }
}
