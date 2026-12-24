import SightlineCore
import XCTest

final class CutListTests: XCTestCase {
    private let script = ScriptText("""
    # Hook
    Most launches fail early. [pause] Here is the reason why.
    # Fix
    Call five customers today. Write down every word.
    """)
    // Words: 0-3 Most…early, 4-8 Here…why, 9-12 Call…today, 13-16 Write…word

    private func session() -> Session {
        Session(scriptID: UUID(), text: script.text, date: Date(timeIntervalSince1970: 0))
    }

    /// Reads words one at a time, half a second each, starting at `time`.
    private func read(_ words: Range<Int>, from time: Double, into session: inout Session) {
        for (offset, word) in words.enumerated() {
            session.follow(to: word + 1, in: script, at: time + 0.5 * Double(offset + 1))
        }
    }

    func testOneCleanReadIsOneClip() {
        var session = session()
        read(0..<17, from: 2, into: &session)
        let cuts = CutList(session)
        XCTAssertEqual(cuts.clips.map(\.words), [0..<17])
        XCTAssertEqual(cuts.clips[0].text, """
            Most launches fail early. Here is the reason why. Call five customers today. Write down every word.
            """)
        XCTAssertEqual(cuts.clips[0].take, 1)
        XCTAssertEqual(cuts.missed, [])
        // The first word lands at 2.5 s and the last at 10.5 s.
        XCTAssertLessThanOrEqual(cuts.clips[0].start, 2.1)
        XCTAssertGreaterThan(cuts.clips[0].start, 1)
        XCTAssertEqual(cuts.clips[0].end, 10.9, accuracy: 0.01)
    }

    func testAFlubKeepsOnlyTheLastReadOfThatLine() {
        var session = session()
        read(0..<7, from: 0, into: &session)     // stumbles partway through the second sentence
        session.jump(to: 4, at: 6)
        read(4..<17, from: 7, into: &session)
        let cuts = CutList(session)
        XCTAssertEqual(cuts.clips.map(\.words), [0..<4, 4..<17])
        XCTAssertEqual(cuts.clips.map(\.take), [1, 2])
        XCTAssertEqual(cuts.clips[0].text, "Most launches fail early.")
        // The first clip ends after "early" (2.0 s), well before the flubbed words that follow it.
        XCTAssertEqual(cuts.clips[0].end, 2.4, accuracy: 0.01)
        XCTAssertGreaterThanOrEqual(cuts.clips[1].start, 6)
    }

    func testGoingBackForOneLineKeepsWhatWasReadAfterIt() {
        var session = session()
        read(0..<17, from: 0, into: &session)
        session.jump(to: 4, at: 20)
        read(4..<9, from: 21, into: &session)
        let cuts = CutList(session)
        XCTAssertEqual(cuts.clips.map(\.words), [0..<4, 4..<9, 9..<17])
        XCTAssertGreaterThan(cuts.clips[1].start, 20)
        XCTAssertLessThan(cuts.clips[2].start, 10)
    }

    func testRereadingWithoutACommandStartsANewTake() {
        var session = session()
        read(0..<8, from: 0, into: &session)
        // The follower is only sure once three words of the reread are heard.
        session.follow(to: 7, in: script, at: 7)
        read(7..<17, from: 7, into: &session)
        XCTAssertEqual(CutList(session).clips.map(\.words), [0..<4, 4..<17])
        XCTAssertGreaterThan(CutList(session).clips[1].start, 4)
    }

    func testAPauseInTheMiddleOfALineIsCutOut() {
        var session = session()
        read(0..<6, from: 0, into: &session)
        session.jump(to: 6, at: 60)
        read(6..<17, from: 60, into: &session)
        let cuts = CutList(session)
        XCTAssertEqual(cuts.clips.map(\.words), [0..<6, 6..<17])
        XCTAssertEqual(cuts.clips.map(\.take), [1, 1])
        XCTAssertEqual(cuts.clips[0].end, 3.4, accuracy: 0.01)
        XCTAssertGreaterThanOrEqual(cuts.clips[1].start, 60)
        XCTAssertLessThan(cuts.duration, 10)
        XCTAssertEqual(cuts.missed, [])
    }

    func testSkippedLinesAreReportedAsMissed() {
        var session = session()
        read(0..<4, from: 0, into: &session)
        session.jump(to: 9, at: 3)
        read(9..<17, from: 3, into: &session)
        XCTAssertEqual(CutList(session).missed, ["Here is the reason why."])
    }

    func testTimesCountFromWhenTheCameraStarted() {
        var session = session()
        read(0..<17, from: 10, into: &session)
        let before = CutList(session).clips[0]
        session.rolledAt = 6
        let after = CutList(session).clips[0]
        XCTAssertEqual(after.start, before.start - 6, accuracy: 0.001)
        XCTAssertEqual(after.end, before.end - 6, accuracy: 0.001)

        session.rolledAt = 60
        XCTAssertEqual(CutList(session).clips, [])
        XCTAssertEqual(CutList(session).missed.count, 1)
    }

    func testChaptersUseTheEditedLength() {
        var session = session()
        read(0..<9, from: 0, into: &session)
        session.jump(to: 0, at: 100)
        read(0..<17, from: 100, into: &session)
        let cuts = CutList(session)
        XCTAssertEqual(cuts.chapters.map(\.title), ["Hook", "Fix"])
        XCTAssertEqual(cuts.chapters[1].start, 4.5, accuracy: 0.7)
        XCTAssertEqual(cuts.youTubeChapters.components(separatedBy: "\n").first, "0:00 Hook")
    }

    func testCSVQuotesTextAndCannotRunFormulas() {
        let text = ScriptText("Yes, \"really\" now.")
        var session = Session(scriptID: UUID(), text: "# =SUM(1)\n" + text.text, date: .now)
        for word in 1...3 { session.follow(to: word, in: ScriptText(session.text), at: Double(word)) }
        let row = CutList(session).csv.components(separatedBy: "\r\n")[1]
        XCTAssertTrue(row.hasSuffix(",1,'=SUM(1),\"Yes, \"\"really\"\" now.\""), row)
    }
}
