import AppKit
import NotchJamCore
import SwiftUI

/// A layer-backed view that redraws with the display while it is active.
class FrameDrivenView: NSView {
    private var link: CADisplayLink?
    private var lastTime = 0.0
    var isActive = false { didSet { if isActive != oldValue { updateLink() } } }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.masksToBounds = true
    }
    required init?(coder: NSCoder) { fatalError("not used") }

    override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); updateLink() }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    private func updateLink() {
        link?.invalidate()
        link = nil
        guard isActive, window != nil else { return }
        lastTime = 0
        let link = displayLink(target: self, selector: #selector(tick))
        // Faster displays would double the work for no visible gain.
        link.preferredFrameRateRange = CAFrameRateRange(minimum: 30, maximum: 60, preferred: 60)
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    @objc private func tick(_ link: CADisplayLink) {
        let now = AudioTap.now()
        let elapsed = lastTime > 0 ? min(now - lastTime, 0.1) : 0
        lastTime = now
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        // Draw for the moment the frame reaches the screen.
        step(now: now + max(0, link.targetTimestamp - CACurrentMediaTime()), elapsed: elapsed)
        CATransaction.commit()
    }

    func step(now: Double, elapsed: Double) {}
}

/// Bobs the cat so that each nod lands on a beat.
final class CatView: FrameDrivenView {
    var audio: AudioTap?
    var preferences: Preferences?
    var isPlaying = false

    /// Fades out the bottom too, where the clip's flat edge would show.
    var fadesBottom = false { didSet { if fadesBottom != oldValue { updateFade() } } }
    private var position = 0.0
    private var lift = 0.0
    private let picture = CALayer()
    private let fade = CAGradientLayer()
    private var generation = -1
    private var shown: CGImage?

    override init(frame: NSRect) {
        super.init(frame: frame)
        // The picture sits in its own layer, so that it can grow on the beat.
        picture.contentsGravity = .resizeAspect
        layer?.addSublayer(picture)
        // The clip is cropped flat at the top, so let it fade into the notch.
        fade.colors = [NSColor.clear.cgColor, NSColor.black.cgColor, NSColor.black.cgColor, NSColor.clear.cgColor]
        fade.startPoint = CGPoint(x: 0.5, y: 1)
        fade.endPoint = CGPoint(x: 0.5, y: 0)
        updateFade()
    }
    required init?(coder: NSCoder) { fatalError("not used") }

    private func updateFade() {
        fade.locations = [0, 0.14, fadesBottom ? 0.9 : 1, 1]
    }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        fade.frame = bounds
        picture.bounds = bounds
        picture.position = CGPoint(x: bounds.midX, y: bounds.midY)
        if !Clip.shared.isCat { layer?.cornerRadius = min(8, bounds.height * 0.18) }
        CATransaction.commit()
    }

    override func step(now: Double, elapsed: Double) {
        guard let preferences, let snapshot = audio?.snapshot else { return }
        if generation != Clip.shared.generation {
            generation = Clip.shared.generation
            picture.contents = nil
            shown = nil
            layer?.mask = Clip.shared.isCat ? fade : nil
            layer?.cornerRadius = 0
            needsLayout = true
        }
        let before = position
        if isPlaying, let clock = snapshot.clock {
            let speed = preferences.speed.rawValue
            let time = now - preferences.timingOffset / 1000
            let target = clock.beat(at: time) * speed + (preferences.flipsBeat ? 0.5 : 0)
            // Run at the song's tempo and lean towards the beat, so that
            // corrections look like a slightly quicker or slower nod.
            let error = BeatClock.wrap(target - position)
            let rate = speed / clock.period
            position += elapsed * rate * min(max(1 + error * 2.5, 0.4), 1.8)
        } else {
            // Finish the nod, then hold still.
            let rest = position.rounded(.up)
            position = min(rest, position + elapsed * 1.6)
        }
        if position != before || shown == nil, let frame = Clip.shared.frame(atBeat: position), frame !== shown {
            shown = frame
            picture.contents = frame
        }
        pulse(snapshot, elapsed: elapsed, isOn: preferences.dancesHarder && isPlaying)
    }

    /// When the music gets louder, as at a drop, each beat lands a little
    /// harder. Kept small, and left out when motion is reduced.
    private func pulse(_ snapshot: AudioSnapshot, elapsed: Double, isOn: Bool) {
        let wanted = isOn && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
            ? min(max((Double(snapshot.loudnessRise) - 2) / 4, 0), 1) : 0
        lift += (wanted - lift) * (1 - exp(-elapsed * 2.5))
        let sinceBeat = position - position.rounded(.down)
        var scale = 1 + 0.07 * lift * exp(-sinceBeat * 6)
        if scale < 1.002 { scale = 1 }
        guard scale != picture.transform.m11 else { return }
        picture.transform = CATransform3DMakeScale(scale, scale, 1)
    }
}

