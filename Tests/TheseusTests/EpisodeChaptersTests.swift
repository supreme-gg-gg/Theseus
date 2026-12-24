import AVFoundation
import AppKit
import XCTest
@testable import Theseus

/// Chapters for an episode's description, from a made-up map and recording. No audio and no calls: one word a second,
/// so a word's number is its time.
final class EpisodeChaptersTests: XCTestCase {
    private func node(_ id: String, _ label: String, _ type: NodeType = .thread, under parent: String = "root", line: Int = 0) -> MapNode {
        MapNode(id: id, parent: parent, type: type, label: label, summary: "", drift: .onTrack, evidence: .none, cardId: "", branchedFrom: "", firstLine: line)
    }

    private func map(_ nodes: [MapNode]) -> ArgumentMap {
        var m = ArgumentMap()
        m.nodes = [MapNode(id: "root", parent: "", type: .root, label: "Discussion", summary: "", drift: .onTrack, evidence: .none, cardId: "", branchedFrom: "", firstLine: 0)] + nodes
        return m
    }

    /// One step of the map's log.
    private func step(_ line: Int, _ topic: String, from: Int? = nil, new: Int? = nil) -> String {
        var entry: [String: Any] = ["line": line, "active_topic": topic, "route": "continue", "changes": [[String: Any]]()]
        if let from { entry["from_line"] = from }
        if let new { entry["changes"] = [["change": "add", "id": topic, "after": ["firstLine": new]] as [String: Any]] }
        return String(decoding: try! JSONSerialization.data(withJSONObject: entry), as: UTF8.self)
    }

    /// A talk of `lines` lines of ten words, each word different, and the same talk as the recording heard it.
    private func talk(_ lines: Int) -> (lines: [TranscriptLine], words: [TimedWord]) {
        let said = (1...lines).map { n in (0..<10).map { "w\(n)x\($0)" }.joined(separator: " ") }
        return (said.enumerated().map { TranscriptLine(n: $0 + 1, at: Date(timeIntervalSince1970: 0), text: $1, source: .mic) }, heard(said))
    }

    private func heard(_ said: [String]) -> [TimedWord] {
        said.flatMap { $0.split(separator: " ") }.enumerated().map { TimedWord(text: String($1), start: Double($0), end: Double($0) + 1) }
    }

    private func cut(_ from: Double, _ to: Double, without: [ClosedRange<Double>] = []) -> EpisodeSource.Cut {
        func f(_ s: Double) -> Int { Int(s * EpisodeLevels.sampleRate) }
        return EpisodeSource.Cut(frames: f(from)..<f(to), removed: without.map { f($0.lowerBound)..<f($0.upperBound) })
    }

    private func plan(_ m: ArgumentMap, _ visits: [(String, Int, Int)], _ t: (lines: [TranscriptLine], words: [TimedWord])) -> ChapterPlan {
        ChapterPlan(map: m, visits: visits.map { TopicVisit(topic: $0.0, from: $0.1, to: $0.2) }, lines: t.lines, words: t.words, quiet: nil)
    }

    private let three = [("a", 1, 30), ("b", 31, 60), ("c", 61, 90)]
    private var abc: ArgumentMap { map([node("a", "What work is for"), node("b", "Climbing the hard way"), node("c", "Painting by AI")]) }

    // MARK: Which topic each line is on

    func testVisitsComeFromTheLogInOrder() {
        var m = map([node("a", "One"), node("b", "Two"), node("group", "Group"), node("c", "Three", under: "group"), node(ArgumentMap.earlierTopicsId, "Earlier topics"),
                     node("d", "Four", under: ArgumentMap.earlierTopicsId), node("p", "A point", .claim, under: "b")])
        m.aliases = ["gone": "p"]
        let log = [step(1, ""), step(4, "a"),
                   step(8, "b", new: 6),            // read lines 5 to 8, and the new topic began on 6
                   step(12, "a", from: 11),         // back to the first topic, from line 11
                   "not json",
                   step(16, "gone", from: 13),      // folded into a point of "b"
                   step(18, "c"), step(20, "d")].joined(separator: "\n")
        let visits = TopicVisits.visits(map: m, log: log, lineCount: 22)
        XCTAssertEqual(visits.map(\.topic), ["a", "b", "a", "b", "c", "d"], "nested and filed-away topics stand for themselves, never the group or the drawer")
        XCTAssertEqual(visits.map(\.from), [1, 6, 11, 13, 17, 19])
        XCTAssertEqual(visits.map(\.to), [5, 10, 12, 16, 18, 22])
    }

