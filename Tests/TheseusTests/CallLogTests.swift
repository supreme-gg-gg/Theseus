import Foundation
import XCTest
@testable import Theseus

/// `calls.jsonl`: one line per model call.
@MainActor
final class CallLogTests: SessionTestCase {
    func log() throws -> [[String: Any]] {
        try String(contentsOf: dir.appendingPathComponent("calls.jsonl"), encoding: .utf8).split(separator: "\n")
            .map { try XCTUnwrap(JSONSerialization.jsonObject(with: Data($0.utf8)) as? [String: Any]) }
    }

    func testEveryCallIsLoggedWithWhatCameOfIt() async throws {
        claude.reply[.triage] = { _ in StandInClaude.claim("Rents doubled.") }
        claude.reply[.check] = { _ in StandInClaude.card("Rents rose 40%") }
        let s = session()
        await talk(s)
        let calls = try log()
        XCTAssertEqual(calls.map { $0["theseus.step"] as? String }, ["triage", "proactive"])
        XCTAssertEqual(calls.map { $0["theseus.outcome"] as? String }, ["to check", "card"])
        XCTAssertEqual(calls.map { $0["gen_ai.response.model"] as? String }, ["claude-haiku-5-5", "claude-opus-5-5"])
        XCTAssertEqual(calls[1]["gen_ai.usage.input_tokens"] as? Int, 1000)
        XCTAssertEqual(calls[1]["gen_ai.usage.output_tokens"] as? Int, 200)
        XCTAssertEqual(try XCTUnwrap(calls[1]["theseus.cost_usd"] as? Double), 0.008, accuracy: 1e-6)
        XCTAssertNil(calls[1]["error.type"])
        let logged = calls.compactMap { $0["theseus.cost_usd"] as? Double }.reduce(0, +)
        XCTAssertEqual(logged, s.estimatedCost, accuracy: 1e-5, "the log adds up to the session's cost")
    }

    func testCachedTokensCountAsInput() throws {
        var call = CallRecord(step: "ask", line: 3, startedAt: Date(), requestModel: "claude-opus-5-5")
        call.usage = Usage(input: 10, cacheRead: 200, cacheWrite: 30, output: 5)
        let o = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(call)) as? [String: Any])
        XCTAssertEqual(o["gen_ai.usage.input_tokens"] as? Int, 240)
        XCTAssertEqual(o["gen_ai.usage.cache_read.input_tokens"] as? Int, 200)
        XCTAssertEqual(o["gen_ai.usage.cache_write.input_tokens"] as? Int, 30)
    }

    func testADroppedCardSaysWhy() async throws {
        claude.reply[.triage] = { _ in StandInClaude.claim("Rents doubled.") }
        claude.reply[.check] = { _ in
            var r = StandInClaude.card("Rents rose 40%")
            r["content"] = [(r["content"] as! [[String: Any]])[1]]   // it cites a page it never searched for
            return r
        }
        await talk(session())
        XCTAssertEqual(try log().last?["theseus.outcome"] as? String, "dropped by the accuracy rules")
        XCTAssertEqual(try log().last?["theseus.dropped"] as? [String], ["no source from this search"])
    }

    func testFailedCallsAreLoggedOnceWithTheirCost() async throws {
        claude.reply[.triage] = { _ in throw StandInClaude.offline }
        let s = session()
        await talk(s)
        claude.reply[.triage] = { _ in
            ["model": "claude-haiku-5-5", "stop_reason": "max_tokens", "content": [[String: Any]](), "usage": ["input_tokens": 0, "output_tokens": 2000]]
        }
        await talk(s)
        let calls = try log()
        XCTAssertEqual(calls.map { $0["error.type"] as? String }, ["network", "cutOff"])
        XCTAssertEqual(calls.map { $0["theseus.outcome"] as? String }, ["failed", "failed"])
        XCTAssertEqual(try XCTUnwrap(calls[1]["theseus.cost_usd"] as? Double), 0.001, accuracy: 1e-9, "a cut-off reply is billed")
    }

    func testAMapStepSaysWhatItChangedAndWhatWasDropped() async throws {
        claude.reply[.map] = { _ in
            let ops = (1...3).map { #"{"op": "add", "id": "c-\#($0)", "parent": "", "type": "claim", "label": "Position number \#($0) of three"}"# }
            return StandInClaude.json(#"{"route": "new", "new_topic_id": "t-rent", "new_topic_label": "Rent control", "ops": [\#(ops.joined(separator: ","))]}"#)
        }
        let s = session(.off, config: EngineConfig(profile: .mac, splitMap: false))
        s.disableMap = false
        await talk(s)
        let call = try XCTUnwrap(try log().first)
        XCTAssertEqual(call["theseus.outcome"] as? String, "4 added, 0 changed, 0 folded")   // the root, the topic and two points
        XCTAssertEqual(call["theseus.dropped"] as? [String], ["over the limit of new points"])
    }
}
