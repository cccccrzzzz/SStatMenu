import SwiftUI

struct Dashboard: View {
    @Bindable var monitor: Monitor
    let openActivity: () -> Void
    let quit: () -> Void
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast
    @State private var hovered: Metric?
    @Namespace private var selection

    private var selected: Metric { monitor.selected }
    private var sample: SystemSample? { monitor.latest }
    private var dark: Bool { scheme == .dark }
    private var surface: PanelSurface { PanelSurface(monitor.finish, reduceTransparency: reduceTransparency) }
    private var glass: Bool { surface == .glass }
    private var ink: Color { Color(white: dark ? 0.95 : 0.09) }
    private var muted: Color {
        if contrast == .increased { return ink }
        if glass { return Color(white: dark ? 0.91 : 0.17) }
        return Color(white: dark ? 0.72 : 0.36)
    }
    private var palette: Palette { Palette(selected, scheme: scheme, pressure: sample?.memoryPressure) }
    private var transition: Animation? { reduceMotion ? nil : .easeInOut(duration: 0.18) }
    private static let volume = (try? URL(filePath: "/").resourceValues(forKeys: [.volumeNameKey]).volumeName) ?? "启动卷"

    static let size = CGSize(width: 372, height: 470)

    var body: some View {
        Group {
            if monitor.showSettings { preferences } else { dashboard }
        }
        .frame(width: Self.size.width, height: Self.size.height, alignment: .top)
        .foregroundStyle(ink)
        .background {
            // Let AppKit clip the background through the popover's arrow,
            // keeping all interactive content within the normal content rect.
            PanelBackground(surface: surface)
                .padding(-20)
                .allowsHitTesting(false)
        }
    }

    private var dashboard: some View {
        VStack(spacing: 0) {
            instrument
            TimelinePlot(metric: selected, history: monitor.history, palette: palette, labelColor: muted)
                .frame(height: 83)
                .padding(.horizontal, 20)
                .padding(.top, 4)
            measurements
                .frame(height: 54)
                .padding(.top, 4)
                .padding(.horizontal, 16)
            switcher.padding(.top, 7)
            footer.frame(height: 36)
        }
    }

    private var instrument: some View {
        let reading = InstrumentReading(metric: selected, history: monitor.history)
        let dial = monitor.panelStyle == .dial
        return ZStack(alignment: .top) {
            if glass {
                InstrumentLens(style: monitor.panelStyle)
                    .allowsHitTesting(false).accessibilityHidden(true)
            }
            InstrumentFace(fraction: reading.fraction, markings: reading.markings, style: monitor.panelStyle,
                           glass: glass)
                .animation(reduceMotion ? nil : .easeOut(duration: 0.22), value: reading.fraction)
                // Never sweep from a missing sample or across different network scales.
                .id(reading.fraction == nil ? [] : reading.markings)
            VStack(spacing: 0) {
                Text(instrumentTitle)
                    .font(.system(size: 12, weight: .medium)).tracking(1.3)
                    .foregroundStyle(muted)
                    .frame(height: 18)
                HStack(alignment: .firstTextBaseline, spacing: selected == .network ? 5 : 2) {
                    Text(reading.number)
                        .font(.system(size: dial ? 48 : 52, weight: .regular).monospacedDigit())
                        .tracking(-1.7)
                        .contentTransition(.numericText())
                    Text(reading.unit)
                        .font(.system(size: selected == .network ? 14 : 19, weight: .medium))
                        .foregroundStyle(muted)
                }
                .lineLimit(1).minimumScaleFactor(0.68)
                .frame(height: 63)
                .accessibilityElement(children: .combine)
                subtitle
                    .font(.system(size: 11.5, weight: .medium).monospacedDigit())
                    .lineLimit(1).minimumScaleFactor(0.82)
                    .frame(height: 24)
            }
            .frame(width: dial ? 158 : 256)
            .offset(y: dial ? 74 : 32)
            .accessibilityElement(children: .combine)
            header
        }
        .frame(width: Self.size.width, height: 218)
    }