    func testWithoutALogTheMapsPointsSayWhereTheTalkWas() {
        let m = map([node("a", "One", line: 1), node("b", "Two", line: 5), node("p", "Back again", .claim, under: "a", line: 9)])
        XCTAssertEqual(TopicVisits.visits(map: m, log: "", lineCount: 10),
                       [TopicVisit(topic: "a", from: 1, to: 4), TopicVisit(topic: "b", from: 5, to: 8), TopicVisit(topic: "a", from: 9, to: 10)])
        XCTAssertEqual(TopicVisits.visits(map: map([]), log: "", lineCount: 10), [])
    }

    // MARK: Finding lines in the recording

    func testWordsAreMatchedInOrderAroundWhatWasMisheard() {
        let said = "one two three four five six seven eight nine ten".split(separator: " ").map(String.init)
        let heard = "um one two three four fife six seven eight nine ten bye".split(separator: " ").map(String.init)
        XCTAssertEqual(WordMatch.match(said, heard), [1, 2, 3, 4, nil, 6, 7, 8, 9, 10])
        XCTAssertEqual(WordMatch.match(said, []), Array(repeating: nil, count: 10))
        XCTAssertEqual(WordMatch.match([], heard), [])
    }

    func testAPhraseSaidTwiceIsNotTakenForTheOtherOne() {
        let again = "and that is why we climb"
        let said = "a b c d e \(again) f g h i j k \(again) l m n o p".split(separator: " ").map(String.init)
        let got = WordMatch.match(said, said)
        for (i, j) in got.enumerated() { if let j { XCTAssertEqual(i, j) } }
        XCTAssertGreaterThan(got.compactMap { $0 }.count, 20)
    }

    // MARK: Times

    func testAChapterStartsWhereItsTopicDoes() {
        let got = plan(abc, three, talk(90)).chapters(in: cut(0, 900))
        XCTAssertEqual(got.map(\.seconds), [0, 300, 600])
        XCTAssertEqual(got.map(\.title), ["What Work Is For", "Climbing the Hard Way", "Painting by AI"])
        XCTAssertEqual(ChapterList.text(got), "00:00:00 What Work Is For\n00:05:00 Climbing the Hard Way\n00:10:00 Painting by AI\n")
    }

    func testTrimMovesTheTimesAndDropsWhatIsTrimmedAway() {
        let p = plan(abc, three, talk(90))
        XCTAssertEqual(p.chapters(in: cut(20, 900)).map(\.seconds), [0, 280, 580])
        let later = p.chapters(in: cut(310, 900))
        XCTAssertEqual(later.map(\.title), ["Climbing the Hard Way", "Painting by AI"], "the first topic is no longer in the episode")
        XCTAssertEqual(later.map(\.seconds), [0, 290])
        XCTAssertEqual(p.chapters(in: cut(0, 590)).map(\.seconds), [0, 300], "nor the last")
    }

    func testCutsBeforeAndAcrossABoundary() {
        let p = plan(abc, three, talk(90))
        XCTAssertEqual(p.chapters(in: cut(0, 900, without: [100...110.5])).map(\.seconds), [0, 289.5, 589.5])
        XCTAssertEqual(p.chapters(in: cut(0, 900, without: [290...320])).map(\.seconds), [0, 290, 570], "the topic starts where the talk carries on")
        XCTAssertEqual(p.chapters(in: cut(0, 900, without: [700...720])).map(\.seconds), [0, 300, 600], "a later cut changes nothing before it")
    }

    /// The clock has hours between two takes; the joined recording has nothing.
    func testTakesAreMatchedByWordsAndNotByTheClock() {
        var t = talk(90)
        for i in t.lines.indices where i >= 45 { t.lines[i].at = Date(timeIntervalSince1970: 50_000) }
        XCTAssertEqual(plan(abc, three, t).chapters(in: cut(0, 900)).map(\.seconds), [0, 300, 600])
    }

    func testTalkThatWasNotRecordedIsLeftOut() {
        let t = talk(120)
        let m = map([node("x", "Before recording"), node("a", "One thing"), node("b", "Another thing"), node("c", "A third thing")])
        // Recording began at line 41, in the middle of the second topic.
        let words = heard(t.lines[40...].map(\.text))
        let got = plan(m, [("x", 1, 30), ("a", 31, 70), ("b", 71, 100), ("c", 101, 120)], (t.lines, words)).chapters(in: cut(0, 800))
        XCTAssertEqual(got.map(\.title), ["One Thing", "Another Thing", "A Third Thing"])
        XCTAssertEqual(got.map(\.seconds), [0, 300, 600])
    }

