import Foundation
import XCTest
@testable import Theseus

/// Asking about earlier sessions of a project, without paid calls: what the models get, and what code lets through.
@MainActor
final class ProjectMemoryTests: SessionTestCase {
    private var library: URL!
    private var project: Project!

    override func setUp() async throws {
        try await super.setUp()
        library = FileManager.default.temporaryDirectory.appendingPathComponent("memory-tests-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: library, withIntermediateDirectories: true)
        Session.libraryOverride = library
        dir = library.appendingPathComponent("today")
        project = try XCTUnwrap(Project.create(name: "Night Shift", podcast: true))
        try earlier("one", title: "Episode 1: Homes", ["Rent caps made owners sell, and I think they backfire.", "I don't see it, people got to stay."])
        try earlier("two", title: "Episode 2: Trams", ["The tram should be free for everyone.", "Free trams would be packed by eight."])
    }

    override func tearDown() async throws {
        Session.libraryOverride = nil
        try? FileManager.default.removeItem(at: library)
        try await super.tearDown()
    }

    /// Ben and Ana, thirty seconds a line, with small talk before and after what they came to say.
    private func earlier(_ id: String, title: String, _ said: [String], in project: Project? = nil, language: String? = nil) throws {
        let start = Date(timeIntervalSince1970: 1_780_000_000 + (id == "one" ? 0 : id == "two" ? 86_400 : 172_800))
        let all = (1...5).map { "Small talk number \($0) before it" } + said + (1...20).map { "More talk number \($0) after it" }
        func node(_ id: String, _ parent: String, _ type: NodeType, _ label: String, _ line: Int) -> MapNode {
            MapNode(id: id, parent: parent, type: type, label: label, summary: "", drift: .onTrack, evidence: .none, cardId: "", branchedFrom: "", firstLine: line)
        }
        var map = ArgumentMap()
        map.nodes = [node("root", "", .root, title, 0), node("t-main", "root", .thread, title, 6), node("c-main", "t-main", .claim, said[0], 6)]
        let file = SessionFile(meta: SessionMeta(id: id, title: title, createdAt: start, outline: "", proactivity: .balanced,
                                                 speakerNames: ["Speaker 1": "Ben", "Speaker 2": "Ana"], language: language),
                               lines: all.enumerated().map { TranscriptLine(n: $0 + 1, at: start.addingTimeInterval(Double($0) * 30), text: $1,
                                                                            source: .mic, speaker: $0 % 2 == 1 ? "Speaker 1" : "Speaker 2") },
                               cards: [], map: map, usage: [:], mapEdits: "")
        Project.put(sessionAt: try file.install().dir, in: self.project.id)
    }

    private func today(_ level: Proactivity = .balanced, inProject: Bool = true) -> Session {
        let s = session(level)
        if inProject { Project.put(sessionAt: s.dir, in: project.id) }
        return s
    }

    private static func picks(_ json: String, earlier: Bool = true) -> [String: Any] {
        StandInClaude.json(#"{"about_earlier": \#(earlier), "picks": [\#(json)]}"#)
    }
    private let capsPick = #"{"conversation": "A", "topic": "t-main", "lines": [6]}"#

    /// A card that rests on lines of earlier sessions: no web search.
    private static func answerCard(_ sources: [(String, String)], confidence: String = "high") -> [String: Any] {
        let card: [String: Any] = ["kind": "answer", "about": "rent caps", "headline": "Ben thought they backfire", "detail": "In Episode 1.",
                                   "verdict": "n/a", "confidence": confidence, "map_node_id": "c-main", "checks_node": false,
                                   "sources": sources.map { ["title": $0.1, "url": $0.0] }]
        return ["model": "claude-opus-5-5", "stop_reason": "tool_use",
                "content": [["type": "tool_use", "name": "show_cards", "input": ["cards": [card]]]], "usage": ["input_tokens": 1, "output_tokens": 1]]
    }

    private func text(_ body: [String: Any]?) -> String {
        guard let body, let d = try? JSONSerialization.data(withJSONObject: body, options: .withoutEscapingSlashes) else { return "" }
        return String(decoding: d, as: UTF8.self)
    }

    // MARK: Asking during a session

    func testAQuestionIsAnsweredFromAnEarlierEpisode() async throws {
        claude.reply[.lookup] = { _ in Self.picks(self.capsPick) }
        claude.reply[.ask] = { _ in Self.answerCard([("A6", "Rent caps made owners sell")]) }
        let s = today()
        s.ask("What did we say about rent caps?")
        await settle(s)
        let card = try XCTUnwrap(s.cards.first)
        let m = try XCTUnwrap(card.moments?.first)
        XCTAssertEqual([m.session, m.speaker, m.label()], ["one", "Ben", "Ep 1 · 2:30"])
        XCTAssertEqual(m.line, 6)
        XCTAssertEqual(card.confidence, .high)
        XCTAssertNil(card.unsearched, "it isn't general knowledge")
        XCTAssertNil(card.mapNodeId, "an id from another session's map means nothing here")

        let lookup = text(claude.bodies[0]), ask = text(claude.bodies[1])
        XCTAssertTrue(lookup.contains("Episode 1: Homes") && lookup.contains("Episode 2: Trams"), "it reads the whole index")
        XCTAssertFalse(lookup.contains("people got to stay"), "but no transcript")
        XCTAssertTrue(ask.contains("A6 Ben: Rent caps made owners sell"))
        XCTAssertFalse(ask.contains("Free trams"), "only what was picked is opened")
    }

    func testAQuoteNobodySaidIsNotShownAsSure() async throws {
        claude.reply[.lookup] = { _ in Self.picks(self.capsPick) }
        claude.reply[.ask] = { _ in Self.answerCard([("A6", "Rent caps are the best idea"), ("Z9", "Rent caps made owners sell")]) }
        let s = today()
        s.ask("What did we say about rent caps?")
        await settle(s)
        XCTAssertEqual(s.cards.first?.moments, [])
        XCTAssertEqual(s.cards.first?.confidence, .low)
    }

    func testAnUnsureAnswerWithAMadeUpQuoteIsMarked() async {
        claude.reply[.lookup] = { _ in Self.picks(self.capsPick) }
        claude.reply[.ask] = { _ in Self.answerCard([("A6", "Rent caps are the best idea")], confidence: "medium") }
        let s = today()
        s.ask("What did we say about rent caps?")
        await settle(s)
        XCTAssertEqual(s.cards.first?.confidence, .low)
    }

    func testNoRemindersOnQuiet() async {
        claude.reply[.triage] = { _ in self.triage(earlier: "What did Ben say about rent caps?") }
        let s = today(.quiet)
        await talk(s, after: 80, "Last time you argued caps backfire" + String(repeating: " and so on", count: 10))
        XCTAssertEqual(claude.calls, [.triage])
        XCTAssertFalse(text(claude.bodies[0]).contains(#""earlier""#), "it isn't even asked for")
        XCTAssertTrue(s.cards.isEmpty)
    }

    func testAskingWorksOnQuiet() async throws {
        claude.reply[.lookup] = { _ in Self.picks(self.capsPick) }
        claude.reply[.ask] = { _ in Self.answerCard([("A6", "Rent caps made owners sell")]) }
        let s = today(.quiet)
        s.ask("What did we say about rent caps?")
        await settle(s)
        s.addUtterance("Hey Theseus, what did Ben think of rent caps in episode one?", source: .mic)
        await settle(s)
        XCTAssertEqual(claude.count(.lookup), 2)
        XCTAssertEqual(s.cards.map { $0.moments?.map(\.line) }, [[6], [6]])
    }

    // MARK: Other languages

    private static let rentZh = "我认为房租管制会让房东把房子卖掉，结果适得其反。"

    /// An answer in Chinese from a Chinese episode: the quote is found with no spaces between words.
    func testAChineseSessionLooksThingsUpInChinese() async throws {
        try earlier("three", title: "第3集：房租", [Self.rentZh, "我不同意，租客能留下来。"], language: "zh-Hans")
        claude.reply[.lookup] = { _ in Self.picks(#"{"conversation": "C", "topic": "t-main", "lines": [6]}"#) }
        claude.reply[.ask] = { _ in Self.answerCard([("A6", "「房租管制会让房东把房子卖掉」")]) }
        let s = today()
        s.setLanguage(.chinese)
        s.ask("Ben 对房租管制怎么看？")
        await settle(s)
        let m = try XCTUnwrap(s.cards.first?.moments?.first)
        XCTAssertEqual([m.quote, m.label(in: .chinese), m.label()], ["房租管制会让房东把房子卖掉", "第 3 集 · 2:30", "Ep 3 · 2:30"])
        for b in claude.bodies { XCTAssertTrue(text(b).contains("this discussion is held in Simplified Chinese")) }
        XCTAssertFalse(text(claude.bodies.last).contains("held in another language"), "both are in Chinese")
    }

    func testNothingFoundIsSaidInTheSessionsLanguage() async throws {
        claude.reply[.lookup] = { _ in Self.picks("") }
        let s = today()
        s.setLanguage(.chinese)
        s.ask("我们聊过核电吗？")
        await settle(s)
        XCTAssertEqual(s.cards.first?.headline, "往期节目中未找到")
        XCTAssertEqual(s.cards.first?.detail, "已查看 2 期节目的话题和要点，没有找到。一带而过的内容可能会漏掉。")
    }

    /// A project can hold sessions in different languages: the answer on its page is in the question's.
    func testAnAnswerOnThePageIsInTheQuestionsLanguage() async throws {
        try earlier("three", title: "第3集：房租", [Self.rentZh, "我不同意，租客能留下来。"], language: "zh-Hans")
        claude.reply[.lookup] = { _ in Self.picks(#"{"conversation": "C", "topic": "t-main", "lines": [6]}"#) }
        claude.reply[.memory] = { _ in self.reminder("房租管制会让房东把房子卖掉") }
        let page = ProjectAnswers(project, config: EngineConfig(profile: .mac))
        await page.ask("What does Ben think of rent caps?")
        XCTAssertFalse(claude.bodies.contains { text($0).contains("this discussion is held in") }, "an English question sends the English prompts")
        XCTAssertTrue(text(claude.bodies.last).contains("Write the headline and the detail in English"))
        await page.ask("Ben 对房租管制怎么看？")
        XCTAssertTrue(text(claude.bodies.last).contains("this discussion is held in Simplified Chinese"))

        claude.reply[.lookup] = { _ in Self.picks(self.capsPick) }
        claude.reply[.memory] = { _ in self.reminder("Rent caps made owners sell") }
        await page.ask("What does Ben think of rent caps?")
        XCTAssertFalse(text(claude.bodies.last).contains("held in another language"), "nothing is added to English about English")
    }

    func testTheLanguageOfAQuestion() {
        for q in ["What did we say about rent caps?", "rent caps?", "What did 小王 say?", "", "2 or 3?"] { XCTAssertEqual(SessionLanguage.of(q), .english, q) }
        for q in ["房租管制我们聊过什么", "Priya 说了什么？", "Ben 对 rent cap 的看法？", "核电？"] { XCTAssertEqual(SessionLanguage.of(q), .chinese, q) }
    }

    func testAnswersThatCannotBeReadAreSetAside() throws {
        let file = project.dir.appendingPathComponent("answers.json")
        try Data("not json".utf8).write(to: file)
        XCTAssertTrue(ProjectAnswers(project).answers.isEmpty)
        let kept = try FileManager.default.contentsOfDirectory(atPath: project.dir.path).filter { $0.hasSuffix(".bad") }
        XCTAssertEqual(kept.count, 1)
    }

    func testASubjectThatNeverCameUpSaysSo() async {
        claude.reply[.lookup] = { _ in Self.picks("") }
        let s = today()
        s.ask("What did we say about whales?")
        await settle(s)
        XCTAssertEqual(s.cards.map(\.headline), ["Not found in earlier episodes"])
        XCTAssertTrue(s.cards[0].detail.contains("the 2 episodes"))
        XCTAssertEqual(claude.count(.ask), 0, "nothing to answer from, nothing to pay for")
    }

    /// "It never came up" isn't claimed of what nobody read: part of an earlier session isn't on its map.
    func testAStretchThatIsNotOnTheMapIsListedAndOwnedUpTo() async throws {
        let file = library.appendingPathComponent("two/map.json")
        var map = try XCTUnwrap(Files.readJSON(file, as: ArgumentMap.self))
        map.unread = Array(20...24)
        Files.writeJSON(map, to: file)
        Project.refresh(sessionAt: library.appendingPathComponent("two"))
        claude.reply[.lookup] = { _ in Self.picks("") }
        let s = today()
        s.ask("What did we say about whales?")
        await settle(s)
        XCTAssertEqual(s.cards.map(\.headline), ["Not found, but not everything could be read"])
        XCTAssertTrue(s.cards[0].detail.contains("Part of Ep 2 couldn't be read"))
        XCTAssertTrue(text(claude.bodies[0]).contains("unread-20, from line 20: Not summarised. Starts: “More talk number 13"))

        // The lookup can open it like any topic.
        claude.reply[.lookup] = { _ in Self.picks(#"{"conversation": "B", "topic": "unread-20", "lines": []}"#) }
        claude.reply[.ask] = { _ in Self.answerCard([("A22", "More talk number 15 after it")]) }
        s.ask("What did we say after it?")
        await settle(s)
        XCTAssertEqual(s.cards.first { $0.question == "What did we say after it?" }?.moments?.map(\.line), [22])
    }

    func testAnIndexFromAnOlderVersionIsBuiltAgainDuringASession() async throws {
        var old = project.index
        old.version = nil
        Files.writeJSON(old, to: project.dir.appendingPathComponent("index.json"))
        XCTAssertTrue(project.index.entries.isEmpty)
        claude.reply[.lookup] = { _ in Self.picks(self.capsPick) }
        claude.reply[.ask] = { _ in Self.answerCard([("A6", "Rent caps made owners sell")]) }
        let s = today()
        s.ask("What did we say about rent caps?")
        await settle(s)
        XCTAssertEqual(s.cards.first?.moments?.count, 1)
    }

    func testASessionWithoutAMapIsNotClaimedToBeSearched() throws {
        let two = library.appendingPathComponent("two")
        Files.writeJSON(ArgumentMap(), to: two.appendingPathComponent("map.json"))
        let entry = try XCTUnwrap(ProjectIndex.Entry(sessionAt: two))
        XCTAssertTrue(entry.topics.isEmpty)
        XCTAssertLessThanOrEqual(try XCTUnwrap(entry.unread).count, ProjectIndex.maxUnread)
        XCTAssertEqual(entry.unread?.first?.line, 1)
    }

    /// A session saved before the map kept them: what its call log says was declined.
    func testDeclinedLinesOfAnOlderSessionComeFromItsCallLog() throws {
        let two = library.appendingPathComponent("two")
        let calls = [("where", 10, "continue"), ("points", 10, "1 added"), ("where", 14, "continue"), ("points", 14, "refused"),
                     ("where", 20, "continue"), ("points", 20, "0 added"), ("where", 27, "failed")]
        try calls.map { #"{"theseus.step": "\#($0.0)", "theseus.line": \#($0.1), "theseus.outcome": "\#($0.2)"\#($0.2 == "refused" ? #", "error.type": "refusal""# : $0.2 == "failed" ? #", "error.type": "network""# : "")}"# + "\n" }.joined()
            .write(to: two.appendingPathComponent("calls.jsonl"), atomically: true, encoding: .utf8)
        XCTAssertEqual(ProjectIndex.Entry(sessionAt: two)?.unread?.map(\.line), [11, 21])
    }

    func testNamesOnlyAPointsSummaryHas() {
        let found = ProjectIndex.Entry.names(in: ["Steve cites David Bellamy, who built viruses; Anthropic's filters blocked it.", "Nobody at Google Brain agreed."],
                                             besides: "Google Brain")
        XCTAssertEqual(found, ["David Bellamy", "Anthropic"])
        XCTAssertEqual(ProjectIndex.Entry.names(in: ["小王提到Kubernetes，也谈到 David Bellamy 的看法"], besides: ""), ["Kubernetes", "David Bellamy"])
    }

    func testOtherQuestionsWorkAsBefore() async {
        claude.reply[.lookup] = { _ in Self.picks(self.capsPick, earlier: false) }
        claude.reply[.ask] = { _ in StandInClaude.card("Rents rose 8%") }
        let s = today()
        s.ask("How much did rents rise?")
        await settle(s)
        XCTAssertEqual(s.cards.map(\.headline), ["Rents rose 8%"])
        XCTAssertNil(s.cards[0].moments)
        XCTAssertFalse(text(claude.bodies.last).contains("earlier_conversations"))
    }

    func testNoLookupWithoutAProjectOrWhenItFails() async {
        claude.reply[.ask] = { _ in StandInClaude.card("Rents rose 8%") }
        let s = today(inProject: false)
        s.ask("What did we say about rent caps?")
        await settle(s)
        XCTAssertEqual(claude.calls, [.ask])
        Project.put(sessionAt: s.dir, in: project.id)
        claude.reply[.lookup] = { _ in throw StandInClaude.offline }
        s.ask("What did we say about rent caps?")
        await settle(s)
        XCTAssertEqual(claude.calls, [.ask, .lookup, .ask])
        XCTAssertEqual(s.cards.count, 2)
    }

    func testWhatIsKeptOutIsNotLookedThrough() async {
        project.keptOut = [.init(session: "one"), .init(session: "two", topic: "t-main")]
        project.save()
        let s = today()
        claude.reply[.ask] = { _ in StandInClaude.card("Rents rose 8%") }
        s.ask("What did we say about rent caps?")
        await settle(s)
        XCTAssertEqual(claude.calls, [.ask], "nothing is left to look through")
    }

    // MARK: "Earlier we mentioned…"

    private func triage(earlier: String) -> [String: Any] {
        StandInClaude.json(#"{"check": false, "claim": "", "priority": "normal", "map_node_id": "", "label": "", "earlier": "\#(earlier)"}"#)
    }
    private func reminder(_ quote: String, found: Bool = true) -> [String: Any] {
        StandInClaude.json(#"{"found": \#(found), "headline": "Ben: caps backfire", "detail": "In Episode 1.", "moments": [{"ref": "A6", "quote": "\#(quote)"}]}"#,
                           model: "claude-opus-5-5")
    }

    func testAReferenceToAnEarlierEpisodeShowsTheMoment() async throws {
        claude.reply[.triage] = { _ in self.triage(earlier: "What did Ben say about rent caps?") }
        claude.reply[.lookup] = { _ in Self.picks(self.capsPick) }
        claude.reply[.memory] = { _ in self.reminder("Rent caps made owners sell") }
        let s = today()
        await talk(s, "As Ben said last time about rent caps")
        XCTAssertEqual(claude.calls, [.triage, .lookup, .memory], "noticing it takes no call of its own")
        let card = try XCTUnwrap(s.cards.first)
        XCTAssertEqual([card.originLabel(in: .english), card.moments?.first?.label()], ["From earlier", "Ep 1 · 2:30"])

        // The same moment once is enough.
        await talk(s, "As I said, Ben was against rent caps")
        XCTAssertEqual(s.cards.count, 1)
        // And it is nobody's claim in this session: the checks never see it.
        XCTAssertFalse(text(claude.bodies.last { StandInClaude.kind($0) == .triage }).contains("caps backfire"))
        XCTAssertTrue(s.recap.checked.isEmpty)
    }

    /// Asked for a moment ago, then noticed as well: mostly the same lines, so one card is enough.
    func testAReminderThatRepeatsAnAnswerShowsNothing() async {
        claude.reply[.triage] = { _ in self.triage(earlier: "What did Ben say about rent caps?") }
        claude.reply[.lookup] = { _ in Self.picks(self.capsPick) }
        claude.reply[.memory] = { _ in self.reminder("Rent caps made owners sell") }
        let s = today()
        await talk(s, "As Ben said last time about rent caps")
        XCTAssertEqual(s.cards.count, 1)
        // The same line again and one more: half of it is new, not most.
        claude.reply[.memory] = { _ in
            StandInClaude.json(#"{"found": true, "headline": "Ben: caps backfire", "detail": "", "moments": [{"ref": "A6", "quote": "Rent caps made owners sell"}, {"ref": "A7", "quote": "people got to stay"}]}"#, model: "claude-opus-5-5")
        }
        await talk(s, "And as Ben said before, caps")
        XCTAssertEqual(claude.count(.memory), 2)
        XCTAssertEqual(s.cards.count, 1)
    }

    /// Whatever comes before the first line, and however long the breaks are.
    func testAMomentHasTheTimeTheTranscriptShowsForItsLine() throws {
        let start = Date(timeIntervalSince1970: 1_780_000_000), s = "three"
        let at: [Double] = [20, 50, 4000, 4030]   // twenty seconds before the first line, then over an hour's break
        let folder = library.appendingPathComponent(s)
        var map = ArgumentMap()
        map.nodes = [MapNode(id: "root", parent: "", type: .root, label: "Q", summary: "", drift: .onTrack, evidence: .none, cardId: "", branchedFrom: "", firstLine: 0),
                     MapNode(id: "t", parent: "root", type: .thread, label: "T", summary: "", drift: .onTrack, evidence: .none, cardId: "", branchedFrom: "", firstLine: 1)]
        let file = SessionFile(meta: SessionMeta(id: s, title: s, createdAt: start, outline: "", proactivity: .balanced),
                               lines: at.enumerated().map { TranscriptLine(n: $0 + 1, at: start.addingTimeInterval($1), text: ["The city capped rents early", "Nobody built anything afterwards", "We had lunch and returned", "Permits came back in spring"][$0], source: .mic) },
                               cards: [], map: map, usage: [:], mapEdits: "")
        let dir = try file.install().dir
        let entry = try XCTUnwrap(ProjectIndex.Entry(sessionAt: dir))
        let recall = Recall.open([RecallPick(entry: entry, topic: entry.topics[0], lines: [])], aboutEarlier: true, from: ProjectIndex(entries: [entry]), in: folder.deletingLastPathComponent())
        let moments = try file.lines.map { try XCTUnwrap(recall.moment(ref: "A\($0.n)", quote: $0.text)) }
        XCTAssertEqual(moments.map { Moment.time($0.seconds) }, ["0:20", "0:50", "1:06:40", "1:07:10"])
        XCTAssertEqual(file.lines.map { $0.elapsed(since: start) }, ["0:00:20", "0:00:50", "1:06:40", "1:07:10"], "the transcript's own")
    }

    func testAnUnsureReminderShowsNothing() async {
        claude.reply[.triage] = { _ in self.triage(earlier: "What did Ben say about rent caps?") }
        claude.reply[.lookup] = { _ in Self.picks(self.capsPick) }
        let s = today(.eager)
        for reply in [reminder("Rent caps made owners sell", found: false), reminder("Nobody ever said these words")] {
            claude.reply[.memory] = { _ in reply }
            await talk(s, "As Ben said last time about rent caps")
        }
        XCTAssertEqual(claude.count(.memory), 2)
        XCTAssertTrue(s.cards.isEmpty)
    }

    func testRemindersShareTheLimitOnItsOwnChecks() async {
        claude.reply[.triage] = { _ in self.triage(earlier: "What did Ben say about rent caps?") }
        claude.reply[.lookup] = { _ in Self.picks("") }
        let s = today()
        for _ in 0..<5 { await talk(s, "As Ben said last time about rent caps") }
        XCTAssertEqual(claude.count(.lookup), Proactivity.balancedChecksPer10Min)
    }

    func testTriageAsksAboutEarlierOnlyInAProjectThatHasSome() async throws {
        claude.reply[.triage] = { _ in self.triage(earlier: "") }
        let alone = today(inProject: false)
        await talk(alone)
        XCTAssertFalse(text(claude.bodies.last).contains(#""earlier""#))
        Project.put(sessionAt: alone.dir, in: project.id)
        await talk(alone)
        XCTAssertTrue(text(claude.bodies.last).contains(#""earlier""#))
        for id in ["one", "two"] { Project.put(sessionAt: library.appendingPathComponent(id), in: nil) }
        await talk(alone)
        XCTAssertFalse(text(claude.bodies.last).contains(#""earlier""#))
    }

    // MARK: Asking on the project page

    func testAnswersOnThePageAreSavedWithTheProject() async throws {
        claude.reply[.lookup] = { _ in Self.picks(self.capsPick) }
        claude.reply[.memory] = { _ in self.reminder("Rent caps made owners sell") }
        let page = ProjectAnswers(project, config: EngineConfig(profile: .mac))
        let card = await page.ask("What does Ben think of rent caps?")
        XCTAssertEqual(card.moments?.map(\.line), [6])
        XCTAssertEqual(card.origin, .direct)
        claude.reply[.memory] = { _ in self.reminder("Nobody ever said these words") }
        let wrong = await page.ask("And Ana?")
        XCTAssertEqual(wrong.headline, "Not found in earlier episodes", "no quote holds up, so there is no answer")
        claude.reply[.lookup] = { _ in throw StandInClaude.offline }
        await page.ask("Anyone else?")

        let again = ProjectAnswers(project)
        XCTAssertEqual(again.answers.map(\.headline), ["Ben: caps backfire", "Not found in earlier episodes", "Couldn't finish this one"])
        XCTAssertGreaterThan(project.cost, 0)
        again.remove(card.id)
        XCTAssertEqual(ProjectAnswers(project).answers.count, 2)
    }

    // MARK: What is opened

    func testAWindowFollowsAPointAndStaysInItsBudget() {
        let lines = (1...100).map { TranscriptLine(n: $0, at: .now, text: "ten words " + String(repeating: "x ", count: 8), source: .mic) }
        XCTAssertEqual(Recall.window(around: [50], in: lines, words: 1000), Set(48...57))
        let small = Recall.window(around: [50, 80], in: lines, words: 40)
        XCTAssertEqual(small, [49, 50, 51, 52], "the first place comes first")
        XCTAssertEqual(Recall.window(around: [0, 1, 500], in: lines, words: 1000), Set(1...8))
    }

    func testPicksThatAreNotInTheIndexAreDropped() throws {
        let index = project.index
        let dto = RecallPicksDTO(about_earlier: true, picks: [.init(conversation: "a", topic: "t-main", lines: [6, 900, -1]),
                                                              .init(conversation: "A", topic: "t-main", lines: []),
                                                              .init(conversation: "C", topic: "t-main", lines: []),
                                                              .init(conversation: "B", topic: "t-made-up", lines: [])])
        let picks = Project.picks(dto, in: index)
        XCTAssertEqual(picks.map(\.entry.session), ["one"])
        XCTAssertEqual(picks[0].lines, [6])
        XCTAssertEqual([0, 25, 26, 27].map(Recall.letter), ["A", "Z", "AA", "AB"])
    }

    func testAnOlderSessionsCardsStillOpen() throws {
        let old = #"[{"id":"card-1","createdAt":"2026-12-01T10:00:00Z","origin":"direct","kind":"answer","about":"a","headline":"h","detail":"d","verdict":"n/a","confidence":"high","sources":[],"pinned":false,"dismissed":false}]"#
        let d = JSONDecoder(); d.dateDecodingStrategy = .iso8601
        XCTAssertNil(try d.decode([Card].self, from: Data(old.utf8))[0].moments)
    }
}
