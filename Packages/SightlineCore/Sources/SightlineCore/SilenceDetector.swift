/// Notices when a microphone hears nothing at all, so it is probably muted, unplugged, or the wrong one.
/// A quiet room still makes some noise, so a speaker who stops to think doesn't normally count.
public struct SilenceDetector: Sendable {
    /// Anything louder than this, in decibels below full scale, is sound.
    static let floor = -60.0
    /// Seconds without sound before it counts as silence.
    static let patience = 3.5

    private var lastSound: Double

    /// - Parameter time: When listening began, on the same clock as every other time here.
    public init(since time: Double) {
        lastSound = time
    }

    public mutating func receive(decibels: Double, at time: Double) {
        if decibels > Self.floor { lastSound = time }
    }

    /// Asks the clock rather than the last reading, because a dead microphone may send no readings.
    public func isSilent(at time: Double) -> Bool { time - lastSound >= Self.patience }
}
