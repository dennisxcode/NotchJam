// Draws NotchJam's blob, frog and speaker as PNG frames. Frame 0 is a beat;
// each loop lasts two beats. Usage, from the project folder:
//   swiftc -O Tools/draw-dancers.swift -o /tmp/draw-dancers && /tmp/draw-dancers /tmp/dancers
//   for d in Blob Frog Speaker; do for f in /tmp/dancers/$d/*.png; do
//     cwebp -quiet -q 90 -alpha_q 100 "$f" -o Resources/$d/$(basename "$f" .png).webp; done; done
// They are shown small and over black, so shapes are bold and colours bright,
// with soft light from the top left.
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

let size = 288, frames = 48
let space = CGColorSpace(name: CGColorSpace.sRGB)!
let ink: UInt32 = 0x1B1530

func color(_ hex: UInt32, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: alpha)
}

func save(_ context: CGContext, _ path: String) {
    let destination = CGImageDestinationCreateWithURL(URL(fileURLWithPath: path) as CFURL, UTType.png.identifier as CFString, 1, nil)!
    CGImageDestinationAddImage(destination, context.makeImage()!, nil)
    CGImageDestinationFinalize(destination)
}

func canvas() -> CGContext {
    let c = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    // Draw with y pointing down, like a picture.
    c.translateBy(x: 0, y: CGFloat(size))
    c.scaleBy(x: 1, y: -1)
    c.setShouldAntialias(true)
    c.interpolationQuality = .high
    return c
}

// MARK: - Shading

func linear(_ c: CGContext, _ path: CGPath, _ stops: [(CGFloat, UInt32)], from: CGPoint, to: CGPoint) {
    c.saveGState()
    c.addPath(path); c.clip()
    let gradient = CGGradient(colorsSpace: space, colors: stops.map { color($0.1) } as CFArray, locations: stops.map(\.0))!
    c.drawLinearGradient(gradient, start: from, end: to, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    c.restoreGState()
}

func radial(_ c: CGContext, _ path: CGPath, _ stops: [(CGFloat, CGColor)], center: CGPoint, radius: CGFloat) {
    c.saveGState()
    c.addPath(path); c.clip()
    let gradient = CGGradient(colorsSpace: space, colors: stops.map(\.1) as CFArray, locations: stops.map(\.0))!
    c.drawRadialGradient(gradient, startCenter: center, startRadius: 0, endCenter: center, endRadius: radius, options: [.drawsAfterEndLocation])
    c.restoreGState()
}

/// Shade inside the edge of a shape, as if light came from `offset`'s opposite side.
func innerShadow(_ c: CGContext, _ path: CGPath, offset: CGSize, blur: CGFloat, _ shade: CGColor) {
    c.saveGState()
    c.addPath(path); c.clip()
    let outside = CGMutablePath()
    outside.addRect(path.boundingBox.insetBy(dx: -200, dy: -200))
    outside.addPath(path)
    c.setShadow(offset: offset, blur: blur, color: shade)
    c.setFillColor(color(0, 1))
    c.addPath(outside)
    c.fillPath(using: .evenOdd)
    c.restoreGState()
}

/// A soft white gleam, strongest in its middle.
func gleam(_ c: CGContext, _ rect: CGRect, _ alpha: CGFloat, clip: CGPath? = nil) {
    c.saveGState()
    if let clip { c.addPath(clip); c.clip() }
    c.addEllipse(in: rect); c.clip()
    let g = CGGradient(colorsSpace: space, colors: [color(0xFFFFFF, alpha), color(0xFFFFFF, 0)] as CFArray, locations: [0, 1])!
    c.drawRadialGradient(g, startCenter: CGPoint(x: rect.midX, y: rect.midY), startRadius: 0,
                         endCenter: CGPoint(x: rect.midX, y: rect.midY), endRadius: max(rect.width, rect.height) / 2, options: [])
    c.restoreGState()
}

/// The soft shadow under a dancer, smaller and fainter the higher it is.
func groundShadow(_ c: CGContext, x: CGFloat, y: CGFloat, width: CGFloat, height lift: CGFloat) {
    let fade = max(0.25, 1 - lift / 80)
    let w = width * (0.6 + 0.4 * fade)
    gleamDark(c, CGRect(x: x - w / 2, y: y - 9, width: w, height: 18), 0.55 * fade)
}

func gleamDark(_ c: CGContext, _ rect: CGRect, _ alpha: CGFloat) {
    c.saveGState()
    c.translateBy(x: rect.midX, y: rect.midY)
    c.scaleBy(x: 1, y: rect.height / rect.width)
    let g = CGGradient(colorsSpace: space, colors: [color(0x000000, alpha), color(0x000000, 0)] as CFArray, locations: [0, 1])!
    c.drawRadialGradient(g, startCenter: .zero, startRadius: 0, endCenter: .zero, endRadius: rect.width / 2, options: [])
    c.restoreGState()
}

func circle(_ c: CGContext, _ x: CGFloat, _ y: CGFloat, _ r: CGFloat, _ fill: CGColor) {
    c.setFillColor(fill)
    c.fillEllipse(in: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2))
}

