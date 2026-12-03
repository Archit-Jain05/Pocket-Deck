import DeskCore
import Foundation
import IOKit
import IOKit.ps
import Metal
import SystemConfiguration

// What the Mac's own sensors say, read without admin rights: the SMC (fans,
// CPU and GPU temperatures), the HID sensor hub (the SSD), IOReport (the
// GPU's power), the GPU's own statistics, the battery, disks and networks.
// Main queue only.

/// The System Management Controller's keys, read through AppleSMC's user
/// client, as smcFanControl and the Stats app do.
final class SMC {
    private struct KeyData {
        var key: UInt32 = 0
        var vers: (UInt8, UInt8, UInt8, UInt8, UInt16) = (0, 0, 0, 0, 0)
        var limit: (UInt16, UInt16, UInt32, UInt32, UInt32) = (0, 0, 0, 0, 0)
        // Padded by hand: Swift would put `result` in the C struct's padding.
        var info: (size: UInt32, type: UInt32, attr: UInt8, pad: (UInt8, UInt8, UInt8)) = (0, 0, 0, (0, 0, 0))
        var result: UInt8 = 0
        var status: UInt8 = 0
        var command: UInt8 = 0
        var index: UInt32 = 0
        var bytes: (UInt64, UInt64, UInt64, UInt64) = (0, 0, 0, 0)
    }

    private var conn: io_connect_t = 0
    private var info: [UInt32: (size: UInt32, type: UInt32)] = [:]
    private lazy var allKeys: [String] = listKeys()

    init?() {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSMC"))
        guard service != 0 else { return nil }
        defer { IOObjectRelease(service) }
        guard MemoryLayout<KeyData>.size == 80, IOServiceOpen(service, mach_task_self_, 0, &conn) == kIOReturnSuccess else { return nil }
    }

    deinit { IOServiceClose(conn) }

    private static func code(_ s: String) -> UInt32 { s.utf8.reduce(0) { $0 << 8 | UInt32($1) } }
    private static func name(_ v: UInt32) -> String { String(bytes: [24, 16, 8, 0].map { UInt8(v >> $0 & 0xFF) }, encoding: .ascii) ?? "" }

    private func call(_ input: inout KeyData) -> KeyData? {
        var output = KeyData(), size = MemoryLayout<KeyData>.stride
        let r = IOConnectCallStructMethod(conn, 2, &input, MemoryLayout<KeyData>.stride, &output, &size)
        return r == kIOReturnSuccess && output.result == 0 ? output : nil
    }

    /// A key's value as a number: the float, integer and fixed-point kinds the SMC uses.
    func read(_ key: String) -> Double? {
        let k = Self.code(key)
        if info[k] == nil {
            var ask = KeyData()
            ask.key = k
            ask.command = 9
            guard let got = call(&ask) else { return nil }
            info[k] = (got.info.size, got.info.type)
        }
        guard let (size, type) = info[k], size > 0, size <= 32 else { return nil }
        var ask = KeyData()
        ask.key = k
        ask.info.size = size
        ask.command = 5
        guard let got = call(&ask) else { return nil }
        let b = withUnsafeBytes(of: got.bytes) { Array($0.prefix(Int(size))) }
        switch Self.name(type) {
        case "flt ": return b.count == 4 ? Double(b.withUnsafeBytes { $0.loadUnaligned(as: Float.self) }) : nil
        case "ui8 ": return Double(b[0])
        case "ui16": return b.count == 2 ? Double(UInt16(b[0]) << 8 | UInt16(b[1])) : nil
        case "ui32": return b.count == 4 ? Double(b.reduce(UInt32(0)) { $0 << 8 | UInt32($1) }) : nil
        case "fpe2": return b.count == 2 ? Double(UInt16(b[0]) << 8 | UInt16(b[1])) / 4 : nil
        case "sp78": return b.count == 2 ? Double(Int16(bitPattern: UInt16(b[0]) << 8 | UInt16(b[1]))) / 256 : nil
        default: return nil
        }
    }

    /// Every key's name; read once, as there are thousands.
    private func listKeys() -> [String] {
        guard let n = read("#KEY"), n > 0, n < 20_000 else { return [] }
        return (0..<Int(n)).compactMap { i in
            var ask = KeyData()
            ask.command = 8
            ask.index = UInt32(i)
            return call(&ask).map { Self.name($0.key) }
        }
    }

