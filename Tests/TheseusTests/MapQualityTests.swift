import Foundation
import XCTest
@testable import Theseus

/// What the map says about its points: badges, sides, and which topics were discussed.
final class MapQualityTests: XCTestCase {
    private func decode<T: Decodable>(_ type: T.Type, _ json: String) -> T {
        try! JSONDecoder().decode(type, from: Data(json.utf8))
    }

    private func node(_ id: String, _ parent: String, _ type: NodeType, _ label: String, line: Int = 1,
                      evidence: EvidenceStatus = .none, card: String = "", summary: String = "") -> MapNode {
        MapNode(id: id, parent: parent, type: type, label: label, summary: summary, drift: .onTrack, evidence: evidence,
                cardId: card, branchedFrom: "", firstLine: line)
    }

    /// Bike lanes: a claim that can be checked, an opinion with a reason against it, and a question.
    private var map: ArgumentMap {
        var m = ArgumentMap()
        m.nodes = [node("root", "", .root, "Should the city add bike lanes?", line: 0),
                   node("t-lanes", "root", .thread, "Bike lanes"),
                   node("c-crashes", "t-lanes", .claim, "Crashes fell after the lanes opened", line: 2),
                   node("c-worth", "t-lanes", .claim, "The lanes were worth it", line: 3),
                   node("p-shops", "c-worth", .con, "Shops lost parking", line: 4),
                   node("q-winter", "t-lanes", .question, "Who clears them in winter?", line: 5)]
        m.centralQuestion = "Should the city add bike lanes?"
        m.activeTopic = "t-lanes"
        return m
    }

    private func card(_ id: String, on node: String?, _ verdict: Verdict = .supported, checks: Bool? = true,
                      _ confidence: Confidence = .high) -> Card {
        Card(id: id, createdAt: Date(), origin: .proactive, question: nil, kind: .factCheck, about: "crashes", headline: id,
             detail: "", verdict: verdict, confidence: confidence, sources: [], mapNodeId: node, line: 6, checksNode: checks)
    }

    // MARK: Badges

    func testABadgeNeedsACardThatCheckedThePointItself() {
        var m = map
        XCTAssertTrue(m.link(card("a", on: "c-crashes")))
        XCTAssertEqual(m.node("c-crashes")?.evidence, .supported)
        XCTAssertEqual(m.node("c-crashes")?.cardId, "a")

        XCTAssertTrue(m.link(card("b", on: "c-worth", checks: false)))
        XCTAssertEqual(m.node("c-worth")?.evidence, EvidenceStatus.none, "a fact beside an opinion says nothing about it")
        XCTAssertEqual(m.node("c-worth")?.cardId, "b", "the card is still there to open")

        m.link(card("c", on: "p-shops", checks: nil))
        XCTAssertEqual(m.node("p-shops")?.evidence, EvidenceStatus.none, "nothing said about it: no badge")
        m.link(card("d", on: "q-winter"))
        XCTAssertEqual(m.node("q-winter")?.evidence, EvidenceStatus.none, "a question is never true or false")
        m.link(card("e", on: "p-shops", checks: true, .low))
        XCTAssertEqual(m.node("p-shops")?.evidence, EvidenceStatus.none, "nor is a low-confidence card a verdict")
        XCTAssertFalse(m.link(card("f", on: "t-lanes")))
        XCTAssertFalse(m.link(card("g", on: "gone")))
    }

    func testALaterCardOnSomethingElseLeavesTheBadge() {
        var m = map
        m.link(card("a", on: "c-crashes"))
        XCTAssertFalse(m.link(card("b", on: "c-crashes", .disputed, checks: false)))
        XCTAssertFalse(m.link(card("c", on: "c-crashes", .na, checks: true)))
        XCTAssertEqual(m.node("c-crashes")?.evidence, .supported)
        XCTAssertEqual(m.node("c-crashes")?.cardId, "a", "the badge opens the card it came from")
        m.link(card("d", on: "c-crashes", .mixed))
        XCTAssertEqual(m.node("c-crashes")?.evidence, .mixed, "a new check of the point itself replaces it")
    }

