import DeskCore
import Foundation
import Network

/// iPhones on the cable. Through usbmuxd (the USB channel Finder and Xcode
/// use), Desk connects to the PocketDeck app's port on each attached iPhone:
/// on an iPhone the app listens and the computer connects in. While the app
/// isn't open, the connect is refused, so it's tried again every 2 s.
final class UsbmuxLink {
    private let hub: Hub
    private let port: UInt16
    private var listener: NWConnection?
    private var attached: [Int: String] = [:]    // USB device id → serial number
    private var serving: [Int: LineConnection] = [:]
    private var connecting: Set<Int> = []

    init(hub: Hub, port: UInt16 = TcpServer.port) {
        self.hub = hub
        self.port = port
    }

    func start() {
        let conn = NWConnection(to: .unix(path: Usbmux.socketPath), using: .tcp)
        listener = conn
        let reader = Usbmux.Reader()
        conn.stateUpdateHandler = { [weak self] state in
            switch state {
            case .ready: conn.send(content: Usbmux.frame(Usbmux.listen(), tag: 1), completion: .contentProcessed { _ in })
            case .failed, .cancelled: self?.restart()
            default: break
            }
        }
        conn.start(queue: .main)
        func read() {
            conn.receive(minimumIncompleteLength: 1, maximumLength: 64 * 1024) { [weak self] data, _, done, error in
                guard let self else { return }
                for body in reader.push(data ?? Data()) { self.on(Usbmux.event(body)) }
                if done || error != nil { conn.cancel() } else { read() }
            }
        }
        read()
    }

    /// usbmuxd went away (or never answered): forget the devices and listen again in 5 s.
    private func restart() {
        guard listener != nil else { return }
        listener = nil
        attached.removeAll()
        DispatchQueue.main.asyncAfter(deadline: .now() + 5) { [weak self] in self?.start() }
    }

    private func on(_ event: Usbmux.Event) {
        switch event {
        case let .attached(device, usb, serial) where usb:
            attached[device] = serial
            connect(device)
        case let .detached(device):
            attached[device] = nil
            serving[device]?.close()
        default:
            break
        }
    }

    private func connect(_ device: Int) {
        guard let serial = attached[device], serving[device] == nil, !connecting.contains(device) else { return }
        connecting.insert(device)
        let conn = NWConnection(to: .unix(path: Usbmux.socketPath), using: .tcp)
        let reader = Usbmux.Reader()
        var answered = false
        func retry() {
            connecting.remove(device)
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in self?.connect(device) }
        }
        conn.stateUpdateHandler = { state in
            switch state {
            case .ready:
                conn.send(content: Usbmux.frame(Usbmux.connect(device: device, port: self.port), tag: 2), completion: .contentProcessed { _ in })
            case .failed:
                if !answered { answered = true; conn.cancel(); retry() }
            default: break
            }
        }
        conn.start(queue: .main)
        func readResult() {
            conn.receive(minimumIncompleteLength: 1, maximumLength: 64 * 1024) { [weak self] data, _, done, error in
                guard let self, !answered else { return }
                guard let body = reader.pushOne(data ?? Data()) else {
                    if done || error != nil { answered = true; conn.cancel(); retry() } else { readResult() }
                    return
                }
                answered = true
                guard case .result(0) = Usbmux.event(body) else {
                    conn.cancel() // the app isn't listening (closed, or in the background)
                    return retry()
                }
                // The tunnel is open: from here on it's the phone, line by line.
                self.connecting.remove(device)
                let phone = LineConnection(id: "usb-\(serial)", conn: conn, hub: self.hub)
                self.serving[device] = phone
                phone.onFinished = { [weak self] in
                    self?.serving[device] = nil
                    retry()
                }
                phone.start(started: true, initial: reader.rest)
            }
        }
        readResult()
    }
}
