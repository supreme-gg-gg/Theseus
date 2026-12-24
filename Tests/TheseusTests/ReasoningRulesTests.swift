import Foundation
import XCTest
@testable import Theseus

/// The rules in `ReasoningRules`: what the code refuses to show, whatever the model says.
final class ReasoningRulesTests: XCTestCase {
    private func lines(_ said: [(String?, String)]) -> [TranscriptLine] {
        said.enumerated().map { TranscriptLine(n: $0.offset + 1, at: Date(), text: $0.element.1, source: .replay, speaker: $0.element.0) }
    }

    private lazy var talk = lines([
        ("Speaker 1", "Crime fell the year after the law passed, so, um, the law’s what did it."),
        ("Speaker 2", "I do not think the law did anything."),
        ("Speaker 1", "Voters should decide this."),
        ("Speaker 2", "I agree voters should have no say here."),
        ("Speaker 1", "Voters must have no say in this at all."),
    ])

    private func dto(_ change: (inout ReasoningNoteDTO) -> Void = { _ in }) -> ReasoningNoteDTO {
        var d = ReasoningNoteDTO(show: true, kind: "fallacy", fallacy: "correlation as causation",
                                 headline: "Assumes the drop was caused by the law", detail: "Other things may have changed that year.",
                                 quote: "Crime fell the year after the law passed", line: 1, other_quote: "", other_line: 0,
                                 hinges_on_misheard_word: false, confidence: "high", map_node_id: "c-law")
        change(&d)
        return d
    }

    private func note(_ d: ReasoningNoteDTO, _ l: [TranscriptLine]? = nil, names: [String: String] = [:],
                      existing: [ReasoningNote] = []) -> ReasoningNote? {
        if case .note(let n) = ReasoningRules.note(from: d, lines: l ?? talk, names: names, existing: existing, at: Date()) { return n }
        return nil
    }

    func testGoodNoteIsKept() {
        let n = note(dto())
        XCTAssertEqual(n?.line, 1)
        XCTAssertEqual(n?.speaker, "Speaker 1")
        XCTAssertEqual(n?.mapNodeId, "c-law")
        XCTAssertEqual(n?.kicker, "Reasoning · Correlation as causation")
    }

    func testNeedsAYesAndMoreThanLowConfidence() {
        XCTAssertEqual(note(dto())?.confidence, .high)
        XCTAssertEqual(note(dto { $0.confidence = "medium" })?.confidence, .medium)
        XCTAssertNil(note(dto { $0.confidence = "low" }))
        XCTAssertNil(note(dto { $0.confidence = "medium"; $0.quote = "Crime dropped because of the law" }), "the other rules still apply")
        XCTAssertNil(note(dto { $0.confidence = nil }))
        XCTAssertNil(note(dto { $0.show = false }))
        XCTAssertNil(note(dto { $0.detail = " " }))
        XCTAssertNil(note(dto { $0.hinges_on_misheard_word = true }))
    }

