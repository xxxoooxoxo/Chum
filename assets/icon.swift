// Draws the app icon: `swift assets/icon.swift OUT.iconset`. A shark's fin cuts through a line
// of text, after the caret.
import AppKit

let out = URL(fileURLWithPath: CommandLine.arguments[1])
try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)

func gray(_ v: CGFloat, _ a: CGFloat = 1) -> CGColor { CGColor(srgbRed: v, green: v, blue: v, alpha: a) }

func draw(_ px: Int) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8, samplesPerPixel: 4,
                               hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    let c = NSGraphicsContext(bitmapImageRep: rep)!.cgContext
    c.scaleBy(x: CGFloat(px) / 1024, y: CGFloat(px) / 1024)
    let tile = CGRect(x: 100, y: 100, width: 824, height: 824)
    let shape = CGPath(roundedRect: tile, cornerWidth: 186, cornerHeight: 186, transform: nil)
    c.saveGState()
    c.setShadow(offset: CGSize(width: 0, height: -10), blur: 24, color: gray(0, 0.28))
    c.addPath(shape); c.setFillColor(gray(0.97)); c.fillPath()
    c.restoreGState()
    c.saveGState()
    c.addPath(shape); c.clip()
    let paper = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: [gray(1), gray(0.925)] as CFArray, locations: nil)!
    c.drawLinearGradient(paper, start: CGPoint(x: 512, y: 924), end: CGPoint(x: 512, y: 100), options: [])
    c.restoreGState()
    func bar(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ color: CGColor) {
        let r = min(w, h) / 2
        c.addPath(CGPath(roundedRect: CGRect(x: x, y: y, width: w, height: h), cornerWidth: r, cornerHeight: r, transform: nil))
        c.setFillColor(color); c.fillPath()
    }
    let ink = gray(0.11)
    bar(226, 272, 330, 54, gray(0.80))
    bar(226, 394, 466, 54, gray(0.80))
    // It leans back from the way it's going, toward the caret.
    let fin = CGMutablePath()
    fin.move(to: CGPoint(x: 604, y: 486))
    fin.addCurve(to: CGPoint(x: 338, y: 772), control1: CGPoint(x: 590, y: 632), control2: CGPoint(x: 492, y: 742))
    fin.addCurve(to: CGPoint(x: 384, y: 486), control1: CGPoint(x: 420, y: 690), control2: CGPoint(x: 440, y: 576))
    fin.closeSubpath()
    c.addPath(fin); c.setFillColor(ink); c.setStrokeColor(ink); c.setLineWidth(20); c.setLineJoin(.round); c.drawPath(using: .fillStroke)
    bar(744, 326, 42, 190, CGColor(srgbRed: 0, green: 0.682, blue: 0.937, alpha: 1))
    return rep.representation(using: .png, properties: [:])!
}

for size in [16, 32, 128, 256, 512] {
    try draw(size).write(to: out.appendingPathComponent("icon_\(size)x\(size).png"))
    try draw(size * 2).write(to: out.appendingPathComponent("icon_\(size)x\(size)@2x.png"))
}