func ellipse(_ x: CGFloat, _ y: CGFloat, _ rx: CGFloat, _ ry: CGFloat) -> CGPath {
    CGPath(ellipseIn: CGRect(x: x - rx, y: y - ry, width: rx * 2, height: ry * 2), transform: nil)
}

/// A glossy cartoon eye looking toward `look` (-1…1 each way). Closed is a
/// happy arc, for blinks and big moments.
func eye(_ c: CGContext, _ x: CGFloat, _ y: CGFloat, _ r: CGFloat, look: CGPoint, closed: Bool = false, iris: UInt32? = nil) {
    if closed {
        c.setStrokeColor(color(ink)); c.setLineWidth(r * 0.36); c.setLineCap(.round)
        c.addArc(center: CGPoint(x: x, y: y + r * 0.35), radius: r * 0.62, startAngle: .pi * 1.15, endAngle: .pi * 1.85, clockwise: false)
        c.strokePath()
        return
    }
    let white = ellipse(x, y, r, r * 1.06)
    radial(c, white, [(0, color(0xFFFFFF)), (0.75, color(0xF4F1FF)), (1, color(0xD9D3EE))], center: CGPoint(x: x - r * 0.3, y: y - r * 0.35), radius: r * 1.5)
    let px = x + look.x * r * 0.3, py = y + look.y * r * 0.28
    if let iris {
        let ring = ellipse(px, py, r * 0.62, r * 0.66)
        radial(c, ring, [(0, color(iris)), (1, color(iris, 1))], center: CGPoint(x: px, y: py + r * 0.3), radius: r * 0.7)
        circle(c, px, py, r * 0.36, color(ink))
    } else {
        let pupil = ellipse(px, py, r * 0.52, r * 0.58)
        radial(c, pupil, [(0, color(0x3A2F63)), (1, color(ink))], center: CGPoint(x: px, y: py + r * 0.25), radius: r * 0.6)
    }
    circle(c, px - r * 0.2, py - r * 0.24, r * 0.2, color(0xFFFFFF))
    circle(c, px + r * 0.2, py + r * 0.2, r * 0.09, color(0xFFFFFF, 0.9))
}

/// Beat position in the loop: t runs from 0 on one beat to 1 on the next.
func beatPhase(_ frame: Int) -> (t: Double, loop: Double, second: Bool) {
    let loop = Double(frame) / Double(frames)
    let beats = loop * 2
    return (beats - beats.rounded(.down), loop, beats >= 1)
}

/// Height of a hop: 0 on the beat, 1 at the top, quick off the ground and
/// slower at the top, like something thrown.
func hop(_ t: Double) -> Double { sin(.pi * t) }

/// A wobble that starts on landing and dies away.
func jiggle(_ t: Double, rate: Double = 3, decay: Double = 6) -> Double { exp(-t * decay) * cos(2 * .pi * rate * t) }

// MARK: - Blob

