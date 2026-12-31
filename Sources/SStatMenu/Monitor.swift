import Foundation
import Observation

enum PanelStyle: String, CaseIterable, Identifiable {
    case dial, ruler
    var id: Self { self }
    var label: String { self == .dial ? "表盘" : "标尺" }
}

enum PanelFinish: String, CaseIterable, Identifiable {
    case glass, silver
    var id: Self { self }
    var label: String { self == .glass ? "玻璃" : "雾银" }
}

enum Metric: String, CaseIterable, Identifiable {
    case cpu, memory, network, disk
    var id: Self { self }
    var label: String {
        switch self {
        case .cpu: "CPU"
        case .memory: "内存"
        case .network: "网络"
        case .disk: "系统盘"
        }
    }
    var title: String {
        switch self {
        case .cpu: "CPU 使用率"
        case .memory: "内存压力"
        case .network: "网络速率"
        case .disk: "系统盘使用率"
        }
    }
}

extension MemoryPressure {
    var label: String {
        switch self {
        case .normal: "正常"
        case .warning: "警告"
        case .critical: "严重"
        }
    }
}

enum StatusMode: String, CaseIterable, Identifiable {
    case icon, cpu, pressure, memory, network
    var id: Self { self }
    var label: String {
        switch self {
        case .icon: "仅图标"
        case .cpu: "CPU 使用率"
        case .pressure: "内存压力"
        case .memory: "内存使用率"
        case .network: "下载速率"
        }
    }
    var shortLabel: String {
        switch self {
        case .icon: "图标"
        case .cpu: "CPU"
        case .pressure: "内存压力"
        case .memory: "内存占用"
        case .network: "下载"
        }
    }
    var initialMetric: Metric {
        switch self {
        case .cpu, .icon: .cpu
        case .memory, .pressure: .memory
        case .network: .network
        }
    }
    func readout(_ sample: SystemSample?) -> String {
        switch self {
        case .icon: ""
        case .cpu: Readout.percent(sample?.cpu)
        case .pressure: sample?.memoryPressure?.label ?? "—"
        case .memory: Readout.percent(sample?.memoryRatio)
        case .network: Readout.rate(sample?.download)
        }
    }
}

extension SystemSample {
    var memoryRatio: Double? {
        guard let memoryUsed, memoryTotal > 0 else { return nil }
        return min(1, Double(memoryUsed) / Double(memoryTotal))
    }
    var diskRatio: Double? {
        guard let diskTotal, let diskFree, diskTotal > 0 else { return nil }
        return 1 - min(1, Double(diskFree) / Double(diskTotal))
    }
    var diskUsed: UInt64? {
        guard let diskTotal, let diskFree, diskTotal > 0 else { return nil }
        return diskTotal - min(diskFree, diskTotal)
    }
    // Pressure is categorical and has its own timeline.
    func continuousValue(for metric: Metric) -> Double? {
        switch metric {
        case .cpu: cpu
        case .memory: nil
        case .network: download
        case .disk: diskRatio
        }
    }
}

extension Array where Element == Double {
    var mean: Double? { isEmpty ? nil : reduce(0, +) / Double(count) }
}

enum Readout {
    static func number(_ value: Double, decimals: Int = 1) -> String {
        value.formatted(.number.locale(Locale(identifier: "en_US_POSIX"))
            .grouping(.never).precision(.fractionLength(decimals)))
    }

    static func percent(_ value: Double?, decimals: Int = 0) -> String {
        guard let value, value.isFinite else { return "—" }
        return number(min(max(value, 0), 1) * 100, decimals: decimals) + "%"
    }

    static func capacity(_ bytes: UInt64?, ram: Bool = false, precise: Bool = true) -> String {
        guard let bytes else { return "—" }
        if bytes == 0 { return "0 B" }
        let base: Double = ram ? 1024 : 1000
        if Double(bytes) < base { return "\(bytes) B" }
        if Double(bytes) < base * base { return number(Double(bytes) / base, decimals: 0) + " KB" }
        let divisor = base * base * base
        let gb = Double(bytes) / divisor
        if gb >= base { return number(gb / base, decimals: 2) + " TB" }
        if gb > 0 && gb < 1 { return number(gb * base, decimals: 0) + " MB" }
        return number(gb, decimals: precise ? 1 : 0) + " GB"
    }

    static func rate(_ bytes: Double?) -> String {
        guard let parts = rateComponents(bytes) else { return "—" }
        return parts.number + " " + parts.unit
    }

    static func rateComponents(_ bytes: Double?) -> (number: String, unit: String)? {
        guard let bytes, bytes.isFinite, bytes >= 0 else { return nil }
        var scaled = bytes
        var unit = 0
        let labels = ["B/s", "KB/s", "MB/s", "GB/s", "TB/s"]
        // Promote before rounding a three-digit quantity to "1000".
        while scaled >= 999.5, unit < labels.count - 1 {
            scaled /= 1000
            unit += 1
        }
        return (number(scaled, decimals: unit > 0 && scaled < 100 ? 1 : 0), labels[unit])
    }

    static func uptime(_ seconds: TimeInterval) -> String {
        let minutes = Int(max(seconds, 0)) / 60
        if minutes >= 1440 { return "\(minutes / 1440) 天 \(minutes / 60 % 24) 小时" }
        if minutes >= 60 { return "\(minutes / 60) 小时 \(minutes % 60) 分钟" }
        return "\(minutes) 分钟"
    }
}

