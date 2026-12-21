import AppKit

/// What the notch is showing.
enum NotchStage: Equatable {
    /// Just the real notch.
    case hidden
    /// A new song: artwork, title and artist for a moment.
    case announcing
    /// Artwork on the left, the soundwave or the cat on the right.
    case slim
    /// Under the pointer.
    case open
}

/// The real notch, or a stand-in on screens without one.
struct NotchSize: Equatable {
    /// The stand-in only has to separate left from right.
    var width: CGFloat = 60
    var height: CGFloat = 24
    var isReal = false

    init() {}
    init(screen: NSScreen) {
        if let left = screen.auxiliaryTopLeftArea, let right = screen.auxiliaryTopRightArea, screen.safeAreaInsets.top > 0 {
            width = right.minX - left.maxX
            height = screen.safeAreaInsets.top
            isReal = true
        } else {
            // As tall as the menu bar, also when that is hidden.
            height = min(max(screen.frame.maxY - screen.visibleFrame.maxY, NSStatusBar.system.thickness), 40)
        }
    }
}

/// How tapping the beat on the dancer is going.
enum TapState: Equatable {
    case idle
    case counting(Int)
    /// Enough taps, but too uneven to trust.
    case uneven
    case synced
}

final class NotchModel: ObservableObject {
    @Published var stage = NotchStage.hidden
    @Published var notch = NotchSize()
    @Published var track: Track?
    @Published var isPlaying = false
    /// The cat has taken over from the soundwave, because its beat is known.
    @Published var showsCat = false
    /// Known to be music. The cat stays away from everything else.
    @Published var isMusic = false
    @Published var canControl = false
    @Published var artwork: NSImage?
    @Published var colors: [NSColor] = [.white]
    /// Music is playing but nothing is heard, most likely for lack of permission.
    @Published var cannotHear = false
    /// Put away with the keyboard shortcut.
    @Published var isPutAway = false
    @Published var tapState = TapState.idle
    /// Goes up with every tap on the beat, so that the dancer can react.
    @Published var taps = 0
    /// The last tap came from the keyboard, not the pointer.
    var lastTapWasKeyboard = false
    /// A newer version on GitHub, if there is one.
    @Published var newVersion: String?

    static let wing: CGFloat = 46
    static let openWidth: CGFloat = 400
    static let smallestOpenBody: CGFloat = 92
    static let announcedWidth: CGFloat = 360
    static let announcedBody: CGFloat = 64
    /// Room under the dancer in the open notch for the tapping hint.
    static let hintHeight: CGFloat = 16

    static let sidewaysFont = NSFont.systemFont(ofSize: 12, weight: .semibold)
    /// Room beside the sideways text for the cover or the soundwave.
    static let sidewaysInset: CGFloat = 42

    /// Wide enough for the title and artist, within reason. Both sides match,
    /// so that the notch stays centered on the camera.
    private var sidewaysWing: CGFloat {
        let widths = [track?.title ?? "", track?.artist ?? ""].map {
            ceil(($0 as NSString).size(withAttributes: [.font: Self.sidewaysFont]).width)
        }
        return min(max(Self.wing, (widths.max() ?? 0) + Self.sidewaysInset + 12), 190)
    }

    /// Height of the cat in the open notch. Alone, it gets more room.
    func catHeight(_ preferences: Preferences) -> CGFloat {
        if Clip.shared.isWave { return (preferences.contents == .cat ? 72 : 40) * preferences.waveSize }
        return preferences.contents == .cat ? min(preferences.catSize * 1.5, 160) : preferences.catSize
    }

    /// Size of the black shape.
    func size(for stage: NotchStage, preferences: Preferences) -> CGSize {
        switch stage {
        case .hidden: CGSize(width: notch.width, height: notch.height)
        case .slim: CGSize(width: notch.width + Self.wing * 2, height: notch.height)
        case .announcing where preferences.announcement == .sideways:
            CGSize(width: notch.width + sidewaysWing * 2, height: notch.height)
        case .announcing: CGSize(width: max(Self.announcedWidth, notch.width + Self.wing * 2), height: notch.height + Self.announcedBody)
        // Wide enough to keep the gear clear of the camera.
        case .open where preferences.contents == .cat:
            CGSize(width: max(notch.width + Self.wing * 2, 240), height: notch.height + catHeight(preferences) + 4 + Self.hintHeight)
        case .open: CGSize(width: max(Self.openWidth, notch.width + Self.wing * 2),
                           height: notch.height + max(Self.smallestOpenBody, catHeight(preferences) + 4) + Self.hintHeight)
        }
    }
}
