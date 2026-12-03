import CoreBluetooth
import Flutter

/// The Mac over Bluetooth LE, behind the same channels as Android's BtLink.kt,
/// so the Dart side is shared. `connect` takes the Mac's service ID (from
/// `welcome`), finds the Mac advertising it, reads the number of its L2CAP
/// channel (the first time, iOS asks to pair the Mac in Bluetooth, which
/// encrypts the link) and opens the channel. One link at a time.
final class BtLink: NSObject, FlutterStreamHandler, CBCentralManagerDelegate, CBPeripheralDelegate, StreamDelegate {
  /// The characteristic holding the channel number: the same on every Mac (Desk's Bluetooth.swift).
  static let psmCharacteristic = CBUUID(string: "6F1A8F2E-3B7C-4D5A-9E21-5C7B0D4E8A14")
  /// Looking for the Mac; once it's found, there's time to answer the pairing question.
  static let findFor: TimeInterval = 12, pairFor: TimeInterval = 60

  private var central: CBCentralManager?
  private var sink: FlutterEventSink?
  private var linkSink: FlutterEventSink? // the listener this link's bytes go to
  private var service: CBUUID?
  private var peripheral: CBPeripheral?
  private var channel: CBL2CAPChannel?
  private var waiting: FlutterResult? // the connect call, until the channel opens or it fails
  private var timer: Timer?
  private var out = Data()

  init(messenger: FlutterBinaryMessenger) {
    super.init()
    FlutterMethodChannel(name: "deck/bt", binaryMessenger: messenger).setMethodCallHandler { [weak self] call, result in
      self?.handle(call, result)
    }
    FlutterEventChannel(name: "deck/bt/in", binaryMessenger: messenger).setStreamHandler(self)
  }

  func onListen(withArguments arguments: Any?, eventSink events: @escaping FlutterEventSink) -> FlutterError? {
    sink = events
    return nil
  }

  func onCancel(withArguments arguments: Any?) -> FlutterError? {
    sink = nil
    return nil
  }

  private func handle(_ call: FlutterMethodCall, _ result: @escaping FlutterResult) {
    switch call.method {
    case "permission": result(true) // iOS asks itself the first time Bluetooth is used
    case "bonded": result([]) // no list on iOS: the Mac is found by its service
    case "connect":
      close()
      guard let id = call.arguments as? String, UUID(uuidString: id) != nil else {
        return result(FlutterError(code: "connect", message: "Not a Mac's Bluetooth ID", details: nil))
      }
      service = CBUUID(string: id)
      linkSink = sink // Dart listens before connecting
      waiting = result
      wait(Self.findFor, "Couldn't find the Mac over Bluetooth")
      if let central { centralManagerDidUpdateState(central) } else { central = CBCentralManager(delegate: self, queue: nil) }
    case "write":
      if let bytes = call.arguments as? FlutterStandardTypedData, channel != nil {
        out.append(bytes.data)
        flush()
      }
      result(nil)
    case "close":
      close()
      result(nil)
    default: result(FlutterMethodNotImplemented)
    }
  }

  private func wait(_ seconds: TimeInterval, _ why: String) {
    timer?.invalidate()
    timer = Timer.scheduledTimer(withTimeInterval: seconds, repeats: false) { [weak self] _ in self?.fail(why) }
  }

  /// The connect call fails and everything it started stops.
  private func fail(_ why: String) {
    let w = waiting
    waiting = nil
    close()
    w?(FlutterError(code: "connect", message: why, details: nil))
  }

  private func close() {
    timer?.invalidate()
    timer = nil
    if central?.isScanning == true { central?.stopScan() }
    for s in [channel?.inputStream, channel?.outputStream].compactMap({ $0 as Stream? }) {
      s.delegate = nil
      s.close()
      s.remove(from: .main, forMode: .default)
    }
    let ended = channel != nil
    channel = nil
    if let p = peripheral { central?.cancelPeripheralConnection(p) }
    peripheral = nil
    out = Data()
    if ended { linkSink?(FlutterEndOfEventStream) }
    linkSink = nil
    if let w = waiting {
      waiting = nil
      w(FlutterError(code: "connect", message: "Closed", details: nil))
    }
  }

  // MARK: Finding the Mac

