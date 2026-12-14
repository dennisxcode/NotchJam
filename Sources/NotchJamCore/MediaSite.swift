import Foundation

/// Works out from the open browser tabs what kind of media is playing.
public enum MediaSite: Equatable, Sendable {
    /// A site that only has music.
    case music
    /// A YouTube video, which may or may not be music.
    case youTube(id: String)
    case other

    public struct Tab: Sendable {
        public var title: String
        public var address: String
        public init(title: String, address: String) { self.title = title; self.address = address }
    }

    private static let musicHosts = ["music.youtube.com", "open.spotify.com", "music.apple.com", "soundcloud.com",
                                     "bandcamp.com", "tidal.com", "deezer.com", "music.amazon.com"]

    /// Nil when no tab clearly belongs to what is playing.
    public static func find(title: String, in tabs: [Tab]) -> MediaSite? {
        let wanted = simplified(title)
        guard !wanted.isEmpty else { return nil }
        let matches = tabs.filter { simplified($0.title).contains(wanted) }.map { classify($0.address) }
        // A search page can mention the title too, so prefer real players.
        if let video = matches.first(where: { $0 != .other }) { return video }
        if !matches.isEmpty { return .other }
        // YouTube Music does not always put the song in the tab's title.
        let sites = tabs.map { classify($0.address) }
        let hasVideo = sites.contains { if case .youTube = $0 { true } else { false } }
        return !hasVideo && tabs.contains { host(of: $0.address) == "music.youtube.com" } ? .music : nil
    }

    static func classify(_ address: String) -> MediaSite {
        guard let parts = URLComponents(string: address), let host = host(of: address) else { return .other }
        if musicHosts.contains(where: { host == $0 || host.hasSuffix("." + $0) }) { return .music }
        guard host == "youtube.com" || host.hasSuffix(".youtube.com") else { return .other }
        let path = parts.path.split(separator: "/").map(String.init)
        let id = path.first == "watch" ? parts.queryItems?.first { $0.name == "v" }?.value
            : (path.count > 1 && ["shorts", "live"].contains(path[0]) ? path[1] : nil)
        guard let id, id.range(of: "^[A-Za-z0-9_-]{11}$", options: .regularExpression) != nil else { return .other }
        return .youTube(id: id)
    }

    /// Reads the category YouTube gives a video from its page.
    public static func isMusic(page: String) -> Bool? {
        guard let match = page.range(of: "itemprop=\"genre\" content=\"[^\"]*\"", options: .regularExpression)
                ?? page.range(of: "\"category\":\"[^\"]*\"", options: .regularExpression) else { return nil }
        return page[match].hasSuffix("\"Music\"")
    }

    /// Signs in a YouTube video's title or channel that it is music, for when
    /// YouTube's page can't be read, as behind a cookie notice. Never says
    /// no: without a clear sign, it stays unsure.
    public static func looksLikeMusic(title: String, channel: String) -> Bool? {
        let channel = channel.trimmingCharacters(in: .whitespaces)
        // YouTube makes "Artist - Topic" channels for released music, and
        // VEVO channels only carry music videos.
        if channel.hasSuffix(" - Topic") || channel.lowercased().hasSuffix("vevo") { return true }
        let title = simplified(title)
        if title.contains("official music video") { return true }
        // Only in brackets, as in "Song (Official Video)": a trailer may be
        // called an official video too.
        let signs = ["official video", "official audio", "official lyric video", "lyric video", "official visualizer",
                     "official mv", "lyrics", "audio", "visualizer"]
        return signs.contains { title.contains("(" + $0) || title.contains("[" + $0) } ? true : nil
    }

    private static func host(of address: String) -> String? { URLComponents(string: address)?.host?.lowercased() }
    private static func simplified(_ text: String) -> String {
        text.lowercased().split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }
}
