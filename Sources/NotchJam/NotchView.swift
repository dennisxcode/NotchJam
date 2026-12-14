import NotchJamCore
import SwiftUI

/// A notch that flows out of the top of the screen with small inverted corners.
struct NotchShape: Shape {
    var width: CGFloat
    var height: CGFloat
    /// Size of the inverted corners.
    var flare: CGFloat
    var radius: CGFloat

    var animatableData: AnimatablePair<AnimatablePair<CGFloat, CGFloat>, AnimatablePair<CGFloat, CGFloat>> {
        get { .init(.init(width, height), .init(flare, radius)) }
        set {
            width = newValue.first.first; height = newValue.first.second
            flare = newValue.second.first; radius = newValue.second.second
        }
    }

    func path(in rect: CGRect) -> Path {
        let left = rect.midX - width / 2, right = rect.midX + width / 2
        let top = rect.minY, bottom = rect.minY + height
        let flare = max(0, flare), radius = max(0, min(radius, height - flare, width / 2))
        var path = Path()
        path.move(to: CGPoint(x: left - flare, y: top))
        path.addQuadCurve(to: CGPoint(x: left, y: top + flare), control: CGPoint(x: left, y: top))
        path.addLine(to: CGPoint(x: left, y: bottom - radius))
        path.addArc(tangent1End: CGPoint(x: left, y: bottom), tangent2End: CGPoint(x: left + radius, y: bottom), radius: radius)
        path.addLine(to: CGPoint(x: right - radius, y: bottom))
        path.addArc(tangent1End: CGPoint(x: right, y: bottom), tangent2End: CGPoint(x: right, y: bottom - radius), radius: radius)
        path.addLine(to: CGPoint(x: right, y: top + flare))
        path.addQuadCurve(to: CGPoint(x: right + flare, y: top), control: CGPoint(x: right, y: top))
        path.closeSubpath()
        return path
    }
}

struct NotchView: View {
    @ObservedObject var model: NotchModel
    @ObservedObject var preferences: Preferences
    @ObservedObject var clip = Clip.shared
    let audio: AudioTap
    let send: (PlayerCommand) -> Void
    let openPlayer: () -> Void
    let tapped: () -> Void
    let openSettings: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isPressing = false

    private var stage: NotchStage { model.stage }
    private var size: CGSize { model.size(for: stage, preferences: preferences) }
    private var catSize: CGSize {
        let height = stage == .open ? model.catHeight(preferences) : model.notch.height
        guard !clip.isCat else { return CGSize(width: height * clip.aspectRatio, height: height) }
        // Other clips keep clear of the edges, and may have any shape.
        let room = stage == .open ? CGSize(width: isCatOnly ? size.width - 32 : 140, height: height - 16)
            : CGSize(width: NotchModel.wing - 10, height: height - 10)
        let scale = min(room.width / clip.aspectRatio, room.height)
        return CGSize(width: scale * clip.aspectRatio, height: scale)
    }
    /// The cat's clip is cropped flat on one side. That side goes to the
    /// right edge, or behind the camera when there is one.
    private var isMirrored: Bool { clip.isCat && (stage == .open || !model.notch.isReal) }
    /// Until the beat is found the soundwave stands in, so that the cat is
    /// never seen frozen while music plays.
    private var catIsOut: Bool { (stage == .open && (model.showsCat || (!model.isPlaying && (model.isMusic || model.track == nil)))) || (stage == .slim && model.showsCat) }
    private var waveIsOut: Bool { stage != .hidden && !catIsOut }
    private var isCatOnly: Bool { stage == .open && preferences.contents == .cat }
    private var isSideways: Bool { stage == .announcing && preferences.announcement == .sideways }
    private var isDetailed: Bool { stage == .open || (stage == .announcing && !isSideways) }

    private var shape: NotchShape {
        // While hidden it sits just inside the real notch, out of sight.
        NotchShape(width: size.width - (stage == .hidden ? 2 : 0), height: size.height - (stage == .hidden ? 1 : 0),
                   flare: stage == .hidden ? 0 : 6, radius: isDetailed ? 22 : 11)
    }

