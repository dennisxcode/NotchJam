import Foundation

/// Dots that the music throws up and gravity brings back down. Each rides on
/// its level, flies past it when the level jumps, and falls back in an arc.
public struct Bouncers {
    /// 0 to 1, one per dot.
    public private(set) var heights: [Double]
    /// Where each dot was a moment ago, for its streak.
    public private(set) var trails: [Double]
    private var speeds: [Double]
    private var lastLevels: [Double]
    /// Each band's recent average. Steady sound sits on it; hits rise above.
    private var averages: [Double]

    public init(count: Int) {
        heights = Array(repeating: 0, count: count)
        trails = heights
        speeds = heights
        lastLevels = heights
        averages = heights
    }

    public var count: Int { heights.count }

    /// The upward speed that throws a resting dot `height` high.
    public static func kick(reaching height: Double, gravity: Double) -> Double { (2 * gravity * height).squareRoot() }

    /// - Parameters:
    ///   - gravity: heights per second squared.
    ///   - kick: upward speed added to every dot, as on a beat.
    ///   - trailRate: how quickly the streaks catch up, per second.
    public mutating func step(levels: [Double], elapsed: Double, gravity: Double, kick: Double = 0, trailRate: Double = 12) {
        guard elapsed > 0 else { return }
        for index in heights.indices {
            // Only what rises above the band's recent average holds a dot
            // up, so that a steady sound lets it settle and a hit throws it.
            let raw = index < levels.count ? min(max(levels[index], 0), 1) : 0
            averages[index] += (raw - averages[index]) * (1 - exp(-elapsed * 1.5))
            let floor = averages[index] * 0.8
            let level = pow(max(raw - floor, 0) / max(1 - floor, 0.05), 1.4)
            let rise = level - lastLevels[index]
            lastLevels[index] = level
            if level >= heights[index] {
                // Thrown: the sharper the jump, the further it flies past.
                heights[index] = level
                speeds[index] = max(speeds[index], min(rise / elapsed * 0.12, 3))
            }
            speeds[index] += kick - gravity * elapsed
            heights[index] += speeds[index] * elapsed
            if heights[index] < level {
                heights[index] = level
                speeds[index] = max(speeds[index], 0)
            }
            if heights[index] > 1 {
                heights[index] = 1
                speeds[index] = min(speeds[index], 0)
            }
            if heights[index] <= 0 {
                // A little bounce off the floor, then rest.
                heights[index] = 0
                speeds[index] = speeds[index] < -0.6 ? -speeds[index] * 0.3 : 0
            }
            trails[index] += (heights[index] - trails[index]) * (1 - exp(-elapsed * trailRate))
        }
    }
}
