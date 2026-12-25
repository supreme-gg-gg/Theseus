import Foundation
import XCTest
@testable import Theseus

/// Connecting sessions of a project, without paid calls: what is sent, and what code lets through.
@MainActor
final class ProjectFilingTests: SessionTestCase {
    private var library: URL!
    private var project: Project!
    private let config = EngineConfig(profile: .mac)

    override func setUp() async throws {
        try await super.setUp()
        library = FileManager.default.temporaryDirectory.appendingPathComponent("filing-tests-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: library, withIntermediateDirectories: true)
        Session.libraryOverride = library
        project = try XCTUnwrap(Project.create(name: "Night Shift", podcast: true))
        try add("one", day: 1, ["Ben: Rent caps made owners sell, and I think they backfire.", "Ana: Who would pay for the repairs then?"], question: 2)
        try add("two", day: 2, ["Ben: I have come round, rent caps are worth it after all.", "Ana: The city pays for the repairs, it says so now."])
        try add("three", day: 3, ["Ana: Rent caps kept my street together.", "Ben: And the goose is back."])
    }

    override func tearDown() async throws {
        Session.libraryOverride = nil
        try? FileManager.default.removeItem(at: library)
        try await super.tearDown()
    }

    private func add(_ id: String, day: Int, _ said: [String], question: Int = 0) throws {
        let start = Date(timeIntervalSince1970: 1_780_000_000 + Double(day) * 86_400)
        func node(_ id: String, _ parent: String, _ type: NodeType, _ label: String, _ line: Int) -> MapNode {
            MapNode(id: id, parent: parent, type: type, label: label, summary: "", drift: .onTrack, evidence: .none, cardId: "", branchedFrom: "", firstLine: line)
        }
        var map = ArgumentMap()
        map.nodes = [node("root", "", .root, "Rents", 0), node("t-rent", "root", .thread, "Rent caps", 1)]
            + said.indices.map { node("n\($0 + 1)", "t-rent", $0 + 1 == question ? .question : .claim, said[$0], $0 + 1) }
        let lines = said.enumerated().map { i, s in
            let parts = s.components(separatedBy: ": ")
            return TranscriptLine(n: i + 1, at: start.addingTimeInterval(Double(i) * 10), text: parts[1], source: .mic, speaker: parts[0])
        }
        let file = SessionFile(meta: SessionMeta(id: id, title: "Episode \(day)", createdAt: start, outline: "", proactivity: .balanced),
                               lines: lines, cards: [], map: map, usage: [:], mapEdits: "")
        Project.put(sessionAt: try file.install().dir, in: project.id)
    }

    private var index: ProjectIndex { project.sync(with: SessionSummary.all(in: library)) }
    private var connections: ProjectConnections { ProjectConnections(project: project) }

    private func look(_ letters: String...) {
        let pairs = letters.map { #"{"topic": "t-rent", "conversation": "\#($0)", "other_topic": "t-rent"}"# }.joined(separator: ",")
        claude.reply[.fileLook] = { _ in StandInClaude.json(#"{"pairs": [\#(pairs)]}"#) }
    }
    private func subject(_ quote: String, _ ref: String, _ other: String, _ otherRef: String, name: String = "Rent caps", theme: String = "") -> [String: Any] {
        ["topic": "t-rent", "other_conversation": String(otherRef.prefix(1)), "other_topic": "t-rent", "both_about": "whether rent caps work", "ref": ref, "quote": quote,
         "other_ref": otherRef, "other_quote": other, "name": name, "theme": theme, "reason": "Both weigh rent caps."]
    }
    private func link(_ kind: String, _ quote: String, _ ref: String, _ stance: String, _ other: String, _ otherRef: String, _ otherStance: String,
                      question: String = "") -> [String: Any] {
        ["claim": "Rent caps work.", "kind": kind, "ref": ref, "quote": quote, "stance": stance, "other_ref": otherRef, "other_quote": other,
         "other_stance": otherStance, "open_question": question, "subject": "The point of rent caps", "said": "", "other_said": ""]
    }
    private func decide(subjects: [[String: Any]] = [], links: [[String: Any]] = []) {
        let json = String(decoding: try! JSONSerialization.data(withJSONObject: ["subjects": subjects, "links": links]), as: UTF8.self)
        claude.reply[.file] = { _ in StandInClaude.json(json, model: "claude-opus-5-5") }
    }
    private func fileNext() async throws -> ProjectFiling.Outcome {
        let i = index
        let e = try XCTUnwrap(project.waiting(i, connections).first)
        return try await project.file(e, index: i, config: config)
    }
    private let sell = "Rent caps made owners sell", round = "rent caps are worth it after all"

    /// One and two, connected as given.
    @discardableResult
    private func fileTwo(subjects: [[String: Any]] = [], links: [[String: Any]] = []) async throws -> ProjectFiling.Outcome {
        _ = try await fileNext()
        look("A")
        decide(subjects: subjects, links: links)
        return try await fileNext()
    }

    func testTheOldestIsFiledFirstAndCostsNothingAlone() async throws {
        XCTAssertEqual(project.waiting(index, connections).map(\.session), ["one", "two", "three"])
        _ = try await fileNext()
        XCTAssertTrue(claude.calls.isEmpty)
        XCTAssertEqual(project.waiting(index, connections).map(\.session), ["two", "three"])
    }

    func testAThemeStartsWhenASecondSessionReturnsToASubject() async throws {
        try await fileTwo(subjects: [subject(round, "N1", sell, "A1")])
        XCTAssertEqual(claude.calls, [.fileLook, .file])
        let c = connections
        XCTAssertEqual(c.themes.map(\.name), ["Rent caps"])
        XCTAssertEqual(c.themes.first?.sessions, ["one", "two"])
        let l = try XCTUnwrap(c.links.first)
        XCTAssertEqual([l.later.session, l.earlier.session], ["two", "one"])
        XCTAssertEqual(l.earlier.moment.quote, sell)

        // The third joins it, though only connected to the first.
        look("A")
        decide(subjects: [subject("Rent caps kept my street together", "N1", sell, "A1", name: "Other words", theme: c.themes[0].id)])
        _ = try await fileNext()
        XCTAssertEqual(connections.themes.map(\.sessions), [["one", "two", "three"]])
    }

    func testWordsNobodySaidMakeNoConnection() async throws {
        let out = try await fileTwo(subjects: [subject("rent caps are the worst", "N1", sell, "A1"), subject(round, "N1", "owners stayed put", "A1")],
                                    links: [link("other_side", round, "N1", "for", "caps are a disaster", "A1", "against")])
        XCTAssertTrue(out.links.isEmpty)
        XCTAssertEqual(out.dropped.count, 3)
        XCTAssertTrue(connections.themes.isEmpty)
        XCTAssertNotNil(connections.filed["two"], "nothing found is an answer too")
    }

    func testTheKindHasToFollowFromTheTwoSides() async throws {
        let out = try await fileTwo(links: [link("same_point", round, "N1", "for", sell, "A1", "against"), link("other_side", round, "N1", "for", sell, "A1", "for")])
        XCTAssertTrue(out.links.isEmpty)
    }

    func testAChangeOfMindNeedsOneNamedPersonAndWaits() async throws {
        let out = try await fileTwo(links: [link("changed_mind", "The city pays for the repairs", "N2", "for", sell, "A1", "against"),
                                            link("changed_mind", round, "N1", "for", sell, "A1", "against")])
        XCTAssertEqual(out.links.map(\.state), [.waiting])
        XCTAssertEqual(out.links.first?.later.moment.speaker, "Ben")
    }

    func testNobodyIsShownArguingAgainstThemselves() async throws {
        let out = try await fileTwo(links: [link("other_side", round, "N1", "for", sell, "A1", "against")])
        XCTAssertEqual(out.links.map(\.kind), [.changedMind])
        XCTAssertEqual(out.links.map(\.state), [.waiting])
    }

    func testPickingUpNeedsAQuestionThatWasLeftOpen() async throws {
        let answer = "The city pays for the repairs", asked = "Who would pay for the repairs then"
        let out = try await fileTwo(links: [link("picks_up", answer, "N2", "answers", asked, "A2", "asks", question: "made-up"),
                                            link("picks_up", answer, "N2", "answers", asked, "A2", "asks", question: "n2")])
        XCTAssertEqual(out.links.map(\.earlier.point), ["n2"])
    }

    func testFilingAgainReplacesWhatItFoundButNotWhatWasRemoved() async throws {
        let both = [link("changed_mind", round, "N1", "for", sell, "A1", "against")]
        try await fileTwo(subjects: [subject(round, "N1", sell, "A1")], links: both)
        var c = connections
        XCTAssertEqual(c.links.count, 2)
        let i = try XCTUnwrap(c.links.firstIndex { $0.kind == .changedMind })
        c.links[i].state = .removed
        c.filed["two"] = 1   // continued since
        c.save(to: project)
        _ = try await fileNext()
        XCTAssertEqual(connections.links.filter { $0.kind == .changedMind }.map(\.state), [.removed])
        XCTAssertEqual(connections.links.filter { $0.kind == .alsoDiscussed }.count, 1)
        XCTAssertEqual(connections.themes.map(\.topics.count), [2])
    }

    func testAThemeLeftWithOneSessionGoesAway() async throws {
        try await fileTwo(subjects: [subject(round, "N1", sell, "A1")])
        var c = connections
        XCTAssertTrue(c.forget("one"))
        XCTAssertTrue(c.themes.isEmpty)
        XCTAssertTrue(c.links.isEmpty)
        var d = connections
        d.links[0].state = .removed
        d.prune()
        XCTAssertTrue(d.themes.isEmpty)
    }

    func testAFailedCallLeavesTheSessionWaiting() async throws {
        _ = try await fileNext()
        look("A")
        claude.reply[.file] = { _ in throw StandInClaude.offline }
        do { _ = try await fileNext(); XCTFail("it should have thrown") } catch {}
        XCTAssertEqual(project.waiting(index, connections).map(\.session), ["two", "three"])
    }

    func testNothingToReadMeansNoSecondCall() async throws {
        _ = try await fileNext()
        look()
        _ = try await fileNext()
        XCTAssertEqual(claude.calls, [.fileLook])
    }

    // MARK: Themes as they are shown

    private var pages: [ThemePage] { ThemePage.all(project, index: index, library: library) }
    private func stand(_ sentences: String...) {
        let list = sentences.map { #"{"text": "\#($0)", "rests_on": ["S1"]}"# }.joined(separator: ",")
        claude.reply[.stands] = { _ in StandInClaude.json(#"{"sentences": [\#(list), {"text": "Everyone is furious.", "rests_on": ["S9"]}]}"#, model: "claude-opus-5-5") }
    }

    func testAThemesPage() async throws {
        let answer = "The city pays for the repairs", asked = "Who would pay for the repairs then"
        try await fileTwo(subjects: [subject(round, "N1", sell, "A1")])
        let p = try XCTUnwrap(pages.first)
        XCTAssertEqual([p.sessionNames, p.theme.name], ["Ep 1, 2", "Rent caps"])
        XCTAssertEqual(p.said.map(\.moment.quote), [sell, round], "oldest first")
        XCTAssertEqual(p.said.first?.point, "Ben: Rent caps made owners sell, and I think they backfire.")
        XCTAssertEqual(p.open.map(\.text), ["Ana: Who would pay for the repairs then?"], "only what the map holds as an open question")

        // It stays there even when a later episode seems to have taken it up.
        var c = connections
        c.filed["two"] = 1
        c.save(to: project)
        decide(subjects: [subject(round, "N1", sell, "A1")], links: [link("picks_up", answer, "N2", "answers", asked, "A2", "asks", question: "n2")])
        _ = try await fileNext()
        let q = try XCTUnwrap(pages.first)
        XCTAssertEqual(q.open.count, 1, "that a later episode picked it up isn't sure enough to take it away")
        XCTAssertEqual(q.said.count, 4)
    }

    func testAChangeOfMindIsUsedNowhereUntilConfirmed() async throws {
        try add("four", day: 4, ["Ben: Caps, then. Rent caps saved my own street."])
        try await fileTwo(subjects: [subject("The city pays for the repairs", "N2", sell, "A1")], links: [link("changed_mind", round, "N1", "for", sell, "A1", "against")])
        XCTAssertFalse(pages[0].said.contains { $0.moment.quote == round })
        var c = connections
        c.links[1].state = .shown
        c.save(to: project)
        XCTAssertTrue(pages[0].said.contains { $0.moment.quote == round })
    }

    func testWhereItStandsRestsOnTheMomentsShown() async throws {
        try await fileTwo(subjects: [subject(round, "N1", sell, "A1")])
        XCTAssertNil(pages[0].stands)
        stand("Ben said two things about caps.")
        try await project.writeStands(config: config)
        XCTAssertEqual(pages[0].stands, ["Ben said two things about caps."], "a sentence that rests on nothing shown is dropped")
        try await project.writeStands(config: config)
        XCTAssertEqual(claude.count(.stands), 1, "nothing changed")

        // Another session joins: the old text goes, and the new one is written without it.
        look("A")
        decide(subjects: [subject("Rent caps kept my street together", "N1", sell, "A1", theme: connections.themes[0].id)])
        _ = try await fileNext()
        XCTAssertNil(pages[0].stands)
        stand("Ana is for caps.")
        try await project.writeStands(config: config)
        let sent = String(decoding: try JSONSerialization.data(withJSONObject: claude.bodies.last ?? [:]), as: UTF8.self)
        XCTAssertFalse(sent.contains("two things"))
        XCTAssertFalse(sent.contains("Both weigh rent caps"), "nor the reason of a connection")
        XCTAssertEqual(pages[0].stands, ["Ana is for caps."])
    }

    private func recap(_ session: String) -> RecapConnections? {
        _ = index
        return RecapConnections(session: session, in: Project.find(project.id), library: library, kinds: Set(ProjectLink.Kind.allCases))
    }

    func testARecapHasWhatTheSessionCameBackTo() async throws {
        XCTAssertNil(recap("one"), "nothing came before it")
        XCTAssertEqual(recap("two")?.waiting, true)
        let asked = "Who would pay for the repairs then", answer = "The city pays for the repairs"
        try await fileTwo(subjects: [subject(answer, "N2", asked, "A2")],
                          links: [link("picks_up", answer, "N2", "answers", asked, "A2", "asks", question: "n2"), link("changed_mind", round, "N1", "for", sell, "A1", "against")])
        let r = try XCTUnwrap(recap("two"))
        XCTAssertFalse(r.waiting)
        XCTAssertEqual(r.themes, 1)
        XCTAssertEqual(r.items.map { $0.link.title(in: .english) }, ["A Change of Mind?", "Picks Up", "Same Subject"], "what asks something first")
        XCTAssertEqual([r.items[1].earlier[0].quote, r.items[1].later[0].quote], [asked, answer], "in the order it was said")
        XCTAssertNil(recap("one"), "it is in the later one's recap")

        let md = r.markdown(in: .english)
        XCTAssertTrue(md.contains("- **Picks Up**: Rent caps\n  - Ep 1 · 0:10: Ana: “\(asked)”\n  - This episode · 0:10: Ana: “\(answer)”\n"), md)
        XCTAssertTrue(md.contains("\n- Rent caps (Ep 1 · 0:10; This episode · 0:10)\n"), md)
        XCTAssertFalse(md.contains("Change of Mind"), "not before it is confirmed")
        XCTAssertFalse(md.contains("Rent caps work"), "the claim is shown nowhere")
        XCTAssertEqual(RecapConnections(session: "two", in: Project.find(project.id), library: library)?.items.map(\.link.kind), [.alsoDiscussed], "the kinds that passed no test wait")

        var c = connections
        c.confirm(r.items[0].id)
        c.save(to: project)
        XCTAssertTrue(try XCTUnwrap(recap("two")).markdown(in: .english).contains("**A Change of Mind**"))
    }

    func testASubjectHasOneRowInTheRecap() async throws {
        let asked = "Who would pay for the repairs then"
        try await fileTwo(subjects: [subject(round, "N1", sell, "A1")])
        var c = connections
        var second = c.links[0]
        second.id = "link-second"
        second.earlier.moment.line = 2
        second.earlier.moment.quote = asked
        c.links.append(second)
        c.save(to: project)
        let item = try XCTUnwrap(recap("two")?.items.first)
        XCTAssertEqual(recap("two")?.items.count, 1)
        XCTAssertEqual(item.earlier.map(\.quote), [sell, asked])
        XCTAssertEqual(item.later.map(\.quote), [round], "the same moment once")
        let before = c, held = c.remove(item.links.map(\.id))
        XCTAssertTrue(c.themes.isEmpty, "Remove takes the whole row")
        c.restore(item.links, themes: held)
        XCTAssertEqual(c, before)
    }

    func testRemovingAConnectionCanBeUndone() async throws {
        try await fileTwo(subjects: [subject(round, "N1", sell, "A1")])
        let before = connections, l = before.links[0]
        var c = before
        let held = c.remove([l.id])
        XCTAssertTrue(c.themes.isEmpty)
        XCTAssertTrue(c.remove([l.id]).isEmpty, "only once")
        c.restore([l], themes: held)
        XCTAssertEqual(c, before)
    }

    func testEvidenceIsUnderItsThemeAndTheRestIsNotLost() async throws {
        func give(_ session: String, _ cards: [(String, String?, Bool)]) {
            let dir = library.appendingPathComponent(index.entries.first { $0.session == session }!.folder)
            Files.writeJSON(cards.enumerated().map { i, c in
                Card(id: "card-\(i)", createdAt: Date(timeIntervalSince1970: 1_780_000_000 + Double(i)), origin: .proactive, kind: .factCheck, about: "", headline: c.0,
                     detail: "", verdict: .supported, confidence: .high, sources: c.2 ? [CardSource(title: "Study", url: "https://example.org", fromSearch: true)] : [], mapNodeId: c.1)
            }, to: dir.appendingPathComponent("cards.json"))
        }
        func shown() -> [[String]] { ProjectEvidence(project, pages: pages, index: index, library: library).groups.map { [$0.name] + $0.cards.map { "\($0.session) \($0.card.headline)" } } }
        give("one", [("Caps and sales", "n1", true), ("No source", "n1", false)])
        give("three", [("Geese", nil, true), ("Streets", "n1", true)])
        XCTAssertEqual(shown(), [["Checked So Far", "Ep 1 Caps and sales", "Ep 3 Geese", "Ep 3 Streets"]], "without themes")

        try await fileTwo(subjects: [subject(round, "N1", sell, "A1")])
        XCTAssertEqual(shown(), [["Rent caps", "Ep 1 Caps and sales"], ["Outside the Themes", "Ep 3 Geese", "Ep 3 Streets"]])
        project.remember("three", topic: "t-rent", false)
        XCTAssertEqual(shown().last, ["Outside the Themes", "Ep 3 Geese"], "not what was said to be forgotten")
        project.remember("three", false)
        XCTAssertEqual(shown().count, 1)
    }

    func testWhatIsKeptOutIsNotShownAndComesBackForFree() async throws {
        try await fileTwo(subjects: [subject(round, "N1", sell, "A1")])
        let calls = claude.calls.count
        for topic in [nil, "t-rent"] {
            project.remember("one", topic: topic, false)
            project.save()
            XCTAssertTrue(pages.isEmpty)
            project.remember("one", topic: topic, true)
            project.save()
            XCTAssertEqual(pages.count, 1)
        }
        XCTAssertNil(project.keptOut)
        project.remember("three", false)
        XCTAssertTrue(project.waiting(index, connections).isEmpty, "nor is it connected")
        XCTAssertEqual(claude.calls.count, calls)
    }

    func testNamingASpeakerLaterShowsOnThePageAndFilesNothingAgain() async throws {
        try await fileTwo(subjects: [subject(round, "N1", sell, "A1")])
        let file = library.appendingPathComponent("one/meta.json")
        var meta = try XCTUnwrap(Files.readJSON(file, as: SessionMeta.self))
        meta.speakerNames = ["Ben": "Benedict"]
        Files.writeJSON(meta, to: file)
        XCTAssertEqual(pages[0].said.map(\.moment.speaker), ["Benedict", "Ben"])
        XCTAssertEqual(project.waiting(index, connections).map(\.session), ["three"])
    }

    func testATopicOnTheMapSaysWhereElseItWasDiscussed() async throws {
        try await fileTwo(subjects: [subject(round, "N1", sell, "A1")])
        func also(_ session: String) throws -> [String: AlsoIn] {
            let map = try XCTUnwrap(Files.readJSON(library.appendingPathComponent("\(session)/map.json"), as: ArgumentMap.self))
            return AlsoIn.all(in: map, of: session, project: Project.find(project.id), library: SessionSummary.all(in: library), root: library)
        }
        let here = try also("two"), there = try also("one")
        XCTAssertEqual(here.count, 1)
        XCTAssertEqual(here.values.first.map { Moment.names($0.sessions) }, "Ep 1")
        XCTAssertEqual(here.values.first?.said.map(\.moment.quote), [sell])
        XCTAssertEqual(there.values.first?.said.map(\.moment.quote), [round], "both ways")
        XCTAssertTrue(try also("three").isEmpty)
        project.remember("one", false)
        project.save()
        XCTAssertTrue(try also("two").isEmpty, "not once the other one is kept out")
    }

    func testNodesWithOneMoreLineDontOverlap() {
        func n(_ id: String, _ parent: String, _ type: NodeType, _ line: Int) -> MapNode {
            MapNode(id: id, parent: parent, type: type, label: id, summary: "", drift: .onTrack, evidence: .none, cardId: "", branchedFrom: "", firstLine: line)
        }
        var map = ArgumentMap()
        map.nodes = [n("root", "", .root, 0), n("a", "root", .thread, 1), n("a1", "a", .claim, 2), n("b", "root", .thread, 3), n("b1", "b", .claim, 4), n("b2", "b", .claim, 5), n("c", "root", .thread, 6)]
        let plain = MapLayout.compute(map, collapsed: []), l = MapLayout.compute(map, collapsed: [], taller: ["a", "b", "c"])
        XCTAssertEqual(l.placed["a"]?.frame.midY, l.placed["a1"]?.frame.midY, "still beside its points")
        XCTAssertEqual(l.placed["a1"]?.frame.height, plain.placed["a1"]?.frame.height)
        let frames = l.placed.values.map(\.frame)
        for (i, a) in frames.enumerated() { for b in frames[(i + 1)...] { XCTAssertFalse(a.insetBy(dx: 0, dy: -5).intersects(b)) } }
        XCTAssertGreaterThanOrEqual(l.size.height, (frames.map(\.maxY).max() ?? 0) + 20)
    }

    func testSeveralSessionsAreNamedInOneLine() {
        func e(_ title: String, _ day: Double) -> ProjectIndex.Entry { .init(session: title, folder: title, title: title, date: Date(timeIntervalSince1970: 1_780_000_000 + day * 86400), people: [], topics: [], stamp: 0) }
        XCTAssertEqual(Moment.names([e("Episode 2: Trams", 0), e("Ep 5", 1)]), "Ep 2, 5")
        XCTAssertEqual(Moment.names([e("第2集", 0), e("第5集 电车", 1)], in: .chinese), "第 2、5 集")
        XCTAssertEqual(Moment.names([e("Episode 2", 0), e("Trams", 1)]).prefix(6), "Ep 2, ")
        XCTAssertTrue(Moment.names((0..<5).map { e("Trams", Double($0)) }).hasSuffix(" and 2 more"))
    }

    /// How two points relate was wrong too often in version 1 to be shown by a later one.
    func testConnectionsAnOlderVersionMadeAreMadeAgain() async throws {
        try await fileTwo(subjects: [subject(round, "N1", sell, "A1")], links: [link("same_point", round, "N1", "for", sell, "A1", "for")])
        let before = connections
        XCTAssertEqual(before.links.count, 2)
        XCTAssertEqual(before.filed.count, 2)
        let file = project.dir.appendingPathComponent("themes.json")
        var saved = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any])
        saved["version"] = ProjectConnections.version - 1
        try JSONSerialization.data(withJSONObject: saved).write(to: file)
        XCTAssertEqual(connections.links.map(\.kind), [.alsoDiscussed])
        XCTAssertEqual(connections.themes, before.themes, "a theme stays until it is found again")
        XCTAssertEqual(project.waiting(index, connections).map(\.session), ["one", "two", "three"])
    }

    // MARK: In the background

    private func wait(_ f: ProjectFiler, for saves: Int) async {
        for _ in 0..<400 where f.saves < saves && f.problem.isEmpty { try? await Task.sleep(for: .milliseconds(5)) }
    }

    func testTheFilerDoesAllThatWaitAndCountsTheCostWithEachSession() async throws {
        look("A")
        decide(subjects: [subject(round, "N1", sell, "A1")])
        stand("Ben said two things about caps.")
        let filer = ProjectFiler()
        filer.config = { self.config }
        filer.unfinished = { ["three"] }
        filer.file(project.id)
        await wait(filer, for: 3)
        XCTAssertEqual(project.waiting(index, connections).map(\.session), ["three"], "someone is still talking there")
        XCTAssertEqual(pages.first?.stands?.count, 1)
        XCTAssertEqual(project.cost, 0)
        let two = SessionSummary.all(in: library).first { $0.id == "two" }
        XCTAssertGreaterThan(two?.costUSD ?? 0, 0)
    }

    func testTheFilerStopsWithoutAConnectionAndWaitsWhileListening() async throws {
        let filer = ProjectFiler()
        filer.config = { self.config }
        filer.mayRun = { false }
        filer.file(project.id)
        try await Task.sleep(for: .milliseconds(50))
        XCTAssertEqual(project.waiting(index, connections).count, 3)
        filer.mayRun = { true }
        claude.reply[.fileLook] = { _ in throw StandInClaude.offline }
        filer.file(project.id)
        await wait(filer, for: 9)
        XCTAssertNotNil(filer.problem[project.id])
        XCTAssertEqual(project.waiting(index, connections).map(\.session), ["two", "three"])
    }
}
