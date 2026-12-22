import Foundation
import XCTest
@testable import Theseus

final class PatternTests: XCTestCase {
    /// The question after the wake phrase, or nil when there is no wake phrase.
    private func wake(_ text: String) -> String? {
        let range = NSRange(text.startIndex..., in: text)
        guard let m = Session.wake.firstMatch(in: text, range: range), let r = Range(m.range(at: 1), in: text) else { return nil }
        return String(text[r])
    }

    private func hedges(_ text: String) -> Bool {
        Session.hedge.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil
    }

    func testWakePhrase() {
        XCTAssertEqual(wake("Hey Theseus, what is the GDP of France?"), "what is the GDP of France?")
        XCTAssertEqual(wake("ok theseus what year was that"), "what year was that")
        XCTAssertEqual(wake("Hi Theseus"), "")
        // Mishearings count after "hey" only.
        XCTAssertEqual(wake("hey thesis how big is the army"), "how big is the army")
        XCTAssertEqual(wake("Hey these us, who won?"), "who won?")
        // Heard in the Dec 20 session.
        XCTAssertEqual(wake("Hey, sis, yes, how much is $14 today?"), "yes, how much is $14 today?")
        XCTAssertEqual(wake("Hey, CCS. How long do students sleep?"), "How long do students sleep?")
        XCTAssertEqual(wake("Hey C.C.S, who won?"), "who won?")
        XCTAssertEqual(wake("Hey. Theseus, who won?"), "who won?")
    }

    func testWakePhraseIgnoresOrdinaryWords() {
        XCTAssertNil(wake("My thesis is that rents follow wages."))
        XCTAssertNil(wake("Okay thesis number two is about housing."))
        XCTAssertNil(wake("hi these us folks"))
        XCTAssertNil(wake("They read Theseus in school."))
        XCTAssertNil(wake("My sis went to Waterloo."))
        XCTAssertNil(wake("Are you still listening, CCS?"))
        XCTAssertNil(wake("Hey, this is a good point."))
        XCTAssertNil(wake("Hey, CS majors earn more."))
        XCTAssertNil(wake("They say sister schools help."))
    }

    func testHedges() {
        XCTAssertTrue(hedges("Don't quote me, but it was about 8 percent."))
        XCTAssertTrue(hedges("I'm not sure, I think it was 2019."))
        XCTAssertTrue(hedges("Correct me if I'm wrong"))
        XCTAssertFalse(hedges("Rents went up last year."))
    }
}

final class ReplayTextTests: XCTestCase {
    func testLabelledTranscriptKeepsSpeakers() {
        let u = ReplayText.utterances("Ben Shapiro: Hello there.\n\nDestiny: Hi.\nBen Shapiro: So, Israel.")
        XCTAssertEqual(u.map(\.speaker), ["Ben Shapiro", "Destiny", "Ben Shapiro"])
        XCTAssertEqual(u.first?.text, "Hello there.")
    }

    func testUnlabelledTranscriptKeepsLinesWhole() {
        let u = ReplayText.utterances("Note: this is one line.\nAnd another line.\nA third, with a colon: here.")
        XCTAssertEqual(u.count, 3)
        XCTAssertTrue(u.allSatisfy { $0.speaker == nil })
        XCTAssertEqual(u.first?.text, "Note: this is one line.")
    }

    func testLabelMustLookLikeAName() {
        let u = ReplayText.utterances("Speaker 1: yes.\nSpeaker 2: no.\nwhat time is it: noon")
        XCTAssertEqual(u.map(\.speaker), ["Speaker 1", "Speaker 2", nil])
    }
}

final class MapTests: XCTestCase {
    private func decode<T: Decodable>(_ type: T.Type, _ json: String) -> T {
        try! JSONDecoder().decode(type, from: Data(json.utf8))
    }

    private func node(_ id: String, _ parent: String, _ type: NodeType, _ label: String, line: Int = 1) -> MapNode {
        MapNode(id: id, parent: parent, type: type, label: label, summary: "", drift: .onTrack, evidence: .none,
                cardId: "", branchedFrom: "", firstLine: line)
    }

    /// root > t-rent (rent control) > c-cap (claim) > p-supply (con)
    private var rentMap: ArgumentMap {
        var m = ArgumentMap()
        m.nodes = [node("root", "", .root, "Should cities cap rents?", line: 0),
                   node("t-rent", "root", .thread, "Rent control"),
                   node("c-cap", "t-rent", .claim, "Caps protect tenants", line: 2),
                   node("p-supply", "c-cap", .con, "Caps cut new supply", line: 3)]
        m.centralQuestion = "Should cities cap rents?"
        m.activeTopic = "t-rent"
        return m
    }

