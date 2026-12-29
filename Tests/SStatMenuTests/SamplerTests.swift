import Darwin
import Testing
@testable import SStatMenu

@Suite("系统采样")
struct SamplerTests {
    @Test func kernelPressureIsADispatchFlag() {
        #expect(MemoryPressure(kernelValue: 1) == .normal)
        #expect(MemoryPressure(kernelValue: 2) == .warning)
        #expect(MemoryPressure(kernelValue: 4) == .critical)
        for unsupported: UInt32 in [0, 3, 5, 8, .max] {
            #expect(MemoryPressure(kernelValue: unsupported) == nil)
        }
    }

    @Test func cpuRequiresTwoDistinctSamples() {
        let a = CPUTicks(user: 9, system: 11, idle: 50, nice: 1)
        #expect(a.usage(since: nil) == nil)
        #expect(a.usage(since: a) == nil)
        let b = CPUTicks(user: 10, system: 12, idle: 56, nice: 3)
        #expect(b.usage(since: a) == 0.4)
    }

    @Test func cpuCountersWrapIndependently() {
        let old = CPUTicks(user: .max - 1, system: 0, idle: 10, nice: 0)
        let next = CPUTicks(user: 1, system: 1, idle: 14, nice: 0)
        #expect(next.usage(since: old) == 0.5)
    }

    @Test func vmExcludesReclaimableAndCountsPhysicalCompression() {
        var vm = vm_statistics64_data_t()
        vm.internal_page_count = 100
        vm.purgeable_count = 20
        vm.external_page_count = 70
        vm.wire_count = 12
        vm.compressor_page_count = 8
        vm.total_uncompressed_pages_in_compressor = 50
        #expect(SystemSampler.usedBytes(vm, pageSize: 16_384, total: 4_000_000) == 1_638_400)
        vm.purgeable_count = 110
        #expect(SystemSampler.usedBytes(vm, pageSize: 4_096, total: 2_000_000) == 81_920)
        #expect(SystemSampler.usedBytes(vm, pageSize: 4_096, total: 60_000) == 60_000)
    }

    @Test func networkUsesElapsedTimeAnd64BitCounters() {
        let old = NetworkCounters(time: 10, links: [
            1: .init(received: 8_000_000_000, sent: 400),
            2: .init(received: 10, sent: 100)
        ])
        let next = NetworkCounters(time: 12.5, links: [
            1: .init(received: 13_000_000_000, sent: 450),
            2: .init(received: 60, sent: 150)
        ])
        #expect(old.rates(since: nil) == nil)
        #expect(old.rates(since: old) == nil)
        #expect(next.rates(since: old)?.down == 2_000_000_020)
        #expect(next.rates(since: old)?.up == 40)
    }

    @Test func networkIgnoresResetAndNewLinks() {
        let old = NetworkCounters(time: 1, links: [1: .init(received: 1_234, sent: 5_678)])
        let reset = NetworkCounters(time: 2, links: [
            1: .init(received: 0, sent: 15),
            3: .init(received: 30_000_000, sent: 20_000_000)
        ])
        #expect(reset.rates(since: old) == nil)
        let idle = NetworkCounters(time: 3, links: [1: .init(received: 0, sent: 15)])
        #expect(idle.rates(since: reset)?.down == 0)
        #expect(idle.rates(since: reset)?.up == 0)
    }
}