/// Follows the loudness of the music, low notes on the left, drawn the way
/// the settings say.
final class WaveView: FrameDrivenView {
    var audio: AudioTap?
    var preferences: Preferences?
    var isPlaying = false
    /// With no music to follow, make some up, so that a preview still moves.
    var isDemo = false
    var colors: [NSColor] = [] { didSet { if colors != oldValue { recolor() } } }

    /// Colored left to right, and cut to the wave's shape.
    private let fill = CAGradientLayer()
    private let mask = CALayer()
    /// One per part of the shape, back to front.
    private var parts: [CAShapeLayer] = []
    /// 1 as a beat lands, fading to 0 before the next.
    private var pulse = 0.0
    private var lastSize = CGSize.zero
    private var lastStyle: WaveStyle?

    // Bars: heights that rise with the music and fall back gently.
    private var heights: [CGFloat] = []
    // Dots: thrown up by the music, pulled down by gravity.
    private var bouncers = Bouncers(count: 0)
    // Line: the sound itself.
    private var trace = ScopeTrace()
    private var traces: [[Float]] = []
    private var samples: [Float] = []

    private static let scopeSamples = 3072

    override init(frame: NSRect) {
        super.init(frame: frame)
        fill.startPoint = CGPoint(x: 0, y: 0.5)
        fill.endPoint = CGPoint(x: 1, y: 0.5)
        fill.mask = mask
        layer?.addSublayer(fill)
        recolor()
    }
    required init?(coder: NSCoder) { fatalError("not used") }

