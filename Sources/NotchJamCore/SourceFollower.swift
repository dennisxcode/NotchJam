/// Decides which player the notch follows: the one it is already on, until
/// that one stops.
public struct SourceFollower<Source: Hashable> {
    public private(set) var current: Source?
    /// Playing sources, oldest first.
    private var playing: [Source] = []

    public init() {}

    public var isPlaying: Bool { current.map(playing.contains) ?? false }

    public mutating func update(_ source: Source, isPlaying: Bool) {
        if isPlaying {
            if !playing.contains(source) { playing.append(source) }
        } else {
            playing.removeAll { $0 == source }
        }
        // With nothing else on, stay with the one that just stopped.
        if !self.isPlaying, let next = playing.last { current = next }
    }
}
