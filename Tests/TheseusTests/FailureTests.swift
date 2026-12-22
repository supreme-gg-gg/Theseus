import Foundation
import XCTest
@testable import Theseus

/// A stand-in for the Claude API: canned replies and errors, so the loop from new lines to a card, an answer or a
/// map step runs for free, including when a call fails.
final class StandInClaude {
    enum Call: String { case triage, check, ask, map, merge, tidy, refresh, note }
    /// What each kind of call gives, asked each time it is made.
    var reply: [Call: ([String: Any]) async throws -> [String: Any]] = [:]
    private(set) var calls: [Call] = []
    private(set) var bodies: [[String: Any]] = []

    func install() {
        ClaudeClient.standIn = { [self] body in
            let call = Self.kind(body)
            calls.append(call)
            bodies.append(body)
            guard let r = reply[call] else { throw LLMError(kind: .api, message: "No reply set for \(call.rawValue)") }
            return try await r(body)
        }
    }
    func remove() { ClaudeClient.standIn = nil }
    func count(_ c: Call) -> Int { calls.filter { $0 == c }.count }

    static func kind(_ body: [String: Any]) -> Call {
        if body["tools"] != nil {
            if body["max_tokens"] as? Int == 0 { return .refresh }
            return body["max_tokens"] as? Int == ClaudeClient.checkMaxTokens ? .check : .ask
        }
        let format = (body["output_config"] as? [String: Any])?["format"] as? [String: Any]
        let fields = Set((((format?["schema"] as? [String: Any])?["properties"]) as? [String: Any] ?? [:]).keys)
        if fields.contains("check") { return .triage }
        if fields.contains("route") { return .map }
        if fields.contains("show") { return .note }
        return fields.contains("topic_summary") ? .merge : .tidy
    }

    // MARK: Replies

    static func json(_ text: String, model: String = "claude-haiku-5-5") -> [String: Any] {
        ["model": model, "stop_reason": "end_turn", "content": [["type": "text", "text": text]],
         "usage": ["input_tokens": 100, "output_tokens": 10]]
    }

    static func claim(_ text: String, priority: String = "normal") -> [String: Any] {
        json(#"{"check": true, "claim": "\#(text)", "label": "\#(text)", "priority": "\#(priority)"}"#)
    }

    /// One searched page and one card that cites it.
    static func card(_ headline: String, model: String = "claude-opus-5-5") -> [String: Any] {
        let card: [String: Any] = ["kind": "data", "about": "rents", "headline": headline, "detail": "The report says so.",
                                   "verdict": "supported", "confidence": "high", "map_node_id": "",
                                   "sources": [["title": "Report", "url": "https://example.org/report"]]]
        return ["model": model, "stop_reason": "tool_use",
                "content": [["type": "web_search_tool_result",
                             "content": [["type": "web_search_result", "url": "https://example.org/report", "title": "Report"]]],
                            ["type": "tool_use", "name": "show_cards", "input": ["cards": [card]]]],
                "usage": ["input_tokens": 1000, "output_tokens": 200]]
    }

    static let offline = LLMError(kind: .network, message: "Can't reach the Claude API.")
}

/// What happens when a call fails, runs long or the session ends first.
@MainActor
final class FailureTests: XCTestCase {
    var dir: URL!
    var clock: ManualClock!
    var claude: StandInClaude!

    override func setUp() async throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("theseus-failure-\(UUID().uuidString)")
        clock = ManualClock(start: Date(timeIntervalSince1970: 1_790_000_000))
        claude = StandInClaude()
        claude.install()
    }

    override func tearDown() async throws {
        claude.remove()
        try? FileManager.default.removeItem(at: dir)
    }

    func session(_ level: Proactivity = .balanced) -> Session {
        let s = Session.create(title: "t", dir: dir, clock: clock, config: EngineConfig(profile: .mac), tickInterval: nil)
        s.setProactivity(level)
        s.disableMap = true
        return s
    }

    /// Waits for running calls, on the real clock (the session's stands still).
    func settle(_ s: Session) async {
        for _ in 0..<400 where s.isBusy { try? await Task.sleep(for: .milliseconds(5)) }
        XCTAssertFalse(s.isBusy)
    }

