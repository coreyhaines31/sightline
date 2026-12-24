/// Turns the transcriber's results into what the speaker said since the last command or jump.
///
/// Each result repeats every word that isn't final yet, so forgetting means skipping the first few words.
/// The transcriber may revise or finalize some of those words in between, which shifts the count, so the
/// last forgotten words are also remembered and looked for near the expected place.
public struct TranscriptMemory {
    private var words: [String] = []
    private var end = 0.0
    private var forgottenCount = 0
    private var lastForgotten: [String] = []
    /// Words spoken before this audio time are forgotten, even if they are reported later.
    private var forgottenUntil = 0.0

    public init() {}

    /// Returns the remembered words, or nil when the result adds nothing to follow.
    /// - Parameters:
    ///   - end: Where the result's audio ends, which for a final result includes the silence after it.
    ///   - spokenAt: When its last word was spoken.
    public mutating func receive(_ text: String, end: Double, spokenAt: Double? = nil, isFinal: Bool) -> String? {
        let received = text.split(whereSeparator: \.isWhitespace).map { $0.lowercased() }
        if isFinal, words.isEmpty, lastForgotten.isEmpty, (spokenAt ?? end) > forgottenUntil {
            // A short word after a pause can arrive only as final, with no earlier result.
            self.end = end
            return received.isEmpty ? nil : received.joined(separator: " ")
        }
        if isFinal {
            // Later results leave these words out. They were already reported, so there is nothing new here.
            words.removeFirst(min(received.count, words.count))
            forgottenCount = max(0, forgottenCount - received.count)
            if end >= forgottenUntil || forgottenEnd(in: received, near: received.count, within: received.count) != nil {
                forgottenCount = 0
                lastForgotten = []
            }
            return nil
        }
        words = received
        self.end = end
        if end <= forgottenUntil { forgetWords() }
        let start = forgottenEnd(in: words, near: forgottenCount, within: 3) ?? forgottenCount
        return start < words.count ? words[start...].joined(separator: " ") : nil
    }

    /// Forgets the words reported so far. Speech after them still counts.
    public mutating func forgetReported() {
        forgetWords()
        forgottenUntil = end
    }

    /// Forgets everything spoken before an audio time, including words still being transcribed.
    public mutating func forget(until time: Double) {
        forgetWords()
        forgottenUntil = time
    }

    private mutating func forgetWords() {
        forgottenCount = words.count
        lastForgotten = words.suffix(2)
    }

    /// The index just past the last forgotten words, choosing the match closest to `expected`.
    private func forgottenEnd(in words: [String], near expected: Int, within reach: Int) -> Int? {
        guard !lastForgotten.isEmpty else { return nil }
        return words.indices.map { $0 + 1 }
            .filter { abs($0 - expected) <= reach && words[..<$0].suffix(lastForgotten.count).elementsEqual(lastForgotten) }
            .min { abs($0 - expected) < abs($1 - expected) }
    }
}
