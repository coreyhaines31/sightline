@testable import SightlineCore
import XCTest

private extension ScriptFollower {
    /// For tests where time doesn't matter.
    mutating func hear(_ transcript: String) -> PrompterCommand? { hear(transcript, at: 0) }
}

final class ScriptFollowerTests: XCTestCase {
    private let script = ScriptText("""
    You’ve built an agent. It’s amazing. [smile at camera]
    Let’s make sure your teammates and the right people at your organization can talk to it, \
    chat with it, maybe make a new friend.
    Chances are you built this little guy in your personal workspace. The agents and skills you built there \
    are only available to you.
    """)

    private func follower(at word: String? = nil) -> ScriptFollower {
        var follower = ScriptFollower(script: script)
        if let word { follower.jump(to: script.words.firstIndex { $0.key == word }!) }
        return follower
    }

    private func nextWord(_ follower: ScriptFollower) -> String? {
        follower.position < script.words.count ? script.words[follower.position].key : nil
    }

    func testFollowsAGrowingTranscriptWordByWordAndSkipsNotes() {
        var follower = follower()
        let spoken = "you've built an agent it's amazing let's make sure your teammates".split(separator: " ")
        for count in 1...spoken.count {
            XCTAssertNil(follower.hear(spoken.prefix(count).joined(separator: " ")))
            XCTAssertEqual(follower.position, count)
        }
    }

    func testToleratesMisheardAndMissingWords() {
        var follower = follower(at: "teammates")
        _ = follower.hear("team mates and the write people at organizations can")
        XCTAssertEqual(nextWord(follower), "talk")
    }

    func testStaysPutDuringAdLibs() {
        var follower = follower(at: "chances")
        _ = follower.hear("maybe make a new friend")
        _ = follower.hear("maybe make a new friend and by the way that is a true story you know")
        XCTAssertEqual(nextWord(follower), "chances")
    }

    func testReturnsToALineTheSpeakerRereads() {
        var follower = follower(at: "chances")
        _ = follower.hear("a new friend let's make sure your teammates and the")
        XCTAssertEqual(nextWord(follower), "right")
    }

    func testCatchesUpWhenTheSpeakerSkipsAhead() {
        var follower = follower()
        _ = follower.hear("chances are you built this little guy")
        XCTAssertEqual(nextWord(follower), "in")
    }

    func testRepeatedPhraseResolvesToTheNearestOne() {
        let refrain = ScriptText("""
            We ship every single Friday. Nobody slows down here. We ship every single Friday. Then we rest.
            """)
        var follower = ScriptFollower(script: refrain)
        _ = follower.hear("we ship every single friday")
        XCTAssertEqual(follower.position, 5)
        _ = follower.hear("we ship every single friday")
        XCTAssertEqual(follower.position, 5)
    }

    func testVoiceCommands() {
        var follower = follower(at: "maybe")
        XCTAssertEqual(follower.hear("chat with it maybe prompter back"), .back)
        XCTAssertEqual(nextWord(follower), "lets")
        XCTAssertEqual(follower.hear("Prompter, next"), .next)
        XCTAssertEqual(nextWord(follower), "chances")
        XCTAssertEqual(follower.hear("ugh prompt her go to the top"), .top)
        XCTAssertEqual(follower.position, 0)
    }

    func testAGarbledRepeatOfAnEarlierCommandDoesNotRunItAgain() {
        var follower = follower(at: "lets")
        XCTAssertNil(follower.hear("prompter back let's prompter back let"))
        XCTAssertEqual(nextWord(follower), "lets")
    }

    func testACommandSurvivesAPauseThatMakesPrompterFinal() {
        // The transcriber starts over after making words final, so "prompter" is gone from the second result.
        var follower = follower(at: "maybe")
        XCTAssertNil(follower.hear("chat with it maybe prompter", at: 10))
        XCTAssertNil(follower.hear("to", at: 12.8))
        XCTAssertEqual(follower.hear("to the top", at: 13), .top)
        XCTAssertEqual(follower.position, 0)
        XCTAssertNil(follower.hear("next", at: 13.5), "One wake word gives one command")
    }

