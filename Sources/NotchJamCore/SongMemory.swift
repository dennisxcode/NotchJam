import CryptoKit
import Foundation

/// How the user corrected the beat of one song.
public struct SongCorrection: Codable, Equatable, Sendable {
    /// The tempo to nod at. Kept instead of half or double, since the same
    /// song may be detected at either the next time.
    public var tempo: Double?
    public var flipsBeat: Bool
    public init(tempo: Double?, flipsBeat: Bool) { self.tempo = tempo; self.flipsBeat = flipsBeat }

    /// Which speed brings a detected tempo closest to the corrected one.
    public func speed(for detected: Double, among speeds: [Double]) -> Double {
        guard let tempo, detected > 0 else { return 1 }
        return speeds.min { abs(log2(detected * $0 / tempo)) < abs(log2(detected * $1 / tempo)) } ?? 1
    }
}

/// Remembers the most recent corrections. Songs are stored as fingerprints,
/// so that this does not become a readable listening history.
public struct SongMemory: Codable, Equatable, Sendable {
    private var corrections: [String: SongCorrection] = [:]
    private var order: [String] = []
    public static let limit = 500

    public init() {}

    public subscript(song: String) -> SongCorrection? {
        get { corrections[Self.fingerprint(song)] }
        set {
            let key = Self.fingerprint(song)
            order.removeAll { $0 == key }
            corrections[key] = newValue
            if newValue != nil { order.append(key) }
            while order.count > Self.limit { corrections[order.removeFirst()] = nil }
        }
    }

    private static func fingerprint(_ song: String) -> String {
        Data(SHA256.hash(data: Data(song.utf8)).prefix(12)).base64EncodedString()
    }
}
