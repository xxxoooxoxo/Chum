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

/// The fin's front edge, from under the water up to the tip.
func front(_ p: CGMutablePath) {
    p.move(to: at(806, 290))
    p.addCurve(to: at(362, 852), control1: at(760, 572), control2: at(610, 810))
}

/// The fin, leaning back from the way it's going, with a nick in its trailing edge. It runs on down
/// into the water.
func fin() -> CGPath {
    let p = CGMutablePath()
    front(p)
    p.addCurve(to: at(352, 834), control1: at(347, 855), control2: at(342, 846))
    p.addCurve(to: at(437, 676), control1: at(392, 788), control2: at(419, 734))
    p.addCurve(to: at(468, 650), control1: at(441, 663), control2: at(452, 655))
    p.addCurve(to: at(451, 618), control1: at(458, 644), control2: at(453, 632))
    p.addCurve(to: at(392, 408), control1: at(462, 536), control2: at(442, 462))
    p.addCurve(to: at(296, 290), control1: at(366, 378), control2: at(332, 334))
    p.closeSubpath()
    return p
}

/// The height of the near wave at `x`. Water piles up ahead of the fin and dips behind it.
func surface(_ x: CGFloat) -> CGFloat {
    let ahead = (x - 792) / 44, behind = (x - 392) / 62
    return 424 + 12 * sin((x + 30) / 392 * 2 * .pi) + 26 * exp(-ahead * ahead) - 10 * exp(-behind * behind)
}

let across = Array(stride(from: CGFloat(80), through: 944, by: 3))

