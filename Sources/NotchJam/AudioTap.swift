import CoreAudio
import Foundation
import NotchJamCore
import os

/// What the views need to draw one frame.
struct AudioSnapshot {
    var clock: BeatClock?
    var isLocked = false
    var levels = [Float](repeating: 0, count: AudioAnalyzer.levelCount)
    var hasHeardSound = false
    /// When audio last arrived, in seconds of host time.
    var updated = 0.0
}

/// Listens to one app's sound with a Core Audio process tap. The audio is
/// analyzed as it arrives and then dropped.
final class AudioTap {
    private let queue = DispatchQueue(label: "NotchJam.Audio", qos: .userInteractive)
    private let shared = OSAllocatedUnfairLock(initialState: AudioSnapshot())
    private let log = Logger(subsystem: "NotchJam", category: "audio")

    // Only touched on `queue`.
    private var bundleID: String?
    private var processes: [AudioObjectID] = []
    private var tap = AudioObjectID(kAudioObjectUnknown)
    private var device = AudioObjectID(kAudioObjectUnknown)
    private var procedure: AudioDeviceIOProcID?
    private var analyzer: AudioAnalyzer?
    private var mono: [Float] = []
    private var latency = 0.0
    private var lastClock: BeatClock?
    private var lastBPM = 0.0
    private var listeners: [(AudioObjectPropertyAddress, AudioObjectPropertyListenerBlock)] = []

    var snapshot: AudioSnapshot { shared.withLock { $0 } }

    static func now() -> Double { Double(AudioConvertHostTimeToNanos(AudioGetCurrentHostTime())) / 1e9 }

    func start(bundleID: String) {
        queue.async { [self] in
            guard self.bundleID != bundleID else { return }
            close()
            self.bundleID = bundleID
            watchForChanges()
            open()
        }
    }

