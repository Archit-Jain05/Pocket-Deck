import Darwin
import Foundation

/// CPU, memory and network, sampled once a second while a phone wants stats.
/// GPU, temperatures and FPS aren't read yet: they go out as null (a dash on the phone).
final class StatsSampler {
    private var lastTicks: (busy: UInt64, total: UInt64)?
    private var lastBytes: (down: UInt64, up: UInt64, at: Date)?

    /// The `stats` message; the GPU and temperatures come from the sensors,
    /// the frame rate from the frame counter, and `fpsNote` says why there's
    /// no frame rate while a game is on.
    func sample(gpu: Double?, cpuTemp: Double?, gpuTemp: Double?, fps: Double?, fpsNote: String?) -> [String: Any] {
        let (used, total) = memory()
        let (down, up) = network()
        func or(_ v: Double?) -> Any { v.map { ($0 * 10).rounded() / 10 } ?? NSNull() }
        var m: [String: Any] = [
            "t": "stats", "cpu": cpu(), "gpu": or(gpu), "cpuTemp": or(cpuTemp), "gpuTemp": or(gpuTemp),
            "ramUsed": used, "ramTotal": total, "down": down, "up": up, "fps": or(fps),
        ]
        if let fpsNote { m["fpsNote"] = fpsNote }
        return m
    }

    /// Busy share of all cores since the last sample, 0–100.
    private func cpu() -> Double {
        var info = host_cpu_load_info()
        var count = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info>.size / MemoryLayout<integer_t>.size)
        let ok = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics(mach_host_self(), HOST_CPU_LOAD_INFO, $0, &count)
            }
        }
        guard ok == KERN_SUCCESS else { return 0 }
        let t = info.cpu_ticks
        let user = UInt64(t.0), system = UInt64(t.1), idle = UInt64(t.2), nice = UInt64(t.3)
        let busy = user + system + nice, total = busy + idle
        defer { lastTicks = (busy, total) }
        guard let last = lastTicks, total > last.total else { return 0 }
        return Double(busy - last.busy) / Double(total - last.total) * 100
    }

    /// "Memory used" as Activity Monitor counts it: app memory, wired and compressed.
    private func memory() -> (Int, Int) {
        var stats = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.size / MemoryLayout<integer_t>.size)
        let ok = withUnsafeMutablePointer(to: &stats) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &count)
            }
        }
        let total = Int(ProcessInfo.processInfo.physicalMemory)
        guard ok == KERN_SUCCESS else { return (0, total) }
        let page = Int(vm_kernel_page_size)
        let app = Int(stats.internal_page_count) - Int(stats.purgeable_count)
        let used = (app + Int(stats.wire_count) + Int(stats.compressor_page_count)) * page
        return (max(0, used), total)
    }

    /// Bytes per second down and up, over every interface but loopback.
    private func network() -> (Double, Double) {
        var down: UInt64 = 0, up: UInt64 = 0
        var addrs: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&addrs) == 0, let first = addrs else { return (0, 0) }
        defer { freeifaddrs(addrs) }
        for p in sequence(first: first, next: { $0.pointee.ifa_next }) {
            let a = p.pointee
            guard a.ifa_addr?.pointee.sa_family == UInt8(AF_LINK), let data = a.ifa_data else { continue }
            let name = String(cString: a.ifa_name)
            guard !name.hasPrefix("lo") else { continue }
            let d = data.assumingMemoryBound(to: if_data.self).pointee
            down += UInt64(d.ifi_ibytes)
            up += UInt64(d.ifi_obytes)
        }
        let now = Date()
        defer { lastBytes = (down, up, now) }
        guard let last = lastBytes else { return (0, 0) }
        let secs = max(now.timeIntervalSince(last.at), 0.001)
        // The kernel's counters are 32-bit: a wrap shows as a drop, read as zero.
        let dd = down >= last.down ? Double(down - last.down) : 0
        let du = up >= last.up ? Double(up - last.up) : 0
        return (dd / secs, du / secs)
    }
}
