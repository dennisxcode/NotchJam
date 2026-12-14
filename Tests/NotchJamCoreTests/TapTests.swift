import Foundation
import Testing
@testable import NotchJamCore

@Test func tapsGiveTempoAndBeat() throws {
    var taps = TapTempo()
    // 120 BPM with a little human wobble.
    let times = [10.0, 10.51, 10.99, 11.5, 12.01]
    let clocks = times.map { taps.tap(at: $0) }
    #expect(clocks.prefix(3).allSatisfy { $0 == nil })
    let clock = try #require(clocks.last ?? nil)
    #expect(abs(clock.bpm - 120) < 2)
    #expect(abs(BeatClock.wrap(clock.beat(at: 12.5))) < 0.05)
}

@Test func unevenTapsAndPausesStartOver() {
    var taps = TapTempo()
    // A missed tap leaves a double gap.
    #expect([0, 0.5, 1.5, 2.0].map { taps.tap(at: $0) }.allSatisfy { $0 == nil })
    var paused = TapTempo()
    _ = [0, 0.5, 1.0].map { paused.tap(at: $0) }
    // The fourth tap comes after a long pause, so only one tap counts.
    #expect(paused.tap(at: 5) == nil)
}

@Test func tappedBeatHoldsAgainstTheAudio() throws {
    let analyzer = AudioAnalyzer(sampleRate: Song.rate)
    let song = Song(bpm: 120, seconds: 20)
    let samples = song.render()
    // Let it lock first, then tap on the offbeat.
    run(Array(samples.prefix(Int(8 * Song.rate))), analyzer: analyzer)
    #expect(analyzer.tracker.isLocked)
    let offbeat = 100 + song.start + 0.25
    analyzer.tracker.adopt(BeatClock(referenceTime: offbeat, referenceBeat: 0, period: 0.5))
    run(Array(samples.dropFirst(Int(8 * Song.rate) / 512 * 512)), analyzer: analyzer, from: 100 + Double(Int(8 * Song.rate) / 512 * 512) / Song.rate)
    let clock = try #require(analyzer.tracker.clock)
    #expect(abs(clock.bpm - 120) < 1)
    // Still on the offbeat, where the user put it.
    #expect(abs(BeatClock.wrap(clock.beat(at: offbeat + 30 * 0.5))) < 0.06)
}

@Test func loudnessRisesWithTheMusic() {
    let analyzer = AudioAnalyzer(sampleRate: Song.rate)
    run(Song(bpm: 120, seconds: 10, volume: 0.05).render(), analyzer: analyzer)
    let calm = analyzer.loudnessRise
    run(Song(bpm: 120, seconds: 3, volume: 0.2).render(), analyzer: analyzer, from: 110)
    #expect(abs(calm) < 1.5)
    #expect(analyzer.loudnessRise > 6)
}
