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
