import Foundation

/// A press on the bar. Only one that holds still for 1.5 seconds picks the bar up, so a brush past it changes nothing.
public struct BarPress {
    private let start: Double
    private var last: Point
    private var brushed = false
    /// The bar is picked up.
    public private(set) var held = false
    public private(set) var moved = false

    public init(at place: Point, time: Double) {
        last = place
        start = time
    }

    /// How far the bar has to go to follow the pointer.
    public mutating func follow(_ point: Point, at time: Double) -> Size? {
        // A hand never holds perfectly still.
        let away = hypot(point.x - last.x, point.y - last.y) > 8
        if !held {
            brushed = brushed || away
            held = !brushed && time - start >= 1.5
        }
        guard held, moved || away, point != last else { return nil }
        moved = true
        defer { last = point }
        return Size(point.x - last.x, point.y - last.y)
    }
}
