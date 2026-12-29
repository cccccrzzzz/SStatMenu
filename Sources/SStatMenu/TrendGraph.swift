import SwiftUI

struct TrendGraph: View {
    let points: [Double?]
    let secondary: [Double?]
    let tint: Color
    let secondaryTint: Color
    let ceiling: Double
    let capacity: Int

    var body: some View {
        Canvas { context, size in
            let plot = CGRect(origin: .zero, size: size).insetBy(dx: 6, dy: 6)
            guard size.width > 12, size.height > 12, capacity > 0 else { return }
            let dark = context.environment.colorScheme == .dark
            var grid = Path()
            for i in 0...4 {
                let y = plot.minY + plot.height * CGFloat(i) / 4
                grid.move(to: CGPoint(x: plot.minX, y: y))
                grid.addLine(to: CGPoint(x: plot.maxX, y: y))
            }
            context.stroke(grid, with: .color(.primary.opacity(dark ? 0.16 : 0.11)),
                           style: StrokeStyle(lineWidth: 0.7, dash: [2, 4]))
            guard ceiling.isFinite, ceiling > 0 else { return }

            let stride = plot.width / CGFloat(max(capacity - 1, 1))
            let main = Trace(points.suffix(capacity), plot: plot, stride: stride, ceiling: ceiling)
            let other = Trace(secondary.suffix(capacity), plot: plot, stride: stride, ceiling: ceiling)
            let wash = Gradient(colors: [tint.opacity(dark ? 0.42 : 0.33), tint.opacity(0.015)])
            context.fill(main.area, with: .linearGradient(
                wash, startPoint: CGPoint(x: 0, y: plot.minY), endPoint: CGPoint(x: 0, y: plot.maxY)
            ))
            main.draw(in: &context, color: tint, width: 2)
            other.draw(in: &context, color: secondaryTint, width: 1.6)
        }
        .accessibilityHidden(true)
    }

    private struct Trace {
        var line = Path()
        var area = Path()
        var dots = Path()
        var latest: CGPoint?

        init(_ values: ArraySlice<Double?>, plot: CGRect, stride: CGFloat, ceiling: Double) {
            var run = [CGPoint]()
            run.reserveCapacity(values.count)
            for (index, value) in values.enumerated() {
                guard let value, value.isFinite else {
                    append(run, baseline: plot.maxY)
                    run.removeAll(keepingCapacity: true)
                    continue
                }
                let x = plot.maxX - CGFloat(values.count - 1 - index) * stride
                let y = plot.maxY - CGFloat(min(max(value / ceiling, 0), 1)) * plot.height
                run.append(CGPoint(x: x, y: y))
            }
            latest = run.last
            append(run, baseline: plot.maxY)
        }

        // Split on missing samples. Closing each fill separately keeps gaps transparent.
        private mutating func append(_ run: [CGPoint], baseline: CGFloat) {
            guard let first = run.first, let last = run.last else { return }
            guard run.count > 1 else {
                dots.addEllipse(in: CGRect(x: first.x - 1.3, y: first.y - 1.3, width: 2.6, height: 2.6))
                return
            }
            var path = Path()
            path.move(to: first)
            var slope = run[1].y - first.y
            for i in 1..<run.count {
                let a = run[i - 1], b = run[i]
                let dx = (b.x - a.x) / 3
                let dy = b.y - a.y
                let next = i + 1 < run.count ? run[i + 1].y - b.y : dy
                // A monotone cubic keeps peaks inside the sampled range.
                let endSlope = dy * next > 0 ? 2 * dy * next / (dy + next) : 0
                path.addCurve(to: b, control1: CGPoint(x: a.x + dx, y: a.y + slope / 3),
                              control2: CGPoint(x: b.x - dx, y: b.y - endSlope / 3))
                slope = endSlope
            }
            line.addPath(path)
            path.addLine(to: CGPoint(x: last.x, y: baseline))
            path.addLine(to: CGPoint(x: first.x, y: baseline))
            path.closeSubpath()
            area.addPath(path)
        }

        func draw(in context: inout GraphicsContext, color: Color, width: CGFloat) {
            context.stroke(line, with: .color(color),
                           style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round))
            context.fill(dots, with: .color(color))
            guard let latest else { return }
            let halo = CGRect(x: latest.x - 5.5, y: latest.y - 5.5, width: 11, height: 11)
            context.fill(Path(ellipseIn: halo), with: .color(color.opacity(0.18)))
            context.fill(Path(ellipseIn: halo.insetBy(dx: 2.5, dy: 2.5)), with: .color(color))
            context.fill(Path(ellipseIn: halo.insetBy(dx: 4.2, dy: 4.2)), with: .color(.white))
        }
    }
}
