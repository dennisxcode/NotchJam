import Foundation

/// Finds tempo and beat phase in a stream of onset strengths, and keeps a
/// clock that predicts where the next beats fall.
public final class BeatTracker {
    public private(set) var clock: BeatClock?
    /// True once the current song's own beat has been found.
    public private(set) var isLocked = false
    /// How much stronger onsets are on the beat than on average.
    public private(set) var confidence = 0.0

    /// How regularly onsets repeat at the detected tempo, up to 1.
    public private(set) var regularity = 0.0

    private let frameRate: Double
    private let capacity: Int
    private var envelope: [Float] = []
    private var lastTime = 0.0
    private var framesSinceEstimate = 0
    private var pendingPeriod: Double?
    private var pendingCount = 0
    /// Estimates that confirmed the current tempo.
    private var agreements = 0
    /// Set when the user tapped out the beat. Their tempo then holds for the
    /// rest of the song, and where they put the beats stays that far from
    /// where the audio says they are.
    private var isTapped = false
    private var tappedShift: Double?

    private static let minimumHistory = 2.5
    /// A clear beat is believed quickly. A faint one, as in soft songs, has
    /// to stay the same for a few seconds. Noise never reaches either.
    private static let clear = (confidence: 1.7, regularity: 0.2)
    private static let faint = (confidence: 1.4, regularity: 0.1)
    /// How much each multiple of a beat counts towards a tempo. Halves and
    /// quarters rule out dotted rhythms, which repeat at 3/4 of a beat and
    /// would otherwise look like a tempo a third faster.
    private static let metre: [(multiple: Double, weight: Double)] = [
        (0.25, 0.6), (0.5, 0.6), (1, 1), (2, 0.9), (3, 0.2), (4, 0.9),
    ]
    private static let bpmRange = 62.0...195.0

    public init(frameRate: Double) {
        self.frameRate = frameRate
        capacity = Int(frameRate * 9)
    }

    /// Forgets the audio heard so far. The clock keeps running at its last
    /// tempo until a new beat is found.
    public func reset() {
        envelope.removeAll(keepingCapacity: true)
        framesSinceEstimate = 0
        pendingPeriod = nil
        pendingCount = 0
        agreements = 0
        isLocked = false
        confidence = 0
        isTapped = false
        tappedShift = nil
    }

    /// Follows a beat the user tapped out, until the next reset.
    public func adopt(_ clock: BeatClock) {
        self.clock = clock
        isLocked = true
        isTapped = true
        tappedShift = nil
        pendingCount = 0
        pendingPeriod = nil
    }

    public func append(onset: Float, time: Double) {
        envelope.append(onset)
        if envelope.count > capacity + 128 { envelope.removeFirst(envelope.count - capacity) }
        lastTime = time
        framesSinceEstimate += 1
        guard Double(framesSinceEstimate) >= frameRate * 0.4,
              Double(envelope.count) >= frameRate * Self.minimumHistory else { return }
        framesSinceEstimate = 0
        update()
    }

    // MARK: - Estimation

    private struct Estimate {
        var period: Double
        /// Seconds between the latest beat and the newest frame.
        var phase: Double
        var confidence: Double
        /// How regularly the onsets repeat at this tempo, up to 1.
        var regularity: Double
    }

    private func update() {
        guard let estimate = estimate() else { confidence = 0; return }
        confidence = estimate.confidence
        regularity = estimate.regularity
        guard estimate.confidence >= Self.faint.confidence, estimate.regularity >= Self.faint.regularity else { pendingCount = 0; return }

        if isLocked, let clock, abs(estimate.period / clock.period - 1) < 0.05 {
            pendingCount = 0
            agreements += 1
            var estimate = estimate
            if isTapped {
                // Keep the user's beats, but let the audio keep them in step.
                let observed = estimate.phase / estimate.period
                let shift = tappedShift ?? BeatClock.wrap(clock.beat(at: lastTime) - observed)
                tappedShift = shift
                estimate.phase = (observed + shift - (observed + shift).rounded(.down)) * estimate.period
            }
            steer(to: estimate, gain: 0.5)
            return
        }
        guard !isTapped else { return }
        if let pending = pendingPeriod, abs(estimate.period / pending - 1) < 0.04 {
            pendingCount += 1
        } else {
            pendingCount = 1
        }
        pendingPeriod = estimate.period
        // A new song locks quickly. Leaving a tempo that was working takes longer.
        if pendingCount >= estimatesNeeded(for: estimate) {
            steer(to: estimate, gain: 1)
            isLocked = true
            pendingCount = 0
            agreements = 0
        }
    }

    private func estimatesNeeded(for estimate: Estimate) -> Int {
        let isClear = estimate.confidence >= Self.clear.confidence && estimate.regularity >= Self.clear.regularity
        guard isLocked, let clock else { return isClear ? 2 : 8 }
        // Half and double tempo both fit most songs, and going back and forth
        // looks worse than staying with either.
        let octaves = abs(log2(estimate.period / clock.period))
        // The longer a tempo has held, the less a break or fill may upset it.
        return abs(octaves - 1) < 0.07 ? 30 : (isClear ? 6 : 10) + min(agreements / 2, 20)
    }

