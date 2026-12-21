import CoreGraphics
import Foundation

/// How the soundwave is drawn.
public enum WaveStyle: String, CaseIterable, Identifiable, Sendable {
    case bars, dots, line
    public var id: String { rawValue }
}

/// Where the soundwave grows from.
public enum WaveOrigin: String, CaseIterable, Identifiable, Sendable {
    case middle, bottom
    public var id: String { rawValue }
}

/// The soundwave for one frame, in a box with its origin at the bottom left:
/// a few paths, each filled or stroked, some of them faint.
public struct WaveShape {
    public struct Part {
        public var path: CGPath
        public var opacity: Float
        /// Above 0 for a stroked line; 0 to fill.
        public var lineWidth: CGFloat
    }

    /// Back to front.
    public var parts: [Part] = []

    private static func isDrawable(_ size: CGSize) -> Bool { size.width > 1 && size.height > 1 }

    // MARK: - Bars

    /// - Parameter levels: one per bar, 0 to 1, low notes first.
    public static func bars(_ levels: [CGFloat], origin: WaveOrigin, size: CGSize) -> WaveShape {
        var shape = WaveShape()
        guard isDrawable(size), !levels.isEmpty else { return shape }
        let path = CGMutablePath()
        // No thicker than a fraction of the height, so that big waves stay light.
        let count = CGFloat(levels.count)
        let slot = min(size.width / (count * 1.6 - 0.6), max(2, size.height * 0.13))
        let step = count > 1 ? (size.width - slot) / (count - 1) : 0
        for (index, level) in levels.enumerated() {
            let height = max(slot, size.height * min(max(level, 0), 1))
            path.addRoundedRect(in: CGRect(x: CGFloat(index) * step, y: origin == .middle ? (size.height - height) / 2 : 0,
                                           width: slot, height: height), cornerWidth: slot / 2, cornerHeight: slot / 2)
        }
        shape.parts = [Part(path: path, opacity: 1, lineWidth: 0)]
        return shape
    }

    // MARK: - Dots

    /// Bouncing dots with a streak behind each. From the middle every dot is
    /// a pair that flies apart and comes back together.
    /// - Parameters:
    ///   - heights: 0 to 1, one per dot.
    ///   - trails: where each dot was a moment ago.
    public static func dots(heights: [Double], trails: [Double], origin: WaveOrigin, size: CGSize) -> WaveShape {
        var shape = WaveShape()
        guard isDrawable(size), !heights.isEmpty else { return shape }
        let column = size.width / CGFloat(heights.count)
        let dot = min(column * 0.62, size.height * 0.26)
        let travel = size.height - dot
        let streaks = CGMutablePath(), balls = CGMutablePath()
        for index in heights.indices {
            let x = CGFloat(index) * column + column / 2
            let height = CGFloat(min(max(heights[index], 0), 1))
            let trail = CGFloat(min(max(index < trails.count ? trails[index] : heights[index], 0), 1))
            // Centers, up from the bottom or out from the middle.
            let places: [(ball: CGFloat, tail: CGFloat)] = origin == .middle
                ? [(size.height / 2 + height * travel / 2, size.height / 2 + trail * travel / 2),
                   (size.height / 2 - height * travel / 2, size.height / 2 - trail * travel / 2)]
                : [(dot / 2 + height * travel, dot / 2 + trail * travel)]
            for place in places {
                balls.addEllipse(in: CGRect(x: x - dot / 2, y: place.ball - dot / 2, width: dot, height: dot))
                // Only moving dots leave a streak, narrower than the dot.
                let length = abs(place.ball - place.tail)
                guard length > dot * 0.25 else { continue }
                let width = dot * 0.5
                streaks.addRoundedRect(in: CGRect(x: x - width / 2, y: min(place.ball, place.tail) - width / 2,
                                                  width: width, height: length + width),
                                       cornerWidth: width / 2, cornerHeight: width / 2)
            }
        }
        shape.parts = [Part(path: streaks, opacity: 0.35, lineWidth: 0), Part(path: balls, opacity: 1, lineWidth: 0)]
        return shape
    }

    // MARK: - Line

