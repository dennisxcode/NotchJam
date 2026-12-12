import Testing
@testable import NotchJamCore

private func tab(_ title: String, _ address: String) -> MediaSite.Tab { .init(title: title, address: address) }

@Test func findsThePlayingTab() {
    let video = tab("(3) My Song (Official Video) - YouTube", "https://www.youtube.com/watch?v=dQw4w9WgXcQ&t=3s")
    let film = tab("Some Film - Netflix", "https://www.netflix.com/watch/123")
    #expect(MediaSite.find(title: "My Song (Official Video)", in: [film, video]) == .youTube(id: "dQw4w9WgXcQ"))
    #expect(MediaSite.find(title: "Some Film", in: [film, video]) == .other)
    #expect(MediaSite.find(title: "Something else", in: [film, video]) == nil)
    #expect(MediaSite.find(title: "", in: [video]) == nil)
}

@Test func knowsMusicSites() {
    #expect(MediaSite.find(title: "Song", in: [tab("YouTube Music", "https://music.youtube.com/watch?v=dQw4w9WgXcQ")]) == .music)
    #expect(MediaSite.classify("https://open.spotify.com/track/1") == .music)
    #expect(MediaSite.classify("https://someone.bandcamp.com/album/x") == .music)
    #expect(MediaSite.classify("https://notyoutube.com/watch?v=dQw4w9WgXcQ") == .other)
    #expect(MediaSite.classify("https://www.youtube.com/shorts/dQw4w9WgXcQ") == .youTube(id: "dQw4w9WgXcQ"))
    #expect(MediaSite.classify("https://www.youtube.com/watch?v=../evil") == .other)
}

@Test func readsTheCategory() {
    #expect(MediaSite.isMusic(page: "<meta itemprop=\"genre\" content=\"Music\">") == true)
    #expect(MediaSite.isMusic(page: "<meta itemprop=\"genre\" content=\"Education\">") == false)
    #expect(MediaSite.isMusic(page: "<html>consent</html>") == nil)
}
