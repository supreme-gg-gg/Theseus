import Foundation
import XCTest
@testable import Theseus

/// A made-up recording: ten minutes, three topics one after the other, two speakers.
@MainActor
class ImportTestCase: SessionTestCase {
    let recorded = Date(timeIntervalSince1970: 1_706_011_200)   // 23 January 2024
    let length = 60, perTopic = 20
    var audio: URL { dir.appendingPathComponent("talk.mp3") }
    var out: URL { dir.appendingPathComponent("run") }

    override func setUp() async throws {
        try await super.setUp()
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try Data("not really audio".utf8).write(to: audio)
        answer()
    }

    // MARK: The recording and its replies

    func word(_ i: Int) -> String {
        let c = Array("bdfgklmnprst"), v = Array("aeiou")
        return String([c[i % 12], v[i / 12 % 5], c[i / 60 % 12], v[(i + 2) % 5], c[(i * 7 + 3) % 12]])
    }
    func line(_ n: Int, _ text: String? = nil) -> TimedUtterance {
        TimedUtterance(text: text ?? (0..<30).map { word(n * 31 + $0) }.joined(separator: " ") + ".", start: Double(n - 1) * 10, end: Double(n - 1) * 10 + 9,
                       speaker: "Speaker \(n % 2 + 1)")
    }
    var talk: [TimedUtterance] { (1...length).map { line($0) } }

