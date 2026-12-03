import DeskCore
import Foundation
import Network

/// Loopback TCP on 47321: the iOS Simulator reaches it directly (it shares
/// the Mac's network), and the iPhone's cable link lands here too.
final class TcpServer {
    static let port: UInt16 = 47321
    private let hub: Hub
    private var listener: NWListener?
    private var open: [ObjectIdentifier: LineConnection] = [:]
    private var next = 0

    init(hub: Hub) { self.hub = hub }

    func start() throws {
        let tcp = NWProtocolTCP.Options()
        tcp.noDelay = true
        let params = NWParameters(tls: nil, tcp: tcp)
        params.requiredInterfaceType = .loopback
        params.allowLocalEndpointReuse = true
        let listener = try NWListener(using: params, on: NWEndpoint.Port(rawValue: Self.port)!)
        listener.newConnectionHandler = { [weak self] conn in self?.serve(conn) }
        listener.start(queue: .main)
        self.listener = listener
    }

    private func serve(_ conn: NWConnection) {
        next += 1
        let c = LineConnection(id: "tcp-\(next)", conn: conn, hub: hub)
        let key = ObjectIdentifier(c)
        open[key] = c
        c.onFinished = { [weak self] in self?.open[key] = nil }
        c.start()
    }
}

/// One phone over any NWConnection: lines in to the hub, messages out as lines.
final class LineConnection: Connection {
    let id: String
    let overNetwork: Bool
    private let conn: NWConnection
    private let framer = LineFramer()
    private weak var hub: Hub?
    private var finished = false
    var onFinished: (() -> Void)?

    init(id: String, conn: NWConnection, hub: Hub, overNetwork: Bool = false) {
        self.id = id
        self.overNetwork = overNetwork
        self.conn = conn
        self.hub = hub
    }

    /// `started`: the connection is already open (a usbmuxd tunnel), and
    /// `initial` holds the first bytes the phone sent through it.
    func start(started: Bool = false, initial: Data = Data()) {
        conn.stateUpdateHandler = { [weak self] state in
            switch state {
            case .failed, .cancelled: self?.finish()
            default: break
            }
        }
        if !started { conn.start(queue: .main) }
        if !initial.isEmpty {
            do {
                for line in try framer.push(initial) { hub?.onLine(self, line) }
            } catch {
                return close()
            }
        }
        receive()
    }

    private func receive() {
        conn.receive(minimumIncompleteLength: 1, maximumLength: 64 * 1024) { [weak self] data, _, done, error in
            guard let self else { return }
            if let data, !data.isEmpty {
                do {
                    for line in try self.framer.push(data) { self.hub?.onLine(self, line) }
                } catch {
                    return self.close() // a line over 1 MiB: protocol error
                }
            }
            if done || error != nil { self.close() } else { self.receive() }
        }
    }

    func send(_ m: Msg) {
        guard !finished else { return }
        conn.send(content: Protocol.encode(m), completion: .contentProcessed { _ in })
    }

    func close() {
        conn.cancel()
        finish()
    }

    private func finish() {
        guard !finished else { return }
        finished = true
        hub?.onClosed(self)
        onFinished?()
    }
}