    /// Enough new words for a look at any level, `seconds` after the last ones.
    func talk(_ s: Session, after seconds: TimeInterval = 40, _ text: String = "Rents doubled") async {
        clock.set(clock.now().addingTimeInterval(seconds))
        s.addUtterance(text + String(repeating: " and so on", count: 20) + ".", source: .replay)
        s.tick()
        await settle(s)
    }

    // MARK: No test can spend money

    func testTestsHaveNoCredential() async {
        claude.remove()
        let credential = await Credentials.shared.current()
        XCTAssertNil(credential)
        do {
            _ = try await EngineConfig().map().structured(system: "", input: .task("Hi"), schema: [:], effort: .low)
            XCTFail("A unit test reached the API")
        } catch { XCTAssertEqual((error as? LLMError)?.kind, .noCredentials) }
    }

    func testFromNewLinesToACard() async {
        claude.reply[.triage] = { _ in StandInClaude.claim("Rents doubled.") }
        claude.reply[.check] = { _ in StandInClaude.card("Rents rose 40%") }
        let s = session()
        await talk(s)
        XCTAssertEqual(claude.calls, [.triage, .check])
        XCTAssertEqual(s.cards.map(\.headline), ["Rents rose 40%"])
        XCTAssertEqual(s.cards.first?.sources.map(\.url), ["https://example.org/report"])
    }

    // MARK: A question that fails

    func testAQuestionThatFailsLeavesACard() async throws {
        claude.reply[.ask] = { _ in throw StandInClaude.offline }
        let s = session()
        s.ask("How big is the army?", line: 7)
        await settle(s)
        let card = try XCTUnwrap(s.cards.first)
        XCTAssertEqual(card.question, "How big is the army?")
        XCTAssertEqual(card.headline, "Couldn't finish this one")
        XCTAssertTrue(card.detail.contains("couldn't reach Claude"))
        XCTAssertEqual(card.line, 7)
        XCTAssertEqual(card.confidence, .low)
        XCTAssertEqual(s.answerState, .error)
        XCTAssertEqual(Session.open(dir: dir)?.cards.count, 1, "saved like any answer")
    }

    func testOnlyTheQuestionThatFailedSaysSo() async {
        var n = 0
        claude.reply[.ask] = { _ in n += 1; if n == 1 { throw StandInClaude.offline }; return StandInClaude.card("About 70,000") }
        let s = session()
        s.ask("First?")
        await settle(s)
        s.ask("Second?")
        await settle(s)
        XCTAssertEqual(s.cards.map(\.headline), ["Couldn't finish this one", "About 70,000"])
    }

    // MARK: A check Claude declines

    private func refusal(_ category: String, output: Int = 0) -> [String: Any] {
        ["model": "claude-opus-5-5", "stop_reason": "refusal", "stop_details": ["category": category], "content": [[String: Any]](),
         "usage": ["input_tokens": 10_000, "output_tokens": output]]
    }

    func testOnlyQuestionsAskForAnotherModel() async {
        claude.reply[.triage] = { _ in StandInClaude.claim("Rents doubled.") }
        claude.reply[.check] = { _ in StandInClaude.card("Rents rose 40%") }
        claude.reply[.ask] = { _ in StandInClaude.card("About 70,000", model: "claude-opus-4-8") }
        let s = session()
        await talk(s)
        s.ask("How big is the army?")
        await settle(s)
        XCTAssertEqual(claude.calls, [.triage, .check, .ask])
        XCTAssertEqual(claude.bodies.map { $0["fallbacks"] != nil }, [false, false, true])
        XCTAssertEqual(s.cards.map(\.headline), ["Rents rose 40%", "About 70,000"], "another model's answer to a question is shown")
    }

    func testADeclinedCheckGivesNoCardAndIsNotPickedAgain() async {
        claude.reply[.triage] = { _ in StandInClaude.claim("Rents doubled.") }
        claude.reply[.check] = { [self] _ in refusal("bio") }
        let s = session()
        await talk(s)
        XCTAssertTrue(s.cards.isEmpty)
        XCTAssertTrue(s.claims.isEmpty, "a tap would be declined too")
        XCTAssertEqual(s.checkedNoCard, ["Rents doubled."])
        XCTAssertNotEqual(s.researchState, .error)
        XCTAssertEqual(s.usageByModel["claude-opus-5-5"]?.input, 10_000, "a declined check is in the cost")
        XCTAssertGreaterThan(s.estimatedCost, 0.03)
    }

