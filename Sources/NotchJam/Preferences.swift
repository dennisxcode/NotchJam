import Foundation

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
        case .cat: "Cat"
        case .song: "Cat and song"
        case .controls: "Cat, song and controls"
        }
    }
}

final class Preferences: ObservableObject {
    private let store = UserDefaults.standard

    /// Height of the cat in the open notch, in points.
    @Published var catSize: Double { didSet { store.set(catSize, forKey: "catSize") } }
    /// Milliseconds. Positive values make the cat move later.
    @Published var timingOffset: Double { didSet { store.set(timingOffset, forKey: "timingOffset") } }
    /// Seconds the still cat stays after the music stops.
    @Published var hideDelay: Double { didSet { store.set(hideDelay, forKey: "hideDelay") } }
    @Published var announcement: AnnouncementStyle { didSet { store.set(announcement.rawValue, forKey: "announcement") } }
    @Published var contents: OpenContents { didSet { store.set(contents.rawValue, forKey: "contents") } }
    @Published var staysOpen: Bool { didSet { store.set(staysOpen, forKey: "staysOpen") } }
    @Published var apps: Set<MediaApp> { didSet { store.set(apps.map(\.rawValue).sorted(), forKey: "apps") } }
    /// Corrections for the current song. They start over with the next one.
    @Published var speed = BeatSpeed.normal
    @Published var flipsBeat = false

    static let catSizes = 60.0...130.0
    static let offsets = -300.0...300.0
    static let hideDelays = 1.0...30.0

    init() {
        let store = UserDefaults.standard
        store.register(defaults: ["catSize": 88.0, "timingOffset": 0.0, "hideDelay": 1.0])
        func value(_ key: String, _ range: ClosedRange<Double>) -> Double {
            min(max(store.double(forKey: key), range.lowerBound), range.upperBound)
        }
        catSize = value("catSize", Self.catSizes)
        timingOffset = value("timingOffset", Self.offsets)
        hideDelay = value("hideDelay", Self.hideDelays)
        announcement = store.string(forKey: "announcement").flatMap(AnnouncementStyle.init) ?? .sideways
        contents = store.string(forKey: "contents").flatMap(OpenContents.init) ?? .controls
        staysOpen = store.bool(forKey: "staysOpen")
        apps = store.stringArray(forKey: "apps").map { Set($0.compactMap(MediaApp.init(rawValue:))) } ?? MediaApp.usual
    }
}
