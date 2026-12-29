import Darwin
import Dispatch
import Foundation

enum MemoryPressure: Sendable, CaseIterable {
    case normal, warning, critical

    // The sysctl exports dispatch flags, not the kernel's internal ordinal.
    init?(kernelValue: UInt32) {
        switch UInt(kernelValue) {
        case DispatchSource.MemoryPressureEvent.normal.rawValue: self = .normal
        case DispatchSource.MemoryPressureEvent.warning.rawValue: self = .warning
        case DispatchSource.MemoryPressureEvent.critical.rawValue: self = .critical
        default: return nil
        }
    }

    static func read() -> Self? {
        var flag: UInt32 = 0
        var size = MemoryLayout<UInt32>.size
        guard sysctlbyname("kern.memorystatus_vm_pressure_level", &flag, &size, nil, 0) == 0,
              size == MemoryLayout<UInt32>.size else { return nil }
        return Self(kernelValue: flag)
    }
}

struct SystemSample: Sendable {
    let cpu: Double?             // Fraction of aggregate non-idle ticks (0...1).
    let memoryUsed: UInt64?      // Physical bytes, estimated from VM page counts.
    let memoryTotal: UInt64
    let memoryPressure: MemoryPressure?
    let compressed: UInt64?      // Physical bytes occupied by the compressor.
    let swapUsed: UInt64?        // Bytes on disk, independent of physical RAM usage.
    let diskFree: UInt64?
    let diskTotal: UInt64?
    let download: Double?        // Bytes per second, nil until two samples overlap.
    let upload: Double?
}

/// One sampler per serial sampling loop. No subprocesses or network requests.
struct SystemSampler: Sendable {
    private var lastCPU: CPUTicks?
    private var lastNetwork: NetworkCounters?
    private let memoryTotal = ProcessInfo.processInfo.physicalMemory
    private let pageSize = UInt64(getpagesize())

    init() {}

    mutating func sample() -> SystemSample {
        let host = mach_host_self()
        defer { mach_port_deallocate(mach_task_self_, host) }
        let ticks = CPUTicks.read(host)
        let network = NetworkCounters.read()
        let rates = network?.rates(since: lastNetwork)
        defer {
            lastCPU = ticks
            lastNetwork = network
        }

        let vm = memoryStatistics(host)
        var disk = statfs()
        let hasDisk = statfs("/", &disk) == 0 && disk.f_bsize > 0 && disk.f_blocks > 0
        let block = UInt64(disk.f_bsize)
        return SystemSample(
            cpu: ticks?.usage(since: lastCPU),
            memoryUsed: vm.map { Self.usedBytes($0, pageSize: pageSize, total: memoryTotal) },
            memoryTotal: memoryTotal,
            memoryPressure: MemoryPressure.read(),
            compressed: vm.map { UInt64($0.compressor_page_count) * pageSize },
            swapUsed: Self.swapUsage(),
            diskFree: hasDisk ? min(disk.f_bavail, disk.f_blocks) * block : nil,
            diskTotal: hasDisk ? disk.f_blocks * block : nil,
            download: rates?.down,
            upload: rates?.up
        )
    }

    private static func swapUsage() -> UInt64? {
        var swap = xsw_usage()
        var size = MemoryLayout<xsw_usage>.size
        guard sysctlbyname("vm.swapusage", &swap, &size, nil, 0) == 0,
              size == MemoryLayout<xsw_usage>.size else { return nil }
        return swap.xsu_used
    }

    private func memoryStatistics(_ host: host_t) -> vm_statistics64_data_t? {
        var vm = vm_statistics64_data_t()
        var count = mach_msg_type_number_t(MemoryLayout.size(ofValue: vm) / MemoryLayout<integer_t>.stride)
        let result = withUnsafeMutablePointer(to: &vm) { ptr in
            ptr.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(host, HOST_VM_INFO64, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return nil }
        return vm
    }

    static func usedBytes(_ vm: vm_statistics64_data_t, pageSize: UInt64, total: UInt64) -> UInt64 {
        // Exclude file-backed cache and reclaimable anonymous pages. Count the
        // compressor's physical footprint, not the uncompressed logical size.
        let anonymous = vm.internal_page_count - min(vm.internal_page_count, vm.purgeable_count)
        let pages = UInt64(anonymous) + UInt64(vm.wire_count) + UInt64(vm.compressor_page_count)
        return min(total, pages * pageSize)
    }
}

struct CPUTicks: Sendable {
    let user, system, idle, nice: UInt32