    func testFirstStepCreatesRootTopicAndClaim() {
        let dto = decode(MapEditDTO.self, """
        {"route": "new", "new_topic_id": "t-rent", "new_topic_label": "Rent control", "central_question": "Should cities cap rents?",
         "current_node_id": "c-cap", "topic_summary": "Whether caps help tenants.",
         "ops": [{"op": "add", "id": "c-cap", "parent": "", "type": "claim", "label": "Caps protect tenants",
                  "summary": "", "drift": "", "evidence": "none", "first_line": 2, "status": ""}]}
        """)
        let m = ArgumentMap().applyingStep(dto, upTo: 3)
        XCTAssertEqual(m.rootId, "root")
        XCTAssertEqual(m.centralQuestion, "Should cities cap rents?")
        XCTAssertEqual(m.activeTopic, "t-rent")
        XCTAssertEqual(m.node("c-cap")?.parent, "t-rent")
        XCTAssertEqual(m.currentNodeId, "c-cap")
    }

    func testStepKeepsAtMostTwoNewNodes() {
        let ops = (1...4).map { i in
            #"{"op": "add", "id": "c-\#(i)", "parent": "t-rent", "type": "claim", "label": "Distinct claim number \#(i) here", "summary": "", "drift": "", "evidence": "none", "first_line": 4, "status": ""}"#
        }.joined(separator: ",")
        let dto = decode(MapEditDTO.self, #"{"route": "continue", "route_topic_id": "t-rent", "ops": [\#(ops)]}"#)
        let m = rentMap.applyingStep(dto, upTo: 5)
        XCTAssertEqual(m.nodes.count, rentMap.nodes.count + ArgumentMap.maxAddsPerUpdate)
    }

    func testStepEditsOnlyTheActiveTopic() {
        var start = rentMap
        start.nodes.append(node("t-tax", "root", .thread, "Property tax"))
        start.nodes.append(node("c-tax", "t-tax", .claim, "Tax land not buildings"))
        let dto = decode(MapEditDTO.self, """
        {"route": "continue", "route_topic_id": "t-rent",
         "ops": [{"op": "update", "id": "c-tax", "parent": "", "type": "", "label": "Changed label here", "summary": "", "drift": "", "evidence": "", "first_line": -1, "status": ""}]}
        """)
        let m = start.applyingStep(dto, upTo: 6)
        XCTAssertEqual(m.node("c-tax")?.label, "Tax land not buildings")
        XCTAssertEqual(m.node("c-tax")?.parent, "t-tax")
    }

    private func step(_ ops: String, route: String = "continue", topic: String = "t-rent", current: String = "", summary: String = "") -> MapEditDTO {
        decode(MapEditDTO.self, #"{"route": "\#(route)", "route_topic_id": "\#(topic)", "current_node_id": "\#(current)", "topic_summary": "\#(summary)", "ops": [\#(ops)]}"#)
    }

    private func op(_ op: String, _ id: String, parent: String = "", type: String = "", _ label: String = "", summary: String = "") -> String {
        #"{"op": "\#(op)", "id": "\#(id)", "parent": "\#(parent)", "type": "\#(type)", "label": "\#(label)", "summary": "\#(summary)", "drift": "", "evidence": "", "first_line": -1, "status": ""}"#
    }

    /// The prompt says "" for whatever isn't changing. A reason used to jump out from under its claim on such an update.
    func testAnUpdateWithoutAParentLeavesThePointWhereItIs() {
        let m = rentMap.applyingStep(step(op("update", "p-supply", summary: "Builders stop building.")), upTo: 5)
        XCTAssertEqual(m.node("p-supply")?.parent, "c-cap")
        XCTAssertEqual(m.node("p-supply")?.summary, "Builders stop building.")
    }

    func testAnUpdateMovesAPointOnlyInsideTheTopic() {
        var start = rentMap
        start.nodes.append(node("c-build", "t-rent", .claim, "Build more homes instead", line: 4))
        start.nodes.append(node("t-tax", "root", .thread, "Property tax"))
        XCTAssertEqual(start.applyingStep(step(op("update", "p-supply", parent: "c-build")), upTo: 5).node("p-supply")?.parent, "c-build")
        for elsewhere in ["t-tax", "root", "no-such-node"] {
            XCTAssertEqual(start.applyingStep(step(op("update", "p-supply", parent: elsewhere)), upTo: 5).node("p-supply")?.parent, "c-cap", elsewhere)
        }
        // A new point with no parent, or one elsewhere, still goes in the topic being discussed.
        for parent in ["", "t-tax"] {
            let m = start.applyingStep(step(op("add", "c-new", parent: parent, type: "claim", "Landlords skip repairs")), upTo: 5)
            XCTAssertEqual(m.node("c-new")?.parent, "t-rent")
        }
    }

    private var twoTopics: ArgumentMap {
        var m = rentMap
        m.nodes.append(node("t-tax", "root", .thread, "Property tax", line: 10))
        m.nodes.append(node("c-cost", "t-tax", .claim, "Costs fall on renters anyway", line: 11))
        return m
    }

    func testANewPointWhoseIdIsUsedInAnotherTopicIsKept() {
        let ops = op("add", "c-cost", type: "claim", "Maintenance spending drops under caps") + ","
            + op("add", "p-old", parent: "c-cost", type: "pro", "Old buildings fell apart")
        let m = twoTopics.applyingStep(step(ops, current: "c-cost"), upTo: 21)
        XCTAssertEqual(m.node("c-cost-21")?.label, "Maintenance spending drops under caps")
        XCTAssertEqual(m.node("c-cost-21")?.parent, "t-rent")
        XCTAssertEqual(m.node("p-old")?.parent, "c-cost-21", "a reason given with it goes under it")
        XCTAssertEqual(m.currentNodeId, "c-cost-21")
        XCTAssertEqual(m.node("c-cost"), twoTopics.node("c-cost"), "the other topic's point is untouched")
    }

    func testAPointMadeInTwoTopicsIsInBoth() {
        let m = twoTopics.applyingStep(step(op("add", "c-renters-pay", type: "claim", "Costs fall on renters anyway")), upTo: 21)
        XCTAssertEqual(m.node("c-renters-pay")?.parent, "t-rent")
        XCTAssertNil(m.aliases)
        XCTAssertEqual(m.node("c-cost")?.parent, "t-tax")
        // The same point again in the same topic is still one point.
        let again = m.applyingStep(step(op("add", "c-renters-pay-too", type: "claim", "Costs fall on renters")), upTo: 25)
        XCTAssertEqual(again.nodes.count, m.nodes.count)
        XCTAssertEqual(again.aliases, ["c-renters-pay-too": "c-renters-pay"])
    }

    func testAnOldAliasIntoAnotherTopicDoesntSwallowANewPoint() {
        var start = twoTopics
        start.aliases = ["c-renters-pay": "c-cost"]   // as maps saved before this rule can have
        let m = start.applyingStep(step(op("add", "c-renters-pay", type: "claim", "Tenants cover the landlord's insurance")), upTo: 31)
        XCTAssertEqual(m.node("c-renters-pay-31")?.parent, "t-rent")
        // In its own topic an alias still stands for the point it was folded into.
        start.aliases = ["c-cap2": "c-cap"]
        let folded = start.applyingStep(step(op("add", "c-cap2", type: "claim", "Renters do better with caps")), upTo: 31)
        XCTAssertEqual(folded.nodes.count, start.nodes.count)
    }

    func testASubTopicNamedLikeAnotherTopicIsNotMadeTwice() {
        let m = twoTopics.applyingStep(step(op("add", "t-tax2", type: "thread", "Property tax")), upTo: 21)
        XCTAssertEqual(m, twoTopics.applyingStep(step(""), upTo: 21))
    }

    /// Twelve topics, the oldest filed under "Earlier topics".
    private var crowdedMap: ArgumentMap {
        var m = ArgumentMap()
        m.nodes = [node("root", "", .root, "What should the city do about housing?", line: 0)]
        for (i, word) in ["Zoning", "Transit", "Taxes", "Schools", "Parks", "Policing", "Water", "Energy", "Jobs", "Health", "Culture", "Sports"].enumerated() {
            m.nodes.append(node("t-\(i)", "root", .thread, word, line: i * 10 + 1))
            m.nodes.append(node("c-\(i)", "t-\(i)", .claim, "\(word) needs more money", line: i * 10 + 2))
        }
        m.activeTopic = "t-11"
        m.currentNodeId = "c-11"
        m.normalize()
        return m
    }

    func testReturningToATopicUnderEarlierTopicsBringsItBack() {
        let start = crowdedMap
        XCTAssertEqual(start.node("t-0")?.parent, "t-earlier-topics")
        let add = op("add", "c-new", type: "claim", "Allow taller buildings downtown")
        // By switching to it, to a point in it, or by naming it as if it were new.
        let named = decode(MapEditDTO.self, #"{"route": "new", "new_topic_id": "t-z", "new_topic_label": "Zoning", "topic_summary": "They came back to zoning.", "ops": [\#(add)]}"#)
        for dto in [step(add, route: "switch", topic: "t-0", summary: "They came back to zoning."),
                    step(add, route: "switch", topic: "c-0", summary: "They came back to zoning."), named] {
            let m = start.applyingStep(dto, upTo: 131)
            XCTAssertEqual(m.activeTopic, "t-0")
            XCTAssertEqual(m.node("t-0")?.parent, "root", "and it isn't filed away again")
            XCTAssertEqual(m.node("c-new")?.parent, "t-0")
            XCTAssertEqual(m.node("t-0")?.summary, "They came back to zoning.")
            XCTAssertEqual(m.node("t-earlier-topics")?.summary, "")
            XCTAssertEqual(m.node("t-1")?.parent, "t-earlier-topics", "the others stay")
        }
    }

    func testLinesAreFoundAgainFromTheMap() {
        var m = twoTopics   // rent from L1, its points at L2 and L3; tax from L10
        m.nodes.append(node("c-back", "t-rent", .claim, "Back to rents again", line: 14))
        XCTAssertEqual(m.linesByTopic(count: 15), ["t-rent": Array(1...9) + [14, 15], "t-tax": Array(10...13)])
        XCTAssertEqual(ArgumentMap().linesByTopic(count: 5), [:])
        let crowded = crowdedMap.linesByTopic(count: 25)
        XCTAssertEqual(crowded, ["t-0": Array(1...10), "t-1": Array(11...20), "t-2": Array(21...25)], "also under Earlier topics")
    }

    func testEarlierTopicsItselfIsNeverTheTopic() {
        let m = crowdedMap.applyingStep(step(op("add", "c-new", type: "claim", "Allow taller buildings downtown"),
                                             route: "switch", topic: "t-earlier-topics"), upTo: 131)
        XCTAssertEqual(m.activeTopic, "t-11")
        XCTAssertEqual(m.node("c-new")?.parent, "t-11")
    }

    func testMergeFoldsIntoTargetAndKeepsAnAlias() {
        var start = rentMap
        start.nodes.append(node("c-cap2", "t-rent", .claim, "Rent caps help renters", line: 5))
        start.nodes.append(node("p-evict", "c-cap2", .pro, "Fewer evictions", line: 6))
        let dto = decode(MapMergeDTO.self, """
        {"topic_summary": "", "ops": [{"op": "merge", "id": "c-cap2", "target": "c-cap", "label": "", "status": ""}]}
        """)
        let m = start.applyingMerge(dto, topic: "t-rent", atLine: 7)
        XCTAssertNil(m.node("c-cap2"))
        XCTAssertEqual(m.aliases?["c-cap2"], "c-cap")
        XCTAssertEqual(m.node("p-evict")?.parent, "c-cap")
        XCTAssertEqual(m.folded(into: "c-cap").map(\.id), ["c-cap2"])
    }

    func testMergeCorrectsAWrongPointInItsTopicOnly() {
        var start = rentMap
        start.nodes.append(node("t-tax", "root", .thread, "Property tax"))
        start.nodes.append(node("c-tax", "t-tax", .claim, "Tax land not buildings"))
        let m = start.applyingMerge(decode(MapMergeDTO.self, """
        {"topic_summary": "", "ops": [
          {"op": "correct", "id": "c-cap", "target": "", "label": "Caps hurt tenants", "summary": "Ben says caps shrink the supply.", "status": ""},
          {"op": "correct", "id": "p-supply", "target": "", "label": "", "summary": "Said by Ben, not Ana.", "status": ""},
          {"op": "correct", "id": "c-tax", "target": "", "label": "Something else", "summary": "Elsewhere.", "status": ""}]}
        """), topic: "t-rent", atLine: 9)
        XCTAssertEqual(m.node("c-cap")?.label, "Caps hurt tenants")
        XCTAssertEqual(m.node("c-cap")?.summary, "Ben says caps shrink the supply.")
        XCTAssertEqual(m.node("p-supply")?.label, "Caps cut new supply", "an empty field stays as it was")
        XCTAssertEqual(m.node("p-supply")?.summary, "Said by Ben, not Ana.")
        XCTAssertEqual(m.node("c-tax")?.label, "Tax land not buildings")
    }

    func testMergeLimitsGaps() {
        let ops = (1...3).map { #"{"op": "gap", "id": "g-\#($0)", "target": "t-rent", "label": "Open question \#($0) here", "status": ""}"# }
        let dto = decode(MapMergeDTO.self, #"{"topic_summary": "", "ops": [\#(ops.joined(separator: ","))]}"#)
        let m = rentMap.applyingMerge(dto, topic: "t-rent", atLine: 7, maxGaps: 1)
        XCTAssertEqual(m.nodes.filter { $0.type == .gap }.count, 1)
    }

    func testGarbledTextIsCutOrRejected() {
        XCTAssertEqual(ArgumentMap.readable("Pay data is being checked.}"), "Pay data is being checked.")
        XCTAssertEqual(ArgumentMap.readable("No answer was found.]"), "No answer was found.")
        XCTAssertEqual(ArgumentMap.readable("Pay varies.\"}"), "Pay varies.")
        XCTAssertEqual(ArgumentMap.readable("They quoted it [sic]"), "They quoted it [sic]")
        XCTAssertEqual(ArgumentMap.readable("Ben said \"never\""), "Ben said \"never\"")
        XCTAssertEqual(ArgumentMap.readable("Rents rose <5% (2–3% a year)"), "Rents rose <5% (2–3% a year)")
        XCTAssertEqual(ArgumentMap.readable("ImportError_placeholder"), "")
        XCTAssertEqual(ArgumentMap.readable("{\"topic_summary\": \"x\"}"), "")
        XCTAssertEqual(ArgumentMap.readable(nil), "")
    }

    func testGarbledSummaryKeepsTheOneBefore() {
        var start = rentMap
        start.nodes[1].summary = "Whether caps help tenants."
        let step = decode(MapEditDTO.self, #"{"route": "continue", "route_topic_id": "t-rent", "topic_summary": "ImportError_placeholder", "ops": []}"#)
        XCTAssertEqual(start.applyingStep(step, upTo: 5).node("t-rent")?.summary, "Whether caps help tenants.")
        let merge = decode(MapMergeDTO.self, #"{"topic_summary": "Caps help some tenants, not all.}", "ops": []}"#)
        XCTAssertEqual(start.applyingMerge(merge, topic: "t-rent", atLine: 5).node("t-rent")?.summary, "Caps help some tenants, not all.")
    }

    private func card(_ headline: String, origin: CardOrigin = .proactive, question: String? = nil, verdict: Verdict = .na,
                      node: String? = nil) -> Card {
        Card(id: headline, createdAt: Date(), origin: origin, question: question, kind: .data, about: "caps", headline: headline,
             detail: "", verdict: verdict, confidence: .high, sources: [], mapNodeId: node, line: 4)
    }

    func testMapStepsSeeEveryCard() {
        let cards = [card("About 6.5–7 hours", origin: .direct, question: "How long do students sleep?"),
                     card("Pay is $19–51 an hour"), card("Caps cut supply", verdict: .supported)]
        for task in [Prompts.mapTask(previous: rentMap, cards: cards, lastLine: 5),
                     Prompts.mapMergeTask(map: rentMap, topic: "t-rent", lines: "L4 hi", cards: cards)] {
            XCTAssertTrue(task.contains(#"L4: asked "How long do students sleep?" -> About 6.5–7 hours"#))
            XCTAssertTrue(task.contains("Pay is $19–51 an hour (about: caps)"))
            XCTAssertTrue(task.contains("Caps cut supply (about: caps; verdict supported)"))
        }
    }

    func testCardsFollowAFoldedNode() {
        var m = rentMap
        m.aliases = ["c-old": "c-cap"]
        let byNode = [card("A", node: "c-old"), card("B", node: "t-rent"), card("C", node: "gone"), card("D")].byNode(m)
        XCTAssertEqual(byNode["c-cap"]?.map(\.id), ["A"])
        XCTAssertEqual(byNode["t-rent"]?.map(\.id), ["B"])
        XCTAssertEqual(byNode.count, 2)
    }

    func testNormalizeFixesParentsAndLooseClaims() {
        var m = rentMap
        m.nodes.append(node("c-loose", "root", .claim, "A claim under the root"))
        m.nodes.append(node("c-orphan", "nowhere", .claim, "A claim with no parent"))
        m.nodes.append(node("p-deep", "p-supply", .con, "A con under a con under a con"))
        m.nodes.append(node("p-deeper", "p-deep", .con, "Even deeper con"))
        m.normalize()
        XCTAssertEqual(m.node("c-loose")?.parent, "t-rent")
        XCTAssertEqual(m.node("c-orphan")?.parent, "t-rent")
        XCTAssertEqual(m.node("p-deeper")?.parent, "p-supply", "one rebuttal level at most")
    }
}

final class PromptBlockTests: XCTestCase {
    private func texts(_ blocks: [[String: Any]]) -> [String] { blocks.map { $0["text"] as? String ?? "" } }
    private func cached(_ blocks: [[String: Any]]) -> [Int] {
        blocks.indices.filter { blocks[$0]["cache_control"] != nil }
    }

    func testTaskOnly() {
        let b = ClaudeClient.blocks(.task("Do it."))
        XCTAssertEqual(texts(b), ["Do it."])
    }

    func testShortTranscriptIsNotCached() {
        let b = ClaudeClient.blocks(PromptInput(intro: "Intro:", recentLines: "L1 hi", task: "Task"))
        XCTAssertEqual(texts(b), ["Intro:\n<transcript>\nL1 hi\n</transcript>", "Task"])
        XCTAssertEqual(cached(b), [])
    }

    func testStableBlocksAreSeparateAndOnlyTheLastIsCached() {
        let input = PromptInput(intro: "Intro:", stableBlocks: ["A1\nA2", "B1\nB2"], recentLines: "C1", task: "Task")
        let b = ClaudeClient.blocks(input)
        XCTAssertEqual(texts(b), ["Intro:\n<transcript>\nA1\nA2\n", "B1\nB2\n", "C1\n</transcript>", "Task"])
        XCTAssertEqual(cached(b), [1])
        // The same transcript as one piece, so the model sees what it saw before.
        XCTAssertEqual(texts(b).dropLast().joined(), "Intro:\n<transcript>\nA1\nA2\nB1\nB2\nC1\n</transcript>")
    }

    func testEarlierBlocksStayIdenticalAsTheTranscriptGrows() {
        let before = texts(ClaudeClient.blocks(PromptInput(intro: "I", stableBlocks: ["A", "B"], recentLines: "C", task: "T")))
        let after = texts(ClaudeClient.blocks(PromptInput(intro: "I", stableBlocks: ["A", "B", "C"], recentLines: "D", task: "T")))
        XCTAssertEqual(Array(before.prefix(2)), Array(after.prefix(2)))
    }

    func testManyBlocksGetASecondBreakpoint() {
        let blocks = (0..<20).map { "block \($0)" }
        let b = ClaudeClient.blocks(PromptInput(intro: "I", stableBlocks: blocks, recentLines: "", task: "T"))
        XCTAssertEqual(cached(b), [15, 19])
        XCTAssertEqual(texts(b)[20], "</transcript>")
    }

    func testUncachedInputKeepsOneTranscriptBlock() {
        let b = ClaudeClient.blocks(PromptInput(intro: "I", stableBlocks: ["A"], recentLines: "B", task: "T", cache: false))
        XCTAssertEqual(texts(b), ["I\n<transcript>\nA\nB\n</transcript>", "T"])
        XCTAssertEqual(cached(b), [])
    }
}

final class PricingTests: XCTestCase {
    func testOpusTokensAndSearches() {
        let u = Usage(input: 1_000_000, cacheRead: 0, cacheWrite: 0, output: 100_000, searches: 2)
        XCTAssertEqual(Pricing.dollars(u, model: "claude-opus-5-5"), 4 + 2 + 0.02, accuracy: 1e-9)
    }

    func testHaikuLongPromptRate() {
        let short = Usage(input: 50_000, output: 1_000)
        XCTAssertEqual(Pricing.dollars(short, model: "claude-haiku-5-5"), 0.005 + 0.0005, accuracy: 1e-9)
        // Over 100K prompt tokens (input + cache), the whole call is billed at $0.50 / $2.50.
        let long = Usage(input: 20_000, cacheRead: 90_000, output: 1_000)
        XCTAssertEqual(Pricing.dollars(long, model: "claude-haiku-5-5"), 0.01 + 0.0045 + 0.0025, accuracy: 1e-9)
    }

    func testUsageAddsCost() {
        let a = Usage(input: 1, cost: 0.25), b = Usage(output: 2, cost: 0.5)
        XCTAssertEqual((a + b).cost, 0.75, accuracy: 1e-9)
        XCTAssertEqual((a + b).output, 2)
    }
}
