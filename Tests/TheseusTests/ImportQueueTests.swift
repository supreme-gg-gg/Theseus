import Foundation
import XCTest
@testable import Theseus

/// The queue of recordings to import: one at a time, after anyone who is listening, and nothing lost by a quit.
final class ImportQueueTests: ImportTestCase {
    private var library: URL { dir.appendingPathComponent("library") }
    private var trashed: [URL] = []
    private var done: [(ready: [String], stopped: [String])] = []
    /// Titles in the order they started.
    private var started: [String] = []

    override func setUp() async throws {
        try await super.setUp()
        Session.libraryOverride = library
    }
    override func tearDown() async throws {
        Session.libraryOverride = nil
        try await super.tearDown()
    }

    private func queue() -> ImportQueue {
        let q = ImportQueue()
        q.prepare = { [self] r in started.append(r.session.meta.title); _ = ready(r) }
        q.trash = { [self] url in
            trashed.append(url)
            try FileManager.default.moveItem(at: url, to: dir.appendingPathComponent("trash-\(trashed.count)"))
        }
        q.onAllDone = { [self] in done.append(($0.map(\.title), $1.map(\.title))) }
        return q
    }
    private func item(_ title: String, _ audio: URL? = nil) -> ImportItem {
        ImportItem(title: title, date: recorded, seconds: 600, audio: (audio ?? self.audio).path)
    }
    private func until(_ what: String, line: UInt = #line, _ done: () -> Bool) async {
        for _ in 0..<2000 where !done() { try? await Task.sleep(for: .milliseconds(5)) }
        XCTAssertTrue(done(), "never: \(what)", line: line)
    }
    private func states(_ q: ImportQueue) -> [ImportItem.State] { q.items.map(\.state) }
    /// Holds every call of this kind until it is let go.
    private func gate(_ call: StandInClaude.Call) -> (waiting: () -> Bool, open: () -> Void) {
        let gate = Gate(), reply = claude.reply[call]!
        claude.reply[call] = { body in
            await gate.pass()
            try Task.checkCancellation()
            return try await reply(body)
        }
        return ({ gate.held }, { gate.isOpen = true })
    }
    @MainActor private final class Gate {
        var isOpen = false, held = false
        func pass() async { while !isOpen, !Task.isCancelled { held = true; try? await Task.sleep(for: .milliseconds(2)) } }
    }

    func testAnItemsLanguageReachesItsSession() async throws {
        let q = queue()
        var chinese = item("中文")
        chinese.language = "zh-Hans"
        XCTAssertTrue(q.add([chinese, item("English")]))
        await until("both are ready") { self.states(q) == [.finished, .finished] }
        XCTAssertEqual(q.items.map { SessionLanguage.saved($0.folder.flatMap { Files.readJSON(self.library.appendingPathComponent($0).appendingPathComponent("meta.json"), as: SessionMeta.self) }?.language) }, [.chinese, .english])
        // A list saved before there was a choice.
        let old = #"{"id":"6F9619FF-8B86-D011-B42D-00C04FC964FF","title":"T","date":0,"seconds":1,"audio":"/a.mp3","state":"waiting"}"#
        XCTAssertNil(try JSONDecoder().decode(ImportItem.self, from: Data(old.utf8)).language)
        XCTAssertNil(try JSONDecoder().decode(ImportItem.self, from: Data(old.utf8)).project)
    }

    // MARK: Projects

    private func project(_ name: String) throws -> Project { try XCTUnwrap(Project.create(name: name, podcast: false)) }
    /// The project the session of the N-th import says it is in.
    private func home(_ q: ImportQueue, _ n: Int) throws -> String? {
        let dir = try XCTUnwrap(q.folder(of: q.items[n]))
        return try XCTUnwrap(Files.readJSON(dir.appendingPathComponent("meta.json"), as: SessionMeta.self)).project
    }

