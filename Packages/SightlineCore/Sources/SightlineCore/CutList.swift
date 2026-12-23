import Foundation

/// The parts of a recording to keep: the last read of every word, in script order.
public struct CutList: Equatable, Sendable {
    public struct Clip: Equatable, Sendable, Codable {
        public let words: Range<Int>
        public let text: String
        public let section: String?
        /// Seconds from when the camera started.
        public let start: Double
        public let end: Double
        /// How many times the speaker read the first line of this clip.
        public let take: Int

        public var duration: Double { end - start }
    }

    public struct Chapter: Equatable, Sendable {
        public let title: String
        public let start: Double
    }

    public let clips: [Clip]
    /// Stretches of the script that were never read.
    public let missed: [String]
    /// Chapter times once everything but the clips is cut.
    public let chapters: [Chapter]

    public var duration: Double { clips.reduce(0) { $0 + $1.duration } }

    /// Room left around a clip, because the follower runs a little behind the voice.
    private static let leadIn = 0.6
    private static let tail = 0.4

    static func speaking(_ words: Int) -> Double { Pace.seconds(forWords: words) }

    public init(_ session: Session) {
        let script = ScriptText(session.text)
        let count = script.words.count
        var lastRead = [Int?](repeating: nil, count: count)
        for (index, read) in session.reads.enumerated() where read.firstWord < min(read.end, count) {
            for word in read.firstWord..<min(read.end, count) { lastRead[word] = index }
        }

        var clips: [Clip] = []
        var missed: [String] = []
        var start = 0
        while start < count {
            var end = start + 1
            while end < count, lastRead[end] == lastRead[start] { end += 1 }
            let range = start..<end
            if let index = lastRead[start] {
                let read = session.reads[index]
                let times = Self.times(of: range, in: read)
                let camera = session.rolledAt
                // Cut to the next read, or the clip would run into the flub that caused it.
                let limit = index + 1 < session.reads.count ? session.reads[index + 1].began : .infinity
                let from = max(0, times.start - camera)
                let to = min(times.end + Self.tail, max(limit, times.end)) - camera
                // Anything read before the camera started isn't in the recording.
                if to > from {
                    clips.append(Clip(
                        words: range, text: script.excerpt(range), section: script.section(at: start)?.title,
                        start: from, end: to,
                        take: session.reads[...index].filter { $0.firstWord <= start && start < $0.end }.count
                    ))
                } else {
                    missed.append(script.excerpt(range))
                }
            } else {
                missed.append(script.excerpt(range))
            }
            start = end
        }
        self.clips = clips
        self.missed = missed
        chapters = Self.chapters(script: script, clips: clips, session: session)
    }

    private static func times(of range: Range<Int>, in read: Session.Read) -> (start: Double, end: Double) {
        (max(read.began, time(before: range.lowerBound, in: read) - leadIn), time(before: range.upperBound, in: read))
    }

    /// When the speaker had said every word before `position`, read off between the arrivals around it.
    private static func time(before position: Int, in read: Session.Read) -> Double {
        guard let next = read.arrivals.firstIndex(where: { $0.position >= position }) else {
            return read.arrivals.last?.time ?? read.began
        }
        let arrival = read.arrivals[next]
        let back = arrival.time - speaking(arrival.position - position)
        let floor = next > 0 ? read.arrivals[next - 1].time : read.began
        return max(floor, back)
    }

    private static func chapters(script: ScriptText, clips: [Clip], session: Session) -> [Chapter] {
        script.sections.compactMap { section in
            var elapsed = 0.0
            for clip in clips {
                if clip.words.lowerBound >= section.firstWord { return Chapter(title: section.title, start: elapsed) }
                if clip.words.contains(section.firstWord) {
                    let read = session.reads.last { $0.firstWord <= section.firstWord && section.firstWord < $0.end }
                    let time = read.map { Self.time(before: section.firstWord, in: $0) - session.rolledAt } ?? clip.start
                    return Chapter(title: section.title, start: elapsed + max(0, time - clip.start))
                }
                elapsed += clip.duration
            }
            return nil
        }
    }

    // MARK: - Export

    /// A spreadsheet of the clips, for editing by.
    public var csv: String {
        let rows = clips.enumerated().map { index, clip in
            ["\(index + 1)", Self.timecode(clip.start), Self.timecode(clip.end), String(format: "%.1f", clip.duration),
             "\(clip.take)", clip.section ?? "", clip.text]
        }
        return ([["Clip", "In", "Out", "Seconds", "Take", "Section", "Text"]] + rows)
            .map { $0.map(Self.quoted).joined(separator: ",") }
            .joined(separator: "\r\n") + "\r\n"
    }

    /// Chapter lines for a YouTube description. YouTube needs the first one at 0:00.
    public var youTubeChapters: String {
        chapters.enumerated()
            .map { "\(Pace.clock($0.offset == 0 ? 0 : $0.element.start)) \($0.element.title)" }
            .joined(separator: "\n")
    }

    /// 00:01:02.350
    public static func timecode(_ seconds: Double) -> String {
        let milliseconds = Int((max(0, seconds) * 1000).rounded())
        return String(format: "%02d:%02d:%02d.%03d", milliseconds / 3_600_000, milliseconds / 60_000 % 60,
                      milliseconds / 1000 % 60, milliseconds % 1000)
    }

    private static func quoted(_ field: String) -> String {
        // A leading =, +, - or @ would run as a formula in a spreadsheet.
        let safe = field.first.map { "=+-@".contains($0) } == true ? "'" + field : field
        guard safe.contains(where: { ",\"\r\n".contains($0) }) else { return safe }
        return "\"" + safe.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }
}