struct History {
    private(set) var samples: [SystemSample] = []
    let interval: Int
    let capacity: Int
    init(interval: Int) {
        self.interval = max(interval, 1)
        capacity = 60 / self.interval + 1
    }
    mutating func record(_ sample: SystemSample) {
        samples.append(sample)
        if samples.count > capacity { samples.removeFirst(samples.count - capacity) }
    }
    // Start with ten seconds of space, then expand as samples arrive, up to a minute.
    var visibleColumns: Int { min(capacity, max(samples.count, 10 / interval + 1)) }
    var visibleSeconds: Int { (visibleColumns - 1) * interval }

    /// Columns are anchored at the newest sample. Do not invent a value during warmup.
    func sample(atColumn column: Int) -> SystemSample? {
        let index = column - (visibleColumns - samples.count)
        return samples.indices.contains(index) ? samples[index] : nil
    }
    func scale(for metric: Metric) -> Double {
        guard metric == .network else { return 1 }
        var peak = 0.0
        for sample in samples {
            if let down = sample.download, down.isFinite { peak = max(peak, down) }
            if let up = sample.upload, up.isFinite { peak = max(peak, up) }
        }
        // The dial, timeline and tick labels share a 1 / 2 / 5 scale.
        let target = max(1_000, peak)
        let decade = pow(10, floor(log10(target)))
        if target <= decade { return decade }
        if target <= 2 * decade { return 2 * decade }
        if target <= 5 * decade { return 5 * decade }
        return 10 * decade
    }
}

/// A pressure level never enters the continuous scale. RAM uses used / total.
struct InstrumentReading: Equatable {
    /// Only adjacent samples from the same instrument and scale can interpolate.
    /// CPU, memory and disk share markings but have independent needles.
    struct Scale: Hashable {
        let metric: Metric
        let ceiling: Double?
    }

    let scale: Scale
    let fraction: Double?
    let number: String
    let unit: String
    let markings: [String]

    init(metric: Metric, history: History) {
        let sample = history.samples.last
        let rate = metric == .network
        let ceiling = history.scale(for: metric)
        let value = metric == .memory ? sample?.memoryRatio : sample?.continuousValue(for: metric)
        if let value, value.isFinite, value >= 0, ceiling.isFinite, ceiling > 0 {
            fraction = min(1, value / ceiling)
            if rate, let parts = Readout.rateComponents(value) {
                number = parts.number
                unit = parts.unit
            } else {
                number = Readout.number(min(1, value) * 100)
                unit = "%"
            }
        } else {
            fraction = nil
            number = "—"
            unit = ""
        }
        scale = Scale(metric: metric, ceiling: fraction == nil ? nil : ceiling)
        if rate {
            // The K/M/G suffix belongs to the tick itself, independently of
            // the unit that is most readable for the instantaneous value.
            markings = (0...5).map { division in
                let bytes = ceiling * Double(division) / 5
                let units = ["", "K", "M", "G", "T"]
                var index = 0
                var scaled = bytes
                while scaled >= 1000, index < units.count - 1 { scaled /= 1000; index += 1 }
                return Readout.number(scaled, decimals: scaled == scaled.rounded() ? 0 : 1) + units[index]
            }
        } else {
            markings = (0...10).map { String($0 * 10) }
        }
    }
}

private actor Reader {
    private var sampler = SystemSampler()
    func next() -> SystemSample { sampler.sample() }
    func reset() { sampler = SystemSampler() }
}

@Observable @MainActor
final class Monitor {
    private(set) var history: History
    var latest: SystemSample? { history.samples.last }
    var selected: Metric = .cpu
    var showSettings = false
    var mode: StatusMode {
        didSet {
            defaults.set(mode.rawValue, forKey: "statusMode")
            onChange?()
        }
    }
    var glyph: MenuGlyph {
        didSet {
            defaults.set(glyph.rawValue, forKey: "menuGlyph")
            onChange?()
        }
    }
    var panelStyle: PanelStyle {
        didSet { defaults.set(panelStyle.rawValue, forKey: "panelStyle") }
    }
    var finish: PanelFinish {
        didSet { defaults.set(finish.rawValue, forKey: "panelFinish") }
    }
    private(set) var interval: Int
    @ObservationIgnored var onChange: (() -> Void)?
    @ObservationIgnored private var task: Task<Void, Never>?
    private let reader = Reader()
    private let defaults: UserDefaults
    static let intervals = [1, 2, 5]

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let initialMode = StatusMode(rawValue: defaults.string(forKey: "statusMode") ?? "") ?? .cpu
        mode = initialMode
        glyph = MenuGlyph(rawValue: defaults.string(forKey: "menuGlyph") ?? "") ?? .dial
        panelStyle = PanelStyle(rawValue: defaults.string(forKey: "panelStyle") ?? "") ?? .dial
        finish = PanelFinish(rawValue: defaults.string(forKey: "panelFinish") ?? "") ?? .glass
        selected = initialMode.initialMetric
        let saved = defaults.integer(forKey: "seconds")
        let initial = Self.intervals.contains(saved) ? saved : 2
        interval = initial
        history = History(interval: initial)
    }

    func changeInterval(_ seconds: Int) {
        guard Self.intervals.contains(seconds), interval != seconds else { return }
        interval = seconds
        defaults.set(seconds, forKey: "seconds")
        start()
    }

    func stop() {
        task?.cancel()
        task = nil
    }

    func start() {
        stop()
        history = History(interval: interval)
        let seconds = interval
        let reader = self.reader
        task = Task { [weak self] in
            await reader.reset()
            while !Task.isCancelled {
                let sample = await reader.next()
                guard !Task.isCancelled, self != nil else { return }
                self?.history.record(sample)
                self?.onChange?()
                do {
                    try await Task.sleep(for: .seconds(seconds), tolerance: .milliseconds(80))
                } catch { return }
            }
        }
    }
}