    func stop() {
        queue.async { [self] in
            bundleID = nil
            close()
            for (address, block) in listeners {
                var address = address
                AudioObjectRemovePropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &address, queue, block)
            }
            listeners.removeAll()
        }
    }

    /// Waits for pending work, so that nothing is left behind on quit.
    func stopAndWait() { stop(); queue.sync {} }

    /// The song changed: find its beat from scratch.
    func startNewSong() { queue.async { [self] in analyzer?.reset() } }

    // MARK: - Setup

    private func open() {
        guard let bundleID else { return }
        processes = Self.processes(matching: bundleID)
        // The app has not used audio yet. The process list listener tries again.
        guard !processes.isEmpty else { return }

        let description = CATapDescription(monoMixdownOfProcesses: processes)
        description.name = "NotchJam"
        description.isPrivate = true
        description.muteBehavior = .unmuted
        guard check(AudioHardwareCreateProcessTap(description, &tap), "create tap") else { return close() }

        let output: AudioObjectID = Self.value(AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyDefaultOutputDevice) ?? 0
        guard let outputUID = Self.string(output, kAudioDevicePropertyDeviceUID),
              let format: AudioStreamBasicDescription = Self.value(tap, kAudioTapPropertyFormat), format.mSampleRate > 0 else { return close() }
        let settings: [String: Any] = [
            kAudioAggregateDeviceNameKey: "NotchJam",
            kAudioAggregateDeviceUIDKey: UUID().uuidString,
            kAudioAggregateDeviceMainSubDeviceKey: outputUID,
            kAudioAggregateDeviceIsPrivateKey: true,
            kAudioAggregateDeviceIsStackedKey: false,
            kAudioAggregateDeviceTapAutoStartKey: true,
            kAudioAggregateDeviceSubDeviceListKey: [[kAudioSubDeviceUIDKey: outputUID]],
            kAudioAggregateDeviceTapListKey: [[
                kAudioSubTapDriftCompensationKey: true,
                kAudioSubTapUIDKey: description.uuid.uuidString,
            ]],
        ]
        guard check(AudioHardwareCreateAggregateDevice(settings as CFDictionary, &device), "create device") else { return close() }

        let rate: Double = Self.value(device, kAudioDevicePropertyNominalSampleRate) ?? format.mSampleRate
        analyzer = AudioAnalyzer(sampleRate: rate)
        latency = Self.outputLatency(of: output)
        log.info("Listening to \(bundleID, privacy: .public) at \(rate) Hz, output latency \(self.latency * 1000) ms")

        guard check(AudioDeviceCreateIOProcIDWithBlock(&procedure, device, queue, { [weak self] _, input, time, _, _ in
            self?.receive(input, time: time)
        }), "create callback"), check(AudioDeviceStart(device, procedure), "start") else { return close() }
    }

    private func close() {
        if device != kAudioObjectUnknown {
            if let procedure {
                AudioDeviceStop(device, procedure)
                AudioDeviceDestroyIOProcID(device, procedure)
            }
            AudioHardwareDestroyAggregateDevice(device)
        }
        if tap != kAudioObjectUnknown { AudioHardwareDestroyProcessTap(tap) }
        procedure = nil
        device = AudioObjectID(kAudioObjectUnknown)
        tap = AudioObjectID(kAudioObjectUnknown)
        analyzer = nil
        processes = []
        shared.withLock { $0 = AudioSnapshot(clock: $0.clock) }
    }

    private func watchForChanges() {
        guard listeners.isEmpty else { return }
        func watch(_ selector: AudioObjectPropertySelector, _ changed: @escaping () -> Void) {
            var address = Self.address(selector)
            let block: AudioObjectPropertyListenerBlock = { _, _ in changed() }
            if AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &address, queue, block) == noErr {
                listeners.append((address, block))
            }
        }
        // Headphones plugged in, or another output chosen.
        watch(kAudioHardwarePropertyDefaultOutputDevice) { [weak self] in self?.reopen() }
        // The player started or moved its sound to another process.
        watch(kAudioHardwarePropertyProcessObjectList) { [weak self] in
            guard let self, let bundleID = self.bundleID else { return }
            if Self.processes(matching: bundleID) != self.processes { self.reopen() }
        }
    }

    private func reopen() {
        guard bundleID != nil else { return }
        close()
        open()
    }

    // MARK: - Audio

    private func receive(_ input: UnsafePointer<AudioBufferList>, time: UnsafePointer<AudioTimeStamp>) {
        guard let analyzer else { return }
        // The tap is the last stream: a headset's own microphone may come first.
        let buffers = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: input))
        guard let buffer = buffers.last, let data = buffer.mData else { return }
        let channels = max(1, Int(buffer.mNumberChannels))
        let frames = Int(buffer.mDataByteSize) / MemoryLayout<Float>.size / channels
        let samples = data.assumingMemoryBound(to: Float.self)
        let start = time.pointee.mFlags.contains(.hostTimeValid)
            ? Double(AudioConvertHostTimeToNanos(time.pointee.mHostTime)) / 1e9 : Self.now()

        if channels == 1 {
            analyzer.process(UnsafeBufferPointer(start: samples, count: frames), time: start + latency)
        } else {
            mono.removeAll(keepingCapacity: true)
            for frame in 0..<frames {
                var sum: Float = 0
                for channel in 0..<channels { sum += samples[frame * channels + channel] }
                mono.append(sum / Float(channels))
            }
            mono.withUnsafeBufferPointer { analyzer.process($0, time: start + latency) }
        }

        // Between songs, carry on with the last tempo until the next is found.
        if let clock = analyzer.tracker.clock { lastClock = clock }
        let next = AudioSnapshot(clock: lastClock, isLocked: analyzer.tracker.isLocked, levels: analyzer.levels,
                                 hasHeardSound: analyzer.hasHeardSound, updated: Self.now())
        shared.withLock { $0 = next }
        if next.isLocked, let bpm = next.clock?.bpm, abs(bpm / max(lastBPM, 1) - 1) > 0.02 {
            lastBPM = bpm
            log.info("Beat found: \(bpm, format: .fixed(precision: 1)) BPM, confidence \(analyzer.tracker.confidence, format: .fixed(precision: 1))")
        }
    }

    private func check(_ status: OSStatus, _ step: String) -> Bool {
        if status != noErr { log.error("Could not \(step, privacy: .public): \(status)") }
        return status == noErr
    }

    // MARK: - Core Audio properties

    private static func address(_ selector: AudioObjectPropertySelector,
                                _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }

    private static func value<T>(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector,
                                 _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> T? {
        var address = address(selector, scope)
        var size = UInt32(MemoryLayout<T>.size)
        let pointer = UnsafeMutablePointer<T>.allocate(capacity: 1)
        defer { pointer.deallocate() }
        return AudioObjectGetPropertyData(object, &address, 0, nil, &size, pointer) == noErr ? pointer.pointee : nil
    }

    private static func string(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector) -> String? {
        let text: Unmanaged<CFString>? = value(object, selector) ?? nil
        return text?.takeRetainedValue() as String?
    }

    private static func objects(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector,
                                _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> [AudioObjectID] {
        var address = address(selector, scope)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(object, &address, 0, nil, &size) == noErr, size > 0 else { return [] }
        var list = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        return AudioObjectGetPropertyData(object, &address, 0, nil, &size, &list) == noErr ? list : []
    }

    /// The app and its helpers, such as "com.spotify.client.helper".
    private static func processes(matching bundleID: String) -> [AudioObjectID] {
        objects(AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyProcessObjectList).filter {
            guard let id = string($0, kAudioProcessPropertyBundleID) else { return false }
            return id == bundleID || id.hasPrefix(bundleID + ".")
        }
    }

    /// How long sound takes to leave the speakers or headphones.
    private static func outputLatency(of device: AudioObjectID) -> Double {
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