    /// The sound itself, like an oscilloscope: a glowing trace, with the
    /// last few traces fading behind it. Calm at both ends.
    /// - Parameters:
    ///   - frames: traces, oldest first, each -1 to 1.
    ///   - glow: 0 to 1, how brightly the newest trace glows.
    public static func scope(_ frames: [[Float]], origin: WaveOrigin, size: CGSize, glow: Float = 0) -> WaveShape {
        var shape = WaveShape()
        guard isDrawable(size), let newest = frames.last, newest.count > 1 else { return shape }
        let width = min(max(size.height * 0.06, 1.1), 2.2)
        let fromMiddle = origin == .middle
        // Room for the glow all round, so that it is never cut off.
        let pad = width * 1.75
        let low = pad, high = size.height - pad
        func trace(_ values: [Float]) -> CGMutablePath {
            let path = CGMutablePath()
            let last = CGFloat(values.count - 1)
            for (index, value) in values.enumerated() {
                let t = CGFloat(index) / last
                let calm = pow(sin(.pi * t), 0.7)
                let v = CGFloat(min(max(value, -1), 1)) * calm
                let y = fromMiddle ? (low + high) / 2 + v * (high - low) / 2 : low + abs(v) * (high - low)
                let point = CGPoint(x: pad + (size.width - 2 * pad) * t, y: y)
                if index == 0 { path.move(to: point) } else { path.addLine(to: point) }
            }
            return path
        }
        let count = frames.count
        for (index, frame) in frames.dropLast().enumerated() where frame.count > 1 {
            let age = Float(index + 1) / Float(count)
            shape.parts.append(Part(path: trace(frame), opacity: 0.4 * age * age, lineWidth: width * 0.8))
        }
        let path = trace(newest)
        if !fromMiddle {
            // A faint glow rising from the bottom edge.
            let area = path.mutableCopy()!
            area.addLine(to: CGPoint(x: size.width - pad, y: 0))
            area.addLine(to: CGPoint(x: pad, y: 0))
            area.closeSubpath()
            shape.parts.append(Part(path: area, opacity: 0.12, lineWidth: 0))
        }
        shape.parts.append(Part(path: path, opacity: 0.16 + 0.24 * min(max(glow, 0), 1), lineWidth: width * 3.5))
        shape.parts.append(Part(path: path, opacity: 1, lineWidth: width))
        return shape
    }
}

/// Turns raw sound into a steady trace for the scope.
public struct ScopeTrace {
    private var loudest: Float = 0.02
    private var traces: [[Float]] = []

    public init() {}

    /// - Parameters:
    ///   - samples: oldest first. The trace starts at an upward zero crossing
    ///     in the first third, so that repeating sounds hold still.
    ///   - points: how many points the trace has.
    ///   - keep: how many traces to return, the newest last.
    public mutating func add(_ samples: [Float], points: Int, keep: Int, elapsed: Double) -> [[Float]] {
        let length = samples.count * 2 / 3
        guard points > 1, length >= points else { return traces }
        // Averaged into buckets, which also smooths away the hiss.
        let bucket = max(1, length / points)
        var smooth = [Float](repeating: 0, count: samples.count / bucket)
        for index in smooth.indices {
            var sum: Float = 0
            for offset in 0..<bucket { sum += samples[index * bucket + offset] }
            smooth[index] = sum / Float(bucket)
        }
        var start = 0
        var steepest: Float = 0
        for index in 1..<max(2, smooth.count - points) where smooth[index - 1] < 0 && smooth[index] >= 0 {
            let slope = smooth[index] - smooth[index - 1]
            if slope > steepest { steepest = slope; start = index }
        }
        var window = Array(smooth[start..<min(start + points, smooth.count)])
        // Softened twice more, so noise gives texture rather than spikes.
        for _ in 0..<2 {
            let before = window
            for index in window.indices {
                window[index] = (before[max(index - 1, 0)] + 2 * before[index] + before[min(index + 1, before.count - 1)]) / 4
            }
        }
        // Scaled to what has been loud lately, so that quiet parts look quiet.
        let peak = window.map(abs).max() ?? 0
        loudest = max(peak, loudest * Float(exp(-elapsed * 0.8)), 0.02)
        traces.append(window.map { $0 / loudest * 0.95 })
        if traces.count > keep { traces.removeFirst(traces.count - keep) }
        return traces
    }

    /// Lets the trace settle into a flat line.
    public mutating func fade(points: Int, keep: Int, elapsed: Double) -> [[Float]] {
        let last = traces.last ?? [Float](repeating: 0, count: points)
        let factor = Float(exp(-elapsed * 10))
        traces.append(last.count == points ? last.map { $0 * factor } : [Float](repeating: 0, count: points))
        if traces.count > keep { traces.removeFirst(traces.count - keep) }
        return traces
    }
}
