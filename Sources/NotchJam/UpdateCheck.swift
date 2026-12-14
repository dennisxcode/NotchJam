import AppKit
import NotchJamCore
import os

/// Once a day, asks GitHub for the newest release. Nothing else is sent. When
/// the user asks, downloads it, puts it in place of this copy and reopens.
final class UpdateCheck: ObservableObject {
    static let releases = URL(string: "https://github.com/dennisxcode/NotchJam/releases/latest")!
    private static let latest = URL(string: "https://api.github.com/repos/dennisxcode/NotchJam/releases/latest")!

    enum State: Equatable {
        case idle, checking, upToDate
        case available(version: String)
        case downloading(version: String)
        case installing(version: String)
        case failed(String)
    }

    @Published private(set) var state = State.idle
    /// Called on the main queue with a newer version's number, or nil.
    var onNewer: ((String?) -> Void)?
    private let session = URLSession(configuration: .ephemeral)
    private let log = Logger(subsystem: "NotchJam", category: "updates")
    private var timer: Timer?
    private var download: URL?

    var isFailed: Bool { if case .failed = state { true } else { false } }

    static var current: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0" }

    func start() {
        guard timer == nil else { return }
        // Not right at login, when the network may not be up yet.
        DispatchQueue.main.asyncAfter(deadline: .now() + 15) { [weak self] in if self?.timer != nil { self?.check() } }
        timer = Timer.scheduledTimer(withTimeInterval: 24 * 60 * 60, repeats: true) { [weak self] _ in self?.check() }
        timer?.tolerance = 60 * 60
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        if case .available = state { state = .idle }
    }

    /// Checks now. `byUser` says so when there is nothing new.
    func check(byUser: Bool = false) {
        switch state {
        case .checking, .downloading, .installing: return
        default: break
        }
        if byUser { state = .checking }
        var request = URLRequest(url: Self.latest)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        session.dataTask(with: request) { [weak self] data, response, error in
            struct Release: Decodable {
                struct Asset: Decodable { var name: String; var browser_download_url: URL }
                var tag_name: String
                var assets: [Asset]
            }
            let release = data.flatMap { try? JSONDecoder().decode(Release.self, from: $0) }
            DispatchQueue.main.async {
                guard let self else { return }
                guard let release else {
                    self.log.notice("Update check failed: \(error?.localizedDescription ?? "status \((response as? HTTPURLResponse)?.statusCode ?? 0)", privacy: .public)")
                    if byUser { self.state = .failed("Couldn't reach GitHub. Try again later.") }
                    return
                }
                let version = release.tag_name.hasPrefix("v") ? String(release.tag_name.dropFirst()) : release.tag_name
                self.log.info("Newest release: \(version, privacy: .public)")
                guard Version.isNewer(version, than: Self.current) else {
                    self.state = byUser ? .upToDate : .idle
                    self.onNewer?(nil)
                    return
                }
                self.download = release.assets.first { $0.name == "NotchJam.zip" }?.browser_download_url
                self.state = .available(version: version)
                self.onNewer?(version)
            }
        }.resume()
    }

    /// Downloads the new version, puts it where this one is and reopens.
    func install() {
        guard case .available(let version) = state else { return }
        guard let download else { return fail("This release has no app to download.", version: version) }
        let app = Bundle.main.bundleURL
        guard FileManager.default.isWritableFile(atPath: app.deletingLastPathComponent().path) else {
            return fail("NotchJam can't write to \(app.deletingLastPathComponent().lastPathComponent). Download it instead.", version: version)
        }
        state = .downloading(version: version)
        session.downloadTask(with: download) { [weak self] file, response, error in
            guard let self else { return }
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            guard let file, status == 200 else {
                return DispatchQueue.main.async { self.fail("The download failed (\(error?.localizedDescription ?? "status \(status)")).", version: version) }
            }
            do {
                let new = try Self.unpack(file, beside: app, version: version)
                DispatchQueue.main.async {
                    self.state = .installing(version: version)
                    do {
                        try Self.replace(app, with: new)
                    } catch {
                        return self.fail("Couldn't replace the app: \(error.localizedDescription)", version: version)
                    }
                    self.log.notice("Installed \(version, privacy: .public), reopening")
                    self.reopen(app, version: version)
                }
            } catch {
                DispatchQueue.main.async { self.fail(error.localizedDescription, version: version) }
            }
        }.resume()
    }

    private func fail(_ message: String, version: String) {
        log.notice("Update to \(version, privacy: .public) failed: \(message, privacy: .public)")
        state = .failed(message)
        // Still on offer, to try again or download by hand.
        DispatchQueue.main.asyncAfter(deadline: .now() + 8) { [weak self] in
            if case .failed = self?.state { self?.state = .available(version: version) }
        }
    }

    struct Problem: LocalizedError {
        var errorDescription: String?
        init(_ text: String) { errorDescription = text }
    }

    /// Unzips the download next to the app, so that the move is on one disk,
    /// and checks that it is NotchJam, the version expected, and intact.
    private static func unpack(_ zip: URL, beside app: URL, version: String) throws -> URL {
        let folder = try FileManager.default.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: app, create: true)
        try run("/usr/bin/ditto", ["-x", "-k", zip.path, folder.path])
        let new = folder.appendingPathComponent("NotchJam.app")
        guard let bundle = Bundle(url: new), bundle.bundleIdentifier == Bundle.main.bundleIdentifier else {
            throw Problem("The download isn't NotchJam.")
        }
        guard bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String == version else {
            throw Problem("The download isn't version \(version).")
        }
        try run("/usr/bin/codesign", ["--verify", "--deep", "--strict", new.path], problem: "The download is damaged.")
        // Downloaded by NotchJam itself, so not quarantined; just in case.
        try? run("/usr/bin/xattr", ["-dr", "com.apple.quarantine", new.path])
        return new
    }

    private static func replace(_ app: URL, with new: URL) throws {
        _ = try FileManager.default.replaceItemAt(app, withItemAt: new, backupItemName: nil, options: [])
    }

    /// Tells the new copy that it may wait for this one to quit, instead of quitting itself.
    static let reopenedArgument = "--updated"

    /// Opens the new copy, then quits. macOS opens it, as its own app: a
    /// process started from here would end with this one.
    private func reopen(_ app: URL, version: String) {
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.createsNewApplicationInstance = true
        configuration.arguments = [Self.reopenedArgument]
        NSWorkspace.shared.openApplication(at: app, configuration: configuration) { [weak self] _, error in
            DispatchQueue.main.async {
                guard let error else { return NSApp.terminate(nil) }
                self?.log.notice("Reopening failed: \(error.localizedDescription, privacy: .public)")
                self?.state = .failed("Version \(version) is installed. Quit and open NotchJam again to use it.")
            }
        }
    }

    private static func run(_ tool: String, _ arguments: [String], problem: String? = nil) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: tool)
        process.arguments = arguments
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { throw Problem(problem ?? "\(URL(fileURLWithPath: tool).lastPathComponent) failed.") }
    }
}
