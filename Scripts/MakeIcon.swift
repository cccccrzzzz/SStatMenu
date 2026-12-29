import AppKit
import CoreGraphics

// All artwork uses a 1024-point, bottom-left origin. Rasterize large and small
// variants separately so the signal stays legible in Finder's list view.
let sRGB = CGColorSpace(name: CGColorSpace.sRGB)!
let bounds = CGRect(x: 0, y: 0, width: 1024, height: 1024)

func ink(_ rgb: Int, _ alpha: CGFloat = 1) -> CGColor {
    NSColor(srgbRed: CGFloat((rgb >> 16) & 255) / 255,
            green: CGFloat((rgb >> 8) & 255) / 255,
            blue: CGFloat(rgb & 255) / 255, alpha: alpha).cgColor
}

func bitmap(_ pixels: Int) -> CGContext {
    CGContext(data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: 0,
              space: sRGB, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
}

extension CGContext {
    func inside(_ path: CGPath, draw: () -> Void) {
        saveGState()
        addPath(path)
        clip()
        draw()
        restoreGState()
    }

    func wash(_ colors: [CGColor], from start: CGPoint, to end: CGPoint) {
        let gradient = CGGradient(colorsSpace: sRGB, colors: colors as CFArray, locations: nil)!
        drawLinearGradient(gradient, start: start, end: end,
                           options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    }

    func glow(_ rgb: Int, _ opacity: CGFloat, at point: CGPoint, radius: CGFloat) {
        let colors = [ink(rgb, opacity), ink(rgb, 0)] as CFArray
        let gradient = CGGradient(colorsSpace: sRGB, colors: colors, locations: nil)!
        drawRadialGradient(gradient, startCenter: point, startRadius: 0,
                           endCenter: point, endRadius: radius, options: [])
    }

    // Clip to the object, then cast the shadow of its inverse back onto the edge.
    func edge(_ path: CGPath, offset: CGSize, blur: CGFloat, color: CGColor) {
        inside(path) {
            let scale = ctm.a
            setShadow(offset: CGSize(width: offset.width * scale, height: offset.height * scale),
                      blur: blur * scale, color: color)
            setFillColor(ink(0))
            addRect(bounds.insetBy(dx: -128, dy: -128))
            addPath(path)
            drawPath(using: .eoFill)
        }
    }
}

func tilePath() -> CGPath {
    let path = CGMutablePath()
    path.move(to: CGPoint(x: 374, y: 924))
    // Three tangent Béziers per corner ease from a flat side into the curve.
    for index in 0..<4 {
        let t = CGAffineTransform(translationX: 512, y: 512)
            .rotated(by: -CGFloat(index) * .pi / 2)
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y).applying(t) }
        path.addLine(to: p(138, 412))
        path.addCurve(to: p(315, 387), control1: p(226, 412), control2: p(266, 412))
        path.addCurve(to: p(387, 315), control1: p(346, 371), control2: p(371, 346))
        path.addCurve(to: p(412, 138), control1: p(412, 266), control2: p(412, 226))
    }
    path.closeSubpath()
    return path
}

func signalPath() -> CGPath {
    let wave = CGMutablePath()
    wave.move(to: CGPoint(x: 220, y: 503))
    wave.addLine(to: CGPoint(x: 269, y: 503))
    wave.addCurve(to: CGPoint(x: 399, y: 708), control1: CGPoint(x: 335, y: 503),
                  control2: CGPoint(x: 336, y: 708))
    wave.addCurve(to: CGPoint(x: 536, y: 316), control1: CGPoint(x: 463, y: 708),
                  control2: CGPoint(x: 473, y: 316))
    wave.addCurve(to: CGPoint(x: 674, y: 609), control1: CGPoint(x: 604, y: 316),
                  control2: CGPoint(x: 610, y: 609))
    wave.addCurve(to: CGPoint(x: 770, y: 503), control1: CGPoint(x: 716, y: 609),
                  control2: CGPoint(x: 727, y: 503))
    wave.addLine(to: CGPoint(x: 804, y: 503))
    return wave
}