    private func recolor() {
        let first = colors.first ?? .white
        fill.colors = [first.cgColor, (colors.last ?? first).cgColor]
    }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for layer in [fill, mask] + parts { layer.frame = bounds }
        lastSize = .zero
        CATransaction.commit()
    }

    private var isLive: Bool {
        guard isPlaying, let snapshot = audio?.snapshot else { return false }
        return AudioTap.now() - snapshot.updated < 0.3
    }

    override func step(now: Double, elapsed: Double) {
        guard let preferences, bounds.width > 1 else { return }
        let style = preferences.waveStyle, count = preferences.waveBars
        let live = isLive
        let previous = pulse
        pulse = beatPulse(now: now, live: live, preferences)
        let beatLanded = pulse > 0.8 && previous < 0.5
        let reshaped = bounds.size != lastSize || style != lastStyle
        lastSize = bounds.size
        lastStyle = style

        let shape: WaveShape
        switch style {
        case .bars:
            if heights.count != count { heights = Array(repeating: 0, count: count) }
            let targets = levels(count: count, now: now, live: live)
            let speeds = preferences.waveMovement.speeds
            var moved = reshaped || abs(pulse - previous) > 0.001
            for index in heights.indices {
                // Jump up with the music, fall back gently.
                let speed = targets[index] > heights[index] ? speeds.rise : speeds.fall
                let next = heights[index] + (targets[index] - heights[index]) * CGFloat(1 - exp(-elapsed * speed))
                if abs(next - heights[index]) > 0.001 { moved = true }
                heights[index] = next
            }
            guard moved else { return }
            // On a beat every bar swells, quiet ones too.
            let swollen = heights.map { min(1, $0 * CGFloat(1 + 0.35 * pulse) + CGFloat(0.12 * pulse)) }
            shape = .bars(swollen, origin: preferences.waveOrigin, size: bounds.size)
        case .dots:
            if bouncers.count != count { bouncers = Bouncers(count: count) }
            let before = bouncers.heights
            // On a beat every dot is thrown about a third of the way up.
            let gravity = preferences.waveMovement.gravity
            bouncers.step(levels: levels(count: count, now: now, live: live).map(Double.init), elapsed: elapsed, gravity: gravity,
                          kick: beatLanded ? Bouncers.kick(reaching: 0.35, gravity: gravity) : 0)
            guard reshaped || bouncers.heights != before || bouncers.trails.contains(where: { $0 > 0.001 }) else { return }
            shape = .dots(heights: bouncers.heights, trails: bouncers.trails, origin: preferences.waveOrigin, size: bounds.size)
        case .line:
            let points = min(max(Int(bounds.width * 1.4), 24), 140)
            let keep = preferences.waveMovement.afterglow
            let heard = live && audio?.waveform(endingAt: now - preferences.timingOffset / 1000, count: Self.scopeSamples,
                                                into: &samples) == true
            if heard || (isDemo && !live) {
                if !heard { demoSound(now: now) }
                traces = trace.add(samples, points: points, keep: keep, elapsed: elapsed)
            } else {
                let wasFlat = traces.allSatisfy { $0.allSatisfy { abs($0) < 0.001 } }
                traces = trace.fade(points: points, keep: keep, elapsed: elapsed)
                guard reshaped || !wasFlat else { return }
            }
            // On a beat the trace jumps and glows brighter.
            let boosted = pulse > 0 ? traces.map { $0.map { $0 * Float(1 + 0.25 * pulse) } } : traces
            shape = .scope(boosted, origin: preferences.waveOrigin, size: bounds.size, glow: Float(pulse))
        }
        show(shape)
    }

    /// Loudness per bar, from the music or made up for the preview.
    private func levels(count: Int, now: Double, live: Bool) -> [CGFloat] {
        if live, let snapshot = audio?.snapshot {
            return AudioAnalyzer.bars(snapshot.levels, count: count).map { CGFloat(min(max($0, 0), 1)) }
        }
        guard isDemo else { return Array(repeating: 0, count: count) }
        // A made-up song at 120 beats a minute: a kick in the low notes, a
        // snare in the middle on every other beat, and some shimmer.
        let beat = now * 2, since = beat - beat.rounded(.down), isBackbeat = Int(beat.rounded(.down)) % 2 == 1
        return (0..<count).map { index in
            let place = Double(index) / Double(max(count - 1, 1))
            let kick = exp(-since * 7) * max(0, 1 - place * 1.6)
            let snare = isBackbeat ? exp(-since * 10) * exp(-pow((place - 0.55) * 3, 2)) : 0
            let shimmer = 0.15 * (sin(now * 9 + Double(index) * 2.1) * 0.5 + 0.5) * place
            return CGFloat(min(0.35 + 0.6 * kick + 0.6 * snare + shimmer, 1))
        }
    }

    /// The same made-up song as sound, for the line in the preview.
    private func demoSound(now: Double) {
        let rate = 48_000.0, count = Self.scopeSamples
        if samples.count != count { samples = [Float](repeating: 0, count: count) }
        for index in 0..<count {
            let t = now - Double(count - index) / rate
            let since = (t * 2).truncatingRemainder(dividingBy: 1) / 2
            let kick = sin(2 * .pi * (50 * since + 70.0 / 30 * (1 - exp(-30 * since)))) * exp(-since * 9)
            let bass = (2 * (t * 55).truncatingRemainder(dividingBy: 1) - 1) * 0.25
            let pad = (sin(2 * .pi * 220 * t) + sin(2 * .pi * 277.2 * t)) * 0.06
            samples[index] = Float(kick * 0.8 + bass + pad)
        }
    }

    private func beatPulse(now: Double, live: Bool, _ preferences: Preferences) -> Double {
        guard preferences.pulsesOnBeat, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return 0 }
        var beat: Double
        if live, let snapshot = audio?.snapshot, snapshot.isLocked, let clock = snapshot.clock {
            beat = clock.beat(at: now - preferences.timingOffset / 1000) * preferences.speed.rawValue
                + (preferences.flipsBeat ? 0.5 : 0)
        } else if isDemo, !live {
            beat = now * 2
        } else {
            return 0
        }
        beat -= beat.rounded(.down)
        let value = exp(-beat * 6)
        return value < 0.01 ? 0 : value
    }

    private func show(_ shape: WaveShape) {
        while parts.count < shape.parts.count {
            let layer = CAShapeLayer()
            layer.frame = bounds
            layer.lineCap = .round
            layer.lineJoin = .round
            mask.addSublayer(layer)
            parts.append(layer)
        }
        for (index, layer) in parts.enumerated() {
            guard index < shape.parts.count else { layer.path = nil; continue }
            let part = shape.parts[index]
            let isLine = part.lineWidth > 0
            layer.opacity = part.opacity
            layer.fillColor = isLine ? nil : NSColor.black.cgColor
            layer.strokeColor = isLine ? NSColor.black.cgColor : nil
            layer.lineWidth = part.lineWidth
            layer.path = part.path
        }
    }
}

struct Cat: NSViewRepresentable {
    var audio: AudioTap
    var preferences: Preferences
    var isPlaying: Bool
    var isVisible: Bool
    var fadesBottom = false

    func makeNSView(context: Context) -> CatView { CatView(frame: .zero) }
    func updateNSView(_ view: CatView, context: Context) {
        view.audio = audio
        view.preferences = preferences
        view.isPlaying = isPlaying
        view.isActive = isVisible
        view.fadesBottom = fadesBottom
    }
}

struct Soundwave: NSViewRepresentable {
    var audio: AudioTap
    var preferences: Preferences
    var colors: [NSColor]
    var isPlaying: Bool
    var isVisible: Bool
    var isDemo = false

    func makeNSView(context: Context) -> WaveView { WaveView(frame: .zero) }
    func updateNSView(_ view: WaveView, context: Context) {
        view.audio = audio
        view.preferences = preferences
        view.isDemo = isDemo
        view.colors = colors
        view.isPlaying = isPlaying
        view.isActive = isVisible
    }
}
