import AppKit
import ImageIO

/// The frames of the cat clip, and where in it each head bob lands.
final class CatClip {
    static let shared = CatClip()

    static let aspectRatio = 400.0 / 306.0
    /// Frame at the bottom of each of the clip's 22 bobs, which is where the
    /// beat goes. The clip has 325 frames.
    private static let beats: [Double] = [
        0, 14.1, 28.7, 44.3, 59.1, 74.2, 89, 103.7, 118.8, 133, 147.9, 162.4,
        177.1, 192, 206.3, 221.5, 235.9, 250.8, 266, 280.7, 296.1, 310.8, 325,
    ]

    private var frames: [CGImage] = []
    private var isLoading = false
    private var isWanted = false

    /// Decodes the frames in the background, so that nothing stutters. Main
    /// thread only, like everything here. The clip plays forward and then
    /// back, so only half of it is stored.
    func load() {
        isWanted = true
        guard frames.isEmpty, !isLoading, let folder = Bundle.main.resourceURL?.appendingPathComponent("Cat") else { return }
        isLoading = true
        DispatchQueue.global(qos: .userInitiated).async {
            let options = [kCGImageSourceShouldCacheImmediately: true] as CFDictionary
            let loaded = (0..<163).compactMap { index in
                let url = folder.appendingPathComponent(String(format: "cat_%03d.webp", index))
                return CGImageSourceCreateWithURL(url as CFURL, nil).flatMap { CGImageSourceCreateImageAtIndex($0, 0, options) }
            }
            DispatchQueue.main.async {
                self.isLoading = false
                if self.isWanted, loaded.count == 163 { self.frames = loaded }
            }
        }
    }

    func frame(atBeat beat: Double) -> CGImage? {
        guard !frames.isEmpty else { return nil }
        let count = Double(Self.beats.count - 1)
        let position = beat - (beat / count).rounded(.down) * count
        let index = min(Int(position), Self.beats.count - 2)
        let fraction = position - Double(index)
        let frame = Int((Self.beats[index] + (Self.beats[index + 1] - Self.beats[index]) * fraction).rounded()) % 325
        return frames[frame <= 162 ? frame : 325 - frame]
    }

    /// Frees the frames while the cat is away.
    func unload() {
        isWanted = false
        frames = []
    }
}
