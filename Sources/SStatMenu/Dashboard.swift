import SwiftUI
import AppKit

extension Metric {
    func color(_ scheme: ColorScheme) -> Color {
        let light = scheme == .light
        switch self {
        case .cpu:     return light ? Color(red: 0.00, green: 0.44, blue: 0.42) : Color(red: 0.31, green: 0.93, blue: 0.82)
        case .memory:  return light ? Color(red: 0.28, green: 0.27, blue: 0.82) : Color(red: 0.65, green: 0.63, blue: 1)
        case .network: return light ? Color(red: 0.00, green: 0.37, blue: 0.78) : Color(red: 0.38, green: 0.77, blue: 1)
        case .disk:    return light ? Color(red: 0.67, green: 0.32, blue: 0.02) : Color(red: 1, green: 0.73, blue: 0.41)
        }
    }
}

struct Dashboard: View {
    @Bindable var monitor: Monitor
    let openActivity: () -> Void
    let quit: () -> Void
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var selected: Metric { monitor.selected }
    private var tint: Color { selected.color(scheme) }
    private var latest: SystemSample? { monitor.latest }
    private var uploadTint: Color { Metric.memory.color(scheme) }

    var body: some View {
        VStack(spacing: 12) {
            header
            if monitor.showSettings {
                preferences
            } else {
                graphCard
            }
            Grid(horizontalSpacing: 9, verticalSpacing: 9) {
                GridRow { tile(.cpu); tile(.memory) }
                GridRow { tile(.network); tile(.disk) }
            }
            footer
        }
        .fontDesign(.rounded)
        .padding(14)
        .frame(width: 372)
        .background {
            ZStack {
                RadialGradient(colors: [tint.opacity(scheme == .dark ? 0.19 : 0.14), .clear],
                               center: .topLeading, startRadius: 0, endRadius: 300)
                RadialGradient(colors: [Color.indigo.opacity(0.10), .clear],
                               center: .bottomTrailing, startRadius: 0, endRadius: 230)
            }
            .allowsHitTesting(false)
        }
    }

