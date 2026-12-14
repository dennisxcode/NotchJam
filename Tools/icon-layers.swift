import AppKit
// Usage: layers <cat frame png> <out folder> — writes cat.png and notch.png on a 1024 canvas,
// placed as in the old icon (whose tile was 824 wide at 100,100), scaled up to fill
// Icon Composer's full 1024 square, plus flat.png: everything over the gradient, for comparison.
let cat = NSImage(contentsOfFile: CommandLine.arguments[1])!, out = CommandLine.arguments[2]
func render(_ name: String, cat drawsCat: Bool, notch: Bool, gradient: Bool, tile: Bool) {
    let px = 1024
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    NSGraphicsContext.current!.imageInterpolation = .high
    if !tile {
        // The old 824 tile at 100,100 now fills the canvas.
        let t = NSAffineTransform(); t.scale(by: 1024 / 824); t.translateX(by: -100, yBy: -100); t.concat()
    }
    let shape = NSBezierPath(roundedRect: NSRect(x: 100, y: 100, width: 824, height: 824), xRadius: tile ? 186 : 0, yRadius: tile ? 186 : 0)
    shape.addClip()
    if gradient { NSGradient(colors: [NSColor(srgbRed: 1, green: 0.62, blue: 0.36, alpha: 1), NSColor(srgbRed: 0.93, green: 0.27, blue: 0.45, alpha: 1)])!.draw(in: shape, angle: -70) }
    if drawsCat {
        let h: CGFloat = 826, w = h * cat.size.width / cat.size.height
        let m = NSAffineTransform(); m.translateX(by: 924, yBy: 100); m.scaleX(by: -1, yBy: 1)
        NSGraphicsContext.saveGraphicsState(); m.concat(); cat.draw(in: NSRect(x: 0, y: 0, width: w, height: h)); NSGraphicsContext.restoreGraphicsState()
    }
    if notch {
        NSColor.black.setFill()
        NSBezierPath(roundedRect: NSRect(x: 292, y: 764, width: 440, height: 300), xRadius: 60, yRadius: 60).fill()
        for (i, v) in [54.0, 100, 72].enumerated() { NSColor(white: 1, alpha: 0.95).setFill(); NSBezierPath(roundedRect: NSRect(x: 440 + CGFloat(i) * 56, y: 844 - v / 2, width: 32, height: v), xRadius: 16, yRadius: 16).fill() }
    }
    NSGraphicsContext.restoreGraphicsState()
    try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "\(out)/\(name).png"))
}
render("flat", cat: true, notch: true, gradient: true, tile: true)
render("cat", cat: true, notch: false, gradient: false, tile: false)
render("notch", cat: false, notch: true, gradient: false, tile: false)