    func testDeclinedAttemptsAreInTheCost() {
        let client = ClaudeClient(model: "claude-opus-5-5")
        XCTAssertEqual(client.usage(of: refusal("bio")).cost, 0.04, accuracy: 1e-9)
        XCTAssertEqual(client.usage(of: refusal("cyber")).cost, 0, "declined before writing anything, in a free category")
        XCTAssertGreaterThan(client.usage(of: refusal("cyber", output: 5)).cost, 0.04)
        // Another model answered: both attempts, each at its own model's price.
        var answered = StandInClaude.card("x", model: "claude-opus-4-8")
        answered["content"] = [["type": "fallback", "from": ["model": "claude-opus-5-5"], "to": ["model": "claude-opus-4-8"],
                                "trigger": ["type": "refusal", "category": "bio"]]]
        answered["usage"] = ["input_tokens": 10_000, "output_tokens": 1_000,
                             "iterations": [["type": "message", "model": "claude-opus-5-5", "input_tokens": 10_000, "output_tokens": 0],
                                            ["type": "fallback_message", "model": "claude-opus-4-8", "input_tokens": 10_000, "output_tokens": 1_000]]]
        let u = client.usage(of: answered)
        XCTAssertEqual(u.cost, 0.04 + 0.05 + 0.025, accuracy: 1e-9)
        XCTAssertEqual(u.input, 20_000)
    }

    // MARK: Talk that was being looked at when a call failed

