import SwiftUI

extension Color {
    init(rgb: Int) {
        self.init(.sRGB, red: Double((rgb >> 16) & 255) / 255,
                  green: Double((rgb >> 8) & 255) / 255, blue: Double(rgb & 255) / 255)
    }
}

struct Palette {
    let ink: Color
    let edge: Color

    init(_ metric: Metric, scheme: ColorScheme, pressure: MemoryPressure? = nil) {
        let dark = scheme == .dark
        let silver = Color(white: dark ? 0.95 : 0.105)
        edge = Color(white: dark ? 0.62 : 0.45)
        if metric == .memory {
            ink = switch pressure {
            case .warning: Color(rgb: dark ? 0xFFD16A : 0x936100)
            case .critical: Color(rgb: dark ? 0xFF888B : 0xBE293B)
            case .normal: silver
            case nil: edge
            }
        } else {
            ink = silver
        }
    }
}

/// Both instruments map the same calibrated value onto 100 minor divisions.
/// All dimensions are in points. There is no animation timer.
struct InstrumentFace: View, Animatable {
    nonisolated var fraction: Double?
    let markings: [String]
    let style: PanelStyle
    var glass = false
    @Environment(\.colorScheme) private var scheme

    nonisolated var animatableData: Double {
        get { fraction ?? 0 }
        set { if fraction != nil { fraction = newValue } }
    }

    var body: some View {
        Canvas { context, size in
            let dark = scheme == .dark
            let ink = Color(white: dark ? 0.97 : 0.105)
            let label = Color(white: dark ? (glass ? 0.94 : 0.80) : (glass ? 0.15 : 0.28))
            let metal = Gradient(colors: dark
                ? [Color(white: 0.58), .white, Color(white: 0.79), .white]
                : [Color(white: 0.36), Color(white: 0.11), Color(white: 0.32), .black])
            let brush = GraphicsContext.Shading.linearGradient(
                metal, startPoint: CGPoint(x: 51, y: 160), endPoint: CGPoint(x: size.width - 55, y: 44))
            let round = style == .dial
            let pivot = CGPoint(x: size.width / 2, y: 146)
            let radius: CGFloat = 127
            let initial = 150.0, sweep = 240.0
            func position(_ fraction: Double, _ depth: CGFloat) -> CGPoint {
                if !round {
                    return CGPoint(x: 30 + (size.width - 60) * fraction, y: 157 + depth)
                }
                let angle = (initial + sweep * fraction) * .pi / 180
                return CGPoint(x: pivot.x + (radius - depth) * cos(angle),
                               y: pivot.y + (radius - depth) * sin(angle))
            }
            func track(_ fraction: Double, depth: CGFloat = 0) -> Path {
                var line = Path()
                if round {
                    line.addArc(center: pivot, radius: radius - depth, startAngle: .degrees(initial),
                                endAngle: .degrees(initial + sweep * fraction), clockwise: false)
                } else {
                    line.move(to: position(0, depth))
                    line.addLine(to: position(fraction, depth))
                }
                return line
            }

            // The rail is edged by two thin reflections; the broad highlight is
            // stationary, independent of both the pointer and the value trace.
            let finish = Gradient(colors: dark
                ? [0.17, 0.38, 0.23, 0.58, 0.27, 0.42, 0.15].map { Color(white: $0) }
                : [0.74, 0.96, 0.70, 0.98, 0.76, 0.93, 0.66].map { Color(white: $0) })
            let silver = GraphicsContext.Shading.linearGradient(finish,
                startPoint: CGPoint(x: 44, y: 20), endPoint: CGPoint(x: size.width - 40, y: 165))
            context.stroke(track(1), with: silver, style: StrokeStyle(lineWidth: 6.5, lineCap: .round))
            context.stroke(track(1, depth: -3.2), with: .color(.white.opacity(dark ? 0.17 : 0.86)), lineWidth: 0.55)
            context.stroke(track(1), with: .color(Color(white: dark ? 0.09 : 0.89)),
                           style: StrokeStyle(lineWidth: 3.6, lineCap: .round))
            if let fraction, fraction > 0 {
                context.stroke(track(fraction), with: brush, style: StrokeStyle(lineWidth: 2.65, lineCap: .round))
            }

            var minor = Path(), half = Path(), major = Path()
            for i in 0...100 {
                let tick = Double(i) / 100
                let prominent = i.isMultiple(of: 10)
                let middle = i.isMultiple(of: 5)
                let length: CGFloat = prominent ? 12 : (middle ? 7.5 : 4.5)
                var mark = Path()
                mark.move(to: position(tick, 7))
                mark.addLine(to: position(tick, 7 + length))
                if prominent { major.addPath(mark) }
                else if middle { half.addPath(mark) }
                else { minor.addPath(mark) }
            }
            context.stroke(minor, with: .color(ink.opacity(0.47)), lineWidth: 0.65)
            context.stroke(half, with: .color(ink.opacity(0.68)), lineWidth: 1)
            context.stroke(major, with: .color(ink.opacity(0.92)), lineWidth: 1.35)

            for (i, string) in markings.enumerated() {
                let f = Double(i) / Double(markings.count - 1)
                let network = markings.count == 6
                let numeral = Text(string).font(.system(size: network ? 9 : 10, weight: .medium, design: .monospaced))
                    .foregroundColor(label)
                context.draw(numeral, at: position(f, round ? (network ? 33 : 31) : 30), anchor: .center)
            }

            if let fraction {
                let point = position(fraction, 0)
                let tangent = round ? (initial + sweep * fraction) * .pi / 180 + .pi / 2 : 0
                var cursor = context
                cursor.translateBy(x: point.x, y: point.y)
                cursor.rotate(by: .radians(tangent))
                // A narrow polished arrowhead, with enough clearance to read
                // the nearest major tick even when the two coincide.
                var index = Path()
                index.move(to: CGPoint(x: -3.7, y: -8))
                index.addLine(to: CGPoint(x: 3.7, y: -8))
                index.addLine(to: CGPoint(x: 0, y: 4))
                index.closeSubpath()
                cursor.stroke(index, with: .color(dark ? .black : .white),
                              style: StrokeStyle(lineWidth: 2.2, lineJoin: .round))
                cursor.fill(index, with: .color(ink))
                cursor.stroke(index, with: .color(ink), style: StrokeStyle(lineWidth: 1, lineJoin: .round))
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
