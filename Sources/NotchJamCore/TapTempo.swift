/// Turns taps along to the music into a beat.
public struct TapTempo {
    private var taps: [Double] = []
    /// Taps needed before the tempo is trusted.
    public static let needed = 4

    public init() {}

    /// Taps in the current round.
    public var count: Int { taps.count }

    /// - Returns: a clock with a beat on every tap, once the taps are steady.
    public mutating func tap(at time: Double) -> BeatClock? {
        // A pause starts a new round of taps.
        if let last = taps.last, time - last > 2 || time <= last { taps.removeAll() }
        taps.append(time)
        if taps.count > 12 { taps.removeFirst() }
        guard taps.count >= Self.needed else { return nil }

        let gaps = zip(taps.dropFirst(), taps).map { $0 - $1 }
        let typical = gaps.sorted()[gaps.count / 2]
        // One missed or doubled tap would throw the tempo off.
        guard (60.0 / 240...60.0 / 40).contains(typical), gaps.allSatisfy({ abs($0 / typical - 1) < 0.25 }) else { return nil }

        // The straight line through the taps gives both tempo and phase.
        let count = Double(taps.count)
        let meanIndex = (count - 1) / 2
        let meanTime = taps.reduce(0, +) / count
        var covariance = 0.0, variance = 0.0
        for (index, time) in taps.enumerated() {
            covariance += (Double(index) - meanIndex) * (time - meanTime)
            variance += (Double(index) - meanIndex) * (Double(index) - meanIndex)
        }
        let period = covariance / variance
        return BeatClock(referenceTime: meanTime + (count - 1 - meanIndex) * period, referenceBeat: 0, period: period)
    }
}