  func centralManagerDidUpdateState(_ c: CBCentralManager) {
    switch c.state {
    case .poweredOn:
      guard waiting != nil, peripheral == nil, let service else { return }
      if let known = c.retrieveConnectedPeripherals(withServices: [service]).first {
        found(known)
      } else if !c.isScanning {
        c.scanForPeripherals(withServices: [service])
      }
    case .poweredOff: if waiting != nil { fail("Bluetooth is off") } else { close() }
    case .unauthorized: fail("PocketDeck isn't allowed to use Bluetooth (Settings → PocketDeck)")
    case .unsupported: fail("This iPhone has no Bluetooth LE")
    default: break // resetting or unknown: wait for the next update
    }
  }

  func centralManager(_ c: CBCentralManager, didDiscover p: CBPeripheral, advertisementData: [String: Any], rssi: NSNumber) {
    guard peripheral == nil, waiting != nil else { return }
    c.stopScan()
    found(p)
  }

  private func found(_ p: CBPeripheral) {
    peripheral = p
    p.delegate = self
    central?.connect(p)
  }

  func centralManager(_ c: CBCentralManager, didConnect p: CBPeripheral) {
    wait(Self.pairFor, "The Mac didn't answer over Bluetooth") // the pairing question may be up
    p.discoverServices(service.map { [$0] })
  }

  func centralManager(_ c: CBCentralManager, didFailToConnect p: CBPeripheral, error: Error?) {
    fail(error?.localizedDescription ?? "Couldn't connect to the Mac over Bluetooth")
  }

  func centralManager(_ c: CBCentralManager, didDisconnectPeripheral p: CBPeripheral, error: Error?) {
    guard p == peripheral else { return }
    peripheral = nil
    if waiting != nil { fail(error?.localizedDescription ?? "The Mac went away") } else { close() }
  }

  func peripheral(_ p: CBPeripheral, didDiscoverServices error: Error?) {
    guard let s = p.services?.first(where: { $0.uuid == service }) else { return fail("That Mac isn't offering PocketDeck over Bluetooth") }
    p.discoverCharacteristics([Self.psmCharacteristic], for: s)
  }

  func peripheral(_ p: CBPeripheral, didDiscoverCharacteristicsFor s: CBService, error: Error?) {
    guard let c = s.characteristics?.first(where: { $0.uuid == Self.psmCharacteristic }) else { return fail("That Mac isn't offering PocketDeck over Bluetooth") }
    p.readValue(for: c) // encrypted: the first time, iOS asks to pair
  }

  func peripheral(_ p: CBPeripheral, didUpdateValueFor c: CBCharacteristic, error: Error?) {
    if let error { return fail("Bluetooth pairing with the Mac didn't go through (\(error.localizedDescription))") }
    guard let v = c.value, v.count >= 2 else { return fail("The Mac sent no channel") }
    p.openL2CAPChannel(CBL2CAPPSM(v[v.startIndex]) | CBL2CAPPSM(v[v.startIndex + 1]) << 8)
  }

  func peripheral(_ p: CBPeripheral, didOpen channel: CBL2CAPChannel?, error: Error?) {
    guard let channel, let input = channel.inputStream, let output = channel.outputStream else {
      return fail(error?.localizedDescription ?? "The Mac's Bluetooth channel didn't open")
    }
    self.channel = channel
    for s in [input, output] as [Stream] {
      s.delegate = self
      s.schedule(in: .main, forMode: .default)
      s.open()
    }
    timer?.invalidate()
    timer = nil
    let w = waiting
    waiting = nil
    w?(nil)
  }

  // MARK: The channel

  func stream(_ s: Stream, handle event: Stream.Event) {
    switch event {
    case .hasBytesAvailable:
      guard let input = s as? InputStream else { return }
      var buffer = [UInt8](repeating: 0, count: 16 * 1024)
      while input.hasBytesAvailable {
        let n = input.read(&buffer, maxLength: buffer.count)
        if n <= 0 { break }
        linkSink?(FlutterStandardTypedData(bytes: Data(buffer[0..<n])))
      }
    case .hasSpaceAvailable: flush()
    case .endEncountered, .errorOccurred: close() // out of range, the Mac asleep, or Desk quit
    default: break
    }
  }

  private func flush() {
    guard let output = channel?.outputStream else { return }
    while !out.isEmpty, output.hasSpaceAvailable {
      let n = out.withUnsafeBytes { output.write($0.bindMemory(to: UInt8.self).baseAddress!, maxLength: $0.count) }
      if n <= 0 { return n < 0 ? close() : () }
      out.removeFirst(n)
    }
  }
}
