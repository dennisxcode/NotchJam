import AppKit

/// Follows media playing in a browser, such as YouTube, through the helper
/// that asks macOS what is playing.
final class BrowserPlayer {
    enum Browser: String, CaseIterable {
        case chrome = "com.google.Chrome"
        case safari = "com.apple.Safari"

        /// Web apps installed from Chrome have their own longer identifiers.
        init?(bundleID: String) {
            guard let match = Self.allCases.first(where: { bundleID == $0.rawValue || bundleID.hasPrefix($0.rawValue + ".") }) else { return nil }
            self = match
        }
    }

    /// Called on the main queue whenever something changes.
    var onChange: ((Browser, Track, _ isPlaying: Bool) -> Void)?
    var onArtwork: ((NSImage, _ trackID: String) -> Void)?

    /// Called on the main queue when `canControl` may have changed.
    var onControlChange: (() -> Void)?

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
    /// Another app is what macOS considers playing.
    private var isOvershadowed = false
    private var current: (browser: Browser, track: Track, isPlaying: Bool)?
    private var pending: DispatchWorkItem?
    private var fallback: Timer?
    private var artwork: (id: String, image: NSImage)?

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
        self.process = process
        self.input = input
    }

    func stop() {
        process?.terminationHandler = nil
        // The helper leaves once its input closes.
        try? input?.fileHandleForWriting.close()
        process = nil
        fallback?.invalidate()
    }

    /// macOS sends commands to whichever player it considers current, so this
    /// only works while that is the browser.
    var canControl: Bool { process != nil && current != nil && !isOvershadowed }

    func send(_ command: PlayerCommand) {
        guard canControl else { return }
        let letter = command == .toggle ? "t" : (command == .next ? "n" : "p")
        try? input?.fileHandleForWriting.write(contentsOf: Data(letter.utf8))
    }

    /// Tries again a few times, then goes without browser support.
    private func helperEnded() {
        process = nil
        buffer.removeAll()
        browserStopped()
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
        if let data = report.artwork.flatMap({ Data(base64Encoded: $0) }), let image = NSImage(data: data) {
            artwork = (report.artworkID, image)
        }
        guard let browser = Browser(bundleID: report.bundle), !report.title.isEmpty else {
            // macOS only tells about one player at a time, so while another
            // has its attention, go by whether the browser still makes sound.
            isOvershadowed = true
            if current?.isPlaying == true { watchSound() }
            if current != nil { onControlChange?() }
            return
        }
        isOvershadowed = false
        fallback?.invalidate()
        fallback = nil
        let track = Track(id: "\(browser.rawValue)|\(report.title)|\(report.artist)", title: report.title, artist: report.artist)
        let image = report.artworkID.isEmpty || artwork?.id != report.artworkID ? nil : artwork?.image

        // Pages fill in title, artist and thumbnail one after the other, so a
        // new video waits until they have settled. Pausing does not.
        pending?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.current = (browser, track, report.playing != 0)
            self.onChange?(browser, track, report.playing != 0)
            if let image { self.onArtwork?(image, track.id) }
        }
        pending = work
        if current?.track == track { work.perform() } else { DispatchQueue.main.asyncAfter(deadline: .now() + 0.5, execute: work) }
    }

    private func watchSound() {
        guard fallback == nil else { return }
        fallback = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            guard let self, let browser = self.current?.browser else { return }
            if !AudioProcesses.isPlaying(browser.rawValue) { self.browserStopped() }
        }
    }

    private func browserStopped() {
        fallback?.invalidate()
        fallback = nil
        pending?.cancel()
        guard let current, current.isPlaying else { return }
        self.current?.isPlaying = false
        onChange?(current.browser, current.track, false)
    }
}
