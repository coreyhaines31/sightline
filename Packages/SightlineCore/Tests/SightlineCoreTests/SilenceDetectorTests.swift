import SightlineCore
import XCTest

final class SilenceDetectorTests: XCTestCase {
    func testWarnsAfterSilenceAndClearsAsSoonAsSoundReturns() {
        var detector = SilenceDetector(since: 10)
        detector.receive(decibels: -90, at: 13.4)
        XCTAssertFalse(detector.isSilent(at: 13.4))
        XCTAssertTrue(detector.isSilent(at: 13.5))
        detector.receive(decibels: -30, at: 14)
        XCTAssertFalse(detector.isSilent(at: 14))
        detector.receive(decibels: -.infinity, at: 17)
        XCTAssertTrue(detector.isSilent(at: 17.5))
    }

    func testAQuietRoomIsNotSilence() {
        var detector = SilenceDetector(since: 0)
        for second in 1...20 { detector.receive(decibels: -55, at: Double(second)) }
        XCTAssertFalse(detector.isSilent(at: 20))
    }

    func testAMicrophoneThatSendsNothingIsSilent() {
        XCTAssertTrue(SilenceDetector(since: 0).isSilent(at: 4))
    }
}
