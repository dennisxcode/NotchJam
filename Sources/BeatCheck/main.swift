// Development tool: runs the beat tracker over Apple Loops, which state their
// own beat count and start on a beat, and reports how close it gets.
// Each drum loop is mixed with two other parts at the same tempo, to sound
// more like a song. Pass --solo to test every loop by itself instead.
// Usage: swift run -c release BeatCheck [--solo] <folder>
import AVFoundation
import NotchJamCore

func beatCount(of url: URL) -> Double? {
    guard let data = try? Data(contentsOf: url, options: .mappedIfSafe),
          let key = data.range(of: Data("beat count\0".utf8)) else { return nil }
    let text = data[key.upperBound...].prefix(8).prefix { $0 != 0 }
    return String(data: text, encoding: .utf8).flatMap(Double.init)
}

func isDrums(_ url: URL) -> Bool {
    guard let data = try? Data(contentsOf: url, options: .mappedIfSafe) else { return false }
    return data.range(of: Data("category\0Drums\0".utf8)) != nil
}

struct Loop { var url: URL, bpm: Double, drums: Bool }

func samples(_ url: URL) -> (mono: [Float], rate: Double)? {
    guard let file = try? AVAudioFile(forReading: url),
          let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length)),
          (try? file.read(into: buffer)) != nil, let channels = buffer.floatChannelData else { return nil }
    let length = Int(buffer.frameLength), count = Int(file.processingFormat.channelCount)
    var mono = [Float](repeating: 0, count: length)
    for c in 0..<count { for i in 0..<length { mono[i] += channels[c][i] / Float(count) } }
    return (mono, file.processingFormat.sampleRate)
}

let arguments = CommandLine.arguments.dropFirst()
let solo = arguments.contains("--solo")
guard let folder = arguments.last(where: { $0 != "--solo" }) else { print("usage: BeatCheck [--solo] <folder>"); exit(1) }
let loops: [Loop] = FileManager.default.enumerator(at: URL(fileURLWithPath: folder), includingPropertiesForKeys: nil)!
    .compactMap { $0 as? URL }.filter { $0.pathExtension == "caf" }.sorted { $0.path < $1.path }
    .compactMap { url in
        guard let beats = beatCount(of: url), beats >= 4, let file = try? AVAudioFile(forReading: url) else { return nil }
        let duration = Double(file.length) / file.processingFormat.sampleRate
        return duration > 3 ? Loop(url: url, bpm: beats * 60 / duration, drums: isDrums(url)) : nil
    }
var tally: [String: Int] = [:]
var tested = 0
var errors: [Double] = [], locks: [Double] = []
var firstRight = 0, firstLocks = 0, entranceRight = 0

for (index, loop) in loops.enumerated() where solo || loop.drums {
    let bpm = loop.bpm, url = loop.url
    guard case (var mono, let rate)? = samples(url) else { continue }
    while Double(mono.count) < 24 * rate { mono += mono }
    if !solo {
        let others = loops.filter { !$0.drums && abs($0.bpm / bpm - 1) < 0.001 }
        guard others.count >= 2 else { continue }
        for pick in [index % others.count, (index + others.count / 2) % others.count] {
            guard let (part, partRate) = samples(others[pick].url), partRate == rate, !part.isEmpty else { continue }
            for i in mono.indices { mono[i] += part[i % part.count] * 0.8 }
        }
    }

    let analyzer = AudioAnalyzer(sampleRate: rate)
    var locked: Double?
    var firstBPM: Double?
    var entranceBPM: Double?
    var offsets: [Double] = []
    mono.withUnsafeBufferPointer { all in
        var i = 0
        while i + 512 <= min(all.count, Int(24 * rate)) {
            let time = Double(i) / rate
            analyzer.process(UnsafeBufferPointer(rebasing: all[i..<i + 512]), time: time)
            if locked == nil, analyzer.tracker.isLocked { locked = time; firstBPM = analyzer.tracker.clock?.bpm }
            // The app shows the dancer no sooner than this after a song starts.
            if entranceBPM == nil, time >= 3.2, analyzer.tracker.isLocked { entranceBPM = analyzer.tracker.clock?.bpm }
            // Compare the prediction with the next true half-beat grid.
            if time > 10, let clock = analyzer.tracker.clock, offsets.count < Int((time - 10) * 4) {
                let trueBeat = time * bpm / 60
                offsets.append(BeatClock.wrap(clock.beat(at: trueBeat.rounded(.up) * 60 / bpm)) * clock.period * 1000)
            }
            i += 512
        }
    }
    tested += 1
    let name = url.deletingPathExtension().lastPathComponent
    guard let locked, let clock = analyzer.tracker.clock else {
        tally["no lock", default: 0] += 1
        print("no lock     \(Int(bpm)) bpm  \(name)"); continue
    }
    let ratio = clock.bpm / bpm
    let spread = offsets.map(abs).sorted(), median = spread.isEmpty ? 0 : spread[spread.count / 2]
    let verdict: String
    if abs(ratio - 1) < 0.02 { verdict = median < 50 ? "on beat" : (median > clock.period * 400 ? "offbeat" : "between") }
    else if abs(ratio - 2) < 0.04 { verdict = "double" }
    else if abs(ratio - 0.5) < 0.01 { verdict = "half" }
    else { verdict = "wrong tempo" }
    if verdict == "on beat" { errors.append(offsets.sorted()[offsets.count / 2]) }
    locks.append(locked)
    // Whether the tempo was already right, or a half or double of it, when
    // the dancer would first appear.
    func isRight(_ found: Double) -> Bool {
        let octaves = abs(log2(found / bpm))
        return abs(octaves - octaves.rounded()) < 0.02 && octaves < 1.1
    }
    if let firstBPM {
        firstLocks += 1
        if isRight(firstBPM) { firstRight += 1 }
    }
    if let entranceBPM, isRight(entranceBPM) { entranceRight += 1 }
    tally[verdict, default: 0] += 1
    print(String(format: "%@ true %.1f got %.1f  error %.0f ms  locked %.1f s  reg %.2f  %@", verdict.padding(toLength: 11, withPad: " ", startingAt: 0), bpm, clock.bpm, median, locked, analyzer.tracker.regularity, name))
}
print("TOTAL \(tested):", tally.sorted { $0.value > $1.value }.map { "\($0.key) \($0.value)" }.joined(separator: ", "))
if firstLocks > 0 { print("right tempo or octave at first lock: \(firstRight), when the dancer can first appear: \(entranceRight), of \(firstLocks)") }
if !errors.isEmpty { print(String(format: "typical timing bias %+.0f ms, median lock %.1f s", errors.sorted()[errors.count / 2], locks.sorted()[locks.count / 2])) }
