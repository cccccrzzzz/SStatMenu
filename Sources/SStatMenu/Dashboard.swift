import SwiftUI

struct Dashboard: View {
    @Bindable var monitor: Monitor
    let openActivity: () -> Void
    let quit: () -> Void
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hovered: Metric?

    private var selected: Metric { monitor.selected }
    private var latest: SystemSample? { monitor.latest }
    private var palette: Palette {
        Palette(selected, scheme: scheme, pressure: latest?.memoryPressure)
    }
    private var dark: Bool { scheme == .dark }

    var body: some View {
        VStack(spacing: 10) {
            header
            Group {
                if monitor.showSettings {
                    preferences
                } else {
                    detail
                }
            }
            .frame(width: 344, height: 206)
            .background {
                RadialGradient(colors: [palette.ink.opacity(dark ? 0.16 : 0.10), .clear],
                               center: UnitPoint(x: 0.86, y: 0.04), startRadius: 0, endRadius: 190)
                    .clipShape(.rect(cornerRadius: 22))
            }
            .glassEffect(.regular, in: .rect(cornerRadius: 22))

            overview
            footer
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .frame(width: 372)
        .background {
            ZStack {
                if dark { Color(red: 0.025, green: 0.055, blue: 0.12).opacity(0.60) }
                RadialGradient(colors: [palette.ink.opacity(dark ? 0.17 : 0.12), .clear],
                               center: .topTrailing, startRadius: 0, endRadius: 325)
                RadialGradient(colors: [palette.edge.opacity(0.105), .clear],
                               center: .bottomLeading, startRadius: 0, endRadius: 260)
            }
            .allowsHitTesting(false)
        }
    }

    private var header: some View {
        HStack(spacing: 9) {
            SignalMark()
                .stroke(LinearGradient(colors: [palette.ink, palette.edge], startPoint: .topLeading,
                                       endPoint: .bottomTrailing), style: StrokeStyle(lineWidth: 2.6, lineCap: .round))
                .frame(width: 22, height: 16)
                .accessibilityHidden(true)
            Text("S Stat Menu")
                .font(.system(size: 15, weight: .semibold, design: .rounded))
            Spacer()
            HStack(spacing: 5) {
                Circle().fill(palette.ink).frame(width: 5, height: 5)
                Text("每 \(monitor.interval) 秒").font(.system(size: 11)).foregroundStyle(Color.primary.opacity(0.68))
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("每 \(monitor.interval) 秒更新")
            Button {
                withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.18)) {
                    monitor.showSettings.toggle()
                }
            } label: {
                Image(systemName: monitor.showSettings ? "checkmark" : "slider.horizontal.3")
                    .font(.system(size: 13, weight: .medium))
                    .frame(width: 29, height: 29).contentShape(Circle())
            }
            .buttonStyle(.plain)
            .glassEffect(.regular.interactive(), in: .circle)
            .accessibilityLabel(monitor.showSettings ? "完成" : "显示与刷新设置")
            .help(monitor.showSettings ? "完成" : "显示与刷新设置")
        }
        .frame(height: 30)
        .padding(.horizontal, 5)
    }

