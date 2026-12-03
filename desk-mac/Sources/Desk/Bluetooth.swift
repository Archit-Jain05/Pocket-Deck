import CoreBluetooth
import DeskCore
import Foundation

/// The phone over Bluetooth, for when there's no cable and no shared Wi-Fi.
/// iPhones can't use classic Bluetooth serial, so this is Bluetooth LE: the
/// Mac advertises a service of its own (its ID goes to the phone in `welcome`,
/// over the cable) whose one characteristic gives the number of an L2CAP
/// channel, and the phone opens that channel for the usual lines. Reading the
/// number needs the link encrypted, so the first time iOS asks to pair the
/// Mac in Bluetooth; the channel itself is encrypted too. Pairing PocketDeck
/// still takes the cable (the hub refuses it here).
final class BluetoothServer: NSObject, CBPeripheralManagerDelegate {
    /// The channel number's characteristic: the same on every Mac.
    static let psmCharacteristic = CBUUID(string: "6F1A8F2E-3B7C-4D5A-9E21-5C7B0D4E8A14")
    private static let idKey = "bluetoothService"

    private let hub: Hub
    /// This Mac's service: made once, so phones look for this Mac and no other.
    let service: CBUUID
    private var manager: CBPeripheralManager?
    private var psm: CBL2CAPPSM?
    private var open: [ObjectIdentifier: StreamConnection] = [:]
    private var next = 0

    init(hub: Hub) {
        self.hub = hub
        let d = UserDefaults.standard
        let id = d.string(forKey: Self.idKey).flatMap(UUID.init(uuidString:)) ?? UUID()
        d.set(id.uuidString, forKey: Self.idKey)
        service = CBUUID(nsuuid: id)
    }

    /// macOS asks once for Bluetooth; until it's allowed and on, nothing is advertised.
    func start() {
        manager = CBPeripheralManager(delegate: self, queue: .main)
    }

    /// For `welcome`: the service to look for. Sent unless Bluetooth is refused or missing
    /// here, so a phone learns it even while Bluetooth is off for now.
    func info() -> Msg? {
        switch manager?.state {
        case nil, .unsupported?, .unauthorized?: return nil
        default: return ["id": service.uuidString]
        }
    }

    func peripheralManagerDidUpdateState(_ p: CBPeripheralManager) {
        guard p.state == .poweredOn else {
            psm = nil // Bluetooth off: the channel and service are gone with it
            return
        }
        p.removeAllServices()
        p.publishL2CAPChannel(withEncryption: true)
    }

    func peripheralManager(_ p: CBPeripheralManager, didPublishL2CAPChannel psm: CBL2CAPPSM, error: Error?) {
        if let error { return NSLog("PocketDeck: no Bluetooth channel: \(error)") }
        self.psm = psm
        let number = CBMutableCharacteristic(type: Self.psmCharacteristic, properties: [.read], value: nil, permissions: [.readEncryptionRequired])
        let s = CBMutableService(type: service, primary: true)
        s.characteristics = [number]
        p.add(s)
    }

    func peripheralManager(_ p: CBPeripheralManager, didAdd service: CBService, error: Error?) {
        if let error { return NSLog("PocketDeck: no Bluetooth service: \(error)") }
        p.startAdvertising([CBAdvertisementDataServiceUUIDsKey: [self.service], CBAdvertisementDataLocalNameKey: "PocketDeck"])
    }

    func peripheralManager(_ p: CBPeripheralManager, didReceiveRead request: CBATTRequest) {
        guard request.characteristic.uuid == Self.psmCharacteristic, let psm else { return p.respond(to: request, withResult: .attributeNotFound) }
        let value = Data([UInt8(psm & 0xFF), UInt8(psm >> 8)]) // little-endian
        guard request.offset <= value.count else { return p.respond(to: request, withResult: .invalidOffset) }
        request.value = value.subdata(in: request.offset..<value.count)
        p.respond(to: request, withResult: .success)
    }

    func peripheralManager(_ p: CBPeripheralManager, didOpen channel: CBL2CAPChannel?, error: Error?) {
        if let error { return NSLog("PocketDeck: a Bluetooth channel didn't open: \(error)") }
        guard let channel, let input = channel.inputStream, let output = channel.outputStream else { return }
        next += 1
        let c = StreamConnection(id: "bt-\(next)", input: input, output: output, keep: channel, hub: hub)
        let key = ObjectIdentifier(c)
        open[key] = c
        c.onFinished = { [weak self] in self?.open[key] = nil }
        c.start()
    }
}