    func testReviewerAlwaysGivesAReason() throws {
        XCTAssertTrue((Prompts.reasoningSchema["required"] as! [String]).contains("reason"))
        XCTAssertNotNil((Prompts.reasoningSchema["properties"] as! [String: Any])["reason"])
        let no = try JSONDecoder().decode(ReasoningNoteDTO.self, from: Data(#"{"show":false,"reason":"Only an opinion."}"#.utf8))
        XCTAssertEqual(no.reason, "Only an opinion.")
        XCTAssertEqual(ReasoningRules.note(from: no, lines: talk, existing: [], at: Date()), .dropped("the reviewer said no"))
        let unsure = ReasoningRules.note(from: dto { $0.confidence = "low" }, lines: talk, existing: [], at: Date())
        XCTAssertEqual(unsure, .dropped("low confidence: “Assumes the drop was caused by the law”"))
    }

    // MARK: Quotes

    func testQuoteIgnoresCasePunctuationAndFillers() {
        XCTAssertNotNil(note(dto { $0.quote = "“crime fell, the year after the LAW passed, so the law's what did it”" }))
        XCTAssertNotNil(note(dto { $0.quote = "Crime fell … the law's what did it" }))
    }

    func testQuoteMustBeWhatWasSaid() {
        XCTAssertNil(note(dto { $0.quote = "Crime dropped because of the law" }))
        XCTAssertNil(note(dto { $0.quote = "I do think the law did anything" }), "a dropped 'not' is a misquote")
        XCTAssertNil(note(dto { $0.quote = "the law" }), "too short to mean anything")
        XCTAssertNil(note(dto { $0.quote = "" }))
    }

    func testLineComesFromTheQuote() {
        XCTAssertEqual(note(dto { $0.line = 4 })?.line, 1)
    }

    func testQuoteMayRunOverLinesOfOneSpeakerOnly() {
        let l = lines([("A", "So if rents go up"), ("A", "people will leave the city"), ("B", "and never come back")])
        XCTAssertEqual(note(dto { $0.quote = "rents go up people will leave" }, l)?.line, 1)
        XCTAssertNil(note(dto { $0.quote = "leave the city and never come back" }, l))
        XCTAssertNil(note(dto { $0.quote = "rents go up people will leave" }, lines([(nil, "So if rents go up"), (nil, "people will leave")])))
    }

    // MARK: Contradictions

    private func conflict(_ a: String, _ b: String) -> ReasoningNoteDTO {
        dto { $0.kind = "contradiction"; $0.fallacy = ""; $0.quote = a; $0.line = 0; $0.other_quote = b }
    }

    func testContradictionNeedsTheSameSpeaker() {
        let n = note(conflict("Voters must have no say in this at all", "Voters should decide this"))
        XCTAssertEqual(n?.line, 5)
        XCTAssertEqual(n?.otherLine, 3)
        XCTAssertNil(note(conflict("I agree voters should have no say here", "Voters should decide this")), "two people disagreeing")
    }

    func testContradictionNeedsLabelsAndTwoRealQuotes() {
        let unlabelled = lines(talk.map { (nil, $0.text) })
        XCTAssertNil(note(conflict("Voters must have no say in this at all", "Voters should decide this"), unlabelled))
        XCTAssertNil(note(conflict("Voters must have no say in this at all", "")))
        XCTAssertNil(note(conflict("Voters must have no say in this at all", "Voters know best about this")))
        XCTAssertNil(note(conflict("Voters must have no say in this at all", "must have no say in this")), "the same line twice")
    }

    /// A continued session numbers its voices on, so one person can have two labels.
    func testLabelsGivenTheSameNameAreOneSpeaker() {
        let l = lines([("Speaker 1", "Voters should decide this."), ("Speaker 6", "Voters must have no say in this at all.")])
        let d = conflict("Voters must have no say in this at all", "Voters should decide this")
        let n = note(d, l, names: ["Speaker 1": "Ana", "Speaker 6": "ana"])
        XCTAssertEqual(n?.otherLine, 1)
        XCTAssertEqual(n?.speaker, "Speaker 6", "the note keeps the raw label")
    }

    func testLabelsWithoutTheSameNameAreDifferentSpeakers() {
        let l = lines([("Speaker 1", "Voters should decide this."), ("Speaker 6", "Voters must have no say in this at all.")])
        let d = conflict("Voters must have no say in this at all", "Voters should decide this")
        XCTAssertNil(note(d, l), "neither named")
        XCTAssertNil(note(d, l, names: ["Speaker 1": "Ana", "Speaker 6": "Ben"]))
        XCTAssertNil(note(d, l, names: ["Speaker 1": "Ana"]), "only one named")
        XCTAssertNil(note(d, l, names: ["Speaker 6": "Ana"]), "only one named")
        let names = ["Speaker 1": "Ana", "Speaker 6": "Ana"]
        XCTAssertNil(note(d, lines([(nil, l[0].text), ("Speaker 6", l[1].text)]), names: names), "the earlier line has no label")
        XCTAssertNil(note(d, lines([("Speaker 1", l[0].text), (nil, l[1].text)]), names: names), "the later line has no label")
        XCTAssertNil(note(d, lines([(nil, l[0].text), (nil, l[1].text)]), names: names), "no labels")
    }

    // MARK: Numbers

    private func sum(_ quote: String, _ said: [String]) -> ReasoningNote? {
        note(dto { $0.kind = "arithmetic"; $0.fallacy = ""; $0.quote = quote }, lines(said.map { ("A", $0) }))
    }

    func testSumThatIsClearIsKept() {
        XCTAssertNotNil(sum("120 said yes and 110 said no out of 200", ["Out of everyone, 120 said yes and 110 said no out of 200."]))
    }

    func testSumOnOneEasilyMisheardNumberIsDropped() {
        XCTAssertNil(sum("we had 100 and spent 15 so 50 is left", ["we had 100 and spent 15 so 50 is left"]))
        XCTAssertNotNil(sum("we had 100 and spent 70 so 45 is left",
                            ["we spent 70 of it", "we had 100 and spent 70 so 45 is left"]), "said twice")
        XCTAssertNotNil(sum("fifty five plus twenty two is ninety nine", ["fifty five plus twenty two is ninety nine"]))
    }

    func testSumNeedsTwoNumbers() {
        XCTAssertNil(sum("that leaves 200 people with nothing", ["that leaves 200 people with nothing"]))
    }

    // MARK: Repeats

    func testSamePointIsNotedOnce() {
        let first = note(dto())!
        XCTAssertNil(note(dto { $0.headline = "Another way to put it"; $0.map_node_id = "" }, existing: [first]), "same words")
        XCTAssertNil(note(dto { $0.quote = "the law’s what did it"; $0.headline = "Drop assumed to come from the law" }, existing: [first]), "same node and fallacy")
        var dismissed = first
        dismissed.dismissed = true
        XCTAssertNil(note(dto(), existing: [dismissed]), "waved away, so it stays away")
        XCTAssertNotNil(note(conflict("Voters must have no say in this at all", "Voters should decide this"), existing: [first]))
    }

    // MARK: Map step, badges and saving

    func testMapStepAsksForAFlagOnlyWhenOn() throws {
        let on = Prompts.mapEditSchema(reasoning: true), off = Prompts.mapEditSchema(reasoning: false)
        XCTAssertTrue((on["required"] as! [String]).contains("reasoning_flag"))
        XCTAssertNil((off["properties"] as! [String: Any])["reasoning_flag"])
        XCTAssertTrue(Prompts.mapSystem(outline: "", reasoning: true).contains("reasoning_flag"))
        XCTAssertFalse(Prompts.mapSystem(outline: "").contains("reasoning_flag"))
        let edit = try JSONDecoder().decode(MapEditDTO.self, from: Data(#"{"route":"continue","ops":[]}"#.utf8))
        XCTAssertNil(edit.reasoning_flag, "replies without the field still decode")
    }

    @MainActor func testOnlyOnEagerAndWhenSwitchedOn() {
        XCTAssertEqual(Proactivity.allCases.filter(\.showsReasoningNotes), [.eager])
        for on in [true, false] {
            var config = EngineConfig.fromDefaults()
            config.reasoningNotes = on
            let dir = FileManager.default.temporaryDirectory.appendingPathComponent("theseus-eager-\(UUID().uuidString)")
            defer { try? FileManager.default.removeItem(at: dir) }
            let s = Session.create(dir: dir, config: config, tickInterval: nil)
            for p in Proactivity.allCases {
                s.setProactivity(p)
                XCTAssertEqual(s.reasoningOn, on && p == .eager, "\(p.rawValue), setting \(on)")
            }
            s.close()
        }
    }

    func testBadgeFollowsFoldedNodeAndGoesWhenDismissed() {
        var map = ArgumentMap()
        map.nodes = [MapNode(id: "c-kept", parent: "", type: .claim, label: "Law cut crime", summary: "", drift: .onTrack,
                             evidence: .none, cardId: "", branchedFrom: "", firstLine: 1)]
        map.aliases = ["c-law": "c-kept"]
        var n = note(dto())!
        XCTAssertEqual([n].byNode(map).keys.sorted(), ["c-kept"])
        n.dismissed = true
        XCTAssertTrue([n].byNode(map).isEmpty)
    }

    @MainActor func testNotesAreSavedAndOldSessionsStillOpen() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("theseus-notes-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        let s = Session.create(dir: dir, tickInterval: nil)
        s.addUtterance("Crime fell the year after the law passed.", source: .replay)
        s.close()
        // A session from before notes existed has no notes.json.
        let old = try XCTUnwrap(Session.open(dir: dir, review: true))
        XCTAssertTrue(old.notes.isEmpty)
        XCTAssertNil(old.lastError)
        old.close()

        let n = note(dto())!
        Files.writeJSON([n], to: dir.appendingPathComponent("notes.json"))
        let reopened = try XCTUnwrap(Session.open(dir: dir, review: true))
        XCTAssertEqual(reopened.notes.map(\.headline), [n.headline])
        XCTAssertTrue(reopened.recap.markdown.contains(n.headline))
        reopened.dismissNote(n.id)
        reopened.close()
        let again = try XCTUnwrap(Session.open(dir: dir, review: true))
        XCTAssertEqual(again.notes.first?.dismissed, true)
        XCTAssertFalse(again.recap.markdown.contains(n.headline))
        XCTAssertNil(again.summary.notes)
        again.close()
    }
}
