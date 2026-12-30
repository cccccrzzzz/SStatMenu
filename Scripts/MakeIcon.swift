import AppKit
import CoreGraphics

// All artwork uses a 1024-point, bottom-left origin. Rasterize large and small
// variants separately so the dial stays legible in Finder's list view.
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

func render(compact: Bool) -> CGImage {
    let pixels = compact ? 256 : 2048
    let context = bitmap(pixels)
    let scale = CGFloat(pixels) / bounds.width
    context.scaleBy(x: scale, y: scale)
    let tile = tilePath()
    let center = CGPoint(x: 512, y: compact ? 470 : 512)

    func circle(_ radius: CGFloat) -> CGPath {
        CGPath(ellipseIn: CGRect(x: center.x - radius, y: center.y - radius,
                                 width: radius * 2, height: radius * 2), transform: nil)
    }
    func point(_ radius: CGFloat, _ degrees: CGFloat) -> CGPoint {
        let angle = degrees * .pi / 180
        return CGPoint(x: center.x + cos(angle) * radius, y: center.y + sin(angle) * radius)
    }
    func surface(_ radius: CGFloat, _ colors: [Int], angle: CGFloat = 128) {
        context.inside(circle(radius)) {
            context.wash(colors.map { ink($0) }, from: point(radius, angle), to: point(radius, angle + 180))
        }
    }
    func shadow(_ path: CGPath, y: CGFloat, blur: CGFloat) {
        context.saveGState()
        context.setShadow(offset: CGSize(width: 0, height: y * scale), blur: blur * scale,
                          color: ink(0, 0.70))
        context.addPath(path)
        context.setFillColor(ink(0x111113))
        context.fillPath()
        context.restoreGState()
    }

    shadow(tile, y: -12, blur: 25)
    context.inside(tile) {
        context.wash([ink(0x505054), ink(0x28282C), ink(0x121214), ink(0x29292B)],
                     from: CGPoint(x: 260, y: 930), to: CGPoint(x: 676, y: 100))
        context.glow(0xFFFFFF, 0.14, at: CGPoint(x: 155, y: 865), radius: 410)
        context.edge(tile, offset: CGSize(width: 2, height: -8), blur: 23, color: ink(0xFFFFFF, 0.22))
        context.edge(tile, offset: CGSize(width: 0, height: 10), blur: 17, color: ink(0, 0.78))
        let edge = tile.copy(strokingWithWidth: 8, lineCap: .round, lineJoin: .round, miterLimit: 1)
        context.inside(edge) {
            context.wash([ink(0xFFFFFF, 0.65), ink(0xF5F5F5, 0.09), ink(0xFFFFFF, 0.28)],
                         from: CGPoint(x: 341, y: 890), to: CGPoint(x: 727, y: 120))
        }
    }

    let handAngle: CGFloat = 52
    if compact {
        // At 16 and 32 px the open scale and hand carry the entire silhouette.
        context.setLineWidth(75)
        context.setLineCap(.round)
        context.setStrokeColor(ink(0xFAFAFC))
        context.addArc(center: center, radius: 305, startAngle: .pi * 7/6, endAngle: -.pi/6, clockwise: true)
        context.strokePath()
    } else {
        // Alternating bevels give the satin silver rim a bright upper lip
        // and a dark contact line against the recessed dial.
        shadow(circle(351), y: -13, blur: 20)
        surface(351, [0x050506, 0x29292B, 0x646466], angle: 90)
        surface(345, [0xFFFFFF, 0x9C9CA1, 0xF1F1F4, 0x616165, 0xCCCCCF, 0x68686B])
        surface(339, [0xF9F9FA, 0xC6C6C8, 0x7A7A7E, 0xD8D8DA, 0xF9F9FA, 0xA3A3A7, 0xECECEF], angle: 41)
        surface(317, [0x626267, 0xAFAFB2, 0x363638, 0xEEEEF0])
        surface(311, [0x070709, 0x37373A, 0x68686B])
        surface(304, [0x424245, 0x222224, 0x111113, 0x1F1F22], angle: 112)
        context.edge(circle(304), offset: CGSize(width: 2, height: -10), blur: 24, color: ink(0, 0.85))
        context.inside(circle(302)) {
            context.glow(0xFFFFFF, 0.09, at: point(140, 127), radius: 260)
        }
    }

    let divisions = compact ? 4 : 60
    for index in 0...divisions {
        let degrees = 210 - 240 * CGFloat(index) / CGFloat(divisions)
        let major = compact || index.isMultiple(of: 6)
        let half = index.isMultiple(of: 3)
        let outer: CGFloat = compact ? 293 : 275
        let inner: CGFloat = compact ? 217 : (major ? 220 : (half ? 242 : 254))
        context.move(to: point(inner, degrees))
        context.addLine(to: point(outer, degrees))
        context.setLineWidth(compact ? 44 : (major ? 14 : (half ? 6 : 4)))
        context.setLineCap(compact ? .round : .butt)
        context.setStrokeColor(ink(major ? 0xFDFDFF : 0xBCBCC1))
        context.strokePath()
    }

    if compact {
        context.setLineWidth(66)
        context.setLineCap(.round)
        context.setStrokeColor(ink(0xFFFFFF))
        context.move(to: center)
        context.addLine(to: point(210, handAngle))
        context.strokePath()
        context.addPath(circle(74))
        context.setFillColor(ink(0xFFFFFF))
        context.fillPath()
    } else {
        // The two polished facets meet along the centre of the hand.
        let hand = CGMutablePath()
        let tip = point(235, handAngle)
        let back = point(86, handAngle + 180)
        let left = point(35, handAngle + 90)
        hand.move(to: tip)
        hand.addLine(to: left)
        hand.addLine(to: back)
        hand.addLine(to: point(35, handAngle - 90))
        hand.closeSubpath()
        shadow(hand, y: -9, blur: 9)
        context.inside(hand) {
            context.wash([ink(0xFFFFFF), ink(0xA1A1A4), ink(0xFFFFFF)], from: back, to: tip)
            context.move(to: tip)
            context.addLine(to: left)
            context.addLine(to: back)
            context.setFillColor(ink(0xFFFFFF, 0.94))
            context.fillPath()
        }
        shadow(circle(58), y: -7, blur: 10)
        surface(57, [0xF7F7F8, 0x87878A, 0xDDDDDE, 0xF5F5F7, 0x808084])
        surface(49, [0x808083, 0xF0F0F2, 0xABABAD, 0xFFFFFF], angle: 42)
        surface(36, [0x09090B, 0x626265], angle: 95)
        surface(32, [0x4A4A4F, 0x252529, 0x101011])
        // A small four-stroke signature echoes the alternate menu mark.
        context.setLineCap(.round)
        context.setStrokeColor(ink(0xCECED1))
        context.setLineWidth(13)
        for (i, height) in [14.0, 29.0, 47.0, 23.0].enumerated() {
            let x = 475 + CGFloat(i) * 21
            context.move(to: CGPoint(x: x, y: 308))
            context.addLine(to: CGPoint(x: x + height * 0.265, y: 308 + height))
        }
        context.strokePath()

        // A sapphire window sits over the face. Keep the reflection above
        // the pivot and the scale clear at normal Finder sizes.
        context.inside(circle(304)) {
            let reflection = CGMutablePath()
            reflection.move(to: CGPoint(x: 185, y: 442))
            reflection.addCurve(to: CGPoint(x: 791, y: 795),
                                control1: CGPoint(x: 338, y: 620),
                                control2: CGPoint(x: 612, y: 540))
            reflection.addLine(to: CGPoint(x: 830, y: 880))
            reflection.addLine(to: CGPoint(x: 183, y: 869))
            reflection.closeSubpath()
            context.inside(reflection) {
                context.wash([ink(0xEDF5FF, 0.30), ink(0xFFFFFF, 0.065), ink(0xFFFFFF, 0)],
                             from: point(286, 133), to: point(158, -50))
            }
            context.glow(0xD9EBFF, 0.17, at: point(307, -63), radius: 200)
            let lip = circle(300).copy(strokingWithWidth: 8, lineCap: .round, lineJoin: .round, miterLimit: 1)
            context.inside(lip) {
                context.wash([ink(0xFFFFFF, 0.86), ink(0xFFFFFF, 0.04), ink(0xFFFFFF, 0),
                              ink(0xDAF2FF, 0.05), ink(0xE1F1FF, 0.61)],
                             from: point(299, 135), to: point(299, -45))
            }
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
