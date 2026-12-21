import AVFoundation
import AppKit
import ImageIO
import UniformTypeIdentifiers

/// The dancers that come with the app.
enum BuiltInClip: String, CaseIterable, Identifiable {
    /// No clip: the soundwave itself takes the dancer's place.
    case cat, raccoon, blob, frog, speaker, wave
    var id: String { rawValue }
    var label: String {
        switch self {
        case .cat: "Jamming cat"
        case .raccoon: "Spinning raccoon"
        case .blob: "Bouncy blob"
        case .frog: "Hopping frog"
        case .speaker: "Thumping speaker"
        case .wave: "Soundwave"
        }
    }
    var folder: String { rawValue.capitalized }
    var aspectRatio: Double { self == .cat ? 400.0 / 306.0 : (self == .wave ? 1.6 : 1) }
    /// Frames on disk. The cat has only half, as it plays forward and back.
    var frameCount: Int { self == .cat ? 163 : (self == .raccoon ? 130 : (self == .wave ? 0 : 48)) }
    /// For clips that move evenly: the beats in one loop, and the frame that
    /// the first of them falls on. The cat has its own table.
    var beats: Double { self == .raccoon ? 13 : 2 }
    var firstBeat: Double { 0 }
}

/// The animation that dances: one of the app's own, or a clip the user picked. Main
/// thread only, apart from the decoding.
final class Clip: ObservableObject {
    static let shared = Clip()

    /// The dancer chosen for every app. Nil for the user's own clip.
    @Published private(set) var choice: BuiltInClip? = .cat
    /// Dancers chosen for single apps, by bundle identifier: a built-in
    /// dancer's name, or "own".
    @Published private(set) var appChoices: [String: String]
    /// The app being followed, whose dancer is shown.
    var app: String? { didSet { if app != oldValue { show() } } }
    /// The dancer shown now. Nil for the user's own clip.
    @Published private(set) var builtIn: BuiltInClip? = .cat
    /// Name of the user's own clip, if there is one.
    @Published private(set) var name: String?
    @Published private(set) var aspectRatio = BuiltInClip.cat.aspectRatio
    @Published private(set) var isImporting = false
    @Published private(set) var problem: String?
    /// How many beats the user's clip lasts before it repeats.
    @Published var beatsPerLoop: Int { didSet { store.set(beatsPerLoop, forKey: "clipBeats") } }
    /// Changes whenever the frames are replaced by different ones.
    private(set) var generation = 0

    /// The cat leans out from the edge. Other clips sit in a frame.
    var isCat: Bool { builtIn == .cat }
    /// The soundwave dances instead of a clip.
    var isWave: Bool { builtIn == .wave }

    static let types: [UTType] = [.gif, .mpeg4Movie, .quickTimeMovie]
    static let longest = 10.0
    static let beatChoices = 1...64
    private static let mostFrames = 240
    private static let framesPerSecond = 25.0

    /// Frame at the bottom of each of the cat's 22 bobs, which is where the
    /// beat goes. Its clip has 325 frames.
    private static let catBeats: [Double] = [
        0, 14.1, 28.7, 44.3, 59.1, 74.2, 89, 103.7, 118.8, 133, 147.9, 162.4,
        177.1, 192, 206.3, 221.5, 235.9, 250.8, 266, 280.7, 296.1, 310.8, 325,
    ]

    private let store: UserDefaults
    private let folder: URL
    private var frames: [CGImage] = []
    private var isWanted = false
    private var isLoading = false
    /// Pixels. Frames are kept no larger than they are shown.
    private var wantedHeight = 180, loadedHeight = 0

    init(store: UserDefaults = .standard, folder: URL = .applicationSupportDirectory.appendingPathComponent("NotchJam")) {
        self.store = store
        self.folder = folder
        beatsPerLoop = min(max(store.integer(forKey: "clipBeats"), 1), 64)
        appChoices = store.dictionary(forKey: "appClips") as? [String: String] ?? [:]
        if let file = customFile, FileManager.default.fileExists(atPath: file.path) {
            name = store.string(forKey: "clipName") ?? file.lastPathComponent
        }
        // Before there was a choice, having a clip meant using it.
        choice = BuiltInClip(rawValue: store.string(forKey: "clip") ?? "") ?? (name == nil ? .cat : nil)
        builtIn = choice
        aspectRatio = builtIn?.aspectRatio ?? customAspect
    }

    private var customAspect: Double { max(0.2, store.double(forKey: "clipAspect")) }
    private var customFile: URL? {
        store.string(forKey: "clipFile").map { folder.appendingPathComponent($0) }
    }

