import Testing
@testable import NotchJamCore

/// Runs the watchdog once a second and returns when it asked for a restart.
private func restarts(_ watchdog: inout CaptureWatchdog, from start: Int, to end: Int, running: Bool = true, audio: (Int) -> Bool?) -> [Int] {
    var times: [Int] = []
    for second in start..<end {
        if let isSilent = audio(second) { watchdog.received(at: Double(second), isSilent: isSilent) }
        if watchdog.check(at: Double(second), playerIsRunning: running) != nil {
            times.append(second)
            watchdog.opened(at: Double(second))
        }
    }
    return times
}

@Test func healthyCaptureIsLeftAlone() {
    var watchdog = CaptureWatchdog()
    watchdog.opened(at: 100)
    #expect(restarts(&watchdog, from: 100, to: 200) { _ in false }.isEmpty)
}

@Test func missingAudioRestartsLessAndLessOften() {
    var watchdog = CaptureWatchdog()
    watchdog.opened(at: 100)
    #expect(restarts(&watchdog, from: 100, to: 135) { _ in nil } == [102, 106, 114, 130])
}

@Test func silenceAfterSoundRestartsUntilSoundReturns() {
    var watchdog = CaptureWatchdog()
    watchdog.opened(at: 100)
    _ = restarts(&watchdog, from: 100, to: 110) { _ in false }
    #expect(restarts(&watchdog, from: 110, to: 120) { $0 > 112 ? false : true } == [112])
    // Back to full alertness once it works again.
    #expect(restarts(&watchdog, from: 120, to: 124) { _ in true } == [122])
}

@Test func silenceWithoutPermissionIsLeftAlone() {
    var watchdog = CaptureWatchdog()
    watchdog.opened(at: 100)
    #expect(restarts(&watchdog, from: 100, to: 200) { _ in true }.isEmpty)
}

@Test func pausedPlayerGetsTimeAfterResuming() {
    var watchdog = CaptureWatchdog()
    watchdog.opened(at: 100)
    _ = restarts(&watchdog, from: 100, to: 105) { _ in false }
    #expect(restarts(&watchdog, from: 105, to: 150, running: false) { _ in nil }.isEmpty)
    #expect(restarts(&watchdog, from: 150, to: 153) { _ in nil } == [152])
}
