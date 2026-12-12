import Foundation
import Testing
@testable import NotchJamCore

/// Synthetic songs with a known tempo and known beat times.
struct Song {
    static let rate = 48_000.0
    var bpm: Double
    var start = 0.137
    var seconds = 14.0
    var syncopated = false
    var volume: Float = 0.3

    func render() -> [Float] {
        var out = [Float](repeating: 0, count: Int(seconds * Self.rate))
        var generator = SystemRandomNumberGenerator()
        func add(_ time: Double, _ length: Double, _ voice: (Double) -> Double) {
            let first = Int(time * Self.rate)
            for i in 0..<Int(length * Self.rate) where first + i < out.count && first + i >= 0 {
                out[first + i] += Float(voice(Double(i) / Self.rate)) * volume
            }
        }
        func noise() -> Double { Double.random(in: -1...1, using: &generator) }
        let beat = 60 / bpm
        var n = 0
        while start + Double(n) * beat < seconds {
            let t = start + Double(n) * beat
            if !syncopated || n % 4 != 2 { add(t, 0.18) { sin(2 * .pi * (52 * $0 + 4 * (1 - exp(-$0 * 35)))) * exp(-$0 * 18) } }
            if n % 2 == 1 { add(t, 0.15) { _ in noise() * 0.5 }; add(t, 0.15) { sin(2 * .pi * 190 * $0) * exp(-$0 * 25) } }
            for half in [0.0, 0.5] { add(t + half * beat, 0.04) { noise() * 0.25 * exp(-$0 * 90) } }
            if syncopated, n % 2 == 1 { add(t + 0.75 * beat, 0.12) { sin(2 * .pi * 70 * $0) * exp(-$0 * 20) * 0.7 } }
            // A chord per bar, so there is tonal content underneath.
            if n % 4 == 0 { add(t, beat * 4) { x in [220, 277, 330].reduce(0.0) { $0 + sin(2 * .pi * $1 * x) } * 0.12 } }
            n += 1
        }
        return out
    }
}

func run(_ samples: [Float], analyzer: AudioAnalyzer, from: Double = 100, each: (Double) -> Void = { _ in }) {
    samples.withUnsafeBufferPointer { all in
        var i = 0
        while i + 512 <= all.count {
            analyzer.process(UnsafeBufferPointer(rebasing: all[i..<i + 512]), time: from + Double(i) / Song.rate)
            i += 512
            each(Double(i) / Song.rate)
        }
    }
}

@Test(arguments: [72.0, 85, 92.5, 100, 110, 120, 128, 135.48, 140, 150, 160, 174], [false, true])
func findsTempoAndBeat(bpm: Double, syncopated: Bool) throws {
    let song = Song(bpm: bpm, syncopated: syncopated)
    let analyzer = AudioAnalyzer(sampleRate: Song.rate)
    var lockedAt: Double?
    run(song.render(), analyzer: analyzer) { if lockedAt == nil, analyzer.tracker.isLocked { lockedAt = $0 } }
    let clock = try #require(analyzer.tracker.clock)
    let time = 100 + song.start + (60 / bpm) * 20
    // Very slow or fast songs may be felt at double or half speed, which
    // still lands on beats. In between, the tempo has to be exact.
    let ratio = clock.bpm / bpm
    let octave = bpm >= 150 && ratio < 0.6 ? 0.5 : (bpm < 75 && ratio > 1.8 ? 2 : 1.0)
    // The finer of the two grids is the one both agree on.
    let error = BeatClock.wrap(clock.beat(at: time) / min(octave, 1)) * min(clock.period, 60 / bpm) * 1000
    print(String(format: "RESULT %.1f sync=%d -> %.2f bpm, beat error %+.0f ms, locked %.1fs, conf %.2f",
                 bpm, syncopated ? 1 : 0, clock.bpm, error, lockedAt ?? -1, analyzer.tracker.confidence))
    #expect(abs(ratio / octave - 1) < 0.01)
    #expect(abs(error) < 35)
    #expect((lockedAt ?? 99) < 5.5)
}

@Test func followsATempoChange() throws {
    let analyzer = AudioAnalyzer(sampleRate: Song.rate)
    run(Song(bpm: 100, seconds: 12).render() + Song(bpm: 128, seconds: 16).render(), analyzer: analyzer)
    #expect(abs(try #require(analyzer.tracker.clock).bpm - 128) < 1.5)
}

@Test func worksAtLowVolume() throws {
    let analyzer = AudioAnalyzer(sampleRate: Song.rate)
    run(Song(bpm: 120, volume: 0.01).render(), analyzer: analyzer)
    #expect(abs(try #require(analyzer.tracker.clock).bpm - 120) < 1.2)
}

@Test func silenceAndNoiseDoNotLock() {
    let quiet = AudioAnalyzer(sampleRate: Song.rate)
    run([Float](repeating: 0, count: 480_000), analyzer: quiet)
    #expect(!quiet.tracker.isLocked && !quiet.hasHeardSound)
    // About 1 in 200 stretches of noise looks like a faint beat, so use the
    // same noise every time.
    var random = SeededRandom(state: 1)
    for _ in 0..<12 {
        let noisy = AudioAnalyzer(sampleRate: Song.rate)
        var locked = false, highest = 0.0
        run((0..<480_000).map { _ in Float.random(in: -0.2...0.2, using: &random) }, analyzer: noisy) { _ in
            locked = locked || noisy.tracker.isLocked
            highest = max(highest, noisy.tracker.regularity)
        }
        print(String(format: "RESULT noise: highest regularity %.2f", highest))
        #expect(!locked)
    }
}

@Test func halfTimeKeepsItsParity() {
    // Nudging the clock must never skip a beat, or half speed would flip.
    let analyzer = AudioAnalyzer(sampleRate: Song.rate)
    var last: Double?
    run(Song(bpm: 120, seconds: 20).render(), analyzer: analyzer) { t in
        guard let beat = analyzer.tracker.clock?.beat(at: 100 + t) else { return }
        if let last { #expect(abs(beat - last) < 0.5) }
        last = beat
    }
}

@Test func followsOneSourceUntilItStops() {
    var follower = SourceFollower<String>()
    follower.update("spotify", isPlaying: true)
    follower.update("chrome", isPlaying: true)
    #expect(follower.current == "spotify")
    follower.update("spotify", isPlaying: false)
    #expect(follower.current == "chrome" && follower.isPlaying)
    follower.update("spotify", isPlaying: true)
    #expect(follower.current == "chrome")
    follower.update("chrome", isPlaying: false)
    #expect(follower.current == "spotify" && follower.isPlaying)
    follower.update("spotify", isPlaying: false)
    #expect(follower.current == "spotify" && !follower.isPlaying)
}

/// The same numbers on every run (SplitMix64).
private struct SeededRandom: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}
