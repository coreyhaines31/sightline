import SightlineCore
import XCTest

final class TranscriptMemoryTests: XCTestCase {
    func testACommandStaysForgottenWhenOnlyTheWordsBeforeItBecomeFinal() {
        var memory = TranscriptMemory()
        XCTAssertEqual(memory.receive("banana prompter back", end: 3, isFinal: false), "banana prompter back")
        memory.forgetReported()
        XCTAssertNil(memory.receive("banana", end: 1, isFinal: true))
        XCTAssertNil(memory.receive("prompter back", end: 3.2, isFinal: false))
        XCTAssertEqual(memory.receive("prompter back let's make", end: 4, isFinal: false), "let's make")
        XCTAssertNil(memory.receive("prompter back let's make", end: 4, isFinal: true))
        XCTAssertEqual(memory.receive("sure", end: 5, isFinal: false), "sure")
    }

    func testAPedalPressForgetsWordsStillBeingTranscribed() {
        var memory = TranscriptMemory()
        _ = memory.receive("this little", end: 2, isFinal: false)
        memory.forget(until: 2.5)
        XCTAssertNil(memory.receive("this little guy", end: 2.4, isFinal: false))
        XCTAssertEqual(memory.receive("this little guy chances", end: 3, isFinal: false), "chances")
    }

    func testACommandStaysForgottenWhenEarlierWordsAreRevised() {
        var memory = TranscriptMemory()
        _ = memory.receive("banana prompter back", end: 3, isFinal: false)
        memory.forgetReported()
        XCTAssertNil(memory.receive("banana off ugh", end: 1.5, isFinal: true))
        XCTAssertNil(memory.receive("prompter back", end: 3.2, isFinal: false))
        XCTAssertEqual(memory.receive("prompter back let's", end: 4, isFinal: false), "let's")
        XCTAssertEqual(memory.receive("prompter back let's prompter back", end: 5, isFinal: false), "let's prompter back")
    }

    func testRereadingTheSameLineAfterAPedalPressCounts() {
        var memory = TranscriptMemory()
        _ = memory.receive("it's amazing", end: 1, isFinal: false)
        memory.forget(until: 2)
        XCTAssertNil(memory.receive("it's amazing", end: 1, isFinal: true))
        XCTAssertEqual(memory.receive("it's amazing", end: 4, isFinal: false), "it's amazing")
    }

    func testWordsThatArriveOnlyAsFinalAreReportedOnce() {
        var memory = TranscriptMemory()
        _ = memory.receive("it's amazing prompter", end: 2, isFinal: false)
        XCTAssertNil(memory.receive("it's amazing prompter", end: 3, isFinal: true))
        XCTAssertEqual(memory.receive("top", end: 6, isFinal: true), "top")
        memory.forgetReported()
        XCTAssertEqual(memory.receive("you've built", end: 7, isFinal: false), "you've built")
        memory.forget(until: 9)
        XCTAssertNil(memory.receive("you've built", end: 7.5, isFinal: true))
        XCTAssertNil(memory.receive("an agent", end: 10, spokenAt: 8.5, isFinal: true), "Spoken before the pedal press")
    }
}