    func testAFoldedPointsVerdictStaysBehind() {
        var m = map
        m.nodes.append(node("c-count", "t-lanes", .claim, "Crash count halved", line: 6, evidence: .supported, card: "a"))
        let dto = decode(MapMergeDTO.self, """
        {"topic_summary": "", "ops": [{"op": "merge", "id": "c-count", "target": "c-worth", "side": "", "label": "", "status": ""}]}
        """)
        let out = m.applyingMerge(dto, topic: "t-lanes", atLine: 8)
        XCTAssertNil(out.node("c-count"))
        XCTAssertEqual(out.node("c-worth")?.evidence, EvidenceStatus.none)
        XCTAssertEqual(out.node("c-worth")?.cardId, "a")
        XCTAssertEqual([card("a", on: "c-count")].byNode(out)["c-worth"]?.map(\.id), ["a"])
    }

    func testACardSavedBeforeThisHasNoAnswerAndStillOpens() throws {
        let e = JSONEncoder(); e.dateEncodingStrategy = .iso8601
        let d = JSONDecoder(); d.dateDecodingStrategy = .iso8601
        var json = try JSONSerialization.jsonObject(with: e.encode(card("a", on: "c-crashes"))) as! [String: Any]
        XCTAssertEqual(json["checksNode"] as? Bool, true)
        json["checksNode"] = nil
        XCTAssertNil(try d.decode(Card.self, from: JSONSerialization.data(withJSONObject: json)).checksNode)
    }

    // MARK: For and against

    func testATidyPutsAReasonOnTheRightSide() {
        var m = map
        m.nodes.append(node("p-repairs", "p-shops", .con, "Repairs closed the street too", line: 7))
        let dto = decode(MapMergeDTO.self, """
        {"topic_summary": "", "ops": [
          {"op": "side", "id": "p-repairs", "target": "", "side": "for", "label": "", "status": ""},
          {"op": "side", "id": "c-worth", "target": "", "side": "against", "label": "", "status": ""},
          {"op": "side", "id": "p-shops", "target": "", "side": "", "label": "", "status": ""}]}
        """)
        let out = m.applyingMerge(dto, topic: "t-lanes", atLine: 8)
        XCTAssertEqual(out.node("p-repairs")?.type, .pro)
        XCTAssertEqual(out.node("c-worth")?.type, .claim, "a claim has no side")
        XCTAssertEqual(out.node("p-shops")?.type, .con)
    }

    func testAMoveCanChangeTheSide() {
        let dto = decode(MapMergeDTO.self, """
        {"topic_summary": "", "ops": [{"op": "move", "id": "p-shops", "target": "c-crashes", "side": "for", "label": "", "status": ""}]}
        """)
        let out = map.applyingMerge(dto, topic: "t-lanes", atLine: 8)
        XCTAssertEqual(out.node("p-shops")?.parent, "c-crashes")
        XCTAssertEqual(out.node("p-shops")?.type, .pro)
    }

    func testAnswersToAFoldedObjectionBackThePointItWasAgainst() {
        var m = map
        m.nodes.append(node("p-garage", "p-shops", .con, "The new garage made up for it", line: 7))
        m.fold("p-shops", into: "c-worth")
        XCTAssertEqual(m.node("p-garage")?.parent, "c-worth")
        XCTAssertEqual(m.node("p-garage")?.type, .pro)
    }

    // MARK: Outline topics

    func testAnOutlineTopicCoveredElsewhereIsNoLongerLeftToDiscuss() {
        var m = map
        m.nodes.append(node("t-outline-1", "root", .thread, "Do bike lanes make streets safer?", line: 0))
        m.nodes.append(node("t-outline-2", "root", .thread, "Who pays for them?", line: 0))
        m.nodes.append(node("t-buses", "root", .thread, "Bus lanes", line: 6))
        func tidy(_ id: String, _ parent: String) -> ArgumentMap {
            m.applying(decode(MapTidyDTO.self, """
            {"central_question": "", "ops": [{"op": "covered", "id": "\(id)", "label": "", "parent": "\(parent)", "members": []}]}
            """))
        }
        let out = tidy("t-outline-1", "t-lanes")
        XCTAssertNil(out.node("t-outline-1"))
        XCTAssertEqual(out.aliases?["t-outline-1"], "t-lanes")
        XCTAssertEqual(out.undiscussedTopics.map(\.id), ["t-outline-2"])
        XCTAssertNotNil(tidy("t-buses", "t-lanes").node("t-buses"), "a topic that was discussed is never dropped this way")
        XCTAssertNotNil(tidy("t-outline-1", "t-outline-2").node("t-outline-1"), "nor into one nobody took up")
    }

