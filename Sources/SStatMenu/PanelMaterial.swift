import SwiftUI

/// The system setting takes priority without overwriting the user's choice.
enum PanelSurface {
    case glass, silver, opaque

    init(_ finish: PanelFinish, reduceTransparency: Bool) {
        if reduceTransparency { self = .opaque }
        else { self = finish == .glass ? .glass : .silver }
    }
}

/// NSPopover supplies the live backdrop. This scrim keeps the scale readable
/// even when a very bright window is behind the dark appearance (or vice versa).
struct PanelBackground: View {
    let surface: PanelSurface
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast
    private var dark: Bool { scheme == .dark }

    var body: some View {
        if surface == .glass {
            let tint: Color = dark ? .black : .white
            let density = contrast == .increased ? 0.81 : (dark ? 0.59 : 0.51)
            LinearGradient(colors: [tint.opacity(density), tint.opacity(density - 0.04),
                                    tint.opacity(density + 0.06)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
        } else {
            ZStack {
                Color(white: dark ? 0.064 : 0.937).opacity(surface == .opaque ? 1 : 0.92)
                RadialGradient(colors: [Color(white: dark ? 0.16 : 1).opacity(0.90), .clear],
                               center: UnitPoint(x: 0.5, y: 0.26), startRadius: 28, endRadius: 200)
                LinearGradient(colors: [.white.opacity(dark ? 0.038 : 0.22), .clear, .clear],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
            }
        }
    }
}

/// The clear glass sits *behind* the calibrated scale, so neither the
/// refraction nor the highlights can displace the needle or wash out the text.
struct InstrumentLens: View {
    let style: PanelStyle
    @Environment(\.colorScheme) private var scheme
    private var dark: Bool { scheme == .dark }

    var body: some View {
        switch style {
        case .dial:
            lens(DialCover())
                .frame(width: 276, height: 210)
                .padding(.top, 8)
        case .ruler:
            lens(RoundedRectangle(cornerRadius: 23))
                .frame(width: 356, height: 207)
                .padding(.top, 7)
        }
    }

    private func lens<S: Shape>(_ shape: S) -> some View {
        let glint = LinearGradient(
            colors: [.white.opacity(0.95), .white.opacity(0.08), .white.opacity(0.12),
                     .white.opacity(dark ? 0.72 : 1)],
            startPoint: .topLeading, endPoint: .bottomTrailing)
        return shape.fill(LinearGradient(
            colors: [.white.opacity(dark ? 0.08 : 0.22), .clear, .clear, .white.opacity(dark ? 0.05 : 0.18)],
            startPoint: .topLeading, endPoint: .bottomTrailing))
            .glassEffect(.clear, in: shape)
            .overlay {
                // A curved softbox reflection plus a narrow inner bevel.
                ZStack {
                    LensReflection()
                        .fill(LinearGradient(colors: [.white.opacity(dark ? 0.18 : 0.40),
                                                      .white.opacity(0.015), .clear],
                                             startPoint: .topLeading, endPoint: .bottomTrailing))
                    shape.stroke(glint.opacity(0.24), lineWidth: 4.5)
                }
                .clipShape(shape)
            }
            .overlay { shape.stroke(glint, lineWidth: 1) }
            .shadow(color: .black.opacity(dark ? 0.23 : 0.10), radius: 5, y: 3.5)
    }
}

/// At the instrument's native size this crown is concentric with the 127 pt
/// scale. The lower lip curves up to leave room for the history trace.
private struct DialCover: Shape {
    func path(in rect: CGRect) -> Path {
        let r = rect.width / 2
        let center = CGPoint(x: rect.midX, y: rect.minY + r)
        let start = Angle.degrees(152)
        let left = CGPoint(x: center.x + r * cos(start.radians), y: center.y + r * sin(start.radians))
        let inset = rect.width * 0.13
        let bottom = rect.maxY
        var p = Path()
        p.addArc(center: center, radius: r, startAngle: start, endAngle: .degrees(388), clockwise: false)
        p.addQuadCurve(to: CGPoint(x: rect.maxX - inset, y: bottom),
                       control: CGPoint(x: rect.maxX - 21, y: bottom + 1.5))
        p.addQuadCurve(to: CGPoint(x: rect.minX + inset, y: bottom),
                       control: CGPoint(x: center.x, y: bottom - 11))
        p.addQuadCurve(to: left, control: CGPoint(x: rect.minX + 21, y: bottom + 1.5))
        p.closeSubpath()
        return p
    }
}

private struct LensReflection: Shape {
    func path(in rect: CGRect) -> Path {
        let w = rect.width, h = rect.height
        var p = Path()
        p.move(to: .zero)
        p.addLine(to: CGPoint(x: w * 0.92, y: 0))
        p.addCurve(to: CGPoint(x: 0, y: h * 0.55),
                   control1: CGPoint(x: w * 0.68, y: h * 0.37),
                   control2: CGPoint(x: w * 0.34, y: h * 0.20))
        p.closeSubpath()
        return p
    }
}

/// A translucent selection over a single native glass control. Keep the
/// highlight lightweight instead of stacking a second blur over the first.
struct GlassSelection<S: InsettableShape>: View {
    let shape: S
    @Environment(\.colorScheme) private var scheme
    private var dark: Bool { scheme == .dark }

    var body: some View {
        shape.fill(LinearGradient(colors: [.white.opacity(dark ? 0.82 : 0.91),
                                           .white.opacity(dark ? 0.59 : 0.54)],
                                  startPoint: .topLeading, endPoint: .bottomTrailing))
            .overlay {
                shape.strokeBorder(LinearGradient(colors: [.white.opacity(0.98),
                                                            .white.opacity(dark ? 0.34 : 0.48)],
                                                 startPoint: .topLeading, endPoint: .bottomTrailing),
                                   lineWidth: 0.85)
            }
            .shadow(color: .black.opacity(dark ? 0.18 : 0.12), radius: 2, y: 1)
    }
}
