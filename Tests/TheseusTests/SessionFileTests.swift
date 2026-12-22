import Foundation
import XCTest
@testable import Theseus

/// The `.theseus` file that moves a session between the iPhone and the Mac.
@MainActor
final class SessionFileTests: XCTestCase {
    private var tmp: URL!

    override func setUp() async throws {
        tmp = FileManager.default.temporaryDirectory.appendingPathComponent("session-file-tests-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
    }

    override func tearDown() async throws { try? FileManager.default.removeItem(at: tmp) }

    private let start = Date(timeIntervalSince1970: 1_790_000_000)

    private func line(_ n: Int, _ text: String? = nil, speaker: String? = "Speaker 1", at: TimeInterval? = nil) -> TranscriptLine {
        TranscriptLine(n: n, at: start.addingTimeInterval(at ?? Double(n) * 10), text: text ?? "Line \(n)", source: .mic, speaker: speaker)
    }

    private func card(_ id: String, at: TimeInterval = 30) -> Card {
        Card(id: id, createdAt: start.addingTimeInterval(at), origin: .proactive, question: nil, kind: .factCheck, about: "rents",
             headline: "Closer to 8%", detail: "OECD", verdict: .mixed, confidence: .high,
             sources: [CardSource(title: "OECD", url: "https://oecd.org/x", fromSearch: true)], mapNodeId: "c-cap", pinned: true, line: 2)
    }

    private func file(lines: Int = 3, cards: [Card]? = nil, title: String = "Rent caps", id: String = "2026-12-19 20.15.00-ab12",
                      edits: Int = 1) -> SessionFile {
        var map = ArgumentMap()
        map.centralQuestion = "Should cities cap rents?"
        map.nodes = [MapNode(id: "root", parent: "", type: .root, label: "Should cities cap rents?", summary: "", drift: .onTrack,
                             evidence: .none, cardId: "", branchedFrom: "", firstLine: 0),
                     MapNode(id: "t-rent", parent: "root", type: .thread, label: "Rent control", summary: "s", drift: .tangent,
                             evidence: .none, cardId: "", branchedFrom: "", firstLine: 1)]
        map.activeTopic = "t-rent"
        map.aliases = ["old": "t-rent"]
        map.archive = [MapNode(id: "c-old", parent: "t-rent", type: .claim, label: "Folded", summary: "", drift: .onTrack,
                               evidence: .mixed, cardId: "", branchedFrom: "", firstLine: 2, status: "contested")]
        return SessionFile(meta: SessionMeta(id: id, title: title, createdAt: start, outline: "1. Rents", proactivity: .quiet,
                                             speakerNames: ["Speaker 1": "Ben"]),
                           lines: (1...max(1, lines)).map { line($0) }, cards: cards ?? [card("card-1")], map: map,
                           usage: ["m": Usage(input: 5, output: 7, searches: 1, cost: 0.5)],
                           mapEdits: String(repeating: "{\"line\":1}\n", count: edits))
    }

    private func read(_ dir: URL) throws -> SessionFile { try SessionFile(dir: dir) }

    // MARK: Format

    func testRoundTripKeepsEverything() throws {
        let a = file()
        let b = try SessionFile.decode(a.encoded())
        XCTAssertEqual(b.meta, a.meta)
        XCTAssertEqual(b.lines, a.lines)
        XCTAssertEqual(b.cards, a.cards)
        XCTAssertEqual(b.map, a.map)
        XCTAssertEqual(b.mapEdits, a.mapEdits)
        XCTAssertEqual(b.usage["m"]?.cost, 0.5)
        XCTAssertEqual(b.version, 1)
    }

    func testRejectsWhatItCannotRead() throws {
        func problem(_ data: Data) -> SessionFile.Problem? {
            do { _ = try SessionFile.decode(data); return nil } catch { return error as? SessionFile.Problem }
        }
        XCTAssertEqual(problem(Data("hello".utf8)), .notASession)
        XCTAssertEqual(problem(Data(#"{"format":"other","version":1}"#.utf8)), .notASession)
        // A newer file says so, even though its fields can't be read.
        XCTAssertEqual(problem(Data(#"{"format":"theseus-session","version":2,"meta":7}"#.utf8)), .newerVersion)
        XCTAssertEqual(problem(Data(#"{"format":"theseus-session","version":1}"#.utf8)), .damaged)
        var empty = file()
        empty.lines = []
        XCTAssertEqual(problem(try empty.encoded()), .empty)
    }

    func testExportThenInstallInAnotherLibrary() throws {
        let phone = tmp.appendingPathComponent("phone"), mac = tmp.appendingPathComponent("mac")
        let first = try file().install(in: phone)
        let url = try SessionFile.export(dir: first.dir)
        XCTAssertEqual(url.lastPathComponent, "Rent caps.theseus")
        let got = try SessionFile.decode(Data(contentsOf: url)).install(in: mac)
        XCTAssertEqual(got.outcome, .added)
        XCTAssertEqual(got.dir.lastPathComponent, "2026-12-19 20.15.00-ab12")
        let list = SessionSummary.all(in: mac)
        XCTAssertEqual(list.map(\.title), ["Rent caps"])
        XCTAssertEqual(list.first?.cards, 1)
        XCTAssertEqual(try read(got.dir).map, file().map)
    }

    func testFileNameIsSafe() {
        XCTAssertEqual(file(title: "a/b: c?").fileName, "a b c.theseus")
        XCTAssertEqual(file(title: "Discussion 2026-12-19").fileName, "Should cities cap rents.theseus")
        XCTAssertEqual(file(title: "///").fileName, "Theseus session.theseus")
    }

    // MARK: Coming back

    func testContinuedCopyUpdatesTheOneHere() throws {
        let here = try file(lines: 3, cards: [card("card-1"), card("card-late", at: 40)]).install(in: tmp)
        var back = file(lines: 5, cards: [card("card-1"), card("card-2", at: 55)], edits: 2)
        back.usage["m"]?.cost = 0.9
        let got = try back.install(in: tmp)
        XCTAssertEqual(got.outcome, .updated)
        XCTAssertEqual(got.dir, here.dir)
        let f = try read(got.dir)
        XCTAssertEqual(f.lines.count, 5)
        XCTAssertEqual(f.cards.map(\.id), ["card-1", "card-late", "card-2"])   // a card that landed after sharing is kept
        XCTAssertEqual(f.usage["m"]?.cost, 0.9)
        XCTAssertEqual(SessionSummary.all(in: tmp).count, 1)
    }

    private func note(_ id: String, at: TimeInterval = 20, dismissed: Bool = false) -> ReasoningNote {
        ReasoningNote(id: id, createdAt: start.addingTimeInterval(at), kind: .fallacy, headline: "One case stands for all", detail: "d",
                      quote: "Line 1", line: 1, confidence: .medium, dismissed: dismissed)
    }

    func testReasoningNotesTravelWithTheSession() throws {
        var a = file()
        a.notes = [note("n-1"), note("n-2", at: 25)]
        let first = try SessionFile.decode(a.encoded()).install(in: tmp)
        XCTAssertEqual(try read(first.dir).notes, a.notes)
        XCTAssertEqual(try XCTUnwrap(Session.open(dir: first.dir, review: true)).notes.map(\.id), ["n-1", "n-2"])
        // Sent back with one dismissed and one new: nothing is lost, and the dismissal sticks whichever copy is longer.
        var back = file(lines: 5, edits: 2)
        back.notes = [note("n-1", dismissed: true), note("n-3", at: 45)]
        let merged = try XCTUnwrap(try read(back.install(in: tmp).dir).notes)
        XCTAssertEqual(merged.map(\.id), ["n-1", "n-2", "n-3"])
        XCTAssertEqual(merged.map(\.dismissed), [true, false, false])
        XCTAssertEqual(SessionFile.combined(a, back)?.notes, merged)
        XCTAssertEqual(SessionFile.combined(back, a)?.notes, merged)
    }

    func testFilesWithoutNotesStillOpen() throws {
        let old = try file().encoded()
        XCTAssertFalse(String(decoding: old, as: UTF8.self).contains("\"notes\""))
        let dir = try SessionFile.decode(old).install(in: tmp).dir
        XCTAssertNil(try read(dir).notes)
    }

    /// Everything version 1 saves, with only the fields it always writes. Never edit this text: when this test fails,
    /// a change made every session people already have unreadable. Make the new field optional instead.
    func testASessionSavedByVersion1StillOpens() throws {
        let v1 = #"""
        {"cards":[{"about":"rents","confidence":"high","createdAt":"2026-09-21T14:13:20Z","detail":"Not double.","dismissed":false,"headline":"Rents rose 40%","id":"card-1","kind":"fact_check","origin":"proactive","pinned":false,"sources":[{"fromSearch":true,"title":"Report","url":"https://example.org/report"}],"verdict":"disputed"}],
         "checks":{"noCard":["Wages fell."],"own":["2026-09-21T14:13:20Z"]},
         "claims":[{"at":"2026-09-21T14:13:20Z","id":"claim-1","label":"Rents doubled","line":1,"noAnswer":false,"text":"Rents doubled in 2021."}],
         "format":"theseus-session","lines":[{"ask":false,"at":"2026-09-21T14:13:20Z","n":1,"source":"mic","text":"Rents doubled."}],
         "map":{"centralQuestion":"Should cities cap rents?","currentNodeId":"","nodes":[{"branchedFrom":"","cardId":"","drift":"on_track","evidence":"none","firstLine":0,"id":"root","label":"Should cities cap rents?","parent":"","summary":"","type":"root"}],"path":[]},
         "mapEdits":"","meta":{"createdAt":"2026-09-21T14:13:20Z","id":"2026-12-22 20.15.00-ab12","outline":"","proactivity":"balanced","title":"Rent caps"},
         "notes":[{"confidence":"high","createdAt":"2026-09-21T14:13:20Z","detail":"d","dismissed":false,"faded":false,"headline":"h","id":"note-1","kind":"fallacy","line":1,"quote":"Rents doubled."}],
         "usage":{"claude-opus-5-5":{"cacheRead":0,"cacheWrite":0,"cost":0.5,"input":5,"output":7,"searches":1}},"version":1}
        """#
        let dir = try SessionFile.decode(Data(v1.utf8)).install(in: tmp).dir
        let s = try XCTUnwrap(Session.open(dir: dir, review: true, tickInterval: nil))
        XCTAssertNil(s.lastError, "no file was set aside as unreadable")
        XCTAssertEqual(s.lines.count, 1)
        XCTAssertEqual(s.cards.map(\.headline), ["Rents rose 40%"])
        XCTAssertEqual(s.notes.count, 1)
        XCTAssertEqual(s.claims.count, 1)
        XCTAssertEqual(s.checkedNoCard, ["Wages fell."])
        XCTAssertEqual(s.map.nodes.count, 1)
        XCTAssertEqual(s.estimatedCost, 0.5)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: dir.path).filter { $0.hasSuffix(".bad") }, [])
        let summary = #"{"cards":1,"centralQuestion":"Q","createdAt":"2026-09-21T14:13:20Z","id":"x","lines":1,"minutes":0,"title":"Rent caps","topics":[],"updatedAt":"2026-09-21T14:13:20Z"}"#
        try Data(summary.utf8).write(to: dir.appendingPathComponent("summary.json"))
        XCTAssertNotNil(Files.readJSON(dir.appendingPathComponent("summary.json"), as: SessionSummary.self))
    }

    func testOlderCopyNeverRollsBack() throws {
        _ = try file(lines: 5, title: "Mine", edits: 4).install(in: tmp)
        let got = try file(lines: 3, title: "Old name").install(in: tmp)
        XCTAssertEqual(got.outcome, .updated)
        let f = try read(got.dir)
        XCTAssertEqual(f.lines.count, 5)
        XCTAssertEqual(f.meta.title, "Mine")
        XCTAssertEqual(f.mapEdits.split(separator: "\n").count, 4)
    }

    func testSameLinesTakesTheMapThatWentFurther() throws {
        _ = try file(edits: 1).install(in: tmp)
        var ended = file(edits: 3)
        ended.map.centralQuestion = "Do rent caps work?"
        XCTAssertEqual(try read(ended.install(in: tmp).dir).map.centralQuestion, "Do rent caps work?")
        XCTAssertEqual(try read(file(edits: 1).install(in: tmp).dir).map.centralQuestion, "Do rent caps work?")
    }

    func testCopiesThatWentDifferentWaysAreBothKept() throws {
        let here = try file(lines: 4).install(in: tmp)
        var other = file(lines: 5)
        other.lines[3].text = "Something else was said here"
        let got = try other.install(in: tmp)
        XCTAssertEqual(got.outcome, .separate)
        XCTAssertNotEqual(got.dir, here.dir)
        XCTAssertEqual(try read(here.dir).lines.count, 4)
        XCTAssertEqual(try read(got.dir).meta.title, "Rent caps (other device)")
        XCTAssertEqual(SessionSummary.all(in: tmp).count, 2)
    }

    func testIdCannotLeaveTheLibrary() throws {
        let library = tmp.appendingPathComponent("library")
        for id in ["../escape", "..", "/etc/x", ""] {
            let got = try file(id: id).install(in: library)
            XCTAssertEqual(got.dir.deletingLastPathComponent().standardizedFileURL.path, library.standardizedFileURL.path, id)
            XCTAssertEqual(try read(got.dir).meta.id, got.dir.lastPathComponent)
        }
        XCTAssertFalse(FileManager.default.fileExists(atPath: tmp.appendingPathComponent("escape").path))
    }

    // MARK: Continuing

    func testReceivedSessionContinuesWhereItEnded() throws {
        let dir = try file(lines: 3).install(in: tmp).dir
        let s = try XCTUnwrap(Session.open(dir: dir, review: true))
        s.paused = true   // no model calls
        s.addUtterance("And we go on here.", source: .mic, speaker: "Speaker 1")
        s.close()
        let f = try read(dir)
        XCTAssertEqual(f.lines.map(\.n), [1, 2, 3, 4])
        XCTAssertEqual(f.lines[3].text, "And we go on here.")
        // Detection started over, so this voice isn't assumed to be the "Speaker 1" who was named Ben.
        XCTAssertEqual(f.lines[3].speaker, "Speaker 2")
        XCTAssertEqual(f.cards.count, 1)
        XCTAssertEqual(f.map, file().map)
        XCTAssertEqual(SessionSummary.load(dir: dir)?.lines, 4)
    }

    func testOpenCopyStopsSavingOnceReplaced() throws {
        let dir = try file(lines: 3).install(in: tmp).dir
        let stale = try XCTUnwrap(Session.open(dir: dir, review: true))
        _ = try file(lines: 5).install(in: tmp)
        XCTAssertTrue(stale.abandoned)
        stale.rename("Stale")
        stale.paused = true
        stale.addUtterance("Late line", source: .mic)
        stale.close()
        let f = try read(dir)
        XCTAssertEqual(f.lines.count, 5)
        XCTAssertEqual(f.meta.title, "Rent caps")
        XCTAssertEqual(SessionSummary.load(dir: dir)?.lines, 5)
    }

    func testBreakBetweenDevicesIsNotTalkTime() {
        let lines = [line(1, at: 0), line(2, at: 60), line(3, at: 120), line(4, at: 86_400), line(5, at: 86_460)]
        XCTAssertEqual(Session.talkTime(lines), 180)
        XCTAssertEqual(Session.talkTime([line(1)]), 0)
    }
}
