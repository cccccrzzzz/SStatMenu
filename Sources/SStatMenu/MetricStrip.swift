import SwiftUI

struct MetricSummary: Equatable {
    let value: String
    let unit: String
    let pressure: MemoryPressure?

    init(_ metric: Metric, sample: SystemSample?) {
        pressure = metric == .memory ? sample?.memoryPressure : nil
        switch metric {
        case .memory:
            value = pressure?.label ?? "—"
            unit = ""
        case .network:
            let rate = Readout.rateComponents(sample?.download)
            value = rate?.number ?? "—"
            unit = rate?.unit ?? ""
        case .cpu, .disk:
            let ratio = sample?.continuousValue(for: metric)
            if let ratio, ratio.isFinite {
                value = Readout.number(min(1, max(0, ratio)) * 100, decimals: 0)
                unit = "%"
            } else {
                value = "—"
                unit = ""
            }
        }
    }

    var text: String {
        unit.isEmpty || unit == "%" ? value + unit : value + " " + unit
    }
}

extension Metric {
    var symbol: String {
        switch self {
        case .cpu: "cpu"
        case .memory: "memorychip"
        case .network: "arrow.down.to.line"
        case .disk: "internaldrive"
        }
    }
}

/// One fixed hit target per instrument. Its selection never travels through
/// the labels of other instruments, even when several clicks arrive together.
struct MetricStrip: View {
    let selected: Metric
    let sample: SystemSample?
    let glass: Bool
    let select: (Metric) -> Void

    static let width: CGFloat = 344
    static let height: CGFloat = 64
    static let inset: CGFloat = 5
    static let cellWidth = (width - 2 * inset) / CGFloat(Metric.allCases.count)

    var body: some View {
        HStack(spacing: 0) {
            ForEach(Metric.allCases) { metric in
                MetricKey(metric: metric, summary: MetricSummary(metric, sample: sample),
                          active: metric == selected, glass: glass) {
                    select(metric)
                }
                .help(metric == .network
                      ? "下载 \(Readout.rate(sample?.download))，上传 \(Readout.rate(sample?.upload))"
                      : "查看\(metric.title)")
            }
        }
        .padding(Self.inset)
        .frame(width: Self.width, height: Self.height)
        .background {
            if glass { RoundedRectangle(cornerRadius: 19).fill(.black.opacity(0.045)) }
        }
        .glassEffect(.regular, in: .rect(cornerRadius: 19))
    }
}

private struct MetricKey: View {
    let metric: Metric
    let summary: MetricSummary
    let active: Bool
    let glass: Bool
    let action: () -> Void
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast
    @State private var hovered = false

    private var dark: Bool { scheme == .dark }
    private var ink: Color { Color(white: dark != active ? 0.98 : 0.075) }
    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: 14) }
    private var dot: Color {
        guard let level = summary.pressure, level != .normal else { return ink }
        let surface: ColorScheme = active ? (dark ? .light : .dark) : scheme
        return Palette(.memory, scheme: surface, pressure: level).ink
    }

    var body: some View {
        Button(action: action) {
            VStack(spacing: 4) {
                HStack(spacing: 4) {
                    Image(systemName: metric.symbol)
                        .font(.system(size: 11.5, weight: .medium))
                    Text(metric == .network ? "下载" : metric.label)
                        .font(.system(size: 10.5, weight: .medium))
                }
                .frame(height: 14)
                .foregroundStyle(ink.opacity(active || contrast == .increased ? 1 : 0.83))

                HStack(alignment: .firstTextBaseline, spacing: 1.5) {
                    if summary.pressure != nil {
                        Circle().fill(dot).frame(width: 5, height: 5)
                            .offset(y: -2).padding(.trailing, 2)
                    }
                    Text(summary.value)
                        .font(.system(size: metric == .memory ? 13.5 : 16, weight: .medium).monospacedDigit())
                    if !summary.unit.isEmpty {
                        Text(summary.unit)
                            .font(.system(size: metric == .network ? 10 : 11, weight: .medium))
                            .foregroundStyle(ink.opacity(0.9))
                    }
                }
                .frame(height: 18)
            }
            .lineLimit(1).minimumScaleFactor(0.78)
            .foregroundStyle(ink)
            .frame(width: MetricStrip.cellWidth, height: MetricStrip.height - 2 * MetricStrip.inset)
            .background {
                if active {
                    shape.fill(LinearGradient(
                        colors: dark ? [.white.opacity(glass ? 0.97 : 1), Color(white: 0.84).opacity(glass ? 0.8 : 1)]
                                     : [Color(white: 0.19).opacity(glass ? 0.86 : 1), Color(white: 0.075).opacity(glass ? 0.92 : 1)],
                        startPoint: .topLeading, endPoint: .bottomTrailing))
                        .overlay { shape.strokeBorder(.white.opacity(dark ? 0.58 : 0.26), lineWidth: 0.8) }
                        .shadow(color: .black.opacity(0.15), radius: 3, y: 1)
                } else if hovered {
                    shape.fill(ink.opacity(0.075))
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovered = $0 }
        .accessibilityLabel(metric == .network ? "网络下载" : metric.title)
        .accessibilityValue(summary.text)
        .accessibilityAddTraits(active ? .isSelected : [])
    }
}
