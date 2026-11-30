// Renders the WiFi Pulse app icon (macOS icon grid: 1024 canvas, 824 body, continuous corners).
// Usage: swift render-icon.swift <output-dir>
// Produces the asset-catalog PNGs plus separate background/glyph layers for Icon Composer.
import AppKit
import CoreGraphics

let out = URL(fileURLWithPath: CommandLine.arguments[1])

func rgb(_ hex: UInt32, _ a: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255, alpha: a)
}

/// Apple-style squircle: a superellipse (n = 5) closely matches the macOS icon shape.
func squircle(_ r: CGRect) -> CGPath {
    let p = CGMutablePath(); let n = 4.2
    let cx = r.midX, cy = r.midY, a = r.width / 2, b = r.height / 2
    for i in 0...720 {
        let t = Double(i) / 720 * 2 * .pi
        let c = cos(t), s = sin(t)
        let x = cx + a * CGFloat(copysign(pow(abs(c), 2 / n), c))
        let y = cy + b * CGFloat(copysign(pow(abs(s), 2 / n), s))
        i == 0 ? p.move(to: CGPoint(x: x, y: y)) : p.addLine(to: CGPoint(x: x, y: y))
    }
    p.closeSubpath(); return p
}

enum Layer { case full, background, glyph }

func render(px: Int, layer: Layer = .full) -> CGImage {
    let s = CGFloat(px) / 1024
    let ctx = CGContext(data: nil, width: px, height: px, bitsPerComponent: 8, bytesPerRow: 0,
                        space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.scaleBy(x: s, y: s)
    ctx.interpolationQuality = .high
    let small = px <= 64
    // Layers for Icon Composer are full-bleed; the system applies the shape and glass.
    let body = layer == .full ? CGRect(x: 100, y: 100, width: 824, height: 824) : CGRect(x: 0, y: 0, width: 1024, height: 1024)
    let shape = squircle(body)

    if layer != .glyph {
        // Drop shadow (HIG: soft, directly below).
        if layer == .full {
            ctx.saveGState()
            ctx.setShadow(offset: CGSize(width: 0, height: -12), blur: 28, color: rgb(0x000000, 0.35))
            ctx.addPath(shape); ctx.setFillColor(rgb(0x0B2A44)); ctx.fillPath()
            ctx.restoreGState()
        }
        ctx.saveGState(); ctx.addPath(shape); ctx.clip()
        // Night-to-teal diagonal gradient.
        let bg = CGGradient(colorsSpace: nil, colors: [rgb(0x0A1F3C), rgb(0x0C4A6B), rgb(0x10A39A)] as CFArray,
                            locations: [0, 0.55, 1])!
        ctx.drawLinearGradient(bg, start: CGPoint(x: body.minX, y: body.maxY), end: CGPoint(x: body.maxX, y: body.minY), options: [])
        // Soft mint glow where the signal originates.
        let glow = CGGradient(colorsSpace: nil, colors: [rgb(0x5FF2D6, 0.55), rgb(0x5FF2D6, 0)] as CFArray, locations: [0, 1])!
        ctx.drawRadialGradient(glow, startCenter: CGPoint(x: 512, y: 370), startRadius: 0,
                               endCenter: CGPoint(x: 512, y: 370), endRadius: 430, options: [])
        if layer == .full {
            // Glass edge: brighter top rim, fading down.
            ctx.addPath(shape); ctx.setLineWidth(6)
            ctx.replacePathWithStrokedPath(); ctx.clip()
            let rim = CGGradient(colorsSpace: nil, colors: [rgb(0xFFFFFF, 0.45), rgb(0xFFFFFF, 0.0)] as CFArray, locations: [0, 0.5])!
            ctx.drawLinearGradient(rim, start: CGPoint(x: 512, y: body.maxY), end: CGPoint(x: 512, y: body.minY), options: [])
        }
        ctx.restoreGState()
    }

    if layer != .background {
        ctx.saveGState()
        if layer == .full { ctx.addPath(shape); ctx.clip() }
        let origin = CGPoint(x: 512, y: 340)       // dot centre (CG origin is bottom-left)

        // Pulse echo: a faint ring around the whole glyph (dropped at tiny sizes).
        if !small {
            ctx.setStrokeColor(rgb(0x7CF5DE, 0.35)); ctx.setLineWidth(10)
            ctx.addArc(center: origin, radius: 400, startAngle: .pi * 0.17, endAngle: .pi * 0.83, clockwise: false)
            ctx.strokePath()
        }

        // Three Wi-Fi arcs + dot, white with a gentle vertical tint.
        let width: CGFloat = small ? 74 : 62
        let radii: [CGFloat] = small ? [150, 255, 360] : [140, 240, 340]
        let spread = CGFloat.pi * 0.25          // ±45° from vertical
        let glyph = CGMutablePath()
        for r in radii {
            let arc = CGMutablePath()
            arc.addArc(center: origin, radius: r, startAngle: .pi / 2 - spread, endAngle: .pi / 2 + spread, clockwise: false)
            glyph.addPath(arc.copy(strokingWithWidth: width, lineCap: .round, lineJoin: .round, miterLimit: 1))
        }
        glyph.addEllipse(in: CGRect(x: origin.x - (small ? 50 : 44), y: origin.y - (small ? 50 : 44),
                                    width: small ? 100 : 88, height: small ? 100 : 88))
        // Subtle shadow lifts the glyph off the glass.
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: -8), blur: 18, color: rgb(0x021428, 0.45))
        ctx.addPath(glyph); ctx.setFillColor(rgb(0xFFFFFF)); ctx.fillPath()
        ctx.restoreGState()
        ctx.addPath(glyph); ctx.clip()
        let tint = CGGradient(colorsSpace: nil, colors: [rgb(0xFFFFFF), rgb(0xD3FBF2)] as CFArray, locations: [0.35, 1])!
        ctx.drawLinearGradient(tint, start: CGPoint(x: 512, y: 700), end: CGPoint(x: 512, y: 240), options: [])
        ctx.restoreGState()
    }
    return ctx.makeImage()!
}

func write(_ img: CGImage, _ name: String) {
    let rep = NSBitmapImageRep(cgImage: img)
    try! rep.representation(using: .png, properties: [:])!.write(to: out.appendingPathComponent(name))
}

let specs: [(Int, String, Int)] = [(16, "1x", 16), (16, "2x", 32), (32, "1x", 32), (32, "2x", 64), (128, "1x", 128),
                                   (128, "2x", 256), (256, "1x", 256), (256, "2x", 512), (512, "1x", 512), (512, "2x", 1024)]
var images: [String] = []
for (pt, scale, px) in specs {
    let name = "icon_\(pt)x\(pt)@\(scale).png"
    write(render(px: px), name)
    images.append(#"{"filename":"\#(name)","idiom":"mac","scale":"\#(scale)","size":"\#(pt)x\#(pt)"}"#)
}
try! "{\"images\":[\(images.joined(separator: ","))],\"info\":{\"author\":\"xcode\",\"version\":1}}"
    .write(to: out.appendingPathComponent("Contents.json"), atomically: true, encoding: .utf8)
write(render(px: 1024), "AppIcon-1024.png")
write(render(px: 1024, layer: .background), "layer-background.png")
write(render(px: 1024, layer: .glyph), "layer-glyph.png")
print("ok")