    /// Keys starting with any of the prefixes.
    func keys(_ prefixes: [String]) -> [String] { allKeys.filter { k in prefixes.contains { k.hasPrefix($0) } } }

    /// The hottest believable reading among the keys.
    func hottest(_ keys: [String]) -> Double? { keys.compactMap { read($0) }.filter { $0 > 5 && $0 < 125 }.max() }

    /// Each fan's speed now.
    func fans() -> [Int] {
        let n = Int(read("FNum") ?? 0)
        return (0..<min(n, 8)).compactMap { i in read("F\(i)Ac").map { Int($0.rounded()) } }
    }
}

/// Temperatures from the HID sensor hub, by the sensor's product name.
enum HIDTemperatures {
    private typealias Create = @convention(c) (CFAllocator?) -> Unmanaged<AnyObject>?
    private typealias Match = @convention(c) (AnyObject, CFDictionary) -> Void
    private typealias Services = @convention(c) (AnyObject) -> Unmanaged<CFArray>?
    private typealias Event = @convention(c) (AnyObject, Int64, Int32, Int64) -> Unmanaged<AnyObject>?
    private typealias Value = @convention(c) (AnyObject, Int32) -> Double
    private typealias Property = @convention(c) (AnyObject, CFString) -> Unmanaged<AnyObject>?

    private static let lib = dlopen("/System/Library/Frameworks/IOKit.framework/IOKit", RTLD_NOW)
    private static func fn<T>(_ name: String, _: T.Type) -> T? { dlsym(lib, name).map { unsafeBitCast($0, to: T.self) } }

    private static let client: (services: Services, event: Event, value: Value, property: Property, client: AnyObject)? = {
        guard let create = fn("IOHIDEventSystemClientCreate", Create.self), let match = fn("IOHIDEventSystemClientSetMatching", Match.self),
              let services = fn("IOHIDEventSystemClientCopyServices", Services.self), let event = fn("IOHIDServiceClientCopyEvent", Event.self),
              let value = fn("IOHIDEventGetFloatValue", Value.self), let property = fn("IOHIDServiceClientCopyProperty", Property.self),
              let c = create(kCFAllocatorDefault)?.takeRetainedValue() else { return nil }
        match(c, ["PrimaryUsagePage": 0xFF00, "PrimaryUsage": 5] as CFDictionary) // temperature sensors
        return (services, event, value, property, c)
    }()

    /// Sensor name → °C.
    static func read() -> [String: Double] {
        guard let c = client, let list = c.services(c.client)?.takeRetainedValue() as? [AnyObject] else { return [:] }
        var out: [String: Double] = [:]
        for s in list {
            guard let name = c.property(s, "Product" as CFString)?.takeRetainedValue() as? String,
                  let e = c.event(s, 15, 0, 0)?.takeRetainedValue() else { continue } // 15: temperature
            out[name] = c.value(e, 15 << 16)
        }
        return out
    }
}

/// The GPU's power, from IOReport's energy counters (as macmon reads it, no root needed).
final class GPUPower {
    private typealias Channels = @convention(c) (CFString?, CFString?, UInt64, UInt64, UInt64) -> Unmanaged<CFMutableDictionary>?
    private typealias Subscribe = @convention(c) (UnsafeMutableRawPointer?, CFMutableDictionary, UnsafeMutablePointer<Unmanaged<CFMutableDictionary>?>?, UInt64, CFTypeRef?) -> OpaquePointer?
    private typealias Samples = @convention(c) (OpaquePointer, CFMutableDictionary, CFTypeRef?) -> Unmanaged<CFDictionary>?
    private typealias Delta = @convention(c) (CFDictionary, CFDictionary, CFTypeRef?) -> Unmanaged<CFDictionary>?
    private typealias Text = @convention(c) (CFDictionary) -> Unmanaged<CFString>?
    private typealias Integer = @convention(c) (CFDictionary, Int32) -> Int64

    private let samples: Samples, delta: Delta, name: Text, unit: Text, value: Integer
    private let subscription: OpaquePointer, channels: CFMutableDictionary
    private var last: (sample: CFDictionary, at: Date)?