/// A jelly that bounces, flattening and wobbling as it lands.
func blob(_ frame: Int) -> CGContext {
    let c = canvas()
    let (t, loop, second) = beatPhase(frame)
    let up = hop(t)
    let ground: CGFloat = 262
    let lift = CGFloat(up) * 40
    let wobble = jiggle(t, rate: 2.5, decay: 5)
    // Wide on landing, tall in the air.
    let sx = 1 + 0.1 * wobble - 0.05 * up, sy = 1 - 0.1 * wobble + 0.07 * up
    let lean = sin(2 * .pi * loop) * 0.07
    groundShadow(c, x: 144, y: ground + 2, width: 200, height: lift)

    c.saveGState()
    c.translateBy(x: 144, y: ground - lift)
    c.rotate(by: CGFloat(lean))
    c.scaleBy(x: CGFloat(sx), y: CGFloat(sy))
    // Body: a soft dome, its bottom at the origin, with a ripple that runs round it.
    let body = CGMutablePath()
    let n = 120
    for i in 0...n {
        let a = Double(i) / Double(n) * 2 * .pi
        let ripple = 1 + 0.025 * wobble * sin(a * 3 + t * 9)
        // Flatter underneath, rounder on top.
        let rx = 100.0 * ripple, ry = (sin(a) > 0 ? 62.0 : 92.0) * ripple
        let p = CGPoint(x: cos(a) * rx, y: -70 + sin(a) * ry)
        if i == 0 { body.move(to: p) } else { body.addLine(to: p) }
    }
    body.closeSubpath()
    // Arms, behind the body: one waves up on each beat, the other on the next.
    for side in [-1.0, 1.0] {
        let mine = (side < 0) != second
        let wave = mine ? up : 0.15 * up
        let angle = side * (0.35 + 1.0 * wave) // radians from straight out
        let shoulder = CGPoint(x: side * 80, y: -78)
        let hand = CGPoint(x: shoulder.x + side * 34 * cos(angle), y: shoulder.y - 38 * sin(abs(angle)) + 10)
        c.setLineCap(.round)
        c.setStrokeColor(color(0xFF8A5C)); c.setLineWidth(26)
        c.move(to: shoulder); c.addQuadCurve(to: hand, control: CGPoint(x: (shoulder.x + hand.x) / 2, y: max(shoulder.y, hand.y) + 6)); c.strokePath()
        circle(c, hand.x, hand.y, 15, color(0xFF9A66))
        gleam(c, CGRect(x: hand.x - 12, y: hand.y - 14, width: 14, height: 12), 0.6)
    }
    linear(c, body, [(0, 0xFFD36E), (0.45, 0xFFA552), (1, 0xFF5E6C)], from: CGPoint(x: 0, y: -162), to: CGPoint(x: 0, y: 0))
    // Light bouncing up from the floor, and shade low on the far side.
    innerShadow(c, body, offset: CGSize(width: -10, height: -14), blur: 22, color(0xB8264F, 0.55))
    innerShadow(c, body, offset: CGSize(width: 0, height: 6), blur: 10, color(0xFFE9A8, 0.8))
    // Glossy top.
    gleam(c, CGRect(x: -78, y: -150, width: 92, height: 54), 0.85, clip: body)
    circle(c, -54, -134, 6, color(0xFFFFFF, 0.9))
    gleam(c, CGRect(x: 40, y: -40, width: 50, height: 26), 0.25, clip: body)

    // Face, which leads the body a little as it leans.
    let look = CGPoint(x: CGFloat(lean) * 6, y: CGFloat(0.4 - up * 0.8))
    let blink = second && t > 0.55 && t < 0.68
    eye(c, -36, -92, 19, look: look, closed: blink)
    eye(c, 36, -92, 19, look: look, closed: blink)
    // Cheeks.
    for side in [-1.0, 1.0] {
        c.saveGState()
        let blush = CGGradient(colorsSpace: space, colors: [color(0xFF4F7B, 0.55), color(0xFF4F7B, 0)] as CFArray, locations: [0, 1])!
        c.drawRadialGradient(blush, startCenter: CGPoint(x: side * 64, y: -66), startRadius: 0, endCenter: CGPoint(x: side * 64, y: -66), endRadius: 20, options: [])
        c.restoreGState()
    }
    // Mouth: open wide when it lands, a grin in the air.
    let open = CGFloat(max(0, 1 - t * 3.2))
    let mouth = CGMutablePath()
    mouth.move(to: CGPoint(x: -22, y: -64))
    mouth.addQuadCurve(to: CGPoint(x: 22, y: -64), control: CGPoint(x: 0, y: -52 + 22 * open))
    mouth.addQuadCurve(to: CGPoint(x: -22, y: -64), control: CGPoint(x: 0, y: -60 + 4 * open))
    c.addPath(mouth); c.setFillColor(color(0x5B1730)); c.fillPath()
    if open > 0.2 {
        c.saveGState(); c.addPath(mouth); c.clip()
        circle(c, 0, -46 + 10 * (1 - open), 13, color(0xFF6F8E))
        c.restoreGState()
    }
    c.addPath(mouth); c.setStrokeColor(color(ink)); c.setLineWidth(5); c.setLineJoin(.round); c.strokePath()
    c.restoreGState()
    return c
}

