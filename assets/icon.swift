// Draws the app icon: `swift assets/icon.swift OUT.iconset`. A shark's fin crosses the moon over a
// red sea. The moon's reflection is lines of text, with the caret at the end of the first.
import AppKit

let out = URL(fileURLWithPath: CommandLine.arguments[1])
try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)

let space = CGColorSpace(name: CGColorSpace.sRGB)!

func color(_ rgb: Int, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: CGFloat(rgb >> 16 & 255) / 255, green: CGFloat(rgb >> 8 & 255) / 255, blue: CGFloat(rgb & 255) / 255, alpha: alpha)
}

func gradient(_ stops: [(CGColor, CGFloat)]) -> CGGradient {
    CGGradient(colorsSpace: space, colors: stops.map(\.0) as CFArray, locations: stops.map(\.1))!
}

/// The fin, leaning back from the way it's going. It runs on below the water, which covers it.
func fin() -> CGPath {
    let p = CGMutablePath()
    p.move(to: CGPoint(x: 728, y: 330))
    p.addCurve(to: CGPoint(x: 384, y: 778), control1: CGPoint(x: 704, y: 552), control2: CGPoint(x: 574, y: 744))
    p.addCurve(to: CGPoint(x: 366, y: 752), control1: CGPoint(x: 364, y: 782), control2: CGPoint(x: 352, y: 768))
    p.addCurve(to: CGPoint(x: 432, y: 412), control1: CGPoint(x: 440, y: 660), control2: CGPoint(x: 466, y: 514))
    p.addLine(to: CGPoint(x: 400, y: 330))
    p.closeSubpath()
    return p
}

/// The top of the sea, a slow swell from edge to edge.
func swell(_ y: CGFloat) -> [CGPoint] {
    stride(from: CGFloat(80), through: 944, by: 4).map { CGPoint(x: $0, y: y + 8 * sin(($0 + 30) / 340 * 2 * .pi)) }
}

func draw(_ px: Int) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8, samplesPerPixel: 4,
                               hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    let c = NSGraphicsContext(bitmapImageRep: rep)!.cgContext
    let scale = CGFloat(px) / 1024
    c.scaleBy(x: scale, y: scale)
    let tile = CGPath(roundedRect: CGRect(x: 100, y: 100, width: 824, height: 824), cornerWidth: 186, cornerHeight: 186, transform: nil)
    func bar(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ fill: CGColor) {
        c.addPath(CGPath(roundedRect: CGRect(x: x, y: y, width: w, height: h), cornerWidth: min(w, h) / 2, cornerHeight: min(w, h) / 2, transform: nil))
        c.setFillColor(fill); c.fillPath()
    }
    func down(_ stops: [(CGColor, CGFloat)], _ from: CGFloat, _ to: CGFloat) {
        c.drawLinearGradient(gradient(stops), start: CGPoint(x: 0, y: from), end: CGPoint(x: 0, y: to), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    }
    // Shadows ignore the scale, so they're sized by hand.
    c.saveGState()
    c.setShadow(offset: CGSize(width: 0, height: -10 * scale), blur: 24 * scale, color: color(0, 0.34))
    c.addPath(tile); c.setFillColor(color(0x0A0F1F)); c.fillPath()
    c.restoreGState()
    c.addPath(tile); c.clip()

    // The sky and the moon.
    down([(color(0x080C1A), 0), (color(0x1B2648), 0.6), (color(0x4A2C4E), 1)], 924, 400)
    c.drawRadialGradient(gradient([(color(0x86A2FF, 0.55), 0), (color(0x5B6FE0, 0), 1)]), startCenter: CGPoint(x: 520, y: 588), startRadius: 200, endCenter: CGPoint(x: 520, y: 588), endRadius: 470, options: [])
    c.saveGState()
    c.addEllipse(in: CGRect(x: 268, y: 336, width: 504, height: 504)); c.clip()
    down([(color(0xFFFBF1), 0), (color(0xFFE6C2), 1)], 840, 420)
    c.restoreGState()

    // The fin, with moonlight along its leading edge.
    c.addPath(fin()); c.setFillColor(color(0x060912)); c.fillPath()
    if px > 64 {
        c.saveGState()
        c.addPath(fin()); c.clip()
        // Only the front catches it: the fin again, moved back, covers the rest.
        c.addPath(fin()); c.setFillColor(color(0x34477E)); c.fillPath()
        c.translateBy(x: -16, y: -14)
        c.setShadow(offset: .zero, blur: 22 * scale, color: color(0x060912))
        c.addPath(fin()); c.setFillColor(color(0x060912)); c.fillPath()
        c.restoreGState()
    }

    // The sea, with a line of foam where it meets the sky.
    let top = swell(412)
    c.saveGState()
    c.addLines(between: top + [CGPoint(x: 944, y: 80), CGPoint(x: 80, y: 80)]); c.closePath(); c.clip()
    down([(color(0xEE1936), 0), (color(0xA30B25), 0.45), (color(0x3A0211), 1)], 420, 100)
    c.restoreGState()
    c.addLines(between: top); c.setStrokeColor(color(0xFF8A94, 0.75)); c.setLineWidth(7); c.strokePath()

    // The reflection. Small icons only have room for the first line.
    let small = px <= 32
    bar(300, small ? 254 : 300, small ? 330 : 320, small ? 62 : 38, color(0xFFEBD8))
    bar(small ? 676 : 656, small ? 206 : 264, small ? 62 : 38, small ? 158 : 110, color(0x1CCBFF))
    if !small {
        bar(352, 222, 268, 38, color(0xFFD6C2, 0.6))
        bar(404, 144, 164, 38, color(0xFFC3AE, 0.32))
    }

    // A thin edge of light along the top of the tile.
    c.addPath(tile); c.setLineWidth(6); c.replacePathWithStrokedPath(); c.clip()
    down([(color(0xFFFFFF, 0.45), 0), (color(0xFFFFFF, 0), 1)], 924, 640)
    return rep.representation(using: .png, properties: [:])!
}

for size in [16, 32, 128, 256, 512] {
    try draw(size).write(to: out.appendingPathComponent("icon_\(size)x\(size).png"))
    try draw(size * 2).write(to: out.appendingPathComponent("icon_\(size)x\(size)@2x.png"))
}
