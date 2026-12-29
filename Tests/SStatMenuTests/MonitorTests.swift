import Foundation
import AppKit
import Testing
@testable import SStatMenu

@Suite("面板与菜单栏")
struct MonitorTests {
    private func point(_ cpu: Double?, down: Double? = nil, up: Double? = nil) -> SystemSample {
        SystemSample(cpu: cpu, memoryUsed: 18 << 30, memoryTotal: 24 << 30,
                     diskFree: 100_000_000_000, diskTotal: 500_000_000_000,
                     download: down, upload: up)
    }

    @Test func percentagesAndCapacity() {
        #expect(Readout.percent(nil) == "—")
        #expect(Readout.percent(.nan) == "—")
        #expect(Readout.percent(0.437, decimals: 1) == "43.7%")
        #expect(Readout.capacity(24 << 30, ram: true, precise: false) == "24 GB")
        #expect(Readout.capacity(500_000_000_000) == "500.0 GB")
        #expect(point(nil).memoryRatio == 0.75)
        #expect(point(nil).diskRatio == 0.8)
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
        #expect(Monitor(defaults: defaults).interval == 5)
        #expect(StatusMode.memory.readout(point(nil)) == "75%")
        #expect(StatusMode.icon.readout(nil).isEmpty)
        for icon in Metric.allCases.map(\.symbol) + StatusMode.allCases.map(\.symbol) + ["slider.horizontal.3", "clock", "checkmark"] {
            #expect(NSImage(systemSymbolName: icon, accessibilityDescription: nil) != nil)
        }
    }
}
