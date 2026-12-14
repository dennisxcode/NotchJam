import Foundation

/// Addresses for Spotify's songs and their covers.
public enum SpotifyLink {
    /// Spotify's public description of a song or episode, which includes its
    /// cover. Nil for local files, adverts and anything unexpected.
    public static func coverLookup(for uri: String) -> URL? {
        let parts = uri.split(separator: ":").map(String.init)
        guard parts.count == 3, parts[0] == "spotify", ["track", "episode"].contains(parts[1]),
              parts[2].range(of: "^[A-Za-z0-9]{22}$", options: .regularExpression) != nil else { return nil }
        var lookup = URLComponents(string: "https://open.spotify.com/oembed")!
        lookup.queryItems = [URLQueryItem(name: "url", value: "https://open.spotify.com/\(parts[1])/\(parts[2])")]
        return lookup.url
    }

    /// The cover's address in that description.
    public static func cover(inLookup data: Data) -> URL? {
        struct Lookup: Decodable { var thumbnail_url: String? }
        return (try? JSONDecoder().decode(Lookup.self, from: data))?.thumbnail_url.flatMap(secure)
    }

    /// Only encrypted addresses can be loaded, so plain ones are upgraded.
    public static func secure(_ address: String) -> URL? {
        guard var parts = URLComponents(string: address.trimmingCharacters(in: .whitespaces)),
              parts.host?.isEmpty == false else { return nil }
        if parts.scheme == "http" { parts.scheme = "https" }
        return parts.scheme == "https" ? parts.url : nil
    }
}
