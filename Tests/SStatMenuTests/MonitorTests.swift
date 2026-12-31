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
        #expect(point(nil).diskUsed == 400_000_000_000)
        #expect([Double]().mean == nil)
        #expect([point(nil), point(0.25), point(0.75)].compactMap(\.cpu).mean == 0.5)
    }

    @Test func menuMarksUseOnlyBoundedQuantities() {
        let sample = point(0.42, down: 1_500_000, pressure: .normal)
        #expect(MenuMark(glyph: .orbit, mode: .memory, sample: sample).percent == 75)
        #expect(MenuMark(glyph: .orbit, mode: .cpu, sample: sample).percent == 42)
        #expect(MenuMark(glyph: .orbit, mode: .cpu, sample: point(1.2)).percent == 100)
        #expect(MenuMark(glyph: .orbit, mode: .cpu, sample: point(.nan)).percent == nil)
        for mode in [StatusMode.icon, .network, .pressure] {
            #expect(MenuMark(glyph: .orbit, mode: mode, sample: sample).percent == nil)
            #expect(MenuMark(glyph: .dial, mode: mode, sample: sample).percent == nil)
        }
        #expect(MenuMark(glyph: .dial, mode: .cpu, sample: sample).percent == 42)
        #expect(MenuMark(glyph: .bars, mode: .cpu, sample: sample)
                == MenuMark(glyph: .bars, mode: .cpu, sample: point(0.92)))
    }

    @Test @MainActor func glyphsHaveTemplateMasksAtBothScales() throws {
        for glyph in MenuGlyph.allCases {
            let image = glyph.image(percent: 75)
            #expect(image.isTemplate)
            #expect(image.size == CGSize(width: 18, height: 18))
            for scale in [1, 2] {
                let renderer = ImageRenderer(content: Image(nsImage: image).renderingMode(.template))
                renderer.scale = CGFloat(scale)
                let bitmap = try NSBitmapImageRep(cgImage: #require(renderer.cgImage))
                #expect(bitmap.pixelsWide == 18 * scale)
                #expect(bitmap.pixelsHigh == 18 * scale)
                var painted = 0
                for y in 0..<bitmap.pixelsHigh {
                    for x in 0..<bitmap.pixelsWide {
                        if let pixel = bitmap.colorAt(x: x, y: y), pixel.alphaComponent > 0.15 {
                            painted += 1
                        }
                    }
                }
                #expect(painted > 24 * scale * scale)
                #expect(painted < 180 * scale * scale)
            }
        }
    }

    @Test @MainActor func dialNeedleMovesFromLeftOverTheTopToRight() throws {
        // Subtract the neutral template so only the needle contributes.
        func mask(_ percent: Int?) throws -> [CGFloat] {
            let image = MenuGlyph.dial.image(percent: percent)
            let renderer = ImageRenderer(content: Image(nsImage: image).renderingMode(.template))
            renderer.scale = 2
            let bitmap = try NSBitmapImageRep(cgImage: #require(renderer.cgImage))
            return (0..<36 * 36).map { bitmap.colorAt(x: $0 % 36, y: $0 / 36)?.alphaComponent ?? 0 }
        }
        let base = try mask(nil)
        for percent in [0, 25, 50, 75, 100] {
            let current = try mask(percent)
            var dx: CGFloat = 0, dy: CGFloat = 0, area: CGFloat = 0
            for i in base.indices {
                let alpha = max(0, current[i] - base[i])
                dx += (CGFloat(i % 36) + 0.5 - 18) * alpha
                dy += (CGFloat(i / 36) + 0.5 - 20.6) * alpha
                area += alpha
            }
            try #require(area > 8)
            let angle = (150 + CGFloat(percent) * 2.4) * CGFloat.pi / 180
            #expect(dx * cos(angle) + dy * sin(angle) > area * 4)
            #expect(abs(dx * sin(angle) - dy * cos(angle)) < area)
        }
    }

    @Test @MainActor func missingInstrumentNeverGainsAPointerDuringTransition() {
        for style in PanelStyle.allCases {
            var face = InstrumentFace(fraction: nil, markings: ["0", "100"], style: style)
            face.animatableData = 0.5
            #expect(face.fraction == nil)
            face.fraction = 0.25
            face.animatableData = 0.75
            #expect(face.fraction == 0.75)
        }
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
            let silver = try #require(normal.first)
            let amber = try #require(warning.first)
            let red = try #require(critical.first)
            #expect(abs(silver.greenComponent - silver.redComponent) < 0.02)
            #expect(amber.redComponent > amber.greenComponent && amber.greenComponent > amber.blueComponent)
            #expect(red.redComponent > red.greenComponent)
        }
    }

    @Test func throughputAndUptime() {
        #expect(Readout.rate(nil) == "—")
        #expect(Readout.rate(-1) == "—")
        #expect(Readout.rate(0) == "0 B/s")
        #expect(Readout.rate(12_400) == "12.4 KB/s")
        #expect(Readout.rate(999_499) == "999 KB/s")
        #expect(Readout.rate(999_500) == "1.0 MB/s")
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
        history.record(point(0.1, down: .infinity, up: 1_500_000))
        #expect(history.scale(for: .network) == 2_000_000)
        #expect(InstrumentReading(metric: .network, history: history).fraction == nil)
    }

    @Test func instrumentTracksTheRightMeasurement() {
        var history = History(interval: 5)
        let empty = InstrumentReading(metric: .cpu, history: history)
        #expect(empty.fraction == nil)
        #expect(empty.number == "—")
        history.record(point(1, pressure: .critical))
        let cpu = InstrumentReading(metric: .cpu, history: history)
        #expect(cpu.fraction == 1)
        #expect(cpu.number == "100.0")
        #expect(cpu.markings == (0...10).map { String($0 * 10) })
        let memory = InstrumentReading(metric: .memory, history: history)
        #expect(memory.fraction == 0.75)
        #expect(memory.number == "75.0")
        #expect(InstrumentReading(metric: .disk, history: history).fraction == 0.8)
        history.record(point(0))
        #expect(InstrumentReading(metric: .cpu, history: history).fraction == 0)
    }

    @Test func interpolationRequiresTheSameMetricAndScale() {
        var history = History(interval: 5)
        func scale(_ metric: Metric) -> InstrumentReading.Scale {
            InstrumentReading(metric: metric, history: history).scale
        }
        let waiting = scale(.cpu)
        history.record(point(0.35, down: 1_200_000))
        let cpu = scale(.cpu), network = scale(.network)
        #expect(cpu != waiting)
        #expect(Set(Metric.allCases.map(scale)).count == Metric.allCases.count)
        history.record(point(0.8, down: 1_600_000))
        #expect(cpu == scale(.cpu))
        #expect(network == scale(.network))
        history.record(point(nil, down: 1_600_000, up: 3_200_000))
        #expect(network != scale(.network))
        #expect(waiting == scale(.cpu))
    }

    @Test func metricKeysShowPressureAndKeepUnitsWithTheirValues() {
        let sample = point(1, down: 999_500, pressure: .warning)
        #expect(MetricSummary(.cpu, sample: sample).text == "100%")
        #expect(MetricSummary(.memory, sample: sample).text == "警告")
        #expect(MetricSummary(.disk, sample: sample).text == "80%")
        let speed = MetricSummary(.network, sample: sample)
        #expect(speed.value == "1.0" && speed.unit == "MB/s")
        #expect(speed.text == Readout.rate(sample.download))
        for metric in Metric.allCases {
            let empty = MetricSummary(metric, sample: nil)
            #expect(empty.text == "—" && empty.unit.isEmpty && empty.pressure == nil)
            #expect(MetricSummary(metric, sample: sample).pressure == (metric == .memory ? .warning : nil))
        }
        #expect(MetricSummary(.memory, sample: point(0.1)).text == "—")
    }

    @Test func networkDialKeepsDistinctLabelsAcrossUnitBoundaries() {
        var history = History(interval: 5)
        history.record(point(0.1, down: 1_500_000, up: 200))
        let network = InstrumentReading(metric: .network, history: history)
        #expect(network.markings == ["0", "400K", "800K", "1.2M", "1.6M", "2M"])
        #expect(network.number == "1.5")
        #expect(network.unit == "MB/s")
        #expect(network.fraction == 0.75)
        for peak in [0.0, 1000, 1001, 50_000, 500_100, 999_999, 1_000_001, 1_800_000_000, 5e12] {
            var window = History(interval: 5)
            window.record(point(nil, down: peak / 3, up: peak))
            let current = InstrumentReading(metric: .network, history: window)
            #expect(Set(current.markings).count == 6)
            #expect(current.fraction == (peak / 3) / window.scale(for: .network))
            #expect(window.scale(for: .network) >= peak)
        }
    }

    @Test @MainActor func optionsAndSymbols() {
        let id = "SStatMenu-test-" + UUID().uuidString
        guard let defaults = UserDefaults(suiteName: id) else { Issue.record("缺少测试偏好域"); return }
        defer { defaults.removePersistentDomain(forName: id) }
        defaults.set(-1, forKey: "seconds")
        let monitor = Monitor(defaults: defaults)
        #expect(monitor.interval == 2)
        #expect(monitor.mode == .cpu)
        #expect(monitor.glyph == .dial)
        #expect(monitor.panelStyle == .dial)
        #expect(monitor.finish == .glass)
        monitor.glyph = .orbit
        monitor.panelStyle = .ruler
        #expect(Monitor(defaults: defaults).glyph == .orbit)
        #expect(Monitor(defaults: defaults).panelStyle == .ruler)
        monitor.changeInterval(3)
        #expect(monitor.interval == 2)
        monitor.changeInterval(5)
        monitor.stop()
        monitor.mode = .memory
        #expect(Monitor(defaults: defaults).mode == .memory)
        #expect(Monitor(defaults: defaults).selected == .memory)
        monitor.mode = .pressure
        #expect(Monitor(defaults: defaults).mode == .pressure)
        #expect(Monitor(defaults: defaults).interval == 5)
        #expect(StatusMode.memory.readout(point(nil)) == "75%")
        #expect(StatusMode.icon.readout(nil).isEmpty)
        let icons = ["slider.horizontal.3", "clock", "checkmark", "arrow.up.right", "arrow.up"]
        for icon in icons + Metric.allCases.map(\.symbol) {
            #expect(NSImage(systemSymbolName: icon, accessibilityDescription: nil) != nil)
        }
    }

    @Test @MainActor func finishIsIndependentOfExistingPreferences() throws {
        let domain = "SStatMenu-test-" + UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: domain))
        defer { defaults.removePersistentDomain(forName: domain) }
        defaults.set("memory", forKey: "statusMode")
        defaults.set(5, forKey: "seconds")
        defaults.set("orbit", forKey: "menuGlyph")
        defaults.set("ruler", forKey: "panelStyle")
        let monitor = Monitor(defaults: defaults)
        #expect(monitor.finish == .glass)
        monitor.finish = .silver
        let restored = Monitor(defaults: defaults)
        #expect(restored.finish == .silver)
        #expect(restored.interval == 5)
        #expect(restored.mode == .memory && restored.selected == .memory)
        #expect(restored.glyph == .orbit && restored.panelStyle == .ruler)
        for finish in PanelFinish.allCases {
            restored.finish = finish
            #expect(PanelSurface(finish, reduceTransparency: true) == .opaque)
            #expect(Monitor(defaults: defaults).finish == finish)
        }
        defaults.set("unknown", forKey: "panelFinish")
        #expect(Monitor(defaults: defaults).finish == .glass)
    }

    @Test @MainActor func glassTransmitsTheBackdropAndAccessibilityCanBlockIt() throws {
        for scheme in [ColorScheme.light, .dark] {
            func opacity(_ finish: PanelFinish, reduced: Bool = false) throws -> CGFloat {
                let surface = PanelSurface(finish, reduceTransparency: reduced)
                let view = PanelBackground(surface: surface).frame(width: 64, height: 64)
                    .environment(\.colorScheme, scheme)
                let renderer = ImageRenderer(content: view)
                let bitmap = try NSBitmapImageRep(cgImage: #require(renderer.cgImage))
                return try #require(bitmap.colorAt(x: bitmap.pixelsWide / 2, y: bitmap.pixelsHigh / 2))
                    .alphaComponent
            }
            let glass = try opacity(.glass)
            #expect(glass > 0.30 && glass < 0.85)
            #expect(try opacity(.silver) > glass)
            #expect(try opacity(.glass, reduced: true) == 1)
            #expect(try opacity(.silver, reduced: true) == 1)
        }
    }
}