    var body: some View {
        // Every element has one place per stage and moves between them, so
        // the cover itself travels when the notch grows or shrinks.
        GeometryReader { space in
            let middle = space.size.width / 2
            ZStack(alignment: .topLeading) {
                // Without a real notch there is nothing to see while hidden.
                shape.fill(.black).opacity(stage == .hidden && !model.notch.isReal ? 0 : 1)
                Button(action: openPlayer) { artwork }.buttonStyle(.plain)
                    .allowsHitTesting(stage == .open && !isCatOnly && model.track != nil)
                    .accessibilityLabel("Open player")
                    .accessibilityHidden(stage != .open || isCatOnly || model.track == nil)
                    .position(artworkCenter(middle))
                titles.position(x: middle - size.width / 2 + titleInset + titleWidth / 2, y: bodyCenter)
                sidewaysTitles(middle)
                Soundwave(audio: audio, colors: model.colors, isPlaying: model.isPlaying, isVisible: waveIsOut)
                    .frame(width: isDetailed ? 30 : 22, height: isDetailed ? 24 : 16)
                    .opacity(waveIsOut ? 1 : 0)
                    .position(waveCenter(middle))
                cat.position(catCenter(middle))
                hint(middle)
                gear.position(x: middle + size.width / 2 - 20, y: model.notch.height / 2)
            }
            .clipShape(shape)
        }
        .animation(motion, value: stage)
        .animation(motion, value: preferences.catSize)
        .animation(motion, value: preferences.contents)
        .animation(motion, value: clip.aspectRatio)
        .animation(reduceMotion ? .smooth(duration: 0.2) : .spring(duration: 0.5, bounce: 0.15), value: model.showsCat)
        .animation(.smooth(duration: 0.3), value: model.artwork)
        .ignoresSafeArea()
    }

    private var motion: Animation {
        reduceMotion ? .smooth(duration: 0.2)
            : (isDetailed ? .spring(duration: 0.45, bounce: 0.18) : .spring(duration: 0.4, bounce: 0))
    }

    // MARK: - Layout

    /// The middle of the open notch's body, above the tapping hint.
    private var bodyCenter: CGFloat {
        let bottom = size.height - (stage == .open ? NotchModel.hintHeight : 0)
        return model.notch.height + (bottom - model.notch.height) / 2 - 3
    }
    private var artworkSide: CGFloat {
        switch stage {
        case .open: 70
        case .announcing where !isSideways: 50
        // A menu bar without a notch is thinner, so leave less of a margin.
        case .slim, .announcing: max(model.notch.height - 13, model.notch.height * 0.7)
        case .hidden: 14
        }
    }

    private func artworkCenter(_ middle: CGFloat) -> CGPoint {
        if isDetailed { return CGPoint(x: middle - size.width / 2 + 18 + artworkSide / 2, y: bodyCenter) }
        let x = stage == .hidden ? middle - model.notch.width / 2 + 20 : middle - size.width / 2 + 22
        return CGPoint(x: x, y: model.notch.height / 2)
    }

    private func waveCenter(_ middle: CGFloat) -> CGPoint {
        if isDetailed { return CGPoint(x: middle + size.width / 2 - 34, y: bodyCenter) }
        let x = stage == .hidden ? middle + model.notch.width / 2 - 20 : middle + size.width / 2 - 22
        return CGPoint(x: x, y: model.notch.height / 2)
    }

    private func catCenter(_ middle: CGFloat) -> CGPoint {
        if !clip.isCat, stage == .open {
            return CGPoint(x: isCatOnly ? middle : middle + size.width / 2 - 16 - catSize.width / 2, y: bodyCenter)
        }
        if !clip.isCat || !model.notch.isReal, stage == .slim {
            return clip.isCat ? CGPoint(x: middle + size.width / 2 - catSize.width / 2, y: catSize.height / 2) : waveCenter(middle)
        }
        return switch stage {
        // Mirrored and flush right, so the clip's cropped side meets the edge.
        case .open: CGPoint(x: middle + size.width / 2 - catSize.width / 2, y: size.height - NotchModel.hintHeight - catSize.height / 2)
        // Leaning out from behind the real notch, which hides the cropped side.
        case .slim where model.showsCat: CGPoint(x: middle + model.notch.width / 2 + catSize.width / 2, y: catSize.height / 2)
        default: CGPoint(x: middle + model.notch.width / 2 - catSize.width / 2, y: catSize.height / 2)
        }
    }

