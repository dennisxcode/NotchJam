import Testing
@testable import NotchJamCore

/// Feeds a steady pulse straight into the tracker.
private func play(_ bpm: Double, seconds: Double, from start: Double, into tracker: BeatTracker) -> Double {
    let rate = 93.75, period = 60 / bpm
    let frames = Int(seconds * rate)
    for frame in 0..<frames {
        let time = start + Double(frame) / rate
        let phase = (time / period).truncatingRemainder(dividingBy: 1) * period
        tracker.append(onset: phase < 1 / rate ? 4 : 0.1, time: time)
    }
    return start + Double(frames) / rate
}

@Test func aShortBreakDoesNotUpsetALongHeldTempo() {
    let tracker = BeatTracker(frameRate: 93.75)
    var time = play(77, seconds: 60, from: 0, into: tracker)
    time = play(115.5, seconds: 8, from: time, into: tracker)
    #expect(abs((tracker.clock?.bpm ?? 0) - 77) < 2)
    // A tempo that really changed is still followed.
    _ = play(115.5, seconds: 20, from: time, into: tracker)
    #expect(abs((tracker.clock?.bpm ?? 0) - 115.5) < 3)
}
