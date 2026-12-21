import Accelerate
import Foundation

/// Turns mono audio into soundwave levels and beats. Samples are only held
/// long enough to analyze them. Not thread safe: use from one queue.
public final class AudioAnalyzer {
    /// The most bars a soundwave can have. Fewer share the bands out.
    public static let levelCount = 12

    public let tracker: BeatTracker
    /// Loudness per band, 0 to 1, low to high.
    public private(set) var levels = [Float](repeating: 0, count: levelCount)
    /// True once any sound at all has been heard.
    public private(set) var hasHeardSound = false
    /// How many decibels louder the last two seconds were than the last
    /// fifteen or so: above 0 when the music builds or drops.
    public var loudnessRise: Float { shortLoudness - longLoudness }
    private var shortLoudness: Float = 0
    private var longLoudness: Float = 0
    private var loudFrames: Float = 0

    private static let size = 1024
    private static let hop = 512
    /// Where in the window an attack sits when it is strongest, as a share of
    /// the window. Measured with BeatCheck, so that beats are not reported late.
    private static let attackPosition = 0.35

    public let sampleRate: Double
    private let transform: vDSP.FFT<DSPSplitComplex>
    private let window: [Float]
    private var pending: [Float] = []
    private var real = [Float](repeating: 0, count: size / 2)
    private var imaginary = [Float](repeating: 0, count: size / 2)
    private var windowed = [Float](repeating: 0, count: size)
    private var power = [Float](repeating: 0, count: size / 2)
    private let bands: [Range<Int>]
    private let onsetWeights: [Float]
    private let levelBands: [Range<Int>]
    private var previous: [Float]
    private var peak: Float = 1e-4
    private var levelPeaks = [Float](repeating: 1e-4, count: levelCount)
    private var quietFrames = 0
    private var expectedTime: Double?

    public init(sampleRate: Double) {
        self.sampleRate = sampleRate
        tracker = BeatTracker(frameRate: sampleRate / Double(Self.hop))
        transform = vDSP.FFT(log2n: 10, radix: .radix2, ofType: DSPSplitComplex.self)!
        window = vDSP.window(ofType: Float.self, usingSequence: .hanningDenormalized, count: Self.size, isHalfWindow: false)

        let resolution = sampleRate / Double(Self.size)
        func ranges(_ edges: [Double]) -> [Range<Int>] {
            zip(edges, edges.dropFirst()).map { low, high in
                let a = max(1, Int((low / resolution).rounded()))
                return a..<max(a + 1, min(Self.size / 2, Int((high / resolution).rounded())))
            }
        }
        let edges = (0...20).map { 40 * pow(14_000 / 40, Double($0) / 20) }
        bands = ranges(edges)
        // Tuned with BeatCheck. Basslines are often syncopated, while snares
        // and hats tend to sit squarely on the grid.
        onsetWeights = edges.dropLast().map { $0 < 160 ? 0.5 : ($0 < 2_500 ? 1 : 1.4) }
        // Roughly even steps in pitch, wide enough at the bottom that no two
        // bands land on the same bin.
        levelBands = ranges([40, 90, 150, 250, 400, 630, 1_000, 1_600, 2_500, 4_000, 6_300, 9_000, 13_000])
        previous = [Float](repeating: 0, count: 20)
    }

    /// Shares the bands out between `count` bars, each the average of the
    /// bands it covers, so that the wave keeps the same shape with any count.
    public static func bars(_ levels: [Float], count: Int) -> [Float] {
        guard count > 0, !levels.isEmpty else { return [] }
        let share = Double(levels.count) / Double(count)
        return (0..<count).map { bar in
            let start = Double(bar) * share, end = start + share
            var sum = 0.0
            var band = Int(start)
            while band < levels.count, Double(band) < end - 1e-9 {
                sum += Double(levels[band]) * (min(end, Double(band + 1)) - max(start, Double(band)))
                band += 1
            }
            return Float(sum / share)
        }
    }

    /// Starts listening for a new beat, for example when the song changes.
    public func reset() {
        pending.removeAll(keepingCapacity: true)
        tracker.reset()
        loudFrames = 0
    }

    /// - Parameter time: when the first sample was played, in seconds.
    public func process(_ samples: UnsafeBufferPointer<Float>, time: Double) {
        if let expectedTime, abs(expectedTime - time) > 0.1 { reset() }
        expectedTime = time + Double(samples.count) / sampleRate
        let start = time - Double(pending.count) / sampleRate
        pending.append(contentsOf: samples)

        var offset = 0
        while pending.count - offset >= Self.size {
            analyze(at: offset, time: start + (Double(offset) + Double(Self.size) * Self.attackPosition) / sampleRate)
            offset += Self.hop
        }
        pending.removeFirst(offset)
    }

    private func analyze(at offset: Int, time: Double) {
        pending.withUnsafeBufferPointer { source in
            vDSP.multiply(UnsafeBufferPointer(rebasing: source[offset..<offset + Self.size]), window, result: &windowed)
        }
        real.withUnsafeMutableBufferPointer { r in
            imaginary.withUnsafeMutableBufferPointer { i in
                var split = DSPSplitComplex(realp: r.baseAddress!, imagp: i.baseAddress!)
                windowed.withUnsafeBytes { bytes in
                    vDSP_ctoz(bytes.bindMemory(to: DSPComplex.self).baseAddress!, 2, &split, 1, vDSP_Length(Self.size / 2))
                }
                transform.forward(input: split, output: &split)
                vDSP.absolute(split, result: &power)
            }
        }

        let loudest = vDSP.maximum(power)
        if loudest < 1e-3 {
            quietFrames += 1
            levels = levels.map { $0 * 0.8 }
            for i in previous.indices { previous[i] = 0 }
            // Roughly a second of silence: the old beat no longer applies.
            if quietFrames == Int(sampleRate / Double(Self.hop)) { tracker.reset() }
            if quietFrames < Int(sampleRate / Double(Self.hop)) { tracker.append(onset: 0, time: time) }
            return
        }
        quietFrames = 0
        hasHeardSound = true
        // Follow the app's volume so quiet listening works as well as loud.
        peak = max(loudest, peak * 0.9995)
        let decibels = 20 * log10(max(vDSP.mean(power), 1e-6))
        let frameRate = Float(sampleRate) / Float(Self.hop)
        // Plain averages until there is enough to go on, so that the start
        // of a song does not count as getting louder.
        loudFrames += 1
        shortLoudness += (decibels - shortLoudness) / min(loudFrames, frameRate * 2)
        longLoudness += (decibels - longLoudness) / min(loudFrames, frameRate * 15)

        var onset: Float = 0
        for (index, range) in bands.enumerated() {
            let value = log1p(80 * vDSP.mean(power[range]) / peak)
            onset += max(0, value - previous[index]) * onsetWeights[index]
            previous[index] = value
        }
        tracker.append(onset: onset, time: time)

        for (index, range) in levelBands.enumerated() {
            let value = vDSP.mean(power[range])
            levelPeaks[index] = max(value, levelPeaks[index] * 0.998, peak * 0.002)
            levels[index] = pow(value / levelPeaks[index], 0.7)
        }
    }
}
