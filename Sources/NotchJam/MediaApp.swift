import AppKit

/// The apps NotchJam can follow.
enum MediaApp: String, CaseIterable, Identifiable {
    case spotify = "com.spotify.client"
    case appleMusic = "com.apple.Music"
    case chrome = "com.google.Chrome"
    case safari = "com.apple.Safari"
    case edge = "com.microsoft.edgemac"

    var id: String { rawValue }
    static let usual: Set<MediaApp> = [.spotify, .chrome, .safari]

    /// Web apps installed from a browser have longer identifiers of their own.
    init?(bundleID: String) {
        guard let match = Self.allCases.first(where: { bundleID == $0.rawValue || bundleID.hasPrefix($0.rawValue + ".") }) else { return nil }
        self = match
    }

    var name: String {
        switch self {
        case .spotify: "Spotify"
        case .appleMusic: "Apple Music"
        case .chrome: "Google Chrome"
        case .safari: "Safari"
        case .edge: "Microsoft Edge"
        }
    }

    var isBrowser: Bool { self == .chrome || self == .safari || self == .edge }
    var location: URL? { NSWorkspace.shared.urlForApplication(withBundleIdentifier: rawValue) }
}