func draw(_ px: Int) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8, samplesPerPixel: 4,
                               hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    let c = NSGraphicsContext(bitmapImageRep: rep)!.cgContext
    let scale = CGFloat(px) / 1024
    c.scaleBy(x: scale, y: scale)
    let tile = CGPath(roundedRect: CGRect(x: 100, y: 100, width: 824, height: 824), cornerWidth: 186, cornerHeight: 186, transform: nil)
    // Small icons only have room for the big shapes.
    let small = px <= 32

    func blend(_ stops: [(CGColor, CGFloat)], _ from: CGPoint, _ to: CGPoint) {
        c.drawLinearGradient(gradient(stops), start: from, end: to, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    }
    func glow(_ center: CGPoint, _ radius: CGFloat, _ rgb: Int, _ alpha: CGFloat) {
        c.drawRadialGradient(gradient([(color(rgb, alpha), 0), (color(rgb, alpha * 0.55), 0.35), (color(rgb, alpha * 0.18), 0.68), (color(rgb, 0), 1)]), startCenter: center, startRadius: 0, endCenter: center, endRadius: radius, options: [])
    }
    func inside(_ path: CGPath, _ body: () -> Void) { c.saveGState(); c.addPath(path); c.clip(); body(); c.restoreGState() }
    func water(_ top: (CGFloat) -> CGFloat) -> CGPath {
        let p = CGMutablePath(); p.addLines(between: across.map { at($0, top($0)) } + [at(944, 80), at(80, 80)]); p.closeSubpath(); return p
    }
    /// A sliver of light along a wave, `thick(x)` tall below `top(x)`.
    func sliver(_ top: (CGFloat) -> CGFloat, _ thick: (CGFloat) -> CGFloat, _ stops: [(CGColor, CGFloat)], _ from: CGFloat = 100, _ to: CGFloat = 924) {
        let p = CGMutablePath()
        p.addLines(between: across.map { at($0, top($0)) } + across.reversed().map { at($0, top($0) - max(0, thick($0))) }); p.closeSubpath()
        inside(p) { blend(stops, at(from, 0), at(to, 0)) }
    }
    /// A line of text or the caret, with a little depth.
    func bar(_ r: CGRect, _ top: CGColor, _ bottom: CGColor, _ shade: CGFloat) {
        let p = CGPath(roundedRect: r, cornerWidth: min(r.width, r.height) / 2, cornerHeight: min(r.width, r.height) / 2, transform: nil)
        if !small && shade > 0 {
            c.saveGState(); c.setShadow(offset: CGSize(width: 0, height: -8 * scale), blur: 18 * scale, color: color(0x2A0008, shade))
            c.addPath(p); c.setFillColor(bottom); c.fillPath(); c.restoreGState()
        }
        inside(p) { blend([(top, 0), (bottom, 1)], at(0, r.maxY), at(0, r.minY)) }
    }

    // Shadows ignore the scale, so they're sized by hand.
    c.saveGState()
    c.setShadow(offset: CGSize(width: 0, height: -10 * scale), blur: 24 * scale, color: color(0, 0.36))
    c.addPath(tile); c.setFillColor(color(0x0B0C12)); c.fillPath()
    c.restoreGState()
    c.addPath(tile); c.clip()

    // Night, lit red from the water.
    blend([(color(0x45578A), 0), (color(0x263059), 0.5), (color(0x3D1839), 1)], at(512, 924), at(512, 430))
    glow(at(580, 440), 430, 0xFF1C3C, 0.66)

    // The far wave.
    let far = { (x: CGFloat) in 482 + 13 * sin((x + 176) / 436 * 2 * .pi) }
    inside(water(far)) { blend([(color(0xB4102D), 0), (color(0x5E0616), 1)], at(0, 494), at(0, 350)) }
    if !small { sliver(far, { 5 + 3 * sin(($0 + 176) / 436 * 2 * .pi) }, [(color(0xFF5A70, 0.1), 0), (color(0xFF5A70, 0.55), 0.5), (color(0xFF5A70, 0.1), 1)]) }

    // The fin: light from the front, shade behind, and red coming up off the water.
    let shark = fin()
    c.saveGState()
    c.setShadow(offset: CGSize(width: -12 * scale, height: -6 * scale), blur: 44 * scale, color: color(0x0B0F26, 0.5))
    c.addPath(shark); c.setFillColor(color(0xDDE3EE)); c.fillPath()
    c.restoreGState()
    inside(shark) {
        blend([(color(0xFFFFFF), 0), (color(0xEDF1F8), 0.4), (color(0xB4BED2), 1)], at(660, 780), at(450, 430))
        if !small {
            blend([(color(0x3F4A66, 0.9), 0), (color(0x5E6B8A, 0.5), 0.34), (color(0x8E9AB5, 0.12), 0.72), (color(0x8E9AB5, 0), 1)], at(400, 600), at(606, 668))
            // Moonlight down the front edge, strongest where the fin is broadest.
            let edge = CGMutablePath(); front(edge)
            for width in stride(from: CGFloat(44), through: 8, by: -6) {
                c.saveGState()
                c.addPath(edge); c.setLineWidth(width); c.replacePathWithStrokedPath(); c.clip()
                blend([(color(0xFFFFFF, 0), 0), (color(0xFFFFFF, 0.3), 0.4), (color(0xFFFFFF, 0.3), 0.7), (color(0xFFFFFF, 0), 1)], at(380, 850), at(790, 430))
                c.restoreGState()
            }
        }
        blend([(color(0xE9143A, 0.85), 0), (color(0xE9143A, 0.42), 0.28), (color(0xE9143A, 0.13), 0.62), (color(0xE9143A, 0), 1)], at(0, 418), at(0, 650))
    }

    // The near wave. The rest of the fin shows through it, bent a little by the water.
    let near = water(surface)
    inside(near) {
        blend([(color(0xFF2B49), 0), (color(0xD8152F), 0.22), (color(0x9E0C26), 0.56), (color(0x5C0615), 1)], at(0, 446), at(0, 100))
        if !small {
            // A darker fold under the crest gives the wave some thickness.
            inside(water { surface($0) - 30 - 8 * sin(($0 - 40) / 300 * 2 * .pi) }) { blend([(color(0x6E061B, 0.42), 0), (color(0x6E061B, 0), 1)], at(0, 412), at(0, 318)) }
            // The fin's reflection, broken into slivers by the ripples. It smudges at the smallest sizes.
            for (x, y, w, h, a) in px <= 64 ? [] : [(606, 388, 336, 15, 0.42), (566, 360, 250, 12, 0.28), (618, 336, 168, 10, 0.18)] as [(CGFloat, CGFloat, CGFloat, CGFloat, CGFloat)] {
                let glint = CGMutablePath()
                glint.move(to: at(x - w / 2, y))
                glint.addQuadCurve(to: at(x + w / 2, y + 4), control: at(x - w * 0.1, y + h))
                glint.addQuadCurve(to: at(x - w / 2, y), control: at(x + w * 0.1, y - h))
                inside(glint) { blend([(color(0xFFE9EC, 0), 0), (color(0xFFE9EC, a), 0.35), (color(0xFFE9EC, a), 0.7), (color(0xFFE9EC, 0), 1)], at(x - w / 2, 0), at(x + w / 2, 0)) }
            }
        }
    }
    // Light on the crest, thick where the water rises.
    sliver(surface, { small ? 14 : 5 + 7 * max(0, sin(($0 + 30) / 392 * 2 * .pi)) + 9 * exp(-pow(($0 - 792) / 40, 2)) },
           [(color(0xFF7688, 0.4), 0), (color(0xFFD5DA), 0.42), (color(0xFFFFFF), 0.8), (color(0xFF8C9B, 0.6), 1)])

    // The note.
    if small {
        bar(CGRect(x: 218, y: 232, width: 400, height: 74), color(0xFFFFFF), color(0xFFFFFF), 0)
        bar(CGRect(x: 674, y: 176, width: 74, height: 186), color(0x2AD0FF), color(0x2AD0FF), 0)
    } else {
        // Heavier at Dock sizes, where thin lines wash out.
        let more: CGFloat = px <= 128 ? 8 : 0
        bar(CGRect(x: 224, y: 258 - more / 2, width: 432, height: 46 + more), color(0xFFFFFF), color(0xFFE4E7), 0.5)
        bar(CGRect(x: 224, y: 170 - more, width: 286, height: 46 + more), color(0xFFD3D9, 0.58), color(0xFFB9C2, 0.46), 0)
        bar(CGRect(x: 710 - more / 2, y: 196, width: 48 + more, height: 168), color(0x7BE8FF), color(0x0FB6F4), 0.55)
    }
    return rep.representation(using: .png, properties: [:])!
}

for size in [16, 32, 128, 256, 512] {
    try draw(size).write(to: out.appendingPathComponent("icon_\(size)x\(size).png"))
    try draw(size * 2).write(to: out.appendingPathComponent("icon_\(size)x\(size)@2x.png"))
}
