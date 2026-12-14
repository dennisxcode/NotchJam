import AppKit
import OSLog

/// What NotchJam saw recently, for someone to send when something is wrong.
/// Song names are left out.
enum Diagnostics {
    static func report(model: NotchModel, preferences: Preferences, helper: SystemPlayer, following: MediaApp?) -> String {
        let info = ProcessInfo.processInfo
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "?"
        var lines = [
            "NotchJam \(version) (\(build)), macOS \(info.operatingSystemVersionString), \(hardwareModel)",
            "Display: \(model.notch.isReal ? "notch" : "no notch"), \(Int(model.notch.width))×\(Int(model.notch.height))",
            "Listening to: \(preferences.apps.map(\.name).sorted().joined(separator: ", "))",
            "Spotify: \(isRunning(.spotify) ? "running" : "not running"), control \(permission(.spotify))",
            "Now playing helper: \(helper.isRunning ? "running" : "not running"), last said \(helper.lastReport)",
            "Following: \(following?.name ?? "nothing"), playing \(model.isPlaying), music \(model.isMusic), cover shown \(model.artwork != nil), can hear \(!model.cannotHear)",
        ]
        for browser in MediaApp.allCases where browser.isBrowser && preferences.apps.contains(browser) && isRunning(browser) {
            lines.append("\(browser.name): control \(permission(browser))")
        }
        lines.append("--- last 30 minutes ---")
        lines += recentLog()
        return lines.joined(separator: "\n")
    }

    private static func isRunning(_ app: MediaApp) -> Bool {
        !NSRunningApplication.runningApplications(withBundleIdentifier: app.rawValue).isEmpty
    }

    private static func permission(_ app: MediaApp) -> String {
        switch ScriptableApp(bundleID: app.rawValue).permission() {
        case noErr: "allowed"
        case OSStatus(errAEEventNotPermitted): "denied"
        case OSStatus(errAEEventWouldRequireUserConsent): "not asked yet"
        case OSStatus(procNotFound): "unknown (not running)"
        case let status: "error \(status)"
        }
    }

    private static var hardwareModel: String {
        var size = 0
        sysctlbyname("hw.model", nil, &size, nil, 0)
        var model = [CChar](repeating: 0, count: max(size, 1))
        sysctlbyname("hw.model", &model, &size, nil, 0)
        return String(cString: model)
    }

    private static func recentLog() -> [String] {
        guard let store = try? OSLogStore(scope: .currentProcessIdentifier),
              let entries = try? store.getEntries(at: store.position(date: .now.addingTimeInterval(-30 * 60)),
                                                  matching: NSPredicate(format: "subsystem == %@", "NotchJam")) else {
            return ["(the log could not be read)"]
        }
        let time = DateFormatter()
        time.dateFormat = "HH:mm:ss"
        let lines = entries.compactMap { $0 as? OSLogEntryLog }.suffix(300).map {
            "\(time.string(from: $0.date)) [\($0.category)] \($0.composedMessage)"
        }
        return lines.isEmpty ? ["(nothing logged)"] : lines
    }
}