    // MARK: - Choosing

    func choose(_ url: URL) {
        isImporting = true
        problem = nil
        let height = wantedHeight
        Task.detached(priority: .userInitiated) {
            let decoded = await Self.decode(url, height: height)
            await MainActor.run { self.finishImport(of: url, decoded) }
        }
    }

    private func finishImport(of url: URL, _ decoded: (frames: [CGImage], duration: Double)?) {
        isImporting = false
        guard let decoded, decoded.frames.count > 1, let first = decoded.frames.first else {
            problem = "That file has no animation NotchJam can read."
            return
        }
        // Keep a copy, so the clip survives the original being moved.
        let file = "clip-\(UUID().uuidString).\(url.pathExtension.lowercased())"
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try FileManager.default.copyItem(at: url, to: folder.appendingPathComponent(file))
        } catch {
            problem = "The clip could not be saved: \(error.localizedDescription)"
            return
        }
        removeCopy()
        store.set(file, forKey: "clipFile")
        store.set(url.lastPathComponent, forKey: "clipName")
        store.set(Double(first.width) / Double(first.height), forKey: "clipAspect")
        name = url.lastPathComponent
        choice = nil
        builtIn = nil
        store.set("own", forKey: "clip")
        aspectRatio = customAspect
        // Guess that it was made for around 120 beats per minute.
        beatsPerLoop = min(max(Int((decoded.duration * 2).rounded()), 1), 64)
        generation += 1
        frames = isWanted ? decoded.frames : []
        // Decodes again in case the size changed meanwhile.
        loadedHeight = 0
        if isWanted { load() }
    }

    /// Nil goes back to the user's own clip.
    func use(_ choice: BuiltInClip?) {
        guard choice != self.choice, choice != nil || name != nil else { return }
        self.choice = choice
        store.set(choice?.rawValue ?? "own", forKey: "clip")
        problem = nil
        show()
    }

    /// Switches the soundwave in for every app, or back to the dancer
    /// that was there before it.
    func useWave(_ on: Bool) {
        if on {
            guard choice != .wave else { return }
            store.set(choice?.rawValue ?? "own", forKey: "clipBeforeWave")
            use(.wave)
        } else {
            let before = store.string(forKey: "clipBeforeWave")
            use(before == "own" && name != nil ? nil : BuiltInClip(rawValue: before ?? "").flatMap { $0 == .wave ? nil : $0 } ?? .cat)
        }
    }

    /// A dancer for one app: a built-in dancer's name, "own", or nil for
    /// the one every app gets.
    func use(_ dancer: String?, for app: String) {
        appChoices[app] = dancer
        store.set(appChoices, forKey: "appClips")
        show()
    }

    /// Switches to the dancer for the app being followed.
    private func show() {
        let special = app.flatMap { appChoices[$0] }
        var dancer = choice
        if let special, special == "own" ? name != nil : BuiltInClip(rawValue: special) != nil { dancer = BuiltInClip(rawValue: special) }
        guard dancer != builtIn else { return }
        builtIn = dancer
        aspectRatio = dancer?.aspectRatio ?? customAspect
        frames = []
        loadedHeight = 0
        generation += 1
        if isWanted { load() }
    }

    private func removeCopy() {
        if let customFile { try? FileManager.default.removeItem(at: customFile) }
    }

    // MARK: - Frames

    /// Decodes the frames in the background, so that nothing stutters.
    func load(height: CGFloat) {
        wantedHeight = max(1, Int(height.rounded(.up)))
        load()
    }

    private func load() {
        isWanted = true
        // The soundwave draws itself.
        guard builtIn != .wave, frames.isEmpty || loadedHeight < wantedHeight, !isLoading else { return }
        isLoading = true
        let started = generation, builtIn = builtIn, file = customFile, height = wantedHeight
        Task.detached(priority: .userInitiated) {
            let loaded: [CGImage]
            if let builtIn {
                loaded = Self.frames(of: builtIn, height: height)
            } else if let file {
                loaded = await Self.decode(file, height: height)?.frames ?? []
            } else {
                loaded = []
            }
            await MainActor.run {
                self.isLoading = false
                guard self.isWanted else { return }
                if self.generation == started { self.frames = loaded; self.loadedHeight = height }
                // The clip or its size changed meanwhile.
                if self.generation != started || self.wantedHeight > height { self.load() }
            }
        }
    }

    /// Frees the frames while nothing dances.
    func unload() {
        isWanted = false
        frames = []
        loadedHeight = 0
    }

    func frame(atBeat beat: Double) -> CGImage? {
        guard !frames.isEmpty else { return nil }
        guard isCat else {
            let loop = beat / (builtIn?.beats ?? Double(beatsPerLoop)) + (builtIn?.firstBeat ?? 0) / Double(frames.count)
            return frames[min(Int((loop - loop.rounded(.down)) * Double(frames.count)), frames.count - 1)]
        }
        let count = Double(Self.catBeats.count - 1)
        let position = beat - (beat / count).rounded(.down) * count
        let index = min(Int(position), Self.catBeats.count - 2)
        let fraction = position - Double(index)
        let frame = Int((Self.catBeats[index] + (Self.catBeats[index + 1] - Self.catBeats[index]) * fraction).rounded()) % 325
        // The clip plays forward and then back, so only half of it is stored.
        return frames[frame <= 162 ? frame : 325 - frame]
    }

    private static func frames(of clip: BuiltInClip, height: Int) -> [CGImage] {
        guard let folder = Bundle.main.resourceURL?.appendingPathComponent(clip.folder) else { return [] }
        let options = [kCGImageSourceShouldCache: false] as CFDictionary
        let frames = (0..<clip.frameCount).compactMap { index in autoreleasepool {
            let url = folder.appendingPathComponent(String(format: "%03d.webp", index))
            return CGImageSourceCreateWithURL(url as CFURL, nil).flatMap { CGImageSourceCreateImageAtIndex($0, 0, options) }.flatMap { fitted($0, height) }
        } }
        return frames.count == clip.frameCount ? frames : []
    }

    /// Redraws a frame at the size it is needed, in the display's own format.
    private static func fitted(_ image: CGImage, _ height: Int) -> CGImage? {
        let height = min(height, image.height)
        let width = max(1, Int((Double(image.width) * Double(height) / Double(image.height)).rounded()))
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) else { return nil }
        context.interpolationQuality = .high
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        return context.makeImage()
    }

    /// Evenly spaced frames of a clip, small enough to keep in memory.
    static func decode(_ url: URL, height: Int) async -> (frames: [CGImage], duration: Double)? {
        if UTType(filenameExtension: url.pathExtension)?.conforms(to: .image) == true { return decodeImage(url, height: height) }
        let asset = AVURLAsset(url: url)
        guard let full = try? await asset.load(.duration).seconds, full.isFinite, full > 0 else { return nil }
        let duration = min(full, longest)
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: height * 4, height: height)
        generator.requestedTimeToleranceBefore = .zero
        generator.requestedTimeToleranceAfter = .zero
        let count = frameCount(duration)
        let times = (0..<count).map { CMTime(seconds: duration * Double($0) / Double(count), preferredTimescale: 600) }
        var frames: [CGImage] = []
        for await result in generator.images(for: times) {
            if let image = try? result.image, let frame = fitted(image, height) { frames.append(frame) }
        }
        return (frames, duration)
    }

    private static func decodeImage(_ url: URL, height: Int) -> (frames: [CGImage], duration: Double)? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil), CGImageSourceGetCount(source) > 1 else { return nil }
        var ends: [Double] = []
        var duration = 0.0
        for index in 0..<CGImageSourceGetCount(source) where duration < longest {
            let properties = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [CFString: Any]
            let gif = properties?[kCGImagePropertyGIFDictionary] as? [CFString: Any]
            let delay = (gif?[kCGImagePropertyGIFUnclampedDelayTime] ?? gif?[kCGImagePropertyGIFDelayTime]) as? Double ?? 0.1
            // Like browsers, treat impossibly short delays as a tenth of a second.
            duration += delay < 0.011 ? 0.1 : delay
            ends.append(duration)
        }
        let options = [kCGImageSourceShouldCache: false] as CFDictionary
        let count = max(frameCount(duration), min(ends.count, mostFrames))
        var frames: [CGImage] = []
        var index = 0, decoded = -1
        for step in 0..<count {
            let time = duration * Double(step) / Double(count)
            while index < ends.count - 1, ends[index] <= time + 1e-6 { index += 1 }
            if index == decoded, let last = frames.last { frames.append(last); continue }
            guard let image = autoreleasepool(invoking: { CGImageSourceCreateImageAtIndex(source, index, options).flatMap { fitted($0, height) } }) else { continue }
            frames.append(image)
            decoded = index
        }
        return (frames, duration)
    }

    private static func frameCount(_ duration: Double) -> Int { min(max(Int((duration * framesPerSecond).rounded(.up)), 2), mostFrames) }
}
