import Foundation
import XCTest
@testable import Theseus

/// The rules that keep card checks cheap: bridging quiet stretches in the prompt cache, not looking the same
/// claim up twice, and passing on only evidence that came from a real search.
final class CacheKeepAliveTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 1_000_000)
    private func at(_ s: TimeInterval) -> Date { t0.addingTimeInterval(s) }

    func testNothingToKeepBeforeTheFirstCheck() {
        XCTAssertFalse(CacheKeepAlive().isDue(at: t0))
    }

    func testDueJustBeforeTheCacheLapses() {
        var c = CacheKeepAlive()
        c.used(at: t0)
        XCTAssertFalse(c.isDue(at: at(200)))
        XCTAssertTrue(c.isDue(at: at(272)))
        // Gone (a pause, or the Mac slept): refreshing now would pay for a full reload.
        XCTAssertFalse(c.isDue(at: at(301)))
    }

    func testStopsAfterALongQuietStretchAndStartsAgainWithACheck() {
        var c = CacheKeepAlive()
        c.used(at: t0)
        var now: TimeInterval = 0
        for _ in 0..<CacheKeepAlive.maxInARow {
            now += 272
            XCTAssertTrue(c.isDue(at: at(now)))
            c.refreshed(at: at(now))
        }
        XCTAssertFalse(c.isDue(at: at(now + 272)))
        c.used(at: at(now + 280))
        XCTAssertTrue(c.isDue(at: at(now + 280 + 272)))
    }

    func testAFailedRefreshIsNotRepeated() {
        var c = CacheKeepAlive()
        c.used(at: t0)
        c.lost()
        XCTAssertFalse(c.isDue(at: at(272)))
    }
}

final class CheckedClaimsTests: XCTestCase {
    func testTriageSeesClaimsThatGaveNoCard() {
        let task = Prompts.triageTask(newLines: "L9 hi", cards: [], checkedNoCard: ["Rents doubled in 2021."], map: ArgumentMap(), hedge: nil)
        XCTAssertTrue(task.contains("<already_looked_up_without_a_clear_result>\n- Rents doubled in 2021.\n"))
    }

    func testTriageTaskIsUnchangedWithoutThem() {
        let task = Prompts.triageTask(newLines: "L9 hi", cards: [], map: ArgumentMap(), hedge: nil)
        XCTAssertFalse(task.contains("already_looked_up"))
    }
}

final class EvidenceTests: XCTestCase {
    private let searched = [HTTP.normalizeURL("https://pcpsr.org/en/node/963"): "PCPSR poll"]

    func testKeepsOnlyPassagesFromSearchedPages() {
        let json = """
        {"passages":[
          {"url":"https://pcpsr.org/en/node/963/","title":"PCPSR poll","date":"2023-12-13","passage":"72% said the decision was correct."},
          {"url":"https://example.com/made-up","title":"?","date":"","passage":"99% agreed."},
          {"url":"https://pcpsr.org/en/node/963","title":"PCPSR poll","date":"","passage":"  "}]}
        """
        XCTAssertEqual(ClaudeClient.passages(Data(json.utf8), searched: searched).map(\.passage), ["72% said the decision was correct."])
    }

    func testAnUnreadableReplyGivesNone() {
        XCTAssertEqual(ClaudeClient.passages(Data("sorry".utf8), searched: searched), [])
    }

    func testCardTaskCarriesTheEvidence() {
        let p = Evidence.Passage(url: "https://a.org/x", title: "A", date: "2024", passage: "It was 8%.")
        let with = Prompts.proactiveTask(claim: "It was 20%.", cards: [], map: ArgumentMap(), evidence: [p])
        XCTAssertTrue(with.contains("[A](https://a.org/x) 2024\nIt was 8%."))
        // Without any, the card model is told to search, as before.
        let without = Prompts.proactiveTask(claim: "It was 20%.", cards: [], map: ArgumentMap())
        XCTAssertTrue(without.contains("Research it with web_search."))
        XCTAssertFalse(without.contains("search_results"))
    }
}

