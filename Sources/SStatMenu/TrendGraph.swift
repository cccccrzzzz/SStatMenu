import SwiftUI

struct TimelinePlot: View {
    let metric: Metric
    let history: History
    let palette: Palette
    @State private var hoverFraction: CGFloat?

    private var hoveredColumn: Int? {
        hoverFraction.map { fraction in
            let last = history.visibleColumns - 1
            let raw = metric == .memory ? fraction * CGFloat(last + 1) - 0.5 : fraction * CGFloat(last)
            return min(last, max(0, Int(raw.rounded())))
        }
    }

    var body: some View {
        VStack(spacing: 4) {
            GeometryReader { bounds in
                let inset = metric == .memory ? 0.0 : 6.0
                let plotWidth = max(1, bounds.size.width - 2 * inset)
                let slots = history.visibleColumns
                let spacing = plotWidth / CGFloat(max(1, metric == .memory ? slots : slots - 1))
                ZStack(alignment: .leading) {
                    if metric == .memory {
                        PressureGraph(history: history)
                    } else {
                        TrendGraph(points: history.samples.map { $0.continuousValue(for: metric) },
                                   secondary: metric == .network ? history.samples.map(\.upload) : [],
                                   tint: palette.ink, secondaryTint: palette.edge,
                                   ceiling: history.scale(for: metric), capacity: slots)
                    }
                    if let hoveredColumn, history.sample(atColumn: hoveredColumn) != nil {
                        Rectangle().fill(.primary.opacity(0.35)).frame(width: 1)
                            .offset(x: inset - 0.5 + (CGFloat(hoveredColumn) + (metric == .memory ? 0.5 : 0)) * spacing)
                    }
                }
                .contentShape(Rectangle())
                .onContinuousHover { phase in
                    switch phase {
                    case .active(let point):
                        hoverFraction = (point.x - inset) / plotWidth
                    case .ended: hoverFraction = nil
                    }
                }
            }
            HStack(spacing: 3) {
                Text("\(history.visibleSeconds) 秒前")
                Spacer(minLength: 0)
                Text(caption).lineLimit(1).minimumScaleFactor(0.83)
                Spacer(minLength: 0)
                Text("现在")
            }
            .font(.system(size: 10, weight: .medium).monospacedDigit())
            .foregroundStyle(Color.primary.opacity(0.62))
            .frame(height: 13)
        }
        .onChange(of: history.interval) { hoverFraction = nil }
        .onChange(of: metric) { hoverFraction = nil }
    }

    private var caption: String {
        guard let column = hoveredColumn, let sample = history.sample(atColumn: column) else {
            let elapsed = max(0, history.samples.count - 1) * history.interval
            if elapsed == 0 { return "正在采样" }
            if elapsed < 60 { return "已采样约 \(elapsed) 秒" }
            return metric == .memory ? "压力记录" : "30 秒前"
        }
        let age = (history.visibleColumns - 1 - column) * history.interval
        let value = switch metric {
        case .memory: (sample.memoryPressure?.label ?? "—") + " · " + Readout.capacity(sample.memoryUsed, ram: true)
        case .network: "↓ \(Readout.rate(sample.download))   ↑ \(Readout.rate(sample.upload))"
        case .disk, .cpu: Readout.percent(sample.continuousValue(for: metric), decimals: 1)
        }
        return age > 0 ? "\(age) 秒前 · \(value)" : value
    }
}

/// Each stroke is one kernel reading. Height also encodes severity so that
/// pressure changes are visible without relying on red/green discrimination.
struct PressureGraph: View {
    let history: History

    var body: some View {
        Canvas { context, size in
            let step = size.width / CGFloat(history.visibleColumns)
            let width = step - min(4, step * 0.32)
            for column in 0..<history.visibleColumns {
                guard let level = history.sample(atColumn: column)?.memoryPressure else { continue }
                let color = Palette(.memory, scheme: context.environment.colorScheme, pressure: level).ink
                let fraction: CGFloat = switch level {
                case .normal: 0.46
                case .warning: 0.74
                case .critical: 1
                }
                let height = (size.height - 4) * fraction
                let x = (CGFloat(column) + 0.5) * step
                let rect = CGRect(x: x - width / 2, y: size.height - height - 2, width: width, height: height)
                let gradient = Gradient(colors: [color, color.opacity(0.38)])
                context.fill(Path(roundedRect: rect, cornerRadius: min(4, width / 2)),
                             with: .linearGradient(gradient, startPoint: CGPoint(x: x, y: rect.minY),
                                                   endPoint: CGPoint(x: x, y: rect.maxY)))
            }
        }
        .accessibilityLabel("最近一分钟的内存压力")
        .accessibilityValue(summary)
    }

    private var summary: String {
        let levels = history.samples.compactMap(\.memoryPressure)
        return MemoryPressure.allCases.compactMap { level in
            let count = levels.filter { $0 == level }.count
            return count == 0 ? nil : "\(level.label) \(count) 次"
        }.joined(separator: "，")
    }
}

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
            for i in 0...2 {
                let y = plot.minY + plot.height * CGFloat(i) / 2
                grid.move(to: CGPoint(x: plot.minX, y: y))
                grid.addLine(to: CGPoint(x: plot.maxX, y: y))
            }
            context.stroke(grid, with: .color(.primary.opacity(dark ? 0.14 : 0.10)),
                           style: StrokeStyle(lineWidth: 0.6, dash: [1.4, 3.5]))
            guard ceiling.isFinite, ceiling > 0 else { return }

            let stride = plot.width / CGFloat(max(capacity - 1, 1))
            let main = Trace(points.suffix(capacity), plot: plot, stride: stride, ceiling: ceiling)
            let other = Trace(secondary.suffix(capacity), plot: plot, stride: stride, ceiling: ceiling)
            let wash = Gradient(colors: [tint.opacity(dark ? 0.43 : 0.30), tint.opacity(0.02)])
            context.fill(main.area, with: .linearGradient(
                wash, startPoint: CGPoint(x: 0, y: plot.minY), endPoint: CGPoint(x: 0, y: plot.maxY)
            ))
            main.draw(in: &context, color: tint, width: 1.85)
            other.draw(in: &context, color: secondaryTint, width: 1.55)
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