    func testLinesAreReadAgainAfterAFailedLook() async throws {
        claude.reply[.triage] = { _ in throw StandInClaude.offline }
        let s = session()
        await talk(s, "Rents doubled in Toronto")
        XCTAssertEqual(s.researchState, .error)
        claude.reply[.triage] = { _ in StandInClaude.json(#"{"check": false}"#) }
        await talk(s, "And wages did not")
        let task = try XCTUnwrap(((claude.bodies.last?["messages"] as? [[String: Any]])?.first?["content"] as? [[String: Any]])?.last?["text"] as? String)
        XCTAssertTrue(task.contains("Rents doubled in Toronto"), "the lines from the failed look are new again")
        XCTAssertTrue(task.contains("And wages did not"))
        // Looked at now: not a third time.
        await talk(s, "Something else entirely")
        let third = try XCTUnwrap(((claude.bodies.last?["messages"] as? [[String: Any]])?.first?["content"] as? [[String: Any]])?.last?["text"] as? String)
        XCTAssertFalse(third.contains("Rents doubled in Toronto"))
    }

    func testDeclinedLinesAreNotReadAgain() async {
        claude.reply[.triage] = { _ in throw LLMError(kind: .refusal, message: "declined") }
        let s = session()
        await talk(s)
        clock.set(clock.now().addingTimeInterval(40))
        s.tick()
        await settle(s)
        XCTAssertEqual(claude.count(.triage), 1)
    }

    func testAFailedCheckIsListedAndDoesNotUseUpTheLimit() async {
        var n = 0
        claude.reply[.triage] = { _ in n += 1; return StandInClaude.claim("Claim number \(n).") }
        claude.reply[.check] = { _ in throw StandInClaude.offline }
        let s = session(.balanced)
        for _ in 1...3 { await talk(s) }
        XCTAssertEqual(claude.count(.check), 3, "each was tried: a failed one doesn't count")
        XCTAssertEqual(s.claims.map(\.text), ["Claim number 1.", "Claim number 2.", "Claim number 3."])
        XCTAssertTrue(s.claims.allSatisfy { !$0.noAnswer }, "they can be tapped")
        // Back online: two ordinary checks, then the list (the third is kept for something important).
        claude.reply[.check] = { _ in StandInClaude.card("A card") }
        for _ in 1...3 { await talk(s) }
        XCTAssertEqual(s.cards.count, 2)
        XCTAssertEqual(s.claims.last?.text, "Claim number 6.")
    }

    func testEagerLooksAgainAfterAFailedCheck() async {
        claude.reply[.triage] = { _ in StandInClaude.claim("Rents doubled.") }
        claude.reply[.check] = { _ in throw StandInClaude.offline }
        let s = session(.eager)
        await talk(s)
        XCTAssertTrue(s.claims.isEmpty, "Eager has no list")
        claude.reply[.check] = { _ in StandInClaude.card("Rents rose 40%") }
        clock.set(clock.now().addingTimeInterval(40))
        s.tick()   // nothing new was said
        await settle(s)
        XCTAssertEqual(s.cards.map(\.headline), ["Rents rose 40%"])
    }

    // MARK: A session that is continued

    func testAContinuedSessionRemembersItsChecks() async throws {
        var n = 0
        claude.reply[.triage] = { _ in n += 1; return StandInClaude.claim("Claim number \(n).") }
        claude.reply[.check] = { _ in n == 1 ? StandInClaude.card("A card") : StandInClaude.card("") }
        let s = session()
        await talk(s)
        await talk(s)
        XCTAssertEqual(claude.count(.check), 2)
        XCTAssertEqual(s.checkedNoCard, ["Claim number 2."])
        s.close()

        // On this device, and moved to another one.
        let library = dir.appendingPathComponent("other")
        let moved = try SessionFile.decode(try SessionFile(dir: dir).encoded()).install(in: library).dir
        for folder in [dir!, moved] {
            let again = try XCTUnwrap(Session.open(dir: folder, review: true, clock: clock, config: EngineConfig(profile: .mac), tickInterval: nil))
            again.disableMap = true
            XCTAssertEqual(again.checkedNoCard, ["Claim number 2."])
            let before = claude.count(.check)
            await talk(again)
            XCTAssertEqual(claude.count(.check), before, "Balanced's two ordinary checks were used a minute ago")
            XCTAssertEqual(again.claims.count, 1)
            again.close()
        }
    }

    func testAContinuedSessionIsntTidiedAtOnceAndKeepsItsWords() async throws {
        // A rent topic with eight points, saved by a session that started an hour ago.
        var map = ArgumentMap()
        func node(_ id: String, _ parent: String, _ type: NodeType, _ label: String, _ line: Int) -> MapNode {
            MapNode(id: id, parent: parent, type: type, label: label, summary: "", drift: .onTrack, evidence: .none, cardId: "",
                    branchedFrom: "", firstLine: line)
        }
        map.centralQuestion = "Should cities cap rents?"
        map.nodes = [node("root", "", .root, map.centralQuestion, 0), node("t-rent", "root", .thread, "Rent control", 1),
                     node("t-tax", "root", .thread, "Property tax", 9)]
        for (i, w) in ["Supply", "Tenants", "Landlords", "Repairs", "Evictions", "Builders", "Seniors", "Students"].enumerated() {
            map.nodes.append(node("c-\(i)", "t-rent", .claim, "\(w) matter most here", i + 1))
        }
        map.activeTopic = "t-rent"
        let start = clock.now().addingTimeInterval(-3600)
        let lines = (1...14).map { TranscriptLine(n: $0, at: start.addingTimeInterval(Double($0) * 5), text: "Words of line \($0)", source: .mic) }
        let saved = SessionFile(meta: SessionMeta(id: "x", title: "t", createdAt: start, outline: "", proactivity: .off),
                                lines: lines, cards: [], map: map, usage: [:], mapEdits: "")
        let folder = try saved.install(in: dir).dir
        let s = try XCTUnwrap(Session.open(dir: folder, review: true, clock: clock, config: EngineConfig(profile: .mac), tickInterval: nil))
        clock.set(clock.now().addingTimeInterval(1200))   // opened, looked at, then continued

        let same = #"{"route": "continue", "route_topic_id": "t-rent", "topic_summary": "", "ops": []}"#
        claude.reply[.map] = { _ in StandInClaude.json(same) }
        claude.reply[.merge] = { _ in StandInClaude.json(#"{"topic_summary": "", "ops": []}"#) }
        claude.reply[.tidy] = { _ in StandInClaude.json(#"{"central_question": "", "ops": []}"#) }
        await talk(s, "Back to rents")
        XCTAssertEqual(claude.calls, [.map], "no tidy the moment it continues")

        await talk(s, after: 601, "Still on rents")
        XCTAssertEqual(claude.calls, [.map, .map, .merge, .tidy], "ten minutes on, as usual")
        let merge = try XCTUnwrap((((claude.bodies[2]["messages"] as? [[String: Any]])?.first?["content"]) as? [[String: Any]])?.first?["text"] as? String)
        XCTAssertTrue(merge.contains("Words of line 3"), "with what was said before the break")
        XCTAssertFalse(merge.contains("Words of line 10"), "that was about the other topic")
        XCTAssertTrue(merge.contains("Still on rents"))
        s.close()
    }

    // MARK: End while something is still running

    /// What the apps do at End, then the late reply, then a tap on the recap's copy.
    func testALateCheckCantWriteOverTheRecap() async throws {
        let s = session()
        s.addUtterance("Rents doubled and wages did not.", source: .replay)
        s.list("Rents doubled.", important: false, atLine: 1)
        s.list("Wages did not rise.", important: false, atLine: 1)
        s.checkOverride = { _ in try? await Task.sleep(for: .milliseconds(300)); return .card }
        s.checkListed(s.claims[0].id)
        await s.finish(waitForChecks: 0.05)
        let recap = try XCTUnwrap(Session.open(dir: dir, review: true, tickInterval: nil))
        XCTAssertEqual(recap.claims.count, 2, "not checked in time: still there to tap")
        await settle(s)
        XCTAssertEqual(Session.open(dir: dir, tickInterval: nil)?.claims.count, 2, "the late reply saved nothing")
        recap.removeListed(recap.claims[1].id)
        XCTAssertEqual(Session.open(dir: dir, tickInterval: nil)?.claims.map(\.text), ["Rents doubled."])
    }

    func testEndWaitsForACheckThatLandsInTime() async {
        claude.reply[.triage] = { _ in StandInClaude.claim("Rents doubled.") }
        claude.reply[.check] = { _ in try? await Task.sleep(for: .milliseconds(200)); return StandInClaude.card("Rents rose 40%") }
        let s = session()
        s.addUtterance("Rents doubled" + String(repeating: " and so on", count: 20), source: .replay)
        s.tick()
        await s.finish(waitForChecks: 5)
        XCTAssertEqual(Session.open(dir: dir, review: true, tickInterval: nil)?.cards.map(\.headline), ["Rents rose 40%"])
    }

    func testACheckEndDidntWaitForIsListed() async {
        claude.reply[.triage] = { _ in StandInClaude.claim("Rents doubled.") }
        claude.reply[.check] = { _ in try? await Task.sleep(for: .milliseconds(400)); return StandInClaude.card("Rents rose 40%") }
        let s = session()
        s.addUtterance("Rents doubled" + String(repeating: " and so on", count: 20), source: .replay)
        s.tick()
        await s.finish(waitForChecks: 0.15)
        let saved = Session.open(dir: dir, review: true, tickInterval: nil)
        XCTAssertEqual(saved?.claims.map(\.text), ["Rents doubled."])
        XCTAssertEqual(saved?.cards.count, 0)
        await settle(s)
        XCTAssertEqual(Session.open(dir: dir, review: true, tickInterval: nil)?.cards.count, 0)
    }

    func testEndWaitsLongerForAQuestionAndNeverDropsItSilently() async {
        claude.reply[.ask] = { _ in try? await Task.sleep(for: .milliseconds(300)); return StandInClaude.card("About 70,000") }
        let s = session()
        s.addUtterance("Let's talk about the army.", source: .replay)
        s.ask("How big is the army?")
        await s.finish(waitForChecks: 0.05, waitForAnswers: 5)
        XCTAssertEqual(Session.open(dir: dir, tickInterval: nil)?.cards.map(\.headline), ["About 70,000"])
    }

    func testAQuestionThatOutlivesEndSaysSo() async {
        claude.reply[.ask] = { _ in try? await Task.sleep(for: .milliseconds(300)); return StandInClaude.card("About 70,000") }
        let s = session()
        s.addUtterance("Let's talk about the army.", source: .replay)
        for q in ["One?", "Two?", "Three?"] { s.ask(q) }
        await s.finish(waitForAnswers: 0.05)
        let cards = Session.open(dir: dir, tickInterval: nil)?.cards ?? []
        XCTAssertEqual(cards.map(\.question), ["One?", "Two?", "Three?"])
        XCTAssertEqual(Set(cards.map(\.headline)), ["Couldn't finish this one"])
        try? await Task.sleep(for: .milliseconds(500))
        XCTAssertEqual(Session.open(dir: dir, tickInterval: nil)?.cards.count, 3, "the late answers saved nothing")
        XCTAssertEqual(claude.count(.ask), 2, "the one still waiting its turn is never sent")
    }
}