    init?() {
        guard let lib = dlopen("/usr/lib/libIOReport.dylib", RTLD_NOW) else { return nil }
        func fn<T>(_ n: String, _: T.Type) -> T? { dlsym(lib, n).map { unsafeBitCast($0, to: T.self) } }
        guard let copy = fn("IOReportCopyChannelsInGroup", Channels.self), let subscribe = fn("IOReportCreateSubscription", Subscribe.self),
              let samples = fn("IOReportCreateSamples", Samples.self), let delta = fn("IOReportCreateSamplesDelta", Delta.self),
              let name = fn("IOReportChannelGetChannelName", Text.self), let unit = fn("IOReportChannelGetUnitLabel", Text.self),
              let value = fn("IOReportSimpleGetIntegerValue", Integer.self),
              let wanted = copy("Energy Model" as CFString, nil, 0, 0, 0)?.takeRetainedValue() else { return nil }
        var subbed: Unmanaged<CFMutableDictionary>?
        guard let s = subscribe(nil, wanted, &subbed, 0, nil), let channels = subbed?.takeRetainedValue() else { return nil }
        (self.samples, self.delta, self.name, self.unit, self.value) = (samples, delta, name, unit, value)
        (subscription, self.channels) = (s, channels)
    }

    /// Watts since the last call; nil the first time.
    func watts() -> Double? {
        guard let now = samples(subscription, channels, nil)?.takeRetainedValue() else { return nil }
        let at = Date()
        defer { last = (now, at) }
        guard let last, let d = delta(last.sample, now, nil)?.takeRetainedValue() as NSDictionary?,
              let items = d["IOReportChannels"] as? [NSDictionary] else { return nil }
        let seconds = max(at.timeIntervalSince(last.at), 0.05)
        var fallback: Double?
        for item in items {
            let n = name(item as CFDictionary)?.takeUnretainedValue() as String? ?? ""
            guard n == "GPU Energy" || n == "GPU" else { continue }
            let u = unit(item as CFDictionary)?.takeUnretainedValue() as String? ?? "mJ"
            let joules = Double(value(item as CFDictionary, 0)) * (u.hasPrefix("n") ? 1e-9 : u.hasPrefix("u") || u.hasPrefix("µ") ? 1e-6 : 1e-3)
            if n == "GPU Energy" { return joules / seconds }
            fallback = joules / seconds
        }
        return fallback
    }
}

/// The GPU's load and memory, from its own statistics in the I/O registry.
enum GPUStats {
    static func read() -> (load: Double?, memUsed: Int?) {
        var it: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOAccelerator"), &it) == kIOReturnSuccess else { return (nil, nil) }
        defer { IOObjectRelease(it) }
        var load: Double?, mem: Int?
        while case let s = IOIteratorNext(it), s != 0 {
            defer { IOObjectRelease(s) }
            guard let stats = IORegistryEntryCreateCFProperty(s, "PerformanceStatistics" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? [String: Any] else { continue }
            if let u = stats["Device Utilization %"] as? NSNumber { load = max(load ?? 0, u.doubleValue) }
            if let m = (stats["In use system memory"] ?? stats["vramUsedBytes"]) as? NSNumber { mem = (mem ?? 0) + m.intValue }
        }
        return (load, mem)
    }

    /// How much memory the GPU may use: on Apple silicon it shares the Mac's.
    static let memTotal: Int? = MTLCreateSystemDefaultDevice().map { Int($0.recommendedMaxWorkingSetSize) }
}

/// The laptop's battery: charge, whether it's charging, the power in or out, and the time left.
enum BatteryNow {
    static func read() -> Msg? {
        guard let blob = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(blob)?.takeRetainedValue() as? [CFTypeRef],
              let d = list.lazy.compactMap({ IOPSGetPowerSourceDescription(blob, $0)?.takeUnretainedValue() as? [String: Any] })
                  .first(where: { $0[kIOPSTypeKey] as? String == kIOPSInternalBatteryType }),
              let now = d[kIOPSCurrentCapacityKey] as? Int, let max = d[kIOPSMaxCapacityKey] as? Int, max > 0 else { return nil }
        let charging = d[kIOPSIsChargingKey] as? Bool ?? false
        let plugged = d[kIOPSPowerSourceStateKey] as? String == kIOPSACPowerValue
        var out: Msg = ["percent": Double(now) * 100 / Double(max), "charging": charging, "plugged": plugged]
        let minutes = (charging ? d[kIOPSTimeToFullChargeKey] : d[kIOPSTimeToEmptyKey]) as? Int
        if let minutes, minutes > 0 { out["minutes"] = minutes } // -1 while it works it out
        if let w = watts() { out["watts"] = (w * 10).rounded() / 10 }
        return out
    }

