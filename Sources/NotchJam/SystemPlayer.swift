import AppKit

/// Follows every player except Spotify, which has its own way, through the
/// helper that asks macOS what is playing.
final class SystemPlayer {
    /// Called on the main queue whenever something changes.
    var onChange: ((MediaApp, Track, _ isPlaying: Bool) -> Void)?
    var onArtwork: ((NSImage, _ trackID: String, MediaApp) -> Void)?
    /// Called on the main queue when `canControl` may have changed.
    var onControlChange: (() -> Void)?
    /// Says whether the user wants an app followed.
    var isEnabled: (MediaApp) -> Bool = { _ in true }

    private struct Report: Decodable {
        var bundle: String
        var title: String
        var artist: String
        var playing: Int
        var artworkID: String
        var artwork: String?
    }

    private var process: Process?
    private var input: Pipe?
    private var buffer = Data()
    private var restarts = 0
    private var startedAt = Date.distantPast
    private var states: [MediaApp: (track: Track, isPlaying: Bool)] = [:]
    /// The one player macOS tells about, if it is one of ours.
    private var front: MediaApp?
    private var pending: DispatchWorkItem?
    private var soundCheck: Timer?
    private var artwork: (id: String, image: NSImage)?
    /// For diagnostics: what macOS last said, without the song's name.
    private(set) var lastReport = "nothing yet"
    var isRunning: Bool { process?.isRunning == true }

    func start() {
        guard let resources = Bundle.main.resourceURL else { return }
        let process = Process(), input = Pipe(), output = Pipe()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/perl")
        process.arguments = ["now-playing.pl", "NowPlaying.dylib"].map { resources.appendingPathComponent($0).path }
        process.standardInput = input
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        output.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            if data.isEmpty { handle.readabilityHandler = nil; return }
            DispatchQueue.main.async { self?.received(data) }
        }
        process.terminationHandler = { [weak self] _ in DispatchQueue.main.async { self?.helperEnded() } }
        do { try process.run() } catch { return }
        startedAt = .now
        self.process = process
        self.input = input
    }

    func stop() {
        process?.terminationHandler = nil
        // The helper leaves once its input closes.
        try? input?.fileHandleForWriting.close()
        process = nil
        soundCheck?.invalidate()
    }

    /// Call after the choice of apps changed.
    func refresh() {
        for app in states.keys where !isEnabled(app) {
            stopped(app)
            states[app] = nil
        }
        tell("r")
    }

    /// macOS sends commands to whichever player it considers current, so this
    /// only works for that one.
    func canControl(_ app: MediaApp) -> Bool { process != nil && front == app }

    func send(_ command: PlayerCommand, to app: MediaApp) {
        guard canControl(app) else { return }
        tell(command == .toggle ? "t" : (command == .next ? "n" : "p"))
    }

    private func tell(_ letter: String) {
        guard process?.isRunning == true else { return }
        try? input?.fileHandleForWriting.write(contentsOf: Data(letter.utf8))
    }

    /// Tries again a few times, then goes without.
    private func helperEnded() {
        process = nil
        front = nil
        buffer.removeAll()
        states.keys.forEach(stopped)
        if startedAt.timeIntervalSinceNow < -600 { restarts = 0 }
        guard restarts < 3 else { return }
        restarts += 1
        DispatchQueue.main.asyncAfter(deadline: .now() + 5) { [weak self] in self?.start() }
    }

    private func received(_ data: Data) {
        buffer.append(data)
        while let end = buffer.firstIndex(of: 0x0A) {
            let line = buffer[buffer.startIndex..<end]
            if let report = try? JSONDecoder().decode(Report.self, from: line) { handle(report) }
            buffer = Data(buffer[buffer.index(after: end)...])
        }
    }

    private func handle(_ report: Report) {
        lastReport = "\(report.bundle.isEmpty ? "nothing" : report.bundle), playing \(report.playing != 0), cover \(report.artworkID.isEmpty ? "none" : "yes")"
        if let encoded = report.artwork {
            let data = Data(base64Encoded: encoded)
            if let data, let image = ArtworkColors.cover(from: data) {
                artwork = (report.artworkID, image)
                SpotifyPlayer.log.notice("Cover from \(report.bundle, privacy: .public): \(data.count) bytes")
            } else {
                SpotifyPlayer.log.notice("Unreadable cover from \(report.bundle, privacy: .public): \(data?.count ?? 0) bytes")
            }
        } else if report.artworkID.isEmpty, !report.title.isEmpty, MediaApp(bundleID: report.bundle) != nil {
            SpotifyPlayer.log.notice("No cover from \(report.bundle, privacy: .public)")
        }
        pending?.cancel()
        var app = MediaApp(bundleID: report.bundle)
        if let found = app, found == .spotify || report.title.isEmpty || !isEnabled(found) { app = nil }
        front = app
        onControlChange?()
        watchSound()
        guard let app else { return }

        let track = Track(id: "\(app.rawValue)|\(report.title)|\(report.artist)", title: report.title, artist: report.artist)
        let image = report.artworkID.isEmpty || artwork?.id != report.artworkID ? nil : artwork?.image
        // Pages fill in title, artist and thumbnail one after the other, so a
        // new video waits until they have settled. Pausing does not.
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.isEnabled(app) else { return }
            self.states[app] = (track, report.playing != 0)
            self.onChange?(app, track, report.playing != 0)
            if let image { self.onArtwork?(image, track.id, app) }
        }
        pending = work
        if states[app]?.track == track { work.perform() } else { DispatchQueue.main.asyncAfter(deadline: .now() + 0.5, execute: work) }
    }

    /// macOS only tells about one player at a time. The others count as
    /// playing for as long as they still make sound.
    private func watchSound() {
        let needed = states.contains { $0.key != front && $0.value.isPlaying }
        if !needed { soundCheck?.invalidate(); soundCheck = nil; return }
        guard soundCheck == nil else { return }
        soundCheck = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            guard let self else { return }
            for (app, state) in self.states where app != self.front && state.isPlaying && !AudioProcesses.isPlaying(app.rawValue) {
                self.stopped(app)
            }
            self.watchSound()
        }
    }

    private func stopped(_ app: MediaApp) {
        guard let state = states[app], state.isPlaying else { return }
        states[app]?.isPlaying = false
        onChange?(app, state.track, false)
    }
}
