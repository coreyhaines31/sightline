import Foundation

/// How long a script takes to say.
public enum Pace {
    /// A comfortable speed for talking to camera.
    public static let defaultWordsPerMinute = 150.0

    public static func seconds(forWords count: Int, at wordsPerMinute: Double = defaultWordsPerMinute) -> Double {
        Double(count) / wordsPerMinute * 60
    }

    /// 0:07, 12:30, 1:02:03
    public static func clock(_ seconds: Double) -> String {
        let total = Int(max(0, seconds).rounded(.down))
        let (hours, minutes, rest) = (total / 3600, total / 60 % 60, total % 60)
        return hours > 0 ? String(format: "%d:%02d:%02d", hours, minutes, rest) : String(format: "%d:%02d", minutes, rest)
    }
}
