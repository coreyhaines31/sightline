import Foundation

enum PedalAction: String, Codable, CaseIterable, Identifiable {
    case back, next, top, pause, rolling
    var id: Self { self }

    var title: String {
        switch self {
        case .back: "Back a sentence"
        case .next: "Skip a sentence"
        case .top: "Back to top"
        case .pause: "Pause or resume"
        case .rolling: "Camera is rolling"
        }
    }
}

enum ScrollMode: String, Codable, CaseIterable {
    case voice, steady
}

struct PrompterSettings: Codable, Equatable {
    /// UUID of the teleprompter's display. Nil means the first display that isn't the main one.
    var displayID: String?
    var isMirrored = true
    var fontSize = 72.0
    /// Share of the display's width the text may use. Narrower text means less visible eye movement.
    var textWidth = 0.75
    /// How far down the display the current line sits, so it can line up with the lens.
    var readingLine = 0.42
    var scrollMode = ScrollMode.voice
    /// Speed of steady scrolling, in words per minute.
    var steadySpeed = 150.0
    var pedal: [PedalAction: PedalKey] = [:]

    init() {}

    /// Falls back to the default for anything missing, so settings survive new versions.
    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        func value<Value: Decodable>(_ key: CodingKeys, _ fallback: Value) -> Value {
            (try? values.decodeIfPresent(Value.self, forKey: key)) ?? fallback
        }
        displayID = try? values.decodeIfPresent(String.self, forKey: .displayID)
        isMirrored = value(.isMirrored, isMirrored)
        fontSize = value(.fontSize, fontSize)
        textWidth = value(.textWidth, textWidth)
        readingLine = value(.readingLine, readingLine)
        scrollMode = value(.scrollMode, scrollMode)
        steadySpeed = value(.steadySpeed, steadySpeed)
        pedal = value(.pedal, pedal)
    }
}
