import Foundation
import Testing
@testable import NotchJamCore

@Test func looksUpCoversForSongsAndEpisodes() {
    #expect(SpotifyLink.coverLookup(for: "spotify:track:2WfaOiMkCvy7F5fcp2zZ8L")?.absoluteString
        == "https://open.spotify.com/oembed?url=https://open.spotify.com/track/2WfaOiMkCvy7F5fcp2zZ8L")
    #expect(SpotifyLink.coverLookup(for: "spotify:episode:0Q86acNRm6V9GYx55SXKwf") != nil)
    #expect(SpotifyLink.coverLookup(for: "spotify:local:Artist:Album:Song:215") == nil)
    #expect(SpotifyLink.coverLookup(for: "spotify:ad:000000000000000000000000") == nil)
    #expect(SpotifyLink.coverLookup(for: "spotify:track:../../x") == nil)
}

@Test func readsTheCoverAndKeepsItEncrypted() {
    let answer = Data(#"{"title":"Take on Me","thumbnail_url":"https://image-cdn-ak.spotifycdn.com/image/ab67"}"#.utf8)
    #expect(SpotifyLink.cover(inLookup: answer)?.absoluteString == "https://image-cdn-ak.spotifycdn.com/image/ab67")
    #expect(SpotifyLink.cover(inLookup: Data("<html>".utf8)) == nil)
    #expect(SpotifyLink.secure("http://i.scdn.co/image/ab67")?.absoluteString == "https://i.scdn.co/image/ab67")
    #expect(SpotifyLink.secure("") == nil)
    #expect(SpotifyLink.secure("file:///etc/passwd") == nil)
}
