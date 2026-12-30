import SwiftUI

struct TimelinePlot: View {
    let metric: Metric
    let history: History
    let palette: Palette
    @Environment(\.colorScheme) private var scheme
    @State private var hoverFraction: CGFloat?

    private var hoveredColumn: Int? {
        hoverFraction.map { fraction in
            let last = history.visibleColumns - 1
            return min(last, max(0, Int((fraction * CGFloat(last)).rounded())))
        }
    }

    var body: some View {
        VStack(spacing: 4) {
            GeometryReader { bounds in
                let slots = history.visibleColumns
                let labelWidth: CGFloat = metric == .memory ? 32 : 0
                let inset = metric == .memory ? PressureGraph.inset(width: bounds.size.width - labelWidth, count: slots) : 6
                let plotWidth = max(1, bounds.size.width - labelWidth - inset * 2)
                let spacing = plotWidth / CGFloat(max(1, slots - 1))
                ZStack(alignment: .leading) {
                    if metric == .memory {
                        // Physical usage is continuous. Pressure occupies its own
                        // labelled track, aligned to the same sampling instants.
                        VStack(spacing: 2) {
                            HStack(spacing: 0) {
                                trackLabel("用量")
                                TrendGraph(points: history.samples.map(\.memoryRatio), secondary: [],
                                           tint: Palette(.cpu, scheme: scheme).ink, secondaryTint: .clear,
                                           ceiling: 1, capacity: slots, inset: inset)
                            }
                            HStack(spacing: 0) {
                                trackLabel("压力")
                                PressureGraph(history: history)
                            }
                            .frame(height: 23)
                        }
                    } else {
                        TrendGraph(points: history.samples.map { $0.continuousValue(for: metric) },
                                   secondary: metric == .network ? history.samples.map(\.upload) : [],
                                   tint: palette.ink, secondaryTint: palette.edge,
                                   ceiling: history.scale(for: metric), capacity: slots)
                    }
                    if let hoveredColumn, history.sample(atColumn: hoveredColumn) != nil {
                        Rectangle().fill(.primary.opacity(0.35)).frame(width: 1)
                            .offset(x: labelWidth + inset - 0.5 + CGFloat(hoveredColumn) * spacing)
                    }
                }
                .contentShape(Rectangle())
                .onContinuousHover { phase in
                    switch phase {
                    case .active(let point):
                        hoverFraction = (point.x - labelWidth - inset) / plotWidth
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
            .padding(.leading, metric == .memory ? 32 : 0)
        }
        .onChange(of: history.interval) { hoverFraction = nil }
        .onChange(of: metric) { hoverFraction = nil }
    }

    private func trackLabel(_ title: String) -> some View {
        Text(title).font(.system(size: 10.5, weight: .medium))
            .foregroundStyle(Color.primary.opacity(0.68))
            .frame(width: 32, alignment: .leading)
    }

    private var caption: String {
        guard let column = hoveredColumn, let sample = history.sample(atColumn: column) else {
            let elapsed = max(0, history.samples.count - 1) * history.interval
            if elapsed == 0 { return "正在采样" }
            if elapsed < 60 { return "已采样约 \(elapsed) 秒" }
            return "每 \(history.interval) 秒"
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
/// pressure changes are visible even without color.
struct PressureGraph: View {
    let history: History

    static func inset(width: CGFloat, count: Int) -> CGFloat {
        min(10, max(0, width) / (2 * CGFloat(max(1, count))))
    }

    var body: some View {
        Canvas { context, size in
            let padding = Self.inset(width: size.width, count: history.visibleColumns)
            let step = (size.width - padding * 2) / CGFloat(max(1, history.visibleColumns - 1))
            let width = min(18, step - min(4, step * 0.34))
            for column in 0..<history.visibleColumns {
                guard let level = history.sample(atColumn: column)?.memoryPressure else { continue }
                let color = Palette(.memory, scheme: context.environment.colorScheme, pressure: level).ink
                let fraction: CGFloat = switch level {
                case .normal: 0.46
                case .warning: 0.74
                case .critical: 1
                }
                let height = (size.height - 4) * fraction
                let x = padding + CGFloat(column) * step
                let rect = CGRect(x: x - width / 2, y: (size.height - height) / 2, width: width, height: height)
                let gradient = Gradient(colors: [color, color.opacity(0.62)])
                context.fill(Path(roundedRect: rect, cornerRadius: min(1.8, width / 2)),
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
    static let uploadDash: [CGFloat] = [3, 3]
    let points: [Double?]
    let secondary: [Double?]
    let tint: Color
    let secondaryTint: Color
    let ceiling: Double
    let capacity: Int
    var inset: CGFloat = 6

    var body: some View {
        Canvas { context, size in
            guard size.width > inset * 2, size.height > 12, capacity > 0 else { return }
            let plot = CGRect(origin: .zero, size: size).insetBy(dx: inset, dy: 6)
            let dark = context.environment.colorScheme == .dark
            var grid = Path()
            for i in 0...2 {
                let y = plot.minY + plot.height * CGFloat(i) / 2
                grid.move(to: CGPoint(x: plot.minX, y: y))
                grid.addLine(to: CGPoint(x: plot.maxX, y: y))
            }
            context.stroke(grid, with: .color(.primary.opacity(dark ? 0.14 : 0.10)),
                           style: StrokeStyle(lineWidth: 0.6, dash: [1.4, 3.5]))
            var divisions = Path()
            for i in 0...6 {
                let x = plot.minX + plot.width * CGFloat(i) / 6
                divisions.move(to: CGPoint(x: x, y: plot.minY - 1))
                divisions.addLine(to: CGPoint(x: x, y: plot.minY + 1.5))
                divisions.move(to: CGPoint(x: x, y: plot.maxY - 1.5))
                divisions.addLine(to: CGPoint(x: x, y: plot.maxY + 1))
            }
            context.stroke(divisions, with: .color(.primary.opacity(0.26)), lineWidth: 0.65)
            guard ceiling.isFinite, ceiling > 0 else { return }

            let stride = plot.width / CGFloat(max(capacity - 1, 1))
            let main = Trace(points.suffix(capacity), plot: plot, stride: stride, ceiling: ceiling)
            let other = Trace(secondary.suffix(capacity), plot: plot, stride: stride, ceiling: ceiling)
            let wash = Gradient(colors: [tint.opacity(dark ? 0.38 : 0.24), tint.opacity(0.015)])
            let top = min(plot.maxY - 12, main.line.boundingRect.minY)
            context.fill(main.area, with: .linearGradient(
                wash, startPoint: CGPoint(x: 0, y: top), endPoint: CGPoint(x: 0, y: plot.maxY)
            ))
            main.draw(in: &context, color: tint, width: 1.55)
            other.draw(in: &context, color: secondaryTint, width: 1.4, dash: Self.uploadDash)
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

        func draw(in context: inout GraphicsContext, color: Color, width: CGFloat, dash: [CGFloat] = []) {
            context.stroke(line, with: .color(color),
                           style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round, dash: dash))
            context.fill(dots, with: .color(color))
            guard let latest else { return }
            let halo = CGRect(x: latest.x - 5.5, y: latest.y - 5.5, width: 11, height: 11)
            context.fill(Path(ellipseIn: halo), with: .color(color.opacity(0.18)))
            context.fill(Path(ellipseIn: halo.insetBy(dx: 2.5, dy: 2.5)), with: .color(color))
            let center: Color = context.environment.colorScheme == .dark ? .black : .white
            context.fill(Path(ellipseIn: halo.insetBy(dx: 4.2, dy: 4.2)), with: .color(center))
        }
    }
}