    private var instrumentTitle: String {
        switch selected {
        case .cpu: "CPU 使用率"
        case .memory: "内存占用"
        case .network: "网络下载"
        case .disk: "系统盘占用"
        }
    }

    private var header: some View {
        HStack(spacing: 7) {
            if monitor.showSettings {
                Image(nsImage: MenuMark(glyph: monitor.glyph, mode: monitor.mode, sample: sample).image)
                    .renderingMode(.template).accessibilityHidden(true)
                Text("显示设置").font(.system(size: 14, weight: .semibold))
            } else {
                Text("S STAT").font(.system(size: 10.5, weight: .bold))
                    .tracking(1.3)
                    .foregroundStyle(muted)
                    .accessibilityLabel("S Stat Menu")
            }
            Spacer()
            Button {
                withAnimation(transition) { monitor.showSettings.toggle() }
            } label: {
                Image(systemName: monitor.showSettings ? "checkmark" : "slider.horizontal.3")
                    .font(.system(size: 13, weight: .medium))
                    .frame(width: 30, height: 30).contentShape(.circle)
            }
            .buttonStyle(.plain)
            .glassEffect(.regular.interactive(), in: .circle)
            .help(monitor.showSettings ? "完成" : "显示设置")
            .accessibilityLabel(monitor.showSettings ? "完成" : "显示设置")
        }
        .padding(.leading, 19)
        .padding(.trailing, 14)
        .padding(.top, 12)
        .frame(height: 49)
    }

