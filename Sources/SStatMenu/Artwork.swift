import SwiftUI

private extension Color {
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
        let pair: (Int, Int) = switch metric {
        case .cpu: dark ? (0x63E8D8, 0x62A6FF) : (0x007B77, 0x316AD4)
        case .network: dark ? (0x77C8FF, 0xBD9AFF) : (0x0863BE, 0x7541C5)
        case .disk: dark ? (0xFFBF80, 0xFD8294) : (0xA75016, 0xC13763)
        case .memory:
            switch pressure {
            case .normal: dark ? (0x78ECB0, 0x2ECAC3) : (0x08764D, 0x057995)
            case .warning: dark ? (0xFFDA6A, 0xFF9859) : (0x906000, 0xBA4B03)
            case .critical: dark ? (0xFF8387, 0xFF659F) : (0xBE293B, 0xB42461)
            case nil: dark ? (0xC7CAD4, 0x8E99AC) : (0x505969, 0x707885)
            }
        }
        ink = Color(rgb: pair.0)
        edge = Color(rgb: pair.1)
    }
}

/// The two rounded crests of the application icon, sized for the title bar.
struct SignalMark: Shape {
    func path(in rect: CGRect) -> Path {
        func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: rect.minX + x * rect.width, y: rect.minY + y * rect.height)
        }
        var path = Path()
        path.move(to: point(0.02, 0.52))
        path.addCurve(to: point(0.30, 0.07), control1: point(0.19, 0.52), control2: point(0.19, 0.07))
        path.addCurve(to: point(0.54, 0.93), control1: point(0.41, 0.07), control2: point(0.43, 0.93))
        path.addCurve(to: point(0.77, 0.27), control1: point(0.65, 0.93), control2: point(0.66, 0.27))
        path.addCurve(to: point(0.98, 0.52), control1: point(0.85, 0.27), control2: point(0.85, 0.52))
        return path
    }
}

/// A still line engraving, separate from the time plot. Project threads wound
/// around a bent ring. The four silhouettes are independent of sampled values.
struct Filaments: View, Equatable {
    let metric: Metric
    let pressure: MemoryPressure?
    @Environment(\.colorScheme) private var scheme

    nonisolated static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.metric == rhs.metric && lhs.pressure == rhs.pressure
    }

    var body: some View {
        let palette = Palette(metric, scheme: scheme, pressure: pressure)
        Canvas { context, size in
            let bright = scheme == .dark
            let gradient = Gradient(colors: [palette.edge, palette.ink,
                bright ? .white.opacity(0.92) : palette.ink.opacity(0.72), palette.edge])
            let light = GraphicsContext.Shading.linearGradient(gradient,
                startPoint: CGPoint(x: size.width * 0.08, y: size.height * 0.87),
                endPoint: CGPoint(x: size.width * 0.94, y: size.height * 0.12))
            let tau = Double.pi * 2
            for strand in 0..<36 {
                let phase = Double(strand) * tau / 36
                var path = Path()
                for step in 0..<112 {
                    let t = Double(step) * tau / 112
                    let twist = phase + (metric == .disk ? 0 : 2 * t)
                    let radius = 0.337 + 0.094 * cos(twist)
                    let x, y: Double
                    if metric == .memory {
                        // Interlocked loops, projected from a trefoil.
                        x = 0.14 * (sin(t) + 2 * sin(2 * t)) + 0.064 * cos(twist)
                        y = 0.145 * (cos(t) - 2 * cos(2 * t)) + 0.083 * sin(twist) + 0.10
                    } else {
                        x = radius * cos(t)
                        let bend: Double = switch metric {
                        case .cpu: 0.153 * sin(2 * t + 0.38) + 0.08
                        case .network: 0.245 * sin(2 * t) - 0.16 * sin(t)
                        default: 0.024 * cos(2 * t)
                        }
                        y = radius * sin(t) * 0.57 + 0.105 * sin(twist) + bend - 0.34 * x
                    }
                    let point = CGPoint(x: (0.5 + x) * size.width, y: (0.5 + y) * size.height)
                    if step == 0 { path.move(to: point) } else { path.addLine(to: point) }
                }
                path.closeSubpath()
                context.opacity = (bright ? 0.63 : 0.55) + 0.22 * cos(phase)
                context.stroke(path, with: light, lineWidth: 0.6)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
