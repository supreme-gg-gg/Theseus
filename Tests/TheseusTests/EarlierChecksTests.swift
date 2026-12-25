import Foundation
import XCTest
@testable import Theseus

/// Help from a project's earlier sessions while people talk: a card that settled a claim, and questions left open.
@MainActor
final class EarlierChecksTests: SessionTestCase {
    private var library: URL!
    private var project: Project!
    private let claim = "Lisbon removed half its tram lines in the 1990s"

    override func setUp() async throws {
        try await super.setUp()
        library = FileManager.default.temporaryDirectory.appendingPathComponent("earlier-tests-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: library, withIntermediateDirectories: true)
        Session.libraryOverride = library
        dir = library.appendingPathComponent("today")
        project = try XCTUnwrap(Project.create(name: "Night Shift", podcast: true))
        let start = Date(timeIntervalSince1970: 1_780_000_000)
        func node(_ id: String, _ parent: String, _ type: NodeType, _ label: String, _ line: Int) -> MapNode {
            MapNode(id: id, parent: parent, type: type, label: label, summary: "", drift: .onTrack, evidence: .none, cardId: "", branchedFrom: "", firstLine: line)
        }
        var map = ArgumentMap()
        map.nodes = [node("root", "", .root, "Trams", 0), node("t-main", "root", .thread, "Trams", 1), node("q-1", "t-main", .question, "Who paid for the tram stops?", 2)]
        let file = SessionFile(meta: SessionMeta(id: "two", title: "Episode 2: Trams", createdAt: start, outline: "", proactivity: .balanced, speakerNames: ["Speaker 1": "Ben"]),
                               lines: [TranscriptLine(n: 1, at: start, text: "The tram lines went in the 1990s.", source: .mic, speaker: "Speaker 1"),
                                       TranscriptLine(n: 2, at: start.addingTimeInterval(30), text: "I never found out who paid for the stops.", source: .mic, speaker: "Speaker 1")],
                               cards: [card(claim)], map: map, usage: [:], mapEdits: "")
        Project.put(sessionAt: try file.install().dir, in: project.id)
        claude.reply[.check] = { _ in StandInClaude.card("Half of the lines went by 1997") }
    }

    override func tearDown() async throws {
        Session.libraryOverride = nil
        try? FileManager.default.removeItem(at: library)
        try await super.tearDown()
    }

    private func card(_ about: String, detail: String = "By 1997, in the 1990s, 12 of 24 were gone.", kind: CardKind = .factCheck, confidence: Confidence = .high) -> Card {
        Card(id: "c-1", createdAt: Date(timeIntervalSince1970: 1_780_000_300), origin: .proactive, kind: kind, about: about, headline: "Yes: half the network closed",
             detail: detail, verdict: .supported, confidence: confidence, sources: [CardSource(title: "Report", url: "https://example.org", fromSearch: true)], mapNodeId: "t-main")
    }
    private func pick(_ claim: String) {
        claude.reply[.triage] = { _ in StandInClaude.json(#"{"check": true, "claim": "\#(claim)", "priority": "high", "map_node_id": "", "label": "\#(claim)", "earlier": ""}"#) }
    }
    private func today(_ level: Proactivity = .balanced, inProject: Bool = true) -> Session {
        let s = session(level)
        if inProject { Project.put(sessionAt: s.dir, in: project.id) }
        return s
    }

    // MARK: The rule

    func testOnlyWhatIsOverIsSettled() {
        let now = Date(timeIntervalSince1970: 1_790_000_000)   // 2026
        func settled(_ label: String, _ claim: String = "", _ l: SessionLanguage = .english) -> Bool { EarlierCheck.isSettled(label, claim, in: l, now: now) }
        XCTAssertTrue(settled(claim))
        XCTAssertTrue(settled("The council closed Mill Road", "Did the council close Mill Road to cars in 2019?"))
        XCTAssertTrue(settled("The city dropped its tram plan in 2009", "Did the city drop its tram plan in 2009?"))
        XCTAssertFalse(settled("The council closed Mill Road"), "no year, so it can't be told")
        XCTAssertFalse(settled("The war cabinet includes opposition politicians", "A war cabinet formed in 2023 includes opposition politicians"))
        XCTAssertFalse(settled("Rents doubled since 2015"))
        XCTAssertFalse(settled("The council closed Mill Road", "As of January 2024, the council closed Mill Road"))
        XCTAssertFalse(settled("The council closed Mill Road in 2026"), "this year isn't over")
        XCTAssertFalse(settled("The charge cut traffic in 2003"), "“cut” may be one of today")
        XCTAssertFalse(settled("里斯本在1990年代拆除了一半的电车线路", "", .chinese), "can't be told, so it is checked again")
    }

    func testACardAnswersOnlyTheSameClaim() {
        func answers(_ c: Card, _ label: String, _ full: String = "") -> Bool { EarlierCheck.answers(c, label, full) }
        XCTAssertTrue(answers(card(claim), claim, "Did Lisbon remove half its tram lines in the 1990s?"))
        XCTAssertTrue(answers(card("The city dropped its tram plan in 2009", detail: "The city dropped the plan after spending sixty million dollars on it."),
                              "The city dropped its tram plan in 2009", "Did the city drop its tram plan in 2009?"))
        XCTAssertFalse(answers(card(claim), "Lisbon opened half its tram lines in the 1990s"), "one word is enough to say something else")
        XCTAssertFalse(answers(card(claim), "Porto removed half its tram lines in the 1990s"))
        XCTAssertFalse(answers(card(claim), "Lisbon never removed half its tram lines in the 1990s"))
        XCTAssertFalse(answers(card(claim), claim, "Did Lisbon remove half its tram lines in 1985?"), "another year")
        XCTAssertFalse(answers(card(claim, confidence: .medium), claim))
        XCTAssertFalse(answers(card(claim, kind: .news), claim))
    }

    // MARK: While someone talks

    func testASettledClaimOffersTheEarlierCardAndCheckAgainLooksItUp() async throws {
        pick(claim)
        let s = today()
        await talk(s, "Lisbon removed half its tram lines in the nineties")
        XCTAssertEqual(claude.calls, [.triage], "nothing was looked up")
        let listed = try XCTUnwrap(s.claims.first), earlier = try XCTUnwrap(listed.earlier)
        XCTAssertEqual([earlier.session, earlier.card, earlier.headline], ["two", "c-1", "Yes: half the network closed"])
        XCTAssertTrue(s.cards.isEmpty)
        XCTAssertTrue(s.recap.checked.isEmpty, "it wasn't checked in this session")
        // Said again: once is enough.
        await talk(s, "Half of them, in the nineties")
        XCTAssertEqual(claude.count(.check), 0)
        XCTAssertEqual(s.claims.count, 1)
        // It is saved with the session.
        XCTAssertEqual(Files.readJSON(s.dir.appendingPathComponent("claims.json"), as: [ListedClaim].self)?.first?.earlier, earlier)

        s.checkListed(listed.id)
        await settle(s)
        XCTAssertEqual(claude.count(.check), 1)
        XCTAssertEqual(s.cards.map(\.headline), ["Half of the lines went by 1997"])
        XCTAssertTrue(s.claims.isEmpty)
    }

    func testOtherwiseItIsCheckedAsAlways() async {
        pick("Lisbon has half its tram lines from the 1990s")
        let now = today()
        await talk(now, "Lisbon has half its lines from the nineties")
        XCTAssertEqual(claude.calls, [.triage, .check], "about today")
        pick(claim)
        dir = library.appendingPathComponent("alone")
        let alone = today(inProject: false)
        await talk(alone, "Lisbon removed half its tram lines in the nineties")
        XCTAssertEqual(claude.calls.suffix(2), [.triage, .check], "in no project")
        dir = library.appendingPathComponent("later")
        project.remember("two", false)
        project.save()
        let later = today()
        await talk(later, "Lisbon removed half its tram lines in the nineties")
        XCTAssertEqual(claude.calls.suffix(2), [.triage, .check], "that episode is left out of memory")
    }

    func testOnQuietNothingEarlierShows() async {
        pick(claim)
        let s = today(.quiet)
        await talk(s, "Lisbon removed half its tram lines in the nineties")
        XCTAssertEqual(s.claims.map(\.label), [claim])
        XCTAssertNil(s.claims.first?.earlier)
    }

    /// A session in a project makes the same calls as one in none, and nothing of an earlier one is in the triage's or the check's prompt.
    func testALiveSessionMakesNoExtraCalls() async {
        let said = ["Rents rose by a tenth this year", "Buses are full by eight", "Lisbon removed half its tram lines in the nineties", "Nobody uses the park"]
        func run(_ folder: String, inProject: Bool) async -> [StandInClaude.Call] {
            dir = library.appendingPathComponent(folder)
            let before = claude.calls.count, s = today(.eager, inProject: inProject)
            for (i, line) in said.enumerated() {
                pick(i == 2 ? claim : "\(line), says speaker \(i)")
                await talk(s, line)
            }
            XCTAssertFalse(claude.bodies[before...].contains { "\($0)".contains("half the network closed") })
            return Array(claude.calls[before...])
        }
        let alone = await run("alone", inProject: false), together = await run("together", inProject: true)
        XCTAssertEqual(alone.filter { $0 == .triage }.count, 4)
        XCTAssertEqual(alone.filter { $0 == .check }.count, 4)
        XCTAssertEqual(together.filter { $0 == .triage }.count, 4)
        XCTAssertEqual(together.filter { $0 == .check }.count, 3, "one less, for the claim that was settled")
        XCTAssertEqual(together.count, alone.count - 1)
    }

    // MARK: Left open

    func testQuestionsLeftOpenAreOfferedAndKnownAgainOnTheMap() async throws {
        let open = await LeftOpen.all(in: project.id, before: "today")
        XCTAssertEqual(open.map(\.question), ["Who paid for the tram stops?"])
        XCTAssertEqual(open.first?.entry.episodeAndDay.hasPrefix("Ep 2 · "), true)
        XCTAssertEqual(open.first?.said.words, "I never found out who paid for the stops.")
        let itself = await LeftOpen.all(in: project.id, before: "two")
        XCTAssertTrue(itself.isEmpty, "not its own")

        func map(_ label: String) -> ArgumentMap {
            var m = ArgumentMap()
            m.nodes = [MapNode(id: "root", parent: "", type: .root, label: "", summary: "", drift: .onTrack, evidence: .none, cardId: "", branchedFrom: "", firstLine: 0),
                       MapNode(id: "t-outline-2", parent: "root", type: .thread, label: label, summary: "", drift: .onTrack, evidence: .none, cardId: "", branchedFrom: "", firstLine: 0)]
            return m
        }
        let outline = "Welcome\n- Who paid for the tram stops?"
        XCTAssertEqual(AlsoIn.pickedUp(in: map("Who paid for the tram stops?"), outline: outline, questions: open)["t-outline-2"]?.sessions.map(\.name), ["Ep 2"])
        XCTAssertEqual(AlsoIn.pickedUp(in: map("Who paid for the stops"), outline: outline, questions: open).count, 1, "its label was shortened")
        XCTAssertTrue(AlsoIn.pickedUp(in: map("Night buses"), outline: outline, questions: open).isEmpty)
        XCTAssertTrue(AlsoIn.pickedUp(in: map("Who paid for the tram stops?"), outline: "Welcome\n- Who paid for the tram?", questions: open).isEmpty, "only word for word")

        project.remember("two", topic: "t-main", false)
        project.save()
        let without = await LeftOpen.all(in: project.id, before: "today")
        XCTAssertTrue(without.isEmpty, "its topic is left out of memory")
    }
}
