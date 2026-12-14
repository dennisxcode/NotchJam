import Foundation
import NotchJamCore
import os

/// Once a day, asks GitHub for the number of the newest release. Nothing
/// else is sent, and nothing is downloaded.
final class UpdateCheck {
    static let releases = URL(string: "https://github.com/dennisxcode/NotchJam/releases/latest")!
    private static let latest = URL(string: "https://api.github.com/repos/dennisxcode/NotchJam/releases/latest")!

    /// Called on the main queue with a newer version's number.
    var onNewer: ((String) -> Void)?
    private let session = URLSession(configuration: .ephemeral)
    private let log = Logger(subsystem: "NotchJam", category: "updates")
    private var timer: Timer?

    static var current: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0" }

    func start() {
        guard timer == nil else { return }
        // Not right at login, when the network may not be up yet.
        DispatchQueue.main.asyncAfter(deadline: .now() + 15) { [weak self] in self?.check() }
        timer = Timer.scheduledTimer(withTimeInterval: 24 * 60 * 60, repeats: true) { [weak self] _ in self?.check() }
        timer?.tolerance = 60 * 60
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    private func check() {
        guard timer != nil else { return }
        var request = URLRequest(url: Self.latest)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        session.dataTask(with: request) { [weak self] data, _, _ in
            struct Release: Decodable { var tag_name: String }
            guard let tag = data.flatMap({ try? JSONDecoder().decode(Release.self, from: $0) })?.tag_name else { return }
            let version = tag.hasPrefix("v") ? String(tag.dropFirst()) : tag
            self?.log.info("Newest release: \(version, privacy: .public)")
            guard Version.isNewer(version, than: Self.current) else { return }
            DispatchQueue.main.async { self?.onNewer?(version) }
        }.resume()
    }
}
