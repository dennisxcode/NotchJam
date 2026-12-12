import AppKit

struct Track: Equatable {
    var id: String
    var title: String
    var artist: String
}

/// Follows the Spotify app: what is playing, and its cover.
final class SpotifyPlayer {
    static let bundleID = "com.spotify.client"

    /// Called on the main queue whenever the track or playing state changes.
    var onChange: ((Track?, _ isPlaying: Bool) -> Void)?
    /// Called on the main queue with the cover for a track.
    var onArtwork: ((NSImage, _ trackID: String) -> Void)?

    private let queue = DispatchQueue(label: "NotchJam.Spotify", qos: .userInitiated)
    private var artworkTrack: String?
    private var observers: [(NotificationCenter, NSObjectProtocol)] = []

    var isRunning: Bool { !NSRunningApplication.runningApplications(withBundleIdentifier: Self.bundleID).isEmpty }

    func start() {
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
            let playing = SpotifyScripting.application("pPlS")?.enumCodeValue == fourCharacterCode("kPSP")
            DispatchQueue.main.async {
                self.onChange?(track, playing)
                self.loadArtwork(for: id)
            }
        }
    }

    private func loadArtwork(for id: String) {
        guard artworkTrack != id else { return }
        artworkTrack = id
        queue.async { [weak self] in
            // Spotify's script only describes the current track, so check that
            // it has not moved on since the announcement.
            guard SpotifyScripting.isAllowed(),
                  let address = SpotifyScripting.track("aUrl")?.stringValue,
                  SpotifyScripting.track("ID  ")?.stringValue == id,
                  let url = URL(string: address), url.scheme == "https" else {
                DispatchQueue.main.async { if self?.artworkTrack == id { self?.artworkTrack = nil } }
                return
            }
            URLSession.shared.dataTask(with: url) { data, _, _ in
                let image = data.flatMap(NSImage.init(data:))
                DispatchQueue.main.async {
                    guard let self, self.artworkTrack == id else { return }
                    if let image { self.onArtwork?(image, id) } else { self.artworkTrack = nil }
                }
            }.resume()
        }
    }
}

private func fourCharacterCode(_ text: String) -> FourCharCode {
    text.utf8.reduce(0) { $0 << 8 | FourCharCode($1) }
}

/// Reads properties from Spotify's AppleScript dictionary with plain Apple
/// events, which unlike NSAppleScript can be sent off the main thread.
private enum SpotifyScripting {
    private static var target: NSAppleEventDescriptor { NSAppleEventDescriptor(bundleIdentifier: SpotifyPlayer.bundleID) }

    /// Asks for permission the first time. Never launches Spotify.
    static func isAllowed() -> Bool {
        guard !NSRunningApplication.runningApplications(withBundleIdentifier: SpotifyPlayer.bundleID).isEmpty,
              let address = target.aeDesc else { return false }
        return AEDeterminePermissionToAutomateTarget(address, typeWildCard, typeWildCard, true) == noErr
    }

    static func application(_ property: String) -> NSAppleEventDescriptor? { get(specifier(property, of: .null())) }
    static func track(_ property: String) -> NSAppleEventDescriptor? {
        get(specifier(property, of: specifier("pTrk", of: .null())))
    }

    private static func specifier(_ property: String, of container: NSAppleEventDescriptor) -> NSAppleEventDescriptor {
        let record = NSAppleEventDescriptor.record()
        record.setDescriptor(.init(typeCode: typeProperty), forKeyword: AEKeyword(keyAEDesiredClass))
        record.setDescriptor(container, forKeyword: AEKeyword(keyAEContainer))
        record.setDescriptor(.init(enumCode: OSType(formPropertyID)), forKeyword: AEKeyword(keyAEKeyForm))
        record.setDescriptor(.init(typeCode: fourCharacterCode(property)), forKeyword: AEKeyword(keyAEKeyData))
        return record.coerce(toDescriptorType: typeObjectSpecifier) ?? record
    }

    private static func get(_ object: NSAppleEventDescriptor) -> NSAppleEventDescriptor? {
        let event = NSAppleEventDescriptor(eventClass: AEEventClass(kAECoreSuite), eventID: AEEventID(kAEGetData),
                                           targetDescriptor: target, returnID: AEReturnID(kAutoGenerateReturnID),
                                           transactionID: AETransactionID(kAnyTransactionID))
        event.setParam(object, forKeyword: keyDirectObject)
        return try? event.sendEvent(options: [.waitForReply, .neverInteract], timeout: 2)
            .paramDescriptor(forKeyword: keyDirectObject)
    }
}