/// The levels: what is checked without being asked, and what is left for a tap.
final class CardLevelTests: XCTestCase {
    func testWhatEachLevelChecksOnItsOwn() {
        for important in [true, false] {
            XCTAssertFalse(Proactivity.off.checksNow(important: important, recentChecks: 0))
            XCTAssertFalse(Proactivity.quiet.checksNow(important: important, recentChecks: 0))
            XCTAssertTrue(Proactivity.eager.checksNow(important: important, recentChecks: 50))
            XCTAssertTrue(Proactivity.balanced.checksNow(important: important, recentChecks: 1))
            XCTAssertFalse(Proactivity.balanced.checksNow(important: important, recentChecks: 3))
        }
        // The third check in 10 minutes is kept for something disputed or important.
        XCTAssertTrue(Proactivity.balanced.checksNow(important: true, recentChecks: 2))
        XCTAssertFalse(Proactivity.balanced.checksNow(important: false, recentChecks: 2))
        XCTAssertEqual(Proactivity.balancedChecksPer10Min * 6, 18)
    }

    func testOnlyQuietAndBalancedListClaims() {
        XCTAssertEqual(Proactivity.allCases.filter(\.listsClaims), [.quiet, .balanced])
    }

    private let day = Date(timeIntervalSince1970: 1_790_000_000)

    func testEagersTriageIsntAskedToRankOrName() {
        let plain = Prompts.triageSystem(outline: "", listing: false, date: day), listing = Prompts.triageSystem(outline: "", listing: true, date: day)
        for field in ["\npriority:", "\nlabel:"] {
            XCTAssertFalse(plain.contains(field))
            XCTAssertTrue(listing.contains(field))
        }
        XCTAssertEqual(Prompts.triageSchema(listing: false)["required"] as? [String], ["check", "claim", "map_node_id"])
        XCTAssertEqual(Set((Prompts.triageSchema(listing: true)["properties"] as? [String: Any] ?? [:]).keys),
                       ["check", "claim", "priority", "map_node_id", "label"])
    }

    func testARequestIsTheSameBytesEveryTime() throws {
        // Rebuilt from scratch each time, as a fresh dictionary can order its keys differently.
        let sent = try (0..<50).map { _ -> Data in
            let schema = try JSONSerialization.jsonObject(with: JSONSerialization.data(withJSONObject: Prompts.triageSchema(listing: true)))
            return try RequestJSON.data(["model": "m", "max_tokens": 1, "schema": schema])
        }
        XCTAssertEqual(Set(sent).count, 1, "a changing key order would make every triage call miss the prompt cache")
    }

    func testCardFieldsAreSentInOrderWithSourcesLast() throws {
        let sent = String(decoding: try RequestJSON.data(["tools": [Prompts.showCardsTool]]), as: UTF8.self)
        let places = try ["kind", "about", "headline", "detail", "verdict", "confidence", "map_node_id", "sources"].map {
            try XCTUnwrap(sent.range(of: "\"\($0)\":{"), $0).lowerBound
        }
        XCTAssertEqual(places, places.sorted())
    }

    func testARequestKeepsItsValues() throws {
        let body: [String: Any] = ["text": "a \"quote\"\nand / é 🙂", "yes": true, "n": 3, "d": 0.5, "none": NSNull(),
                                   "list": [1, "two", ["k": false]] as [Any], "tool": Prompts.showCardsTool,
                                   "map": Prompts.mapEditSchema(reasoning: true)]
        let back = try JSONSerialization.jsonObject(with: RequestJSON.data(body)) as? NSDictionary
        XCTAssertEqual(back, body as NSDictionary)
    }

    func testTriageSeesListedClaims() {
        let task = Prompts.triageTask(newLines: "L9 hi", cards: [], listed: ["Rents doubled in 2021."], map: ArgumentMap(), hedge: nil)
        XCTAssertTrue(task.contains("<already_noted_for_later>\n- Rents doubled in 2021.\n"))
        XCTAssertFalse(Prompts.triageTask(newLines: "L9 hi", cards: [], map: ArgumentMap(), hedge: nil).contains("already_noted"))
    }