    /// Volts × amps at the battery: positive charging, negative draining.
    private static func watts() -> Double? {
        let s = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSmartBattery"))
        guard s != 0 else { return nil }
        defer { IOObjectRelease(s) }
        func number(_ key: String) -> NSNumber? { IORegistryEntryCreateCFProperty(s, key as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? NSNumber }
        guard let mv = number("Voltage"), let ma = number("InstantAmperage") ?? number("Amperage") else { return nil }
        let amps = Double(Int64(bitPattern: ma.uint64Value)) / 1000 // a negative current comes as a huge unsigned one
        return mv.doubleValue / 1000 * amps
    }
}

/// The start-up disk, how full it is, and the internal disks' reads and writes.
final class DiskReader {
    private var last: (read: UInt64, write: UInt64, at: Date)?

    func read() -> [Msg] {
        let root = URL(fileURLWithPath: "/")
        guard let v = try? root.resourceValues(forKeys: [.volumeTotalCapacityKey, .volumeAvailableCapacityForImportantUsageKey, .volumeLocalizedNameKey]),
              let total = v.volumeTotalCapacity, let free = v.volumeAvailableCapacityForImportantUsage else { return [] }
        var disk: Msg = ["name": v.volumeLocalizedName ?? "Macintosh HD", "used": total - Int(free), "total": total]
        let (r, w) = Self.bytes(), at = Date()
        if let last, r >= last.read, w >= last.write {
            let secs = max(at.timeIntervalSince(last.at), 0.05)
            disk["read"] = Double(r - last.read) / secs
            disk["write"] = Double(w - last.write) / secs
        }
        last = (r, w, at)
        return [disk]
    }

    /// Bytes read and written since start-up, over every block storage driver.
    private static func bytes() -> (UInt64, UInt64) {
        var it: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOBlockStorageDriver"), &it) == kIOReturnSuccess else { return (0, 0) }
        defer { IOObjectRelease(it) }
        var r: UInt64 = 0, w: UInt64 = 0
        while case let s = IOIteratorNext(it), s != 0 {
            defer { IOObjectRelease(s) }
            guard let stats = IORegistryEntryCreateCFProperty(s, "Statistics" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? [String: Any] else { continue }
            r += (stats["Bytes (Read)"] as? NSNumber)?.uint64Value ?? 0
            w += (stats["Bytes (Write)"] as? NSNumber)?.uint64Value ?? 0
        }
        return (r, w)
    }
}

/// Each network adapter that's up and has carried traffic, by the name System Settings gives it.
final class NetReader {
    private var last: [String: (down: UInt64, up: UInt64, at: Date)] = [:]
    private var names: [String: String] = [:]
    private static let virtual = ["lo", "utun", "awdl", "llw", "anpi", "ap", "gif", "stf", "bridge", "ipsec", "vmenet", "XHC"]

    func read() -> [Msg] {
        if names.isEmpty, let all = SCNetworkInterfaceCopyAll() as? [SCNetworkInterface] {
            for i in all {
                if let bsd = SCNetworkInterfaceGetBSDName(i) as String?, let n = SCNetworkInterfaceGetLocalizedDisplayName(i) as String? { names[bsd] = n }
            }
        }
        var addrs: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&addrs) == 0, let first = addrs else { return [] }
        defer { freeifaddrs(addrs) }
        let at = Date()
        var out: [Msg] = []
        for p in sequence(first: first, next: { $0.pointee.ifa_next }) {
            let a = p.pointee
            guard a.ifa_addr?.pointee.sa_family == UInt8(AF_LINK), let data = a.ifa_data, a.ifa_flags & UInt32(IFF_UP) != 0 else { continue }
            let bsd = String(cString: a.ifa_name)
            guard !Self.virtual.contains(where: { bsd.hasPrefix($0) }) else { continue }
            let d = data.assumingMemoryBound(to: if_data.self).pointee
            let down = UInt64(d.ifi_ibytes), up = UInt64(d.ifi_obytes)
            defer { last[bsd] = (down, up, at) }
            // Only adapters System Settings names: not the links the iPhone and other gadgets make.
            guard down + up > 0, let name = names[bsd], let l = last[bsd] else { continue }
            let secs = max(at.timeIntervalSince(l.at), 0.05)
            // The kernel's counters are 32-bit: a wrap reads as zero.
            out.append(["name": name, "down": down >= l.down ? Double(down - l.down) / secs : 0, "up": up >= l.up ? Double(up - l.up) / secs : 0])
        }
        return out
    }
}

/// Each logical processor's busy share since the last call, 0..100.
final class CoreReader {
    private var last: [(busy: UInt64, total: UInt64)] = []

