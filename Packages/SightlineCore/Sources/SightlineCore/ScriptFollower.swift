import Foundation

public enum PrompterCommand: String, CaseIterable, Codable, Sendable {
    case top, back, next, rolling, pause, resume
}

/// Tracks where the speaker is in a script from a stream of imperfect transcripts.
public struct ScriptFollower: Sendable {
    public let script: ScriptText
    /// Index of the next word to say. Equals `script.words.count` at the end.
    public private(set) var position = 0
    /// Paused by voice: speech no longer moves the position, but commands still work.
    public private(set) var isPaused = false

    private static let tailLength = 8
    private static let window = 60
    /// Seconds after "prompter" in which the rest of a command still counts. The transcriber drops
    /// "prompter" from its text when it makes it final, which a two-second pause is enough to cause.
    private static let commandWindow = 4.0
    /// When "prompter" was last heard with no command after it yet.
    private var wokenAt: Double?

    public init(script: ScriptText) {
        self.script = script
    }

    public mutating func jump(to index: Int) {
        position = min(max(index, 0), script.words.count)
        wokenAt = nil
    }

    /// Call when the microphone starts again. A half-heard command and its clock are gone.
    public mutating func beginListening() { wokenAt = nil }

    public mutating func perform(_ command: PrompterCommand) {
        wokenAt = nil
        switch command {
        case .top: jump(to: 0)
        case .back: jump(to: script.sentenceStart(before: position))
        case .next: jump(to: script.sentenceStart(after: position))
        case .rolling: break
        case .pause: isPaused = true
        case .resume: isPaused = false
        }
    }

    /// Updates the position from the transcript so far. Returns a command if the speaker gave one.
    /// After a command or a jump, pass only what was said since; older words would pull the position back.
    /// - Parameter time: When its last word was spoken, in seconds since listening began.
    public mutating func hear(_ transcript: String, at time: Double) -> PrompterCommand? {
        let heard = ScriptText.words(in: transcript).suffix(Self.tailLength).map(\.key)
        if let command = command(in: heard, at: time) {
            perform(command)
            return command
        }
        if !isPaused { follow(heard) }
        return nil
    }

    // MARK: - Following

    /// Aligns the last few heard words with the script around the current position. Each candidate
    /// position earns points for matching words and must earn more the further away it is, so a
    /// common phrase elsewhere in the script does not pull the speaker off their line.
    private mutating func follow(_ heard: [String]) {
        let low = max(0, position - Self.window)
        let high = min(script.words.count, position + Self.window)
        guard !heard.isEmpty, low < high else { return }

        let width = high - low
        var previousRow = [Double](repeating: 0, count: width + 1)
        var best = [Double](repeating: -.infinity, count: width)
        var endsOnLastHeard = [Bool](repeating: false, count: width)

        for (row, word) in heard.enumerated() {
            var currentRow = [Double](repeating: 0, count: width + 1)
            let unmatchedAfter = heard.count - 1 - row
            for column in 0..<width {
                var score = max(0, previousRow[column + 1] - 1, currentRow[column] - 1)
                if Self.sounds(word, like: script.words[low + column].key) {
                    let matched = previousRow[column] + (word.count <= 3 ? 1 : 2)
                    score = max(score, matched)
                    let candidate = matched - 0.75 * Double(unmatchedAfter)
                    if candidate >= best[column] {
                        best[column] = candidate
                        endsOnLastHeard[column] = unmatchedAfter == 0
                    }
                }
                currentRow[column + 1] = score
            }
            previousRow = currentRow
        }

        var target = position
        var bestMargin = 0.0
        for column in 0..<width where best[column] > -.infinity {
            let distance = low + column + 1 - position
            if distance < -3, !endsOnLastHeard[column] { continue }
            let margin = best[column] - Self.pointsNeeded(toMove: distance)
            let candidate = distance >= -3 && distance <= 0 ? position : position + distance
            if margin > bestMargin || (margin == bestMargin && abs(candidate - position) < abs(target - position)) {
                bestMargin = margin
                target = candidate
            }
        }
        position = target
    }

    private static func pointsNeeded(toMove distance: Int) -> Double {
        switch distance {
        case ..<(-3): 6
        case ...0: 0
        default: min(6, 0.9 + 0.5 * Double(distance - 1))
        }
    }

    /// Equal, or the same word with a different ending (build/built, teammate/teammates).
    private static func sounds(_ a: String, like b: String) -> Bool {
        if a == b { return true }
        let shared = zip(a, b).prefix { $0 == $1 }.count
        return shared >= 4 && Double(shared) >= 0.7 * Double(max(a.count, b.count))
    }

    // MARK: - Commands

    /// A command counts only as the newest words. While revising, the transcriber can briefly repeat
    /// an earlier command in the middle of its text, which must not run it again.
    private mutating func command(in heard: [String], at time: Double) -> PrompterCommand? {
        var sinceWake = heard[...]
        if let wakeEnd = heard.indices.last(where: { Self.endsWithWakeWord(heard[...$0]) }) {
            sinceWake = heard[(wakeEnd + 1)...]
            wokenAt = sinceWake.allSatisfy(Self.fillers.contains) ? time : nil
        } else if let woken = wokenAt, time - woken <= Self.commandWindow {
            // One word may still be growing into a command. More than that is ordinary speech.
            if sinceWake.filter({ !Self.fillers.contains($0) }).count > 1 { wokenAt = nil }
        } else {
            wokenAt = nil
            return nil
        }
        guard let word = sinceWake.last, let command = PrompterCommand(rawValue: word),
              sinceWake.dropLast().allSatisfy(Self.fillers.contains),
              command != (isPaused ? .pause : .resume) else { return nil }
        // The speaker may be reading these words from the script.
        let nearby = script.words[max(0, position - 5)..<min(script.words.count, position + 15)].map(\.key)
        let isScripted = nearby.indices.contains { nearby[$0].hasPrefix("prompt") && nearby[$0...].prefix(4).contains(word) }
        return isScripted ? nil : command
    }

    private static let fillers: Set = ["go", "to", "the"]

    /// "prompter", including the ways a recognizer mishears it. Not plain "prompt", which people say,
    /// or the end of "tele prompter".
    private static func endsWithWakeWord(_ heard: ArraySlice<String>) -> Bool {
        guard let last = heard.last, heard.dropLast().last != "tele" else { return false }
        return ["prompter", "promptor", "prompters", "prompta"].contains(last)
            || (["her", "er", "or"].contains(last) && heard.dropLast().last == "prompt")
    }
}