    static func read(_ host: host_t) -> Self? {
        var info = host_cpu_load_info_data_t()
        var count = mach_msg_type_number_t(CPU_STATE_MAX)
        let result = withUnsafeMutablePointer(to: &info) { ptr in
            ptr.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics(host, HOST_CPU_LOAD_INFO, $0, &count)
            }
        }
        guard result == KERN_SUCCESS, count == CPU_STATE_MAX else { return nil }
        let (user, system, idle, nice) = info.cpu_ticks
        return Self(user: user, system: system, idle: idle, nice: nice)
    }

    func usage(since previous: Self?) -> Double? {
        guard let previous else { return nil }
        // Each kernel counter wraps independently at UInt32.max.
        let busy = UInt64(user &- previous.user) + UInt64(system &- previous.system)
            + UInt64(nice &- previous.nice)
        let total = busy + UInt64(idle &- previous.idle)
        return total == 0 ? nil : Double(busy) / Double(total)
    }
}

struct NetworkCounters: Sendable {
    struct Link: Sendable {
        let received: UInt64
        let sent: UInt64
    }

    let time: TimeInterval
    let links: [UInt16: Link]

    func rates(since previous: Self?) -> (down: Double, up: Double)? {
        guard let previous, time > previous.time else { return nil }
        var received = 0.0, sent = 0.0
        var overlap = false
        for (index, link) in links {
            // Joining, leaving or resetting an interface must not cause a spike.
            guard let old = previous.links[index],
                  link.received >= old.received, link.sent >= old.sent else { continue }
            overlap = true
            received += Double(link.received - old.received)
            sent += Double(link.sent - old.sent)
        }
        let seconds = time - previous.time
        return overlap ? (received / seconds, sent / seconds) : nil
    }

    static func read() -> Self? {
        // NET_RT_IFLIST2 exposes 64-bit totals. getifaddrs' 32-bit byte counters
        // can wrap more than once between samples on fast network adapters.
        var mib: [Int32] = [CTL_NET, PF_ROUTE, 0, AF_UNSPEC, NET_RT_IFLIST2, 0]
        let count = u_int(mib.count)
        var size = 0
        guard sysctl(&mib, count, nil, &size, nil, 0) == 0, size > 0 else { return nil }
        var data = [UInt8](repeating: 0, count: size)
        guard sysctl(&mib, count, &data, &size, nil, 0) == 0, size <= data.count else { return nil }
        let time = ProcessInfo.processInfo.systemUptime
        return data.withUnsafeBytes { bytes in
            var links: [UInt16: Link] = [:]
            var offset = 0
            while offset + 4 <= size {
                // Routing messages share a two-byte length, version and type.
                let length = Int(bytes.loadUnaligned(fromByteOffset: offset, as: UInt16.self))
                guard length >= 4, offset + length <= size else { return nil }
                defer { offset += length }
                let headerSize = MemoryLayout<if_msghdr2>.size
                guard bytes[offset + 3] == RTM_IFINFO2,
                      length >= headerSize + MemoryLayout<sockaddr_dl>.size else { continue }
                let header = bytes.loadUnaligned(fromByteOffset: offset, as: if_msghdr2.self)
                let flags = IFF_UP | IFF_RUNNING
                guard header.ifm_flags & flags == flags, header.ifm_data.ifi_type == IFT_ETHER else { continue }
                // Restrict to en* (Wi-Fi, Ethernet, USB). Exclude tunnel traffic,
                // bridge devices and peer-to-peer links to avoid double counting.
                let address = bytes.loadUnaligned(fromByteOffset: offset + headerSize, as: sockaddr_dl.self)
                guard address.sdl_family == AF_LINK, address.sdl_nlen >= 3,
                      withUnsafeBytes(of: address.sdl_data, { $0.starts(with: "en".utf8) }) else { continue }
                links[header.ifm_index] = Link(received: header.ifm_data.ifi_ibytes,
                                               sent: header.ifm_data.ifi_obytes)
            }
            return Self(time: time, links: links)
        }
    }
}