// MARK: - Frog

/// A frog that hops, landing on every beat, arms up in the air.
func frog(_ frame: Int) -> CGContext {
    let c = canvas()
    let (t, loop, second) = beatPhase(frame)
    let up = hop(t)
    let squash = jiggle(t, rate: 1.5, decay: 9) * 0.14
    let sx = 1 + squash - up * 0.05, sy = 1 - squash + up * 0.07
    let lean = sin(2 * .pi * loop) * 0.09
    let ground: CGFloat = 266
    let lift = CGFloat(up) * 44
    groundShadow(c, x: 144, y: ground + 2, width: 220, height: lift)
    c.saveGState()
    c.translateBy(x: 144, y: ground - lift)
    c.rotate(by: CGFloat(lean))
    c.scaleBy(x: CGFloat(sx), y: CGFloat(sy))
    // Back legs: tucked at the sides on the ground, trailing below in the air.
    for side in [-1.0, 1.0] {
        let s = CGFloat(side)
        let stretch = CGFloat(up)
        let thigh = ellipse(s * (84 - 10 * stretch), -26 + 8 * stretch, 38 - 6 * stretch, 30 + 8 * stretch)
        linear(c, thigh, [(0, 0x6FD37A), (1, 0x2A8F57)], from: CGPoint(x: 0, y: -60), to: CGPoint(x: 0, y: 10))
        innerShadow(c, thigh, offset: CGSize(width: 0, height: -6), blur: 8, color(0x135E3A, 0.5))
        // Webbed foot.
        let fx = s * (92 - 20 * stretch), fy = 4 + 22 * stretch
        let foot = CGMutablePath()
        foot.move(to: CGPoint(x: fx - s * 8, y: fy - 10))
        foot.addCurve(to: CGPoint(x: fx + s * 34, y: fy - 2), control1: CGPoint(x: fx + s * 10, y: fy - 18), control2: CGPoint(x: fx + s * 30, y: fy - 14))
        foot.addCurve(to: CGPoint(x: fx - s * 8, y: fy + 4), control1: CGPoint(x: fx + s * 30, y: fy + 8), control2: CGPoint(x: fx + s * 6, y: fy + 8))
        foot.closeSubpath()
        linear(c, foot, [(0, 0x8BE38A), (1, 0x3FA864)], from: CGPoint(x: 0, y: fy - 16), to: CGPoint(x: 0, y: fy + 8))
    }
    // Body.
    let body = CGPath(roundedRect: CGRect(x: -104, y: -146, width: 208, height: 146), cornerWidth: 96, cornerHeight: 70, transform: nil)
    linear(c, body, [(0, 0x9AEB86), (0.5, 0x58C86F), (1, 0x2E9C5C)], from: CGPoint(x: 0, y: -146), to: CGPoint(x: 0, y: 0))
    // Spots on its back.
    c.saveGState(); c.addPath(body); c.clip()
    for (x, y, r) in [(-70.0, -112.0, 11.0), (-84.0, -84.0, 7.0), (74.0, -116.0, 9.0), (86.0, -90.0, 12.0), (60.0, -132.0, 6.0)] {
        c.addPath(ellipse(CGFloat(x), CGFloat(y), CGFloat(r) * 1.2, CGFloat(r)))
        c.setFillColor(color(0x2E8E50, 0.45)); c.fillPath()
    }
    c.restoreGState()
    innerShadow(c, body, offset: CGSize(width: -8, height: -12), blur: 18, color(0x0F5A35, 0.55))
    innerShadow(c, body, offset: CGSize(width: 0, height: 5), blur: 8, color(0xD8FFB8, 0.7))
    // Belly.
    let belly = ellipse(0, -40, 66, 38)
    radial(c, belly, [(0, color(0xF4FFD9)), (1, color(0xC6EFA0))], center: CGPoint(x: -10, y: -54), radius: 80)
    gleam(c, CGRect(x: -74, y: -142, width: 90, height: 44), 0.55, clip: body)
    // Front arms: down at its sides on the ground, thrown up in the air.
    for side in [-1.0, 1.0] {
        let s = CGFloat(side)
        let raise = CGFloat(up)
        let shoulder = CGPoint(x: s * 62, y: -46)
        let hand = CGPoint(x: s * (78 + 30 * raise), y: -14 - 92 * raise)
        c.setLineCap(.round); c.setStrokeColor(color(0x46B267)); c.setLineWidth(18)
        c.move(to: shoulder)
        c.addQuadCurve(to: hand, control: CGPoint(x: s * (86 + 6 * raise), y: -30 - 30 * raise))
        c.strokePath()
        // Three round fingertips.
        for k in -1...1 {
            let a = (raise > 0.3 ? -CGFloat.pi / 2 : CGFloat.pi / 2) + CGFloat(k) * 0.55 + s * 0.2
            circle(c, hand.x + cos(a) * 11, hand.y + sin(a) * 11, 6.5, color(0x7ADB80))
        }
        circle(c, hand.x, hand.y, 9, color(0x5CC873))
    }
    // Eye bumps on top of the head.
    let look = CGPoint(x: CGFloat(lean) * 7, y: CGFloat(-0.2 - up * 0.5))
    for side in [-1.0, 1.0] {
        let x = CGFloat(side) * 52
        let bump = ellipse(x, -150, 40, 38)
        linear(c, bump, [(0, 0xA8F08F), (1, 0x5CC873)], from: CGPoint(x: 0, y: -190), to: CGPoint(x: 0, y: -112))
        innerShadow(c, bump, offset: CGSize(width: -4, height: -6), blur: 8, color(0x1E7A45, 0.45))
        let blink = second && t > 0.5 && t < 0.62
        eye(c, x, -152, 26, look: look, closed: blink, iris: 0xE8B23A)
        gleam(c, CGRect(x: x - 30, y: -188, width: 34, height: 18), 0.6)
    }
    // Wide smile that opens when it lands.
    let open = CGFloat(max(0, 1 - t * 3))
    let mouth = CGMutablePath()
    mouth.move(to: CGPoint(x: -56, y: -100))
    mouth.addQuadCurve(to: CGPoint(x: 56, y: -100), control: CGPoint(x: 0, y: -72 + 18 * open))
    mouth.addQuadCurve(to: CGPoint(x: -56, y: -100), control: CGPoint(x: 0, y: -88 + 4 * open))
    c.addPath(mouth); c.setFillColor(color(0x8A1F3D)); c.fillPath()
    if open > 0.15 {
        c.saveGState(); c.addPath(mouth); c.clip()
        circle(c, 0, -66 + 14 * (1 - open), 20, color(0xFF7A98))
        c.restoreGState()
    }
    c.addPath(mouth); c.setStrokeColor(color(0x143D2A)); c.setLineWidth(6); c.setLineJoin(.round); c.strokePath()
    // Cheeks and nostrils.
    for side in [-1.0, 1.0] {
        let s = CGFloat(side)
        // Solid pink fading at the rim: thin pink over green turns brown.
        let blush = CGGradient(colorsSpace: space, colors: [color(0xFF8FA8, 0.9), color(0xFF8FA8, 0.75), color(0xFF8FA8, 0)] as CFArray, locations: [0, 0.6, 1])!
        c.saveGState(); c.translateBy(x: s * 76, y: -84); c.scaleBy(x: 1, y: 0.7)
        c.drawRadialGradient(blush, startCenter: .zero, startRadius: 0, endCenter: .zero, endRadius: 15, options: [])
        c.restoreGState()
        circle(c, s * 10, -116, 3.2, color(0x1E6B41))
    }
    c.restoreGState()
    return c
}

