import Foundation

public enum PrompterCommand: String, CaseIterable, Codable, Sendable {
    case top, back, next, rolling
}

/// Tracks where the speaker is in a script from a stream of imperfect transcripts.
public struct ScriptFollower: Sendable {
    public let script: ScriptText
    /// Index of the next word to say. Equals `script.words.count` at the end.
    public private(set) var position = 0

    private static let tailLength = 8
    private static let window = 60

    public init(script: ScriptText) {
        self.script = script
    }

    public mutating func jump(to index: Int) {
        position = min(max(index, 0), script.words.count)
    }

    public mutating func perform(_ command: PrompterCommand) {
        switch command {
        case .top: jump(to: 0)
        case .back: jump(to: script.sentenceStart(before: position))
        case .next: jump(to: script.sentenceStart(after: position))
        case .rolling: break
        }
    }

    /// Updates the position from the transcript so far. Returns a command if the speaker gave one.
    /// After a command or a jump, pass only what was said since; older words would pull the position back.
    public mutating func hear(_ transcript: String) -> PrompterCommand? {
        let heard = ScriptText.words(in: transcript).suffix(Self.tailLength).map(\.key)
        if let command = command(in: heard) {
            perform(command)
            return command
        }
        follow(heard)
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
    private func command(in heard: [String]) -> PrompterCommand? {
        guard let word = heard.last, let command = PrompterCommand(rawValue: word) else { return nil }
        let fillers: Set = ["go", "to", "the"]
        guard let wakeEnd = heard.dropLast().lastIndex(where: { !fillers.contains($0) }),
              Self.endsWithWakeWord(heard[...wakeEnd]) else { return nil }
        // The speaker may be reading these words from the script.
        let nearby = script.words[max(0, position - 5)..<min(script.words.count, position + 15)].map(\.key)
        let isScripted = nearby.indices.contains { nearby[$0].hasPrefix("prompt") && nearby[$0...].prefix(4).contains(word) }
        return isScripted ? nil : command
    }

    /// "prompter", including the ways a recognizer mishears it. Not plain "prompt", which people say.
    private static func endsWithWakeWord(_ heard: ArraySlice<String>) -> Bool {
        guard let last = heard.last else { return false }
        return ["prompter", "promptor", "prompters", "prompta"].contains(last)
            || (["her", "er", "or"].contains(last) && heard.dropLast().last == "prompt")
    }
}
