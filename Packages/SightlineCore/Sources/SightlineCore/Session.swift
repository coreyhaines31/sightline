import Foundation

/// One time through the prompter: when each stretch of the script was read.
public struct Session: Codable, Identifiable, Equatable, Sendable {
    /// A stretch read without going back or skipping.
    public struct Read: Codable, Equatable, Sendable {
        public struct Arrival: Codable, Equatable, Sendable {
            /// How far the speaker had got: the index after the last word said.
            public var position: Int
            public var time: Double
        }

        public var firstWord: Int
        public var began: Double
        public var arrivals: [Arrival] = []

        public var end: Int { arrivals.last?.position ?? firstWord }
    }

    public let id: UUID
    public let scriptID: UUID
    /// The script as it was read. Editing it later must not move the cuts.
    public let text: String
    public let date: Date
    public private(set) var reads: [Read] = []
    /// When the camera started, in seconds after the session did.
    public var rolledAt: Double = 0
    public var length: Double = 0

    /// Following jumps this many words only when the speaker skipped something.
    private static let skip = 7

    public init(id: UUID = UUID(), scriptID: UUID, text: String, date: Date) {
        self.id = id
        self.scriptID = scriptID
        self.text = text
        self.date = date
    }

    /// The speaker was moved to a word by a command, a pedal, or a click, or resumed there after a voice
    /// pause. Time between the last word heard and this belongs to neither read, so cuts leave it out.
    public mutating func jump(to position: Int, at time: Double) {
        begin(at: position, time: time)
    }

    /// The follower heard the speaker reach a position.
    public mutating func follow(to position: Int, in script: ScriptText, at time: Double) {
        let current = reads.last?.end ?? 0
        guard position != current else { return }
        if reads.isEmpty { begin(at: 0, time: 0) }
        if position < current || position - current > Self.skip {
            // They reread or skipped, and are already a few words in by the time the follower is sure.
            let start = script.sentenceStart(containing: max(0, position - 1))
            begin(at: start, time: max(reads.last?.arrivals.last?.time ?? 0, time - CutList.speaking(position - start)))
        }
        reads[reads.count - 1].arrivals.append(.init(position: position, time: time))
    }

    private mutating func begin(at position: Int, time: Double) {
        if let last = reads.last, last.arrivals.isEmpty { reads.removeLast() }
        reads.append(Read(firstWord: position, began: time))
    }
}
