import Foundation

/// A script split into the words the speaker will say.
/// Text in [square brackets] is a note to the speaker: shown, but not expected to be spoken.
public struct ScriptText {
    public struct Word {
        public let range: NSRange
        public let key: String
    }

    public let text: String
    public let words: [Word]
    private let sentenceStarts: [Int]

    private static let wordPattern = try! NSRegularExpression(pattern: "[\\p{L}\\p{N}]+(?:['’][\\p{L}\\p{N}]+)*")
    private static let notePattern = try! NSRegularExpression(pattern: "\\[[^\\]\\n]*\\]")

    public init(_ text: String) {
        self.text = text
        let source = text as NSString
        let notes = Self.notePattern.matches(in: text, range: NSRange(location: 0, length: source.length)).map(\.range)
        words = Self.words(in: text).filter { word in
            !notes.contains { NSLocationInRange(word.range.location, $0) }
        }

        var starts: [Int] = []
        for index in words.indices {
            guard index > 0 else { starts.append(0); continue }
            let previousEnd = NSMaxRange(words[index - 1].range)
            let gap = source.substring(with: NSRange(location: previousEnd, length: words[index].range.location - previousEnd))
            let endsSentence = gap.contains { ".!?…".contains($0) } && gap.contains(where: \.isWhitespace)
            if endsSentence || gap.contains(where: \.isNewline) { starts.append(index) }
        }
        sentenceStarts = starts
    }

    static func words(in text: String) -> [Word] {
        let source = text as NSString
        return wordPattern.matches(in: text, range: NSRange(location: 0, length: source.length)).map { match in
            let key = source.substring(with: match.range)
                .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
                .filter { $0 != "'" && $0 != "’" }
            return Word(range: match.range, key: key)
        }
    }

    /// The start of the current sentence, or of the one before it when the speaker has barely begun.
    public func sentenceStart(before position: Int) -> Int {
        guard let current = sentenceStarts.lastIndex(where: { $0 <= position }) else { return 0 }
        // Past the last word, the "current" sentence is the one just finished.
        if position - sentenceStarts[current] > 2 || position >= words.count || current == 0 {
            return sentenceStarts[current]
        }
        return sentenceStarts[current - 1]
    }

    public func sentenceStart(after position: Int) -> Int {
        sentenceStarts.first { $0 > position } ?? words.count
    }

    /// The word containing or nearest before a character offset.
    public func wordIndex(at character: Int) -> Int {
        words.lastIndex { $0.range.location <= character } ?? 0
    }
}