    func read() -> [Double] {
        var count: natural_t = 0, info: processor_info_array_t?, infoCount: mach_msg_type_number_t = 0
        guard host_processor_info(mach_host_self(), PROCESSOR_CPU_LOAD_INFO, &count, &info, &infoCount) == KERN_SUCCESS, let info else { return [] }
        defer { vm_deallocate(mach_task_self_, vm_address_t(bitPattern: info), vm_size_t(Int(infoCount) * MemoryLayout<integer_t>.stride)) }
        let now: [(busy: UInt64, total: UInt64)] = (0..<Int(count)).map { i in
            let base = i * Int(CPU_STATE_MAX)
            let user = UInt64(UInt32(bitPattern: info[base + Int(CPU_STATE_USER)])), system = UInt64(UInt32(bitPattern: info[base + Int(CPU_STATE_SYSTEM)]))
            let nice = UInt64(UInt32(bitPattern: info[base + Int(CPU_STATE_NICE)])), idle = UInt64(UInt32(bitPattern: info[base + Int(CPU_STATE_IDLE)]))
            return (user + system + nice, user + system + nice + idle)
        }
        defer { last = now }
        guard last.count == now.count else { return now.map { _ in 0 } }
        return zip(now, last).map { n, l in n.total > l.total && n.busy >= l.busy ? Double(n.busy - l.busy) / Double(n.total - l.total) * 100 : 0 }
    }
}

/// Everything above, read together once a second.
final class Sensors {
    private let smc = SMC()
    private let power = GPUPower()
    private let disks = DiskReader(), nets = NetReader(), cores = CoreReader()
    private lazy var cpuKeys = smc?.keys(["Tp", "Te"]).nilIfEmpty ?? smc?.keys(["TC0P", "TC0D", "TCXC"]) ?? []
    private lazy var gpuKeys = smc?.keys(["Tg"]).nilIfEmpty ?? smc?.keys(["TG0P", "TG0D", "TGDD"]) ?? []

    /// What `stats` adds to the CPU, memory and network.
    func stats() -> (gpu: Double?, cpuTemp: Double?, gpuTemp: Double?) {
        (GPUStats.read().load, smc?.hottest(cpuKeys), smc?.hottest(gpuKeys))
    }

    /// The `system` message's figures (frameMsMax is the frame counter's).
    func system() -> Msg {
        let gpu = GPUStats.read()
        let hid = HIDTemperatures.read()
        var temps: [Msg] = []
        let ssd = hid.filter { $0.key.hasPrefix("NAND") }.map(\.value).filter { $0 > 5 && $0 < 125 }
        if let hottest = ssd.max() { temps.append(["name": "SSD", "c": hottest.rounded()]) }
        if let b = smc?.read("TB0T") ?? hid["gas gauge battery"], b > 5, b < 80 { temps.append(["name": "Battery", "c": b.rounded()]) }
        let fans = smc?.fans() ?? []
        var m: Msg = [
            "t": "system", "cores": cores.read().map { $0.rounded() }, "gpuAsleep": false,
            "disks": disks.read(), "nets": nets.read(), "temps": temps,
            "fans": fans.enumerated().map { ["name": fans.count == 1 ? "Fan" : "Fan \($0.offset + 1)", "rpm": $0.element] as Msg },
        ]
        if let used = gpu.memUsed { m["gpuMemUsed"] = used }
        if let total = GPUStats.memTotal { m["gpuMemTotal"] = total }
        if let w = power?.watts() { m["gpuPower"] = (w * 10).rounded() / 10 }
        if let b = BatteryNow.read() { m["battery"] = b }
        return m
    }

    /// The GPU's load alone, for telling a game: cheap enough to read every second.
    func gpuLoad() -> Double? { GPUStats.read().load }
}

private extension Array {
    var nilIfEmpty: Self? { isEmpty ? nil : self }
}
