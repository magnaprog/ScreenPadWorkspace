import Foundation

/// How macOS 26 brings its volume bar and takes it away, measured from a screen recording: one spring without overshoot, for the glass,
/// the text, the size, and the place. Ours moves the same way, and either bar goes on where the other was.
public struct BarMotion {
    private static let rate = 13.7
    private var start = Date.distantPast
    private var end = Date.distantPast
    private var from = (away: 1.0, speed: 0.0)

    public init() {}

    /// 0 for fully there, 1 for gone.
    public func away(at date: Date) -> Double { state(at: date).away }

    /// The bar was asked for, and will leave after some seconds. A new window needs a moment to come.
    public mutating func show(at date: Date, for seconds: Double, after wait: Double = 0) {
        if date > start {
            let now = state(at: date), gone = now.away > 0.99
            from = gone ? (1, 0) : now
            start = date.addingTimeInterval(gone ? wait : 0)
        }
        end = date.addingTimeInterval(seconds + 0.01)
    }

    /// Something else brought the bar, and it is up.
    public mutating func isUp(at date: Date) {
        from = (0, 0)
        start = date
        end = .distantFuture
    }

    private func state(at date: Date) -> (away: Double, speed: Double) {
        let up = Self.settle(from, after: min(date, end).timeIntervalSince(start))
        guard date > end else { return up }
        let left = Self.settle((up.away - 1, up.speed), after: date.timeIntervalSince(end))
        return (left.away + 1, left.speed)
    }

    /// Where a spring at rest at 0 is after some time.
    private static func settle(_ from: (away: Double, speed: Double), after time: Double) -> (away: Double, speed: Double) {
        let time = min(max(time, 0), 10), push = from.speed + rate * from.away, fade = exp(-rate * time)
        return ((from.away + push * time) * fade, (from.speed - rate * push * time) * fade)
    }
}
