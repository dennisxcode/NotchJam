import Foundation
import NotchJamCore
import os

/// Finds out whether a browser is playing music, so that the cat stays away
/// from films, talks and tutorials. Unsure counts as no.
final class MusicCheck {
    private let queue = DispatchQueue(label: "NotchJam.MusicCheck", qos: .userInitiated)
    private let log = Logger(subsystem: "NotchJam", category: "music")
    private let session: URLSession = {
        // No cookies kept between visits, so the one sent below is the only one.
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpShouldSetCookies = false
        configuration.httpCookieAcceptPolicy = .never
        return URLSession(configuration: configuration)
    }()
    private var videos: [String: Bool] = [:]
    private var wanted: String?

    /// Tab titles lag behind the video, so keep trying for a little while.
    private static let delays = [0.0, 1.5, 4, 10]

    typealias Answer = (_ trackID: String, _ isMusic: Bool?) -> Void

    /// Calls back on the main queue. Nil means unsure so far; a real answer
    /// may still follow.
    func check(_ track: Track, in browser: MediaApp, answer: @escaping Answer) {
        wanted = track.id
        attempt(0, track, browser, answer)
    }

    private func attempt(_ number: Int, _ track: Track, _ browser: MediaApp, _ answer: @escaping Answer) {
        guard number < Self.delays.count else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.delays[number]) { [weak self] in
            guard let self, self.wanted == track.id else { return }
            self.queue.async {
                let site = MediaSite.find(title: track.title, in: Self.tabs(of: browser))
                DispatchQueue.main.async {
                    guard self.wanted == track.id else { return }
                    switch site {
                    case .music:
                        self.log.info("A music site is playing")
                        answer(track.id, true)
                    case .other:
                        self.log.info("Not a music site")
                        answer(track.id, false)
                    case .youTube(let id): 
                        self.lookUp(id) { isMusic in
                            // Without YouTube's answer, the title and channel may still tell.
                            let isMusic = isMusic ?? MediaSite.looksLikeMusic(title: track.title, channel: track.artist)
                            answer(track.id, isMusic)
                            if isMusic == nil { self.attempt(number + 1, track, browser, answer) }
                        }
                    case nil:
                        self.log.info("No matching tab yet, attempt \(number + 1)")
                        // The first try is often just too early.
                        if number > 0 { answer(track.id, nil) }
                        self.attempt(number + 1, track, browser, answer)
                    }
                }
            }
        }
    }

    /// Asks YouTube for the video's category, without the user's cookies. Nil
    /// when there was no answer, for example while offline.
    private func lookUp(_ id: String, then: @escaping (Bool?) -> Void) {
        if let known = videos[id] { then(known); return }
        guard let url = URL(string: "https://www.youtube.com/watch?v=\(id)&hl=en") else { return }
        var request = URLRequest(url: url)
        // Turns down tracking, which also skips YouTube's cookie notice in Europe.
        request.setValue("SOCS=CAI", forHTTPHeaderField: "Cookie")
        session.dataTask(with: request) { [weak self] data, _, _ in
            let answer = data.flatMap { MediaSite.isMusic(page: String(decoding: $0, as: UTF8.self)) }
            DispatchQueue.main.async {
                self?.log.info("YouTube video is music: \(answer.map(String.init) ?? "unknown", privacy: .public)")
                if let answer { self?.videos[id] = answer }
                then(answer)
            }
        }.resume()
    }

    private static func tabs(of browser: MediaApp) -> [MediaSite.Tab] {
        let app = ScriptableApp(bundleID: browser.rawValue)
        guard app.isAllowed() else { return [] }
        let (tab, address) = browser == .safari ? ("bTab", "pURL") : ("CrTb", "URL ")
        let tabs = ScriptableApp.every(tab, of: ScriptableApp.every("cwin"))
        guard let titles = app.get(ScriptableApp.property("pnam", of: tabs))?.flatTexts,
              let addresses = app.get(ScriptableApp.property(address, of: tabs))?.flatTexts,
              titles.count == addresses.count else { return [] }
        return zip(titles, addresses).map { MediaSite.Tab(title: $0, address: $1) }
    }
}
