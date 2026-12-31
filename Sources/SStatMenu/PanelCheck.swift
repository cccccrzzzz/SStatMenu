#if DEBUG
import AppKit
import SwiftUI

/// Exercise actual button hit testing in this debug process without moving the cursor.
@MainActor func checkMetricSwitches(_ popover: NSPopover, monitor: Monitor) async -> Bool {
    guard let view = popover.contentViewController?.view, let window = view.window else { return false }
    // The cyclic sequence includes every ordered pair, including repeated clicks.
    let cycle: [Metric] = [.cpu, .cpu, .memory, .cpu, .network, .cpu, .disk, .memory,
                           .memory, .network, .memory, .disk, .network, .network, .disk, .disk]
    let left = view.bounds.midX - MetricStrip.width / 2 + MetricStrip.inset
    let bottom = Dashboard.footerHeight + MetricStrip.height / 2
    var count = 0
    for offset in [0.5, 0.1, 0.9] as [CGFloat] {
        for target in cycle {
            guard let index = Metric.allCases.firstIndex(of: target) else { return false }
            let x = left + (CGFloat(index) + offset) * MetricStrip.cellWidth
            let point = NSPoint(x: x, y: view.isFlipped ? view.bounds.maxY - bottom : bottom)
            for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                guard let event = NSEvent.mouseEvent(
                    with: type, location: view.convert(point, to: nil), modifierFlags: [],
                    timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                    context: nil, eventNumber: count, clickCount: 1, pressure: 1
                ) else { return false }
                NSApp.postEvent(event, atStart: false)
            }
            count += 1
            try? await Task.sleep(for: .milliseconds(40))
            guard popover.isShown, popover.contentSize == Dashboard.size,
                  monitor.selected == target, !monitor.showSettings else {
                print("Switch failed", count, "expected", target, "found", monitor.selected, popover.contentSize)
                return false
            }
        }
    }
    print("Verified", count, "metric clicks in the open popover")
    return true
}

/// Render the app's views with real samples and isolated preferences.
@MainActor func checkPanels() async {
    let domain = "SStatMenu.preview." + UUID().uuidString
    guard let defaults = UserDefaults(suiteName: domain) else { exit(1) }
    let monitor = Monitor(defaults: defaults)
    let folder = URL(filePath: FileManager.default.currentDirectoryPath).appending(path: ".build/panels")
    do {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let full = CommandLine.arguments.contains("--full-history")
        monitor.start()
        try await Task.sleep(for: .seconds(full ? 65.0 : Double(monitor.interval) + 1))
        monitor.stop()
        guard let sample = monitor.latest, sample.cpu != nil, sample.memoryUsed != nil, sample.diskFree != nil,
              !full || monitor.history.samples.count == monitor.history.capacity
        else { throw CocoaError(.coderReadCorrupt) }
        print("Pressure", sample.memoryPressure?.label ?? "—", "interval", monitor.interval,
              "samples", monitor.history.samples.count, "memory", Readout.percent(sample.memoryRatio))
        for theme in [ColorScheme.light, .dark] {
            let suffix = theme == .dark ? "dark" : "light"
            for finish in PanelFinish.allCases {
                monitor.finish = finish
                for style in PanelStyle.allCases {
                    monitor.panelStyle = style
                    for section in Metric.allCases.map(Optional.some) + [nil] {
                        monitor.showSettings = section == nil
                        monitor.selected = section ?? monitor.mode.initialMetric
                        let dashboard = Dashboard(monitor: monitor, openActivity: {}, quit: {})
                            .background(theme == .dark ? Color(white: 0.12) : Color(white: 0.95))
                            .environment(\.colorScheme, theme)
                        let size = NSHostingView(rootView: dashboard).fittingSize
                        guard size == Dashboard.size else {
                            print("Invalid size", size)
                            throw CocoaError(.coderInvalidValue)
                        }
                        let prefix = (finish == .silver ? "silver-" : "") + (style == .dial ? "" : "ruler-")
                        try render(dashboard, to: folder.appending(path: "\(prefix)\(section?.rawValue ?? "settings")-\(suffix).png"))
                    }
                }
            }
        }
        try render(MenuProof(sample: sample), to: folder.appending(path: "menu.png"))
        print("Rendered both appearances, finishes, layouts and all menu glyphs")
    } catch {
        defaults.removePersistentDomain(forName: domain)
        print("Panel check failed: \(error)")
        exit(1)
    }
    defaults.removePersistentDomain(forName: domain)
    NSApp.terminate(nil)
}

@MainActor private func render(_ content: some View, to url: URL) throws {
    let renderer = ImageRenderer(content: content)
    renderer.scale = 2
    guard let image = renderer.cgImage,
          let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])
    else { throw CocoaError(.fileWriteUnknown) }
    try png.write(to: url, options: .atomic)
}

/// Enlarged artwork above two strips with the measured 18 pt image and 2 pt gap.
private struct MenuProof: View {
    let sample: SystemSample
    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                ForEach(MenuGlyph.allCases) { glyph in
                    VStack(spacing: 8) {
                        let mark = MenuMark(glyph: glyph, mode: .memory, sample: sample)
                        Image(nsImage: glyph.image(percent: mark.percent, side: 44)).renderingMode(.template)
                        Text(glyph.label).font(.system(size: 12, weight: .medium))
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            .frame(height: 112)
            .foregroundStyle(Color(white: 0.095))
            .background(LinearGradient(colors: [Color(white: 0.86), Color(white: 0.96)],
                                       startPoint: .topLeading, endPoint: .bottomTrailing))
            ForEach([false, true], id: \.self) { dark in
                HStack(spacing: 0) {
                    ForEach(MenuGlyph.allCases) { glyph in
                        HStack(spacing: 2) {
                            Image(nsImage: MenuMark(glyph: glyph, mode: .memory, sample: sample).image)
                                .renderingMode(.template)
                            Text(StatusMode.memory.readout(sample)).font(.system(size: 12, weight: .medium).monospacedDigit())
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
                .frame(height: 38)
                .foregroundStyle(dark ? Color.white : Color.black)
                .background(dark ? Color(white: 0.11) : Color(white: 0.995))
            }
        }
        .frame(width: 372)
    }
}
#endif