func render(compact: Bool) -> CGImage {
    let pixels = compact ? 256 : 2048
    let context = bitmap(pixels)
    let scale = CGFloat(pixels) / bounds.width
    context.scaleBy(x: scale, y: scale)
    let tile = tilePath()
    let signal = signalPath()
    let width: CGFloat = compact ? 99 : 84
    func tube(_ lineWidth: CGFloat) -> CGPath {
        // Inset a wider stroke to round the inside of each tight bend.
        let outer = signal.copy(strokingWithWidth: lineWidth + 20, lineCap: .round,
                                lineJoin: .round, miterLimit: 1).normalized(using: .winding)
        let rim = outer.copy(strokingWithWidth: 20, lineCap: .round, lineJoin: .round, miterLimit: 1)
        return outer.subtracting(rim, using: .winding)
    }

    // A soft contact shadow remains outside the navy glass.
    context.saveGState()
    context.setShadow(offset: CGSize(width: 0, height: -13 * scale), blur: 24 * scale,
                      color: ink(0x021336, 0.36))
    context.setFillColor(ink(0x061331))
    context.addPath(tile)
    context.fillPath()
    context.restoreGState()
    context.inside(tile) {
        context.wash([ink(0x234E91), ink(0x0C2451), ink(0x04102D), ink(0x092C52)],
                     from: CGPoint(x: 302, y: 925), to: CGPoint(x: 659, y: 106))
        context.glow(0x608BFF, 0.37, at: CGPoint(x: 148, y: 823), radius: 460)
        context.glow(0x008BAF, 0.28, at: CGPoint(x: 838, y: 117), radius: 470)
        context.glow(0x012149, 0.50, at: CGPoint(x: 334, y: 349), radius: 422)
        context.edge(tile, offset: CGSize(width: 3, height: -8), blur: 32, color: ink(0x7BB9FF, 0.36))
        context.edge(tile, offset: CGSize(width: 0, height: 10), blur: 16, color: ink(0x00152D, 0.6))

        // Grazing light on the outer bevel and a faint reflection of the signal.
        let rim = tile.copy(strokingWithWidth: 10, lineCap: .butt, lineJoin: .round, miterLimit: 1)
        context.inside(rim) {
            context.wash([ink(0xE4FFFF, 0.86), ink(0x92CCFF, 0.27), ink(0x367CCE, 0.09),
                          ink(0x88F9FF, 0.48)], from: CGPoint(x: 265, y: 908),
                         to: CGPoint(x: 735, y: 112))
        }
        context.saveGState()
        context.setShadow(offset: .zero, blur: 84 * scale, color: ink(0x11FBDD, 0.58))
        context.setFillColor(ink(0x146679))
        context.addPath(tube(width - 4))
        context.fillPath()
        context.restoreGState()
    }

    // The darker, offset silhouette is the refracted lower edge of the wave.
    let face = tube(width)
    let high = CGPoint(x: 455, y: 748)
    let low = CGPoint(x: 570, y: 274)
    if !compact {
        context.saveGState()
        context.translateBy(x: 0, y: -11)
        context.setShadow(offset: CGSize(width: 0, height: -14 * scale), blur: 20 * scale,
                          color: ink(0x000B2A, 0.68))
        context.addPath(face)
        context.setFillColor(ink(0x007B9D))
        context.fillPath()
        context.setShadow(offset: .zero, blur: 0, color: nil)
        context.inside(face) {
            context.wash([ink(0x159E98), ink(0x006B88), ink(0x39BCD8)], from: high, to: low)
            context.glow(0x6DFFF4, 0.73, at: CGPoint(x: 570, y: 254), radius: 107)
            context.glow(0x42D8F9, 0.68, at: CGPoint(x: 211, y: 455), radius: 82)
        }
        context.restoreGState()
    }
    context.inside(face) {
        context.wash([ink(0xF4FFFE), ink(0x87FFE0), ink(0x38F5DA), ink(0x32DAFF)],
                     from: high, to: low)
        if !compact {
            context.inside(tube(width - 7)) {
                context.wash([ink(0x9CFFDF), ink(0x3CF4B9), ink(0x00C9B7), ink(0x13ABE8)],
                             from: high, to: low)
                context.glow(0xBDFFEF, 0.90, at: CGPoint(x: 222, y: 529), radius: 153)
                context.glow(0xACFFDC, 0.90, at: CGPoint(x: 671, y: 657), radius: 141)
                context.glow(0x72FFF9, 0.90, at: CGPoint(x: 811, y: 502), radius: 106)
                // A single window reflection continues across both crests.
                let light = CGMutablePath()
                light.move(to: CGPoint(x: 0, y: 385))
                light.addCurve(to: CGPoint(x: 1024, y: 652), control1: CGPoint(x: 316, y: 435),
                               control2: CGPoint(x: 437, y: 633))
                light.addLine(to: CGPoint(x: 1024, y: 1024))
                light.addLine(to: CGPoint(x: 0, y: 1024))
                light.closeSubpath()
                context.inside(light) {
                    context.wash([ink(0xF1FFFB, 0.34), ink(0xE6FFFC, 0.04)],
                                 from: CGPoint(x: 449, y: 550), to: CGPoint(x: 397, y: 745))
                }
            }
            context.edge(face, offset: CGSize(width: -5, height: 13), blur: 18, color: ink(0x005D93, 0.45))
            context.edge(face, offset: CGSize(width: 6, height: -9), blur: 13, color: ink(0xE8FFFF, 0.85))
            context.edge(face, offset: CGSize(width: -1, height: 3), blur: 5, color: ink(0x9CFFFF, 0.86))
            context.glow(0xFFFFFF, 0.81, at: CGPoint(x: 364, y: 743), radius: 53)
            context.glow(0xE8FFFF, 0.84, at: CGPoint(x: 658, y: 654), radius: 37)
        }
    }
    return context.makeImage()!
}

guard CommandLine.arguments.count == 2 else {
    fputs("Usage: swift MakeIcon.swift <output.iconset>\n", stderr)
    exit(2)
}
let output = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
let large = render(compact: false)
let small = render(compact: true)
for points in [16, 32, 128, 256, 512] {
    for multiplier in [1, 2] {
        let pixels = points * multiplier
        let raster = bitmap(pixels)
        raster.interpolationQuality = .high
        raster.draw(pixels <= 32 ? small : large, in: CGRect(x: 0, y: 0, width: pixels, height: pixels))
        let image = NSBitmapImageRep(cgImage: raster.makeImage()!)
        let suffix = multiplier == 2 ? "@2x" : ""
        let name = "icon_\(points)x\(points)\(suffix).png"
        guard let png = image.representation(using: .png, properties: [:]) else {
            throw CocoaError(.fileWriteUnknown)
        }
        try png.write(to: output.appendingPathComponent(name))
    }
}