    @ViewBuilder private var subtitle: some View {
        switch selected {
        case .cpu:
            Text(thermalState).foregroundStyle(muted)
        case .memory:
            HStack(spacing: 6) {
                if sample?.memoryPressure != nil {
                    Circle().fill(palette.ink).frame(width: 6, height: 6)
                }
                Text("压力" + (sample?.memoryPressure?.label ?? "未知"))
            }
            .padding(.horizontal, 10)
            .frame(height: 23)
            .background(palette.ink.opacity(0.085), in: .capsule)
            .accessibilityLabel("内存压力" + (sample?.memoryPressure?.label ?? "未知"))
            .help("macOS 报告的内存压力等级")
        case .network:
            Label("上传 " + Readout.rate(sample?.upload), systemImage: "arrow.up")
                .foregroundStyle(muted)
        case .disk:
            Text(Self.volume).foregroundStyle(muted)
        }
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

    private var measurements: some View {
        let samples = monitor.history.samples
        return HStack(spacing: 0) {
            switch selected {
            case .cpu:
                let readings = samples.compactMap(\.cpu)
                statistic("平均使用率", Readout.percent(readings.mean, decimals: 1))
                statistic("峰值", Readout.percent(readings.max(), decimals: 1))
                statistic("逻辑核心", "\(ProcessInfo.processInfo.activeProcessorCount)")
            case .memory:
                let used = Readout.capacity(sample?.memoryUsed, ram: true)
                let total = Readout.capacity(sample?.memoryTotal, ram: true, precise: false)
                let amount = used.hasSuffix(" GB") && total.hasSuffix(" GB") ? String(used.dropLast(3)) : used
                statistic("已用 / 总量", amount + " / " + total)
                statistic("已压缩", Readout.capacity(sample?.compressed, ram: true))
                statistic("交换空间", Readout.capacity(sample?.swapUsed, ram: true))
            case .network:
                let down = samples.compactMap(\.download)
                statistic("平均下载", Readout.rate(down.mean), key: .download)
                statistic("平均上传", Readout.rate(samples.compactMap(\.upload).mean), key: .upload)
                statistic("下载峰值", Readout.rate(down.max()))
            case .disk:
                statistic("已用空间", Readout.capacity(sample?.diskUsed))
                statistic("可用空间", Readout.capacity(sample?.diskFree))
                statistic("总容量", Readout.capacity(sample?.diskTotal, precise: false))
            }
        }
        .background {
            HStack(spacing: 0) {
                ForEach(0..<3) { index in
                    if index > 0 { Rectangle().fill(ink.opacity(0.10)).frame(width: 0.6, height: 27) }
                    Color.clear.frame(maxWidth: .infinity)
                }
            }
        }
    }

    private enum LineKey { case download, upload }

    private func statistic(_ label: String, _ value: String, key: LineKey? = nil) -> some View {
        VStack(spacing: 4) {
            HStack(spacing: 5) {
                if let key {
                    Path { path in
                        path.move(to: CGPoint(x: 0, y: 1))
                        path.addLine(to: CGPoint(x: 15, y: 1))
                    }
                    .stroke(key == .download ? palette.ink : palette.edge,
                            style: StrokeStyle(lineWidth: 1.4, lineCap: .round,
                                               dash: key == .download ? [] : TrendGraph.uploadDash))
                    .frame(width: 15, height: 2)
                    .accessibilityHidden(true)
                }
                Text(label)
                    .font(.system(size: 11))
                    .foregroundStyle(muted)
            }
            Text(value)
                .font(.system(size: 14, weight: .medium).monospacedDigit())
                .lineLimit(1).minimumScaleFactor(0.74)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }

    private var switcher: some View {
        HStack(spacing: 1) {
            ForEach(Metric.allCases) { metric in
                let active = metric == selected
                let inverted = active && (!glass || dark)
                let foreground = inverted ? Color(white: dark ? 0.09 : 0.99) : ink
                Button {
                    withAnimation(transition) { monitor.selected = metric }
                } label: {
                    VStack(spacing: 5) {
                        Text(metric == .network ? "下载" : metric.label)
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(active ? foreground.opacity(glass ? 0.92 : 0.82) : muted)
                        HStack(spacing: 4) {
                            if metric == .memory, let pressure = sample?.memoryPressure {
                                // The selected segment reverses the background's polarity.
                                let surface: ColorScheme = inverted ? (dark ? .light : .dark) : scheme
                                let dot = Palette(.memory, scheme: surface, pressure: pressure).ink
                                Circle().fill(pressure == .normal ? foreground : dot).frame(width: 5, height: 5)
                            }
                            Text(summary(metric))
                                .font(.system(size: 13, weight: .medium).monospacedDigit())
                                .lineLimit(1).minimumScaleFactor(0.72)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .foregroundStyle(foreground)
                    .frame(height: 54)
                    .contentShape(.rect(cornerRadius: 16))
                    .background {
                        if active && glass {
                            GlassSelection(shape: RoundedRectangle(cornerRadius: 16))
                                .matchedGeometryEffect(id: "selectedMetric", in: selection)
                        } else if active {
                            RoundedRectangle(cornerRadius: 16)
                                .fill(LinearGradient(colors: [Color(white: dark ? 1 : 0.26),
                                                              Color(white: dark ? 0.78 : 0.075)],
                                                     startPoint: .topLeading, endPoint: .bottomTrailing))
                                .overlay {
                                    RoundedRectangle(cornerRadius: 16)
                                        .strokeBorder(.white.opacity(dark ? 0.75 : 0.1), lineWidth: 0.7)
                                }
                                .matchedGeometryEffect(id: "selectedMetric", in: selection)
                        } else if hovered == metric {
                            RoundedRectangle(cornerRadius: 16).fill(ink.opacity(0.055))
                        }
                    }
                }
                .buttonStyle(.plain)
                .onHover { inside in
                    if inside { hovered = metric }
                    else if hovered == metric { hovered = nil }
                }
                .accessibilityLabel(metric == .network ? "网络下载" : metric.title)
                .accessibilityValue(summary(metric))
                .accessibilityAddTraits(active ? .isSelected : [])
                .help(metric == .network ? "下载 \(summary(metric))，上传 \(Readout.rate(sample?.upload))" : "查看\(metric.title)")
            }
        }
        .padding(5)
        .frame(width: 344)
        .background {
            if glass { RoundedRectangle(cornerRadius: 21).fill(.black.opacity(0.075)) }
        }
        .glassEffect(.regular, in: .rect(cornerRadius: 21))
    }

    private func summary(_ metric: Metric) -> String {
        switch metric {
        case .cpu: Readout.percent(sample?.cpu)
        case .memory: sample?.memoryPressure?.label ?? "—"
        case .network: Readout.rate(sample?.download)
        case .disk: Readout.percent(sample?.diskRatio)
        }
    }

    private var footer: some View {
        HStack {
            Label("已运行 " + Readout.uptime(ProcessInfo.processInfo.systemUptime), systemImage: "clock")
                .foregroundStyle(muted)
            Spacer()
            Button(action: openActivity) {
                HStack(spacing: 4) {
                    Text("活动监视器")
                    Image(systemName: "arrow.up.right").font(.system(size: 9, weight: .semibold))
                }
                .frame(height: 24)
                .contentShape(.capsule)
            }
            .buttonStyle(.plain)
        }
        .font(.system(size: 11))
        .padding(.horizontal, 22)
    }

    private var preferences: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            VStack(alignment: .leading, spacing: 13) {
                setting("菜单栏图标") {
                    ForEach(MenuGlyph.allCases) { glyph in
                        option(active: monitor.glyph == glyph) {
                            monitor.glyph = glyph
                        } label: {
                            Image(nsImage: MenuMark(glyph: glyph, mode: monitor.mode, sample: sample).image)
                                .renderingMode(.template)
                            Text(glyph.label)
                        }
                        .accessibilityLabel(glyph.label)
                    }
                }
                setting("菜单栏显示") {
                    ForEach(StatusMode.allCases) { mode in
                        option(active: monitor.mode == mode) {
                            monitor.mode = mode
                            monitor.selected = mode.initialMetric
                        } label: { Text(mode.shortLabel) }
                        .accessibilityLabel(mode.label)
                    }
                }
                setting("仪表样式") {
                    ForEach(PanelStyle.allCases) { style in
                        option(active: monitor.panelStyle == style) {
                            withAnimation(transition) { monitor.panelStyle = style }
                        } label: { Text(style.label) }
                    }
                }
                setting("面板材质", note: reduceTransparency ? "系统已开启「减少透明度」" : nil) {
                    ForEach(PanelFinish.allCases) { finish in
                        option(active: monitor.finish == finish) {
                            monitor.finish = finish
                        } label: { Text(finish.label) }
                    }
                }
                setting("刷新间隔") {
                    ForEach(Monitor.intervals, id: \.self) { seconds in
                        option(active: monitor.interval == seconds) {
                            monitor.changeInterval(seconds)
                        } label: { Text("\(seconds) 秒") }
                    }
                }
            }
            .padding(.horizontal, 18).padding(.top, 10)
            Spacer()
            HStack {
                Text("S Stat Menu  " + (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "开发版"))
                    .foregroundStyle(muted)
                Spacer()
                Button(action: quit) {
                    Text("退出应用").padding(.horizontal, 11)
                        .frame(height: 24).contentShape(.capsule)
                }
                .buttonStyle(.plain)
                .glassEffect(.regular.interactive(), in: .capsule)
            }
            .font(.system(size: 11))
            .padding(.horizontal, 21).padding(.bottom, 17)
        }
    }

    private func setting<Content: View>(_ title: String, note: String? = nil,
                                        @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 8) {
                Text(title).font(.system(size: 12, weight: .medium))
                if let note {
                    Text(note).font(.system(size: 10.5)).foregroundStyle(muted)
                }
            }
            .padding(.leading, 4)
            HStack(spacing: 0, content: content)
                .padding(3)
                .background { if glass { Capsule().fill(.black.opacity(0.075)) } }
                .glassEffect(.regular, in: .capsule)
        }
    }

    private func option<Content: View>(active: Bool, action: @escaping () -> Void,
                                       @ViewBuilder label: () -> Content) -> some View {
        Button(action: action) {
            HStack(spacing: 5, content: label)
                .font(.system(size: 12, weight: active ? .semibold : .regular))
                .foregroundStyle(glass && active ? Color(white: 0.08) : ink)
                .lineLimit(1).minimumScaleFactor(0.85)
                .frame(maxWidth: .infinity).frame(height: 31)
                .background {
                    if active && glass {
                        GlassSelection(shape: Capsule())
                    } else if active {
                        Capsule().fill(ink.opacity(dark ? 0.16 : 0.09))
                    }
                }
                .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(active ? .isSelected : [])
    }
}
