import Foundation
import Observation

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
    var symbol: String {
        switch self {
        case .cpu: "cpu"
        case .memory: "memorychip"
        case .network: "network"
        case .disk: "internaldrive"
        }
    }
    var title: String {
        switch self {
        case .cpu: "CPU 使用率"
        case .memory: "已用内存"
        case .network: "网络速率"
        case .disk: "系统盘使用率"
        }
    }
}

enum StatusMode: String, CaseIterable, Identifiable {
    case icon, cpu, memory, network
    var id: Self { self }
    var label: String {
        switch self {
        case .icon: "仅图标"
        case .cpu: "CPU 使用率"
        case .memory: "内存使用率"
        case .network: "下载速率"
        }
    }
    var shortLabel: String {
        switch self {
        case .icon: "图标"
        case .cpu: "CPU"
        case .memory: "内存"
        case .network: "下载"
        }
    }
    var symbol: String {
        switch self {
        case .cpu, .icon: "waveform.path.ecg"
        case .memory: "memorychip"
        case .network: "arrow.down"
        }
    }
    func readout(_ sample: SystemSample?) -> String {
        switch self {
        case .icon: ""
        case .cpu: Readout.percent(sample?.cpu)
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
    func value(for metric: Metric) -> Double? {
        switch metric {
        case .cpu: cpu
        case .memory: memoryRatio
        case .network: download
        case .disk: diskRatio
        }
    }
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
        let base: Double = ram ? 1024 : 1000
        let divisor = base * base * base
        let gb = Double(bytes) / divisor
        if gb >= base { return number(gb / base, decimals: 2) + " TB" }
        if gb > 0 && gb < 1 { return number(gb * base, decimals: 0) + " MB" }
        return number(gb, decimals: precise ? 1 : 0) + " GB"
    }

    static func rate(_ bytes: Double?) -> String {
        guard let bytes, bytes.isFinite, bytes >= 0 else { return "—" }
        var scaled = bytes
        var unit = 0
        let labels = ["B/s", "KB/s", "MB/s", "GB/s", "TB/s"]
        while scaled >= 1000, unit < labels.count - 1 {
            scaled /= 1000
            unit += 1
        }
        return number(scaled, decimals: unit > 0 && scaled < 100 ? 1 : 0) + " " + labels[unit]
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
    private(set) var capacity: Int
    init(interval: Int) {
        capacity = 60 / max(interval, 1) + 1
    }
    mutating func record(_ sample: SystemSample) {
        samples.append(sample)
        if samples.count > capacity { samples.removeFirst(samples.count - capacity) }
    }
    func scale(for metric: Metric) -> Double {
        guard metric == .network else { return 1 }
        let peak = samples.map { max($0.download ?? 0, $0.upload ?? 0) }.max() ?? 0
        return max(1_000, peak * 1.12)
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
    private(set) var interval: Int
    @ObservationIgnored var onChange: (() -> Void)?
    @ObservationIgnored private var task: Task<Void, Never>?
    private let reader = Reader()
    private let defaults: UserDefaults
    static let intervals = [1, 2, 5]

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        mode = StatusMode(rawValue: defaults.string(forKey: "statusMode") ?? "") ?? .cpu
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