    func testAnOutlineTopicFiledUnderAnotherGetsItsOwnPlaceWhenTheTalkReachesIt() {
        var m = map
        m.nodes.append(node("t-outline-1", "t-lanes", .thread, "Who pays for them?", line: 0))
        for route in [#""route": "switch", "route_topic_id": "t-outline-1""#, #""route": "new", "new_topic_id": "t-x", "new_topic_label": "Who pays for them?""#] {
            let out = m.applyingStep(decode(MapEditDTO.self, "{\(route), \"from_line\": 8, \"ops\": []}"), upTo: 9)
            XCTAssertEqual(out.activeTopic, "t-outline-1")
            XCTAssertEqual(out.node("t-outline-1")?.parent, "root")
            XCTAssertEqual(out.node("t-outline-1")?.firstLine, 8)
            XCTAssertEqual(out.undiscussedTopics.count, 0)
        }
    }

    // MARK: Recap

    func testTheRecapHasNestedTopicsWithoutRepeatingTheirPoints() {
        var m = map
        m.nodes[1].summary = "Whether the lanes paid off."
        m.nodes += [node("t-winter", "t-lanes", .thread, "Winter upkeep", line: 9, summary: "Who clears the snow."),
                    node("c-plough", "t-winter", .claim, "Small ploughs are enough", line: 9),
                    node("t-money", "root", .thread, "Money", line: 0),
                    node("t-tolls", "t-money", .thread, "Tolls", line: 12, summary: "Whether drivers should pay."),
                    node("c-tolls", "t-tolls", .claim, "Tolls are fair", line: 12),
                    node("t-later", "t-money", .thread, "Parking fines?", line: 0)]
        let recap = Recap.make(meta: SessionMeta(id: "a", title: "Bikes", createdAt: Date(), outline: "", proactivity: .off), lines: [], cards: [], map: m)
        XCTAssertEqual(recap.topics.map(\.label), ["Bike lanes", "Money"])
        XCTAssertEqual(recap.topics.flatMap(\.subtopics).map(\.label), ["Winter upkeep", "Tolls"])
        XCTAssertEqual(recap.topics.flatMap(\.subtopics).map(\.summary), ["Who clears the snow.", "Whether drivers should pay."])
        XCTAssertEqual(recap.notDiscussed, ["Parking fines?"])
        let open = recap.allTopics.flatMap(\.open)
        XCTAssertEqual(Set(open).count, open.count, "each point once")
        XCTAssertEqual(recap.allTopics.map(\.label), ["Bike lanes", "Winter upkeep", "Tolls"], "a bare heading isn't a topic")
        XCTAssertTrue(recap.markdown.contains("#### Winter upkeep"))
        XCTAssertEqual(m.discussedTopics.map(\.label), ["Bike lanes", "Money", "Winter upkeep", "Tolls"])
    }
}

/// What is read from the outline in code.
final class OutlineTests: XCTestCase {
    func testShortLinesAreTopicsAsWritten() {
        XCTAssertEqual(Outline.topics("# Bike lanes\n- Who pays?\n  - a detail\n2. Winter upkeep\n\nab"), ["Bike lanes", "Who pays?", "Winter upkeep"])
    }

    func testALongLineIsATopicOnlyForItsQuestion() {
        XCTAssertEqual(Outline.topics("Budget: the city can only do one of these this year. Should the money for the new road go to buses instead?"),
                       ["Should the money for the new road go to buses instead?"])
        XCTAssertEqual(Outline.topics("Big question: should the money for the new ring road go to buses and trams instead of cars?"),
                       ["Should the money for the new ring road go to buses and trams instead of cars?"])
        XCTAssertEqual(Outline.topics("Note: buses share the road with cars, so a wider road helps them too, and drivers paid for it already."), [])
    }

    func testAVeryLongQuestionIsCutBetweenWords() throws {
        let q = try XCTUnwrap(Outline.topics("If a city could pay for only one thing in the next ten years, should it be trams, schools or a hospital?").first)
        XCTAssertLessThanOrEqual(q.count, Outline.maxLabel)
        XCTAssertEqual(q, "If a city could pay for only one thing in the next ten years, should it be…")
    }
}
