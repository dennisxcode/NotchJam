import Foundation
import NotchJamCore

enum BeatSpeed: Double, CaseIterable, Identifiable {
    case half = 0.5, normal = 1, double = 2
    var id: Double { rawValue }
    var label: String {
        switch self {
        case .half: "½×"
        case .normal: "1×"
        case .double: "2×"
        }
    }
}

/// How the notch grows when a new song starts.
enum AnnouncementStyle: String, CaseIterable, Identifiable {
    case sideways, down
    var id: String { rawValue }
    var label: String { self == .sideways ? "Sideways" : "Downwards" }
}

enum OpenContents: String, CaseIterable, Identifiable {
    case cat, song, controls
    var id: String { rawValue }
    var label: String {
        switch self {
        case .cat: "Dancer"
        case .song: "Dancer and song"
        case .controls: "Dancer, song and controls"
        }
    }
}

/// What to do with films, talks and podcasts.
enum OtherMedia: String, CaseIterable, Identifiable {
    case wave, nothing
    var id: String { rawValue }
    var label: String { self == .wave ? "Show cover and soundwave" : "Show nothing" }
}

/// Which screen the notch appears on.
enum ScreenChoice: String, CaseIterable, Identifiable {
    case builtIn, main, pointer
    var id: String { rawValue }
    var label: String {
        switch self {
        case .builtIn: "Built-in display"
        case .main: "Display with the menu bar"
        case .pointer: "Display with the pointer"
        }
    }
}

final class Preferences: ObservableObject {
    private let store = UserDefaults.standard

    /// Height of the cat in the open notch, in points.
    @Published var catSize: Double { didSet { store.set(catSize, forKey: "catSize") } }
    /// Milliseconds. Positive values make the cat move later. Every output
    /// has its own, as headphones add more delay than speakers.
    @Published var timingOffset = 0.0 {
        didSet {
            guard let output, timingOffset != oldValue else { return }
            timings[output] = timingOffset
            store.set(timings, forKey: "timings")
        }
    }
    @Published private(set) var outputName = "This output"
    private var output: String?
    private var timings: [String: Double]
    /// Seconds the still cat stays after the music stops.
    @Published var hideDelay: Double { didSet { store.set(hideDelay, forKey: "hideDelay") } }
    @Published var announcement: AnnouncementStyle { didSet { store.set(announcement.rawValue, forKey: "announcement") } }
    @Published var contents: OpenContents { didSet { store.set(contents.rawValue, forKey: "contents") } }
    @Published var staysOpen: Bool { didSet { store.set(staysOpen, forKey: "staysOpen") } }
    @Published var apps: Set<MediaApp> { didSet { store.set(apps.map(\.rawValue).sorted(), forKey: "apps") } }
    @Published var otherMedia: OtherMedia { didSet { store.set(otherMedia.rawValue, forKey: "otherMedia") } }
    @Published var hidesInFullscreen: Bool { didSet { store.set(hidesInFullscreen, forKey: "hidesInFullscreen") } }
    @Published var dancesWhenUnsure: Bool { didSet { store.set(dancesWhenUnsure, forKey: "dancesWhenUnsure") } }
    @Published var screen: ScreenChoice { didSet { store.set(screen.rawValue, forKey: "screen") } }
    /// ⌃⌥⌘J shows and hides the notch, and ⌃⌥⌘T taps the beat.
    @Published var usesShortcut: Bool { didSet { store.set(usesShortcut, forKey: "usesShortcut") } }
    /// The dancer moves a little more when the music gets louder.
    @Published var dancesHarder: Bool { didSet { store.set(dancesHarder, forKey: "dancesHarder") } }
    /// Once a day, look on GitHub for a newer version.
    @Published var checksForUpdates: Bool { didSet { store.set(checksForUpdates, forKey: "checksForUpdates") } }
    /// Corrections for the current song.
    @Published var speed = BeatSpeed.normal
    @Published var flipsBeat = false

    /// Corrections for other songs.
    private(set) var songs: SongMemory

    static let catSizes = 60.0...130.0
    static let offsets = -300.0...300.0
    static let hideDelays = 1.0...30.0

    init() {
        let store = UserDefaults.standard
        store.register(defaults: ["catSize": 88.0, "hideDelay": 1.0, "usesShortcut": true, "dancesHarder": true, "checksForUpdates": true])
        func value(_ key: String, _ range: ClosedRange<Double>) -> Double {
            min(max(store.double(forKey: key), range.lowerBound), range.upperBound)
        }
        catSize = value("catSize", Self.catSizes)
        timings = store.dictionary(forKey: "timings") as? [String: Double] ?? [:]
        hideDelay = value("hideDelay", Self.hideDelays)
        announcement = store.string(forKey: "announcement").flatMap(AnnouncementStyle.init) ?? .sideways
        contents = store.string(forKey: "contents").flatMap(OpenContents.init) ?? .controls
        staysOpen = store.bool(forKey: "staysOpen")
        otherMedia = store.string(forKey: "otherMedia").flatMap(OtherMedia.init) ?? .wave
        hidesInFullscreen = store.bool(forKey: "hidesInFullscreen")
        dancesWhenUnsure = store.bool(forKey: "dancesWhenUnsure")
        screen = store.string(forKey: "screen").flatMap(ScreenChoice.init) ?? .builtIn
        usesShortcut = store.bool(forKey: "usesShortcut")
        dancesHarder = store.bool(forKey: "dancesHarder")
        checksForUpdates = store.bool(forKey: "checksForUpdates")
        songs = store.data(forKey: "songs").flatMap { try? JSONDecoder().decode(SongMemory.self, from: $0) } ?? SongMemory()
        apps = store.stringArray(forKey: "apps").map { Set($0.compactMap(MediaApp.init(rawValue:))) } ?? MediaApp.usual
    }
    /// Switches to the timing of the speakers or headphones now in use.
    func useOutput(_ id: String, name: String) {
        output = nil
        // Before outputs had their own timing there was one for all.
        timingOffset = min(max(timings[id] ?? store.double(forKey: "timingOffset"), Self.offsets.lowerBound), Self.offsets.upperBound)
        output = id
        outputName = name
    }

    func remember(_ correction: SongCorrection?, for song: String) {
        guard songs[song] != correction else { return }
        songs[song] = correction
        store.set(try? JSONEncoder().encode(songs), forKey: "songs")
    }
}
