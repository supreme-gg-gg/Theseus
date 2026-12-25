import Foundation
import XCTest
@testable import Theseus

final class StatusTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 1_000_000)
    private func at(_ s: TimeInterval) -> Date { t0.addingTimeInterval(s) }

    func testSoundWithoutWordsIsReportedAfterAWhile() {
        var u = UnheardSound()
        for s in 0...21 { u.sound(at: at(Double(s))) }
        XCTAssertFalse(u.isStuck(at: at(20)))
        XCTAssertTrue(u.isStuck(at: at(21)))
        u.words()
        XCTAssertFalse(u.isStuck(at: at(21)))
    }

    func testAQuietRoomIsNotReported() {
        var u = UnheardSound()
        u.sound(at: at(0))
        XCTAssertFalse(u.isStuck(at: at(60)), "one noise, then silence")
        u.sound(at: at(60))
        XCTAssertFalse(u.isStuck(at: at(61)), "noises far apart don't add up")
    }

    /// The level and the words in progress change several times a second. The window, toolbar and menus follow the
    /// transcriber itself, so those changes must not announce it: that redrew everything on each one.
    @MainActor
    func testTheMicLevelDoesNotAnnounceTheTranscriber() {
        let t = Transcriber()
        var announced = 0, levels = 0
        let a = t.objectWillChange.sink { announced += 1 }
        let b = t.meter.objectWillChange.sink { levels += 1 }
        t.playbackState(true)
        XCTAssertEqual(announced, 1, "starting to listen is announced")
        for _ in 0..<5 { t.playbackHeard() }
        XCTAssertEqual(announced, 1, "the level moving and a line being heard are not")
        XCTAssertGreaterThan(levels, 0, "the meter's own object announces the level")
        XCTAssertNotNil(t.lastHeardAt)
        _ = (a, b)
    }

    @MainActor
    func testWorkIsShownOnlyWhileACardIsOnItsWay() {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("status-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        let s = Session.create(dir: dir, tickInterval: nil)
        XCTAssertNil(WorkStatus(s))
        s.playbackResearching("a claim")
        XCTAssertEqual(WorkStatus(s), .researching)
    }
}