    func testAPauseAfterPrompterExpires() {
        var follower = follower(at: "chances")
        XCTAssertNil(follower.hear("prompter", at: 10))
        XCTAssertNil(follower.hear("back", at: 15))
        XCTAssertEqual(nextWord(follower), "chances")
    }

    func testOtherSpeechOrAPedalPressEndsTheWaitForACommand() {
        var follower = follower(at: "chances")
        XCTAssertNil(follower.hear("prompter", at: 10))
        XCTAssertNil(follower.hear("sorry about that next", at: 11))
        XCTAssertNil(follower.hear("next", at: 11.5))
        XCTAssertNil(follower.hear("prompter um", at: 20))
        XCTAssertNil(follower.hear("next", at: 21))
        XCTAssertNil(follower.hear("prompter", at: 30))
        follower.perform(.back)
        XCTAssertNil(follower.hear("top", at: 31))
        XCTAssertEqual(nextWord(follower), "lets")
    }

    func testTeleprompterIsNotTheWakeWord() {
        var follower = ScriptFollower(script: ScriptText("I read from a teleprompter. Next, the camera."))
        XCTAssertNil(follower.hear("i read from a tele prompter", at: 0))
        XCTAssertNil(follower.hear("next", at: 1))
        XCTAssertEqual(follower.script.words[follower.position].key, "the")
    }

    func testAVoicePauseHoldsThePlaceUntilResumed() {
        var follower = follower(at: "chances")
        XCTAssertNil(follower.hear("prompter resume"), "Nothing to resume")
        XCTAssertEqual(follower.hear("prompter pause"), .pause)
        XCTAssertNil(follower.hear("chances are you built this little guy"))
        XCTAssertNil(follower.hear("prompter pause"))
        XCTAssertEqual(nextWord(follower), "chances")
        XCTAssertNil(follower.hear("prompter", at: 60))
        XCTAssertEqual(follower.hear("resume", at: 63), .resume)
        XCTAssertNil(follower.hear("chances are you"))
        XCTAssertEqual(nextWord(follower), "built")
    }

    func testOtherCommandsWorkDuringAVoicePauseWithoutEndingIt() {
        var follower = follower(at: "chances")
        _ = follower.hear("prompter pause")
        XCTAssertEqual(follower.hear("prompter back"), .back)
        XCTAssertNil(follower.hear("let's make sure"))
        XCTAssertEqual(nextWord(follower), "lets")
    }

    func testScriptedWordsAreNotCommands() {
        var follower = ScriptFollower(script: ScriptText("Say prompter back to rewind. Then write a prompt. Next, run it."))
        XCTAssertNil(follower.hear("say prompter back"))
        XCTAssertEqual(follower.position, 3)
        XCTAssertNil(follower.hear("then write a prompt next"))
        XCTAssertEqual(follower.position, 10)
    }

    func testHeadingsNameSectionsAndAreNotSpoken() {
        let script = ScriptText("# The Hook\nHello there.\n\n## Fix it\nCall them #1 now.")
        XCTAssertEqual(script.words.map(\.key), ["hello", "there", "call", "them", "1", "now"])
        XCTAssertEqual(script.sections.map(\.title), ["The Hook", "Fix it"])
        XCTAssertEqual(script.sections.map(\.firstWord), [0, 2])
        XCTAssertEqual(script.section(at: 1)?.title, "The Hook")
        XCTAssertEqual(script.sentenceStart(after: 0), 2)
    }

    func testRollingDoesNotMoveTheScript() {
        var follower = follower(at: "chances")
        XCTAssertEqual(follower.hear("prompter rolling"), .rolling)
        XCTAssertEqual(nextWord(follower), "chances")
    }

    func testBackStepsThroughSentences() {
        var follower = follower(at: "teammates")
        follower.perform(.back)
        XCTAssertEqual(nextWord(follower), "lets")
        follower.perform(.back)
        XCTAssertEqual(nextWord(follower), "its")
        follower.jump(to: script.words.count)
        follower.perform(.back)
        XCTAssertEqual(nextWord(follower), "the")
    }
}