// MARK: - Speaker

/// A speaker that thumps on every beat, tapping its feet, with sound and
/// notes coming off it.
func speaker(_ frame: Int) -> CGContext {
    let c = canvas()
    let (t, loop, second) = beatPhase(frame)
    let thump = exp(-t * 7)                             // 1 on the beat, fading
    let kick = jiggle(t, rate: 2, decay: 8)
    let sway = sin(2 * .pi * loop) * 0.05
    let ground: CGFloat = 270
    groundShadow(c, x: 144, y: ground, width: 190, height: 0)

    // Sound: rings leave each side on the beat and fade as they spread.
    c.setLineCap(.round)
    for side in [-1.0, 1.0] {
        for ring in 0..<2 {
            let age = t + Double(ring) * 0.5
            guard age < 1 else { continue }
            let spread = CGFloat(age) * 40
            c.setStrokeColor(color(ring == 0 ? 0xFFD166 : 0xFF8FB1, CGFloat(max(0, 1 - age * 1.3)) * 0.95))
            c.setLineWidth(9 - CGFloat(age) * 5)
            let start = side < 0 ? Double.pi * 0.84 : -Double.pi * 0.16
            c.addArc(center: CGPoint(x: 144, y: 168), radius: 104 + spread, startAngle: CGFloat(start), endAngle: CGFloat(start + .pi * 0.32), clockwise: false)
            c.strokePath()
        }
    }
    // A note drifts up from one side on each beat.
    let noteX: CGFloat = second ? 236 : 52
    let rise = CGFloat(t)
    note(c, x: noteX + (second ? 1 : -1) * rise * 10, y: 120 - rise * 70, alpha: CGFloat(sin(.pi * t)), tint: second ? 0x8FE3FF : 0xFFD166)

    c.saveGState()
    c.translateBy(x: 144, y: ground)
    c.rotate(by: CGFloat(sway))
    // Feet: one taps on each beat.
    for side in [-1.0, 1.0] {
        let mine = (side < 0) != second
        let tap = mine ? CGFloat(max(0, sin(.pi * min(1, t * 2)))) * 14 : 0
        let foot = CGPath(roundedRect: CGRect(x: CGFloat(side) * 52 - 26, y: -22 - tap, width: 52, height: 22), cornerWidth: 11, cornerHeight: 11, transform: nil)
        linear(c, foot, [(0, 0x5A4FB8), (1, 0x2C2470)], from: CGPoint(x: 0, y: -22 - tap), to: CGPoint(x: 0, y: -tap))
    }
    // The cabinet squats on the beat, then springs back.
    c.translateBy(x: 0, y: -16)
    c.scaleBy(x: CGFloat(1 + kick * 0.05), y: CGFloat(1 - kick * 0.05))
    let box = CGPath(roundedRect: CGRect(x: -94, y: -236, width: 188, height: 236), cornerWidth: 32, cornerHeight: 32, transform: nil)
    linear(c, box, [(0, 0x8C7CFF), (0.5, 0x6553E8), (1, 0x3E2FB0)], from: CGPoint(x: -94, y: -236), to: CGPoint(x: 94, y: 0))
    innerShadow(c, box, offset: CGSize(width: -6, height: -8), blur: 10, color(0x22186E, 0.6))
    innerShadow(c, box, offset: CGSize(width: 4, height: 5), blur: 6, color(0xC9C0FF, 0.75))
    // Front panel, set in.
    let panel = CGPath(roundedRect: CGRect(x: -78, y: -220, width: 156, height: 204), cornerWidth: 22, cornerHeight: 22, transform: nil)
    linear(c, panel, [(0, 0x3A2E9A), (1, 0x271E73)], from: CGPoint(x: 0, y: -220), to: CGPoint(x: 0, y: -16))
    innerShadow(c, panel, offset: CGSize(width: 3, height: 4), blur: 6, color(0x0E0838, 0.8))
    // Screws in the corners.
    for (x, y) in [(-64.0, -206.0), (64.0, -206.0), (-64.0, -30.0), (64.0, -30.0)] {
        circle(c, CGFloat(x), CGFloat(y), 4.5, color(0x8E84D9))
        circle(c, CGFloat(x) - 1, CGFloat(y) - 1, 2, color(0xD6D1FF))
    }
    // Eyes, either side of the tweeter. Happy and shut on the beat.
    let look = CGPoint(x: CGFloat(sway) * 10, y: 0.1)
    eye(c, -44, -184, 15, look: look, closed: thump > 0.6)
    eye(c, 44, -184, 15, look: look, closed: thump > 0.6)
    // Tweeter.
    let tweeter = ellipse(0, -184, 17, 17)
    radial(c, tweeter, [(0, color(0x2B2268)), (1, color(0x120C3D))], center: CGPoint(x: 0, y: -184), radius: 17)
    let dome = ellipse(0, -184, 10, 10)
    radial(c, dome, [(0, color(0xE7E3FF)), (0.6, color(0x9C90FF)), (1, color(0x5A4DC4))], center: CGPoint(x: -3, y: -188), radius: 12)
    // Woofer: rubber surround, cone and dust cap. The cone pushes out on the beat.
    let wy: CGFloat = -96
    let push = CGFloat(thump)
    let surround = ellipse(0, wy, 68, 68)
    radial(c, surround, [(0, color(0x120C3D)), (0.82, color(0x2A2170)), (0.92, color(0x4B3FA8)), (1, color(0x150F45))], center: CGPoint(x: 0, y: wy), radius: 68)
    let coneR = 56 * (1 + push * 0.07)
    let cone = ellipse(0, wy, coneR, coneR)
    radial(c, cone, [(0, color(0x6E62E0)), (0.55, color(0x3F339F)), (1, color(0x241A6B))], center: CGPoint(x: -6, y: wy - 8 - push * 4), radius: coneR)
    // Cone ribs.
    c.saveGState(); c.addPath(cone); c.clip()
    c.setStrokeColor(color(0xFFFFFF, 0.06)); c.setLineWidth(2)
    for r in stride(from: CGFloat(26), to: coneR, by: 9) { c.addEllipse(in: CGRect(x: -r, y: wy - r, width: r * 2, height: r * 2)); c.strokePath() }
    c.restoreGState()
    let capR = 22 * (1 + push * 0.14)
    let cap = ellipse(0, wy, capR, capR)
    radial(c, cap, [(0, color(0xF1EEFF)), (0.45, color(0xB4AAFF)), (1, color(0x5D50CF))], center: CGPoint(x: -7, y: wy - 8), radius: capR * 1.2)
    // A flash of light on the cone with each thump.
    gleam(c, CGRect(x: -coneR, y: wy - coneR, width: coneR * 2, height: coneR * 2), 0.35 * push, clip: cone)
    // Light on the cabinet's top edge.
    gleam(c, CGRect(x: -86, y: -250, width: 120, height: 40), 0.45, clip: box)
    c.restoreGState()
    return c
}

/// A quaver, fading in and out.
func note(_ c: CGContext, x: CGFloat, y: CGFloat, alpha: CGFloat, tint: UInt32) {
    guard alpha > 0.02 else { return }
    c.saveGState()
    c.setAlpha(alpha)
    c.translateBy(x: x, y: y)
    c.rotate(by: -0.2)
    c.setFillColor(color(tint)); c.setStrokeColor(color(tint))
    c.fillEllipse(in: CGRect(x: -12, y: -6, width: 20, height: 15))
    c.setLineWidth(4.5); c.setLineCap(.round)
    c.move(to: CGPoint(x: 6, y: 0)); c.addLine(to: CGPoint(x: 6, y: -36)); c.strokePath()
    c.move(to: CGPoint(x: 6, y: -36)); c.addQuadCurve(to: CGPoint(x: 20, y: -16), control: CGPoint(x: 22, y: -30)); c.strokePath()
    c.restoreGState()
}

let out = CommandLine.arguments[1]
for (name, draw) in [("Blob", blob), ("Frog", frog), ("Speaker", speaker)] {
    let folder = out + "/" + name
    try? FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
    for frame in 0..<frames { save(draw(frame), String(format: "%@/%03d.png", folder, frame)) }
}
print("done")
