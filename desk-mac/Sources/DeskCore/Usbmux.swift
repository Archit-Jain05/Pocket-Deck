import Foundation

/// The messages of usbmuxd, Apple's USB channel to iPhones (the one Finder
/// and Xcode use): a 16-byte little-endian header (length, version 1, type 8
/// for a plist, tag), then an XML property list.
public enum Usbmux {
    public static let socketPath = "/var/run/usbmuxd"

    public static func frame(_ body: [String: Any], tag: UInt32) -> Data {
        let plist = (try? PropertyListSerialization.data(fromPropertyList: body, format: .xml, options: 0)) ?? Data()
        var d = Data()
        for v in [UInt32(16 + plist.count), 1, 8, tag] { withUnsafeBytes(of: v.littleEndian) { d.append(contentsOf: $0) } }
        return d + plist
    }

    static let client: [String: Any] = ["ClientVersionString": "PocketDeck", "ProgName": "PocketDeck", "kLibUSBMuxVersion": 3]

    /// Hear about iPhones coming and going ("Attached" / "Detached").
    public static func listen() -> [String: Any] { client.merging(["MessageType": "Listen"]) { a, _ in a } }

    /// Turn this connection into a byte stream to `port` on the device.
    public static func connect(device: Int, port: UInt16) -> [String: Any] {
        client.merging(["MessageType": "Connect", "DeviceID": device, "PortNumber": Int(networkOrder(port))]) { a, _ in a }
    }

    /// usbmuxd wants the port as it sits in memory in network byte order.
    public static func networkOrder(_ port: UInt16) -> UInt16 { port.bigEndian == port ? port.byteSwapped : port.bigEndian }

    public enum Event: Equatable {
        case result(Int)
        case attached(device: Int, usb: Bool, serial: String)
        case detached(device: Int)
        case other
    }

    public static func event(_ body: [String: Any]) -> Event {
        switch body["MessageType"] as? String {
        case "Result": return .result(body["Number"] as? Int ?? -1)
        case "Attached":
            let props = body["Properties"] as? [String: Any] ?? [:]
            return .attached(device: body["DeviceID"] as? Int ?? -1,
                             usb: props["ConnectionType"] as? String == "USB",
                             serial: props["SerialNumber"] as? String ?? "")
        case "Detached": return .detached(device: body["DeviceID"] as? Int ?? -1)
        default: return .other
        }
    }

    /// Splits usbmuxd's stream into messages. `rest` is what came after the
    /// last whole message (after a successful Connect, the device's own bytes).
    public final class Reader {
        public private(set) var rest = Data()
        public init() {}

        public func push(_ chunk: Data) -> [[String: Any]] {
            rest.append(chunk)
            var out: [[String: Any]] = []
            while rest.count >= 16 {
                let header = [UInt8](rest.prefix(16))
                let len = Int(UInt32(header[0]) | UInt32(header[1]) << 8 | UInt32(header[2]) << 16 | UInt32(header[3]) << 24)
                guard len >= 16, rest.count >= len else { break }
                let body = rest.subdata(in: rest.startIndex + 16 ..< rest.startIndex + len)
                rest = rest.subdata(in: rest.startIndex + len ..< rest.endIndex)
                if let dict = (try? PropertyListSerialization.propertyList(from: body, format: nil)) as? [String: Any] { out.append(dict) }
            }
            return out
        }

        /// Takes one whole message only, leaving everything after it in `rest`.
        public func pushOne(_ chunk: Data) -> [String: Any]? {
            rest.append(chunk)
            guard rest.count >= 16 else { return nil }
            let header = [UInt8](rest.prefix(16))
            let len = Int(UInt32(header[0]) | UInt32(header[1]) << 8 | UInt32(header[2]) << 16 | UInt32(header[3]) << 24)
            guard len >= 16, rest.count >= len else { return nil }
            let body = rest.subdata(in: rest.startIndex + 16 ..< rest.startIndex + len)
            rest = rest.subdata(in: rest.startIndex + len ..< rest.endIndex)
            return ((try? PropertyListSerialization.propertyList(from: body, format: nil)) as? [String: Any]) ?? [:]
        }
    }
}
