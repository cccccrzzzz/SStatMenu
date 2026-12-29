import Foundation
import AppKit
import SwiftUI
import Testing
@testable import SStatMenu

@Suite("面板与菜单栏")
struct MonitorTests {
    private func point(_ cpu: Double?, down: Double? = nil, up: Double? = nil,
                       pressure: MemoryPressure? = nil) -> SystemSample {
        SystemSample(cpu: cpu, memoryUsed: 18 << 30, memoryTotal: 24 << 30,
                     memoryPressure: pressure, compressed: 2 << 30, swapUsed: 0,
                     diskFree: 100_000_000_000, diskTotal: 500_000_000_000,
                     download: down, upload: up)
    }

    @Test func percentagesAndCapacity() {
        #expect(Readout.percent(nil) == "—")
        #expect(Readout.percent(.nan) == "—")
        #expect(Readout.percent(0.437, decimals: 1) == "43.7%")
        #expect(Readout.capacity(24 << 30, ram: true, precise: false) == "24 GB")
        #expect(Readout.capacity(0, ram: true) == "0 B")
        #expect(Readout.capacity(32 << 10, ram: true) == "32 KB")
        #expect(Readout.capacity(384 << 20, ram: true) == "384 MB")
        #expect(Readout.capacity(500_000_000_000) == "500.0 GB")
        #expect(point(nil).memoryRatio == 0.75)
        #expect(point(nil).diskRatio == 0.8)
    }

    @Test func pressureIsIndependentOfUsage() {
        #expect(StatusMode.pressure.readout(nil) == "—")
        #expect(StatusMode.pressure.readout(point(0.3)) == "—")
        for (level, text) in [(MemoryPressure.normal, "正常"), (.warning, "警告"), (.critical, "严重")] {
            let sample = point(0.3, pressure: level)
            #expect(StatusMode.memory.readout(sample) == "75%")
            #expect(StatusMode.pressure.readout(sample) == text)
            #expect(sample.continuousValue(for: .memory) == nil)
        }
    }

    @Test(arguments: [1, 2, 5])
    func pressureTimelinePreservesGaps(interval: Int) {
        var history = History(interval: interval)
        #expect(history.visibleSeconds == 10)
        #expect(history.sample(atColumn: 0) == nil)
        history.record(point(0, pressure: .warning))
        history.record(point(0))
        history.record(point(0, pressure: .normal))
        let slots = history.visibleColumns
        #expect(history.sample(atColumn: slots - 4) == nil)
        #expect(history.sample(atColumn: slots - 3)?.memoryPressure == .warning)
        #expect(history.sample(atColumn: slots - 2)?.memoryPressure == nil)
        #expect(history.sample(atColumn: slots - 1)?.memoryPressure == .normal)
        #expect(history.sample(atColumn: slots) == nil)
        for _ in 0..<history.capacity { history.record(point(0, pressure: .critical)) }
        #expect(history.visibleSeconds == 60)
        #expect(history.sample(atColumn: 0)?.memoryPressure == .critical)
    }

    @Test @MainActor func pressureGraphSeparatesLevelsInBothAppearances() throws {
        // Synthetic flags only. Never induce memory pressure on the host.
        var history = History(interval: 5)
        for _ in 0..<9 { history.record(point(0)) }
        for pressure in [MemoryPressure.normal, .warning, .critical] {
            history.record(point(0, pressure: pressure))
        }
        history.record(point(0))
        for scheme in [ColorScheme.light, .dark] {
            let view = PressureGraph(history: history).frame(width: 260, height: 44)
                .environment(\.colorScheme, scheme)
            let renderer = ImageRenderer(content: view)
            renderer.scale = 1
            let bitmap = try NSBitmapImageRep(cgImage: #require(renderer.cgImage))
            // Thirteen equal slots. Measure the rendered, nontransparent pixels.
            func column(_ index: Int) -> [NSColor] {
                (0..<44).compactMap { y in
                    bitmap.colorAt(x: 20 * index + 10, y: y)?.usingColorSpace(.sRGB)
                }.filter { $0.alphaComponent > 0.1 }
            }
            let normal = column(9), warning = column(10), critical = column(11)
            #expect(!normal.isEmpty && normal.count < warning.count)
            #expect(warning.count < critical.count)
            #expect(column(12).isEmpty)
            let green = try #require(normal.first)
            let amber = try #require(warning.first)
            let red = try #require(critical.first)
            #expect(green.greenComponent > green.redComponent)
            #expect(amber.redComponent > amber.greenComponent && amber.greenComponent > amber.blueComponent)
            #expect(red.redComponent > red.greenComponent)
        }
    }

    @Test func throughputAndUptime() {
        #expect(Readout.rate(nil) == "—")
        #expect(Readout.rate(-1) == "—")
        #expect(Readout.rate(0) == "0 B/s")
        #expect(Readout.rate(12_400) == "12.4 KB/s")
        #expect(Readout.rate(1_500_000) == "1.5 MB/s")
        #expect(Readout.uptime(90_000) == "1 天 1 小时")
    }

    @Test(arguments: [1, 2, 5])
    func oneMinuteBuffer(interval: Int) {
        var history = History(interval: interval)
        let limit = 60 / interval + 1
        for i in 0...limit { history.record(point(Double(i) / 100)) }
        #expect(history.samples.count == limit)
        #expect(history.samples.first?.cpu == 0.01)
        #expect(history.samples.last?.cpu == Double(limit) / 100)
        #expect(history.scale(for: .memory) == 1)
    }

    @Test func bothNetworkDirectionsAffectScale() {
        var history = History(interval: 5)
        history.record(point(nil))
        #expect(history.scale(for: .network) > 0)
        history.record(point(0.2, down: 1, up: 650_000))
        #expect(history.scale(for: .network) >= 650_000)
        history.record(point(0.1, down: 900_000, up: 0))
        #expect(history.scale(for: .network) >= 900_000)
    }

    @Test @MainActor func optionsAndSymbols() {
        let id = "SStatMenu-test-" + UUID().uuidString
        guard let defaults = UserDefaults(suiteName: id) else { Issue.record("缺少测试偏好域"); return }
        defer { defaults.removePersistentDomain(forName: id) }
        defaults.set(-1, forKey: "seconds")
        let monitor = Monitor(defaults: defaults)
        #expect(monitor.interval == 2)
        #expect(monitor.mode == .cpu)
        monitor.changeInterval(3)
        #expect(monitor.interval == 2)
        monitor.changeInterval(5)
        monitor.stop()
        monitor.mode = .memory
        #expect(Monitor(defaults: defaults).mode == .memory)
        monitor.mode = .pressure
        #expect(Monitor(defaults: defaults).mode == .pressure)
        #expect(Monitor(defaults: defaults).interval == 5)
        #expect(StatusMode.memory.readout(point(nil)) == "75%")
        #expect(StatusMode.icon.readout(nil).isEmpty)
        for icon in Metric.allCases.map(\.symbol) + StatusMode.allCases.map(\.symbol) + ["slider.horizontal.3", "clock", "checkmark"] {
            #expect(NSImage(systemSymbolName: icon, accessibilityDescription: nil) != nil)
        }
    }
}
