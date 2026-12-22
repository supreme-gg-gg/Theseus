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
}