    /// Next to the cover, or at the edge when there is none.
    private var titleInset: CGFloat { model.track == nil ? 22 : 18 + artworkSide + 12 }
    private var titleWidth: CGFloat {
        let taken = titleInset + (stage == .open ? (clip.isCat ? preferences.catSize * 0.98 : catSize.width + 28) : 62)
        return max(60, size.width - taken)
    }

    // MARK: - Parts

    private var artwork: some View {
        Group {
            if let image = model.artwork {
                Image(nsImage: image).resizable().aspectRatio(contentMode: .fill)
            } else {
                ZStack {
                    Color.white.opacity(0.12)
                    Image(systemName: "music.note").resizable().scaledToFit().foregroundStyle(.white.opacity(0.6)).padding(artworkSide * 0.25)
                }
            }
        }
        .frame(width: artworkSide, height: artworkSide)
        .clipShape(RoundedRectangle(cornerRadius: artworkSide * 0.22, style: .continuous))
        .opacity(stage == .hidden || isCatOnly || (stage == .open && model.track == nil) ? 0 : 1)
    }

    private var titles: some View {
        VStack(alignment: .leading, spacing: 2) {
            if let track = model.track {
                Text(track.title).font(.system(size: 14, weight: .semibold)).foregroundStyle(.white)
                if !track.artist.isEmpty { Text(track.artist).font(.system(size: 12)).foregroundStyle(.white.opacity(0.65)) }
            } else {
                Text("Nothing playing").font(.system(size: 14, weight: .medium)).foregroundStyle(.white.opacity(0.65))
            }
            if stage == .open, model.cannotHear {
                Text("Can't hear the music. See settings.").font(.system(size: 11)).foregroundStyle(.orange)
            } else if stage == .open, model.track != nil, preferences.contents == .controls {
                controls
            }
        }
        .lineLimit(1)
        .truncationMode(.tail)
        .frame(width: titleWidth, alignment: .leading)
        .contentTransition(.identity)
        .opacity(isDetailed && !isCatOnly ? 1 : 0)
        .allowsHitTesting(stage == .open && !isCatOnly)
        // Gone before the notch closes over it, back once there is room.
        .animation(isDetailed ? .easeOut(duration: 0.2).delay(0.12) : .easeOut(duration: 0.08), value: isDetailed)
    }

    private var controls: some View {
        HStack(spacing: 6) {
            control("backward.fill", "Previous", .previous, size: 13)
            control(model.isPlaying ? "pause.fill" : "play.fill", model.isPlaying ? "Pause" : "Play", .toggle, size: 18)
            control("forward.fill", "Next", .next, size: 13)
        }
        .padding(.leading, -8)
        .padding(.top, 2)
        .disabled(!model.canControl)
        .opacity(model.canControl ? 1 : 0.35)
    }

    private func control(_ symbol: String, _ label: String, _ command: PlayerCommand, size: CGFloat) -> some View {
        Button { send(command) } label: {
            Image(systemName: symbol).font(.system(size: size)).foregroundStyle(.white)
                .contentTransition(.symbolEffect(.replace))
                .frame(width: 32, height: 26).contentShape(Rectangle())
        }
        .buttonStyle(ControlStyle())
        .accessibilityLabel(label)
    }

    /// Title left of the camera, artist right of it.
    private func sidewaysTitles(_ middle: CGFloat) -> some View {
        let wing = (size.width - model.notch.width) / 2
        let width = max(0, wing - NotchModel.sidewaysInset - 8)
        let center = model.notch.width / 2 + 8 + width / 2
        return Group {
            Text(model.track?.title ?? "").foregroundStyle(.white)
                .frame(width: width, alignment: .leading)
                .position(x: middle - center, y: model.notch.height / 2)
            Text(model.track?.artist ?? "").foregroundStyle(.white.opacity(0.65))
                .frame(width: width, alignment: .trailing)
                .position(x: middle + center, y: model.notch.height / 2)
        }
        .font(Font(NotchModel.sidewaysFont))
        .lineLimit(1)
        .contentTransition(.identity)
        .opacity(isSideways ? 1 : 0)
        .animation(isSideways ? .easeOut(duration: 0.2).delay(0.12) : .easeOut(duration: 0.08), value: isSideways)
    }