    private func steer(to estimate: Estimate, gain: Double) {
        let observed = estimate.phase / estimate.period
        guard let clock else {
            self.clock = BeatClock(referenceTime: lastTime, referenceBeat: observed, period: estimate.period)
            return
        }
        let current = clock.beat(at: lastTime)
        let error = BeatClock.wrap(observed - current)
        self.clock = BeatClock(referenceTime: lastTime,
                               referenceBeat: current + error * gain,
                               period: clock.period + (estimate.period - clock.period) * gain)
    }

    private func estimate() -> Estimate? {
        let signal = flattened()
        let count = signal.count
        let average = signal.reduce(0, +) / Float(count)
        guard average > 1e-6 else { return nil }

        // Autocorrelation, up to four beats of the slowest tempo.
        // Longer gaps than 70% of the history overlap too little to mean much.
        let longest = min(count * 7 / 10, Int(frameRate * 60 / Self.bpmRange.lowerBound * 4) + 2)
        var correlation = [Double](repeating: 0, count: longest + 1)
        signal.withUnsafeBufferPointer { s in
            for lag in 0...longest {
                var sum: Float = 0
                for i in lag..<count { sum += (s[i] - average) * (s[i - lag] - average) }
                correlation[lag] = Double(sum) / Double(count - lag)
            }
        }
        guard correlation[0] > 0 else { return nil }
        func correlated(_ lag: Double) -> Double? {
            let i = Int(lag)
            guard i + 1 <= longest else { return nil }
            let f = lag - Double(i)
            return (correlation[i] * (1 - f) + correlation[i + 1] * f) / correlation[0]
        }

        var best = (score: -Double.infinity, period: 0.0, regularity: 0.0)
        var bpm = Self.bpmRange.lowerBound
        while bpm <= Self.bpmRange.upperBound {
            let period = 60 / bpm
            var sum = 0.0, weight = 0.0
            for (multiple, w) in Self.metre {
                guard let value = correlated(period * multiple * frameRate) else { continue }
                sum += value * w; weight += w
            }
            let octaves = log2(bpm / 120)
            var score = sum / max(weight, 1) * exp(-0.5 * pow(octaves / 1.0, 2))
            if isLocked, let clock, abs(period / clock.period - 1) < 0.04 { score *= 1.2 }
            if score > best.score { best = (score, period, sum / max(weight, 1)) }
            bpm *= 1.005
        }
        guard best.score > 0 else { return nil }
        return align(signal, average: average, around: best.period, regularity: best.regularity)
    }

    /// Slides a comb of beats over the recent past to find the exact period
    /// and where the beats sit.
    private func align(_ signal: [Float], average: Float, around period: Double, regularity: Double) -> Estimate? {
        var best = (score: -Double.infinity, period: period, phase: 0.0)
        let last = Double(signal.count - 1)
        var comb: [Double] = []
        var strength = 0.0
        for step in -10...10 {
            let frames = period * frameRate * (1 + Double(step) * 0.0025)
            let slots = Int(frames * 2)
            comb.removeAll(keepingCapacity: true)
            for slot in 0..<slots {
                var sum = 0.0, weight = 0.0, w = 1.0
                var position = last - Double(slot) / 2
                while position >= 1 {
                    let i = Int(position), f = Float(position - Double(i))
                    sum += Double(signal[i] * (1 - f) + signal[min(i + 1, signal.count - 1)] * f) * w
                    weight += w
                    w *= 0.94
                    position -= frames
                }
                comb.append(sum / weight)
            }
            for slot in 0..<slots {
                // Real beats usually have something halfway between them too,
                // which a stray bass note just before the beat does not.
                let score = comb[slot] + 0.4 * comb[(slot + slots / 2) % slots]
                if score > best.score {
                    best = (score, frames / frameRate, Double(slot) / 2 / frameRate)
                    strength = comb[slot]
                }
            }
        }
        return Estimate(period: best.period, phase: best.phase, confidence: strength / Double(average),
                        regularity: regularity)
    }

    /// Removes slow loudness changes and tames outliers, then blurs slightly
    /// so that small timing differences still line up.
    private func flattened() -> [Float] {
        let count = envelope.count
        let radius = Int(frameRate * 0.5)
        var prefix = [Float](repeating: 0, count: count + 1)
        for i in 0..<count { prefix[i + 1] = prefix[i] + envelope[i] }
        var raw = [Float](repeating: 0, count: count)
        for i in 0..<count {
            let a = max(0, i - radius), b = min(count, i + radius + 1)
            let mean = (prefix[b] - prefix[a]) / Float(b - a)
            raw[i] = mean > 0 ? min(max(0, envelope[i] - mean) / mean, 3) : 0
        }
        var smooth = raw
        for i in 0..<count {
            let l1 = raw[max(0, i - 1)], r1 = raw[min(count - 1, i + 1)]
            let l2 = raw[max(0, i - 2)], r2 = raw[min(count - 1, i + 2)]
            smooth[i] = (raw[i] * 3 + (l1 + r1) * 2 + l2 + r2) / 9
        }
        return smooth
    }
}
