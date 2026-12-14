// Draws NotchJam's frog and speaker as PNG frames. Frame 0 is a beat; each
// loop lasts two beats. Usage, from the project folder:
//   swiftc -O Tools/draw-dancers.swift -o /tmp/draw-dancers && /tmp/draw-dancers /tmp/dancers
//   for f in /tmp/dancers/Frog/*.png; do cwebp -q 90 -alpha_q 100 "$f" -o Resources/Frog/$(basename "$f" .png).webp; done
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

let size = 288, frames = 48
let space = CGColorSpace(name: CGColorSpace.sRGB)!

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
    return c
}

func fillGradient(_ c: CGContext, _ path: CGPath, top: UInt32, bottom: UInt32, from: CGFloat, to: CGFloat) {
    c.saveGState()
    c.addPath(path)
    c.clip()
    let gradient = CGGradient(colorsSpace: space, colors: [color(top), color(bottom)] as CFArray, locations: [0, 1])!
    c.drawLinearGradient(gradient, start: CGPoint(x: 0, y: from), end: CGPoint(x: 0, y: to), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    c.restoreGState()
}

func circle(_ c: CGContext, _ x: CGFloat, _ y: CGFloat, _ r: CGFloat, _ fill: CGColor) {
    c.setFillColor(fill)
    c.fillEllipse(in: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2))
}

/// Beat position in the loop: 0 and 1 are beats.
func beatPhase(_ frame: Int) -> (t: Double, loop: Double) {
    let loop = Double(frame) / Double(frames)
    let beats = loop * 2
    return (beats - beats.rounded(.down), loop)
}

// A frog that hops, landing on every beat.
func frog(_ frame: Int) -> CGContext {
    let c = canvas()
    let (t, loop) = beatPhase(frame)
    let hop = sin(Double.pi * t)                       // 0 on the beat, 1 between
    let squash = exp(-t * 9) * 0.16                     // flattens as it lands
    let sx = 1 + squash - hop * 0.05, sy = 1 - squash + hop * 0.07
    let lean = sin(2 * Double.pi * loop) * 0.10         // sways left, then right
    let ground: CGFloat = 268
    let lift = CGFloat(hop) * 46
    c.saveGState()
    c.translateBy(x: 144, y: ground - lift)
    c.rotate(by: CGFloat(lean))
    c.scaleBy(x: CGFloat(sx), y: CGFloat(sy))
    // Body: wide and round, its bottom at the origin.
    let body = CGPath(roundedRect: CGRect(x: -108, y: -150, width: 216, height: 150), cornerWidth: 96, cornerHeight: 72, transform: nil)
    fillGradient(c, body, top: 0x7BE07A, bottom: 0x2EAA62, from: -150, to: 0)
    // Belly.
    c.setFillColor(color(0xD9F7B0, 0.85))
    c.fillEllipse(in: CGRect(x: -62, y: -78, width: 124, height: 70))
    // Eyes sit on top of the head.
    for side in [-1.0, 1.0] {
        let x = CGFloat(side) * 52
        let bump = CGPath(ellipseIn: CGRect(x: x - 38, y: -192, width: 76, height: 76), transform: nil)
        fillGradient(c, bump, top: 0x8BE88A, bottom: 0x5CCB74, from: -192, to: -116)
        circle(c, x, -154, 27, color(0xFFFFFF))
        // Blinks on the second beat's landing.
        let blink = loop > 0.5 && t < 0.18
        if blink {
            c.setStrokeColor(color(0x1E1A33)); c.setLineWidth(7); c.setLineCap(.round)
            c.move(to: CGPoint(x: x - 15, y: -152)); c.addLine(to: CGPoint(x: x + 15, y: -152)); c.strokePath()
        } else {
            circle(c, x + CGFloat(lean) * 40, -150, 13, color(0x1E1A33))
        }
    }
    // Wide smile and cheeks.
    c.setStrokeColor(color(0x1E1A33)); c.setLineWidth(8); c.setLineCap(.round)
    c.addArc(center: CGPoint(x: 0, y: -118), radius: 46, startAngle: .pi * 0.2, endAngle: .pi * 0.8, clockwise: false)
    c.strokePath()
    circle(c, -78, -96, 14, color(0xFF7A95, 0.75))
    circle(c, 78, -96, 14, color(0xFF7A95, 0.75))
    c.restoreGState()
    return c
}

// A speaker whose cone thumps on every beat.
func speaker(_ frame: Int) -> CGContext {
    let c = canvas()
    let (t, loop) = beatPhase(frame)
    let thump = exp(-t * 7)                             // 1 on the beat, fading
    let sway = sin(2 * Double.pi * loop) * 0.05
    c.saveGState()
    c.translateBy(x: 144, y: 150)
    c.rotate(by: CGFloat(sway))
    c.scaleBy(x: CGFloat(1 + thump * 0.05), y: CGFloat(1 - thump * 0.04))
    let box = CGPath(roundedRect: CGRect(x: -96, y: -128, width: 192, height: 256), cornerWidth: 34, cornerHeight: 34, transform: nil)
    fillGradient(c, box, top: 0x7C6CF2, bottom: 0x4B3BC4, from: -128, to: 128)
    // Tweeter, with eyes either side of it.
    circle(c, 0, -74, 22, color(0x2A2160))
    circle(c, 0, -74, 12, color(0x9C90FF))
    for side in [-1.0, 1.0] {
        let x = CGFloat(side) * 56
        circle(c, x, -78, 15, color(0xFFFFFF))
        circle(c, x, -76, 7, color(0x1E1A33))
    }
    // Woofer: the cone pushes out on the beat.
    let cone = CGFloat(1 + thump * 0.16)
    circle(c, 0, 34, 74, color(0x2A2160))
    circle(c, 0, 34, 62 * cone, color(0x3B3192))
    circle(c, 0, 34, 40 * cone, color(0x5446C8))
    circle(c, 0, 34, 16 * cone, color(0xB7AEFF))
    c.restoreGState()
    // Sound waves leave on each beat and fade as they spread.
    c.setLineCap(.round)
    for side in [-1.0, 1.0] {
        let spread = CGFloat(t) * 26
        c.setStrokeColor(color(0xFFD166, CGFloat(max(0, 1 - t * 1.6))))
        c.setLineWidth(8)
        c.addArc(center: CGPoint(x: 144, y: 184), radius: 112 + spread, startAngle: side < 0 ? .pi * 0.9 : -.pi * 0.1,
                 endAngle: side < 0 ? .pi * 1.1 : .pi * 0.1, clockwise: false)
        c.strokePath()
    }
    return c
}

let out = CommandLine.arguments[1]
for (name, draw) in [("Frog", frog), ("Speaker", speaker)] {
    let folder = out + "/" + name
    try? FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
    for frame in 0..<frames { save(draw(frame), String(format: "%@/%03d.png", folder, frame)) }
}
print("done")