    private var cat: some View {
        Cat(audio: audio, preferences: preferences, isPlaying: model.isPlaying, isVisible: catIsOut, fadesBottom: stage == .open)
            .frame(width: catSize.width, height: catSize.height)
            .scaleEffect(x: isMirrored ? -1 : 1)
            .opacity(catIsOut ? 1 : 0)
            // Tap along to the beat to set it. Counted on press, not release,
            // so that the taps land where the user meant them.
            .overlay { Color.clear.contentShape(Rectangle()).gesture(tapGesture) }
            .allowsHitTesting(canTap)
            .accessibilityLabel(clip.builtIn.map { "Dancing " + $0.rawValue } ?? "Dancing clip")
    }

    private var canTap: Bool { stage == .open && catIsOut && model.isPlaying && model.isMusic && !model.cannotHear }

    private var tapGesture: some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { _ in if !isPressing { isPressing = true; tapped() } }
            .onEnded { _ in isPressing = false }
    }

    /// Under the dancer: a conductor's baton beating time, and how to set
    /// the beat by tapping.
    private func hint(_ middle: CGFloat) -> some View {
        let width: CGFloat = 180
        let x = min(catCenter(middle).x, middle + size.width / 2 - 14 - width / 2)
        let text: String, color: Color
        switch model.tapState {
        case .idle: (text, color) = (preferences.usesShortcut ? "Off beat? Tap \(TapTempo.needed)× here or \(HotKey.tap.label)"
                                     : "Off beat? Tap \(TapTempo.needed)× in time", .white.opacity(0.5))
        case .counting(let count): (text, color) = ("\(count) of \(TapTempo.needed)…", .white.opacity(0.85))
        case .uneven: (text, color) = ("Keep tapping, evenly", .orange)
        case .synced: (text, color) = ("In step!", .green)
        }
        return HStack(spacing: 4) {
            Baton(audio: audio, preferences: preferences, isActive: canTap && !reduceMotion, color: color)
                .frame(width: 12, height: 12)
            Text(text).font(.system(size: 10, weight: .medium)).foregroundStyle(color)
                .contentTransition(.numericText())
                .animation(.smooth(duration: 0.2), value: model.tapState)
        }
        .lineLimit(1)
        .frame(width: width)
        .contentShape(Rectangle())
        .gesture(tapGesture)
        .position(x: x, y: size.height - NotchModel.hintHeight / 2 - 4)
        .opacity(canTap ? 1 : 0)
        .allowsHitTesting(canTap)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(text)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { tapped() }
        // Gone before the notch closes over it, back once there is room.
        .animation(canTap ? .easeOut(duration: 0.2).delay(0.12) : .easeOut(duration: 0.08), value: canTap)
    }

    private var gear: some View {
        Button(action: openSettings) {
            Image(systemName: "gearshape.fill").font(.system(size: 13)).foregroundStyle(.white.opacity(0.7))
                .frame(width: 28, height: 28).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Settings")
        .opacity(stage == .open ? 1 : 0)
        .allowsHitTesting(stage == .open)
    }
}

/// Shrinks a little while pressed.
private struct ControlStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.6 : 1)
            .scaleEffect(configuration.isPressed ? 0.88 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

/// A conductor's baton that comes down on every beat.
private struct Baton: View {
    let audio: AudioTap
    let preferences: Preferences
    let isActive: Bool
    let color: Color

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: !isActive)) { _ in
            let lift = isActive ? self.lift : 0.5
            Canvas { context, size in
                // Held at the bottom left, pointing up and to the right.
                context.translateBy(x: size.width * 0.2, y: size.height * 0.85)
                context.rotate(by: .degrees(18 - 40 * lift))
                var stick = Path()
                stick.move(to: .zero)
                stick.addLine(to: CGPoint(x: size.width * 0.75, y: -size.height * 0.75))
                context.stroke(stick, with: .color(color), style: StrokeStyle(lineWidth: 1.3, lineCap: .round))
                context.fill(Path(ellipseIn: CGRect(x: -2, y: -2, width: 4, height: 4)), with: .color(color))
            }
        }
    }

    /// 0 when a beat lands, 1 halfway to the next.
    private var lift: Double {
        let snapshot = audio.snapshot
        guard snapshot.isLocked, let clock = snapshot.clock else { return 0.5 }
        let beat = clock.beat(at: AudioTap.now() - preferences.timingOffset / 1000) * preferences.speed.rawValue
            + (preferences.flipsBeat ? 0.5 : 0)
        return pow(sin(.pi * (beat - beat.rounded(.down))), 0.7)
    }
}
