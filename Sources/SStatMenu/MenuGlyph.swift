import AppKit

/// Template artwork in an 18 pt square, drawn on demand at the display scale.
/// The paths use top-left coordinates, including in the menu bar.
enum MenuGlyph: String, CaseIterable, Identifiable, Sendable {
    case dial, orbit, bars
    var id: Self { self }
    var label: String {
        switch self {
        case .dial: "仪表"
        case .orbit: "圆环"
        case .bars: "短柱"
        }
    }

    func image(percent: Int? = nil, side: CGFloat = 18) -> NSImage {
        let level = percent.map { min(100, max(0, $0)) }
        let image = NSImage(size: CGSize(width: side, height: side), flipped: true) { _ in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            context.saveGState()
            defer { context.restoreGState() }
            context.scaleBy(x: side / 18, y: side / 18)
            draw(in: context, percent: level)
            return true
        }
        image.isTemplate = true
        return image
    }

    func draw(in context: CGContext, percent: Int? = nil) {
        context.saveGState()
        defer { context.restoreGState() }
        context.setLineCap(.round)
        context.setLineJoin(.round)
        switch self {
        case .dial:
            let pivot = CGPoint(x: 9, y: 10.3)
            func point(_ radius: CGFloat, _ angle: CGFloat) -> CGPoint {
                CGPoint(x: pivot.x + radius * cos(angle), y: pivot.y + radius * sin(angle))
            }
            let start = CGFloat.pi * 5 / 6, sweep = CGFloat.pi * 4 / 3
            context.setLineWidth(1.85)
            context.addArc(center: pivot, radius: 7.1, startAngle: start,
                           endAngle: start + sweep, clockwise: false)
            context.strokePath()
            context.setLineWidth(1.25)
            for i in 1...3 {
                let angle = start + sweep * CGFloat(i) / 4
                context.move(to: point(6.05, angle))
                context.addLine(to: point(6.85, angle))
            }
            context.strokePath()
            // Do not imply a percentage for a missing or categorical reading.
            if let percent {
                context.move(to: pivot)
                context.addLine(to: point(3.85, start + sweep * CGFloat(percent) / 100))
                context.setLineWidth(1.65)
                context.strokePath()
            }
            context.fillEllipse(in: CGRect(x: 7.33, y: 8.63, width: 3.34, height: 3.34))
        case .orbit:
            let center = CGPoint(x: 9, y: 9)
            let ring = CGRect(x: 2.2, y: 2.2, width: 13.6, height: 13.6)
            context.setLineWidth(2)
            // A dot and a thin unbroken outline when the metric has no denominator.
            context.setAlpha(percent == nil ? 0.80 : 0.26)
            context.strokeEllipse(in: ring)
            context.setAlpha(1)
            if let percent, percent > 0 {
                context.addArc(center: center, radius: 6.8, startAngle: -.pi / 2,
                               endAngle: .pi * (CGFloat(percent) / 50 - 0.5), clockwise: false)
                context.strokePath()
            }
            context.fillEllipse(in: CGRect(x: 6.9, y: 6.9, width: 4.2, height: 4.2))
        case .bars:
            context.setLineWidth(2.65)
            for (x, height) in [(1.7, 2.9), (5.65, 6.2), (9.65, 9.6), (13.65, 4.9)] {
                context.move(to: CGPoint(x: x, y: 13.8))
                context.addLine(to: CGPoint(x: x + 0.265 * height, y: 13.8 - height))
            }
            context.strokePath()
        }
    }
}

struct MenuMark: Equatable {
    let glyph: MenuGlyph
    let percent: Int?

    init(glyph: MenuGlyph, mode: StatusMode, sample: SystemSample?) {
        self.glyph = glyph
        let ratio: Double? = switch mode {
        case .cpu: sample?.cpu
        case .memory: sample?.memoryRatio
        case .pressure, .network, .icon: nil
        }
        if glyph != .bars, let ratio, ratio.isFinite {
            percent = Int((min(1, max(0, ratio)) * 100).rounded(.toNearestOrEven))
        } else {
            percent = nil
        }
    }

    var image: NSImage { glyph.image(percent: percent) }
}
