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
    var width: CGFloat = 200
    var height: CGFloat = 32

    init() {}
    init(screen: NSScreen) {
        if let left = screen.auxiliaryTopLeftArea, let right = screen.auxiliaryTopRightArea, screen.safeAreaInsets.top > 0 {
            width = right.minX - left.maxX
            height = screen.safeAreaInsets.top
        }
    }
}

final class NotchModel: ObservableObject {
    @Published var stage = NotchStage.hidden
    @Published var notch = NotchSize()
    @Published var track: Track?
    @Published var isPlaying = false
    /// The cat has taken over from the soundwave.
    @Published var showsCat = false
    @Published var artwork: NSImage?
    @Published var colors: [NSColor] = [.white]
    /// Music is playing but nothing is heard, most likely for lack of permission.
    @Published var cannotHear = false

    static let wing: CGFloat = 46
    static let openWidth: CGFloat = 400
    static let smallestOpenBody: CGFloat = 92
    static let announcedWidth: CGFloat = 360
    static let announcedBody: CGFloat = 64

    /// Size of the black shape.
    func size(for stage: NotchStage, catSize: CGFloat) -> CGSize {
        switch stage {
        case .hidden: CGSize(width: notch.width, height: notch.height)
        case .slim: CGSize(width: notch.width + Self.wing * 2, height: notch.height)
        case .announcing: CGSize(width: max(Self.announcedWidth, notch.width + Self.wing * 2), height: notch.height + Self.announcedBody)
        case .open: CGSize(width: max(Self.openWidth, notch.width + Self.wing * 2), height: notch.height + max(Self.smallestOpenBody, catSize + 4))
        }
    }
}
