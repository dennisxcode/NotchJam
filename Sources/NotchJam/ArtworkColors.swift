import AppKit
import ImageIO

enum ArtworkColors {
    /// A cover no larger than the notch ever shows it.
    static func cover(from data: Data) -> NSImage? {
        let options = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: 320,
                       kCGImageSourceShouldCacheImmediately: true] as [CFString: Any] as CFDictionary
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options) else { return NSImage(data: data) }
        return NSImage(cgImage: image, size: .zero)
    }

    /// The two most present colors of a cover, bright enough to read on black.
    static func pick(from image: NSImage) -> [NSColor] {
        let side = 32
        guard let source = image.cgImage(forProposedRect: nil, context: nil, hints: nil),
              let context = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return [.white] }
        context.interpolationQuality = .medium
        context.draw(source, in: CGRect(x: 0, y: 0, width: side, height: side))
        guard let data = context.data?.assumingMemoryBound(to: UInt8.self) else { return [.white] }

        struct Bin { var weight = 0.0, x = 0.0, y = 0.0, saturation = 0.0 }
        var bins = [Bin](repeating: Bin(), count: 12)
        for pixel in 0..<(side * side) {
            let color = NSColor(srgbRed: CGFloat(data[pixel * 4]) / 255, green: CGFloat(data[pixel * 4 + 1]) / 255,
                                blue: CGFloat(data[pixel * 4 + 2]) / 255, alpha: 1)
            let hue = Double(color.hueComponent), saturation = Double(color.saturationComponent)
            let weight = saturation * Double(color.brightnessComponent)
            guard weight > 0.08 else { continue }
            let bin = Int(hue * 12) % 12
            bins[bin].weight += weight
            // Hue is a circle, so average it as one.
            bins[bin].x += cos(hue * 2 * .pi) * weight
            bins[bin].y += sin(hue * 2 * .pi) * weight
            bins[bin].saturation += saturation * weight
        }
        let total = bins.reduce(0) { $0 + $1.weight }
        // A black and white cover gets white bars.
        guard total > Double(side * side) * 0.02 else { return [.white, NSColor(white: 0.7, alpha: 1)] }
        let ranked = bins.sorted { $0.weight > $1.weight }
        func color(_ bin: Bin) -> NSColor {
            let turn = atan2(bin.y, bin.x) / (2 * .pi)
            return NSColor(colorSpace: .sRGB, hue: CGFloat(turn < 0 ? turn + 1 : turn),
                           saturation: CGFloat(min(bin.saturation / bin.weight, 0.75)), brightness: 0.95, alpha: 1)
        }
        let first = color(ranked[0])
        let second = ranked[1].weight > ranked[0].weight * 0.25 ? color(ranked[1]) : first.blended(withFraction: 0.35, of: .white)!
        return [first, second]
    }
}
