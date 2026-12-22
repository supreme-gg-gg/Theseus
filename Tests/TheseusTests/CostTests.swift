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
