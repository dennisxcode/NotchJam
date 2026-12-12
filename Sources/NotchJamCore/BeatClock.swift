import Foundation

/// A continuous count of beats over time. Whole numbers are beats.
public struct BeatClock: Equatable, Sendable {
    public var referenceTime: Double
    public var referenceBeat: Double
    /// Seconds per beat.
    public var period: Double

    public init(referenceTime: Double, referenceBeat: Double, period: Double) {
        self.referenceTime = referenceTime
        self.referenceBeat = referenceBeat
        self.period = period
    }

    public var bpm: Double { 60 / period }

    public func beat(at time: Double) -> Double {
        referenceBeat + (time - referenceTime) / period
    }

    /// Signed distance to the nearest whole number, from -0.5 to 0.5.
    public static func wrap(_ value: Double) -> Double { value - value.rounded() }
}
