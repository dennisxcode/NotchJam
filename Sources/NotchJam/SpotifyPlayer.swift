import AppKit
import os
import NotchJamCore

struct Track: Equatable {
    var id: String
    var title: String
    var artist: String
}

enum PlayerCommand { case previous, toggle, next }

/// Follows the Spotify app: what is playing, and its cover.
final class SpotifyPlayer {
    static let bundleID = MediaApp.spotify.rawValue

    /// Called on the main queue whenever the track or playing state changes.
    var onChange: ((Track?, _ isPlaying: Bool) -> Void)?
    /// Called on the main queue with the cover for a track.
    var onArtwork: ((NSImage, _ trackID: String) -> Void)?

    private let queue = DispatchQueue(label: "NotchJam.Spotify", qos: .userInitiated)
    private var artworkTrack: String?
    private let session = URLSession(configuration: .ephemeral)
    static let log = Logger(subsystem: "NotchJam", category: "covers")
    private var observers: [(NotificationCenter, NSObjectProtocol)] = []

    var isRunning: Bool { !NSRunningApplication.runningApplications(withBundleIdentifier: Self.bundleID).isEmpty }

    func start() {
        guard observers.isEmpty else { return }
        let distributed = DistributedNotificationCenter.default()
        observers.append((distributed, distributed.addObserver(
            forName: Notification.Name("com.spotify.client.PlaybackStateChanged"), object: nil, queue: .main) { [weak self] note in
                self?.received(note.userInfo ?? [:])
            }))
        let workspace = NSWorkspace.shared.notificationCenter
        observers.append((workspace, workspace.addObserver(
            forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: .main) { [weak self] note in
                let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
                if app?.bundleIdentifier == Self.bundleID { self?.onChange?(nil, false) }
            }))
        if isRunning { askForCurrentTrack() }
    }

    func stop() {
        observers.forEach { $0.0.removeObserver($0.1) }
        observers.removeAll()
    }

    func send(_ command: PlayerCommand) {
        queue.async {
            guard SpotifyScripting.isAllowed() else { return }
            SpotifyScripting.app.send("spfy", command == .toggle ? "PlPs" : (command == .next ? "Next" : "Prev"))
        }
    }

    private func received(_ info: [AnyHashable: Any]) {
        guard let id = info["Track ID"] as? String, let title = info["Name"] as? String else {
            onChange?(nil, false)
            return
        }
        let track = Track(id: id, title: title, artist: info["Artist"] as? String ?? "")
        onChange?(track, info["Player State"] as? String == "Playing")
        loadArtwork(for: id)
    }

    /// Spotify only announces changes, so ask once for a song already playing.
    private func askForCurrentTrack() {
        queue.async { [weak self] in
            guard let self, SpotifyScripting.isAllowed(),
                  let id = SpotifyScripting.track("ID  ")?.stringValue,
                  let title = SpotifyScripting.track("pnam")?.stringValue else { return }
            let track = Track(id: id, title: title, artist: SpotifyScripting.track("pArt")?.stringValue ?? "")
            let playing = SpotifyScripting.application("pPlS")?.enumCodeValue == ScriptableApp.code("kPSP")
            DispatchQueue.main.async {
                self.onChange?(track, playing)
                self.loadArtwork(for: id)
            }
        }
    }

    private func loadArtwork(for id: String) {
        guard artworkTrack != id else { return }
        artworkTrack = id
        loadArtwork(for: id, attempt: 1)
    }

    /// Spotify's script can lag behind the announcement of a new song.
    private func retryArtwork(for id: String, after attempt: Int) {
        guard attempt < 5 else {
            Self.log.notice("Spotify cover: gave up after \(attempt) attempts")
            DispatchQueue.main.async { if self.artworkTrack == id { self.artworkTrack = nil } }
            return
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + Double(attempt)) { [weak self] in
            if self?.artworkTrack == id { self?.loadArtwork(for: id, attempt: attempt + 1) }
        }
    }

    private func loadArtwork(for id: String, attempt: Int) {
        // Spotify's public page for the song needs no permission, so it
        // comes first. The script is the fallback, for when that fails.
        guard attempt == 1 || attempt.isMultiple(of: 2), let lookup = SpotifyLink.coverLookup(for: id) else {
            return loadArtworkFromScript(for: id, attempt: attempt)
        }
        session.dataTask(with: lookup) { [weak self] data, response, error in
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            guard let self else { return }
            if let url = data.flatMap(SpotifyLink.cover) {
                self.download(url, for: id, attempt: attempt)
            } else {
                Self.log.notice("Spotify cover lookup failed, attempt \(attempt): status \(status), \(error?.localizedDescription ?? "no error", privacy: .public)")
                self.loadArtworkFromScript(for: id, attempt: attempt)
            }
        }.resume()
    }

    private func loadArtworkFromScript(for id: String, attempt: Int) {
        queue.async { [weak self] in
            guard let self else { return }
            let permission = SpotifyScripting.app.permission()
            // Asks only if it never has, and never twice for one song.
            guard permission == noErr || (permission == errAEEventWouldRequireUserConsent && attempt == 1 && SpotifyScripting.isAllowed()) else {
                Self.log.notice("Spotify cover: no control of Spotify (\(permission))")
                return self.retryArtwork(for: id, after: attempt)
            }
            // Spotify's script only describes the current track, so check that
            // it has not moved on since the announcement.
            let address = SpotifyScripting.track("aUrl")?.stringValue ?? ""
            let current = SpotifyScripting.track("ID  ")?.stringValue
            guard current == id, let url = SpotifyLink.secure(address) else {
                Self.log.notice("Spotify cover: script gave \(address.isEmpty ? "no address" : "an unusable address", privacy: .public), same song \(current == id)")
                return self.retryArtwork(for: id, after: attempt)
            }
            self.download(url, for: id, attempt: attempt)
        }
    }

    private func download(_ url: URL, for id: String, attempt: Int) {
        session.dataTask(with: url) { [weak self] data, response, error in
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            let image = data.flatMap(ArtworkColors.cover)
            if image == nil {
                Self.log.notice("Spotify cover download failed from \(url.host ?? "?", privacy: .public): status \(status), \(data?.count ?? 0) bytes, \(error?.localizedDescription ?? "no error", privacy: .public)")
            } else {
                Self.log.notice("Spotify cover loaded from \(url.host ?? "?", privacy: .public), attempt \(attempt)")
            }
            DispatchQueue.main.async {
                guard let self, self.artworkTrack == id else { return }
                if let image { self.onArtwork?(image, id) } else { self.retryArtwork(for: id, after: attempt) }
            }
        }.resume()
    }
}

/// The parts of Spotify's AppleScript dictionary that are used here.
private enum SpotifyScripting {
    static let app = ScriptableApp(bundleID: SpotifyPlayer.bundleID)

    static func isAllowed() -> Bool { app.isAllowed() }
    static func application(_ property: String) -> NSAppleEventDescriptor? { app.get(ScriptableApp.property(property)) }
    static func track(_ property: String) -> NSAppleEventDescriptor? {
        app.get(ScriptableApp.property(property, of: ScriptableApp.property("pTrk")))
    }
}