    private var header: some View {
        HStack(spacing: 9) {
            Image(systemName: "waveform.path.ecg")
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(tint)
            Text("S Stat Menu")
                .font(.system(size: 17, weight: .bold, design: .rounded))
            Spacer()
            HStack(spacing: 5) {
                Circle().fill(tint).frame(width: 6, height: 6)
                Text("\(monitor.interval) 秒").font(.system(size: 11, weight: .medium)).foregroundStyle(.secondary)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("每 \(monitor.interval) 秒更新")
            Button {
                withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.18)) {
                    monitor.showSettings.toggle()
                }
            } label: {
                Image(systemName: monitor.showSettings ? "checkmark" : "slider.horizontal.3")
                    .font(.system(size: 14, weight: .semibold))
                    .frame(width: 31, height: 31).contentShape(Circle())
            }
            .buttonStyle(.plain)
            .glassEffect(.regular.interactive(), in: .circle)
            .accessibilityLabel(monitor.showSettings ? "完成" : "显示与刷新设置")
            .help(monitor.showSettings ? "完成" : "显示与刷新设置")
        }
        .frame(height: 32)
        .padding(.horizontal, 5)
    }

    private func option(_ name: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(name).font(.system(size: 12, weight: .medium))
                .frame(maxWidth: .infinity).frame(height: 29).contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.tint(active ? tint.opacity(0.23) : .clear).interactive(), in: .capsule)
        .overlay { Capsule().stroke(tint.opacity(active ? 0.72 : 0), lineWidth: 1).allowsHitTesting(false) }
        .accessibilityAddTraits(active ? .isSelected : [])
    }

    private var preferences: some View {
        VStack(alignment: .leading, spacing: 9) {
            Text("菜单栏显示").foregroundStyle(.secondary)
            HStack(spacing: 6) {
                ForEach(StatusMode.allCases) { mode in
                    option(mode.shortLabel,
                           active: monitor.mode == mode) { monitor.mode = mode }
                        .accessibilityLabel(mode.label)
                }
            }
            Text("刷新间隔").foregroundStyle(.secondary)
            HStack(spacing: 6) {
                ForEach(Monitor.intervals, id: \.self) { seconds in
                    option("\(seconds) 秒", active: monitor.interval == seconds) {
                        monitor.changeInterval(seconds)
                    }
                }
            }
            HStack {
                Text("S Stat Menu  " + (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "开发版"))
                    .foregroundStyle(.secondary)
                Spacer()
                Button("退出应用", action: quit).buttonStyle(.glass).controlSize(.small)
            }
            .padding(.top, 3)
        }
        .font(.system(size: 12, weight: .medium))
        .padding(.horizontal, 17)
        .frame(width: 344, height: 190)
        .glassEffect(.regular, in: .rect(cornerRadius: 22))
    }

    private var graphCard: some View {
        let history = monitor.history
        let scale = history.scale(for: selected)
        let seconds = min(60, max(0, history.samples.count - 1) * monitor.interval)
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                Label(selected.title, systemImage: selected.symbol)
                    .foregroundStyle(tint)
                    .font(.system(size: 13, weight: .semibold))
                Spacer()
                Text(secondaryLabel)
                    .font(.system(size: 11, weight: .medium)).foregroundStyle(.secondary)
                    .lineLimit(1).minimumScaleFactor(0.8)
            }
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(primaryValue)
                    .font(.system(size: 34, weight: .semibold, design: .rounded))
                    .monospacedDigit().lineLimit(1).minimumScaleFactor(0.60)
                    .contentTransition(.numericText())
                Spacer(minLength: 0)
                if selected == .network {
                    Label(Readout.rate(latest?.upload), systemImage: "arrow.up")
                        .foregroundStyle(uploadTint)
                        .font(.system(size: 12, weight: .semibold)).monospacedDigit()
                        .lineLimit(1).minimumScaleFactor(0.75)
                } else {
                    Text(supportValue).foregroundStyle(.secondary)
                        .font(.system(size: 12, weight: .medium)).monospacedDigit()
                        .lineLimit(1).minimumScaleFactor(0.8)
                }
            }
            .frame(height: 47)
            TrendGraph(points: history.samples.map { $0.value(for: selected) },
                       secondary: selected == .network ? history.samples.map(\.upload) : [],
                       tint: tint, secondaryTint: uploadTint, ceiling: scale, capacity: history.capacity)
                .frame(height: 78)
                .accessibilityHidden(true)
            HStack {
                Text("60 秒前")
                Spacer()
                if seconds < 60 { Text(seconds == 0 ? "正在采样" : "已采样约 \(seconds) 秒") }
                Spacer()
                Text("现在")
            }
            .font(.system(size: 10, weight: .medium))
            .foregroundStyle(.secondary)
            .padding(.top, 5)
        }
        .padding(.horizontal, 17)
        .padding(.vertical, 15)
        .frame(width: 344, height: 190)
        .glassEffect(.regular, in: .rect(cornerRadius: 22))
    }

    private var primaryValue: String {
        switch selected {
        case .cpu: Readout.percent(latest?.cpu, decimals: 1)
        case .memory: Readout.capacity(latest?.memoryUsed, ram: true)
        case .network: Readout.rate(latest?.download)
        case .disk: Readout.percent(latest?.diskRatio, decimals: 1)
        }
    }
    private var secondaryLabel: String {
        switch selected {
        case .cpu: "\(ProcessInfo.processInfo.activeProcessorCount) 个逻辑核心"
        case .memory: "共 " + Readout.capacity(latest?.memoryTotal, ram: true, precise: false)
        case .network: "下载 ↓   上传 ↑"
        case .disk: "共 " + Readout.capacity(latest?.diskTotal, precise: false)
        }
    }
    private var supportValue: String {
        switch selected {
        case .cpu:
            switch ProcessInfo.processInfo.thermalState {
            case .nominal: "热状态正常"
            case .fair: "轻微升温"
            case .serious: "温度较高"
            case .critical: "温度过高"
            @unknown default: ""
            }
        case .memory: "占用 " + Readout.percent(latest?.memoryRatio, decimals: 1)
        case .network: ""
        case .disk: "可用 " + Readout.capacity(latest?.diskFree)
        }
    }

    private func tile(_ metric: Metric) -> some View {
        let color = metric.color(scheme)
        let isSelected = selected == metric
        let value = metric == .network ? Readout.rate(latest?.download) : Readout.percent(latest?.value(for: metric))
        return Button {
            withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.2)) {
                monitor.showSettings = false
                monitor.selected = metric
            }
        } label: {
            VStack(spacing: 9) {
                HStack(spacing: 5) {
                    Image(systemName: metric == .network ? "arrow.down" : metric.symbol).font(.system(size: 13, weight: .semibold)).foregroundStyle(color)
                    Text(metric == .network ? "下载" : metric.label)
                        .font(.system(size: 12, weight: .medium)).fixedSize()
                    Spacer(minLength: 2)
                    Text(value).font(.system(size: 13, weight: .semibold, design: .rounded))
                        .monospacedDigit().lineLimit(1).minimumScaleFactor(0.72)
                }
                if metric == .network {
                    HStack(spacing: 5) {
                        Image(systemName: "arrow.up").foregroundStyle(uploadTint)
                        Text("上传")
                        Spacer()
                        Text(Readout.rate(latest?.upload)).monospacedDigit()
                    }
                    .font(.system(size: 11, weight: .medium)).foregroundStyle(.secondary)
                    .frame(height: 7)
                } else {
                    GeometryReader { bounds in
                        Capsule().fill(.primary.opacity(0.08)).overlay(alignment: .leading) {
                            Capsule().fill(color)
                                .frame(width: bounds.size.width * min(1, max(0, latest?.value(for: metric) ?? 0)))
                        }
                    }.frame(height: 5)
                }
            }
            .padding(.horizontal, 13)
            .frame(width: 167.5, height: 64)
            .contentShape(.rect(cornerRadius: 17))
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.tint(isSelected ? color.opacity(0.14) : Color.clear).interactive(), in: .rect(cornerRadius: 17))
        .overlay { RoundedRectangle(cornerRadius: 17).stroke(color.opacity(isSelected ? 0.6 : 0), lineWidth: 1.2).allowsHitTesting(false) }
        .accessibilityLabel(metric.title)
        .accessibilityValue(metric == .network ? "下载 \(value)，上传 \(Readout.rate(latest?.upload))" : value)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .help("查看\(metric.title)趋势")
    }

    private var footer: some View {
        HStack {
            Label("已运行 " + Readout.uptime(ProcessInfo.processInfo.systemUptime), systemImage: "clock")
                .font(.system(size: 11)).foregroundStyle(.secondary)
            Spacer()
            Button(action: openActivity) {
                HStack(spacing: 4) {
                    Text("活动监视器")
                    Image(systemName: "arrow.up.right").font(.system(size: 9, weight: .semibold))
                }
                .font(.system(size: 11, weight: .medium))
                .padding(.horizontal, 3).padding(.vertical, 2)
            }
            .buttonStyle(.glass)
            .controlSize(.small)
        }
        .padding(.horizontal, 5).frame(height: 24)
    }
}