    func testAMisheardFirstWordIsCountedBack() {
        var t = talk(90)
        t.words[300].text = "misheard"
        t.words[301].text = "too"
        XCTAssertEqual(plan(abc, three, t).chapters(in: cut(0, 900)).map(\.seconds), [0, 300, 600])
    }

    func testAStartThatCantBeToldIsDropped() {
        var t = talk(90)
        // Lines 30 to 32 were heard as something else altogether: the second topic began somewhere in these 30 seconds.
        for i in 290..<320 { t.words[i].text = "noise\(i)" }
        let p = plan(abc, three, t)
        XCTAssertEqual(p.unplaced, [31])
        let got = p.chapters(in: cut(0, 900))
        XCTAssertEqual(got.map(\.title), ["What Work Is For", "Painting by AI"])
        XCTAssertEqual(got.map(\.seconds), [0, 600])
    }

    func testTypedLinesAreNotLookedForInTheRecording() {
        var t = talk(90)
        t.lines[30] = TranscriptLine(n: 31, at: Date(), text: "a typed question for Theseus about something else entirely", source: .typed)
        t.words.removeSubrange(300..<310)
        for i in 300..<t.words.count { t.words[i].start -= 10; t.words[i].end -= 10 }
        XCTAssertEqual(plan(abc, three, t).chapters(in: cut(0, 890)).map(\.seconds), [0, 300, 590])
    }

    // MARK: Which chapters there are

    func testAShortTangentStaysInItsChapter() {
        let m = map([node("a", "One thing"), node("x", "Coffee break"), node("b", "Another thing"), node("c", "A third thing")])
        let got = plan(m, [("a", 1, 40), ("x", 41, 45), ("a", 46, 80), ("b", 81, 120), ("c", 121, 160)], talk(160)).chapters(in: cut(0, 1600))
        XCTAssertEqual(got.map(\.title), ["One Thing", "Another Thing", "A Third Thing"], "and the talk before and after it is one chapter")
        XCTAssertEqual(got.map(\.seconds), [0, 800, 1200])
        // Between two topics it goes with the one before, so that the next still starts where it starts.
        let between = plan(m, [("a", 1, 40), ("x", 41, 45), ("b", 46, 90), ("c", 91, 130)], talk(130)).chapters(in: cut(0, 1300))
        XCTAssertEqual(between.map(\.seconds), [0, 450, 900])
    }

    func testAReturnToATopicIsNamedAfterWhatWasNew() {
        let m = map([node("a", "Is work a virtue?"), node("b", "Climbing mountains"), node("old", "Work gives life shape", .claim, under: "a", line: 5),
                     node("con", "Not for everyone", .con, under: "old", line: 62), node("new", "Hobbies can replace jobs", .claim, under: "a", line: 65),
                     node("small", "A lesser point", .claim, under: "a", line: 63), node("why", "They hold meaning", .pro, under: "new", line: 70)])
        let visits = [("a", 1, 30), ("b", 31, 60), ("a", 61, 90)]
        XCTAssertEqual(plan(m, visits, talk(90)).chapters(in: cut(0, 900)).map(\.title), ["Is Work a Virtue?", "Climbing Mountains", "Hobbies Can Replace Jobs"])
        let nothingNew = map([node("a", "Is work a virtue?"), node("b", "Climbing mountains")])
        XCTAssertEqual(plan(nothingNew, visits, talk(90)).chapters(in: cut(0, 900)).last?.title, "Back to Is Work a Virtue?")
    }

    /// A topic that was split off, or put under another, has chapters itself: its name isn't given away before.
    func testAReturnIsNotNamedAfterATopicWithItsOwnChapter() {
        let m = map([node("a", "Studying today"), node("b", "How it began"), node("co", "Working while studying", under: "a", line: 65)])
        let got = plan(m, [("a", 1, 30), ("b", 31, 60), ("a", 61, 90), ("co", 91, 120)], talk(120)).chapters(in: cut(0, 1200))
        XCTAssertEqual(got.map(\.title), ["Studying Today", "How It Began", "Back to Studying Today", "Working While Studying"])
    }

