import CoreMedia
import Foundation
import Speech
import XCTest
@testable import Theseus

/// Asking out loud: what becomes the question, and that nothing said afterwards does.
@MainActor final class AskTests: XCTestCase {
    private var dir: URL!
    private var session: Session!
    private var asked: [String] = []

    override func setUp() async throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("theseus-ask-\(UUID().uuidString)")
        session = Session.create(dir: dir, tickInterval: nil)
        asked = []
        session.askOverride = { [unowned self] q, _ in asked.append(q) }
    }

    override func tearDown() async throws {
        session.close()
        try? FileManager.default.removeItem(at: dir)
    }

    private func say(_ text: String) { session.addUtterance(text, source: .mic) }

    func testHeldSpeechIsOneQuestionAndLaterTalkIsNot() async {
        say("We were talking about school.")
        session.beginAsk { say("Yeah I'm also wondering about student health.") }   // the line in progress when pressed
        say("How many hours of sleep")
        let sent = await session.endAsk(tail: 0) { say("do students get every night?") }   // the last words, on release
        XCTAssertTrue(sent)
        XCTAssertFalse(session.askHeld)
        say("Oh, it works. I need to change the hotkey a little bit.")
        XCTAssertEqual(asked, ["How many hours of sleep do students get every night?"])
        XCTAssertEqual(session.lines.map(\.ask), [false, false, true, true, false])
    }

    func testWakePhraseInsideAHoldIsDropped() async {
        session.beginAsk {}
        say("Hey Theseus, how big is the army?")
        await session.endAsk(tail: 0) {}
        XCTAssertEqual(asked, ["how big is the army?"])
    }

    func testNothingHeardSendsNothing() async {
        session.beginAsk {}
        let sent = await session.endAsk(tail: 0) {}
        XCTAssertFalse(sent)
        XCTAssertTrue(asked.isEmpty)
        XCTAssertFalse(session.askHeld)
    }

    func testPressingAgainBeforeTheTailCarriesOnTheSameQuestion() async {
        session.beginAsk {}
        say("What was the inflation rate")
        let first = Task { await self.session.endAsk(tail: 0.3) {} }
        try? await Task.sleep(for: .milliseconds(50))
        session.beginAsk {}
        say("in Canada in 2013?")
        let firstSent = await first.value
        let secondSent = await session.endAsk(tail: 0) {}
        XCTAssertFalse(firstSent)
        XCTAssertTrue(secondSent)
        XCTAssertEqual(asked, ["What was the inflation rate in Canada in 2013?"])
    }

    func testWakePhraseWithAQuestionLeavesNothingWaiting() {
        say("Hey Theseus")              // waits for the question's line
        XCTAssertNotNil(session.askArmedUntil)
        say("Hey Theseus, how many hours of sleep do students get?")
        XCTAssertNil(session.askArmedUntil)
        say("Oh, I say it works.")
        XCTAssertEqual(asked, ["how many hours of sleep do students get?"])
    }

    /// Ten seconds to start the question, however long it takes to say.
    func testASlowQuestionAfterTheWakePhraseIsStillTheQuestion() {
        let clock = ManualClock(start: Date(timeIntervalSince1970: 1_790_000_000))
        let s = Session.create(dir: dir.appendingPathComponent("slow"), clock: clock, tickInterval: nil)
        s.setProactivity(.off)
        s.disableMap = true
        s.askOverride = { [unowned self] q, _ in asked.append(q) }
        var speaking: Date?
        s.lineStartedAt = { speaking }
        func wait(_ seconds: TimeInterval) { clock.set(clock.now().addingTimeInterval(seconds)); s.tick() }

        s.addUtterance("Hey Theseus", source: .mic)
        wait(4)
        speaking = clock.now()
        wait(9)   // 13 s after the wake phrase, still talking
        XCTAssertNotNil(s.askArmedUntil, "still listening for the question")
        s.addUtterance("What share of students in Ontario finish their degree in four years?", source: .mic, startedAt: speaking)
        XCTAssertEqual(asked.count, 1)
        XCTAssertNil(s.askArmedUntil)

        // Nobody says anything for ten seconds: what comes later is ordinary talk.
        speaking = nil
        s.addUtterance("Hey Theseus", source: .mic)
        wait(11)
        XCTAssertNil(s.askArmedUntil)
        s.addUtterance("Anyway, where were we?", source: .mic, startedAt: clock.now())
        // Also when it was begun too late and the scheduler hasn't run since.
        s.addUtterance("Hey Theseus", source: .mic)
        clock.set(clock.now().addingTimeInterval(12))
        s.addUtterance("Anyway, as I said.", source: .mic, startedAt: clock.now().addingTimeInterval(-1))
        XCTAssertEqual(asked.count, 1)
        s.close()
    }

    func testPressingAskWhileTheWakePhraseWaitsDoesNotSendTheLineInProgress() async {
        say("Hey Theseus")
        session.beginAsk { say("Oh, I say it works.") }
        XCTAssertTrue(asked.isEmpty)
        await session.endAsk(tail: 0) {}
        XCTAssertTrue(asked.isEmpty)
    }

    /// Where a long stretch of talk is cut into lines.
    func testALineIsNeverCutInsideANumberOrAnAbbreviation() {
        func head(_ text: String) -> String? { Transcriber.sentenceEnd(in: text).map { String(text[...$0]) } }
        XCTAssertEqual(head("Rents went up. It comes out to roughly 2.5 percent a year"), "Rents went up.")
        XCTAssertEqual(head("Rents went up. It comes out to roughly 2."), "Rents went up.", "the rest may be on its way")
        XCTAssertEqual(head("That was in 2013. Since then it fell"), "That was in 2013.")
        XCTAssertEqual(head("It fell here. In the U.S it stayed nearer"), "It fell here.")
        XCTAssertEqual(head("It fell here. In the U.S. it stayed nearer"), "It fell here.")
        XCTAssertEqual(head("It fell here! See example.com for more"), "It fell here!")
        XCTAssertEqual(head("So did I. Then we left"), "So did I.")
        XCTAssertEqual(head("He said \"never.\" Then we left"), "He said \"never.")
        XCTAssertEqual(head("Is it true? I don't know"), "Is it true?")
        XCTAssertNil(head("about 6.4 percent in the U.S"))
    }

    func testFinalResultKeepsOnlyWordsAfterTheCommittedAudio() {
        func word(_ w: String, _ start: Double) -> AttributedString {
            var a = AttributedString(w)
            a.audioTimeRange = CMTimeRange(start: CMTime(seconds: start, preferredTimescale: 600),
                                           duration: CMTime(seconds: 0.4, preferredTimescale: 600))
            return a
        }
        var text = AttributedString()
        for (i, w) in ["Oh, ", "I'll ", "say ", "it ", "works. ", "I ", "need ", "to ", "change ", "it."].enumerated() {
            text.append(word(w, Double(i) * 0.5))
        }
        // The first five words (through 2.4 s) were already committed when Ask was pressed.
        XCTAssertEqual(Transcriber.words(of: text, after: 2.4), "I need to change it.")
        XCTAssertEqual(Transcriber.words(of: AttributedString("no times"), after: 2.4), "no times")
    }
}