    func testAnImportGoesInItsProjectWhenItIsReady() async throws {
        let q = queue(), points = gate(.points), club = try project("Book Club")
        var newer = item("Newer"), older = item("Older")
        newer.project = club.id
        older.project = club.id
        older.date = recorded.addingTimeInterval(-86_400)
        // Whoever is told that it is ready finds it in the project already.
        var inIt: [Int] = []
        q.onEnd = { _, _ in inIt.append(club.index.entries.count) }
        XCTAssertTrue(q.add([newer, older, item("No project")]))
        await until("the points are being read") { points.waiting() }
        XCTAssertNil(try home(q, 0), "not before it is ready")
        XCTAssertTrue(club.index.entries.isEmpty)
        points.open()
        await until("all are ready") { self.states(q) == [.finished, .finished, .finished] }
        XCTAssertEqual(try [home(q, 0), home(q, 1), home(q, 2)], [club.id, club.id, nil])
        XCTAssertEqual(club.index.entries.map(\.title), ["Older", "Newer"], "by the day they were recorded")
        XCTAssertFalse(try XCTUnwrap(club.index.entries.first).topics.isEmpty)
        XCTAssertEqual(inIt, [1, 2, 2])
    }

    func testABatchIsComparedWithTheOthersOldestFirstOnceAllAreIn() async throws {
        let q = queue(), club = try project("Book Club"), filer = ProjectFiler()
        filer.config = { EngineConfig(profile: .mac) }
        filer.expectsMore = { q.expects(moreIn: $0) }
        var filed: [[String]] = []
        q.onEnd = { _, _ in
            filer.file(club.id)
            filed.append(Array(ProjectConnections(project: club).filed.keys))
        }
        claude.reply[.fileLook] = { _ in StandInClaude.json(#"{"pairs":[]}"#, model: "claude-haiku-5-5") }
        var newer = item("Newer"), older = item("Older"), paused = item("Another project's")
        newer.project = club.id
        older.project = club.id
        older.date = recorded.addingTimeInterval(-86_400)
        paused.project = "somewhere else"
        XCTAssertTrue(q.add([newer, older, paused]))
        await until("both are compared") { ProjectConnections(project: club).filed.count == 2 }
        XCTAssertEqual(filed.prefix(2), [[], []], "the first one waits for the second")
        let looks = zip(claude.calls, claude.bodies).filter { $0.0 == .fileLook }.map { "\($0.1)" }
        XCTAssertEqual(looks.count, 1, "the oldest has nothing to be compared with")
        XCTAssertTrue(looks.first?.contains("<new_conversation title=\\\"Newer") == true || looks.first?.contains("<new_conversation title=\"Newer") == true)
    }

    func testTheProjectCanChangeWhileItIsImported() async throws {
        let q = queue(), points = gate(.points), a = try project("A"), b = try project("B")
        var one = item("One")
        one.project = a.id
        XCTAssertTrue(q.add([one]))
        await until("the points are being read") { points.waiting() }
        q.setProject(SessionSummary.canonicalPath(try XCTUnwrap(q.folder(of: q.items[0]))), to: b.id)
        points.open()
        await until("it is ready") { self.states(q) == [.finished] }
        XCTAssertEqual(try home(q, 0), b.id)
        XCTAssertEqual([a.index.entries.count, b.index.entries.count], [0, 1])
    }

    /// Somebody put the session in another project while it was being made (the command line can, and so can a copy of the app).
    func testAnImportMovedByHandStaysWhereItIs() async throws {
        let q = queue(), points = gate(.points), a = try project("A"), b = try project("B")
        var one = item("One")
        one.project = a.id
        XCTAssertTrue(q.add([one]))
        await until("the points are being read") { points.waiting() }
        XCTAssertTrue(Project.put(sessionAt: try XCTUnwrap(q.folder(of: q.items[0])), in: b.id))
        points.open()
        await until("it is ready") { self.states(q) == [.finished] }
        XCTAssertEqual(try home(q, 0), b.id)
        XCTAssertEqual(a.index.entries.count, 0)
    }

    func testAnImportWhoseProjectIsGoneIsInNone() async throws {
        let q = queue(), points = gate(.points), a = try project("A")
        var one = item("One")
        one.project = a.id
        XCTAssertTrue(q.add([one]))
        await until("the points are being read") { points.waiting() }
        try FileManager.default.removeItem(at: a.dir)
        points.open()
        await until("it is ready") { self.states(q) == [.finished] }
        XCTAssertNil(try home(q, 0))
        XCTAssertFalse(FileManager.default.fileExists(atPath: a.dir.path), "the project doesn't come back")
    }

    func testACancelledImportLeavesNothingInItsProject() async throws {
        let q = queue(), points = gate(.points), a = try project("A")
        var one = item("One")
        one.project = a.id
        XCTAssertTrue(q.add([one]))
        await until("the points are being read") { points.waiting() }
        q.remove(q.items[0].id)
        await until("it is gone") { q.items.isEmpty && self.trashed.count == 1 }
        XCTAssertTrue(a.index.entries.isEmpty)
        XCTAssertTrue(a.sync(with: SessionSummary.all(in: library)).entries.isEmpty)
    }

    /// It was put in the project, and Theseus was quit before the list said that it is finished.
    func testAQuitRightAfterItWasPutInItsProject() async throws {
        let q = queue(), a = try project("A")
        var one = item("One")
        one.project = a.id
        XCTAssertTrue(q.add([one]))
        await until("it is ready") { self.states(q) == [.finished] }
        q.close()
        var saved = q.items
        saved[0].state = .waiting
        Files.writeJSON(saved, to: library.appendingPathComponent(ImportQueue.file))
        let again = queue()
        again.start()
        await until("it is ready again") { self.states(again) == [.finished] }
        XCTAssertEqual(try home(again, 0), a.id)
        XCTAssertEqual(a.index.entries.count, 1)
        XCTAssertEqual(SessionSummary.all(in: library).count, 1)
    }

    /// A project in the sidebar takes files from Finder and sessions from the list under it, and tells them apart.
    func testWhatIsDroppedOnAProject() async throws {
        func dropped(_ p: NSItemProvider) async throws -> ProjectDrop {
            try await withCheckedThrowingContinuation { c in _ = p.loadTransferable(type: ProjectDrop.self) { c.resume(with: $0) } }
        }
        let file = try await dropped(XCTUnwrap(NSItemProvider(contentsOf: audio)))
        guard case .file(let url) = file else { return XCTFail("\(file)") }
        XCTAssertEqual(url.lastPathComponent, audio.lastPathComponent)
        let session = try await dropped(NSItemProvider(object: "/library/s1" as NSString))
        XCTAssertEqual(session, .session(path: "/library/s1"))
    }

    func testOneAtATimeInOrderAndOneNotice() async throws {
        let q = queue(), points = gate(.points)
        XCTAssertFalse(q.hasWork)
        XCTAssertTrue(q.add([item("One"), item("Two")]))
        XCTAssertTrue(q.add([item("Three")]))
        await until("the first import reads its points", points.waiting)
        XCTAssertEqual(started, ["One"], "the others wait")
        XCTAssertTrue(q.hasWork && q.keepsAwake)
        let path = SessionSummary.canonicalPath(try XCTUnwrap(q.folder(of: q.items[0])))
        XCTAssertTrue(q.isUnfinished(path))
        XCTAssertTrue(q.session(at: path) === q.runner?.session, "opening it early shows the one that fills in")
        points.open()
        await until("all three are ready") { states(q) == [.finished, .finished, .finished] }
        await until("the notice") { !done.isEmpty }
        XCTAssertEqual(started, ["One", "Two", "Three"])
        XCTAssertEqual(done.map(\.ready), [["One", "Two", "Three"]], "one notice for all")
        XCTAssertFalse(q.hasWork || q.keepsAwake)
        XCTAssertEqual(SessionSummary.all(in: library).map(\.createdAt), [recorded, recorded, recorded])
        // Opened once, it leaves the list; the session stays.
        XCTAssertTrue(q.opened(path))
        XCTAssertFalse(q.opened(path))
        XCTAssertEqual(q.items.map(\.title), ["Two", "Three"])
        XCTAssertEqual(SessionSummary.all(in: library).count, 3)
    }

    func testSomeoneListeningComesFirst() async throws {
        let q = queue(), points = gate(.points)
        q.liveSession = true
        _ = q.add([item("One")])
        try await Task.sleep(for: .milliseconds(50))
        XCTAssertEqual(started, [], "nothing starts while someone is listening")
        q.liveSession = false
        await until("it reads its points", points.waiting)
        q.liveSession = true
        XCTAssertEqual(q.runner?.status, .paused)
        XCTAssertFalse(q.keepsAwake)
        points.open()
        try await Task.sleep(for: .milliseconds(100))   // calls that were running finish
        let calls = claude.calls.count
        try await Task.sleep(for: .milliseconds(150))
        XCTAssertEqual(claude.calls.count, calls, "no new calls")
        XCTAssertEqual(states(q), [.waiting])
        q.liveSession = false
        await until("it goes on by itself") { states(q) == [.finished] }
    }

    func testAQuitCostsNothing() async throws {
        let first = queue(), points = gate(.points)
        _ = first.add([item("One"), item("Two")])
        await until("it reads its points", points.waiting)
        await until("the claims are done") { claude.count(.triage) >= 10 }
        try await Task.sleep(for: .milliseconds(50))
        let topics = claude.count(.whereNow), claims = claude.count(.triage), folder = first.items[0].folder
        first.close()
        points.open()
        try await Task.sleep(for: .milliseconds(50))

        let q = queue()
        XCTAssertEqual(q.items.map(\.title), ["One", "Two"])
        XCTAssertEqual(q.items[0].folder, folder)
        q.start()
        await until("One is ready") { states(q)[0] == .finished }
        XCTAssertEqual(started, ["One", "One"] + started.dropFirst(2))
        await until("both are ready") { states(q) == [.finished, .finished] }
        XCTAssertEqual(claude.count(.whereNow), 2 * topics, "the topics found before the quit weren't paid for again")
        XCTAssertEqual(claude.count(.triage), 2 * claims)
        XCTAssertEqual(SessionSummary.all(in: library).count, 2, "it went on in the same session")
        XCTAssertEqual(Set(SessionSummary.all(in: library).map(\.lines)), [length])
    }

    func testPausedStaysPausedAfterAQuitAndHoldsTheOthers() async throws {
        let first = queue(), points = gate(.points)
        _ = first.add([item("One"), item("Two")])
        await until("it reads its points", points.waiting)
        first.pause(first.items[0].id)
        XCTAssertEqual(first.runner?.status, .paused)
        XCTAssertFalse(first.hasWork, "a paused import doesn't keep Theseus open")
        first.close()
        points.open()
        try await Task.sleep(for: .milliseconds(50))

        let q = queue()
        q.start()
        try await Task.sleep(for: .milliseconds(100))
        XCTAssertEqual(started, ["One"])
        q.resume(q.items[0].id)
        await until("both are ready") { states(q) == [.finished, .finished] }
        XCTAssertEqual(started, ["One", "One", "Two"])
    }

    func testOneThatFailsDoesntStopTheOthers() async throws {
        let gone = dir.appendingPathComponent("gone.mp3")
        let q = queue()
        _ = q.add([item("Gone", gone), item("Two")])
        await until("the second is ready") { states(q) == [.stopped, .finished] }
        await until("the notice") { !done.isEmpty }
        XCTAssertEqual(done[0].stopped, ["Gone"])
        XCTAssertTrue(try XCTUnwrap(q.items[0].problem).contains("isn't there"))
        // Put back, Try Again works.
        try Data("not really audio".utf8).write(to: gone)
        q.retry(q.items[0].id)
        await until("it is ready too") { states(q) == [.finished, .finished] }
        XCTAssertNil(q.items[0].problem)
        XCTAssertEqual(done.last?.ready, ["Gone"], "only what is new")
    }

    func testAMovedRecordingIsFound() async throws {
        let q = queue(), at = dir.appendingPathComponent("moved.mp3"), other = dir.appendingPathComponent("first.mp3")
        try Data("not really audio".utf8).write(to: at)
        q.liveSession = true
        _ = q.add([item("One", at)])
        try FileManager.default.moveItem(at: at, to: other)
        q.liveSession = false
        await until("it is ready") { states(q) == [.finished] }
        XCTAssertEqual(q.items[0].problem, nil)
    }

    func testNoCreditStopsThemAllAndTryAgainStartsThemAll() async throws {
        let points = claude.reply[.points]!
        claude.reply[.points] = { _ in throw LLMError(kind: .api, message: "Your credit balance is too low.", status: 400) }
        let q = queue()
        _ = q.add([item("One"), item("Two")])
        await until("both stopped") { states(q) == [.stopped, .stopped] }
        XCTAssertEqual(started, ["One"], "the second would only get as far")
        XCTAssertTrue(q.items.allSatisfy { $0.problem?.contains("no credit") == true })
        claude.reply[.points] = points
        q.retry(q.items[1].id)
        await until("both are ready") { states(q) == [.finished, .finished] }
    }

    func testALostConnectionIsWaitedOut() async throws {
        let points = claude.reply[.points]!
        var offline = true
        claude.reply[.points] = { body in if offline { throw StandInClaude.offline }; return try await points(body) }
        let q = queue()
        _ = q.add([item("One")])
        await until("it waits") { if case .waiting = q.runner?.status { true } else { false } }
        try await Task.sleep(for: .milliseconds(50))
        XCTAssertEqual(states(q), [.waiting])
        XCTAssertTrue(q.hasWork)
        offline = false
        await until("it is ready") { states(q) == [.finished] }
    }

    func testCancelMovesTheUnfinishedSessionToTheTrash() async throws {
        let q = queue(), points = gate(.points)
        var told: [URL] = []
        q.onTrash = { told.append($0) }
        _ = q.add([item("One"), item("Two"), item("Three")])
        await until("it reads its points", points.waiting)
        let folder = try XCTUnwrap(q.folder(of: q.items[0]))
        q.remove(q.items[1].id)   // hasn't started: there is nothing to throw away
        XCTAssertEqual(q.items.map(\.title), ["One", "Three"])
        XCTAssertEqual(trashed, [])
        q.remove(q.items[0].id)
        points.open()
        await until("the last is ready") { states(q) == [.finished] }
        XCTAssertEqual(q.items.map(\.title), ["Three"])
        XCTAssertEqual(trashed, [folder])
        XCTAssertEqual(told, [folder], "the app hears of it first, in case it is open")
        XCTAssertFalse(FileManager.default.fileExists(atPath: folder.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: audio.path), "the recording is never touched")
        // Taking a finished one off the list keeps its session.
        q.remove(q.items[0].id)
        XCTAssertEqual(trashed.count, 1)
        XCTAssertEqual(SessionSummary.all(in: library).count, 1)
    }

    func testOnlyOneCopyOfTheseusImports() async throws {
        let q = queue(), points = gate(.points)
        _ = q.add([item("One")])
        let other = queue()
        XCTAssertTrue(other.items.isEmpty)
        XCTAssertFalse(other.add([item("Two")]), "the other copy would write over the list, and pay twice")
        points.open()
        await until("it is ready") { states(q) == [.finished] }
        q.close()
        XCTAssertTrue(other.add([item("Two")]), "once that one has quit")
        XCTAssertEqual(other.items.map(\.title), ["One", "Two"])
        await until("it is ready") { states(other) == [.finished, .finished] }
    }

    func testWhatTheNoticeSays() {
        func stopped(_ t: String) -> ImportItem { var i = item(t); i.problem = "No speech was found in this recording."; return i }
        XCTAssertEqual(ImportNotice.words([item("One")], []).0, "“One” is ready")
        XCTAssertEqual(ImportNotice.words([item("One"), item("Two")], []).0, "2 recordings are ready")
        XCTAssertEqual(ImportNotice.words([item("One")], [stopped("Two")]).1, "“Two” stopped: No speech was found in this recording.")
        XCTAssertEqual(ImportNotice.words([], [stopped("Two")]).0, "An import stopped")
    }
}
