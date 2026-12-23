// Draws the app icon: `swift assets/icon.swift OUT.iconset`. A shark's fin cuts through red water.
// The lines of a note float just under the surface, with the caret at the end of the first.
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

func at(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }

/// The fin, leaning back from the way it's going, with a nick in its trailing edge. It runs on down
/// into the water.
func fin() -> CGPath {
    let p = CGMutablePath()
    p.move(to: at(782, 300))
    p.addCurve(to: at(372, 842), control1: at(742, 570), control2: at(604, 800))
    p.addCurve(to: at(354, 816), control1: at(352, 846), control2: at(340, 832))
    p.addCurve(to: at(436, 668), control1: at(392, 772), control2: at(420, 720))
    p.addCurve(to: at(474, 634), control1: at(440, 652), control2: at(452, 640))
    p.addCurve(to: at(454, 598), control1: at(462, 628), control2: at(454, 616))
    p.addCurve(to: at(404, 412), control1: at(462, 528), control2: at(446, 468))
    p.addCurve(to: at(350, 300), control1: at(384, 380), control2: at(364, 340))
    p.closeSubpath()
    return p
}

/// The top of a wave, from edge to edge.
func swell(_ y: CGFloat, _ height: CGFloat, _ length: CGFloat, _ shift: CGFloat) -> [CGPoint] {
    stride(from: CGFloat(80), through: 944, by: 4).map { at($0, y + height * sin(($0 + shift) / length * 2 * .pi)) }
}

func draw(_ px: Int) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8, samplesPerPixel: 4,
                               hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    let c = NSGraphicsContext(bitmapImageRep: rep)!.cgContext
    let scale = CGFloat(px) / 1024
    c.scaleBy(x: scale, y: scale)
    let tile = CGPath(roundedRect: CGRect(x: 100, y: 100, width: 824, height: 824), cornerWidth: 186, cornerHeight: 186, transform: nil)
    // Small icons only have room for the big shapes.
    let small = px <= 32

    func bar(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ fill: CGColor) {
        c.addPath(CGPath(roundedRect: CGRect(x: x, y: y, width: w, height: h), cornerWidth: min(w, h) / 2, cornerHeight: min(w, h) / 2, transform: nil))
        c.setFillColor(fill); c.fillPath()
    }
    func blend(_ stops: [(CGColor, CGFloat)], _ from: CGPoint, _ to: CGPoint) {
        c.drawLinearGradient(gradient(stops), start: from, end: to, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    }
    func glow(_ center: CGPoint, _ radius: CGFloat, _ rgb: Int, _ alpha: CGFloat) {
        c.drawRadialGradient(gradient([(color(rgb, alpha), 0), (color(rgb, alpha * 0.35), 0.45), (color(rgb, 0), 1)]), startCenter: center, startRadius: 0, endCenter: center, endRadius: radius, options: [])
    }
    func inside(_ path: CGPath, _ body: () -> Void) { c.saveGState(); c.addPath(path); c.clip(); body(); c.restoreGState() }
    func water(_ top: [CGPoint]) -> CGPath {
        let p = CGMutablePath(); p.addLines(between: top + [at(944, 80), at(80, 80)]); p.closeSubpath(); return p
    }

    // Shadows ignore the scale, so they're sized by hand.
    c.saveGState()
    c.setShadow(offset: CGSize(width: 0, height: -10 * scale), blur: 24 * scale, color: color(0, 0.36))
    c.addPath(tile); c.setFillColor(color(0x0B0C12)); c.fillPath()
    c.restoreGState()
    c.addPath(tile); c.clip()

    // Night, lit red from the water.
    blend([(color(0x2A2D3A), 0), (color(0x14151D), 0.55), (color(0x1D0A12), 1)], at(512, 924), at(512, 420))
    glow(at(540, 430), 470, 0xFF1C3C, 0.62)

    // The far wave.
    let far = swell(476, 13, 420, 150)
    inside(water(far)) { blend([(color(0xB20F2B), 0), (color(0x6A0719), 1)], at(0, 490), at(0, 330)) }

    // The fin: light from the front, shade behind, and red coming up off the water.
    let shark = fin()
    c.saveGState()
    c.setShadow(offset: CGSize(width: -10 * scale, height: -4 * scale), blur: 34 * scale, color: color(0x05060A, 0.7))
    c.addPath(shark); c.setFillColor(color(0xDDE3EE)); c.fillPath()
    c.restoreGState()
    inside(shark) {
        blend([(color(0xFFFFFF), 0), (color(0xE6EBF4), 0.45), (color(0xAEB8CC), 1)], at(640, 800), at(470, 420))
        if !small { blend([(color(0x4C5873, 0.85), 0), (color(0x6F7C99, 0.42), 0.4), (color(0x8E9AB5, 0), 1)], at(392, 560), at(590, 640)) }
        blend([(color(0xF0183A, 0.78), 0), (color(0xF0183A, 0.40), 0.3), (color(0xF0183A, 0.12), 0.65), (color(0xF0183A, 0), 1)], at(0, 420), at(0, 650))
    }

    // The near wave, with the fin showing faintly through it.
    let near = swell(424, 15, 372, 24)
    inside(water(near)) {
        blend([(color(0xFF2745), 0), (color(0xD21431), 0.26), (color(0x8A0A22), 0.62), (color(0x43030F), 1)], at(0, 440), at(0, 100))
        if !small {
            inside(shark) { blend([(color(0xFFC4CC, 0.34), 0), (color(0xFFC4CC, 0.10), 0.5), (color(0xFFC4CC, 0), 1)], at(0, 430), at(0, 312)) }
            // Light under the crest, and a darker fold below it.
            inside(water(swell(400, 13, 372, 40))) { blend([(color(0x7A0820, 0.34), 0), (color(0x7A0820, 0), 1)], at(0, 412), at(0, 330)) }
        }
    }
    c.addLines(between: near); c.setLineWidth(small ? 14 : 9); c.replacePathWithStrokedPath()
    c.saveGState(); c.clip()
    blend([(color(0xFF6D80, 0.35), 0), (color(0xFFF0F1), 0.6), (color(0xFF6D80, 0.45), 1)], at(120, 0), at(930, 0))
    c.restoreGState()

    // The note.
    if small {
        bar(218, 232, 400, 74, color(0xFFFFFF)); bar(674, 176, 74, 186, color(0x2AD0FF))
    } else {
        bar(224, 262, 432, 44, color(0xFFFFFF)); bar(708, 200, 46, 168, color(0x2AD0FF))
        bar(224, 178, 286, 44, color(0xFFFFFF, 0.46))
    }

    // A thin edge of light along the top of the tile.
    c.addPath(tile); c.setLineWidth(6); c.replacePathWithStrokedPath(); c.clip()
    blend([(color(0xFFFFFF, 0.4), 0), (color(0xFFFFFF, 0), 1)], at(0, 924), at(0, 640))
    return rep.representation(using: .png, properties: [:])!
}

for size in [16, 32, 128, 256, 512] {
    try draw(size).write(to: out.appendingPathComponent("icon_\(size)x\(size).png"))
    try draw(size * 2).write(to: out.appendingPathComponent("icon_\(size)x\(size)@2x.png"))
}