    func text(_ body: [String: Any]) -> String {
        let content = (body["messages"] as? [[String: Any]])?.first?["content"] as? [[String: Any]]
        return (content ?? []).compactMap { $0["text"] as? String }.joined(separator: "\n")
    }
    /// The numbers of the lines shown as new.
    func new(_ text: String) -> [Int] {
        text.split(separator: "\n").filter { $0.contains(#/^L\d+ \[/#) && !$0.hasSuffix("(context)") }.compactMap { Int($0.dropFirst().prefix { $0.isNumber }) }
    }
    func topic(_ n: Int) -> Int { (n - 1) / perTopic + 1 }
    func topicRead(_ text: String) -> Int { Int(text.matches(of: #/\(id t-(\d)\)/#).last?.1 ?? "") ?? 0 }

    func answer() {
        claude.reply[.whereNow] = { [self] body in
            let n = new(text(body)), last = n.last!, t = topic(last)
            let first = n.first { topic($0) == t }!
            return StandInClaude.json(#"{"route": "new", "new_topic_id": "t-\#(t)", "new_topic_label": "\#(word(t)) \#(word(t + 70))", "from_line": \#(first), "current_node_id": ""}"#)
        }
        claude.reply[.points] = { [self] body in
            if isLastLook(body) { return StandInClaude.json(#"{"ops": [], "topic_summary": "What was said.", "central_question": ""}"#) }
            let n = new(text(body))[0]
            return StandInClaude.json(#"{"ops": [{"op": "add", "id": "c-\#(n)", "parent": "", "type": "claim", "label": "\#(word(n * 3)) \#(word(n * 5 + 200)) \#(word(n * 7 + 400))", "first_line": \#(n)}], "topic_summary": "What was said.", "central_question": "Should cities cap the rent?"}"#)
        }
        claude.reply[.merge] = { _ in StandInClaude.json(#"{"topic_summary": "", "ops": []}"#) }
        claude.reply[.tidy] = { _ in StandInClaude.json(#"{"central_question": "Do rent caps work?", "ops": []}"#) }
        claude.reply[.triage] = { [self] body in
            let n = new(text(body)).last ?? 0
            return StandInClaude.claim("\(word(n + 100)) \(word(n * 3 + 300)) \(word(n * 5 + 500))")
        }
    }

    func runner(_ lines: [TimedUtterance]? = nil) throws -> ImportRunner {
        ready(try ImportRunner(audio: audio, dir: out, date: recorded, language: .english, seconds: 600), lines)
    }
    func ready(_ r: ImportRunner, _ lines: [TimedUtterance]? = nil) -> ImportRunner {
        let lines = lines ?? talk
        r.source = { _, _, _ in
            AsyncThrowingStream { s in
                for l in lines { s.yield(.lines([l])) }
                s.yield(.progress(1))
                s.finish()
            }
        }
        r.wait = { _ in await Task.yield(); try Task.checkCancellation() }
        return r
    }
    /// The last look at a topic, for a main point its reads missed.
    func isLastLook(_ body: [String: Any]) -> Bool { text(body).contains("This is the last look before the topic is finished") }
    /// The new lines of each read of a topic, without that last look.
    func reads(from: Int = 0) -> [[Int]] {
        claude.calls.indices.dropFirst(from).filter { claude.calls[$0] == .points && !isLastLook(claude.bodies[$0]) }.map { new(text(claude.bodies[$0])) }
    }
    func logged(in dir: URL) -> [String: Int] {
        let log = (try? String(contentsOf: dir.appendingPathComponent("calls.jsonl"), encoding: .utf8)) ?? ""
        let steps = log.split(separator: "\n").compactMap { (try? JSONSerialization.jsonObject(with: Data($0.utf8)) as? [String: Any])?["theseus.step"] as? String }
        return Dictionary(steps.map { ($0, 1) }, uniquingKeysWith: +)
    }
    func shape(_ m: ArgumentMap) -> Set<String> { Set(m.nodes.map { "\($0.id) < \($0.parent): \($0.label)" }) }
}

/// `ImportRunner`: one recording from start to end, and what goes wrong on the way.
final class ImportTests: ImportTestCase {
    // MARK: A whole import

    func testARecordingBecomesASession() async throws {
        let before = try Data(contentsOf: audio)
        var running = 0, most = 0
        let points = claude.reply[.points]!
        claude.reply[.points] = { body in
            await MainActor.run { running += 1; most = max(most, running) }
            try await Task.sleep(for: .milliseconds(20))
            await MainActor.run { running -= 1 }
            return try await points(body)
        }
        let r = try runner()
        await r.run()
        XCTAssertEqual(r.status, .finished)
        XCTAssertEqual(r.progress, 1)
        XCTAssertEqual(most, 3, "all three topics at once")

        // Topics first, then points, then one last pass. Each topic is tidied once.
        let map = claude.calls.filter { $0 != .triage }
        XCTAssertLessThan(try XCTUnwrap(map.lastIndex(of: .whereNow)), try XCTUnwrap(map.firstIndex(of: .points)))
        XCTAssertEqual(map.last, .tidy)
        XCTAssertEqual([claude.count(.merge), claude.count(.tidy)], [3, 1])
        XCTAssertEqual(claude.count(.check) + claude.count(.ask) + claude.count(.note) + claude.count(.refresh), 0, "no cards, no notes")
        XCTAssertEqual(reads().flatMap { $0 }.sorted(), Array(1...length), "every line is read once")
        for t in 1...3 {
            let own = reads().flatMap { $0 }.filter { topic($0) == t }
            XCTAssertEqual(own, own.sorted(), "a topic is read in order")
        }

        // An ordinary session, on the day it was recorded.
        let s = try XCTUnwrap(Session.open(dir: out, tickInterval: nil))
        XCTAssertEqual(s.language, .english)
        XCTAssertNil(s.lastError)
        XCTAssertEqual(s.lines.map(\.text), talk.map(\.text))
        XCTAssertEqual(s.lines[0].speaker, "Speaker 2")
        XCTAssertEqual(s.lines[59].at, recorded.addingTimeInterval(590))
        XCTAssertEqual(s.meta.createdAt, recorded)
        XCTAssertEqual(s.meta.importedFrom, "talk.mp3")
        XCTAssertEqual(s.meta.proactivity, .quiet)
        XCTAssertEqual(s.map.topics.map(\.id), ["t-1", "t-2", "t-3"])
        XCTAssertEqual(s.map.centralQuestion, "Do rent caps work?")
        XCTAssertGreaterThan(s.claims.count, 3)
        XCTAssertTrue(s.cards.isEmpty && s.notes.isEmpty)
        XCTAssertEqual(try Data(contentsOf: audio), before)
        XCTAssertFalse(try FileManager.default.contentsOfDirectory(atPath: out.path).contains { $0.hasSuffix(".mp3") }, "the recording isn't copied")
    }

    func testAPointTheReadsMissedIsAddedAtTheEnd() async throws {
        let points = claude.reply[.points]!
        claude.reply[.points] = { [self] body in
            guard isLastLook(body) else { return try await points(body) }
            XCTAssertEqual(new(text(body)).count, perTopic, "everything said on the topic")
            let t = topicRead(text(body))
            // Only what is missing: it can't change what is there.
            return StandInClaude.json(#"{"ops": [{"op": "add", "id": "c-missed-\#(t)", "parent": "t-\#(t)", "type": "claim", "label": "\#(word(t * 13 + 801)) \#(word(t * 17 + 901))", "first_line": \#(t * perTopic - 1)}, {"op": "update", "id": "t-\#(t)", "label": "Something else"}], "topic_summary": "", "central_question": ""}"#)
        }
        let r = try runner()
        await r.run()
        XCTAssertEqual(r.status, .finished)
        XCTAssertEqual(Set(r.session.map.nodes.map(\.id).filter { $0.hasPrefix("c-missed") }), ["c-missed-1", "c-missed-2", "c-missed-3"])
        XCTAssertFalse(r.session.map.nodes.contains { $0.label == "Something else" })
        XCTAssertEqual(logged(in: out)["missing"], 3, "once for each topic")
    }

    func testTheWakePhraseIsOnlyTalkHere() async throws {
        var lines = talk
        lines[4] = line(5, "Hey Theseus, how much did rents rise last year in Vienna, and is that more than here?")
        let r = try runner(lines)
        await r.run()
        XCTAssertEqual(r.status, .finished)
        XCTAssertFalse(r.session.lines[4].ask)
        XCTAssertEqual(r.session.lines[4].text, lines[4].text)
        XCTAssertEqual(claude.count(.ask), 0)
    }

    func testAClaimCheckedLaterIsFromTheDayOfTheRecording() async throws {
        await (try runner()).run()
        claude.reply[.check] = { _ in StandInClaude.card("Rents rose 40%") }
        claude.reply[.ask] = claude.reply[.check]
        let s = try XCTUnwrap(Session.open(dir: out, tickInterval: nil))
        s.checkListed(try XCTUnwrap(s.claims.first).id)
        await settle(s)
        let body = String(decoding: try JSONSerialization.data(withJSONObject: XCTUnwrap(claude.bodies.last)), as: UTF8.self)
        XCTAssertEqual(s.talkDate, recorded)
        XCTAssertTrue(body.contains("January 2024") || body.contains("2024-01-23") || body.contains("January 23, 2024"), "the check knows the day")
    }

    func testAShortRemarkStillGetsAMap() async throws {
        claude.reply[.whereNow] = { _ in StandInClaude.json(#"{"route": "continue", "route_topic_id": "", "from_line": 0, "current_node_id": ""}"#) }
        let r = try runner([line(1), line(2)])
        await r.run()
        XCTAssertEqual(r.status, .finished)
        XCTAssertEqual(r.session.map.topics.map(\.label), ["The discussion"])
        XCTAssertEqual(reads(), [[1, 2]])
    }

    /// With a live tidy's limit, the reply for the 26 topics of a long recording was cut off and thrown away.
    func testTheLastPassHasRoomForEveryTopicOfALongRecording() async throws {
        let r = try runner()
        await r.run()
        let limits = claude.calls.indices.filter { claude.calls[$0] == .tidy }.map { claude.bodies[$0]["max_tokens"] as? Int }
        XCTAssertFalse(limits.isEmpty)
        XCTAssertTrue(limits.allSatisfy { ($0 ?? 0) >= 12_000 })
    }

    func testTheLastPassIsAskedForTheQuestion() async throws {
        let points = claude.reply[.points]!, json = StandInClaude.json
        claude.reply[.tidy] = { [self] body in
            json(text(body).contains(ImportRunner.askForQuestion) ? #"{"central_question": "Do rent caps work?", "ops": []}"# : #"{"central_question": "", "ops": []}"#, "m")
        }
        let r = try runner()
        await r.run()
        XCTAssertEqual(r.session.map.centralQuestion, "Do rent caps work?")
        // It gives none: the longest topic's stands in.
        claude.reply[.tidy] = { _ in json(#"{"central_question": "", "ops": []}"#, "m") }
        claude.reply[.points] = points
        try FileManager.default.removeItem(at: out)
        let other = try runner()
        await other.run()
        XCTAssertEqual(other.session.map.centralQuestion, "Should cities cap the rent?")
        XCTAssertEqual(other.session.map.nodes.first { $0.type == .root }?.label, "Should cities cap the rent?")
    }

    func testOnlyALongTopicIsAskedToBeSplit() async throws {
        await (try runner([line(1), line(2)])).run()
        let split = "too much for one"
        func merges() -> [String] { claude.calls.indices.filter { claude.calls[$0] == .merge }.map { text(claude.bodies[$0]) } }
        try FileManager.default.removeItem(at: out)
        let slow = talk.map { TimedUtterance(text: $0.text, start: $0.start * 4, end: $0.start * 4 + 36, speaker: $0.speaker) }   // 12 minutes a topic
        await (try runner(slow)).run()
        XCTAssertEqual(merges().filter { $0.contains(split) }.count, 3)
        try FileManager.default.removeItem(at: out)
        await (try runner()).run()
        XCTAssertEqual(merges().filter { $0.contains(split) }.count, 3, "three minutes a topic isn't long")
    }

    // MARK: Stop and carry on

    /// The app is killed while the `n`th call of a kind runs: whatever is on disk then is all there is.
    private func killed(at kind: StandInClaude.Call, _ n: Int) async throws -> (calls: [String: Int], from: Int) {
        let copy = dir.appendingPathComponent("copy"), reply = claude.reply[kind]!, out = out
        let r = try runner()
        var seen = 0
        claude.reply[kind] = { body in
            let last = await MainActor.run {
                seen += 1
                if seen == n { try? FileManager.default.copyItem(at: out, to: copy) }
                return seen >= n
            }
            guard last else { return try await reply(body) }
            await MainActor.run { r.cancel() }
            try await Task.sleep(for: .seconds(60))
            throw StandInClaude.offline
        }
        await r.run()
        XCTAssertEqual(r.status, .cancelled)
        claude.reply[kind] = reply
        try FileManager.default.removeItem(at: out)
        try FileManager.default.moveItem(at: copy, to: out)
        return (logged(in: out), claude.calls.count)
    }

    func testAStopAtAnyStepRepeatsNothingThatWasFinished() async throws {
        let whole = try runner()
        await whole.run()
        let all = logged(in: out), map = shape(whole.session.map), claims = whole.session.claims.map(\.label)
        XCTAssertEqual(all["points"], reads().count)

        for (kind, n) in [(StandInClaude.Call.whereNow, 1), (.whereNow, 9), (.points, 1), (.points, 5), (.merge, 1), (.merge, 3), (.tidy, 1), (.triage, 4)] {
            try FileManager.default.removeItem(at: out)
            let (done, from) = try await killed(at: kind, n)
            let read = try XCTUnwrap(Files.readJSON(out.appendingPathComponent(ImportState.file), as: ImportState.self)).read
            let r = ready(try XCTUnwrap(try ImportRunner(dir: out)))
            await r.run()
            XCTAssertEqual(r.status, .finished, "\(kind) \(n)")
            XCTAssertEqual(logged(in: out), all, "\(kind) \(n): as many calls as without the stop")
            XCTAssertEqual(claude.calls.count - from, all.values.reduce(0, +) - done.values.reduce(0, +), "\(kind) \(n)")
            XCTAssertEqual(reads(from: from).flatMap { $0 }.count, length - read.values.reduce(0, +), "\(kind) \(n)")
            XCTAssertEqual(shape(r.session.map), map, "\(kind) \(n)")
            XCTAssertEqual(r.session.claims.map(\.label), claims, "\(kind) \(n)")
            XCTAssertEqual(r.session.lines.count, length)
        }
    }

    func testAStopWhileTranscribingKeepsTheLinesThatWereThere() async throws {
        let first = try runner()
        let some = Array(talk.prefix(25))
        first.source = { _, _, _ in AsyncThrowingStream { s in for l in some { s.yield(.lines([l])) } } }   // and then it hangs
        let run = Task { await first.run() }
        while first.state.walked < 18 { try await Task.sleep(for: .milliseconds(5)) }
        first.cancel()
        await run.value
        XCTAssertEqual(first.status, .cancelled)
        XCTAssertFalse(first.state.transcribed)
        // The app was writing the next line when it was killed.
        Files.append(#"{"text": "half a li"#, to: out.appendingPathComponent(ImportState.linesFile))
        Files.append(#"{"text": "half a li"#, to: out.appendingPathComponent("transcript.jsonl"))

        let r = ready(try XCTUnwrap(try ImportRunner(dir: out)))
        await r.run()
        XCTAssertEqual(r.status, .finished)
        XCTAssertEqual(try XCTUnwrap(Session.open(dir: out, tickInterval: nil)).lines.map(\.text), talk.map(\.text))
        XCTAssertEqual(reads().flatMap { $0 }.sorted(), Array(1...length))
        XCTAssertEqual(try ImportRunner(dir: out)?.status, .finished)
    }

    func testAnotherRecordingCantCarryOn() async throws {
        _ = try runner()
        let other = dir.appendingPathComponent("other.mp3")
        try Data("something else entirely".utf8).write(to: other)
        XCTAssertThrowsError(try ImportRunner(dir: out, audio: other)) { XCTAssertEqual($0 as? ImportProblem, .otherFile) }
        XCTAssertNil(try ImportRunner(dir: dir), "no import there")
    }

    func testPauseStartsNoCallsAndCancelKeepsWhatIsDone() async throws {
        let r = try runner()
        r.pause()
        let run = Task { await r.run() }
        try await Task.sleep(for: .milliseconds(200))
        XCTAssertEqual(r.status, .paused)
        XCTAssertEqual(claude.calls.count, 0)
        r.resume()
        while claude.count(.points) == 0 { try await Task.sleep(for: .milliseconds(2)) }
        r.cancel()
        await run.value
        XCTAssertEqual(r.status, .cancelled)
        await r.run()
        XCTAssertEqual(r.status, .finished)
        XCTAssertEqual(r.session.map.nodes.filter { $0.type == .claim }.count, logged(in: out)["points"])
    }

    // MARK: When calls fail

    func testLostConnectionsAreWaitedOutAndNoLineIsMissed() async throws {
        for (kind, reply) in claude.reply {
            var tries = 0
            claude.reply[kind] = { body in
                let fail = await MainActor.run { tries += 1; return tries % 5 != 0 }   // four of five fail
                if fail { throw tries % 2 == 0 ? StandInClaude.offline : LLMError(kind: .api, message: "Overloaded", status: 529) }
                return try await reply(body)
            }
        }
        let r = try runner()
        var waits: [TimeInterval] = []
        r.wait = { waits.append($0); await Task.yield() }
        await r.run()
        XCTAssertEqual(r.status, .finished)
        let read = try XCTUnwrap(Files.readJSON(out.appendingPathComponent(ImportState.file), as: ImportState.self)).read
        XCTAssertEqual(read, ["t-1": 20, "t-2": 20, "t-3": 20])
        XCTAssertEqual(r.state.walked, length)
        XCTAssertEqual(r.state.looked, length)
        XCTAssertGreaterThan(waits.count, 50)
        XCTAssertEqual((1...8).map(ImportRunner.waitAfter), [2, 5, 10, 20, 40, 80, 120, 120])
    }

    func testWhatWaitingCantFixStopsItAndItCanCarryOn() async throws {
        let cases: [(LLMError, ImportProblem)] = [
            (LLMError(kind: .noCredentials, message: "No key"), .noKey),
            (LLMError(kind: .auth, message: "Bad key", status: 401), .refusedKey("Bad key")),
            (LLMError(kind: .api, message: "Pay", status: 402), .noCredit("Pay")),
            (LLMError(kind: .api, message: "Your credit balance is too low", status: 400), .noCredit("Your credit balance is too low")),
            (LLMError(kind: .rateLimit, message: "Cap", status: 429, code: "enforced_spend_limit_reached"), .noCredit("Cap")),
            (LLMError(kind: .api, message: "Too long", status: 400), .failed("Too long")),
        ]
        let reply = claude.reply[.points]!
        let r = try runner()
        for (error, problem) in cases {
            claude.reply[.points] = { _ in throw error }
            await r.run()
            XCTAssertEqual(r.status, .stopped(problem))
        }
        for e in [LLMError(kind: .rateLimit, message: "Slow down", status: 429), LLMError(kind: .api, message: "Down", status: 503), StandInClaude.offline] {
            XCTAssertNil(ImportProblem(e), "worth trying again")
        }
        claude.reply[.points] = reply
        let walked = claude.count(.whereNow)
        await r.run()
        XCTAssertEqual(r.status, .finished)
        XCTAssertEqual(claude.count(.whereNow), walked)
    }

    func testARecordingThatCantBeReadStopsItAtOnce() async throws {
        let silent = try runner([])
        await silent.run()
        XCTAssertEqual(silent.status, .stopped(.noSpeech))
        XCTAssertEqual(claude.calls.count, 0)
        XCTAssertThrowsError(try ImportRunner(audio: audio, dir: dir.appendingPathComponent("x"), date: nil, language: .english), "not an audio file")
        XCTAssertFalse(FileManager.default.fileExists(atPath: dir.appendingPathComponent("x").path))
        let broken = try runner()
        let some = Array(talk.prefix(12))
        broken.source = { _, _, _ in
            AsyncThrowingStream { s in for l in some { s.yield(.lines([l])) }; s.finish(throwing: CocoaError(.fileReadCorruptFile)) }
        }
        await broken.run()
        guard case .stopped(.unreadable) = broken.status else { return XCTFail("\(broken.status)") }
    }

    func testRepliesThatStayUselessStopIt() async throws {
        for kind in [StandInClaude.Call.merge, .tidy, .triage] { claude.reply[kind] = { _ in StandInClaude.json("not json") } }
        let r = try runner()
        await r.run()
        XCTAssertEqual(r.status, .finished, "tidying and claims can be done without")
        XCTAssertEqual(r.state.read.values.reduce(0, +), length)
        XCTAssertEqual(claude.count(.tidy), 2)
        claude.reply[.points] = { _ in StandInClaude.json("not json") }
        try FileManager.default.removeItem(at: out)
        let other = try runner()
        await other.run()
        guard case .stopped(.failed) = other.status else { return XCTFail("\(other.status)") }
    }

    func testOnlyTheLineClaudeDeclinesIsLeftOut() async throws {
        let reply = claude.reply[.points]!
        claude.reply[.points] = { [self] body in
            if new(text(body)).contains(27) { throw LLMError(kind: .refusal, message: "Declined") }
            return try await reply(body)
        }
        let r = try runner()
        await r.run()
        XCTAssertEqual(r.status, .finished)
        XCTAssertEqual(r.state.declined, [27])
        XCTAssertEqual(r.state.read["t-2"], 20)
        // The map keeps it, so a project can say what wasn't read. The parts around it were declined first and then read.
        XCTAssertEqual(Files.readJSON(out.appendingPathComponent("map.json"), as: ArgumentMap.self)?.unread, [27])
        XCTAssertEqual(CallRecord.unmappedLines(in: out, count: length), [27])
        XCTAssertEqual(ProjectIndex.Entry(sessionAt: out)?.unread?.map(\.line), [27])
    }

    /// A session that is still being imported can already be in a project (its folder is an ordinary session's).
    func testAnUnfinishedImportInAProject() async throws {
        let library = dir.appendingPathComponent("library"), at = library.appendingPathComponent("s1")
        Session.libraryOverride = library
        defer { Session.libraryOverride = nil }
        let project = try XCTUnwrap(Project.create(name: "Rents", podcast: true))
        let first = ready(try ImportRunner(audio: audio, dir: at, date: recorded, language: .english, seconds: 600))
        XCTAssertNil(ProjectIndex.Entry(sessionAt: at), "nothing in it yet")
        XCTAssertTrue(Project.put(sessionAt: at, in: project.id))
        XCTAssertEqual(project.index.entries.count, 0)
        // It stops while the points are being read.
        let reply = claude.reply[.points]!
        var reads = 0
        claude.reply[.points] = { body in reads += 1; if reads > 2 { first.cancel(); throw CancellationError() }; return try await reply(body) }
        await first.run()
        XCTAssertEqual(first.status, .cancelled)
        Project.refresh(sessionAt: at)
        let half = try XCTUnwrap(project.index.entries.first)
        XCTAssertFalse(half.topics.isEmpty)
        XCTAssertFalse((half.unread ?? []).isEmpty, "what wasn't read is said")
        claude.reply[.points] = reply
        let second = ready(try XCTUnwrap(ImportRunner(dir: at)))
        await second.run()
        XCTAssertEqual(second.status, .finished)
        XCTAssertEqual(Session.open(dir: at, tickInterval: nil)?.meta.project, project.id, "carrying on keeps the project")
        let whole = project.sync(with: SessionSummary.all(in: library))
        XCTAssertEqual(whole.entries.map(\.topics.count), [3])
        XCTAssertNil(whole.entries[0].unread)
        XCTAssertEqual(whole.entries[0].date, recorded)
    }

    // MARK: Another language

    /// Lines of about thirty Chinese words, without a space in them.
    private var chineseTalk: [TimedUtterance] {
        let words = ["电动车", "环保", "电池", "污染", "价格", "城市", "空气", "质量", "煤电", "碳排放", "续航", "里程", "充电", "邻居", "几年", "回收"]
        return (1...length).map { n in line(n, (0..<30).map { words[(n * 5 + $0 * 7) % words.count] }.joined() + "。") }
    }
    private func systems() -> [String] { claude.bodies.map { (($0["system"] as? [[String: Any]])?.first?["text"] as? String) ?? "" } }

    func testAChineseRecordingBecomesAChineseSession() async throws {
        claude.reply[.tidy] = { _ in StandInClaude.json(#"{"central_question": "电动车是不是比燃油车更环保？", "ops": []}"#) }
        let r = ready(try ImportRunner(audio: audio, dir: out, date: recorded, language: .chinese, seconds: 600), chineseTalk)
        var asked: SessionLanguage?
        let source = r.source
        r.source = { asked = $1; return source($0, $1, $2) }
        await r.run()
        XCTAssertEqual(r.status, .finished)
        XCTAssertEqual(asked, .chinese, "the recognizer listens for Chinese")
        for (call, system) in zip(claude.calls, systems()) { XCTAssertTrue(system.contains("held in Simplified Chinese"), call.rawValue) }
        XCTAssertGreaterThan(claude.bodies.filter(isLastLook).count, 0, "with the import's own questions among them")
        // The same steps as for English talk with as many words: a line without spaces isn't one word.
        XCTAssertEqual([claude.count(.merge), claude.count(.tidy)], [3, 1])
        XCTAssertEqual(reads().flatMap { $0 }.sorted(), Array(1...length))
        XCTAssertGreaterThan(reads().count, 3)
        XCTAssertGreaterThan(claude.count(.triage), 5)
        let s = try XCTUnwrap(Session.open(dir: out, tickInterval: nil))
        XCTAssertEqual(s.language, .chinese)
        XCTAssertEqual(s.map.centralQuestion, "电动车是不是比燃油车更环保？")
        XCTAssertEqual(s.lines.count, length)
    }

    func testCarryingOnKeepsTheLanguage() async throws {
        let first = ready(try ImportRunner(audio: audio, dir: out, date: recorded, language: .chinese, seconds: 600), chineseTalk)
        let some = Array(chineseTalk.prefix(20))
        first.source = { _, _, _ in AsyncThrowingStream { s in for l in some { s.yield(.lines([l])) } } }   // and then it hangs
        let work = Task { await first.run() }
        for _ in 0..<1000 where first.session.lines.count < 20 { try await Task.sleep(for: .milliseconds(5)) }
        first.cancel()
        await work.value
        let second = ready(try XCTUnwrap(ImportRunner(dir: out)), chineseTalk)
        XCTAssertEqual(second.session.language, .chinese)
        let from = claude.calls.count
        await second.run()
        XCTAssertEqual(second.status, .finished)
        XCTAssertTrue(systems().dropFirst(from).allSatisfy { $0.contains("held in Simplified Chinese") })
    }

    func testAnEnglishImportSaysNothingAboutLanguage() async throws {
        let r = try runner()
        await r.run()
        XCTAssertNil(r.session.meta.language, "saved as it always was")
        XCTAssertFalse(systems().contains { $0.contains("Language: this discussion") })
    }

    // MARK: Lines and voices

    /// Words of half a second each. `who` gives the voice of each, as the model would hear it.
    private func cut(_ phrases: [String], _ who: (Int) -> Int) -> [TimedUtterance] {
        var cutter = LineCutter(), voices = Voices(), out: [TimedUtterance] = [], n = 0
        for i in 0..<phrases.flatMap({ $0.split(separator: " ") }).count * 25 / 4 + 7 {   // 6.25 frames a word
            for v in 0..<Voices.count { voices.odds.append(v == who(Int(Double(i) * Voices.frame / 0.5)) ? 0.95 : 0.03) }
        }
        for p in phrases {
            let words = p.split(separator: " ").map { w in defer { n += 1 }; return TimedWord(text: String(w), start: Double(n) / 2, end: Double(n + 1) / 2) }
            out += cutter.add(words, voices)
        }
        return out + cutter.finish()
    }

    func testTwoSpeakersNeverShareALine() {
        // The recognizer gave the answer and the next question as one sentence.
        let lines = cut(["So do you want a cap on rents?", "Yes I do and what about you", "I would rather build more homes."]) { $0 < 8 ? 0 : $0 < 11 ? 1 : $0 < 15 ? 0 : 1 }
        XCTAssertEqual(lines.map { "\($0.speaker!): \($0.text)" }, [
            "Speaker 1: So do you want a cap on rents?", "Speaker 2: Yes I do", "Speaker 1: and what about you", "Speaker 2: I would rather build more homes.",
        ])
        XCTAssertEqual(lines[1].start, 4, accuracy: 0.01)
        XCTAssertEqual(lines[1].end, 5.5, accuracy: 0.01)
    }

    func testOnePersonsSentencesStayTogether() {
        let lines = cut(["We should build more.", "It takes years."]) { _ in 2 }
        XCTAssertEqual(lines.map(\.text), ["We should build more. It takes years."])
        XCTAssertEqual(lines[0].speaker, "Speaker 3")
        var plain = LineCutter()
        XCTAssertEqual(plain.add([TimedWord(text: "Hello", start: 0, end: 1)], Voices()).count, 0)
        XCTAssertNil(plain.finish()[0].speaker, "no voices, no speaker")
    }

    func testMergingByPauseIsAsBeforeWithoutSpeakers() {
        let parts = [TimedUtterance(text: "One two", start: 0, end: 1), TimedUtterance(text: "three", start: 1.1, end: 2), TimedUtterance(text: "four", start: 4, end: 5)]
        XCTAssertEqual(Transcriber.merge(parts).map(\.text), ["One two three", "four"])
    }

    // MARK: What is saved

    func testACallReadBackIsTheSame() throws {
        var call = CallRecord(step: "points", line: 3, startedAt: recorded, requestModel: "m")
        call.usage = Usage(input: 10, cacheRead: 200, cacheWrite: 30, output: 5, searches: 1, cost: 0.25)
        call.outcome = "1 added"
        call.dropped = ["outside the topic"]
        let enc = JSONEncoder()
        enc.outputFormatting = .sortedKeys
        let data = try enc.encode(call)
        XCTAssertEqual(try enc.encode(try JSONDecoder().decode(CallRecord.self, from: data)), data)
    }

    func testSessionsFromBeforeImportsStillOpen() throws {
        let old = #"{"createdAt":"2026-09-21T14:13:20Z","id":"x","outline":"","proactivity":"balanced","title":"Rent caps"}"#
        try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        try Data(old.utf8).write(to: out.appendingPathComponent("meta.json"))
        let s = try XCTUnwrap(Session.open(dir: out, tickInterval: nil))
        XCTAssertNil(s.meta.importedFrom)
        XCTAssertNotEqual(s.talkDate, s.meta.createdAt, "carried on today, it is about today")
    }
}
