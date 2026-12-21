import Foundation

/// The last moments of sound, each sample with the time it is heard, so that
/// the wave can be drawn as it plays. Preallocated: safe to fill from the
/// audio thread.
public struct SampleRing {
    private var samples: [Float]
    private var next = 0
    private var filled = 0
    /// When the newest sample is heard, in seconds of host time.
    public private(set) var endTime = 0.0
    public private(set) var sampleRate = 48_000.0

    public init(capacity: Int) {
        samples = [Float](repeating: 0, count: max(capacity, 1))
    }

    public var capacity: Int { samples.count }

    /// - Parameter time: when the first of them is heard.
    public mutating func append(_ input: UnsafeBufferPointer<Float>, time: Double, sampleRate: Double) {
        if sampleRate != self.sampleRate { self.sampleRate = sampleRate; filled = 0 }
        for value in input {
            samples[next] = value
            next = (next + 1) % samples.count
        }
        filled = min(filled + input.count, samples.count)
        endTime = time + Double(input.count) / sampleRate
    }

    public mutating func clear() {
        filled = 0
        endTime = 0
    }

    /// The `count` samples heard up to `time`, oldest first. Times later than
    /// the newest sample give the newest; earlier than the oldest, the oldest.
    /// - Returns: false while there is not yet enough sound.
    public func copy(endingAt time: Double, count: Int, into output: inout [Float]) -> Bool {
        guard count > 0, filled >= count else { return false }
        let behind = min(max(Int(((endTime - time) * sampleRate).rounded()), 0), filled - count)
        if output.count != count { output = [Float](repeating: 0, count: count) }
        var index = ((next - behind - count) % samples.count + samples.count) % samples.count
        for position in 0..<count {
            output[position] = samples[index]
            index += 1
            if index == samples.count { index = 0 }
        }
        return true
    }
}
