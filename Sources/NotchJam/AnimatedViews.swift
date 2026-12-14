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

/// Bars that follow the loudness of the music, low notes on the left.
final class WaveView: FrameDrivenView {
    var audio: AudioTap?
    var isPlaying = false
    var colors: [NSColor] = [] { didSet { if colors != oldValue { recolor() } } }

    private var bars: [CALayer] = []
    private var heights = [CGFloat](repeating: 0, count: AudioAnalyzer.levelCount)

    override init(frame: NSRect) {
        super.init(frame: frame)
        bars = heights.map { _ in CALayer() }
        bars.forEach { $0.cornerCurve = .continuous; layer?.addSublayer($0) }
        recolor()
    }
    required init?(coder: NSCoder) { fatalError("not used") }

    private func recolor() {
        let first = colors.first ?? .white, last = colors.last ?? .white
        for (index, bar) in bars.enumerated() {
            let mixed = first.blended(withFraction: CGFloat(index) / CGFloat(bars.count - 1), of: last) ?? first
            bar.backgroundColor = mixed.cgColor
        }
    }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        place()
        CATransaction.commit()
    }

    private func place() {
        let slot = bounds.width / (CGFloat(bars.count) * 1.6 - 0.6)
        for (index, bar) in bars.enumerated() {
            let height = max(slot, bounds.height * heights[index])
            bar.frame = CGRect(x: CGFloat(index) * slot * 1.6, y: (bounds.height - height) / 2, width: slot, height: height)
            bar.cornerRadius = slot / 2
        }
    }

    override func step(now: Double, elapsed: Double) {
        guard let snapshot = audio?.snapshot else { return }
        let live = isPlaying && now - snapshot.updated < 0.3
        var moved = false
        for index in heights.indices {
            let target = live ? CGFloat(min(max(snapshot.levels[index], 0), 1)) : 0
            // Jump up with the music, fall back gently.
            let speed = target > heights[index] ? 28.0 : 9.0
            let next = heights[index] + (target - heights[index]) * CGFloat(1 - exp(-elapsed * speed))
            if abs(next - heights[index]) > 0.001 { moved = true }
            heights[index] = next
        }
        if moved { place() }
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
    var colors: [NSColor]
    var isPlaying: Bool
    var isVisible: Bool

    func makeNSView(context: Context) -> WaveView { WaveView(frame: .zero) }
    func updateNSView(_ view: WaveView, context: Context) {
        view.audio = audio
        view.colors = colors
        view.isPlaying = isPlaying
        view.isActive = isVisible
    }
}
