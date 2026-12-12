import AppKit
import CoreAudio

/// Short ways to read Core Audio properties.
enum CoreAudio {
    static func address(_ selector: AudioObjectPropertySelector,
                                _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }

    static func value<T>(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector,
                                 _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> T? {
        var address = address(selector, scope)
        var size = UInt32(MemoryLayout<T>.size)
        let pointer = UnsafeMutablePointer<T>.allocate(capacity: 1)
        defer { pointer.deallocate() }
        return AudioObjectGetPropertyData(object, &address, 0, nil, &size, pointer) == noErr ? pointer.pointee : nil
    }

    static func string(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector) -> String? {
        let text: Unmanaged<CFString>? = value(object, selector) ?? nil
        return text?.takeRetainedValue() as String?
    }

    static func objects(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector,
                                _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> [AudioObjectID] {
        var address = address(selector, scope)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(object, &address, 0, nil, &size) == noErr, size > 0 else { return [] }
        var list = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        return AudioObjectGetPropertyData(object, &address, 0, nil, &size, &list) == noErr ? list : []
    }

    /// How long sound takes to leave the speakers or headphones.
    static func outputLatency(of device: AudioObjectID) -> Double {
        let scope = kAudioObjectPropertyScopeOutput
        var frames: UInt32 = value(device, kAudioDevicePropertyLatency, scope) ?? 0
        frames += value(device, kAudioDevicePropertySafetyOffset, scope) ?? 0
        frames += value(device, kAudioDevicePropertyBufferFrameSize, scope) ?? 0
        if let stream = objects(device, kAudioDevicePropertyStreams, scope).first {
            frames += value(stream, kAudioStreamPropertyLatency) ?? 0
        }
        let rate: Double = value(device, kAudioDevicePropertyNominalSampleRate) ?? 48_000
        return rate > 0 ? min(Double(frames) / rate, 1) : 0
    }
}

/// Finds the processes that make an app's sound.
enum AudioProcesses {
    /// The app itself and its helpers, such as "com.google.Chrome.helper".
    static func matching(_ bundleID: String) -> [AudioObjectID] {
        CoreAudio.objects(AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyProcessObjectList).filter {
            guard let id = CoreAudio.string($0, kAudioProcessPropertyBundleID) else { return false }
            if id == bundleID || id.hasPrefix(bundleID + ".") { return true }
            // Web pages in Safari, Mail and others all play through processes
            // with this one name. Keep those that belong to the app.
            guard id == "com.apple.WebKit.GPU",
                  let pid: pid_t = CoreAudio.value($0, kAudioProcessPropertyPID) else { return false }
            return owner(of: pid) == bundleID
        }
    }

    static func isPlaying(_ bundleID: String) -> Bool {
        isPlaying(matching(bundleID))
    }

    static func isPlaying(_ processes: [AudioObjectID]) -> Bool {
        processes.contains { (CoreAudio.value($0, kAudioProcessPropertyIsRunningOutput) as UInt32?) == 1 }
    }

    private typealias ResponsibleProcess = @convention(c) (pid_t) -> pid_t
    /// Not in Apple's public headers, so it may be missing one day. Safari
    /// is then not heard, rather than hearing every app's web pages.
    private static let responsibleProcess = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "responsibility_get_pid_responsible_for_pid")
        .map { unsafeBitCast($0, to: ResponsibleProcess.self) }

    private static func owner(of pid: pid_t) -> String? {
        responsibleProcess.flatMap { NSRunningApplication(processIdentifier: $0(pid))?.bundleIdentifier }
    }
}
