import Foundation
import XCTest
@testable import Theseus

/// What a project keeps about its sessions, and that the sessions themselves stay as they were.
@MainActor
final class ProjectTests: XCTestCase {
    private var library: URL!
    private let start = Date(timeIntervalSince1970: 1_790_000_000)

    override func setUp() async throws {
        library = FileManager.default.temporaryDirectory.appendingPathComponent("project-tests-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: library, withIntermediateDirectories: true)
        Session.libraryOverride = library
    }

    override func tearDown() async throws {
        Session.libraryOverride = nil
        try? FileManager.default.removeItem(at: library)
    }

    private func node(_ id: String, in parent: String, _ type: NodeType, _ label: String, line: Int, summary: String = "") -> MapNode {
        MapNode(id: id, parent: parent, type: type, label: label, summary: summary, drift: .onTrack, evidence: .none, cardId: "",
                branchedFrom: "", firstLine: line)
    }

    /// Ben and an unnamed voice on one topic, ten seconds a line.
    private func file(_ id: String = "2026-12-19 20.15.00-ab12", title: String = "Episode 9: Rents", lines: Int = 6, daysLater: Double = 0,
                      project: String? = nil) -> SessionFile {
        var map = ArgumentMap()
        map.centralQuestion = "Should cities cap rents?"
        map.nodes = [node("root", in: "", .root, "Should cities cap rents?", line: 0),
                     node("t-rent", in: "root", .thread, "Rent caps", line: 1, summary: "Whether caps help tenants."),
                     node("c-cap", in: "t-rent", .claim, "Caps help tenants stay", line: 2),
                     node("p-berlin", in: "c-cap", .pro, "Berlin's cap lowered rents", line: 3),
                     node("g-owners", in: "t-rent", .gap, "What owners do", line: 0),
                     node("t-never", in: "root", .thread, "Zoning", line: 0)]
        let at = start.addingTimeInterval(daysLater * 86_400)
        let said = (1...max(1, lines)).map {
            TranscriptLine(n: $0, at: at.addingTimeInterval(Double($0) * 10), text: "This is line \($0) of it", source: .mic,
                           speaker: $0 % 3 == 0 ? "Speaker 2" : "Speaker 1")
        }
        return SessionFile(meta: SessionMeta(id: id, title: title, createdAt: at, outline: "", proactivity: .balanced,
                                             speakerNames: ["Speaker 1": "Ben"], project: project),
                           lines: said, cards: [], map: map, usage: [:], mapEdits: "")
    }

    private func project(_ name: String = "Night Shift") throws -> Project {
        try XCTUnwrap(Project.create(name: name))
    }
    private func meta(_ dir: URL) -> SessionMeta? { Files.readJSON(dir.appendingPathComponent("meta.json"), as: SessionMeta.self) }

    // MARK: The project itself

    func testAProjectIsAFolderNextToTheSessions() throws {
        let a = try project(" friends ")
        _ = try project("Zebra")
        XCTAssertEqual(Project.all().map(\.name), ["friends", "Zebra"])
        XCTAssertEqual(Project.find(a.id), Project.all().first)
        XCTAssertEqual(a.dir.deletingLastPathComponent().lastPathComponent, "Projects")
        XCTAssertTrue(SessionSummary.all(in: library).isEmpty, "projects aren't sessions")
        XCTAssertEqual([Project.count(1), Project.count(9)], ["1 session", "9 sessions"])
        for bad in ["", "..", "../x", ".hidden", "a/b"] { XCTAssertNil(Project.find(bad)) }
    }

    /// Version 1.2 also saved whether a project was a podcast.
    func testAProjectSavedByVersion1_2StillOpens() throws {
        for (id, podcast) in [("a", true), ("b", false)] {
            let dir = Project.root.appendingPathComponent(id)
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let saved = """
            {"createdAt": "2026-12-19T20:15:00Z", "id": "\(id)", "keptOut": [{"session": "one"}], "name": "Night Shift", "podcast": \(podcast)}
            """
            try Data(saved.utf8).write(to: dir.appendingPathComponent("project.json"))
            let p = try XCTUnwrap(Project.find(id))
            XCTAssertEqual(p.name, "Night Shift")
            XCTAssertFalse(p.remembers("one"))
        }
        XCTAssertEqual(Project.all().count, 2)
    }

    func testTheIndexHoldsTheTopicsAndTheirPoints() throws {
        let p = try project()
        let dir = try file().install().dir
        XCTAssertTrue(Project.put(sessionAt: dir, in: p.id))
        let e = try XCTUnwrap(p.index.entries.first)
        XCTAssertEqual(e.session, "2026-12-19 20.15.00-ab12")
        XCTAssertEqual(e.title, "Episode 9: Rents")
        XCTAssertEqual(e.people, ["Ben"], "a voice nobody named isn't a person yet")
        XCTAssertEqual(e.topics.map(\.label), ["Rent caps"], "only what was discussed")
        XCTAssertEqual(e.topics[0].summary, "Whether caps help tenants.")
        XCTAssertEqual(e.topics[0].points, [.init(node: "c-cap", line: 2, label: "Caps help tenants stay"),
                                            .init(node: "p-berlin", line: 3, label: "Berlin's cap lowered rents")])
    }

    func testALongTopicKeepsItsMainPoints() {
        var map = file().map
        for i in 1...9 { map.nodes.append(node("p\(i)", in: "c-cap", .pro, "Reason \(i)", line: 10 + i)) }
        for i in 1...6 { map.nodes.append(node("c\(i)", in: "t-rent", .claim, "Claim \(i)", line: 30 + i)) }
        let points = ProjectIndex.Entry.topics(map)[0].points
        XCTAssertEqual(points.count, ProjectIndex.maxPoints)
        XCTAssertEqual(points.filter { $0.node.hasPrefix("c") }.count, 7)
        XCTAssertEqual(points.map(\.line), points.map(\.line).sorted())
    }

    func testPeopleAreThoseInMostSessionsFirst() {
        func entry(_ people: [String]) -> ProjectIndex.Entry {
            .init(session: "", folder: "", title: "", date: start, people: people, topics: [], stamp: 0)
        }
        XCTAssertEqual(ProjectIndex(entries: [entry(["Guest", "Ana", "Ben"]), entry(["Ben", "Ana"])]).people, ["Ana", "Ben", "Guest"])
    }

    // MARK: In and out

    func testASessionIsInOneProjectAtMost() throws {
        let a = try project("A"), b = try project("B")
        let dir = try file().install().dir
        let before = try SessionFile(dir: dir)
        Project.put(sessionAt: dir, in: a.id)
        Project.put(sessionAt: dir, in: b.id)
        XCTAssertEqual([a, b].map(\.index.entries.count), [0, 1])
        XCTAssertEqual(SessionSummary.all(in: library).map(\.project), [b.id])
        Project.put(sessionAt: dir, in: nil)
        XCTAssertTrue(b.index.entries.isEmpty)
        let after = try SessionFile(dir: dir)
        XCTAssertEqual(after.meta, before.meta)
        XCTAssertEqual(after.map, before.map)
        XCTAssertEqual(after.lines, before.lines)
    }

    func testPutRefusesWhatIsNotThere() throws {
        let dir = try file().install().dir
        XCTAssertFalse(Project.put(sessionAt: dir, in: "no-such-project"))
        XCTAssertNil(meta(dir)?.project)
        XCTAssertFalse(Project.put(sessionAt: library.appendingPathComponent("nothing"), in: try project().id))
    }

    /// The open session saves its own copy of meta.json, so it has to know too.
    func testPuttingAnOpenSessionInAProjectLasts() throws {
        let p = try project()
        let dir = try file().install().dir
        let open = try XCTUnwrap(Session.open(dir: dir, tickInterval: nil))
        Project.put(sessionAt: dir, in: p.id)
        XCTAssertEqual(open.meta.project, p.id)
        open.rename("Episode 9: Rent caps")
        XCTAssertEqual(meta(dir)?.project, p.id)
        open.close()
    }

    func testAProjectThisDeviceLacksShowsAsNone() throws {
        let dir = try file(project: "2020-01-01 00.00.00-aaaa").install().dir
        XCTAssertNil(Project.find(SessionSummary.load(dir: dir)?.project))
        Project.refresh(sessionAt: dir)
        XCTAssertTrue(Project.all().isEmpty)
        // It can still be put in one that is here.
        let p = try project()
        XCTAssertTrue(Project.put(sessionAt: dir, in: p.id))
        XCTAssertEqual(p.index.entries.count, 1)
    }

    // MARK: Keeping up

    func testASessionContinuedAfterEndIsIndexedAgain() async throws {
        let p = try project()
        let dir = try file().install().dir
        Project.put(sessionAt: dir, in: p.id)
        var map = try SessionFile(dir: dir).map
        map.nodes.append(node("c-new", in: "t-rent", .claim, "Said after End", line: 7))

        let s = try XCTUnwrap(Session.open(dir: dir, config: EngineConfig(profile: .mac), tickInterval: nil))
        s.disableMap = true
        s.setProactivity(.off)
        s.addUtterance("One more thing about it", source: .replay)
        await s.finish(waitForChecks: 0, waitForAnswers: 0)
        Files.writeJSON(map, to: dir.appendingPathComponent("map.json"))
        Project.refresh(sessionAt: dir)
        XCTAssertEqual(p.index.entries.count, 1)
        XCTAssertEqual(p.index.entries.first?.topics.first?.points.last?.label, "Said after End")
    }

    func testAnEmptySessionLeavesNoEntry() async throws {
        let p = try project()
        let s = Session.create(tickInterval: nil)
        Project.put(sessionAt: s.dir, in: p.id)
        XCTAssertEqual(s.meta.project, p.id)
        await s.finish()   // removes its folder
        Project.refresh(sessionAt: s.dir)
        XCTAssertTrue(p.index.entries.isEmpty)
    }

    func testSyncDropsWhatIsGoneAndReadsWhatChanged() throws {
        let p = try project()
        let one = try file("one", title: "Episode 1").install().dir, two = try file("two", title: "Episode 2", daysLater: -30).install().dir
        for d in [one, two] { Project.put(sessionAt: d, in: p.id) }
        XCTAssertEqual(p.index.entries.map(\.session), ["two", "one"], "by the day of the talk, not the day it was added")

        try FileManager.default.removeItem(at: one)   // moved to the Trash outside the app
        var m = try XCTUnwrap(meta(two))
        m.title = "Episode 2: Zoning"
        Files.writeJSON(m, to: two.appendingPathComponent("meta.json"))
        try FileManager.default.setAttributes([.modificationDate: Date().addingTimeInterval(5)], ofItemAtPath: two.appendingPathComponent("meta.json").path)
        let index = p.sync(with: SessionSummary.all(in: library))
        XCTAssertEqual(index.entries.map(\.title), ["Episode 2: Zoning"])
        XCTAssertEqual(p.index, index)

        p.forget(session: "two")
        XCTAssertTrue(p.index.entries.isEmpty)
        XCTAssertEqual(p.sync(with: SessionSummary.all(in: library)).entries.count, 1, "the index can always be built again")
    }

    /// Projects aren't shared: a copy from the iPhone never moves a session between projects here.
    func testSharingKeepsThisMacsProject() throws {
        let p = try project()
        for theirs in [nil, "another-project"] {
            for longer in [true, false] {
                let id = "s-\(theirs ?? "none")-\(longer)"
                Project.put(sessionAt: try file(id).install().dir, in: p.id)
                let got = try file(id, lines: longer ? 9 : 4, project: theirs).install()
                XCTAssertEqual(got.outcome, .updated)
                XCTAssertEqual(meta(got.dir)?.project, p.id)
            }
        }
        // In no project here: the other device's doesn't come with it.
        _ = try file("free").install()
        XCTAssertNil(meta(try file("free", lines: 9, project: "another-project").install().dir)?.project)
    }

    func testAFoldedPointIsStillFound() {
        var map = file().map
        map.nodes.append(node("c-same", in: "t-rent", .claim, "Tenants stay longer", line: 4))
        map.fold("c-same", into: "c-cap")
        XCTAssertEqual(map.nodeEver("c-same")?.id, "c-cap")
        map.aliases = nil
        XCTAssertEqual(map.nodeEver("c-same")?.label, "Tenants stay longer")
        XCTAssertNil(map.nodeEver("c-unknown"))
    }

    // MARK: Buttons

    func testNamesOnButtons() {
        let date = Date(timeIntervalSince1970: 1_781_000_000)   // Jun 9, 2026
        func name(_ title: String) -> String { Moment.name(title: title, date: date, now: date) }
        for t in ["Episode 9", "Episode 9: Can AI Make Art?", "episode 9 - art", "Ep. 9 Art", "Ep 9", "EP #9: Art"] { XCTAssertEqual(name(t), "Ep 9", t) }
        let day = date.formatted(.dateTime.month(.abbreviated).day())
        for t in ["Discussion 2026-06-09", "Episodes 9 and 10", "Our Episode 9", "Epic 9", "Episode 9th", "Rents"] { XCTAssertEqual(name(t), day, t) }
        XCTAssertTrue(Moment.name(title: "Rents", date: date, now: date.addingTimeInterval(400 * 86_400)).contains("2026"))
    }

    func testTimesOnButtons() {
        XCTAssertEqual([0, 61.9, 860, 3725].map(Moment.time), ["0:00", "1:01", "14:20", "1:02:05"])
        let m = Moment(session: "s", line: 3, seconds: 860, quote: "q", title: "Episode 2", date: start)
        XCTAssertEqual(m.label(), "Ep 2 · 14:20")
        XCTAssertEqual(m.label(title: "Episode 3"), "Ep 3 · 14:20", "the title it has now")
    }
}