    private var detail: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(selected.title)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Color.primary.opacity(0.80))
                    mainReading
                        .frame(height: 51)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Filaments(metric: selected, pressure: selected == .memory ? latest?.memoryPressure : nil)
                    .equatable()
                    .frame(width: selected == .memory ? 125 : 135, height: selected == .memory ? 72 : 82)
                    .offset(x: 6, y: selected == .memory ? -3 : 0)
            }
            .frame(height: 76)
            if selected == .memory {
                memoryDetails.frame(height: 42)
            } else {
                supportingDetails.frame(height: 22)
            }
            TimelinePlot(metric: selected, history: monitor.history, palette: palette)
                .padding(.top, 5)
        }
        .padding(.horizontal, 17)
        .padding(.top, 13)
        .padding(.bottom, 14)
    }

    @ViewBuilder private var mainReading: some View {
        if selected == .memory {
            Text(latest?.memoryPressure?.label ?? "—")
                .font(.system(size: 35, weight: .semibold))
                .tracking(1.3)
                .foregroundStyle(palette.ink)
                .help("macOS 报告的内存压力等级。无法读取时显示横线。")
        } else {
            let isRate = selected == .network
            let rate = Readout.rate(latest?.download).split(separator: " ")
            let ratio = selected == .cpu ? latest?.cpu : latest?.diskRatio
            let number = isRate ? String(rate.first ?? "—") : ratio.map { Readout.number($0 * 100) } ?? "—"
            let unit = isRate ? (rate.count > 1 ? String(rate[1]) : "") : (ratio == nil ? "" : "%")
            HStack(alignment: .firstTextBaseline, spacing: isRate ? 5 : 2) {
                Text(number)
                    .font(.system(size: 44, weight: .medium, design: .rounded))
                    .monospacedDigit()
                    .contentTransition(.numericText())
                Text(unit)
                    .font(.system(size: isRate ? 17 : 22, weight: .medium, design: .rounded))
                    .foregroundStyle(Color.primary.opacity(0.68))
            }
            .lineLimit(1).minimumScaleFactor(0.70)
            .accessibilityElement(children: .combine)
        }
    }

    @ViewBuilder private var supportingDetails: some View {
        HStack(spacing: 8) {
            switch selected {
            case .cpu:
                Text("\(ProcessInfo.processInfo.activeProcessorCount) 个逻辑核心")
                separator
                Text(thermalState)
            case .network:
                Label("下载", systemImage: "arrow.down").foregroundStyle(palette.ink)
                separator
                Label("上传 " + Readout.rate(latest?.upload), systemImage: "arrow.up").foregroundStyle(palette.edge)
            case .disk:
                Text("可用 " + Readout.capacity(latest?.diskFree))
                separator
                Text("总计 " + Readout.capacity(latest?.diskTotal, precise: false))
            case .memory: EmptyView()
            }
        }
        .font(.system(size: 11.5, weight: .medium)).monospacedDigit()
        .foregroundStyle(Color.primary.opacity(0.68))
    }

    private var separator: some View {
        Circle().fill(.secondary.opacity(0.55)).frame(width: 3, height: 3)
    }

    private var thermalState: String {
        switch ProcessInfo.processInfo.thermalState {
        case .nominal: "热状态正常"
        case .fair: "轻微升温"
        case .serious: "温度较高"
        case .critical: "温度过高"
        @unknown default: "热状态未知"
        }
    }

    private var memoryDetails: some View {
        HStack(spacing: 10) {
            let used = Readout.capacity(latest?.memoryUsed, ram: true)
            let total = Readout.capacity(latest?.memoryTotal, ram: true, precise: false)
            memoryFigure("已用 / 总量", used + " / " + total).frame(width: 128, alignment: .leading)
            memoryFigure("已压缩", Readout.capacity(latest?.compressed, ram: true))
                .frame(maxWidth: .infinity, alignment: .leading)
            memoryFigure("已用交换空间", Readout.capacity(latest?.swapUsed, ram: true))
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func memoryFigure(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).font(.system(size: 10.5)).foregroundStyle(Color.primary.opacity(0.68))
            Text(value).font(.system(size: 12, weight: .medium).monospacedDigit())
                .lineLimit(1).minimumScaleFactor(0.75)
        }
        .accessibilityElement(children: .combine)
    }

    private var overview: some View {
        VStack(spacing: 2) {
            ForEach(Metric.allCases) { metric in
                metricRow(metric)
            }
        }
        .padding(5)
        .glassEffect(.regular, in: .rect(cornerRadius: 21))
    }

    private func metricRow(_ metric: Metric) -> some View {
        let colors = Palette(metric, scheme: scheme, pressure: latest?.memoryPressure)
        let active = selected == metric && !monitor.showSettings
        return Button {
            withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.18)) {
                monitor.showSettings = false
                monitor.selected = metric
            }
        } label: {
            HStack(spacing: 0) {
                HStack(spacing: 8) {
                    Image(systemName: metric.symbol)
                        .foregroundStyle(colors.ink).frame(width: 17)
                    Text(metric.label).fontWeight(.medium)
                }
                .frame(width: 85, alignment: .leading)
                rowReadings(metric, colors)
            }
            .font(.system(size: 12.5)).monospacedDigit()
            .lineLimit(1).minimumScaleFactor(0.78)
            .padding(.horizontal, 12)
            .frame(width: 334, height: 35)
            .background {
                if active {
                    RoundedRectangle(cornerRadius: 15)
                        .fill(LinearGradient(colors: [colors.ink.opacity(dark ? 0.20 : 0.13),
                                                       colors.ink.opacity(dark ? 0.09 : 0.055)],
                                             startPoint: .leading, endPoint: .trailing))
                } else if hovered == metric {
                    RoundedRectangle(cornerRadius: 15).fill(.primary.opacity(0.055))
                }
            }
            .contentShape(.rect(cornerRadius: 15))
        }
        .buttonStyle(.plain)
        .onHover { inside in hovered = inside ? metric : (hovered == metric ? nil : hovered) }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(active ? .isSelected : [])
        .help("查看\(metric.title)趋势")
    }

    @ViewBuilder private func rowReadings(_ metric: Metric, _ colors: Palette) -> some View {
        switch metric {
        case .cpu:
            Text(thermalState).font(.system(size: 11.5)).foregroundStyle(Color.primary.opacity(0.68))
            Spacer(minLength: 3)
            Text(Readout.percent(latest?.cpu)).fontWeight(.semibold)
        case .memory:
            Text(Readout.capacity(latest?.memoryUsed, ram: true) + " · " + Readout.percent(latest?.memoryRatio))
                .font(.system(size: 11.5)).foregroundStyle(Color.primary.opacity(0.68))
            Spacer(minLength: 3)
            HStack(spacing: 5) {
                Circle().fill(colors.ink).frame(width: 6, height: 6)
                Text(latest?.memoryPressure?.label ?? "—").fontWeight(.semibold)
            }
            .foregroundStyle(colors.ink)
            .accessibilityLabel("内存压力 \(latest?.memoryPressure?.label ?? "未知")")
        case .network:
            Label(Readout.rate(latest?.download), systemImage: "arrow.down")
                .foregroundStyle(colors.ink).fontWeight(.medium)
                .accessibilityLabel("下载 \(Readout.rate(latest?.download))")
            Spacer(minLength: 3)
            Label(Readout.rate(latest?.upload), systemImage: "arrow.up")
                .foregroundStyle(colors.edge).fontWeight(.medium)
                .accessibilityLabel("上传 \(Readout.rate(latest?.upload))")
        case .disk:
            Text("可用 " + Readout.capacity(latest?.diskFree)).font(.system(size: 11.5)).foregroundStyle(Color.primary.opacity(0.68))
            Spacer(minLength: 3)
            Text(Readout.percent(latest?.diskRatio)).fontWeight(.semibold)
        }
    }

    private func option(_ name: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(name).font(.system(size: 11.5, weight: .medium))
                .lineLimit(1).minimumScaleFactor(0.85)
                .frame(maxWidth: .infinity).frame(height: 28).contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .background {
            if active { Capsule().fill(palette.ink.opacity(dark ? 0.32 : 0.19)) }
        }
        .accessibilityAddTraits(active ? .isSelected : [])
    }

    private var preferences: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("菜单栏显示").foregroundStyle(Color.primary.opacity(0.68))
            HStack(spacing: 0) {
                ForEach(StatusMode.allCases) { mode in
                    option(mode.shortLabel, active: monitor.mode == mode) { monitor.mode = mode }
                        .accessibilityLabel(mode.label)
                }
            }
            .padding(3).glassEffect(.regular, in: .capsule)
            Text("刷新间隔").foregroundStyle(Color.primary.opacity(0.68)).padding(.top, 3)
            HStack(spacing: 0) {
                ForEach(Monitor.intervals, id: \.self) { seconds in
                    option("\(seconds) 秒", active: monitor.interval == seconds) {
                        monitor.changeInterval(seconds)
                    }
                }
            }
            .padding(3).glassEffect(.regular, in: .capsule)
            HStack {
                Text("S Stat Menu  " + (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "开发版"))
                    .foregroundStyle(Color.primary.opacity(0.68))
                Spacer()
                Button("退出应用", action: quit).buttonStyle(.glass).controlSize(.small)
            }
            .padding(.top, 5)
        }
        .font(.system(size: 12, weight: .medium))
        .padding(.horizontal, 17)
    }

    private var footer: some View {
        HStack {
            Label("已运行 " + Readout.uptime(ProcessInfo.processInfo.systemUptime), systemImage: "clock")
                .font(.system(size: 11)).foregroundStyle(Color.primary.opacity(0.68))
            Spacer()
            Button(action: openActivity) {
                HStack(spacing: 4) {
                    Text("活动监视器")
                    Image(systemName: "arrow.up.right").font(.system(size: 9, weight: .semibold))
                }
                .font(.system(size: 11, weight: .medium))
                .frame(height: 22).contentShape(.capsule)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 7).frame(height: 22)
    }
}