    func testShortTopicsOfOneGroupMakeAChapter() {
        let m = map([node("a", "One thing"), node("g", "Food"), node("x", "Tea", under: "g"), node("y", "Bread", under: "g"), node("b", "Another thing"), node("c", "A third thing")])
        let got = plan(m, [("a", 1, 40), ("x", 41, 48), ("y", 49, 56), ("b", 57, 100), ("c", 101, 140)], talk(140)).chapters(in: cut(0, 1400))
        XCTAssertEqual(got.map(\.title), ["One Thing", "Food", "Another Thing", "A Third Thing"])
        XCTAssertEqual(got.map(\.seconds), [0, 400, 560, 1000])
    }

    func testThereAreNeverMoreThanSixAnHour() {
        let topics = (0..<24).map { node("t\($0)", "Subject \($0) here") }
        let visits = (0..<24).map { ("t\($0)", $0 * 15 + 1, $0 * 15 + 15) }
        let got = plan(map(topics), visits, talk(360)).chapters(in: cut(0, 3600))
        XCTAssertEqual(got.count, 6)
        for (a, b) in zip(got, got.dropFirst()) { XCTAssertGreaterThanOrEqual(b.seconds - a.seconds, 120) }
        XCTAssertEqual(Set(got.map(\.title)).count, 6)
    }

    /// Two chapters show nothing in a podcast app, so a third may be shorter than two minutes. Never under 30 seconds.
    func testAThirdChapterMayBeShort() {
        XCTAssertEqual(plan(abc, [("a", 1, 6), ("b", 7, 90), ("c", 91, 180)], talk(180)).chapters(in: cut(0, 1800)).map(\.seconds), [0, 60, 900])
        XCTAssertEqual(plan(abc, [("a", 1, 2), ("b", 3, 90), ("c", 91, 180)], talk(180)).chapters(in: cut(0, 1800)).map(\.seconds), [0, 900])
    }

    func testChangesByHandStayWithTheirChapter() {
        let p = plan(abc, three, talk(90))
        let id = p.chapters(in: cut(0, 900))[1].id
        XCTAssertEqual(p.chapters(in: cut(50, 900), titles: [id: "My own title"]).map(\.title), ["What Work Is For", "My own title", "Painting by AI"])
        let joined = p.chapters(in: cut(0, 900), removed: [id])
        XCTAssertEqual(joined.map(\.seconds), [0, 600])
        let first = p.chapters(in: cut(0, 900), removed: [p.chapters(in: cut(0, 900))[0].id])
        XCTAssertEqual(first.map(\.seconds), [0, 600], "without the first, the second starts the episode")
        XCTAssertEqual(first[0].title, "Climbing the Hard Way")
        XCTAssertEqual(p.chapters(in: cut(0, 900), removed: Set(p.chapters(in: cut(0, 900)).map(\.id))).count, 1, "never an empty list")
    }

    // MARK: Titles and the list

    func testTitlesAreShortAndCapitalized() {
        XCTAssertEqual(ChapterTitle.from("is work still worth it?"), "Is Work Still Worth It?")
        XCTAssertEqual(ChapterTitle.from("the 20th century on an iPhone."), "The 20th Century on an iPhone")
        XCTAssertEqual(ChapterTitle.from("If a robot writes a poem, does anyone lose anything at all?"), "If a Robot Writes a Poem")
        XCTAssertEqual(ChapterTitle.from("Whether machines should ever be allowed to vote in national elections"), "Whether Machines Should Ever Be Allowed…")
        XCTAssertEqual(ChapterTitle.from("car-free streets and self-driving buses"), "Car-Free Streets and Self-Driving Buses")
        for label in ["one two\nthree", "a very long label with nothing to break it at that goes on and on"] {
            let title = ChapterTitle.from(label)
            XCTAssertLessThanOrEqual(title.count, 45)
            XCTAssertFalse(title.contains("\n"))
        }
    }

    func testTimesAreWrittenInFullAndRoundedDown() {
        XCTAssertEqual(ChapterList.stamp(0), "00:00:00")
        XCTAssertEqual(ChapterList.stamp(754.99), "00:12:34")
        XCTAssertEqual(ChapterList.stamp(3723), "01:02:03")
    }

