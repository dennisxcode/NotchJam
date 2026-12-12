import SwiftUI

/// The notch, plus an optional pocket hanging from its middle. Both flow out
/// of the edge above them with small inverted corners.
struct NotchShape: Shape {
    var width: CGFloat
    var height: CGFloat
    /// Size of the inverted corners along the top of the screen.
    var flare: CGFloat
    var radius: CGFloat
    var pocketWidth: CGFloat
    var pocketHeight: CGFloat

    var animatableData: AnimatablePair<AnimatablePair<CGFloat, CGFloat>, AnimatablePair<AnimatablePair<CGFloat, CGFloat>, AnimatablePair<CGFloat, CGFloat>>> {
        get { .init(.init(width, height), .init(.init(flare, radius), .init(pocketWidth, pocketHeight))) }
        set {
            width = newValue.first.first; height = newValue.first.second
            flare = newValue.second.first.first; radius = newValue.second.first.second
            pocketWidth = newValue.second.second.first; pocketHeight = newValue.second.second.second
        }
    }

    func path(in rect: CGRect) -> Path {
        var path = Path()
        Self.add(to: &path, middle: rect.midX, top: rect.minY, width: width, height: height, flare: max(0, flare), radius: radius)
        let pocket = max(0, pocketHeight)
        if pocket > 0.5 {
            let flare = min(8, pocket / 2)
            Self.add(to: &path, middle: rect.midX, top: rect.minY + height, width: pocketWidth, height: pocket,
                     flare: flare, radius: min(18, pocket / 2))
        }
        return path
    }

    private static func add(to path: inout Path, middle: CGFloat, top: CGFloat, width: CGFloat, height: CGFloat,
                            flare: CGFloat, radius: CGFloat) {
        let left = middle - width / 2, right = middle + width / 2, bottom = top + height
        let radius = max(0, min(radius, height - flare, width / 2))
        path.move(to: CGPoint(x: left - flare, y: top))
        path.addQuadCurve(to: CGPoint(x: left, y: top + flare), control: CGPoint(x: left, y: top))
        path.addLine(to: CGPoint(x: left, y: bottom - radius))
        path.addArc(tangent1End: CGPoint(x: left, y: bottom), tangent2End: CGPoint(x: left + radius, y: bottom), radius: radius)
        path.addLine(to: CGPoint(x: right - radius, y: bottom))
        path.addArc(tangent1End: CGPoint(x: right, y: bottom), tangent2End: CGPoint(x: right, y: bottom - radius), radius: radius)
        path.addLine(to: CGPoint(x: right, y: top + flare))
        path.addQuadCurve(to: CGPoint(x: right + flare, y: top), control: CGPoint(x: right, y: top))
        path.closeSubpath()
    }
}

struct NotchView: View {
    @ObservedObject var model: NotchModel
    @ObservedObject var preferences: Preferences
    let audio: AudioTap
    let openSettings: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var stage: NotchStage { model.stage }
    private var size: CGSize { model.size(for: stage) }
    private var catSize: CGSize {
        let height = stage == .open ? NotchModel.openBody - 4 : preferences.catSize
        return CGSize(width: height * CatClip.aspectRatio, height: height)
    }
    private var pocket: CGFloat { stage == .slim ? preferences.catSize : 0 }
    private var isDetailed: Bool { stage == .announcing || stage == .open }

    private var shape: NotchShape {
        // While hidden it sits just inside the real notch, out of sight.
        NotchShape(width: size.width - (stage == .hidden ? 2 : 0), height: size.height - (stage == .hidden ? 1 : 0),
                   flare: stage == .hidden ? 0 : 6, radius: isDetailed ? 22 : 11,
                   pocketWidth: preferences.catSize * CatClip.aspectRatio, pocketHeight: pocket)
    }

