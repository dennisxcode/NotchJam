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
    /// Decibels louder than the last several seconds.
    var loudnessRise: Float = 0
    /// When audio last arrived, in seconds of host time.
    var updated = 0.0
}

/// Listens to one app's sound with a Core Audio process tap. The audio is
/// analyzed as it arrives and then dropped.
final class AudioTap {
    private let queue = DispatchQueue(label: "NotchJam.Audio", qos: .userInteractive)
    /// Where captures are taken down. Stopping one waits for the audio in
    /// flight, which is delivered on `queue`: stopping on `queue` would wait
    /// for itself forever.
    private let teardown = DispatchQueue(label: "NotchJam.Audio.Teardown", qos: .userInitiated)
    private let shared = OSAllocatedUnfairLock(initialState: AudioSnapshot())
    /// Half a second of sound or so, for drawing the wave itself.
    private let recent = OSAllocatedUnfairLock(initialState: SampleRing(capacity: 32_768))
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
    private var lastProgress = 0.0
    private var watchdog = CaptureWatchdog()
    private var checks: DispatchSourceTimer?
    private var listeners: [(AudioObjectPropertyAddress, AudioObjectPropertyListenerBlock)] = []

    var snapshot: AudioSnapshot { shared.withLock { $0 } }

    /// The sound heard up to `time`, oldest first, into `output`.
    /// - Returns: false while there is not yet enough.
    func waveform(endingAt time: Double, count: Int, into output: inout [Float]) -> Bool {
        recent.withLock { $0.copy(endingAt: time, count: count, into: &output) }
    }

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
            checks?.cancel()
            checks = nil
            close()
            for (address, block) in listeners {
                var address = address
                AudioObjectRemovePropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &address, queue, block)
            }
            listeners.removeAll()
        }
    }

    /// Waits for pending work, so that nothing is left behind on quit.
    func stopAndWait() {
        stop()
        queue.sync {}
        teardown.sync {}
    }

    /// The song changed: find its beat from scratch.
    func startNewSong() {
        shared.withLock { $0.isLocked = false }
        queue.async { [self] in analyzer?.reset() }
    }

    /// The user tapped out the beat: follow that instead.
    func adopt(_ clock: BeatClock) {
        queue.async { [self] in
            analyzer?.tracker.adopt(clock)
            lastClock = clock
            shared.withLock { $0.clock = clock; $0.isLocked = true }
        }
    }

    // MARK: - Setup

    private func open() {
        guard let bundleID else { return }
        watchdog.opened(at: Self.now())
        processes = AudioProcesses.matching(bundleID)
        // The app has not used audio yet. The process list listener tries again.
        guard !processes.isEmpty else { return }

        let description = CATapDescription(monoMixdownOfProcesses: processes)
        description.name = "NotchJam"
        description.isPrivate = true
        description.muteBehavior = .unmuted
        guard check(AudioHardwareCreateProcessTap(description, &tap), "create tap") else { return close() }

        let output: AudioObjectID = CoreAudio.value(AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyDefaultOutputDevice) ?? 0
        guard let outputUID = CoreAudio.string(output, kAudioDevicePropertyDeviceUID),
              let format: AudioStreamBasicDescription = CoreAudio.value(tap, kAudioTapPropertyFormat), format.mSampleRate > 0 else {
            log.error("The output is not ready")
            return close()
        }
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

        let rate: Double = CoreAudio.value(device, kAudioDevicePropertyNominalSampleRate) ?? format.mSampleRate
        analyzer = AudioAnalyzer(sampleRate: rate)
        latency = CoreAudio.outputLatency(of: output)
        log.notice("Listening to \(bundleID, privacy: .public) at \(rate) Hz, output latency \(self.latency * 1000) ms")

        // Audio still in flight from a capture being taken down is dropped.
        let current = device
        guard check(AudioDeviceCreateIOProcIDWithBlock(&procedure, device, queue, { [weak self] _, input, time, _, _ in
            guard let self, self.device == current else { return }
            self.receive(input, time: time)
        }), "create callback"), check(AudioDeviceStart(device, procedure), "start") else { return close() }
    }

    private func close() {
        let device = device, procedure = procedure, tap = tap
        teardown.async {
            if device != kAudioObjectUnknown {
                if let procedure {
                    AudioDeviceStop(device, procedure)
                    AudioDeviceDestroyIOProcID(device, procedure)
                }
                AudioHardwareDestroyAggregateDevice(device)
            }
            if tap != kAudioObjectUnknown { AudioHardwareDestroyProcessTap(tap) }
        }
        self.procedure = nil
        self.device = AudioObjectID(kAudioObjectUnknown)
        self.tap = AudioObjectID(kAudioObjectUnknown)
        analyzer = nil
        processes = []
        shared.withLock { $0 = AudioSnapshot(clock: $0.clock) }
    }

    private func watchForChanges() {
        guard listeners.isEmpty else { return }
        let checks = DispatchSource.makeTimerSource(queue: queue)
        checks.schedule(deadline: .now() + 1, repeating: 1, leeway: .milliseconds(200))
        checks.setEventHandler { [weak self] in self?.checkHealth() }
        checks.resume()
        self.checks = checks
        func watch(_ selector: AudioObjectPropertySelector, _ changed: @escaping () -> Void) {
            var address = CoreAudio.address(selector)
            let block: AudioObjectPropertyListenerBlock = { _, _ in changed() }
            if AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &address, queue, block) == noErr {
                listeners.append((address, block))
            }
        }
        // Headphones plugged in, or another output chosen.
        watch(kAudioHardwarePropertyDefaultOutputDevice) { [weak self] in self?.reopen("the output changed") }
        // The player started or moved its sound to another process.
        watch(kAudioHardwarePropertyProcessObjectList) { [weak self] in
            guard let self, let bundleID = self.bundleID else { return }
            if AudioProcesses.matching(bundleID) != self.processes { self.reopen("the player's processes changed") }
        }
    }

    /// Changing or reconnecting headphones can leave the capture running
    /// without sound, or unable to start, and macOS does not always say so.
    private func checkHealth() {
        guard let bundleID else { return }
        // The list is kept up to date while the capture is open.
        let current = processes.isEmpty ? AudioProcesses.matching(bundleID) : processes
        if device != kAudioObjectUnknown, let analyzer,
           let rate: Double = CoreAudio.value(device, kAudioDevicePropertyNominalSampleRate), rate > 0, rate != analyzer.sampleRate {
            reopen("the sample rate changed")
        } else if let problem = watchdog.check(at: Self.now(), playerIsRunning: AudioProcesses.isPlaying(current)) {
            reopen(problem.rawValue)
        }
    }

    private func reopen(_ reason: String) {
        guard bundleID != nil else { return }
        log.notice("Starting again: \(reason, privacy: .public)")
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
        let count = frames * channels
        watchdog.received(at: Self.now(), isSilent: !(0..<count).contains { samples[$0] != 0 })
        let start = time.pointee.mFlags.contains(.hostTimeValid)
            ? Double(AudioConvertHostTimeToNanos(time.pointee.mHostTime)) / 1e9 : Self.now()

        if channels == 1 {
            let buffer = UnsafeBufferPointer(start: samples, count: frames)
            analyzer.process(buffer, time: start + latency)
            recent.withLock { $0.append(buffer, time: start + latency, sampleRate: analyzer.sampleRate) }
        } else {
            mono.removeAll(keepingCapacity: true)
            for frame in 0..<frames {
                var sum: Float = 0
                for channel in 0..<channels { sum += samples[frame * channels + channel] }
                mono.append(sum / Float(channels))
            }
            mono.withUnsafeBufferPointer { buffer in
                analyzer.process(buffer, time: start + latency)
                recent.withLock { $0.append(buffer, time: start + latency, sampleRate: analyzer.sampleRate) }
            }
        }

        // Between songs, carry on with the last tempo until the next is found.
        if let clock = analyzer.tracker.clock { lastClock = clock }
        let next = AudioSnapshot(clock: lastClock, isLocked: analyzer.tracker.isLocked, levels: analyzer.levels,
                                 hasHeardSound: analyzer.hasHeardSound, loudnessRise: analyzer.loudnessRise, updated: Self.now())
        shared.withLock { $0 = next }
        if !next.isLocked, next.updated - lastProgress > 5 {
            lastProgress = next.updated
            let loudest = next.levels.max() ?? 0
            log.info("Looking for a beat: heard sound \(next.hasHeardSound), level \(loudest, format: .fixed(precision: 2)), confidence \(analyzer.tracker.confidence, format: .fixed(precision: 2)), regularity \(analyzer.tracker.regularity, format: .fixed(precision: 2))")
        }
        if next.isLocked, let bpm = next.clock?.bpm, abs(bpm / max(lastBPM, 1) - 1) > 0.02 {
            lastBPM = bpm
            log.info("Beat found: \(bpm, format: .fixed(precision: 1)) BPM, confidence \(analyzer.tracker.confidence, format: .fixed(precision: 1))")
        }
    }

    private func check(_ status: OSStatus, _ step: String) -> Bool {
        if status != noErr { log.error("Could not \(step, privacy: .public): \(status)") }
        return status == noErr
    }
}
