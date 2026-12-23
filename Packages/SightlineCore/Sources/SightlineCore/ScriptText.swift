import Foundation

/// A script split into the words the speaker will say.
/// Text in [square brackets] is a note to the speaker, and a line starting with # names a section.
/// Both are shown, but not expected to be spoken.
public struct ScriptText: Sendable {
    public struct Word: Sendable {
        public let range: NSRange
        public let key: String
    }

    public struct Section: Equatable, Sendable {
        public let title: String
        /// The whole heading line, and the # marks and spaces at its start.
        public let range: NSRange
        public let markerLength: Int
        /// Index of the first word after the heading.
        public let firstWord: Int
    }

    public let text: String
    public let words: [Word]
    public let sections: [Section]
    public let notes: [NSRange]
    private let sentenceStarts: [Int]
    /// Characters in headings and notes.
    private let unspoken: IndexSet

    // swiftlint:disable force_try
    private static let wordPattern = try! NSRegularExpression(pattern: "[\\p{L}\\p{N}]+(?:['’][\\p{L}\\p{N}]+)*")
    private static let headingPattern = try! NSRegularExpression(
        pattern: "^(#{1,6}[ \\t]+)(\\S.*)$", options: .anchorsMatchLines
    )
    private static let notePattern = try! NSRegularExpression(pattern: "\\[[^\\]\\n]*\\]")
    // swiftlint:enable force_try

    public init(_ text: String) {
        self.text = text
        let source = text as NSString
        let all = NSRange(location: 0, length: source.length)
        let headings = Self.headingPattern.matches(in: text, range: all)
        let notes = Self.notePattern.matches(in: text, range: all).map(\.range)
        let unspoken = IndexSet((notes + headings.map(\.range)).flatMap { Array($0.location..<NSMaxRange($0)) })
        let words = Self.words(in: text).filter { !unspoken.contains($0.range.location) }
        self.words = words
        self.unspoken = unspoken
        self.notes = notes
        sections = headings.map { heading in
            Section(
                title: source.substring(with: heading.range(at: 2)).trimmingCharacters(in: .whitespaces),
                range: heading.range,
                markerLength: heading.range(at: 1).length,
                firstWord: words.firstIndex { $0.range.location > heading.range.location } ?? words.count
            )
        }

        var starts: [Int] = []
        for index in words.indices {
            guard index > 0 else { starts.append(0); continue }
            let previousEnd = NSMaxRange(words[index - 1].range)
            let gapLength = words[index].range.location - previousEnd
            let gap = source.substring(with: NSRange(location: previousEnd, length: gapLength))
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

    /// The start of the sentence a word belongs to.
    public func sentenceStart(containing word: Int) -> Int {
        sentenceStarts.last { $0 <= word } ?? 0
    }

    public func section(at word: Int) -> Section? {
        sections.last { $0.firstWord <= word }
    }

    /// The script's own text from one word through another, on one line, without headings and notes.
    public func excerpt(_ range: Range<Int>) -> String {
        guard !range.isEmpty else { return "" }
        let start = words[range.lowerBound].range.location
        var end = NSMaxRange(words[range.upperBound - 1].range)
        let source = text as NSString
        // Take the punctuation that closes the last word.
        while end < source.length, let next = Unicode.Scalar(source.character(at: end)),
              ".,!?…;:\"'”’)".unicodeScalars.contains(next) { end += 1 }
        let spoken = (start..<end).filter { !unspoken.contains($0) }.map(source.character)
        return String(utf16CodeUnits: spoken, count: spoken.count)
            .split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    /// The word containing or nearest before a character offset.
    public func wordIndex(at character: Int) -> Int {
        words.lastIndex { $0.range.location <= character } ?? 0
    }
}