    func testChangesAreKeptUntilTheTakesChange() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("chapters-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        try FileManager.default.createDirectory(at: EpisodeAudio.folder(in: dir), withIntermediateDirectories: true)
        try Data("a take".utf8).write(to: EpisodeAudio.folder(in: dir).appendingPathComponent("take-01.caf"))
        var saved = SavedChapters.load(in: dir)
        saved.titles[31] = "My own title"
        saved.removed = [61]
        saved.save(in: dir)
        XCTAssertEqual(SavedChapters.load(in: dir), saved)
        try Data("another".utf8).write(to: EpisodeAudio.folder(in: dir).appendingPathComponent("take-02.caf"))
        XCTAssertEqual(SavedChapters.load(in: dir).titles, [:])
    }

    /// The sheet's side of it: a session folder with three topics, a recording and its words.
    @MainActor
    func testTheSheetsListFollowsTheTrimAndKeepsWhatWasChanged() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("chapters-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        try FileManager.default.createDirectory(at: EpisodeAudio.folder(in: dir), withIntermediateDirectories: true)
        let t = talk(90)
        let writer = try TakeWriter(url: EpisodeAudio.nextTake(in: dir), sampleRate: 48_000, channels: 1)
        let audio = AVAudioPCMBuffer(pcmFormat: AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 1)!, frameCapacity: 48_000)!
        audio.frameLength = 48_000   // silence, so an edge is where the word is
        for _ in 0..<180 { writer.append(audio) }
        _ = writer.finish()
        SavedWords.save(t.words.map { TimedWord(text: $0.text, start: $0.start / 5, end: $0.end / 5) }, in: dir)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        try encoder.encode(SessionMeta(id: "s", title: "t", createdAt: Date(), outline: "", proactivity: .off)).write(to: dir.appendingPathComponent("meta.json"))
        try encoder.encode(abc).write(to: dir.appendingPathComponent("map.json"))
        try Data(t.lines.map { String(decoding: try encoder.encode($0), as: UTF8.self) }.joined(separator: "\n").utf8).write(to: dir.appendingPathComponent("transcript.jsonl"))
        try Data([step(30, "a"), step(60, "b"), step(90, "c")].joined(separator: "\n").utf8).write(to: dir.appendingPathComponent("map-edits.jsonl"))

        let editor = EpisodeEditor(EpisodeTarget(dir: dir, title: "t"))
        await editor.load()
        XCTAssertNil(editor.chapters, "made when they are asked for")
        editor.openChapters()
        for _ in 0..<400 where editor.chapters == nil { try await Task.sleep(for: .milliseconds(10)) }
        var list = try XCTUnwrap(editor.chapters)
        for (c, at) in zip(list, [0.0, 60, 120]) { XCTAssertEqual(c.seconds, at, accuracy: 0.2) }
        XCTAssertEqual(list.count, 3)

        editor.setChapterTitle(list[1].id, " The hard\nway up ")
        XCTAssertEqual(editor.chapters?[1].title, "The hard way up")
        editor.closeChapters()
        XCTAssertFalse(editor.showsChapters)
        editor.setStart(20)
        editor.openChapters()
        list = try XCTUnwrap(editor.chapters)
        XCTAssertEqual(list[1].seconds, 40, accuracy: 0.2)
        XCTAssertEqual(list[1].title, "The hard way up")
        let board = NSPasteboard.withUniqueName()
        editor.copyChapters(to: board)
        XCTAssertEqual(board.string(forType: .string)?.split(separator: "\n").count, 3)
        XCTAssertTrue(board.string(forType: .string)?.hasPrefix("00:00:00 What Work Is For\n00:00:") ?? false)
        board.releaseGlobally()

        // Cancel leaves things as they were when it opened.
        editor.removeChapter(list[1].id)
        XCTAssertEqual(editor.chapters?.count, 2)
        editor.closeChapters(keeping: false)
        XCTAssertEqual(editor.chapters?.map(\.title), ["What Work Is For", "The hard way up", "Painting by AI"])
        editor.close()

        let again = EpisodeEditor(EpisodeTarget(dir: dir, title: "t"))
        await again.load()
        again.openChapters()
        for _ in 0..<400 where again.chapters == nil { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertEqual(again.chapters?[1].title, "The hard way up", "kept with the session")
        again.setChapterTitle(list[1].id, "")
        XCTAssertEqual(again.chapters?[1].title, "Climbing the Hard Way")
        again.close()
    }

    func testASessionWithoutTopicsHasNoChapters() {
        XCTAssertNil(ChapterTopics(map: map([]), lines: talk(3).lines, log: ""))
        XCTAssertNotNil(ChapterTopics(map: abc, lines: talk(3).lines, log: step(3, "a")))
    }
}