    var body: some View {
        // Every element has one place per stage and moves between them, so
        // the cover itself travels when the notch grows or shrinks.
        GeometryReader { space in
            let middle = space.size.width / 2
            ZStack(alignment: .topLeading) {
                shape.fill(.black)
                artwork.position(artworkCenter(middle))
                titles.position(x: middle - size.width / 2 + 18 + artworkSide + 12 + titleWidth / 2, y: bodyCenter)
                Soundwave(audio: audio, colors: model.colors, isPlaying: model.isPlaying, isVisible: stage == .slim || stage == .announcing)
                    .frame(width: stage == .announcing ? 30 : 22, height: stage == .announcing ? 24 : 16)
                    .opacity(stage == .slim || stage == .announcing ? 1 : 0)
                    .position(waveCenter(middle))
                cat.position(catCenter(middle))
                gear.position(x: middle + size.width / 2 - 20, y: model.notch.height / 2)
            }
            .clipShape(shape)
        }
        .animation(motion, value: stage)
        .animation(motion, value: preferences.catSize)
        .animation(.smooth(duration: 0.3), value: model.artwork)
        .ignoresSafeArea()
    }

    private var motion: Animation {
        reduceMotion ? .smooth(duration: 0.2)
            : (isDetailed ? .spring(duration: 0.45, bounce: 0.18) : .spring(duration: 0.4, bounce: 0))
    }

    // MARK: - Layout

    private var bodyCenter: CGFloat { model.notch.height + (size.height - model.notch.height) / 2 - 3 }
    private var artworkSide: CGFloat {
        switch stage {
        case .open: 70
        case .announcing: 50
        case .slim: model.notch.height - 13
        case .hidden: 14
        }
    }

    private func artworkCenter(_ middle: CGFloat) -> CGPoint {
        if isDetailed { return CGPoint(x: middle - size.width / 2 + 18 + artworkSide / 2, y: bodyCenter) }
        let inset = stage == .slim ? NotchModel.wing / 2 + 1 : -20
        return CGPoint(x: middle - model.notch.width / 2 - inset, y: model.notch.height / 2)
    }

    private func waveCenter(_ middle: CGFloat) -> CGPoint {
        if isDetailed { return CGPoint(x: middle + size.width / 2 - 34, y: bodyCenter) }
        let inset = stage == .slim ? NotchModel.wing / 2 + 1 : -20
        return CGPoint(x: middle + model.notch.width / 2 + inset, y: model.notch.height / 2)
    }

    private func catCenter(_ middle: CGFloat) -> CGPoint {
        switch stage {
        // Mirrored and flush right, so the clip's cropped side meets the edge.
        case .open: CGPoint(x: middle + size.width / 2 - catSize.width / 2, y: size.height - catSize.height / 2)
        case .slim: CGPoint(x: middle, y: model.notch.height + catSize.height / 2)
        // Tucked up behind the notch.
        default: CGPoint(x: middle, y: model.notch.height - catSize.height / 2)
        }
    }

    private var titleWidth: CGFloat {
        let taken = 18 + artworkSide + 12 + (stage == .open ? (NotchModel.openBody - 4) * 0.98 : 62)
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
        .opacity(stage == .hidden || (stage == .open && model.track == nil) ? 0 : 1)
        .accessibilityHidden(true)
    }

    private var titles: some View {
        VStack(alignment: .leading, spacing: 2) {
            if let track = model.track {
                Text(track.title).font(.system(size: 14, weight: .semibold)).foregroundStyle(.white)
                Text(track.artist).font(.system(size: 12)).foregroundStyle(.white.opacity(0.65))
            } else {
                Text("Nothing playing").font(.system(size: 14, weight: .medium)).foregroundStyle(.white.opacity(0.65))
            }
            if stage == .open, model.cannotHear {
                Text("Can't hear the music. See settings.").font(.system(size: 11)).foregroundStyle(.orange)
            }
        }
        .lineLimit(1)
        .truncationMode(.tail)
        .frame(width: titleWidth, alignment: .leading)
        .contentTransition(.identity)
        .opacity(isDetailed ? 1 : 0)
        // Gone before the notch closes over it, back once there is room.
        .animation(isDetailed ? .easeOut(duration: 0.2).delay(0.12) : .easeOut(duration: 0.08), value: isDetailed)
    }

    private var cat: some View {
        Cat(audio: audio, preferences: preferences, isPlaying: model.isPlaying, isVisible: stage == .slim || stage == .open)
            .frame(width: catSize.width, height: catSize.height)
            .scaleEffect(x: stage == .open ? -1 : 1)
            .opacity(stage == .slim || stage == .open ? 1 : 0)
            .accessibilityLabel("Dancing cat")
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
