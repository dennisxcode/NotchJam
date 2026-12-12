/// Notices when a capture has gone quiet although the player is making sound,
/// as happens when headphones reconnect. Times are in seconds.
public struct CaptureWatchdog {
    public enum Problem: String { case noAudio = "no audio arrives", onlySilence = "only silence arrives" }

    private var openedAt = 0.0
    private var lastAudio = 0.0
    private var lastSound = 0.0
    private var playingSince: Double?
    private var attempts = 0
    /// Silence also means a missing permission, which restarting can't fix.
    private var hasEverHeardSound = false

    public init() {}

    public mutating func opened(at time: Double) { openedAt = time }

    public mutating func received(at time: Double, isSilent: Bool) {
        lastAudio = time
        guard !isSilent else { return }
        lastSound = time
        hasEverHeardSound = true
        attempts = 0
    }

    /// Call regularly. Says when to start the capture again, waiting longer
    /// after every attempt that did not help.
    public mutating func check(at time: Double, playerIsRunning: Bool) -> Problem? {
        guard playerIsRunning else { playingSince = nil; return nil }
        if playingSince == nil { playingSince = time }
        let start = max(openedAt, playingSince ?? time)
        let patience = Double(1 << min(attempts, 5))
        var problem: Problem?
        if time - max(start, lastAudio) >= 2 * patience {
            problem = .noAudio
        } else if hasEverHeardSound, time - max(start, lastSound) >= 3 * patience {
            problem = .onlySilence
        }
        if problem != nil { attempts += 1 }
        return problem
    }
}