    func testATappedClaimSaysWhereItCameFrom() {
        let tapped = Prompts.proactiveTask(claim: "It was 20%.", fromLine: 12, cards: [], map: ArgumentMap())
        XCTAssertTrue(tapped.contains("flagged this from around line L12 of the conversation"))
        let own = Prompts.proactiveTask(claim: "It was 20%.", cards: [], map: ArgumentMap())
        XCTAssertTrue(own.contains("flagged this from the latest part of the conversation"))
    }
}

/// The list of unchecked claims: tapping one, what comes of it, and keeping the list with the session.
@MainActor
final class ListedClaimTests: XCTestCase {
    private var dir: URL!

    override func setUp() async throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("theseus-claims-\(UUID().uuidString)")
    }
    override func tearDown() async throws { try? FileManager.default.removeItem(at: dir) }

    private func session(_ claims: [String]) -> Session {
        let s = Session.create(title: "t", dir: dir, clock: ManualClock())
        for (i, c) in claims.enumerated() { s.list(c, important: false, atLine: i + 1) }
        return s
    }

    private func settle(_ s: Session) async {
        for _ in 0..<200 where s.isBusy { try? await Task.sleep(for: .milliseconds(5)) }
        XCTAssertFalse(s.isBusy)
    }

    func testACardTakesTheClaimOffTheList() async {
        let s = session(["a", "b"])
        s.checkOverride = { _ in .card }
        s.checkListed(s.claims[0].id)
        XCTAssertTrue(s.isBusy)
        await settle(s)
        XCTAssertEqual(s.claims.map(\.text), ["b"])
    }

    func testNoClearAnswerStaysAndIsntCheckedAgain() async {
        let s = session(["a"])
        var calls = 0
        s.checkOverride = { _ in calls += 1; return .noCard }
        s.checkListed(s.claims[0].id)
        await settle(s)
        XCTAssertTrue(s.claims[0].noAnswer)
        s.checkListed(s.claims[0].id)
        XCTAssertFalse(s.isBusy)
        XCTAssertEqual(calls, 1)
        s.removeListed(s.claims[0].id)
        XCTAssertTrue(s.claims.isEmpty)
    }

    func testAnUnfinishedCheckCanBeTappedAgain() async {
        let s = session(["a"])
        s.checkOverride = { _ in .unfinished }
        s.checkListed(s.claims[0].id)
        await settle(s)
        XCTAssertFalse(s.claims[0].noAnswer)
        XCTAssertNotNil(s.lastError)
    }

    func testManyTapsAreCheckedTwoAtATimeAndAllFinish() async {
        let s = session(["a", "b", "c", "d", "e"])
        var running = 0, most = 0, done = 0
        s.checkOverride = { _ in
            running += 1; most = max(most, running)
            try? await Task.sleep(for: .milliseconds(10))
            running -= 1; done += 1
            return .card
        }
        for c in s.claims { s.checkListed(c.id); s.checkListed(c.id) }
        await settle(s)
        XCTAssertEqual(done, 5)
        XCTAssertEqual(most, Session.maxListedInFlight)
        XCTAssertTrue(s.claims.isEmpty)
    }

    func testTheListShowsTheShortWordingAndChecksTheFullOne() async {
        let s = session([])
        s.list("Was the unemployment rate under 4% in 2019?", label: " Unemployment was under 4% in 2019 ", important: true, atLine: 3)
        s.list("Rents doubled.", label: "", important: false, atLine: 4)
        XCTAssertEqual(s.claims.map(\.label), ["Unemployment was under 4% in 2019", "Rents doubled."])
        var asked = ""
        s.checkOverride = { asked = $0; return .card }
        s.checkListed(s.claims[0].id)
        await settle(s)
        XCTAssertEqual(asked, "Was the unemployment rate under 4% in 2019?")
    }

    func testTheListIsSavedWithTheSession() throws {
        let s = session(["a", "b"])
        XCTAssertEqual(Session.open(dir: dir)?.claims.map(\.text), ["a", "b"])
        s.addUtterance("Hello there.", source: .replay)
        let shared = try SessionFile.decode(try SessionFile(dir: dir).encoded())
        XCTAssertEqual(shared.claims?.count, 2)
    }
}
