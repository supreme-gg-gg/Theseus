import Foundation
import XCTest
@testable import Theseus

/// The accuracy rules in `Session.cards(from:origin:question:at:)`.
final class CardRulesTests: XCTestCase {
    private let searched = "https://stats.example.org/report"

    private func result(_ cards: [[String: Any]], searched urls: [String]? = nil, finished: Bool = true) -> ResearchResult {
        let json = try! JSONSerialization.data(withJSONObject: ["cards": cards])
        let found = Dictionary(uniqueKeysWithValues: (urls ?? [searched]).map { (HTTP.normalizeURL($0), "Title") })
        return ResearchResult(cardsJSON: json, searchedURLs: found, usage: Usage(), finished: finished, model: "claude-opus-5-5")
    }

    private func card(verdict: String = "supported", confidence: String = "high", detail: String = "Official figures, 2024.",
                      sources: [String]? = nil, node: String = "") -> [String: Any] {
        ["kind": "fact_check", "about": "the claim", "headline": "Closer to 8%", "detail": detail, "verdict": verdict,
         "confidence": confidence, "map_node_id": node,
         "sources": (sources ?? [searched]).map { ["title": "Report", "url": $0] }]
    }

    private func cards(_ res: ResearchResult, _ origin: CardOrigin) -> (cards: [Card], dropped: [CardDrop]) {
        Session.cards(from: res, origin: origin, question: origin == .direct ? "What is it?" : nil, at: Date())
    }

    func testSourceFromSearchIsKept() {
        let made = cards(result([card()]), .proactive).cards
        XCTAssertEqual(made.count, 1)
        XCTAssertEqual(made.first?.sources.map(\.url), [searched])
        XCTAssertEqual(made.first?.confidence, .high)
    }

    func testSearchedURLMatchesAfterNormalizing() {
        let made = cards(result([card(sources: [searched + "/#section"])]), .proactive).cards
        XCTAssertEqual(made.first?.sources.count, 1)
    }

    func testSourceNotFromSearchIsDropped() {
        let made = cards(result([card(sources: [searched, "https://made-up.example.com/page"])]), .proactive).cards
        XCTAssertEqual(made.first?.sources.map(\.url), [searched])
        XCTAssertTrue(made.first?.sources.allSatisfy(\.fromSearch) ?? false)
    }

    func testUnprompted_noSearchedSource_isDropped() {
        let out = cards(result([card(sources: ["https://made-up.example.com/page"])]), .proactive)
        XCTAssertTrue(out.cards.isEmpty)
        XCTAssertEqual(out.dropped, [.noSource])
    }

    func testAnswer_noSearchedSource_showsAsLowConfidence() {
        let made = cards(result([card(sources: [])]), .direct).cards
        XCTAssertEqual(made.count, 1)
        XCTAssertEqual(made.first?.confidence, .low)
    }

    func testAnswerWithoutASearchSaysSo() {
        func res(_ confidence: String, searches: Int = 0) -> ResearchResult {
            var r = result([card(verdict: "n/a", confidence: confidence, sources: [], node: "c-rent")], searched: [])
            r.usage.searches = searches
            return r
        }
        let sure = cards(res("high"), .direct).cards.first
        XCTAssertEqual(sure?.unsearched, true)
        XCTAssertEqual(sure?.confidence, .low, "no source, so never confident")
        XCTAssertNil(sure?.mapNodeId, "the map's badges mean researched")
        XCTAssertNil(cards(res("medium"), .direct).cards.first?.unsearched, "not sure, so it's marked as not verified")
        XCTAssertNil(cards(res("high", searches: 1), .direct).cards.first?.unsearched, "it searched and found no source")
        XCTAssertEqual(cards(res("high"), .proactive).dropped, [.noSource], "unprompted cards are always researched")
    }

    func testUnprompted_lowConfidence_isDropped() {
        XCTAssertEqual(cards(result([card(confidence: "low")]), .proactive).dropped, [.lowConfidence])
    }

    func testUnprompted_emptyDetail_isDropped() {
        XCTAssertEqual(cards(result([card(detail: "  ")]), .proactive).dropped, [.noDetail])
    }

    func testUnprompted_disputedNeedsHighConfidence() {
        XCTAssertEqual(cards(result([card(verdict: "disputed", confidence: "medium")]), .proactive).dropped, [.weakDispute])
        XCTAssertEqual(cards(result([card(verdict: "disputed", confidence: "high")]), .proactive).cards.count, 1)
        // A direct answer may still dispute with medium confidence: someone asked.
        XCTAssertEqual(cards(result([card(verdict: "disputed", confidence: "medium")]), .direct).cards.count, 1)
    }

    func testAtMostThreeSources() {
        let urls = (1...5).map { "https://stats.example.org/\($0)" }
        let made = cards(result([card(sources: urls)], searched: urls), .proactive).cards
        XCTAssertEqual(made.first?.sources.count, 3)
    }

    func testMapNodeIdComesFromTheCard() {
        XCTAssertEqual(cards(result([card(node: "c-rent")]), .proactive).cards.first?.mapNodeId, "c-rent")
        XCTAssertNil(cards(result([card(node: "")]), .proactive).cards.first?.mapNodeId)
    }

    func testNoAnswerCardSaysWhy() {
        let unfinished = Session.noAnswerCard(question: "Q?", finished: false, searched: true, at: Date())
        XCTAssertEqual(unfinished.headline, "Couldn't finish this one")
        let noSearch = Session.noAnswerCard(question: "Q?", finished: true, searched: false, at: Date())
        XCTAssertFalse(noSearch.detail.contains("searched"))
        let searched = Session.noAnswerCard(question: "Q?", finished: true, searched: true, at: Date())
        XCTAssertTrue(searched.detail.contains("searched"))
    }

    @MainActor func testTheListTakesAClaimOnce() {
        let old = "Israel's Gaza war has the highest military death toll since 1973"
        XCTAssertTrue(ListedClaim.repeats("Gaza war has highest Israeli military toll since 1973", old))
        XCTAssertTrue(ListedClaim.repeats("Area C covers a large share of the West Bank", "Area C covers much of the West Bank under Israeli control"))
        XCTAssertFalse(ListedClaim.repeats("Unemployment fell under Obama", "Unemployment fell under Trump"), "another name is another claim")
        XCTAssertFalse(ListedClaim.repeats("Israelis now see Oslo peace process as a sham", "Israelis now see the peace process as a sham"))
        XCTAssertFalse(ListedClaim.repeats("Unemployment rate", "the unemployment rate in Spain in 2012"), "too short to go by")
        XCTAssertTrue(ListedClaim.repeats("Unemployment rate", "The unemployment rate"))
        XCTAssertFalse(ListedClaim.repeats("Gaza war has highest Israeli military toll since 1967", old), "another number is another claim")
        XCTAssertFalse(ListedClaim.repeats("PLO founded 1964 aimed at Israel's non-existence", "PLO was founded in 1964"), "it says more")
        XCTAssertFalse(ListedClaim.repeats("Bahrain and Oman signed the Abraham Accords", "Saudi Arabia was near joining Abraham Accords"))

        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let s = Session.create(title: "t", dir: dir, clock: SystemClock(), tickInterval: nil)
        XCTAssertTrue(s.list("Did Bahrain recall its ambassador?", label: "Bahrain pulled its ambassador out of Israel", important: false, atLine: 1))
        XCTAssertFalse(s.list("Has Bahrain withdrawn its ambassador?", label: "Bahrain pulled its ambassador to Israel", important: true, atLine: 2))
        XCTAssertEqual(s.claims.count, 1)
    }
}
