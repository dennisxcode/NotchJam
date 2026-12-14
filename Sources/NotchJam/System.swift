import AppKit
import CoreAudio

/// Tells which speakers or headphones are in use.
final class OutputWatcher {
    var onChange: ((_ id: String, _ name: String) -> Void)?

    func start() {
        var address = CoreAudio.address(kAudioHardwarePropertyDefaultOutputDevice)
        AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &address, .main) { [weak self] _, _ in self?.report() }
        report()
    }

    private func report() {
        let system = AudioObjectID(kAudioObjectSystemObject)
        guard let output: AudioObjectID = CoreAudio.value(system, kAudioHardwarePropertyDefaultOutputDevice),
              let id = CoreAudio.string(output, kAudioDevicePropertyDeviceUID) else { return }
        onChange?(id, CoreAudio.string(output, kAudioObjectPropertyName) ?? "This output")
    }
}

/// Tells whether a screen is showing a fullscreen app. Not in Apple's public
/// headers; if it goes missing one day, nothing counts as fullscreen.
enum Fullscreen {
    private typealias Connection = @convention(c) () -> Int32
    private typealias Spaces = @convention(c) (Int32) -> Unmanaged<CFArray>?
    private static let library = UnsafeMutableRawPointer(bitPattern: -2)
    private static let connection = dlsym(library, "CGSMainConnectionID").map { unsafeBitCast($0, to: Connection.self) }
    private static let spaces = dlsym(library, "CGSCopyManagedDisplaySpaces").map { unsafeBitCast($0, to: Spaces.self) }

    static func isOn(_ screen: NSScreen) -> Bool {
        guard let connection, let spaces, let displays = spaces(connection())?.takeRetainedValue() as? [[String: Any]],
              let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID,
              let uuid = CGDisplayCreateUUIDFromDisplayID(number)?.takeRetainedValue() else { return false }
        let id = CFUUIDCreateString(nil, uuid) as String?
        // "Main" stands for all displays when they share their spaces.
        let display = displays.first { ($0["Display Identifier"] as? String) == id } ?? displays.first { ($0["Display Identifier"] as? String) == "Main" }
        return (display?["Current Space"] as? [String: Any])?["type"] as? Int == 4
    }
}

/// Lets NotchJam change the pointer while another app is in front, which
/// macOS otherwise ignores: NotchJam is never the active app. Not in Apple's
/// public headers; if it goes missing, the pointer just stays an arrow.
enum BackgroundCursor {
    private typealias Connection = @convention(c) () -> Int32
    private typealias SetProperty = @convention(c) (Int32, Int32, CFString, CFTypeRef) -> Int32
    private static let library = UnsafeMutableRawPointer(bitPattern: -2)

    static func allow() {
        guard let connection = dlsym(library, "CGSMainConnectionID").map({ unsafeBitCast($0, to: Connection.self) }),
              let set = dlsym(library, "CGSSetConnectionProperty").map({ unsafeBitCast($0, to: SetProperty.self) }) else { return }
        let id = connection()
        _ = set(id, id, "SetsCursorInBackground" as CFString, kCFBooleanTrue)
    }
}
