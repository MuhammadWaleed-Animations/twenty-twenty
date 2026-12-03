import AppKit

// Renders the app icon into an .iconset folder at all required sizes
let style = CommandLine.arguments.count > 2 ? CommandLine.arguments[2] : "ocean"

func render(_ px: Int) -> Data {
    let s = CGFloat(px), k = s / 1024
    let cs = CGColorSpace(name: CGColorSpace.sRGB)!
    let ctx = CGContext(data: nil, width: px, height: px, bitsPerComponent: 8, bytesPerRow: 0, space: cs,
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    func c(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> CGColor { CGColor(srgbRed: r, green: g, blue: b, alpha: a) }

    // Squircle tile with drop shadow
    let tile = CGRect(x: 100 * k, y: 100 * k, width: 824 * k, height: 824 * k)
    let tilePath = CGPath(roundedRect: tile, cornerWidth: 185 * k, cornerHeight: 185 * k, transform: nil)
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -10 * k), blur: 28 * k, color: c(0, 0, 0, 0.35))
    ctx.addPath(tilePath); ctx.setFillColor(c(0.05, 0.2, 0.35)); ctx.fillPath()
    ctx.restoreGState()

    ctx.saveGState()
    ctx.addPath(tilePath); ctx.clip()
    let palettes: [String: [CGColor]] = [
        "ocean": [c(0.04, 0.72, 0.68), c(0.09, 0.36, 0.78), c(0.18, 0.16, 0.52)],
        "sunset": [c(1.0, 0.72, 0.3), c(0.96, 0.38, 0.42), c(0.55, 0.2, 0.55)],
        "forest": [c(0.55, 0.85, 0.45), c(0.13, 0.6, 0.45), c(0.05, 0.3, 0.3)],
        "night": [c(0.2, 0.22, 0.3), c(0.1, 0.11, 0.17), c(0.04, 0.05, 0.09)],
    ]
    let bg = CGGradient(colorsSpace: cs, colors: (palettes[style] ?? palettes["ocean"]!) as CFArray,
                        locations: [0, 0.55, 1])!
    ctx.drawLinearGradient(bg, start: CGPoint(x: tile.minX, y: tile.maxY), end: CGPoint(x: tile.maxX, y: tile.minY), options: [])
    // Soft top glow
    let glow = CGGradient(colorsSpace: cs, colors: [c(1, 1, 1, 0.22), c(1, 1, 1, 0)] as CFArray, locations: [0, 1])!
    ctx.drawRadialGradient(glow, startCenter: CGPoint(x: 512 * k, y: 900 * k), startRadius: 0,
                           endCenter: CGPoint(x: 512 * k, y: 900 * k), endRadius: 520 * k, options: [])

    // Countdown ring around the eye (20 of 60 marks lit)
    let center = CGPoint(x: 512 * k, y: 512 * k)
    let showRing = style != "sunset"
    for i in 0..<(showRing ? 60 : 0) {
        let a = CGFloat.pi / 2 - CGFloat(i) / 60 * 2 * .pi
        let r1: CGFloat = 330 * k, r2: CGFloat = (i % 5 == 0 ? 296 : 310) * k
        ctx.move(to: CGPoint(x: center.x + cos(a) * r1, y: center.y + sin(a) * r1))
        ctx.addLine(to: CGPoint(x: center.x + cos(a) * r2, y: center.y + sin(a) * r2))
        let lit = style == "night" ? c(0.3, 0.95, 0.6) : c(1, 1, 1, 0.95)
        ctx.setStrokeColor(i < 20 ? lit : c(1, 1, 1, 0.28))
        ctx.setLineWidth((i % 5 == 0 ? 12 : 7) * k)
        ctx.setLineCap(.round)
        ctx.strokePath()
    }

    // Eye: almond shape
    let w: CGFloat = 230 * k, h: CGFloat = 135 * k
    let eye = CGMutablePath()
    eye.move(to: CGPoint(x: center.x - w, y: center.y))
    eye.addQuadCurve(to: CGPoint(x: center.x + w, y: center.y), control: CGPoint(x: center.x, y: center.y + h * 2))
    eye.addQuadCurve(to: CGPoint(x: center.x - w, y: center.y), control: CGPoint(x: center.x, y: center.y - h * 2))
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -6 * k), blur: 18 * k, color: c(0, 0, 0, 0.3))
    ctx.addPath(eye); ctx.setFillColor(c(1, 1, 1)); ctx.fillPath()
    ctx.restoreGState()

    // Iris, pupil, highlight (clipped to the eye)
    ctx.saveGState()
    ctx.addPath(eye); ctx.clip()
    let ir: CGFloat = 108 * k
    let irisColors: [String: [CGColor]] = [
        "sunset": [c(1.0, 0.65, 0.3), c(0.85, 0.3, 0.4)],
        "forest": [c(0.5, 0.85, 0.4), c(0.1, 0.5, 0.35)],
        "night": [c(0.35, 1.0, 0.65), c(0.05, 0.55, 0.4)],
    ]
    let iris = CGGradient(colorsSpace: cs, colors: (irisColors[style] ?? [c(0.1, 0.8, 0.75), c(0.08, 0.38, 0.75)]) as CFArray, locations: [0, 1])!
    ctx.addEllipse(in: CGRect(x: center.x - ir, y: center.y - ir, width: ir * 2, height: ir * 2)); ctx.clip()
    ctx.drawRadialGradient(iris, startCenter: center, startRadius: 0, endCenter: center, endRadius: ir, options: [])
    ctx.restoreGState()
    let pr: CGFloat = 48 * k
    ctx.addEllipse(in: CGRect(x: center.x - pr, y: center.y - pr, width: pr * 2, height: pr * 2))
    ctx.setFillColor(c(0.06, 0.08, 0.18)); ctx.fillPath()
    let hr: CGFloat = 22 * k
    ctx.addEllipse(in: CGRect(x: center.x + 26 * k, y: center.y + 26 * k, width: hr * 2, height: hr * 2))
    ctx.setFillColor(c(1, 1, 1, 0.9)); ctx.fillPath()
    ctx.restoreGState()

    return NSBitmapImageRep(cgImage: ctx.makeImage()!).representation(using: .png, properties: [:])!
}

let out = URL(fileURLWithPath: CommandLine.arguments[1])
try? FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
for base in [16, 32, 128, 256, 512] {
    try! render(base).write(to: out.appendingPathComponent("icon_\(base)x\(base).png"))
    try! render(base * 2).write(to: out.appendingPathComponent("icon_\(base)x\(base)@2x.png"))
}
