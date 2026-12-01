import DeskCore
import Foundation
import IOKit.ps

/// The batteries page on a Mac: the Mac first, then connected Bluetooth
/// devices (AirPods, Magic Mouse, keyboards…), read directly, no Pulse needed.
final class BatteryReader {
    private var devices: [Msg] = []
    private var devicesAt = Date.distantPast
    private var reading = false

    /// The `batteries` message as it stands; device levels are refreshed in the
    /// background every 30 s (system_profiler takes a second or two), and
    /// `changed` is called when they come in.
    func message(changed: @escaping () -> Void) -> Msg {
        if !reading && Date().timeIntervalSince(devicesAt) >= 30 {
            reading = true
            DispatchQueue.global().async {
                let found = Self.bluetooth()
                DispatchQueue.main.async {
                    self.devices = found
                    self.devicesAt = Date()
                    self.reading = false
                    changed()
                }
            }
        }
        return ["t": "batteries", "pulse": true, "items": [mac()] + devices.prefix(7)]
    }

    /// Charging means plugged in, as on Windows.
    private func mac() -> Msg {
        let info = IOPSCopyPowerSourcesInfo().takeRetainedValue()
        let list = IOPSCopyPowerSourcesList(info).takeRetainedValue() as [CFTypeRef]
        for source in list {
            guard let d = IOPSGetPowerSourceDescription(info, source)?.takeUnretainedValue() as? [String: Any],
                  d[kIOPSTypeKey] as? String == kIOPSInternalBatteryType else { continue }
            let level = d[kIOPSCurrentCapacityKey] as? Int
            let plugged = d[kIOPSPowerSourceStateKey] as? String == kIOPSACPowerValue
            return ["name": "This Mac", "level": level ?? NSNull(), "kind": "laptop", "charging": plugged]
        }
        return ["name": "This Mac", "level": NSNull(), "kind": "laptop", "charging": true] // a desktop Mac: no battery
    }

    /// Connected Bluetooth devices that report a battery level.
    static func bluetooth() -> [Msg] {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/sbin/system_profiler")
        p.arguments = ["SPBluetoothDataType", "-json"]
        let out = Pipe()
        p.standardOutput = out
        p.standardError = FileHandle.nullDevice
        guard (try? p.run()) != nil else { return [] }
        let data = out.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        guard let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let bt = (root["SPBluetoothDataType"] as? [[String: Any]])?.first,
              let connected = bt["device_connected"] as? [[String: Any]] else { return [] }
        return connected.flatMap { $0.compactMap { name, value -> Msg? in
            guard let info = value as? [String: Any] else { return nil }
            // AirPods report each bud and the case; the lower bud is what runs out first.
            let levels = ["device_batteryLevelMain", "device_batteryLevelLeft", "device_batteryLevelRight"]
                .compactMap { (info[$0] as? String).flatMap { Int($0.replacingOccurrences(of: "%", with: "")) } }
            guard let level = levels.min() else { return nil }
            return ["name": name, "level": level, "kind": kind(name, info["device_minorType"] as? String), "charging": false]
        } }
    }

    static func kind(_ name: String, _ minor: String?) -> String {
        let n = name.lowercased()
        switch minor?.lowercased() {
        case "headphones", "headset":
            return n.contains("airpods") && !n.contains("max") || n.contains("buds") ? "earbuds" : "headphones"
        case "mouse", "trackpad": return "mouse"
        case "keyboard": return "keyboard"
        case "gamepad", "joystick": return "gamepad"
        case "speaker": return "speaker"
        default: return "other"
        }
    }
}
